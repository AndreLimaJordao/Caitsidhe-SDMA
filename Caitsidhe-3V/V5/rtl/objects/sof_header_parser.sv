module sof_header_parser import caitsithe_pkg::*; (
  input  logic clk, rst_n,
  input  logic start,
  input  logic in_valid,
  output logic in_ready,
  input  logic [31:0] in_data,
  output logic result_valid,
  input  logic result_ready,
  output logic structurally_valid,
  output object_header_t header,
  output logic [1023:0] raw_header
);
  // Strictly structural parser. It does NOT authenticate the header or payload.
  // Feed exactly 32 little-endian words starting at offset zero.
  typedef enum logic [1:0] {IDLE, RECEIVE, RESULT} state_t;
  state_t state;
  logic [5:0] word_idx;
  logic [1023:0] words;
  logic [1023:0] candidate;
  assign in_ready = (state == RECEIVE);
  assign result_valid = (state == RESULT);
  assign raw_header = words;
  assign candidate = words;
  // Layout: little-endian 32-bit words; 64-bit values low word first.
  // Constant part-selects as continuous assignments avoid Icarus always_comb
  // sensitivity warnings. Every field is fully driven, without a latch.
  assign header.object_id          = candidate[8*8 +:64];
  assign header.object_version     = candidate[8*16 +:64];
  assign header.payload_length     = candidate[8*24 +:64];
  assign header.object_type        = candidate[8*32 +:32];
  assign header.flags              = candidate[8*36 +:32];
  assign header.policy_id          = candidate[8*40 +:32];
  assign header.allowed_operations = candidate[8*44 +:32];
  assign header.allowed_routes     = candidate[8*48 +:32];
  assign header.key_policy_id      = candidate[8*52 +:32];
  assign header.export_policy_id   = candidate[8*56 +:32];
  assign header.oracle_policy_id   = candidate[8*60 +:32];
  assign header.payload_digest     = candidate[8*64 +:256];
  assign header.header_auth_tag    = candidate[8*96 +:256];
  assign structurally_valid =
      (candidate[0 +:32] == SOF_MAGIC) &&
      (candidate[32 +:16] == SOF_VERSION) &&
      (candidate[48 +:16] == SOF_HEADER_BYTES) &&
      (header.payload_length != 0) &&
      (header.allowed_operations != 0) &&
      ((header.allowed_operations & ~OP_MASK_V1) == 0) &&
      ((header.allowed_routes & ~32'h1F) == 0) &&
      (header.object_id != 0);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin state <= IDLE; word_idx <= '0; words <= '0; end
    else case (state)
      IDLE: if (start) begin words <= '0; word_idx <= 0; state <= RECEIVE; end
      RECEIVE: if (in_valid && in_ready) begin
        words[word_idx*32 +:32] <= in_data;
        if (word_idx == SOF_WORDS-1) state <= RESULT;
        else word_idx <= word_idx + 1'b1;
      end
      RESULT: if (result_ready) state <= IDLE;
      default: state <= IDLE;
    endcase
  end
endmodule
