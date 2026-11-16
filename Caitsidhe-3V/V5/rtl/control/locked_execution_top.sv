// LOCKED_EXECUTION: acquires a source-object reservation BEFORE OBJECT_VERIFICATION reads any bytes.
// Holds it throughout policy decision AND external execution, until job_done
// or job_abort. Locks protect writes only when ALL writers use the gate.
module locked_execution_top import caitsithe_pkg::*; #(
 parameter int OBJECT_COUNT=64
)(
 input wire clk,rst_n,
 input wire cmd_valid, output wire cmd_ready,
 input wire [63:0] cmd_object_id,
 input wire [31:0] cmd_operation,cmd_dst_addr,
 input wire provision_valid,output wire provision_ready,
 input wire [(OBJECT_COUNT<=1 ? 1 : $clog2(OBJECT_COUNT))-1:0] provision_slot,
 input object_entry_t provision_entry,
 // Trusted read-only memory port to OBJECT_VERIFICATION
 output wire mem_arvalid,input wire mem_arready,output wire [31:0] mem_araddr,
 input wire mem_rvalid,output wire mem_rready,input wire [31:0] mem_rdata,input wire [1:0] mem_rresp,
 input wire [255:0] trusted_mac_key,
 input wire [31:0] authority_operations,authority_routes,authority_key_policy_id,
 input wire authority_destination_ok,authority_declassify_ok,
 // One accepted execution plan is held externally by execution dispatch.
 output wire rsp_valid,input wire rsp_ready,output wire rsp_allow,
 output wire [2:0] rsp_error,output execution_plan_t rsp_plan,
 input wire job_done,input wire job_abort,
 output wire lock_active,
 output wire [63:0] lock_object_id,
 output wire [31:0] lock_header_base,lock_header_limit,lock_payload_base,lock_payload_limit,
 // ALL untrusted writes must be admitted here. Transaction-level interface.
 input wire writer_quiescent,
 input wire wr_valid,output wire wr_ready,
 input wire [31:0] wr_addr,wr_bytes,
 output wire wr_denied,
 output wire mem_wr_valid,input wire mem_wr_ready
);
 localparam [2:0] IDLE=0,ACQUIRE=1,VERIFY=2,WAIT_RSP=3,ACTIVE=4,RELEASE=5;
 reg [2:0] state;
 wire ctrl_cmd_ready,ctrl_provision_ready;
 wire verify_valid,verify_ready,verified_valid,verified_ready,verified_ok;
 object_entry_t verify_entry;
 object_header_t auth_header;
 wire [3:0] auth_error;
 wire auth_req_ready;
 wire ctrl_rsp_valid,ctrl_rsp_allow;
 wire [2:0] ctrl_rsp_error;
 execution_plan_t ctrl_rsp_plan;
 wire lock_acquire_ready;
 wire lock_wr_allow;
 wire [31:0] hb,he,pb,pe;
 assign lock_header_base=hb;
 assign lock_header_limit=he;
 assign lock_payload_base=pb;
 assign lock_payload_limit=pe;
 wire lock_protected;
 wire gate_ready;
 wire ctrl_cmd_valid=cmd_valid && (state==IDLE);
 assign cmd_ready=(state==IDLE) && ctrl_cmd_ready;
 assign provision_ready=(state==IDLE) && ctrl_provision_ready;
 // Lookup can reject before there is an entry to lock or authenticate.
 // Forward that response instead of waiting forever for verify_valid.
 wire early_reject=(state==ACQUIRE) && ctrl_rsp_valid && !ctrl_rsp_allow;
 assign rsp_valid=ctrl_rsp_valid && ((state==WAIT_RSP) || early_reject);
 assign rsp_allow=ctrl_rsp_allow;
 assign rsp_error=ctrl_rsp_error;
 assign rsp_plan=ctrl_rsp_plan;
 assign verify_ready=(state==VERIFY) && auth_req_ready;
 execution_controller #(.OBJECT_COUNT(OBJECT_COUNT)) controller(
 .clk(clk),.rst_n(rst_n),.cmd_valid(ctrl_cmd_valid),.cmd_ready(ctrl_cmd_ready),
 .cmd_object_id(cmd_object_id),.cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
 .provision_valid(provision_valid && state==IDLE),.provision_ready(ctrl_provision_ready),
 .provision_slot(provision_slot),.provision_entry(provision_entry),
 .verify_valid(verify_valid),.verify_ready(verify_ready),.verify_entry(verify_entry),
 .verified_valid(verified_valid),.verified_ready(verified_ready),
 .verified_ok(verified_ok),.verified_header(auth_header),
 .verified_authority_operations(authority_operations),
 .verified_authority_routes(authority_routes),
 .verified_key_policy_id(authority_key_policy_id),
 .verified_destination_authorized(authority_destination_ok),
 .verified_declassify_authorized(authority_declassify_ok),
 .rsp_valid(ctrl_rsp_valid),.rsp_ready(rsp_ready && ((state==WAIT_RSP) || early_reject)),
 .rsp_allow(ctrl_rsp_allow),.rsp_error(ctrl_rsp_error),.rsp_plan(ctrl_rsp_plan));
 object_lock lock_inst(
 .clk(clk),.rst_n(rst_n),.acquire_valid(state==ACQUIRE && verify_valid),
 .acquire_ready(lock_acquire_ready),.acquire_entry(verify_entry),
 .writer_quiescent(writer_quiescent),.release_lock(state==RELEASE),
 .locked(lock_active),.locked_object_id(lock_object_id),
 .header_base(hb),.header_limit(he),.payload_base(pb),.payload_limit(pe),
 .wr_valid(wr_valid),.wr_addr(wr_addr),.wr_bytes(wr_bytes),
 .wr_protected(lock_protected),.wr_allow(lock_wr_allow));
 write_admission admission(
 .req_valid(wr_valid),.req_ready(wr_ready),.req_addr(wr_addr),
 .req_bytes(wr_bytes),.lock_wr_allow(lock_wr_allow),
 .deny_fire(wr_denied),.mem_wr_valid(mem_wr_valid),.mem_wr_ready(mem_wr_ready));
 object_verifier auth(
 .clk(clk),.rst_n(rst_n),
 .req_valid(verify_valid && state==VERIFY),.req_ready(auth_req_ready),
 .req_entry(verify_entry),.trusted_mac_key(trusted_mac_key),
 .mem_arvalid(mem_arvalid),.mem_arready(mem_arready),.mem_araddr(mem_araddr),
 .mem_rvalid(mem_rvalid),.mem_rready(mem_rready),.mem_rdata(mem_rdata),.mem_rresp(mem_rresp),
 .rsp_valid(verified_valid),.rsp_ready(verified_ready),
 .rsp_ok(verified_ok),.rsp_error(auth_error),.rsp_header(auth_header));
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) state<=IDLE;
  else case(state)
   IDLE: if(cmd_valid && cmd_ready) state<=ACQUIRE;
   ACQUIRE: if(early_reject && rsp_ready) state<=RELEASE;
            else if(verify_valid && lock_acquire_ready) state<=VERIFY;
   VERIFY: if(verify_valid && auth_req_ready) state<=WAIT_RSP;
   WAIT_RSP: if(ctrl_rsp_valid && rsp_ready) begin
      if(ctrl_rsp_allow) state<=ACTIVE;
      else state<=RELEASE;
   end
   ACTIVE: if(job_done || job_abort) state<=RELEASE;
   RELEASE: state<=IDLE;
   default: state<=RELEASE;
  endcase
 end
endmodule
