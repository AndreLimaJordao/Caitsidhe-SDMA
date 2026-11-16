`timescale 1ns/1ps
module tb_axi_master;
 reg clk=0;always #5 clk=~clk;
 reg resetn=0,mem_valid=0;
 reg [31:0] mem_addr=0,mem_wdata=0;reg [3:0] mem_wstrb=0;
 wire mem_ready,fault;wire [31:0] mem_rdata;
 wire [31:0] awaddr,wdata,araddr;wire [3:0] wstrb;
 wire awvalid,wvalid,bready,arvalid,rready;
 reg awready=0,wready=0,bvalid=0,arready=0,rvalid=0;
 reg [1:0] bresp=0,rresp=0;reg [31:0] rdata=0;
 integer acknowledgements=0;
 picorv32_axi_master #(.TIMEOUT_CYCLES(32)) dut(.*);
 always @(posedge clk)if(resetn && mem_valid && mem_ready)acknowledgements<=acknowledgements+1;
 task automatic reset_master;
 begin
  @(negedge clk);resetn=0;mem_valid=0;awready=0;wready=0;bvalid=0;
  arready=0;rvalid=0;bresp=0;rresp=0;
  repeat(2)@(negedge clk);resetn=1;
 end endtask
 task automatic write_request(input bit aw_first,input [1:0] response);
 begin
  @(negedge clk);mem_addr=32'h40000008;mem_wdata=32'h12345678;
  mem_wstrb=4'hf;mem_valid=1;
  wait(awvalid && wvalid);
  @(negedge clk);awready=aw_first;wready=!aw_first;
  @(posedge clk);@(negedge clk);awready=0;wready=0;
  repeat(3)begin
   @(negedge clk);
   if(awaddr!==32'h40000008 || wdata!==32'h12345678 || wstrb!==4'hf ||
      (aw_first && (!wvalid || awvalid)) || (!aw_first && (!awvalid || wvalid)))
     $fatal(1,"Master did not retain the pending channel");
  end
  awready=!aw_first;wready=aw_first;
  @(posedge clk);@(negedge clk);awready=0;wready=0;
  wait(bready);@(negedge clk);bresp=response;bvalid=1;
  @(posedge clk);@(negedge clk);bvalid=0;
  if(response==0)begin
   if(!mem_ready || fault)$fatal(1,"Successful write not acknowledged");
   @(posedge clk);@(negedge clk);mem_valid=0;
  end else begin
   if(!fault || mem_ready)$fatal(1,"Write SLVERR did not halt master");
   mem_valid=0;
  end
 end endtask
 task automatic read_request(input [1:0] response);
 begin
  @(negedge clk);mem_addr=32'h10000;mem_wstrb=0;mem_valid=1;
  wait(arvalid);
  repeat(3)begin @(negedge clk);if(!arvalid || araddr!==32'h10000)$fatal(1,"AR changed under backpressure");end
  arready=1;@(posedge clk);@(negedge clk);arready=0;
  wait(rready);@(negedge clk);rdata=32'hdeadbeef;rresp=response;rvalid=1;
  @(posedge clk);@(negedge clk);rvalid=0;
  if(response==0)begin
   if(!mem_ready || mem_rdata!==32'hdeadbeef || fault)$fatal(1,"Read result mismatch");
   @(posedge clk);@(negedge clk);mem_valid=0;
  end else begin
   if(!fault || mem_ready)$fatal(1,"Read DECERR did not halt master");
   mem_valid=0;
  end
 end endtask
 initial begin
  reset_master();
  write_request(0,0);write_request(1,0);read_request(0);
  if(acknowledgements!=3)$fatal(1,"Duplicate/missing native completion");
  write_request(0,2);
  repeat(3)begin @(negedge clk);if(!fault || awvalid || wvalid || arvalid || mem_ready)$fatal(1,"Fault not sticky");end
  reset_master();read_request(3);
  reset_master();
  @(negedge clk);mem_addr=32'h40000010;mem_wdata=1;mem_wstrb=4'hf;mem_valid=1;
  wait(fault);
  if(mem_ready || awvalid || wvalid || arvalid)$fatal(1,"Timeout did not halt channels");
  reset_master();read_request(0);
  if(acknowledgements!=4)$fatal(1,"Fault recovery completion count");
  $display("PASS MASTER: AW/W independence, read backpressure, SLVERR/DECERR, timeout and reset recovery");
  $finish;
 end
 initial begin #20000;$fatal(1,"Master test timeout");end
endmodule
