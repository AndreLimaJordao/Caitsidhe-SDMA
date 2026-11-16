`timescale 1ns/1ps
// OBJECT_EXPORT demonstration: object ID -> LOCKED_EXECUTION lock -> OBJECT_VERIFICATION/OBJECT_AUTH verification -> policy ->
// trusted AXI4 read -> POLICY_EXPORT/AEAD AEAD -> STAGED_EXPORT staging -> public read on commit.
// One job at a time. AAD=0 for this first integration. NOT a full AXI firewall.
module object_export_top import caitsithe_pkg::*; #(
 parameter integer OBJECT_COUNT=1, MAX_PAYLOAD=256,
 parameter integer READ_AW=(MAX_PAYLOAD<=2 ? 1 : $clog2(MAX_PAYLOAD))
)(
 input wire clk,rst_n,
 input wire cmd_valid,output wire cmd_ready,
 input wire [63:0] cmd_object_id,
 input wire [31:0] cmd_operation,cmd_dst_addr,
 input wire provision_valid,output wire provision_ready,
 input wire [(OBJECT_COUNT<=1?1:$clog2(OBJECT_COUNT))-1:0] provision_slot,
 input object_entry_t provision_entry,
 input wire [255:0] trusted_mac_key,
 input wire [31:0] authority_operations,authority_routes,authority_key_policy_id,
 input wire authority_destination_ok,authority_declassify_ok,
 output wire verify_arvalid,input wire verify_arready,output wire [31:0] verify_araddr,
 input wire verify_rvalid,output wire verify_rready,
 input wire [31:0] verify_rdata,input wire [1:0] verify_rresp,
 output wire source_arvalid,input wire source_arready,output wire [31:0] source_araddr,
 output wire [7:0] source_arlen,output wire [2:0] source_arsize,
 output wire [1:0] source_arburst,
 input wire source_rvalid,output wire source_rready,
 input wire [31:0] source_rdata,input wire [1:0] source_rresp,input wire source_rlast,
 input wire writer_quiescent,
 input wire wr_valid,output wire wr_ready,input wire [31:0] wr_addr,wr_bytes,
 output wire wr_denied,output wire mem_wr_valid,input wire mem_wr_ready,
 input wire crypto_provision_valid,crypto_provision_slot,
 input wire [255:0] crypto_provision_key,input wire [95:0] crypto_nonce_seed,
 output wire crypto_provision_ready,
 input wire trusted_clear,
 input wire [READ_AW-1:0] read_index,
 output wire read_valid,output wire [7:0] read_data,
 output wire result_published,output wire [127:0] result_tag,
 output wire [95:0] result_nonce,
 output wire [31:0] result_addr,result_length,
 output wire [63:0] result_object_id,
 output wire lock_active,output wire busy,
 output wire job_done,job_error,job_rejected,output wire [2:0] reject_reason
);
 localparam [2:0] WAIT_PLAN=0, READ_SOURCE=1, WAIT_EXPORT=2, ABORTING=3, HOLD_ERROR=4;
 reg [2:0] state;
 wire decision_valid,decision_ready,decision_allow;
 wire [2:0] decision_error;
 execution_plan_t decision_plan;
 reg [31:0] read_base,read_length;
 reg reader_start,reader_abort;
 wire reader_busy,reader_done,reader_error,reader_byte_valid,reader_byte_ready;
 wire [7:0] reader_byte;
 wire engine_plan_ready,engine_job_done,engine_job_error,engine_job_rejected,engine_busy;
 wire stage_protocol_error;
 reg cancel_engine;
 reg error_pulse, reject_pulse;
 reg [2:0] reason_r;
 wire [63:0] lock_id;
 wire [31:0] hb,he,pb,pe;
 wire [32:0] src_end={1'b0,decision_plan.src_addr}+{1'b0,decision_plan.length_bytes};
 // Enforce exact locked payload. Policy must also choose the encrypted route,
 // and output must lie inside the fixed authority-controlled export aperture.
 wire exact_source=lock_active && lock_id==decision_plan.object_id &&
    decision_plan.src_addr==pb && src_end=={1'b0,pe} &&
    decision_plan.length_bytes!=0 && decision_plan.length_bytes<=MAX_PAYLOAD;
 wire route_ok=decision_plan.operation==OP_ENCRYPT_EXPORT &&
    decision_plan.route==ROUTE_ENCRYPT && decision_plan.export_allowed &&
    decision_plan.require_auth && decision_plan.require_commit &&
    decision_plan.src_label==LABEL_CONFIDENTIAL &&
    decision_plan.dst_label==LABEL_PUBLIC;
 wire preflight=exact_source && route_ok;
 wire forward_plan=(state==WAIT_PLAN) && decision_valid && decision_allow && preflight;
 assign decision_ready=(state==WAIT_PLAN) && (!decision_allow || !preflight || engine_plan_ready);
 assign busy=lock_active || reader_busy || engine_busy || state!=WAIT_PLAN;
 assign job_done=engine_job_done;
 // A source failure is reported by error_pulse. Engine cancellation can emit
 // further cleanup errors; do not count those as additional completed jobs.
 assign job_error=error_pulse || (engine_job_error && state!=ABORTING);
 assign job_rejected=reject_pulse || engine_job_rejected;
 assign reject_reason=reason_r;
 // Fail closed; owner releases lock on terminal trusted events only.
 locked_execution_top #(.OBJECT_COUNT(OBJECT_COUNT)) owner(
  .clk(clk),.rst_n(rst_n),.cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
  .cmd_object_id(cmd_object_id),.cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
  .provision_valid(provision_valid),.provision_ready(provision_ready),
  .provision_slot(provision_slot),.provision_entry(provision_entry),
  .mem_arvalid(verify_arvalid),.mem_arready(verify_arready),.mem_araddr(verify_araddr),
  .mem_rvalid(verify_rvalid),.mem_rready(verify_rready),
  .mem_rdata(verify_rdata),.mem_rresp(verify_rresp),
  .trusted_mac_key(trusted_mac_key),.authority_operations(authority_operations),
  .authority_routes(authority_routes),.authority_key_policy_id(authority_key_policy_id),
  .authority_destination_ok(authority_destination_ok),
  .authority_declassify_ok(authority_declassify_ok),
  .rsp_valid(decision_valid),.rsp_ready(decision_ready),.rsp_allow(decision_allow),
  .rsp_error(decision_error),.rsp_plan(decision_plan),
  .job_done(engine_job_done),.job_abort(engine_job_error || error_pulse || reject_pulse),
  .lock_active(lock_active),.lock_object_id(lock_id),
  .lock_header_base(hb),.lock_header_limit(he),
  .lock_payload_base(pb),.lock_payload_limit(pe),
  .writer_quiescent(writer_quiescent),
  .wr_valid(wr_valid),.wr_ready(wr_ready),.wr_addr(wr_addr),.wr_bytes(wr_bytes),
  .wr_denied(wr_denied),.mem_wr_valid(mem_wr_valid),.mem_wr_ready(mem_wr_ready)
 );
 locked_payload_reader reader(
  .clk(clk),.rst_n(rst_n),.start(reader_start),.abort(reader_abort),
  .base_addr(read_base),.length_bytes(read_length),
  .m_axi_araddr(source_araddr),.m_axi_arlen(source_arlen),
  .m_axi_arsize(source_arsize),.m_axi_arburst(source_arburst),
  .m_axi_arvalid(source_arvalid),.m_axi_arready(source_arready),
  .m_axi_rdata(source_rdata),.m_axi_rresp(source_rresp),
  .m_axi_rlast(source_rlast),.m_axi_rvalid(source_rvalid),
  .m_axi_rready(source_rready),
  .byte_valid(reader_byte_valid),.byte_ready(reader_byte_ready),
  .byte_data(reader_byte),.done(reader_done),.error(reader_error),.busy(reader_busy)
 );
 staged_export_top #(.MAX_AAD(1),.MAX_PAYLOAD(MAX_PAYLOAD),.ADDR_W(READ_AW)) exporter(
  .clk(clk),.rst_n(rst_n),.plan_valid(forward_plan),.plan_ready(engine_plan_ready),
  .plan(decision_plan),.trusted_export_grant(authority_declassify_ok),
  .authorized_key_policy_id(authority_key_policy_id),
  .export_base(32'h00003000),.export_limit(33'h00004000),
  .abort(cancel_engine || reader_error),
  .provision_valid(crypto_provision_valid),.provision_slot(crypto_provision_slot),
  .provision_key(crypto_provision_key),.provision_nonce_seed(crypto_nonce_seed),
  .provision_ready(crypto_provision_ready),
  .aad_length(16'd0),.aad_valid(1'b0),.aad_ready(),.aad_data(8'd0),
  .payload_valid(reader_byte_valid && state==READ_SOURCE),
  .payload_ready(reader_byte_ready),.payload_data(reader_byte),
  .trusted_clear(trusted_clear),.read_index(read_index),
  .read_valid(read_valid),.read_data(read_data),
  .result_published(result_published),.result_tag(result_tag),.result_nonce(result_nonce),
  .result_addr(result_addr),.result_length(result_length),
  .result_object_id(result_object_id),.protocol_error(stage_protocol_error),
  .job_done(engine_job_done),.job_rejected(engine_job_rejected),
  .job_error(engine_job_error),.busy(engine_busy)
 );
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin
   state<=WAIT_PLAN;read_base<=0;read_length<=0;reader_start<=0;
   reader_abort<=0;cancel_engine<=0;error_pulse<=0;reject_pulse<=0;reason_r<=0;
  end else begin
   reader_start<=0;reader_abort<=0;cancel_engine<=0;
   error_pulse<=0;reject_pulse<=0;
   case(state)
    WAIT_PLAN: if(decision_valid && decision_ready) begin
     if(!decision_allow || !preflight) begin
       // Denied by owner: it releases itself; allowed-but-bad plan must abort.
       reject_pulse<=1;
       reason_r<=!decision_allow ? decision_error : 3'd5;
     end else begin
       read_base<=decision_plan.src_addr;read_length<=decision_plan.length_bytes;
       reader_start<=1;state<=READ_SOURCE;
     end
    end
    READ_SOURCE: if(reader_error) begin
       cancel_engine<=1;error_pulse<=1;state<=ABORTING;
    end else if(reader_done) state<=WAIT_EXPORT;
    WAIT_EXPORT: if(engine_job_done || engine_job_error || stage_protocol_error)
       state<=WAIT_PLAN;
    ABORTING: if(!engine_busy && !reader_busy) state<=WAIT_PLAN;
    default: state<=WAIT_PLAN;
   endcase
  end
 end
endmodule
