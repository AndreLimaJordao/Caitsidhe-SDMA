// STREAM_DISPATCH demonstration integration: POLICY_CONTROL policy decision -> STREAM_DISPATCH datapath dispatch.
// This is intentionally NOT a secure HSM top: verify_* and provision_* MUST
// be attached to trusted modules; stream data comes from an external testbench,
// not from the protected-memory DMA; demo transform is NOT encryption.
module stream_control_top import caitsithe_pkg::*; #(
  parameter int OBJECT_COUNT=64,
  parameter int DATA_W=32
)(
  input logic clk,rst_n,
  input logic cmd_valid, output logic cmd_ready,
  input logic [63:0] cmd_object_id,
  input logic [31:0] cmd_operation,cmd_dst_addr,
  input logic provision_valid,output logic provision_ready,
  input logic [(OBJECT_COUNT<=1 ? 1 : $clog2(OBJECT_COUNT))-1:0] provision_slot,
  input object_entry_t provision_entry,
  output logic verify_valid,input logic verify_ready,
  output object_entry_t verify_entry,
  input logic verified_valid,output logic verified_ready,
  input logic verified_ok,
  input object_header_t verified_header,
  input logic [31:0] verified_authority_operations,
  input logic [31:0] verified_authority_routes,
  input logic [31:0] verified_key_policy_id,
  input logic verified_destination_authorized,
  input logic verified_declassify_authorized,
  output logic decision_valid,
  output logic decision_allow,
  output logic [2:0] decision_error,
  output logic [15:0] decision_job_id,
  input logic abort,
  output logic busy,job_done,job_error,
  output logic [15:0] completed_job_id,
  input logic s_valid,output logic s_ready,
  input logic [DATA_W-1:0] s_data,
  input logic [DATA_W/8-1:0] s_keep,
  input logic [1:0] s_user,
  input logic s_last,
  output logic m_valid,input logic m_ready,
  output logic [DATA_W-1:0] m_data,
  output logic [DATA_W/8-1:0] m_keep,
  output logic [1:0] m_user,
  output logic m_last
);
  logic rsp_valid,rsp_ready,rsp_allow;
  logic [2:0] rsp_error;
  execution_plan_t rsp_plan;
  logic plan_ready;
  assign rsp_ready = (!rsp_allow) || plan_ready;
  assign decision_valid = rsp_valid && !rsp_allow;
  assign decision_allow = rsp_allow;
  assign decision_error = rsp_error;
  assign decision_job_id = rsp_plan.job_id;

  execution_controller #(.OBJECT_COUNT(OBJECT_COUNT)) controller (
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
  execution_dispatch #(.DATA_W(DATA_W)) dispatcher (
    .clk(clk),.rst_n(rst_n),
    .plan_valid(rsp_valid && rsp_allow),.plan_ready(plan_ready),
    .plan(rsp_plan),.abort(abort),
    .busy(busy),.job_done(job_done),.job_error(job_error),
    .completed_job_id(completed_job_id),
    .s_valid(s_valid),.s_ready(s_ready),.s_data(s_data),
    .s_keep(s_keep),.s_user(s_user),.s_last(s_last),
    .m_valid(m_valid),.m_ready(m_ready),.m_data(m_data),
    .m_keep(m_keep),.m_user(m_user),.m_last(m_last)
  );
endmodule
