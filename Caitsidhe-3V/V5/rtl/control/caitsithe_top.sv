`timescale 1ns/1ps
// TAGGED_EXPORT: experimental integrated trusted-tag-memory export top.
// Uses TAGGED_DMA tag RAM for *single-beat*, 32-bit, INCR AXI source reads.
// Reset invalidates all labels. Trusted provisioning must happen before jobs.
// Expects the source memory and tag RAM to share one isolated address domain.
// IMPORTANT: tag provisioning is a privileged physical port, not a software API.
module caitsithe_top import caitsithe_pkg::*; #(
 parameter integer OBJECT_COUNT=1, MAX_PAYLOAD=256,
 parameter [31:0] TAG_BASE_ADDR=32'h00001000,
 parameter integer TAG_WORDS=128,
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
 // Tags are taken internally from protected Tag RAM, never from AXI input.
 input wire trusted_tag_init_valid,
 input wire [6:0] trusted_tag_init_index,
 input wire [1:0] trusted_tag_init_value,
 output wire trusted_tag_init_ready,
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
 wire source_ar_fire = source_arvalid && source_arready;
 wire source_r_fire = source_rvalid && source_rready;
 reg response_pending;
 reg response_bad_address;
 reg [6:0] response_word_index;
 wire [31:0] address_offset = source_araddr - TAG_BASE_ADDR;
 wire ar_within_region = (source_araddr >= TAG_BASE_ADDR) &&
       (address_offset[1:0] == 2'b00) && ((address_offset >> 2) < TAG_WORDS);
 // Prevent accepting unrelated or unsupported bursts; fail closed by tag-invalidating.
 wire supported_read = source_arlen == 8'd0 && source_arsize == 3'd2 &&
                       source_arburst == 2'b01 && ar_within_region && !response_pending;
 wire [1:0] ram_source_tag;
 wire init_allowed = !busy && !lock_active && !response_pending;
 wire internal_init_ready;
 wire protected_init_valid = trusted_tag_init_valid && init_allowed;
 assign trusted_tag_init_ready = internal_init_ready && init_allowed;
 always @(posedge clk or negedge rst_n) begin
   if (!rst_n) begin
     response_pending <= 1'b0;
     response_bad_address <= 1'b1;
     response_word_index <= 7'd0;
   end else begin
     if (source_ar_fire) begin
       response_pending <= 1'b1;
       response_bad_address <= !supported_read;
       response_word_index <= address_offset[8:2];
     end
     if (source_r_fire) response_pending <= 1'b0;
   end
 end
 classification_tag_ram #(.WORDS(TAG_WORDS),.MAX_UPDATES(16),.INDEX_W(7)) trusted_tags (
   .clk(clk),.rst_n(rst_n),
   .init_valid(protected_init_valid),.init_index(trusted_tag_init_index),
   .init_tag(trusted_tag_init_value),.init_ready(internal_init_ready),
   .src_index(response_word_index),.src_tag(ram_source_tag),
   .dst_index(7'd0),.dst_tag(),
   .begin_job(1'b0),.stage_valid(1'b0),.stage_ready(),
   .stage_index(7'd0),.stage_tag(2'b11),
   .commit_job(1'b0),.abort_job(1'b0),.active(),.staged_count()
 );
 caitsithe_export_core #(
   .OBJECT_COUNT(OBJECT_COUNT),.MAX_PAYLOAD(MAX_PAYLOAD),
   .ENFORCE_SOURCE_TAGS(1),.READ_AW(READ_AW)
 ) implementation (
   .clk(clk),
   .rst_n(rst_n),
   .cmd_valid(cmd_valid),
   .cmd_ready(cmd_ready),
   .cmd_object_id(cmd_object_id),
   .cmd_operation(cmd_operation),
   .cmd_dst_addr(cmd_dst_addr),
   .provision_valid(provision_valid),
   .provision_ready(provision_ready),
   .provision_slot(provision_slot),
   .provision_entry(provision_entry),
   .trusted_mac_key(trusted_mac_key),
   .authority_operations(authority_operations),
   .authority_routes(authority_routes),
   .authority_key_policy_id(authority_key_policy_id),
   .authority_destination_ok(authority_destination_ok),
   .authority_declassify_ok(authority_declassify_ok),
   .verify_arvalid(verify_arvalid),
   .verify_arready(verify_arready),
   .verify_araddr(verify_araddr),
   .verify_rvalid(verify_rvalid),
   .verify_rready(verify_rready),
   .verify_rdata(verify_rdata),
   .verify_rresp(verify_rresp),
   .source_arvalid(source_arvalid),
   .source_arready(source_arready),
   .source_araddr(source_araddr),
   .source_arlen(source_arlen),
   .source_arsize(source_arsize),
   .source_arburst(source_arburst),
   .source_rvalid(source_rvalid),
   .source_rready(source_rready),
   .source_rdata(source_rdata),
   .source_rresp(source_rresp),
   .source_rlast(source_rlast),
   .writer_quiescent(writer_quiescent),
   .wr_valid(wr_valid),
   .wr_ready(wr_ready),
   .wr_addr(wr_addr),
   .wr_bytes(wr_bytes),
   .wr_denied(wr_denied),
   .mem_wr_valid(mem_wr_valid),
   .mem_wr_ready(mem_wr_ready),
   .crypto_provision_valid(crypto_provision_valid),
   .crypto_provision_slot(crypto_provision_slot),
   .crypto_provision_key(crypto_provision_key),
   .crypto_nonce_seed(crypto_nonce_seed),
   .crypto_provision_ready(crypto_provision_ready),
   .trusted_clear(trusted_clear),
   .read_index(read_index),
   .read_valid(read_valid),
   .read_data(read_data),
   .result_published(result_published),
   .result_tag(result_tag),
   .result_nonce(result_nonce),
   .result_addr(result_addr),
   .result_length(result_length),
   .result_object_id(result_object_id),
   .lock_active(lock_active),
   .busy(busy),
   .job_done(job_done),
   .job_error(job_error),
   .job_rejected(job_rejected),
   .reject_reason(reject_reason),
   .source_tag_valid(response_pending && !response_bad_address),
   .source_tag(ram_source_tag)
 );
endmodule
