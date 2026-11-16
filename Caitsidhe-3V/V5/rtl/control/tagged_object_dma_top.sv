// RANGE_DMA system wiring: POLICY_CONTROL object-ID policy controller -> RANGE_DMA guarded DMA datapath.
// Verifier, provisioning and grants are TRUSTED-ONLY; do not wire to CPU.
// The demonstration route R1 remains disabled by range_memory_guard.
module tagged_object_dma_top import caitsithe_pkg::*; #(
    parameter int OBJECT_COUNT = 64,
    parameter logic [31:0] SECURE_BASE = 32'h00001000,
    parameter logic [32:0] SECURE_LIMIT = 33'h00002000
)(
    input logic clk,rst_n,
    input logic tag_init_valid,
    input logic [9:0] tag_init_index,
    input logic [1:0] tag_init_value,
    output logic tag_init_ready,
    input logic cmd_valid, output logic cmd_ready,
    input logic [63:0] cmd_object_id,
    input logic [31:0] cmd_operation,cmd_dst_addr,
    input logic provision_valid, output logic provision_ready,
    input logic [(OBJECT_COUNT<=1?1:$clog2(OBJECT_COUNT))-1:0] provision_slot,
    input object_entry_t provision_entry,
    output logic verify_valid, input logic verify_ready,
    output object_entry_t verify_entry,
    input logic verified_valid, output logic verified_ready,
    input logic verified_ok, input object_header_t verified_header,
    input logic [31:0] verified_authority_operations,
    input logic [31:0] verified_authority_routes,
    input logic [31:0] verified_key_policy_id,
    input logic verified_destination_authorized,
    input logic verified_declassify_authorized,
    output logic decision_valid, output logic decision_allow,
    output logic [2:0] decision_error,
    output logic busy,job_done,job_error,
    output logic [15:0] completed_job_id,
    output logic [31:0] transferred_bytes,
    // Native 32-bit, single-beat AXI4 master ports
    output logic [31:0] m_axi_araddr,
    output logic [7:0] m_axi_arlen,
    output logic [2:0] m_axi_arsize,
    output logic [1:0] m_axi_arburst,
    output logic m_axi_arvalid, input logic m_axi_arready,
    input logic [31:0] m_axi_rdata,
    input logic [1:0] m_axi_rresp,
    input logic m_axi_rlast, input logic m_axi_rvalid,
    output logic m_axi_rready,
    output logic [31:0] m_axi_awaddr,
    output logic [7:0] m_axi_awlen,
    output logic [2:0] m_axi_awsize,
    output logic [1:0] m_axi_awburst,
    output logic m_axi_awvalid, input logic m_axi_awready,
    output logic [31:0] m_axi_wdata,
    output logic [3:0] m_axi_wstrb,
    output logic m_axi_wlast, output logic m_axi_wvalid,
    input logic m_axi_wready,
    input logic [1:0] m_axi_bresp, input logic m_axi_bvalid,
    output logic m_axi_bready
);
    logic rsp_valid,rsp_ready,rsp_allow;
    logic [2:0] rsp_error;
    execution_plan_t rsp_plan;
    logic dma_plan_ready;
    assign rsp_ready = !rsp_allow || dma_plan_ready;
    // Decision status for a denied operation is held while rsp_valid is high.
    assign decision_valid = rsp_valid;
    assign decision_allow = rsp_allow;
    assign decision_error = rsp_error;

    execution_controller #(.OBJECT_COUNT(OBJECT_COUNT),
       .SUPPORTED_ROUTE_MASK(32'h0000_0003)) controller (
      .clk(clk),.rst_n(rst_n),
      .cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
      .cmd_object_id(cmd_object_id),.cmd_operation(cmd_operation),
      .cmd_dst_addr(cmd_dst_addr),
      .provision_valid(provision_valid),.provision_ready(provision_ready),
      .provision_slot(provision_slot),.provision_entry(provision_entry),
      .verify_valid(verify_valid),.verify_ready(verify_ready),
      .verify_entry(verify_entry),
      .verified_valid(verified_valid),.verified_ready(verified_ready),
      .verified_ok(verified_ok),.verified_header(verified_header),
      .verified_authority_operations(verified_authority_operations),
      .verified_authority_routes(verified_authority_routes),
      .verified_key_policy_id(verified_key_policy_id),
      .verified_destination_authorized(verified_destination_authorized),
      .verified_declassify_authorized(verified_declassify_authorized),
      .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),
      .rsp_allow(rsp_allow),.rsp_error(rsp_error),.rsp_plan(rsp_plan)
    );
    tagged_dma_datapath #(.SECURE_BASE(SECURE_BASE),
       .SECURE_LIMIT(SECURE_LIMIT)) datapath (
      .clk(clk),.rst_n(rst_n),
      .tag_init_valid(tag_init_valid),.tag_init_index(tag_init_index),
      .tag_init_value(tag_init_value),.tag_init_ready(tag_init_ready),
      .plan_valid(rsp_valid && rsp_allow), .plan_ready(dma_plan_ready),
      .plan(rsp_plan),
      .busy(busy),.done(job_done),.error(job_error),
      .completed_job_id(completed_job_id),
      .transferred_bytes(transferred_bytes),
      .m_axi_araddr(m_axi_araddr),.m_axi_arlen(m_axi_arlen),
      .m_axi_arsize(m_axi_arsize),.m_axi_arburst(m_axi_arburst),
      .m_axi_arvalid(m_axi_arvalid),.m_axi_arready(m_axi_arready),
      .m_axi_rdata(m_axi_rdata),.m_axi_rresp(m_axi_rresp),
      .m_axi_rlast(m_axi_rlast),.m_axi_rvalid(m_axi_rvalid),
      .m_axi_rready(m_axi_rready),
      .m_axi_awaddr(m_axi_awaddr),.m_axi_awlen(m_axi_awlen),
      .m_axi_awsize(m_axi_awsize),.m_axi_awburst(m_axi_awburst),
      .m_axi_awvalid(m_axi_awvalid),.m_axi_awready(m_axi_awready),
      .m_axi_wdata(m_axi_wdata),.m_axi_wstrb(m_axi_wstrb),
      .m_axi_wlast(m_axi_wlast),.m_axi_wvalid(m_axi_wvalid),
      .m_axi_wready(m_axi_wready),
      .m_axi_bresp(m_axi_bresp),.m_axi_bvalid(m_axi_bvalid),
      .m_axi_bready(m_axi_bready)
    );
endmodule
