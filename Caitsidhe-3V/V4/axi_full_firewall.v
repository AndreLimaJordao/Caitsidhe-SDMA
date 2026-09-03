`timescale 1ns/1ps

// Firewall AXI4-Full entre o Core e a memoria protegida.
// Permite apenas bursts FIXED/INCR cujo intervalo completo termina antes de
// SECURE_BASE_ADDR. Bursts WRAP sao rejeitados. Uma transacao pendente por
// direcao e suficiente para o caminho de controle do Core.
module axi_full_firewall #(
    parameter integer ADDR_W = 32,
    parameter integer DATA_W = 32,
    parameter integer ID_W = 4,
    parameter [ADDR_W-1:0] SECURE_BASE_ADDR = 32'h8000_0000
) (
    input wire clk, input wire rst_n,
    input wire [ID_W-1:0] s_axi_awid,
    input wire [ADDR_W-1:0] s_axi_awaddr,
    input wire [7:0] s_axi_awlen,
    input wire [2:0] s_axi_awsize,
    input wire [1:0] s_axi_awburst,
    input wire s_axi_awvalid, output wire s_axi_awready,
    input wire [DATA_W-1:0] s_axi_wdata,
    input wire [(DATA_W/8)-1:0] s_axi_wstrb,
    input wire s_axi_wlast, input wire s_axi_wvalid, output wire s_axi_wready,
    output wire [ID_W-1:0] s_axi_bid, output wire [1:0] s_axi_bresp,
    output wire s_axi_bvalid, input wire s_axi_bready,
    input wire [ID_W-1:0] s_axi_arid,
    input wire [ADDR_W-1:0] s_axi_araddr,
    input wire [7:0] s_axi_arlen,
    input wire [2:0] s_axi_arsize,
    input wire [1:0] s_axi_arburst,
    input wire s_axi_arvalid, output wire s_axi_arready,
    output wire [ID_W-1:0] s_axi_rid,
    output wire [DATA_W-1:0] s_axi_rdata, output wire [1:0] s_axi_rresp,
    output wire s_axi_rlast, output wire s_axi_rvalid, input wire s_axi_rready,
    output wire [ID_W-1:0] m_axi_awid,
    output wire [ADDR_W-1:0] m_axi_awaddr,
    output wire [7:0] m_axi_awlen, output wire [2:0] m_axi_awsize,
    output wire [1:0] m_axi_awburst, output wire m_axi_awvalid,
    input wire m_axi_awready,
    output wire [DATA_W-1:0] m_axi_wdata,
    output wire [(DATA_W/8)-1:0] m_axi_wstrb,
    output wire m_axi_wlast, output wire m_axi_wvalid, input wire m_axi_wready,
    input wire [ID_W-1:0] m_axi_bid, input wire [1:0] m_axi_bresp,
    input wire m_axi_bvalid, output wire m_axi_bready,
    output wire [ID_W-1:0] m_axi_arid,
    output wire [ADDR_W-1:0] m_axi_araddr,
    output wire [7:0] m_axi_arlen, output wire [2:0] m_axi_arsize,
    output wire [1:0] m_axi_arburst, output wire m_axi_arvalid,
    input wire m_axi_arready,
    input wire [ID_W-1:0] m_axi_rid, input wire [DATA_W-1:0] m_axi_rdata,
    input wire [1:0] m_axi_rresp, input wire m_axi_rlast,
    input wire m_axi_rvalid, output wire m_axi_rready,
    output wire irq_violation
);
    localparam [1:0] BURST_FIXED = 2'b00;
    localparam [1:0] BURST_INCR = 2'b01;
    wire [63:0] secure_base = {{(64-ADDR_W){1'b0}}, SECURE_BASE_ADDR};
    wire [63:0] aw_bytes = 64'd1 << s_axi_awsize;
    wire [63:0] ar_bytes = 64'd1 << s_axi_arsize;
    wire [63:0] aw_beats = {56'd0, s_axi_awlen} + 64'd1;
    wire [63:0] ar_beats = {56'd0, s_axi_arlen} + 64'd1;
    wire [63:0] aw_span = s_axi_awburst == BURST_FIXED ? aw_bytes : aw_bytes * aw_beats;
    wire [63:0] ar_span = s_axi_arburst == BURST_FIXED ? ar_bytes : ar_bytes * ar_beats;
    wire [63:0] aw_end = {32'd0, s_axi_awaddr} + aw_span - 64'd1;
    wire [63:0] ar_end = {32'd0, s_axi_araddr} + ar_span - 64'd1;
    wire aw_allowed = ((s_axi_awburst == BURST_FIXED) || (s_axi_awburst == BURST_INCR)) &&
                      (aw_end[63:ADDR_W] == 0) && ({32'd0, s_axi_awaddr} < secure_base) && (aw_end < secure_base);
    wire ar_allowed = ((s_axi_arburst == BURST_FIXED) || (s_axi_arburst == BURST_INCR)) &&
                      (ar_end[63:ADDR_W] == 0) && ({32'd0, s_axi_araddr} < secure_base) && (ar_end < secure_base);

    localparam [1:0] W_IDLE=2'd0, W_PASS=2'd1, W_BLOCK=2'd2, W_RESP=2'd3;
    reg [1:0] w_state;
    reg w_block_resp_valid;
    reg w_violation_pulse;
    reg [ID_W-1:0] w_id;
    assign s_axi_awready = (w_state == W_IDLE) && (aw_allowed ? m_axi_awready : 1'b1);
    assign m_axi_awvalid = (w_state == W_IDLE) && aw_allowed && s_axi_awvalid;
    assign m_axi_awid=s_axi_awid; assign m_axi_awaddr=s_axi_awaddr;
    assign m_axi_awlen=s_axi_awlen; assign m_axi_awsize=s_axi_awsize; assign m_axi_awburst=s_axi_awburst;
    assign m_axi_wvalid = (w_state == W_PASS) && s_axi_wvalid;
    assign m_axi_wdata=s_axi_wdata; assign m_axi_wstrb=s_axi_wstrb; assign m_axi_wlast=s_axi_wlast;
    assign s_axi_wready = (w_state == W_PASS) ? m_axi_wready : ((w_state == W_BLOCK) && !w_block_resp_valid);
    assign m_axi_bready = (w_state == W_RESP) && !w_block_resp_valid && s_axi_bready;
    assign s_axi_bid=w_id; assign s_axi_bvalid=(w_state == W_RESP) && (w_block_resp_valid || m_axi_bvalid);
    assign s_axi_bresp=w_block_resp_valid ? 2'b10 : m_axi_bresp;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin w_state<=W_IDLE; w_block_resp_valid<=0; w_violation_pulse<=0; w_id<=0; end
        else begin
            w_violation_pulse<=0;
            case (w_state)
                W_IDLE: if (s_axi_awvalid && s_axi_awready) begin
                    w_id<=s_axi_awid;
                    if (aw_allowed) w_state<=W_PASS;
                    else begin w_state<=W_BLOCK; w_violation_pulse<=1; end
                end
                W_PASS: if (s_axi_wvalid && m_axi_wready) w_state<=W_RESP;
                W_BLOCK: if (s_axi_wvalid && s_axi_wready) begin w_block_resp_valid<=1; w_state<=W_RESP; end
                W_RESP: if (w_block_resp_valid) begin
                    if (s_axi_bready) begin w_block_resp_valid<=0; w_state<=W_IDLE; end
                end else if (m_axi_bvalid && s_axi_bready) w_state<=W_IDLE;
                default: w_state<=W_IDLE;
            endcase
        end
    end

    localparam [1:0] R_IDLE=2'd0, R_PASS=2'd1, R_BLOCK=2'd2;
    reg [1:0] r_state;
    reg r_block_resp_valid;
    reg r_violation_pulse;
    reg [ID_W-1:0] r_id;
    assign s_axi_arready = (r_state == R_IDLE) && (ar_allowed ? m_axi_arready : 1'b1);
    assign m_axi_arvalid = (r_state == R_IDLE) && ar_allowed && s_axi_arvalid;
    assign m_axi_arid=s_axi_arid; assign m_axi_araddr=s_axi_araddr;
    assign m_axi_arlen=s_axi_arlen; assign m_axi_arsize=s_axi_arsize; assign m_axi_arburst=s_axi_arburst;
    assign m_axi_rready=(r_state == R_PASS) && s_axi_rready;
    assign s_axi_rid=r_id; assign s_axi_rdata=r_block_resp_valid ? {DATA_W{1'b0}} : m_axi_rdata;
    assign s_axi_rresp=r_block_resp_valid ? 2'b10 : m_axi_rresp;
    assign s_axi_rlast=r_block_resp_valid ? 1'b1 : m_axi_rlast;
    assign s_axi_rvalid=(r_state == R_PASS) ? m_axi_rvalid : ((r_state == R_BLOCK) && r_block_resp_valid);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin r_state<=R_IDLE; r_block_resp_valid<=0; r_violation_pulse<=0; r_id<=0; end
        else begin
            r_violation_pulse<=0;
            case (r_state)
                R_IDLE: if (s_axi_arvalid && s_axi_arready) begin
                    r_id<=s_axi_arid;
                    if (ar_allowed) r_state<=R_PASS;
                    else begin r_state<=R_BLOCK; r_block_resp_valid<=1; r_violation_pulse<=1; end
                end
                R_PASS: if (m_axi_rvalid && m_axi_rready && m_axi_rlast) r_state<=R_IDLE;
                R_BLOCK: if (r_block_resp_valid && s_axi_rready) begin r_block_resp_valid<=0; r_state<=R_IDLE; end
                default: r_state<=R_IDLE;
            endcase
        end
    end
    assign irq_violation=w_violation_pulse | r_violation_pulse;
endmodule