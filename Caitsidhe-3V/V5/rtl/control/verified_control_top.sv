// OBJECT_AUTH integration adapter: POLICY_CONTROL object lookup -> trusted SOF authenticator.
// The trusted header and payload digest verification are provided by a
// protected memory reader / hash checker NOT implemented in this milestone.
// This module must NOT expose its trusted_* inputs as CPU AXI-Lite registers.
module verified_control_top import caitsithe_pkg::*; #(
  parameter int OBJECT_COUNT=64
)(
  input logic clk, rst_n,
  input logic cmd_valid,
  output logic cmd_ready,
  input logic [63:0] cmd_object_id,
  input logic [31:0] cmd_operation, cmd_dst_addr,
  input logic provision_valid,
  output logic provision_ready,
  input logic [(OBJECT_COUNT<=1 ? 1 : $clog2(OBJECT_COUNT))-1:0] provision_slot,
  input object_entry_t provision_entry,
  // Read-only trusted memory port behind the Memory Guard.
  output wire mem_arvalid,
  input wire mem_arready,
  output wire [31:0] mem_araddr,
  input wire mem_rvalid,
  output wire mem_rready,
  input wire [31:0] mem_rdata,
  input wire [1:0] mem_rresp,
  input logic [255:0] trusted_mac_key,
  // Authority grants from protected store (not from file or CPU).
  input logic [31:0] authority_operations, authority_routes,
  input logic [31:0] authority_key_policy_id,
  input logic authority_destination_ok, authority_declassify_ok,
  output logic rsp_valid,
  input logic rsp_ready,
  output logic rsp_allow,
  output logic [2:0] rsp_error,
  output execution_plan_t rsp_plan
);
  wire verify_valid,verify_ready,verified_valid,verified_ready,verified_ok;
  wire [3:0] auth_error;
  object_entry_t verify_entry;
  object_header_t authenticated_header;
  wire auth_req_ready;
  assign verify_ready=auth_req_ready;
  execution_controller #(.OBJECT_COUNT(OBJECT_COUNT)) controller (
    .clk(clk),.rst_n(rst_n),.cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
    .cmd_object_id(cmd_object_id),.cmd_operation(cmd_operation),
    .cmd_dst_addr(cmd_dst_addr),.provision_valid(provision_valid),
    .provision_ready(provision_ready),.provision_slot(provision_slot),
    .provision_entry(provision_entry),
    .verify_valid(verify_valid),.verify_ready(verify_ready),.verify_entry(verify_entry),
    .verified_valid(verified_valid),.verified_ready(verified_ready),
    .verified_ok(verified_ok),.verified_header(authenticated_header),
    .verified_authority_operations(authority_operations),
    .verified_authority_routes(authority_routes),
    .verified_key_policy_id(authority_key_policy_id),
    .verified_destination_authorized(authority_destination_ok),
    .verified_declassify_authorized(authority_declassify_ok),
    .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_allow(rsp_allow),
    .rsp_error(rsp_error),.rsp_plan(rsp_plan)
  );
  object_verifier auth (
    .clk(clk),.rst_n(rst_n),
    .req_valid(verify_valid),.req_ready(auth_req_ready),
    .req_entry(verify_entry),.trusted_mac_key(trusted_mac_key),
    .mem_arvalid(mem_arvalid),.mem_arready(mem_arready),.mem_araddr(mem_araddr),
    .mem_rvalid(mem_rvalid),.mem_rready(mem_rready),.mem_rdata(mem_rdata),.mem_rresp(mem_rresp),
    .rsp_valid(verified_valid),.rsp_ready(verified_ready),
    .rsp_ok(verified_ok),.rsp_error(auth_error),.rsp_header(authenticated_header)
  );
endmodule
