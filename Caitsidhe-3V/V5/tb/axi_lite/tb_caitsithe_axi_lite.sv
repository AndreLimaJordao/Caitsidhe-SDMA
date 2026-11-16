`timescale 1ns/1ps
module tb_caitsithe_axi_lite #(
    parameter [31:0] BASE_ADDR=32'h4000_0000
);
    reg clk=0; always #5 clk=~clk;
    reg rst_n=0;
    reg [31:0] awaddr=0,wdata=0,araddr=0;
    reg [3:0] wstrb=4'hf;
    reg awvalid=0,wvalid=0,arvalid=0,bready=0,rready=0;
    wire awready,wready,arready,bvalid,rvalid;
    wire [1:0] bresp,rresp;
    wire [31:0] rdata;
    reg cmd_ready=1, job_done=0,job_error=0,job_rejected=0, result_published=0;
    reg [31:0] result_length=0;
    wire cmd_valid;
    wire [63:0] cmd_object_id;
    wire [31:0] cmd_operation,cmd_dst_addr;
    integer cmd_count=0, cycles=0;
    caitsithe_axi_lite #(.BASE_ADDR(BASE_ADDR)) dut(
      .aclk(clk),.aresetn(rst_n),
      .s_axi_awaddr(awaddr),.s_axi_awvalid(awvalid),.s_axi_awready(awready),
      .s_axi_wdata(wdata),.s_axi_wstrb(wstrb),.s_axi_wvalid(wvalid),.s_axi_wready(wready),
      .s_axi_bresp(bresp),.s_axi_bvalid(bvalid),.s_axi_bready(bready),
      .s_axi_araddr(araddr),.s_axi_arvalid(arvalid),.s_axi_arready(arready),
      .s_axi_rdata(rdata),.s_axi_rresp(rresp),.s_axi_rvalid(rvalid),.s_axi_rready(rready),
      .cmd_valid(cmd_valid),.cmd_ready(cmd_ready),.cmd_object_id(cmd_object_id),
      .cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
      .job_done(job_done),.job_error(job_error),.job_rejected(job_rejected),
      .result_length(result_length),.result_published(result_published)
    );
    always @(posedge clk) if(rst_n && cmd_valid && cmd_ready) begin
      cmd_count <= cmd_count+1;
      if(cmd_object_id!==64'h00000001_00001024 || cmd_operation!==32'd2 || cmd_dst_addr!==32'h3000)
        $fatal(1,"command payload mismatch");
    end
    // Initiate an independent AXI AW and W, each can arrive first.
    task automatic axi_write(input [31:0] a,input [31:0] d,input [3:0] st,
                             input integer order,input [1:0] expected);
      reg aw_done,w_done;
      begin
        aw_done=0;w_done=0;
        @(negedge clk);awaddr=a;wdata=d;wstrb=st;
        awvalid=(order!=2);wvalid=(order!=1);
        while (!aw_done || !w_done) begin
          @(posedge clk);
          if(awvalid && awready)aw_done=1;
          if(wvalid && wready)w_done=1;
          @(negedge clk);
          if(aw_done)awvalid=0;
          if(w_done)wvalid=0;
          if(order==1 && aw_done && !w_done)wvalid=1;
          if(order==2 && w_done && !aw_done)awvalid=1;
        end
        bready=0;
        while(!bvalid) @(negedge clk);
        if(bresp!==expected)$fatal(1,"write response addr=%h got=%b expected=%b",a,bresp,expected);
        repeat(2)begin @(posedge clk);if(!bvalid)$fatal(1,"BVALID lost under backpressure");end
        @(negedge clk);bready=1;
        @(posedge clk);
        @(negedge clk);bready=0;
      end
    endtask
    task automatic axi_read(input [31:0] a,input [1:0] expected,
                            input [31:0] d);
      begin
        @(negedge clk);araddr=a;arvalid=1;
        do @(posedge clk); while(!arready);
        @(negedge clk);arvalid=0;
        while(!rvalid)@(negedge clk);
        if(rresp!==expected || rdata!==d)
          $fatal(1,"read addr=%h got resp=%h data=%h expect resp=%h data=%h",a,rresp,rdata,expected,d);
        repeat(2)begin @(posedge clk);if(!rvalid)$fatal(1,"RVALID lost under backpressure");end
        @(negedge clk);rready=1;
        @(posedge clk);
        @(negedge clk);rready=0;
      end
    endtask
    initial begin
      repeat(5)@(negedge clk);rst_n=1;
      axi_write((BASE_ADDR + 32'h00),32'h1024,4'hf,0,2'b00);
      axi_write((BASE_ADDR + 32'h04),32'h1,4'hf,1,2'b00);
      axi_write((BASE_ADDR + 32'h08),32'h2,4'hf,2,2'b00);
      axi_write((BASE_ADDR + 32'h0c),32'h3000,4'hf,0,2'b00);
      axi_read((BASE_ADDR + 32'h14),2'b00,0);
      axi_read((BASE_ADDR + 32'h18),2'b00,0);
      // No command for masked write, invalid offset, or foreign address.
      axi_write((BASE_ADDR + 32'h10),32'h1,4'h1,0,2'b10);
      axi_write((BASE_ADDR + 32'h10),32'h1,4'h0,0,2'b10);
      axi_write((BASE_ADDR + 32'h14),32'h1,4'hf,0,2'b10);
      axi_write((BASE_ADDR + 32'h01),32'h1,4'hf,0,2'b10);
      axi_write((BASE_ADDR + 32'h1c),32'h1,4'hf,0,2'b10);
      axi_write(32'h50000010,32'h1,4'hf,0,2'b10);
      axi_read((BASE_ADDR + 32'h00),2'b10,0);
      axi_read(32'h50000014,2'b10,0);
      axi_read((BASE_ADDR + 32'h15),2'b10,0);
      if(cmd_count!=0)$fatal(1,"invalid writes triggered command");
      // Ready held low: write must wait and cmd must not be accepted.
      cmd_ready=0;
      fork
        begin axi_write((BASE_ADDR + 32'h10),32'h1,4'hf,0,2'b00); end
        begin
          repeat(8)@(negedge clk);
          if(cmd_count!=0 || !cmd_valid || bvalid)
            $fatal(1,"doorbell did not wait for command-ready");
          cmd_ready=1;
        end
      join
      if(cmd_count!=1)$fatal(1,"expected exactly one command, got %0d",cmd_count);
      @(negedge clk);job_done=1;result_published=1;result_length=8;
      @(negedge clk);job_done=0;
      axi_read((BASE_ADDR + 32'h14),2'b00,1);
      axi_read((BASE_ADDR + 32'h18),2'b00,8);
      axi_write((BASE_ADDR + 32'h10),32'h1,4'hf,0,2'b00);
      axi_read((BASE_ADDR + 32'h14),2'b00,0);
      if(cmd_count!=2)$fatal(1,"expected second command");
      @(negedge clk);job_rejected=1;
      @(negedge clk);job_rejected=0;
      axi_read((BASE_ADDR + 32'h14),2'b00,4);
      @(negedge clk);job_error=1;
      @(negedge clk);job_error=0;
      axi_read((BASE_ADDR + 32'h14),2'b00,6);
      $display("PASS AXI_LITE: AXI4-Lite MMIO, independent AW/W, backpressure, errors, commands, status");
      $finish;
    end
    always @(posedge clk) begin
      cycles <= cycles+1;
      if(cycles>3000)$fatal(1,"AXI_LITE simulation timeout");
    end
endmodule
