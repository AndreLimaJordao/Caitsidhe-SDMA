`timescale 1ns/1ps
module tb_policy;
  import caitsithe_pkg::*;
  logic clk=0; always #5 clk=~clk;
  logic rst_n=0, lookup_valid=0, rsp_ready=1, provision_valid=0;
  logic lookup_ready,rsp_valid,rsp_found,provision_ready;
  logic [63:0] lookup_id=0;
  logic [1:0] provision_slot=0;
  object_entry_t provision_entry,rsp_entry;
  object_header_t hdr;
  execution_plan_t plan;
  logic decision_allow,decision_valid,request_valid=0;
  logic [31:0] reqop=OP_ENCRYPT_EXPORT;
  logic dest_allowed=1, declass_allowed=1, auth_object=1;
  // Icarus may infer a 1-bit context for an inline parameter OR expression.
  // Drive the 32-bit authority grant from a typed signal.
  localparam logic [31:0] AUTHORITY_OPS = OP_INTERNAL_COPY | OP_ENCRYPT_EXPORT;
  wire [31:0] authority_ops = AUTHORITY_OPS;
  caitsithe_object_index #(.OBJECT_COUNT(4)) idx (
    .clk(clk),.rst_n(rst_n),.lookup_valid(lookup_valid),.lookup_ready(lookup_ready),
    .lookup_id(lookup_id),.rsp_valid(rsp_valid),.rsp_ready(rsp_ready),
    .rsp_found(rsp_found),.rsp_entry(rsp_entry),
    .provision_valid(provision_valid),.provision_ready(provision_ready),
    .provision_slot(provision_slot),.provision_entry(provision_entry));
  object_policy_engine policy (
    .request_valid(request_valid),.request_ready(),.request_job_id(16'd7),
    .request_operation(reqop),.request_dst_addr(32'h2000),
    .header(hdr),.entry(rsp_entry),.authenticated_object(auth_object),
    .authority_operations(authority_ops),
    .authority_routes(32'h3),.authorized_key_policy_id(32'd9),
    .destination_authorized(dest_allowed),.declassify_authorized(declass_allowed),
    .decision_valid(decision_valid),.decision_ready(1'b1),
    .decision_allow(decision_allow),.decision_plan(plan));
  initial begin
    provision_entry='0; hdr='0;
    repeat(2) @(negedge clk); rst_n=1;
    provision_entry.valid=1;
    provision_entry.state=OBJ_SEALED;
    provision_entry.object_id=64'h1024;
    provision_entry.object_version=1;
    provision_entry.header_addr=32'h8000_0000;
    provision_entry.payload_addr=32'h8000_0080;
    provision_entry.payload_bytes=64;
    provision_entry.policy_id=3;
    provision_entry.classification=LABEL_CONFIDENTIAL;
    provision_valid=1;
    @(negedge clk); provision_valid=0;
    lookup_id=64'h1024; lookup_valid=1;
    @(negedge clk); lookup_valid=0;
    #1;
    if (!rsp_valid || !rsp_found) $fatal(1,"lookup failed");
    hdr.object_id=64'h1024;
    hdr.object_version=1;
    hdr.payload_length=64;
    hdr.policy_id=3;
    hdr.key_policy_id=9;
    hdr.allowed_operations=OP_ENCRYPT_EXPORT|OP_INTERNAL_COPY;
    hdr.allowed_routes=32'h3;
    request_valid=1; #1;
    if (!decision_allow || plan.route != ROUTE_ENCRYPT) $fatal(1,"encrypt should pass");
    declass_allowed=0; #1;
    if (decision_allow) $fatal(1,"export bypassed declassification");
    declass_allowed=1; auth_object=0; #1;
    if (decision_allow) $fatal(1,"unauthenticated header accepted");
    auth_object=1; reqop=OP_ORACLE_COMPARE; #1;
    if (decision_allow) $fatal(1,"unauthorized oracle accepted");
    $display("PASS: index lookup + policy allow/deny"); $finish;
  end
endmodule
