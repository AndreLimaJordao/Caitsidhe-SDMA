`timescale 1ns/1ps
// STAGED_EXPORT assembles POLICY_EXPORT encryption and the protected result bank.
// NOTE: AAD/plaintext still enter from a trusted source interface, not the
// locked LOCKED_DMA DMA. All memory masters must be physically excluded from the
// staging bank except the guarded public aperture.
module staged_export_top import caitsithe_pkg::*; #(
    parameter integer MAX_AAD=128,
    parameter integer MAX_PAYLOAD=256,
    parameter integer ADDR_W=(MAX_PAYLOAD<=2 ? 1 : $clog2(MAX_PAYLOAD))
)(
    input wire clk,rst_n,
    input wire plan_valid,output wire plan_ready,input execution_plan_t plan,
    input wire trusted_export_grant,
    input wire [31:0] authorized_key_policy_id,export_base,
    input wire [32:0] export_limit,
    input wire abort,
    input wire provision_valid,provision_slot,
    input wire [255:0] provision_key,
    input wire [95:0] provision_nonce_seed,
    output wire provision_ready,
    input wire [15:0] aad_length,
    input wire aad_valid, output wire aad_ready,input wire [7:0] aad_data,
    input wire payload_valid,output wire payload_ready,input wire [7:0] payload_data,
    input wire trusted_clear,
    input wire [ADDR_W-1:0] read_index,
    output wire read_valid,output wire [7:0] read_data,
    output wire result_published,
    output wire [127:0] result_tag,
    output wire [95:0] result_nonce,
    output wire [31:0] result_addr,result_length,
    output wire [63:0] result_object_id,
    output wire protocol_error,
    output wire job_done,job_rejected,job_error,busy
);
    wire stage_valid,stage_ready,stage_last,stage_cancel;
    wire [7:0] stage_data;
    wire publish_valid,publish_ready;
    wire [127:0] publish_tag;
    wire [95:0] publish_nonce;
    wire [31:0] publish_addr,publish_length;
    wire [63:0] publish_object_id;
    wire engine_busy,stage_busy;
    wire start_allowed = !stage_busy && !trusted_clear && !abort;
    wire actual_plan_ready;
    // Prevent accepting a new job before old output was explicitly discarded.
    assign plan_ready = actual_plan_ready && start_allowed;
    assign busy=engine_busy || stage_busy;
    policy_export #(.MAX_AAD(MAX_AAD),.MAX_PAYLOAD(MAX_PAYLOAD)) engine(
      .clk(clk),.rst_n(rst_n),
      .plan_valid(plan_valid && start_allowed),.plan_ready(actual_plan_ready),
      .plan(plan),.trusted_export_grant(trusted_export_grant),
      .authorized_key_policy_id(authorized_key_policy_id),
      .export_base(export_base),.export_limit(export_limit),.abort(abort || protocol_error),
      .provision_valid(provision_valid),.provision_slot(provision_slot),
      .provision_key(provision_key),.provision_nonce_seed(provision_nonce_seed),
      .provision_ready(provision_ready),.aad_length(aad_length),
      .aad_valid(aad_valid),.aad_ready(aad_ready),.aad_data(aad_data),
      .payload_valid(payload_valid),.payload_ready(payload_ready),.payload_data(payload_data),
      .stage_valid(stage_valid),.stage_ready(stage_ready),.stage_data(stage_data),
      .stage_last(stage_last),.stage_cancel(stage_cancel),
      .publish_valid(publish_valid),.publish_ready(publish_ready),
      .publish_tag(publish_tag),.publish_nonce(publish_nonce),
      .publish_addr(publish_addr),.publish_length(publish_length),
      .publish_object_id(publish_object_id),
      .job_done(job_done),.job_rejected(job_rejected),.job_error(job_error),.busy(engine_busy)
    );
    protected_staging #(.MAX_BYTES(MAX_PAYLOAD),.ADDR_W(ADDR_W)) staging(
      .clk(clk),.rst_n(rst_n),
      .stage_valid(stage_valid),.stage_ready(stage_ready),
      .stage_data(stage_data),.stage_last(stage_last),
      .cancel(stage_cancel || abort),
      .publish_valid(publish_valid),.publish_ready(publish_ready),
      .publish_tag(publish_tag),.publish_nonce(publish_nonce),
      .publish_addr(publish_addr),.publish_length(publish_length),
      .publish_object_id(publish_object_id),
      .trusted_clear(trusted_clear),.read_index(read_index),
      .read_valid(read_valid),.read_data(read_data),
      .result_published(result_published),
      .result_tag(result_tag),.result_nonce(result_nonce),
      .result_addr(result_addr),.result_length(result_length),
      .result_object_id(result_object_id),
      .protocol_error(protocol_error),.busy(stage_busy)
    );
endmodule
