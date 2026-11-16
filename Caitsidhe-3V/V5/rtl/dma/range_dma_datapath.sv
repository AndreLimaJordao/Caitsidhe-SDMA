// RANGE_DMA: trusted plan -> guarded, single-outstanding AXI4-Lite-compatible
// 32-bit memory transactions -> STREAM_DISPATCH AXI-Stream dispatcher -> AXI write.
// AXI4 single beat: ARLEN/AWLEN=0, ARSIZE/AWSIZE=2, INCR.
// One beat buffered at a time: deliberately low-throughput, easy to verify.
// This is a functional integration milestone, NOT yet a complete security HSM:
// no external-master firewall, authenticated headers, tag RAM or AEAD.
module range_dma_datapath import caitsithe_pkg::*; #(
    parameter logic [31:0] SECURE_BASE = 32'h00001000,
    parameter logic [32:0] SECURE_LIMIT = 33'h00002000
)(
    input logic clk, rst_n,
    input logic plan_valid, output logic plan_ready,
    input execution_plan_t plan,
    output logic busy, done, error,
    output logic [15:0] completed_job_id,
    output logic [31:0] transferred_bytes,
    // AXI4 read master, single-beat
    output logic [31:0] m_axi_araddr,
    output logic [7:0] m_axi_arlen,
    output logic [2:0] m_axi_arsize,
    output logic [1:0] m_axi_arburst,
    output logic m_axi_arvalid, input logic m_axi_arready,
    input logic [31:0] m_axi_rdata,
    input logic [1:0] m_axi_rresp,
    input logic m_axi_rlast, input logic m_axi_rvalid,
    output logic m_axi_rready,
    // AXI4 write master, single-beat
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
    typedef enum logic [3:0] {
      IDLE, DISPATCH_PLAN, READ_ADDR, READ_DATA, STREAM,
      WRITE_ADDR, WRITE_DATA, WRITE_RESP, FAIL
    } state_t;
    state_t state;
    execution_plan_t active_plan;
    logic guard_allow;
    logic dp_plan_ready, dp_busy, dp_done, dp_error;
    logic [15:0] dp_job_id;
    logic [31:0] offset_bytes, read_word, write_word;
    logic [3:0] keep_reg, write_keep;
    logic last_reg, write_last;
    logic s_ready, out_valid, out_last;
    logic [31:0] out_data;
    logic [3:0] out_keep;
    logic [1:0] out_user;
    logic [31:0] remaining;
    logic [3:0] computed_keep;
    logic [2:0] byte_count;
    logic dp_abort;

    range_memory_guard #(.SECURE_BASE(SECURE_BASE),.SECURE_LIMIT(SECURE_LIMIT)) guard (
       .plan(plan), .allow(guard_allow));
    execution_dispatch #(.DATA_W(32)) dispatcher (
      .clk(clk), .rst_n(rst_n),
      .plan_valid(state == DISPATCH_PLAN), .plan_ready(dp_plan_ready),
      .plan(active_plan), .abort(dp_abort), .busy(dp_busy),
      .job_done(dp_done), .job_error(dp_error),
      .completed_job_id(dp_job_id),
      .s_valid(state == STREAM), .s_ready(s_ready), .s_data(read_word),
      .s_keep(keep_reg), .s_user(active_plan.src_label), .s_last(last_reg),
      .m_valid(out_valid), .m_ready(state == STREAM),
      .m_data(out_data), .m_keep(out_keep), .m_user(out_user), .m_last(out_last)
    );

    assign plan_ready = state == IDLE;
    assign busy = state != IDLE;
    assign m_axi_araddr = active_plan.src_addr + offset_bytes;
    assign m_axi_awaddr = active_plan.dst_addr + offset_bytes;
    assign m_axi_arlen = 8'd0;
    assign m_axi_awlen = 8'd0;
    assign m_axi_arsize = 3'd2;
    assign m_axi_awsize = 3'd2;
    assign m_axi_arburst = 2'b01;
    assign m_axi_awburst = 2'b01;
    assign m_axi_arvalid = state == READ_ADDR;
    assign m_axi_rready = state == READ_DATA;
    assign m_axi_awvalid = state == WRITE_ADDR;
    assign m_axi_wvalid = state == WRITE_DATA;
    assign m_axi_wdata = write_word;
    assign m_axi_wstrb = write_keep;
    assign m_axi_wlast = 1'b1;
    assign m_axi_bready = state == WRITE_RESP;
    assign dp_abort = state == FAIL;
    assign remaining = active_plan.length_bytes - offset_bytes;
    assign computed_keep = remaining >= 32'd4 ? 4'hF :
                           remaining == 32'd3 ? 4'h7 :
                           remaining == 32'd2 ? 4'h3 : 4'h1;
    always @* begin
       byte_count = {2'b0,write_keep[0]} + {2'b0,write_keep[1]} +
                    {2'b0,write_keep[2]} + {2'b0,write_keep[3]};
    end
    always_ff @(posedge clk or negedge rst_n) begin
      if (!rst_n) begin
        state <= IDLE; active_plan <= '0;
        done <= 0; error <= 0; completed_job_id <= 0;
        transferred_bytes <= 0; offset_bytes <= 0;
        read_word <= 0; write_word <= 0;
        keep_reg <= 0; write_keep <= 0;
        last_reg <= 0; write_last <= 0;
      end else begin
        done <= 0;
        error <= 0;
        case (state)
          IDLE: if (plan_valid && plan_ready) begin
            active_plan <= plan;
            completed_job_id <= plan.job_id;
            transferred_bytes <= 0;
            offset_bytes <= 0;
            if (guard_allow) state <= DISPATCH_PLAN;
            else begin error <= 1; state <= IDLE; end
          end
          DISPATCH_PLAN: if (dp_plan_ready) state <= READ_ADDR;
          READ_ADDR: if (m_axi_arready) state <= READ_DATA;
          READ_DATA: if (m_axi_rvalid) begin
            if (m_axi_rresp != 2'b00 || !m_axi_rlast) state <= FAIL;
            else begin
              read_word <= m_axi_rdata;
              keep_reg <= computed_keep;
              last_reg <= remaining <= 32'd4;
              state <= STREAM;
            end
          end
          STREAM: if (out_valid && s_ready) begin
            // In RANGE_DMA the bypass is combinational: both stream handshakes
            // occur together. Check equality explicitly to catch integration faults.
            if (out_last != last_reg ||
                out_keep != keep_reg || out_user != active_plan.src_label) begin
              state <= FAIL;
            end else begin
              write_word <= out_data;
              write_keep <= out_keep;
              write_last <= out_last;
              state <= WRITE_ADDR;
            end
          end
          WRITE_ADDR: if (m_axi_awready) state <= WRITE_DATA;
          WRITE_DATA: if (m_axi_wready) state <= WRITE_RESP;
          WRITE_RESP: if (m_axi_bvalid) begin
            if (m_axi_bresp != 2'b00 || dp_error) state <= FAIL;
            else begin
              transferred_bytes <= transferred_bytes + {29'b0,byte_count};
              if (write_last) begin
                done <= 1;
                state <= IDLE;
              end else begin
                offset_bytes <= offset_bytes + 32'd4;
                state <= READ_ADDR;
              end
            end
          end
          FAIL: begin
            error <= 1;
            state <= IDLE;
          end
          default: state <= FAIL;
        endcase
      end
    end
endmodule
