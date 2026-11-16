`timescale 1ns/1ps
module tb_firewall;
`include "firewall_ports.svh"
always #5 clk = ~clk;
integer cycles = 0;
always @(posedge clk) begin
  cycles <= cycles+1;
  if(cycles>100000) $fatal(1,"firewall watchdog");
end
integer ram_reads=0, ram_writes=0;
reg r_active=0, w_active=0;
reg [31:0] ram_addr;
reg [7:0] r_left,w_left;
reg ram_rid,ram_wid;
always @(negedge clk) begin
  io_ram_ar_ready = !r_active && !io_ram_r_valid && cycles%3 != 0;
  io_ram_aw_ready = !w_active && !io_ram_b_valid && cycles%4 != 0;
  io_ram_w_ready = w_active && cycles%3 != 0;
end
always @(posedge clk) if(reset) begin
  r_active<=0; w_active<=0; io_ram_r_valid<=0; io_ram_b_valid<=0;
end else begin
  if(io_ram_ar_valid && io_ram_ar_ready) begin
    if(io_ram_ar_payload_addr < 'h40000000 ||
       {1'b0,io_ram_ar_payload_addr} + (({25'd0,io_ram_ar_payload_len}+1)<<2) > 33'h040010000)
      $fatal(1,"private read escaped firewall");
    ram_reads<=ram_reads+1; r_active<=1; ram_addr<=io_ram_ar_payload_addr;
    r_left<=io_ram_ar_payload_len; ram_rid<=io_ram_ar_payload_id;
  end
  if(r_active && !io_ram_r_valid && cycles%3 != 0) begin
    io_ram_r_valid<=1; io_ram_r_payload_data<=ram_addr^32'ha5a5a5a5;
    io_ram_r_payload_id<=ram_rid; io_ram_r_payload_resp<=0; io_ram_r_payload_last<=r_left==0;
  end
  if(io_ram_r_valid && io_ram_r_ready) begin
    io_ram_r_valid<=0;
    if(r_left==0) r_active<=0;
    else begin r_left<=r_left-1; ram_addr<=ram_addr+4; end
  end
  if(io_ram_aw_valid && io_ram_aw_ready) begin
    if(io_ram_aw_payload_addr < 'h40000000 ||
       {1'b0,io_ram_aw_payload_addr} + (({25'd0,io_ram_aw_payload_len}+1)<<2) > 33'h040010000)
      $fatal(1,"private write escaped firewall");
    ram_writes<=ram_writes+1; w_active<=1; w_left<=io_ram_aw_payload_len; ram_wid<=io_ram_aw_payload_id;
  end
  if(io_ram_w_valid && io_ram_w_ready) begin
    if(io_ram_w_payload_last !== (w_left==0)) $fatal(1,"forwarded WLAST mismatch");
    if(w_left==0) begin
      w_active<=0; io_ram_b_valid<=1; io_ram_b_payload_id<=ram_wid; io_ram_b_payload_resp<=0;
    end else w_left<=w_left-1;
  end
  if(io_ram_b_valid && io_ram_b_ready) io_ram_b_valid<=0;
end

