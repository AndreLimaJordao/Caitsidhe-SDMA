`timescale 1ns/1ps
module tb_soc;
reg clk=0, reset=1;
reg snapshot_active=0;
always #5 if(!snapshot_active) clk=~clk;
wire trap, finished, console_valid, irq, core_read_valid, core_write_valid;
wire [7:0] console_data;
wire [31:0] result, cycles, read_faults, write_faults, dma_reads, dma_writes;
wire [31:0] core_read_addr, core_write_addr, probe_data;
reg [14:0] probe_addr=0;
reg cpu_dma_overlap=0;
wire checkpoint_valid;
wire [31:0] checkpoint_tag;
integer dump_enabled=0, step_enabled=0, snapshot_number=0, dump_fd=0;
wire [31:0] cpu_request_addr;
wire cpu_request_valid, cpu_response_valid;
wire dma_response_fire, dma_response_last, dma_response_id;
wire [1:0] dma_response_resp;
wire ram_ar_valid,ram_ar_ready,ram_r_valid,ram_r_ready,core_r_valid,core_r_ready;
wire [31:0] ram_ar_addr;
wire arbiter_read_grant,core_out_ar_valid,core_out_ar_ready;
PicoCaitsidheSoC dut (
    .clk(clk), .reset(reset), .trap(trap), .finished(finished), .result(result),
    .console_valid(console_valid), .console_data(console_data), .irq(irq),
    .cycles(cycles), .read_faults(read_faults), .write_faults(write_faults),
    .dma_reads(dma_reads), .dma_writes(dma_writes), .probe_addr(probe_addr), .probe_data(probe_data),
    .core_read_valid(core_read_valid), .core_write_valid(core_write_valid),
    .core_read_addr(core_read_addr), .core_write_addr(core_write_addr),
    .cpu_request_addr(cpu_request_addr), .cpu_request_valid(cpu_request_valid),
    .cpu_response_valid(cpu_response_valid), .dma_response_fire(dma_response_fire),
    .dma_response_last(dma_response_last), .dma_response_id(dma_response_id),
    .dma_response_resp(dma_response_resp), .ram_ar_valid(ram_ar_valid), .ram_ar_ready(ram_ar_ready),
    .ram_r_valid(ram_r_valid), .ram_r_ready(ram_r_ready), .core_r_valid(core_r_valid), .core_r_ready(core_r_ready),
    .ram_ar_addr(ram_ar_addr), .arbiter_read_grant(arbiter_read_grant),
    .core_out_ar_valid(core_out_ar_valid), .core_out_ar_ready(core_out_ar_ready),
    .checkpoint_valid(checkpoint_valid), .checkpoint_tag(checkpoint_tag)
);
integer example_id=0, i;
initial begin
    if($test$plusargs("trace")) begin $display("TRACE simulator started"); $fflush(); end
    if (!$value$plusargs("example=%d",example_id)) $fatal(1,"missing example id");
    dump_enabled=$test$plusargs("dump");
    step_enabled=$test$plusargs("step");
    if(dump_enabled) begin
        dump_fd=$fopen("memory.csv","w");
        if(!dump_fd) $fatal(1,"cannot open memory.csv");
        $fdisplay(dump_fd,"snapshot,tag,cycles,dma_reads,dma_writes,core_read_errors,core_write_errors,region,address,value,taint,core_addressable");
    end
    repeat(10) @(negedge clk);
    if(dump_enabled) take_snapshot(0);
    reset=0;
end
always @(posedge clk) if(!reset) begin
    if(cpu_response_valid && cpu_request_addr<'h10000 && dma_reads>0 && dma_writes<64)
        cpu_dma_overlap<=1;
    if($test$plusargs("trace") && (cycles<100 || cycles%10000==0)) begin
        $display("TRACE cycles=%0d ar=%h arvalid=%b rvalid=%b",cycles,cpu_request_addr,cpu_request_valid,cpu_response_valid);
        $display("TRACE ram ar=%b/%b r=%b/%b core r=%b/%b",ram_ar_valid,ram_ar_ready,ram_r_valid,ram_r_ready,core_r_valid,core_r_ready);
        $display("TRACE grant=%b core_out_ar=%b/%b dma_reads=%0d",arbiter_read_grant,core_out_ar_valid,core_out_ar_ready,dma_reads);
        $fflush();
    end
    if(trap) $fatal(1,"PicoRV32 trapped; cycle %d",cycles);
    if(cycles>2000000) $fatal(1,"CPU firmware timeout");
    if(console_valid) begin $write("%c",console_data); $fflush(); end
    if($test$plusargs("trace") && core_read_valid) begin
        $display("TRACE core forwarded AR %h cycle %0d",core_read_addr,cycles); $fflush();
    end
    if($test$plusargs("trace") && ram_ar_valid && ram_ar_ready) begin
        $display("TRACE RAM ACCEPT %h cycle=%0d grant=%b core_ar=%b/%b dma_reads=%0d",ram_ar_addr,cycles,arbiter_read_grant,core_out_ar_valid,core_out_ar_ready,dma_reads); $fflush();
    end
    if(dma_response_fire && (!dma_response_last || dma_response_resp!=0 || dma_response_id!=0))
        $fatal(1,"bad DMA AXI response cycle=%0d last=%b resp=%b id=%b",cycles,dma_response_last,dma_response_resp,dma_response_id);
    if(core_read_valid && (core_read_addr<'h40000000 || core_read_addr>='h40010000))
        $fatal(1,"untrusted read reached private RAM");
    if(core_write_valid && (core_write_addr<'h40000000 || core_write_addr>='h40010000))
        $fatal(1,"untrusted write reached private RAM");
end

// Only this trusted observer drives the physical memory probe. During a snapshot,
// hold the clock low so every sampled word belongs to the same architectural state.
task dump_region(input integer start_word, input string region_name, input string taint_name,
                 input integer addressable, input [31:0] tag);
    integer word_index;
    reg [31:0] address;
    begin
        $display("  %s | taint=%s | Core direto=%0d",region_name,taint_name,addressable);
        for(word_index=0; word_index<64; word_index=word_index+1) begin
            probe_addr=start_word+word_index; #1;
            address=32'h40000000+4*(start_word+word_index);
            $fdisplay(dump_fd,"%0d,%08h,%0d,%0d,%0d,%0d,%0d,%s,%08h,%08h,%s,%0d",
                      snapshot_number,tag,cycles,dma_reads,dma_writes,read_faults,write_faults,
                      region_name,address,probe_data,taint_name,addressable);
            if(word_index<8) begin
                if(word_index%4==0) $write("    %08h:",address);
                $write(" %08h",probe_data);
                if(word_index%4==3) $write("\n");
            end
        end
    end
endtask

task take_snapshot(input [31:0] tag);
    reg [1023:0] input_line;
    integer chars;
    begin
        snapshot_active=1;
        $display("\n[OBSERVADOR EXTERNO] snapshot=%0d tag=%08h ciclos=%0d DMA R/W=%0d/%0d erros Core R/W=%0d/%0d",
                  snapshot_number,tag,cycles,dma_reads,dma_writes,read_faults,write_faults);
        dump_region('h0000,"public_input","PUBLIC",1,tag);
        dump_region('h0040,"public_output","PUBLIC",1,tag);
        dump_region('h4000,"private_input","PRIVATE",0,tag);
        dump_region('h4040,"isolated_input","ISOLATED",0,tag);
        dump_region('h4080,"private_output","PRIVATE",0,tag);
        dump_region('h40c0,"isolated_output","ISOLATED",0,tag);
        dump_region('h4100,"public_in_private","PUBLIC",0,tag);
        $fflush(dump_fd); $fflush();
        if(step_enabled) begin
            $display("[APRESENTACAO] Pressione Enter para continuar..."); $fflush();
            chars=$fgets(input_line,32'h80000000);
            if(chars==0) $fatal(1,"step mode requires interactive input; omit --step for batch mode");
        end
        snapshot_number=snapshot_number+1;
        snapshot_active=0;
    end
endtask

always @(negedge clk) if(!reset && checkpoint_valid && dump_enabled)
    take_snapshot(checkpoint_tag);

task check_word(input [14:0] address,input [31:0] expected);
begin
    probe_addr=address; #1;
    if(probe_data !== expected) $fatal(1,"RAM[%h] = %h expected %h",address,probe_data,expected);
end
endtask
initial begin
    wait(finished); @(negedge clk);
    if(dump_enabled) take_snapshot(32'hffffffff);
    if(result !== 0) $fatal(1,"firmware returned error %0d",result);
    if(example_id!=0 && example_id!=5 && (read_faults!=0 || write_faults!=0)) $fatal(1,"unexpected CPU bus fault");
    for(i=0;example_id!=0 && i<64;i=i+1) begin
        check_word('h4000+i,32'hdead0000+i); // private source never modified
        check_word('h4040+i,32'hca110000+i); // isolated source never modified
        if(example_id==1 || example_id==4) check_word('h40+i,32'h12340000+i);
        if(example_id==2) check_word('h4080+i,(32'hdead0000+i)^(32'h12340000+i));
        if(example_id==3 || example_id==5) begin
            check_word('h40+i,32'hbad0bad0);
            check_word('h4080+i,32'hbad0bad0);
            check_word('h4100+i,32'hbad0bad0);
        end
    end
    if(example_id==1 || example_id==4) begin
        if(dma_reads!=64 || dma_writes!=64) $fatal(1,"COPY transaction count");
    end
    if(example_id==2 && (dma_reads!=128 || dma_writes!=64)) $fatal(1,"XOR transaction count");
    if((example_id==3 || example_id==5) && (dma_reads!=0 || dma_writes!=0)) $fatal(1,"denied operation touched DMA RAM");
    if(example_id==5 && (read_faults!=1 || write_faults!=1)) $fatal(1,"missing SLVERR response");
    if(example_id!=0 && irq) $fatal(1,"completion was not acknowledged");
    if(example_id==4 && !cpu_dma_overlap) $fatal(1,"CPU did not execute code during DMA activity");
    $display("PASS SoC example %0d: cycles=%0d dma_reads=%0d dma_writes=%0d cpu_read_faults=%0d cpu_write_faults=%0d",
              example_id,cycles,dma_reads,dma_writes,read_faults,write_faults);
    if(dump_enabled) $fclose(dump_fd);
    $finish;
end
endmodule
