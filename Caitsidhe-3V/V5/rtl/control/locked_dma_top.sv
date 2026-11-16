// LOCKED_DMA integration: LOCKED_EXECUTION lock/verification/policy -> TAGGED_DMA AXI DMA/taint.
// A single trusted owner ties release to the datapath terminal pulses.
// IMPORTANT: physical memory arbiter MUST gate all other writers through LOCKED_EXECUTION,
// and protect the destination from nontrusted readers until commit. Separate
// OBJECT_VERIFICATION read port and DMA read port must access the SAME protected memory image.
module locked_dma_top import caitsithe_pkg::*; #(
 parameter int OBJECT_COUNT=1,
 parameter logic [31:0] SECURE_BASE=32'h00001000,
 parameter logic [32:0] SECURE_LIMIT=33'h00002000
)(
 input wire clk,rst_n,
 input wire cmd_valid,output wire cmd_ready,
 input wire [63:0] cmd_object_id,
 input wire [31:0] cmd_operation,cmd_dst_addr,
 input wire provision_valid,output wire provision_ready,
 input wire [(OBJECT_COUNT<=1?1:$clog2(OBJECT_COUNT))-1:0] provision_slot,
 input object_entry_t provision_entry,
 // trusted only, never accessible by ordinary CPU
 input wire [255:0] trusted_mac_key,
 input wire [31:0] authority_operations,authority_routes,authority_key_policy_id,
 input wire authority_destination_ok,authority_declassify_ok,
 // Header + payload verifier read path (one request at a time)
 output wire verify_arvalid,input wire verify_arready,output wire [31:0] verify_araddr,
 input wire verify_rvalid,output wire verify_rready,
 input wire [31:0] verify_rdata,input wire [1:0] verify_rresp,
 // Untrusted writer admission. Upstream must hold request stable until handshake;
 // downstream must supply accurate quiescence and complete before deasserting it.
 input wire writer_quiescent,
 input wire ext_wr_valid,output wire ext_wr_ready,
 input wire [31:0] ext_wr_addr,ext_wr_bytes,
 output wire ext_wr_denied,output wire ext_mem_wr_valid,input wire ext_mem_wr_ready,
 // Trusted-only tag provisioning for first integration
 input wire tag_init_valid,input wire [9:0] tag_init_index,
 input wire [1:0] tag_init_value,output wire tag_init_ready,
 // AXI4 single-beat DMA read master
 output wire [31:0] m_axi_araddr, output wire [7:0] m_axi_arlen,
 output wire [2:0] m_axi_arsize,output wire [1:0] m_axi_arburst,
 output wire m_axi_arvalid,input wire m_axi_arready,
 input wire [31:0] m_axi_rdata,input wire [1:0] m_axi_rresp,
 input wire m_axi_rlast,m_axi_rvalid,output wire m_axi_rready,
 // AXI4 single-beat DMA write master
 output wire [31:0] m_axi_awaddr,output wire [7:0] m_axi_awlen,
 output wire [2:0] m_axi_awsize,output wire [1:0] m_axi_awburst,
 output wire m_axi_awvalid,input wire m_axi_awready,
 output wire [31:0] m_axi_wdata,output wire [3:0] m_axi_wstrb,
 output wire m_axi_wlast,m_axi_wvalid,input wire m_axi_wready,
 input wire [1:0] m_axi_bresp,input wire m_axi_bvalid,output wire m_axi_bready,
 output wire lock_active, output wire [63:0] lock_object_id,
 output wire dma_busy, output wire job_done,output wire job_error,
 output wire rejected,output wire [2:0] reject_reason,
 output wire [15:0] completed_job_id,output wire [31:0] transferred_bytes
);
 wire decision_valid,decision_ready,decision_allow;
 wire [2:0] decision_error;
 execution_plan_t decision_plan;
 wire dma_plan_ready,dma_done,dma_error;
 reg local_abort;
 // 33-bit exclusive end prevents arithmetic wrap in policy preflight.
 wire [32:0] dst_end={1'b0,decision_plan.dst_addr}+{1'b0,decision_plan.length_bytes};
 wire [32:0] src_end={1'b0,decision_plan.src_addr}+{1'b0,decision_plan.length_bytes};
 wire [31:0] header_base,header_limit,payload_base,payload_limit;
 // Range checks include locked header AND payload. The currently locked object
 // must be exactly the plan source. This is NOT authorization for arbitrary
 // destination objects, or a full system-wide AXI firewall.
 wire preflight = lock_active && (decision_plan.object_id == lock_object_id) &&
   decision_plan.src_addr == payload_base &&
   src_end == {1'b0,payload_limit} &&
   decision_plan.length_bytes != 0 && !dst_end[32] &&
   (dst_end <= {1'b0,header_base} ||
      {1'b0,decision_plan.dst_addr} >= {1'b0,header_limit}) &&
   (dst_end <= {1'b0,payload_base} ||
      {1'b0,decision_plan.dst_addr} >= {1'b0,payload_limit}) &&
   decision_plan.operation == OP_INTERNAL_COPY &&
   decision_plan.route == ROUTE_BYPASS &&
   !decision_plan.export_allowed && !decision_plan.require_auth;
 assign decision_ready = !decision_allow || !preflight || dma_plan_ready;
 wire send_plan = decision_valid && decision_allow && preflight;
 // Local abort is raised one clock AFTER rejected-but-allowed response is
 // consumed, so LOCKED_EXECUTION has entered ACTIVE before it sees job_abort.
 always @(posedge clk or negedge rst_n) begin
   if (!rst_n) local_abort<=1'b0;
   else local_abort<=decision_valid && decision_ready && decision_allow && !preflight;
 end
 assign rejected=decision_valid && decision_ready && (!decision_allow || !preflight);
 assign reject_reason=decision_allow && !preflight ? 3'd5 : decision_error;
 assign job_done=dma_done;
 assign job_error=dma_error || local_abort;
 locked_execution_top #(.OBJECT_COUNT(OBJECT_COUNT)) owner (
  .clk(clk),.rst_n(rst_n),.cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
  .cmd_object_id(cmd_object_id),.cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
  .provision_valid(provision_valid),.provision_ready(provision_ready),
  .provision_slot(provision_slot),.provision_entry(provision_entry),
  .mem_arvalid(verify_arvalid),.mem_arready(verify_arready),.mem_araddr(verify_araddr),
  .mem_rvalid(verify_rvalid),.mem_rready(verify_rready),
  .mem_rdata(verify_rdata),.mem_rresp(verify_rresp),
  .trusted_mac_key(trusted_mac_key),
  .authority_operations(authority_operations),.authority_routes(authority_routes),
  .authority_key_policy_id(authority_key_policy_id),
  .authority_destination_ok(authority_destination_ok),
  .authority_declassify_ok(authority_declassify_ok),
  .rsp_valid(decision_valid),.rsp_ready(decision_ready),
  .rsp_allow(decision_allow),.rsp_error(decision_error),.rsp_plan(decision_plan),
  .job_done(dma_done),.job_abort(dma_error || local_abort),
  .lock_active(lock_active),.lock_object_id(lock_object_id),
  .lock_header_base(header_base),.lock_header_limit(header_limit),
  .lock_payload_base(payload_base),.lock_payload_limit(payload_limit),
  .writer_quiescent(writer_quiescent),
  .wr_valid(ext_wr_valid),.wr_ready(ext_wr_ready),
  .wr_addr(ext_wr_addr),.wr_bytes(ext_wr_bytes),.wr_denied(ext_wr_denied),
  .mem_wr_valid(ext_mem_wr_valid),.mem_wr_ready(ext_mem_wr_ready)
 );
 tagged_dma_datapath #(.SECURE_BASE(SECURE_BASE),.SECURE_LIMIT(SECURE_LIMIT)) dma (
  .clk(clk),.rst_n(rst_n),.plan_valid(send_plan),.plan_ready(dma_plan_ready),
  .plan(decision_plan),.tag_init_valid(tag_init_valid),
  .tag_init_index(tag_init_index),.tag_init_value(tag_init_value),
  .tag_init_ready(tag_init_ready),.busy(dma_busy),.done(dma_done),.error(dma_error),
  .completed_job_id(completed_job_id),.transferred_bytes(transferred_bytes),
  .m_axi_araddr(m_axi_araddr),.m_axi_arlen(m_axi_arlen),
  .m_axi_arsize(m_axi_arsize),.m_axi_arburst(m_axi_arburst),
  .m_axi_arvalid(m_axi_arvalid),.m_axi_arready(m_axi_arready),
  .m_axi_rdata(m_axi_rdata),.m_axi_rresp(m_axi_rresp),
  .m_axi_rlast(m_axi_rlast),.m_axi_rvalid(m_axi_rvalid),
  .m_axi_rready(m_axi_rready),.m_axi_awaddr(m_axi_awaddr),
  .m_axi_awlen(m_axi_awlen),.m_axi_awsize(m_axi_awsize),
  .m_axi_awburst(m_axi_awburst),.m_axi_awvalid(m_axi_awvalid),
  .m_axi_awready(m_axi_awready),.m_axi_wdata(m_axi_wdata),
  .m_axi_wstrb(m_axi_wstrb),.m_axi_wlast(m_axi_wlast),
  .m_axi_wvalid(m_axi_wvalid),.m_axi_wready(m_axi_wready),
  .m_axi_bresp(m_axi_bresp),.m_axi_bvalid(m_axi_bvalid),
  .m_axi_bready(m_axi_bready)
 );
endmodule
