module object_policy_engine import caitsithe_pkg::*; (
  input  logic request_valid,
  output logic request_ready,
  input  logic [15:0] request_job_id,
  input  logic [31:0] request_operation, // exactly one OP_* bit
  input  logic [31:0] request_dst_addr,
  // Header already STRUCTURALLY and CRYPTOGRAPHICALLY validated upstream.
  input  object_header_t header,
  input  object_entry_t entry,
  input  logic authenticated_object,
  // Grants supplied by trusted authority, NEVER CPU-configurable policy bits.
  input  logic [31:0] authority_operations,
  input  logic [31:0] authority_routes,
  input  logic [31:0] authorized_key_policy_id,
  input  logic        destination_authorized,
  input  logic        declassify_authorized,
  output logic        decision_valid,
  input  logic        decision_ready,
  output logic        decision_allow,
  output execution_plan_t decision_plan
);
  logic [31:0] route_mask;
  route_t route_selected;
  logic req_onehot, export_op, can_execute;
  logic [32:0] payload_end;
  always @* begin
    route_selected = ROUTE_BYPASS;
    case (request_operation)
      OP_INTERNAL_COPY:  route_selected=ROUTE_BYPASS;
      OP_ENCRYPT_EXPORT: route_selected=ROUTE_ENCRYPT;
      OP_DECRYPT_IMPORT: route_selected=ROUTE_DECRYPT;
      OP_ORACLE_COMPARE: route_selected=ROUTE_ORACLE;
      OP_TRANSFORM:      route_selected=ROUTE_TRANSFORM_ENCRYPT;
      default:          route_selected=ROUTE_BYPASS;
    endcase
    route_mask = 32'h1 << route_selected;
    req_onehot = (request_operation != 0) &&
                 ((request_operation & (request_operation-1)) == 0) &&
                 ((request_operation & ~OP_MASK_V1)==0);
    export_op = (request_operation == OP_ENCRYPT_EXPORT);
    payload_end = {1'b0,entry.payload_addr}+{1'b0,entry.payload_bytes};
    can_execute = authenticated_object && entry.valid && entry.state == OBJ_SEALED &&
       entry.classification != LABEL_INVALID &&
       entry.object_id == header.object_id &&
       entry.object_version == header.object_version &&
       entry.payload_bytes != 0 &&
       header.payload_length == {32'b0,entry.payload_bytes} &&
       entry.policy_id == header.policy_id &&
       payload_end <= 33'h1_0000_0000 &&
       req_onehot && ((header.allowed_operations & request_operation) != 0) &&
       ((authority_operations & request_operation) != 0) &&
       ((header.allowed_routes & route_mask) != 0) &&
       ((authority_routes & route_mask) != 0) &&
       destination_authorized &&
       (!export_op || (declassify_authorized &&
         header.key_policy_id == authorized_key_policy_id));
    decision_allow = can_execute;
    decision_plan = '0;
    decision_plan.job_id = request_job_id;
    decision_plan.object_id = entry.object_id;
    decision_plan.object_version = entry.object_version;
    decision_plan.src_addr = entry.payload_addr;
    decision_plan.dst_addr = request_dst_addr;
    decision_plan.length_bytes = entry.payload_bytes;
    decision_plan.operation = request_operation;
    decision_plan.route = route_selected;
    decision_plan.key_policy_id = header.key_policy_id;
    decision_plan.src_label = entry.classification;
    decision_plan.dst_label = export_op ? LABEL_PUBLIC : entry.classification;
    decision_plan.require_auth = export_op || (request_operation == OP_DECRYPT_IMPORT);
    decision_plan.export_allowed = export_op && can_execute;
    decision_plan.require_commit = 1'b1;
  end
  // Hold all request and authority inputs stable until decision_valid && decision_ready.
  assign request_ready = decision_ready;
  assign decision_valid = request_valid;
endmodule