integer tests=0;
task check_read(input [31:0] address,input [7:0] len,input [2:0] size,input [1:0] burst,input lock,input [1:0] expected);
  integer i, before_count;
  reg [31:0] data;
  begin
    before_count=ram_reads;
    @(negedge clk); io_core_ar_payload_addr=address; io_core_ar_payload_len=len;
    io_core_ar_payload_size=size; io_core_ar_payload_burst=burst; io_core_ar_payload_lock=lock;
    io_core_ar_payload_id=1; io_core_ar_payload_prot=7; io_core_ar_valid=1;
    @(posedge clk); while(!io_core_ar_ready) @(posedge clk);
    @(negedge clk); io_core_ar_valid=0;
    for(i=0;i<=len;i=i+1) begin
      @(posedge clk); while(!io_core_r_valid) @(posedge clk);
      data=io_core_r_payload_data;
      if(io_core_r_payload_resp !== expected || io_core_r_payload_id !== 1 || io_core_r_payload_last !== (i==len))
        $fatal(1,"read response/framing addr %h beat %0d",address,i);
      if(expected==2 && data !== 0) $fatal(1,"denied read contains data");
      if(expected==0 && data !== ((address+4*i)^32'ha5a5a5a5)) $fatal(1,"allowed read data");
      repeat(2) begin @(posedge clk); if(!io_core_r_valid || io_core_r_payload_data !== data) $fatal(1,"R stall"); end
      @(negedge clk); io_core_r_ready=1;
      @(posedge clk); @(negedge clk); io_core_r_ready=0;
    end
    if(ram_reads-before_count !== (expected==0 ? 1:0)) $fatal(1,"denied AR forwarded");
    tests=tests+1;
  end
endtask
task send_aw(input [31:0] address,input [7:0] len,input [2:0] size,input [1:0] burst,input lock);
  begin
    repeat(3) @(negedge clk); // WVALID is asserted before AWVALID
    io_core_aw_payload_addr=address; io_core_aw_payload_len=len;
    io_core_aw_payload_size=size; io_core_aw_payload_burst=burst; io_core_aw_payload_lock=lock;
    io_core_aw_payload_id=1; io_core_aw_payload_prot=7; io_core_aw_valid=1;
    @(posedge clk); while(!io_core_aw_ready) @(posedge clk);
    @(negedge clk); io_core_aw_valid=0;
  end
endtask
task send_w(input [7:0] len);
  integer i;
  begin
    for(i=0;i<=len;i=i+1) begin
      @(negedge clk); io_core_w_valid=1; io_core_w_payload_data='hff00+i;
      io_core_w_payload_strb=15; io_core_w_payload_last=(i==len);
      @(posedge clk); while(!io_core_w_ready) @(posedge clk);
      @(negedge clk); io_core_w_valid=0;
    end
  end
endtask
task check_write(input [31:0] address,input [7:0] len,input [2:0] size,input [1:0] burst,input lock,input [1:0] expected);
  integer before_count;
  begin
    before_count=ram_writes;
    fork send_aw(address,len,size,burst,lock); send_w(len); join
    @(posedge clk); while(!io_core_b_valid) @(posedge clk);
    repeat(3) begin
      @(posedge clk);
      if(!io_core_b_valid || io_core_b_payload_resp !== expected || io_core_b_payload_id !== 1) $fatal(1,"B resp/stall");
    end
    @(negedge clk); io_core_b_ready=1;
    @(posedge clk); @(negedge clk); io_core_b_ready=0;
    if(ram_writes-before_count !== (expected==0 ? 1:0)) $fatal(1,"denied AW forwarded");
    tests=tests+1;
  end
endtask
initial begin
`include "firewall_init.svh"
  reset=1; repeat(5) @(negedge clk); reset=0;
  check_read('h40000000,0,2,1,0,0);
  check_read('h4000fff0,3,2,1,0,0); // last public byte
  check_read('h40010000,0,2,1,0,2);
  check_read('h40010000,255,2,1,0,2); // all 256 denial beats
  check_read('h4000fffc,1,2,1,0,2); // crossing private boundary
  check_read('hfffffffc,1,2,1,0,2); // overflow
  check_read('h3ffffffc,0,2,1,0,2);
  check_read('h40000001,0,2,1,0,2);
  check_read('h40000000,0,1,1,0,2); // unsupported narrow
  check_read('h40000000,3,2,2,0,2); // unsupported WRAP
  check_read('h40000000,3,2,0,0,2); // unsupported multibeat FIXED
  check_read('h40000000,0,2,0,0,0);
  check_read('h40000000,0,2,1,1,2); // exclusive access denied
  check_read('h40000ffc,1,2,1,0,2); // illegal 4KiB crossing
  check_write('h40000000,0,2,1,0,0);
  check_write('h4000fff0,3,2,1,0,0);
  check_write('h40010000,0,2,1,0,2);
  check_write('h40010000,255,2,1,0,2);
  check_write('h4000fffc,1,2,1,0,2);
  check_write('hfffffffc,1,2,1,0,2);
  check_write('h3ffffffc,0,2,1,0,2);
  check_write('h40000001,0,2,1,0,2);
  check_write('h40000000,0,1,1,0,2);
  check_write('h40000000,3,2,2,0,2);
  check_write('h40000000,0,2,1,1,2);
  check_write('h40000ffc,1,2,1,0,2);
  fork check_read('h40000000,7,2,1,0,0); check_write('h40000100,7,2,1,0,0); join
  fork check_read('h40010000,7,2,1,0,2); check_write('h40010000,7,2,1,0,2); join
  $display("PASS: firewall %0d transactions; bounds, overflow, 256-beat deny, stalls, W before AW, concurrent R/W",tests);
  $finish;
end
endmodule
