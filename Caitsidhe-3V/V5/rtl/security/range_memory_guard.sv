// RANGE_DMA local DMA guard. PRE-FLIGHT check only. NOT a system-wide AXI firewall.
// The interconnect must separately deny other masters access to secure RAM.
module range_memory_guard import caitsithe_pkg::*; #(
    parameter logic [31:0] SECURE_BASE = 32'h00001000,
    parameter logic [32:0] SECURE_LIMIT = 33'h00002000
)(
    input execution_plan_t plan,
    output logic allow
);
    logic [32:0] src_end, dst_end;
    logic legal_range, non_overlap;
    always @* begin
        src_end = {1'b0,plan.src_addr} + {1'b0,plan.length_bytes};
        dst_end = {1'b0,plan.dst_addr} + {1'b0,plan.length_bytes};
        legal_range = plan.length_bytes != 0 &&
          plan.src_addr[1:0] == 2'b00 && plan.dst_addr[1:0] == 2'b00 &&
          {1'b0,plan.src_addr} >= {1'b0,SECURE_BASE} &&
          {1'b0,plan.dst_addr} >= {1'b0,SECURE_BASE} &&
          src_end <= SECURE_LIMIT && dst_end <= SECURE_LIMIT &&
          src_end <= 33'h1_00000000 && dst_end <= 33'h1_00000000;
        // No overlapping in-place copies until memmove/reverse-copy exists.
        non_overlap = (src_end <= {1'b0,plan.dst_addr}) ||
                      (dst_end <= {1'b0,plan.src_addr}) ||
                      (plan.src_addr == plan.dst_addr);
        // RANGE_DMA only authorizes internal copy, with no downgrade or public access.
        // No cryptographic export until the AEAD + output commit stages exist.
        allow = legal_range && non_overlap &&
          plan.operation == OP_INTERNAL_COPY && plan.route == ROUTE_BYPASS &&
          plan.src_label == plan.dst_label &&
          (plan.src_label == LABEL_CONFIDENTIAL || plan.src_label == LABEL_ISOLATED) &&
          !plan.export_allowed && !plan.require_auth;
    end
endmodule
