// STREAM_DISPATCH demonstration dispatcher: receives a trusted execution_plan_t and
// selects either a direct bypass or a TEST-only transform operator.
// NOT a DMA, cryptographic primitive, output guard, or security boundary.
// Single job at a time; the final output handshake (not router input done)
// produces job_done. No next job before previous completion/abort.
module tagged_execution_dispatch import caitsithe_pkg::*; #(
    parameter int DATA_W = 32
)(
    input logic clk, rst_n,
    input logic plan_valid, output logic plan_ready,
    input execution_plan_t plan,
    input logic abort,
    output logic busy,
    output logic job_done,
    output logic job_error,
    output logic [15:0] completed_job_id,
    input logic s_valid, output logic s_ready,
    input logic [DATA_W-1:0] s_data,
    input logic [DATA_W/8-1:0] s_keep,
    input logic [1:0] s_user,
    input logic s_last,
    output logic m_valid, input logic m_ready,
    output logic [DATA_W-1:0] m_data,
    output logic [DATA_W/8-1:0] m_keep,
    output logic [1:0] m_user,
    output logic m_last
);
    typedef enum logic [1:0] { IDLE, CONFIGURE, RUN } state_t;
    state_t state;
    execution_plan_t current_plan;
    logic route_ready, route_busy, route_done, route_error;
    logic b_valid,b_ready,b_last,c_valid,c_ready,c_last;
    logic [DATA_W-1:0] b_data,c_data;
    logic [DATA_W/8-1:0] b_keep,c_keep;
    logic [1:0] b_user,c_user;
    logic t_valid,t_ready,t_last;
    logic [DATA_W-1:0] t_data;
    logic [DATA_W/8-1:0] t_keep;
    logic [1:0] t_user;
    logic route_is_crypto;
    logic plan_acceptable;
    logic [31:0] seen_bytes;
    logic [31:0] beat_bytes;
    logic [32:0] next_bytes;
    logic malformed;
    wire s_ready_int;

    // Reject caller-provided unsupported or contradictory plans. The plan
    // MUST still originate from a trusted controller. This is defense-in-depth.
    assign plan_acceptable =
      ((plan.route == ROUTE_BYPASS && plan.operation == OP_INTERNAL_COPY) ||
       (plan.route == ROUTE_ENCRYPT && plan.operation == OP_ENCRYPT_EXPORT)) &&
       (plan.length_bytes != 0) && (plan.src_label != LABEL_INVALID) &&
       (plan.dst_label != LABEL_INVALID) &&
       (plan.route != ROUTE_ENCRYPT || (plan.require_auth && plan.export_allowed));

    assign plan_ready = (state == IDLE);
    assign busy = (state != IDLE);
    assign route_is_crypto = current_plan.route == ROUTE_ENCRYPT;

    caitsithe_stream_router #(.DATA_W(DATA_W)) router (
      .clk(clk), .rst_n(rst_n),
      .route_load(state == CONFIGURE), .route_id(current_plan.route),
      .route_ready(route_ready), .abort(abort || malformed),
      .s_valid(s_valid && state == RUN && !malformed), .s_ready(s_ready_int),
      .s_data(s_data), .s_keep(s_keep), .s_user(s_user), .s_last(s_last),
      .bypass_valid(b_valid), .bypass_ready(b_ready),
      .bypass_data(b_data), .bypass_keep(b_keep),
      .bypass_user(b_user), .bypass_last(b_last),
      .crypto_valid(c_valid), .crypto_ready(c_ready),
      .crypto_data(c_data), .crypto_keep(c_keep),
      .crypto_user(c_user), .crypto_last(c_last),
      .busy(route_busy), .done(route_done), .error(route_error)
    );
    assign s_ready = (state == RUN && !abort && !malformed) ? s_ready_int : 1'b0;
    stream_demo_transform #(.DATA_W(DATA_W)) demo_transform (
      .in_valid(c_valid),.in_ready(c_ready),.in_data(c_data),
      .in_keep(c_keep),.in_user(c_user),.in_last(c_last),
      .out_valid(t_valid),.out_ready(t_ready),.out_data(t_data),
      .out_keep(t_keep),.out_user(t_user),.out_last(t_last)
    );
    // The selected lane drives a single output (mux after router).
    // Only complete, length-conformant beats are allowed to leave.
    always @* begin
      beat_bytes = 0;
      for (integer k=0;k<DATA_W/8;k=k+1)
        if (s_keep[k]) beat_bytes=beat_bytes+1;
    end
    assign next_bytes = {1'b0,seen_bytes} + {1'b0,beat_bytes};
    assign malformed = (state == RUN) && s_valid &&
      ((beat_bytes == 0) ||
       (next_bytes > {1'b0,current_plan.length_bytes}) ||
       (s_last != (next_bytes == {1'b0,current_plan.length_bytes})) ||
       (s_user == LABEL_INVALID || s_user > current_plan.src_label));
    assign m_valid = (state == RUN && !abort && !malformed) &&
      (route_is_crypto ? t_valid : b_valid);
    assign m_data = route_is_crypto ? t_data : b_data;
    assign m_keep = route_is_crypto ? t_keep : b_keep;
    assign m_user = route_is_crypto ? t_user : b_user;
    assign m_last = route_is_crypto ? t_last : b_last;
    assign b_ready = (state == RUN && !abort && !malformed && !route_is_crypto) && m_ready;
    assign t_ready = (state == RUN && !abort && !malformed && route_is_crypto) && m_ready;

    always_ff @(posedge clk or negedge rst_n) begin
      if (!rst_n) begin
        state <= IDLE; current_plan <= '0;
        job_done <= 0; job_error <= 0; completed_job_id <= 0;
        seen_bytes <= 0;
      end else begin
        job_done <= 0;
        job_error <= 0;
        case (state)
          IDLE: if (plan_valid && plan_ready) begin
            current_plan <= plan;
            completed_job_id <= plan.job_id;
            seen_bytes <= 0;
            if (plan_acceptable && !abort) state <= CONFIGURE;
            else job_error <= 1;
          end
          CONFIGURE: begin
            if (abort) begin
              state <= IDLE; job_error <= 1;
            end else if (route_ready) state <= RUN;
          end
          RUN: begin
            if (abort || route_error || malformed) begin
              state <= IDLE; job_error <= 1;
            end else if (m_valid && m_ready) begin
              seen_bytes <= next_bytes[31:0];
              if (m_last) begin
                state <= IDLE;
                job_done <= 1;
              end
            end
          end
          default: state <= IDLE;
        endcase
      end
    end
endmodule
