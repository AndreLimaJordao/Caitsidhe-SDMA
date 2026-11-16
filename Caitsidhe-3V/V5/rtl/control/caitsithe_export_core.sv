`timescale 1ns/1ps
// Canonical EXPORT_CORE simulation/integration top.
// Intentional thin facade over the OBJECT_EXPORT datapath: no duplicated security FSM.
// WARNING: trusted_* and provision_* ports MUST NOT be exposed to an
// untrusted CPU on a physical design. No interconnect-wide AXI firewall yet.
module caitsithe_export_core import caitsithe_pkg::*; #(
 parameter integer OBJECT_COUNT=1, MAX_PAYLOAD=256,
 parameter integer ENFORCE_SOURCE_TAGS=0,
 parameter integer READ_AW=(MAX_PAYLOAD<=2 ? 1 : $clog2(MAX_PAYLOAD))
)(
 input wire clk,rst_n,
 input wire cmd_valid,output wire cmd_ready,
 input wire [63:0] cmd_object_id,
 input wire [31:0] cmd_operation,cmd_dst_addr,
 input wire provision_valid,output wire provision_ready,
 input wire [(OBJECT_COUNT<=1?1:$clog2(OBJECT_COUNT))-1:0] provision_slot,
 input object_entry_t provision_entry,
 input wire [255:0] trusted_mac_key,
 input wire [31:0] authority_operations,authority_routes,authority_key_policy_id,
 input wire authority_destination_ok,authority_declassify_ok,
 output wire verify_arvalid,input wire verify_arready,output wire [31:0] verify_araddr,
 input wire verify_rvalid,output wire verify_rready,
 input wire [31:0] verify_rdata,input wire [1:0] verify_rresp,
 output wire source_arvalid,input wire source_arready,output wire [31:0] source_araddr,
 output wire [7:0] source_arlen,output wire [2:0] source_arsize,
 output wire [1:0] source_arburst,
 input wire source_rvalid,output wire source_rready,
 input wire [31:0] source_rdata,input wire [1:0] source_rresp,input wire source_rlast,
 // GUARDED_EXPORT trusted tag attached to each source AXI R beat, never CPU supplied.
 input wire source_tag_valid,input wire [1:0] source_tag,
 input wire writer_quiescent,
 input wire wr_valid,output wire wr_ready,input wire [31:0] wr_addr,wr_bytes,
 output wire wr_denied,output wire mem_wr_valid,input wire mem_wr_ready,
 input wire crypto_provision_valid,crypto_provision_slot,
 input wire [255:0] crypto_provision_key,input wire [95:0] crypto_nonce_seed,
 output wire crypto_provision_ready,
 input wire trusted_clear,
 input wire [READ_AW-1:0] read_index,
 output wire read_valid,output wire [7:0] read_data,
 output wire result_published,output wire [127:0] result_tag,
 output wire [95:0] result_nonce,
 output wire [31:0] result_addr,result_length,
 output wire [63:0] result_object_id,
 output wire lock_active,output wire busy,
 output wire job_done,job_error,job_rejected,output wire [2:0] reject_reason
);
  wire [31:0] guarded_rdata;
  wire [1:0] guarded_rresp;
  wire guarded_rvalid,guarded_rlast;
  generate if (ENFORCE_SOURCE_TAGS) begin : g_tag_guard
    tagged_read_guard #(.REQUIRED_TAG(LABEL_CONFIDENTIAL)) tag_guard (
      .in_valid(source_rvalid),.in_ready(source_rready),
      .in_data(source_rdata),.in_resp(source_rresp),.in_last(source_rlast),
      .tag_valid(source_tag_valid),.tag(source_tag),
      .out_valid(guarded_rvalid),.out_ready(),
      .out_data(guarded_rdata),.out_resp(guarded_rresp),
      .out_last(guarded_rlast),.tag_violation()
    );
  end else begin : g_legacy
    assign guarded_rdata=source_rdata;
    assign guarded_rresp=source_rresp;
    assign guarded_rvalid=source_rvalid;
    assign guarded_rlast=source_rlast;
  end endgenerate
  object_export_top #(
    .OBJECT_COUNT(OBJECT_COUNT),
    .MAX_PAYLOAD(MAX_PAYLOAD),
    .READ_AW(READ_AW)
  ) implementation (
    .clk(clk),.rst_n(rst_n),.cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
    .cmd_object_id(cmd_object_id),.cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
    .provision_valid(provision_valid),.provision_ready(provision_ready),
    .provision_slot(provision_slot),.provision_entry(provision_entry),
    .trusted_mac_key(trusted_mac_key),.authority_operations(authority_operations),
    .authority_routes(authority_routes),.authority_key_policy_id(authority_key_policy_id),
    .authority_destination_ok(authority_destination_ok),.authority_declassify_ok(authority_declassify_ok),
    .verify_arvalid(verify_arvalid),.verify_arready(verify_arready),.verify_araddr(verify_araddr),
    .verify_rvalid(verify_rvalid),.verify_rready(verify_rready),
    .verify_rdata(verify_rdata),.verify_rresp(verify_rresp),
    .source_arvalid(source_arvalid),.source_arready(source_arready),
    .source_araddr(source_araddr),.source_arlen(source_arlen),
    .source_arsize(source_arsize),.source_arburst(source_arburst),
    .source_rvalid(guarded_rvalid),.source_rready(source_rready),
    .source_rdata(guarded_rdata),.source_rresp(guarded_rresp),.source_rlast(guarded_rlast),
    .writer_quiescent(writer_quiescent),.wr_valid(wr_valid),.wr_ready(wr_ready),
    .wr_addr(wr_addr),.wr_bytes(wr_bytes),.wr_denied(wr_denied),
    .mem_wr_valid(mem_wr_valid),.mem_wr_ready(mem_wr_ready),
    .crypto_provision_valid(crypto_provision_valid),.crypto_provision_slot(crypto_provision_slot),
    .crypto_provision_key(crypto_provision_key),.crypto_nonce_seed(crypto_nonce_seed),
    .crypto_provision_ready(crypto_provision_ready),
    .trusted_clear(trusted_clear),.read_index(read_index),
    .read_valid(read_valid),.read_data(read_data),
    .result_published(result_published),.result_tag(result_tag),.result_nonce(result_nonce),
    .result_addr(result_addr),.result_length(result_length),
    .result_object_id(result_object_id),.lock_active(lock_active),.busy(busy),
    .job_done(job_done),.job_error(job_error),.job_rejected(job_rejected),
    .reject_reason(reject_reason)
  );
endmodule
