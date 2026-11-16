`timescale 1ns/1ps
module tb_verified_control;
import caitsithe_pkg::*;
reg clk=0;always #5 clk=~clk;
reg rst_n=0,cmd_valid=0,provision_valid=0,rsp_ready=0;
reg [63:0] cmd_object_id=64'h1024;
reg [31:0] cmd_operation=OP_INTERNAL_COPY,cmd_dst_addr=32'h1200;
reg [0:0] provision_slot=0;
object_entry_t provision_entry;
wire cmd_ready,provision_ready,rsp_valid,rsp_allow;
wire [2:0] rsp_error;
execution_plan_t rsp_plan;
wire mem_arvalid,mem_rready;
wire [31:0] mem_araddr;
reg mem_arready=1,mem_rvalid=0;
reg [31:0] mem_rdata=0;reg [1:0] mem_rresp=0;
reg [7:0] mem [0:255];
reg [31:0] queued_addr;
reg inject_read_error=0;
wire [255:0] key = 256'h1f1e1d1c1b1a191817161514131211100f0e0d0c0b0a09080706050403020100;
verified_control_top #(.OBJECT_COUNT(1)) dut(
 .clk(clk),.rst_n(rst_n),.cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
 .cmd_object_id(cmd_object_id),.cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
 .provision_valid(provision_valid),.provision_ready(provision_ready),
 .provision_slot(provision_slot),.provision_entry(provision_entry),
 .mem_arvalid(mem_arvalid),.mem_arready(mem_arready),.mem_araddr(mem_araddr),
 .mem_rvalid(mem_rvalid),.mem_rready(mem_rready),.mem_rdata(mem_rdata),.mem_rresp(mem_rresp),
 .trusted_mac_key(key),
 .authority_operations(32'h1),.authority_routes(32'h1),
 .authority_key_policy_id(32'h0),.authority_destination_ok(1'b1),
 .authority_declassify_ok(1'b0),
 .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_allow(rsp_allow),
 .rsp_error(rsp_error),.rsp_plan(rsp_plan));
// Fixed one-cycle response model, one read outstanding; address relative to 0x1000.
always @(posedge clk or negedge rst_n) begin
 if(!rst_n) begin mem_rvalid<=0;mem_rdata<=0;mem_rresp<=0;end
 else begin
  if(mem_rvalid && mem_rready) mem_rvalid<=0;
  if(mem_arvalid && mem_arready) begin
   if(mem_rvalid) $fatal(1,"unexpected concurrent reads");
   mem_rvalid<=1;
   if(mem_araddr<32'h1000 || mem_araddr>32'h10ff) $fatal(1,"out of test RAM");
   mem_rdata<={mem[mem_araddr-32'h1000+3],mem[mem_araddr-32'h1000+2],mem[mem_araddr-32'h1000+1],mem[mem_araddr-32'h1000]};
   mem_rresp<=inject_read_error && mem_araddr==32'h1080 ? 2'b10 : 2'b00;
  end
 end
end
task automatic submit(input bit expect_allow);
 begin
  @(negedge clk);cmd_valid=1;
  @(posedge clk);if(!cmd_ready) $fatal(1,"cmd not ready");
  @(negedge clk);cmd_valid=0;
  wait(rsp_valid);
  if(rsp_allow!==expect_allow) $fatal(1,"OBJECT_VERIFICATION allow mismatch got=%b expected=%b err=%d",rsp_allow,expect_allow,rsp_error);
  if(!expect_allow && rsp_error!==3'd3) $fatal(1,"expected verify error got %d",rsp_error);
  if(expect_allow && rsp_plan.object_id!=64'h1024) $fatal(1,"wrong plan id");
  repeat(2) @(posedge clk);
  if(!rsp_valid) $fatal(1,"response lost during stall");
  @(negedge clk);rsp_ready=1;
  @(negedge clk);rsp_ready=0;
 end
endtask
initial begin
 $readmemh("tb/fixtures/verified_object.mem",mem,0,139);
 provision_entry='0;provision_entry.valid=1;provision_entry.state=OBJ_SEALED;
 provision_entry.object_id=64'h1024;provision_entry.object_version=7;
 provision_entry.header_addr=32'h1000;provision_entry.payload_addr=32'h1080;
 provision_entry.payload_bytes=8;provision_entry.policy_id=3;
 provision_entry.classification=LABEL_CONFIDENTIAL;
 repeat(3) @(negedge clk);rst_n=1;
 @(negedge clk);provision_valid=1;
 @(negedge clk);provision_valid=0;
 submit(1);
 mem[128]=mem[128]^8'h01; submit(0);mem[128]=mem[128]^8'h01;
 mem[40]=mem[40]^8'h01; submit(0);mem[40]=mem[40]^8'h01;
 inject_read_error=1;submit(0);inject_read_error=0;
 submit(1);
 $display("PASS: OBJECT_VERIFICATION trusted memory reader, SHA payload, MAC/index gate, tamper and read error");$finish;
end
initial begin #1000000;$fatal(1,"OBJECT_VERIFICATION integrated timeout ctrl=%d verifier=%d reader=%d sha=%d",dut.controller.state,dut.auth.st,dut.auth.reader.st,dut.auth.reader.sha.st);end
endmodule
