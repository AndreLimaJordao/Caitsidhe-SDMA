`timescale 1ns/1ps
// STAGED_EXPORT: one-bank bounded staging + atomic *visibility* commit.
// This is NOT a system-wide AXI firewall. Only the public read port below may
// expose stored bytes; other access paths to RAM must be physically excluded.
module protected_staging #(
    parameter integer MAX_BYTES = 256,
    parameter integer ADDR_W = (MAX_BYTES <= 2 ? 1 : $clog2(MAX_BYTES))
) (
    input wire clk, rst_n,
    input wire stage_valid, output wire stage_ready,
    input wire [7:0] stage_data, input wire stage_last,
    input wire cancel,
    input wire publish_valid, output wire publish_ready,
    input wire [127:0] publish_tag,
    input wire [95:0] publish_nonce,
    input wire [31:0] publish_addr, publish_length,
    input wire [63:0] publish_object_id,
    // Privileged discard of a previously published result.
    input wire trusted_clear,
    // Read-only public aperture. Byte index is relative to the result.
    input wire [ADDR_W-1:0] read_index,
    output wire read_valid,
    output wire [7:0] read_data,
    output wire result_published,
    output reg [127:0] result_tag,
    output reg [95:0] result_nonce,
    output reg [31:0] result_addr, result_length,
    output reg [63:0] result_object_id,
    output reg protocol_error,
    output wire busy
);
    localparam [2:0] EMPTY=0, FILL=1, SEALED=2, PUBLIC=3, SCRUB=4;
    reg [2:0] state;
    reg [7:0] data_mem [0:MAX_BYTES-1];
    reg [31:0] written;
    reg [ADDR_W-1:0] scrub_index;
    wire stage_fire = stage_valid && stage_ready;
    wire publish_fire = publish_valid && publish_ready;
    assign stage_ready = ((state==EMPTY) || (state==FILL)) &&
                         (written < MAX_BYTES) && !cancel && !trusted_clear;
    assign publish_ready = state==SEALED && !cancel && !trusted_clear &&
                           publish_length==written && written!=0 &&
                           publish_length<=MAX_BYTES;
    assign result_published = state==PUBLIC && !cancel && !trusted_clear;
    assign read_valid = result_published && (read_index < result_length);
    assign read_data = read_valid ? data_mem[read_index] : 8'h00;
    assign busy = (state!=EMPTY);

    always @(posedge clk or negedge rst_n) begin
      if(!rst_n) begin
        state<=SCRUB;written<=0;scrub_index<=0;
        result_tag<=0;result_nonce<=0;result_addr<=0;
        result_length<=0;result_object_id<=0;protocol_error<=0;
      end else if(cancel || trusted_clear) begin
        // Revocation of visibility is immediate (combinational), scrub follows.
        state<=SCRUB;scrub_index<=0;written<=0;
        result_tag<=0;result_nonce<=0;result_addr<=0;
        result_length<=0;result_object_id<=0;
        protocol_error<=0;
      end else begin
        case(state)
          EMPTY, FILL: begin
            if(stage_fire) begin
              data_mem[written[ADDR_W-1:0]]<=stage_data;
              written<=written+1;
              if(stage_last) state<=SEALED;
              else if(written+1==MAX_BYTES) begin
                protocol_error<=1;state<=SCRUB;scrub_index<=0;
              end else state<=FILL;
            end
            // A commit attempt before TLAST is an error, not authorization.
            if(publish_valid) begin protocol_error<=1;state<=SCRUB;scrub_index<=0;end
          end
          SEALED: begin
            if(stage_valid) begin protocol_error<=1;state<=SCRUB;scrub_index<=0;end
            else if(publish_valid) begin
              if(publish_fire) begin
                result_tag<=publish_tag;result_nonce<=publish_nonce;
                result_addr<=publish_addr;result_length<=publish_length;
                result_object_id<=publish_object_id;
                state<=PUBLIC;
              end else begin
                protocol_error<=1;state<=SCRUB;scrub_index<=0;
              end
            end
          end
          PUBLIC: if(stage_valid || publish_valid) begin
            protocol_error<=1; // refuse replacement without privileged clear
          end
          SCRUB: begin
            data_mem[scrub_index]<=0;
            if(scrub_index==MAX_BYTES-1) begin
              written<=0;state<=EMPTY;scrub_index<=0;protocol_error<=0;
            end else scrub_index<=scrub_index+1'b1;
          end
          default: begin state<=SCRUB;scrub_index<=0;protocol_error<=1;end
        endcase
      end
    end
endmodule
