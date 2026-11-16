// LOCKED_EXECUTION: fail-closed reservation of the exact SOF header and payload ranges.
// Every memory writer MUST traverse a trusted admission gate. The external
// writer_quiescent input must be supplied by the memory arbiter, not the CPU.
module object_lock import caitsithe_pkg::*; (
  input wire clk, rst_n,
  input wire acquire_valid,
  output wire acquire_ready,
  input object_entry_t acquire_entry,
  input wire writer_quiescent,
  input wire release_lock,
  output wire locked,
  output wire [63:0] locked_object_id,
  output wire [31:0] header_base, header_limit,
  output wire [31:0] payload_base, payload_limit,
  input wire wr_valid,
  input wire [31:0] wr_addr,
  input wire [31:0] wr_bytes,
  output wire wr_protected,
  output wire wr_allow
);
 reg lock_q;
 reg [63:0] id_q;
 reg [31:0] hb_q, he_q, pb_q, pe_q;
 wire [32:0] h_end = {1'b0,acquire_entry.header_addr} + 33'd128;
 wire [32:0] p_end = {1'b0,acquire_entry.payload_addr} + {1'b0,acquire_entry.payload_bytes};
 wire ranges_ok = acquire_entry.valid &&
   (acquire_entry.state == OBJ_SEALED) &&
   (acquire_entry.payload_bytes != 0) &&
   !h_end[32] && !p_end[32] &&
   ((h_end <= {1'b0,acquire_entry.payload_addr}) ||
    (p_end <= {1'b0,acquire_entry.header_addr}));
 assign acquire_ready = !lock_q && writer_quiescent && ranges_ok;
 assign locked=lock_q;
 assign locked_object_id=id_q;
 assign header_base=hb_q;
 assign header_limit=he_q;
 assign payload_base=pb_q;
 assign payload_limit=pe_q;
 wire [32:0] write_end = {1'b0,wr_addr} + {1'b0,wr_bytes};
 wire overlap_h = ({1'b0,wr_addr} < {1'b0,he_q}) && (write_end > {1'b0,hb_q});
 wire overlap_p = ({1'b0,wr_addr} < {1'b0,pe_q}) && (write_end > {1'b0,pb_q});
 assign wr_protected = lock_q && (overlap_h || overlap_p);
 assign wr_allow = wr_valid && (wr_bytes != 0) && !write_end[32] && !wr_protected;
 always @(posedge clk or negedge rst_n) begin
   if (!rst_n) begin
     lock_q<=0; id_q<=0; hb_q<=0; he_q<=0; pb_q<=0; pe_q<=0;
   end else if (release_lock) begin
     lock_q<=0;
   end else if (acquire_valid && acquire_ready) begin
     lock_q<=1;
     id_q<=acquire_entry.object_id;
     hb_q<=acquire_entry.header_addr;
     he_q<=h_end[31:0];
     pb_q<=acquire_entry.payload_addr;
     pe_q<=p_end[31:0];
   end
 end
endmodule
