// Transaction-level write admission. NOT a complete AXI4 firewall.
// Master must present the complete address/length BEFORE any side effect.
// The downstream write transaction must complete before writer_quiescent.
module write_admission (
 input wire req_valid,
 output wire req_ready,
 input wire [31:0] req_addr,
 input wire [31:0] req_bytes,
 input wire lock_wr_allow,
 output wire deny_fire,
 output wire mem_wr_valid,
 input wire mem_wr_ready
);
 wire legal = lock_wr_allow;
 assign mem_wr_valid = req_valid && legal;
 assign req_ready = legal ? mem_wr_ready : 1'b1;
 assign deny_fire = req_valid && req_ready && !legal;
endmodule
