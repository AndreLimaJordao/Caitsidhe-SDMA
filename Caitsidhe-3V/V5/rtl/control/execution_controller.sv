// POLICY_CONTROL: single-request object-to-plan controller.
// This is NOT a cryptographic verifier. The verify_* interface MUST connect
// exclusively to a trusted component that authenticates the header, payload
// binding, object version, authority grants, and destination permissions.
module execution_controller import caitsithe_pkg::*; #(
  parameter int OBJECT_COUNT = 64,
  parameter logic [31:0] SUPPORTED_ROUTE_MASK = 32'h0000_0003
) (
  input  logic            clk,
  input  logic            rst_n,

  // Untrusted caller: may request, not grant, authority.
  input  logic            cmd_valid,
  output logic            cmd_ready,
  input  logic [63:0]     cmd_object_id,
  input  logic [31:0]     cmd_operation,
  input  logic [31:0]     cmd_dst_addr,

  // Trusted-only provisioning port; never directly map into CPU AXI-Lite.
  input  logic                                      provision_valid,
  output logic                                      provision_ready,
  input  logic [(OBJECT_COUNT <= 1 ? 1 : $clog2(OBJECT_COUNT))-1:0] provision_slot,
  input  object_entry_t                             provision_entry,

  // Request to a trusted verifier + authority/policy store.
  output logic            verify_valid,
  input  logic            verify_ready,
  output object_entry_t   verify_entry,
  // Valid response is accepted ONLY during pending verifier transaction.
  input  logic            verified_valid,
  output logic            verified_ready,
  input  logic            verified_ok,
  input  object_header_t  verified_header,
  input  logic [31:0]     verified_authority_operations,
  input  logic [31:0]     verified_authority_routes,
  input  logic [31:0]     verified_key_policy_id,
  input  logic            verified_destination_authorized,
  input  logic            verified_declassify_authorized,

  // One result per accepted command. Hold stable until rsp_ready.
  output logic            rsp_valid,
  input  logic            rsp_ready,
  output logic            rsp_allow,
  output logic [2:0]      rsp_error,
  output execution_plan_t rsp_plan
);
  localparam logic [2:0] ERR_NONE=3'd0, ERR_NOT_FOUND=3'd1,
                         ERR_NOT_SEALED=3'd2, ERR_VERIFY=3'd3,
                         ERR_POLICY=3'd4;
  typedef enum logic [2:0] {
    ST_IDLE, ST_LOOKUP, ST_LOOKUP_WAIT, ST_VERIFY_SEND,
    ST_VERIFY_WAIT, ST_DECIDE, ST_RESPONSE
  } state_t;
  state_t state;

  logic [63:0] request_id;
  logic [31:0] request_op, request_dst;
  logic [15:0] next_job_id, active_job_id;
  object_entry_t entry_reg;
  object_header_t header_reg;
  logic auth_ok_reg;
  logic [31:0] authority_ops_reg, authority_routes_reg, key_policy_reg;
  logic dest_grant_reg, declass_grant_reg;
  logic lookup_valid, lookup_ready, index_rsp_valid, index_rsp_found;
  object_entry_t index_rsp_entry;
  logic policy_decision_valid, policy_decision_allow;
  logic policy_route_supported;
  logic index_provision_ready;
  execution_plan_t policy_plan;

  caitsithe_object_index #(.OBJECT_COUNT(OBJECT_COUNT)) index_inst (
    .clk(clk), .rst_n(rst_n),
    .lookup_valid(lookup_valid), .lookup_ready(lookup_ready),
    .lookup_id(request_id), .rsp_valid(index_rsp_valid),
    .rsp_ready(state == ST_LOOKUP_WAIT), .rsp_found(index_rsp_found),
    .rsp_entry(index_rsp_entry), .provision_valid(provision_valid && state == ST_IDLE),
    .provision_ready(index_provision_ready), .provision_slot(provision_slot),
    .provision_entry(provision_entry)
  );

  object_policy_engine policy_inst (
    .request_valid(state == ST_DECIDE), .request_ready(),
    .request_job_id(active_job_id), .request_operation(request_op),
    .request_dst_addr(request_dst), .header(header_reg), .entry(entry_reg),
    .authenticated_object(auth_ok_reg),
    .authority_operations(authority_ops_reg),
    .authority_routes(authority_routes_reg),
    .authorized_key_policy_id(key_policy_reg),
    .destination_authorized(dest_grant_reg),
    .declassify_authorized(declass_grant_reg),
    .decision_valid(policy_decision_valid), .decision_ready(1'b1),
    .decision_allow(policy_decision_allow), .decision_plan(policy_plan)
  );

  assign cmd_ready = (state == ST_IDLE) && !provision_valid;
  assign provision_ready = (state == ST_IDLE) && index_provision_ready;
  assign policy_route_supported =
    ((SUPPORTED_ROUTE_MASK & (32'h1 << policy_plan.route)) != 0);
  assign lookup_valid = (state == ST_LOOKUP);
  assign verify_valid = (state == ST_VERIFY_SEND);
  assign verify_entry = entry_reg;
  assign verified_ready = (state == ST_VERIFY_WAIT);
  assign rsp_valid = (state == ST_RESPONSE);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= ST_IDLE;
      request_id <= '0; request_op <= '0; request_dst <= '0;
      next_job_id <= 16'd1; active_job_id <= '0;
      entry_reg <= '0; header_reg <= '0;
      auth_ok_reg <= 1'b0; authority_ops_reg <= '0;
      authority_routes_reg <= '0; key_policy_reg <= '0;
      dest_grant_reg <= 1'b0; declass_grant_reg <= 1'b0;
      rsp_allow <= 1'b0; rsp_error <= ERR_NONE; rsp_plan <= '0;
    end else begin
      case (state)
        ST_IDLE: if (cmd_valid && cmd_ready) begin
          request_id <= cmd_object_id;
          request_op <= cmd_operation;
          request_dst <= cmd_dst_addr;
          active_job_id <= next_job_id;
          next_job_id <= next_job_id + 16'd1;
          rsp_allow <= 1'b0;
          rsp_error <= ERR_NONE;
          rsp_plan <= '0;
          state <= ST_LOOKUP;
        end
        ST_LOOKUP: if (lookup_ready) state <= ST_LOOKUP_WAIT;
        ST_LOOKUP_WAIT: if (index_rsp_valid) begin
          if (!index_rsp_found) begin
            rsp_error <= ERR_NOT_FOUND;
            state <= ST_RESPONSE;
          end else if (index_rsp_entry.state != OBJ_SEALED) begin
            rsp_error <= ERR_NOT_SEALED;
            state <= ST_RESPONSE;
          end else begin
            entry_reg <= index_rsp_entry;
            state <= ST_VERIFY_SEND;
          end
        end
        ST_VERIFY_SEND: if (verify_ready) state <= ST_VERIFY_WAIT;
        ST_VERIFY_WAIT: if (verified_valid) begin
          // Merely latching a response is not proof of authentication.
          // See README threat-boundary notes for this trusted interface.
          header_reg <= verified_header;
          auth_ok_reg <= verified_ok;
          authority_ops_reg <= verified_authority_operations;
          authority_routes_reg <= verified_authority_routes;
          key_policy_reg <= verified_key_policy_id;
          dest_grant_reg <= verified_destination_authorized;
          declass_grant_reg <= verified_declassify_authorized;
          if (!verified_ok) begin
            rsp_error <= ERR_VERIFY;
            state <= ST_RESPONSE;
          end else state <= ST_DECIDE;
        end
        ST_DECIDE: begin
          rsp_allow <= policy_decision_allow && policy_route_supported;
          if (policy_decision_allow && policy_route_supported) begin
            rsp_plan <= policy_plan;
            rsp_error <= ERR_NONE;
          end else begin
            rsp_plan <= '0;
            rsp_error <= ERR_POLICY;
          end
          state <= ST_RESPONSE;
        end
        ST_RESPONSE: if (rsp_ready) state <= ST_IDLE;
        default: state <= ST_IDLE;
      endcase
    end
  end
endmodule
