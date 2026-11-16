// STREAM_DISPATCH DEMONSTRATOR ONLY. NOT encryption or authentication.
// XOR is used as a visible marker so tests prove the selected route was taken.
// Combinational one-beat AXI-Stream operator with normal ready/valid flow.
module stream_demo_transform #(
  parameter int DATA_W = 32,
  parameter logic [DATA_W-1:0] DEMO_MASK = 32'hA5A5_5A5A
)(
  input  logic in_valid, output logic in_ready,
  input  logic [DATA_W-1:0] in_data,
  input  logic [DATA_W/8-1:0] in_keep,
  input  logic [1:0] in_user,
  input  logic in_last,
  output logic out_valid, input logic out_ready,
  output logic [DATA_W-1:0] out_data,
  output logic [DATA_W/8-1:0] out_keep,
  output logic [1:0] out_user,
  output logic out_last
);
  assign out_valid = in_valid;
  assign in_ready = out_ready;
  assign out_data = in_data ^ DEMO_MASK;
  assign out_keep = in_keep;
  assign out_user = in_user;
  assign out_last = in_last;
endmodule
