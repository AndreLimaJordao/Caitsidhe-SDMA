// Preflight guard; only internal bypass copies. No crypto export or downgrade.
// Tags are checked per word by tagged_dma_datapath. Not a system AXI firewall.
module tagged_memory_guard import caitsithe_pkg::*; #(
    parameter logic [31:0] SECURE_BASE = 32'h00001000,
    parameter logic [32:0] SECURE_LIMIT = 33'h00002000,
    parameter integer MAX_UPDATES = 16,
    parameter integer TAG_WORDS = 1024
)(input execution_plan_t plan, output logic allow);
    logic [32:0] src_end,dst_end;
    logic ranges_ok,disjoint;
    always @* begin
        src_end = {1'b0,plan.src_addr}+{1'b0,plan.length_bytes};
        dst_end = {1'b0,plan.dst_addr}+{1'b0,plan.length_bytes};
        ranges_ok = plan.length_bytes != 0 &&
          plan.length_bytes <= (MAX_UPDATES*4) &&
          plan.src_addr[1:0] == 0 && plan.dst_addr[1:0] == 0 &&
          {1'b0,plan.src_addr} >= {1'b0,SECURE_BASE} &&
          {1'b0,plan.dst_addr} >= {1'b0,SECURE_BASE} &&
          src_end <= SECURE_LIMIT && dst_end <= SECURE_LIMIT &&
          src_end <= ({1'b0,SECURE_BASE} + (TAG_WORDS*4)) &&
          dst_end <= ({1'b0,SECURE_BASE} + (TAG_WORDS*4)) &&
          src_end <= 33'h1_0000_0000 && dst_end <= 33'h1_0000_0000;
        disjoint = src_end <= {1'b0,plan.dst_addr} ||
                   dst_end <= {1'b0,plan.src_addr};
        allow = ranges_ok && disjoint &&
          plan.operation == OP_INTERNAL_COPY && plan.route == ROUTE_BYPASS &&
          plan.src_label != LABEL_INVALID && plan.dst_label != LABEL_INVALID &&
          plan.dst_label >= plan.src_label &&
          !plan.export_allowed && !plan.require_auth;
    end
endmodule
