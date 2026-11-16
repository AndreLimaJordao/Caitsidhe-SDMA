module caitsithe_object_index import caitsithe_pkg::*; #(
  parameter int OBJECT_COUNT=64,
  parameter int INDEX_W=(OBJECT_COUNT<=1 ? 1 : $clog2(OBJECT_COUNT))
)(
  input logic clk, rst_n,
  input logic lookup_valid,
  output logic lookup_ready,
  input logic [63:0] lookup_id,
  output logic rsp_valid,
  input logic rsp_ready,
  output logic rsp_found,
  output object_entry_t rsp_entry,
  // Trusted provisioning port ONLY. No direct CPU mapping.
  input logic provision_valid,
  output logic provision_ready,
  input logic [INDEX_W-1:0] provision_slot,
  input object_entry_t provision_entry
);
  object_entry_t table_mem [0:OBJECT_COUNT-1];
  integer i;
  logic found_comb;
  object_entry_t entry_comb;
  // Icarus compatibility: read array element before selecting struct fields.
  object_entry_t scan_entry;
  // Fixed-size scan for small FPGA BRAM/register-table prototype.
  always @* begin
    found_comb = 1'b0;
    entry_comb = '0;
    scan_entry = '0;
    for (int j=0;j<OBJECT_COUNT;j++) begin
      scan_entry = table_mem[j];
      if (scan_entry.valid && scan_entry.object_id == lookup_id && !found_comb) begin
        found_comb = 1'b1;
        entry_comb = scan_entry;
      end
    end
  end
  assign lookup_ready = !rsp_valid;
  assign provision_ready = !rsp_valid && !lookup_valid;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rsp_valid <= 0; rsp_found <= 0; rsp_entry <= '0;
      for (i=0;i<OBJECT_COUNT;i=i+1) table_mem[i] <= '0;
    end else begin
      if (rsp_valid && rsp_ready) rsp_valid <= 0;
      if (lookup_valid && lookup_ready) begin
        rsp_valid <= 1;
        rsp_found <= found_comb;
        rsp_entry <= entry_comb;
      end
      if (provision_valid && provision_ready && provision_slot < OBJECT_COUNT)
        table_mem[provision_slot] <= provision_entry;
    end
  end
endmodule
