// TAGGED_DMA: trusted tag memory for ONE active transaction. Two asynchronous lookups,
// authorized provisioning, staged updates, atomic metadata commit at packet end.
// Memory is reset to INVALID; trust is granted only by the trusted provisioning port.
// Addresses are word indices relative to secure-region base.
// Data memory MUST remain isolated for the entire operation and until commit.
module classification_tag_ram import caitsithe_pkg::*; #(
    parameter integer WORDS = 1024,
    parameter integer MAX_UPDATES = 16,
    parameter integer INDEX_W = (WORDS <= 1 ? 1 : $clog2(WORDS))
)(
    input logic clk, rst_n,
    input logic init_valid,
    input logic [INDEX_W-1:0] init_index,
    input logic [1:0] init_tag,
    output logic init_ready,
    input logic [INDEX_W-1:0] src_index,
    output logic [1:0] src_tag,
    input logic [INDEX_W-1:0] dst_index,
    output logic [1:0] dst_tag,
    input logic begin_job,
    input logic stage_valid,
    output logic stage_ready,
    input logic [INDEX_W-1:0] stage_index,
    input logic [1:0] stage_tag,
    input logic commit_job,
    input logic abort_job,
    output logic active,
    output logic [31:0] staged_count
);
    logic [1:0] tags[0:WORDS-1];
    logic [INDEX_W-1:0] pending_index[0:MAX_UPDATES-1];
    logic [1:0] pending_tag[0:MAX_UPDATES-1];
    integer count;
    integer i;
    assign init_ready = !active;
    assign stage_ready = active && (count < MAX_UPDATES);
    assign staged_count = count;
    assign src_tag = tags[src_index];
    assign dst_tag = tags[dst_index];
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            active <= 1'b0;
            count <= 0;
            for (i=0;i<WORDS;i=i+1) tags[i] <= LABEL_INVALID;
        end else begin
            if (abort_job) begin
                active <= 1'b0;
                count <= 0;
            end else if (commit_job && active) begin
                for (i=0;i<MAX_UPDATES;i=i+1)
                    if (i < count) tags[pending_index[i]] <= pending_tag[i];
                active <= 1'b0;
                count <= 0;
            end else if (begin_job && !active) begin
                active <= 1'b1;
                count <= 0;
            end else if (stage_valid && stage_ready) begin
                pending_index[count] <= stage_index;
                pending_tag[count] <= stage_tag;
                count <= count+1;
            end
            if (init_valid && init_ready && init_index < WORDS && init_tag != LABEL_INVALID)
                tags[init_index] <= init_tag;
        end
    end
endmodule
