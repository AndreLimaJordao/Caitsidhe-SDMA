`timescale 1ns/1ps
module tb_locked_execution;
import caitsithe_pkg::*;
reg clk=0;always #5 clk=~clk;
reg rst_n=0,cmd_valid=0,provision_valid=0,rsp_ready=0;
reg [63:0] cmd_object_id=64'h1024;
reg [31:0] cmd_operation=OP_INTERNAL_COPY,cmd_dst_addr=32'h1200;
reg [0:0] provision_slot=0;
object_entry_t provision_entry;
wire cmd_ready,provision_ready,rsp_valid,rsp_allow,lock_active;
wire [63:0] lock_object_id;
wire [2:0] rsp_error;
execution_plan_t rsp_plan;
wire mem_arvalid,mem_rready;wire [31:0] mem_araddr;
reg mem_arready=1,mem_rvalid=0;reg [31:0] mem_rdata=0;reg [1:0] mem_rresp=0;
reg [7:0] mem [0:255];
reg writer_quiescent=1,wr_valid=0,mem_wr_ready=1,job_done=0,job_abort=0;
reg [31:0] wr_addr=0,wr_bytes=0;
wire wr_ready,wr_denied,mem_wr_valid;
wire [255:0] key=256'h1f1e1d1c1b1a191817161514131211100f0e0d0c0b0a09080706050403020100;
locked_execution_top #(.OBJECT_COUNT(1)) dut(
 .clk(clk),.rst_n(rst_n),.cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
 .cmd_object_id(cmd_object_id),.cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
 .provision_valid(provision_valid),.provision_ready(provision_ready),
 .provision_slot(provision_slot),.provision_entry(provision_entry),
 .mem_arvalid(mem_arvalid),.mem_arready(mem_arready),.mem_araddr(mem_araddr),
 .mem_rvalid(mem_rvalid),.mem_rready(mem_rready),.mem_rdata(mem_rdata),.mem_rresp(mem_rresp),
 .trusted_mac_key(key),.authority_operations(32'h1),.authority_routes(32'h1),
 .authority_key_policy_id(32'h0),.authority_destination_ok(1'b1),
 .authority_declassify_ok(1'b0),
 .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_allow(rsp_allow),
 .rsp_error(rsp_error),.rsp_plan(rsp_plan),
 .job_done(job_done),.job_abort(job_abort),
 .lock_active(lock_active),.lock_object_id(lock_object_id),
 .writer_quiescent(writer_quiescent),.wr_valid(wr_valid),.wr_ready(wr_ready),
 .wr_addr(wr_addr),.wr_bytes(wr_bytes),.wr_denied(wr_denied),
 .mem_wr_valid(mem_wr_valid),.mem_wr_ready(mem_wr_ready));
// Single outstanding AXI-like read response, same model as OBJECT_VERIFICATION.
always @(posedge clk or negedge rst_n) begin
 if(!rst_n) begin mem_rvalid<=0;mem_rdata<=0;mem_rresp<=0;end
 else begin
  if(mem_rvalid && mem_rready) mem_rvalid<=0;
  if(mem_arvalid && mem_arready) begin
   if(mem_rvalid) $fatal(1,"overlapping reads");
   if(mem_araddr<32'h1000 || mem_araddr>32'h10fc) $fatal(1,"out-of-range read");
   mem_rvalid<=1;
   mem_rdata<={mem[mem_araddr-32'h1000+3],mem[mem_araddr-32'h1000+2],
               mem[mem_araddr-32'h1000+1],mem[mem_araddr-32'h1000]};
   mem_rresp<=0;
  end
 end
end
task automatic try_write(input [31:0] addr,input [31:0] bytes,input bit expect_deny);
 begin
  @(negedge clk);wr_addr=addr;wr_bytes=bytes;wr_valid=1;
  #1;
  if(wr_ready!==1'b1) $fatal(1,"write admission stalled unexpectedly addr=%h",addr);
  if(wr_denied!==expect_deny) $fatal(1,"write deny mismatch addr=%h deny=%b expected=%b",addr,wr_denied,expect_deny);
  if(mem_wr_valid===expect_deny) $fatal(1,"write gate forwarded incorrect transaction");
  @(posedge clk);
  @(negedge clk);wr_valid=0;
 end
endtask
task automatic command_begin;
 begin
  @(negedge clk);cmd_valid=1;
  @(posedge clk);if(!cmd_ready) $fatal(1,"command not ready");
  @(negedge clk);cmd_valid=0;
 end
endtask
task automatic wait_response(input bit expected);
 begin
  wait(rsp_valid);
  if(rsp_allow!==expected) $fatal(1,"plan mismatch allow=%b expected=%b err=%d",rsp_allow,expected,rsp_error);
  if(!lock_active) $fatal(1,"object unlocked before plan decision consumed");
  if(expected && rsp_plan.object_id!=64'h1024) $fatal(1,"wrong plan id");
  @(negedge clk);rsp_ready=1;
  @(negedge clk);rsp_ready=0;
 end
endtask
task automatic finish_job(input bit abort_it);
 begin
  @(negedge clk);if(abort_it) job_abort=1;else job_done=1;
  @(negedge clk);job_abort=0;job_done=0;
  wait(!lock_active);
  repeat(3) @(negedge clk);
 end
endtask
initial begin
 for(integer i=0;i<256;i=i+1) mem[i]=0;
 $readmemh("tb/fixtures/verified_object.mem",mem,0,139);
 provision_entry='0;provision_entry.valid=1;provision_entry.state=OBJ_SEALED;
 provision_entry.object_id=64'h1024;provision_entry.object_version=7;
 provision_entry.header_addr=32'h1000;provision_entry.payload_addr=32'h1080;
 provision_entry.payload_bytes=8;provision_entry.policy_id=3;
 provision_entry.classification=LABEL_CONFIDENTIAL;
 repeat(3) @(negedge clk);rst_n=1;
 @(negedge clk);provision_valid=1;
 @(negedge clk);provision_valid=0;
 // The writer arbiter must drain outstanding writes before taking lock.
 writer_quiescent=0;
 command_begin();
 repeat(4) @(negedge clk);
 if(lock_active) $fatal(1,"lock acquired with outstanding writer");
 writer_quiescent=1;
 wait(lock_active);
 if(lock_object_id!=64'h1024) $fatal(1,"wrong lock id");
 // Check overlaps while OBJECT_VERIFICATION is verifying, including partial writes.
 try_write(32'h1000,4,1);    // header
 try_write(32'h107f,2,1);    // crosses into payload
 try_write(32'h1084,4,1);    // payload
 try_write(32'h1088,4,0);    // immediately outside
 wait_response(1);
 // Even after verification and approval the lock remains until job done.
 try_write(32'h1080,1,1);
 if(!lock_active) $fatal(1,"lock prematurely dropped");
 finish_job(0);
 try_write(32'h1080,1,0);
 // Abort path must also unlock and accept a subsequent job.
 command_begin();wait(lock_active);wait_response(1);
 try_write(32'h1004,4,1);
 finish_job(1);
 // Changed payload prior to verify => failure, but lock still enforced.
 mem[128]=mem[128]^8'h01;
 command_begin();wait(lock_active);
 try_write(32'h1080,4,1);
 wait_response(0);
 wait(!lock_active);
 mem[128]=mem[128]^8'h01;
 repeat(3) @(negedge clk);
 command_begin();wait(lock_active);wait_response(1);finish_job(0);
 $display("PASS: LOCKED_EXECUTION lock-before-verify, write confinement, abort, auth failure recovery");
 $finish;
end
initial begin #2000000;$fatal(1,"LOCKED_EXECUTION timeout state=%d lock=%b ctrl=%d auth=%d",dut.state,lock_active,dut.controller.state,dut.auth.st);end
endmodule
