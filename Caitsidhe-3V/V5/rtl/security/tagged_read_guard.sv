`timescale 1ns/1ps
// GUARDED_EXPORT: response-side taint gate for a SINGLE trusted AXI4 read channel.
// tag_valid/tag MUST be supplied by isolated Tag RAM on the same beat.
// Fail closed on unknown, invalid, public, or mismatched tag.
// Invalid source data is never forwarded to the downstream reader.
// Upstream transactions are drained normally; downstream sees SLVERR.
// This does NOT replace a system-wide memory firewall.
module tagged_read_guard #(
 parameter [1:0] REQUIRED_TAG=2'd1
)(
 input wire in_valid,input wire in_ready,
 input wire [31:0] in_data,input wire [1:0] in_resp,input wire in_last,
 input wire tag_valid,input wire [1:0] tag,
 output wire out_valid,output wire out_ready,
 output wire [31:0] out_data,output wire [1:0] out_resp,output wire out_last,
 output wire tag_violation
);
 wire trusted_tag=(tag_valid===1'b1) && (tag==REQUIRED_TAG);
 assign tag_violation=in_valid && !trusted_tag;
 assign out_valid=in_valid;
 assign out_ready=in_ready;
 assign out_data=trusted_tag ? in_data : 32'd0;
 assign out_resp=trusted_tag ? in_resp : 2'b10;
 assign out_last=in_last;
endmodule
