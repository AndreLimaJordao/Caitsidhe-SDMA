// TAGGED_DMA: trusted plan -> protected per-word tag RAM -> AXI4/AXI-Stream DMA
// 32-bit memory transactions -> STREAM_DISPATCH AXI-Stream dispatcher -> AXI write.
// AXI4 single beat: ARLEN/AWLEN=0, ARSIZE/AWSIZE=2, INCR.
// One beat buffered at a time: deliberately low-throughput, easy to verify.
// This is a functional integration milestone, NOT yet a complete security HSM:
// no external-master firewall, authenticated headers or AEAD.
module tagged_dma_datapath import caitsithe_pkg::*; #(
    parameter logic [31:0] SECURE_BASE = 32'h00001000,
    parameter logic [32:0] SECURE_LIMIT = 33'h00002000,
    parameter integer TAG_WORDS = 1024,
    parameter integer MAX_UPDATES = 16,
    parameter integer TAG_INDEX_W = (TAG_WORDS <= 1 ? 1 : $clog2(TAG_WORDS))
)(
    input logic clk, rst_n,
    input logic plan_valid, output logic plan_ready,
    input execution_plan_t plan,
    // Trusted-only tag provisioning, not CPU-accessible.
    input logic tag_init_valid,
    input logic [TAG_INDEX_W-1:0] tag_init_index,
    input logic [1:0] tag_init_value,
    output logic tag_init_ready,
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
      WRITE_ADDR, WRITE_DATA, WRITE_RESP, CHECK_TAG, STAGE_TAG, COMMIT_TAG, FAIL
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
    logic tag_active, tag_stage_ready;
    logic [31:0] tag_staged_count;
    logic [1:0] current_src_tag;
    logic [1:0] src_tag, dst_tag;
    logic [TAG_INDEX_W-1:0] src_index, dst_index;
    logic [1:0] staged_label;
    wire begin_tags = (state == IDLE && plan_valid && plan_ready && guard_allow);
    wire stage_tags = state == STAGE_TAG;
    wire commit_tags = state == COMMIT_TAG;
    wire abort_tags = state == FAIL;
    assign src_index = (active_plan.src_addr + offset_bytes - SECURE_BASE) >> 2;
    assign dst_index = (active_plan.dst_addr + offset_bytes - SECURE_BASE) >> 2;
    classification_tag_ram #(.WORDS(TAG_WORDS),.MAX_UPDATES(MAX_UPDATES),
      .INDEX_W(TAG_INDEX_W)) tag_memory (
      .clk(clk),.rst_n(rst_n),.init_valid(tag_init_valid),
      .init_index(tag_init_index),.init_tag(tag_init_value),.init_ready(tag_init_ready),
      .src_index(src_index),.src_tag(src_tag),.dst_index(dst_index),.dst_tag(dst_tag),
      .begin_job(begin_tags),.stage_valid(stage_tags),.stage_ready(tag_stage_ready),
      .stage_index(dst_index),.stage_tag(staged_label),
      .commit_job(commit_tags),.abort_job(abort_tags),
      .active(tag_active),.staged_count(tag_staged_count));

    tagged_memory_guard #(.SECURE_BASE(SECURE_BASE),.SECURE_LIMIT(SECURE_LIMIT),.MAX_UPDATES(MAX_UPDATES),.TAG_WORDS(TAG_WORDS)) guard (
       .plan(plan), .allow(guard_allow));
    tagged_execution_dispatch #(.DATA_W(32)) dispatcher (
      .clk(clk), .rst_n(rst_n),
      .plan_valid(state == DISPATCH_PLAN), .plan_ready(dp_plan_ready),
      .plan(active_plan), .abort(dp_abort), .busy(dp_busy),
      .job_done(dp_done), .job_error(dp_error),
      .completed_job_id(dp_job_id),
      .s_valid(state == STREAM), .s_ready(s_ready), .s_data(read_word),
      .s_keep(keep_reg), .s_user(current_src_tag), .s_last(last_reg),
      .m_valid(out_valid), .m_ready(state == STREAM),
      .m_data(out_data), .m_keep(out_keep), .m_user(out_user), .m_last(out_last)
    );

    assign plan_ready = state == IDLE && tag_init_ready;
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
        current_src_tag <= LABEL_INVALID; staged_label <= LABEL_INVALID;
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
          DISPATCH_PLAN: if (dp_plan_ready) state <= CHECK_TAG;
          CHECK_TAG: begin
            // No untrusted TUSER: lookup the source and destination in protected RAM.
            // Source labels must be bounded by the plan; never downgrade destination.
            if (src_tag == LABEL_INVALID || dst_tag == LABEL_INVALID ||
                src_tag > active_plan.src_label ||
                dst_tag > active_plan.dst_label) state <= FAIL;
            else begin
              current_src_tag <= src_tag;
              staged_label <= (src_tag > dst_tag) ? src_tag : dst_tag;
              if (active_plan.dst_label > src_tag &&
                  active_plan.dst_label > dst_tag)
                staged_label <= active_plan.dst_label;
              state <= READ_ADDR;
            end
          end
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
                out_keep != keep_reg || out_user != current_src_tag) begin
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
              state <= STAGE_TAG;
            end
          end
          STAGE_TAG: if (tag_stage_ready) begin
            if (write_last) state <= COMMIT_TAG;
            else begin offset_bytes <= offset_bytes + 32'd4; state <= CHECK_TAG; end
          end
          COMMIT_TAG: begin
            done <= 1;
            state <= IDLE;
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
