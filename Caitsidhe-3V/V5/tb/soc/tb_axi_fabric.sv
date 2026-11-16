`timescale 1ns/1ps
module tb_axi_fabric;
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
    caitsithe_axi_memory dut(
      .clk(clk),.resetn(rst_n),
      .awaddr(awaddr),.awvalid(awvalid),.awready(awready),
      .wdata(wdata),.wstrb(wstrb),.wvalid(wvalid),.wready(wready),
      .bresp(bresp),.bvalid(bvalid),.bready(bready),
      .araddr(araddr),.arvalid(arvalid),.arready(arready),
      .rdata(rdata),.rresp(rresp),.rvalid(rvalid),.rready(rready),
      .cmd_valid(cmd_valid),.cmd_ready(cmd_ready),.cmd_object_id(cmd_object_id),
      .cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
      .job_done(job_done),.job_error(job_error),.job_rejected(job_rejected),
      .result_length(result_length),.result_published(result_published)
    );
    always @(posedge clk)if(rst_n && cmd_valid && cmd_ready)cmd_count<=cmd_count+1;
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
      axi_write(32'h10000,32'haabbccdd,4'hf,0,0);
      axi_write(32'h10000,32'h11,4'h1,1,0);
      axi_write(32'h10000,32'h00220000,4'h4,2,0);
      axi_read(32'h10000,0,32'haa22cc11);
      axi_write(32'h10001,32'hffffffff,4'hf,0,2);
      axi_write(32'h10000,32'hffffffff,4'h0,0,0);
      axi_read(32'h10000,0,32'haa22cc11);
      axi_write(32'h1fffc,32'h12345678,4'hf,0,0);
      axi_read(32'h1fffc,0,32'h12345678);
      axi_write(32'h20000,1,4'hf,0,3);
      axi_read(32'h1000,3,0);
      axi_read(32'h20000,3,0);
      axi_write(32'h50000004,32'h55aa,4'hf,0,0);
      axi_read(32'h50000004,0,32'h55aa);
      axi_write(32'h50000004,1,4'h1,0,2);
      axi_read(32'h50000004,0,32'h55aa);
      axi_read(32'h50000014,2,0);
      axi_write(32'h50000014,1,4'hf,0,2);
      axi_write(32'h40000000,32'h1024,4'hf,1,0);
      axi_write(32'h40000004,0,4'hf,2,0);
      axi_write(32'h40000010,1,4'h1,0,2);
      axi_read(32'h40000000,2,0);
      axi_read(32'h40000014,0,0);
      axi_read(32'h40000114,3,0);
      if(cmd_count!=0)$fatal(1,"Fabric forwarded an invalid command");
      // Reset with an AW accepted but no W; no old address may survive reset.
      @(negedge clk);awaddr=32'h50000000;awvalid=1;
      do @(posedge clk);while(!awready);
      @(negedge clk);awvalid=0;rst_n=0;
      repeat(2)@(negedge clk);rst_n=1;
      axi_write(32'h10000,32'h55667788,4'hf,2,0);
      axi_read(32'h10000,0,32'h55667788);
      axi_read(32'h50000004,0,0);
      if(dut.sim_done)$fatal(1,"Partial transaction survived reset");
      $display("PASS FABRIC: independent AW/W, byte strobes, response backpressure, decode errors and partial reset");
      $finish;
    end
    always @(posedge clk) begin
      cycles <= cycles+1;
      if(cycles>3000)$fatal(1,"Fabric simulation timeout");
    end
endmodule
