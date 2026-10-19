`timescale 1ns/1ps
// Top-level de teste: DMA -> ChaCha20 -> DMA (loop MM2S -> cifra -> S2MM)
module tb_dma_chacha #(
    parameter integer FIFO_DEPTH = 16
) (
    input  wire         clk,
    input  wire         rst_n,

    // AXI4-Lite (configuração do DMA)
    input  wire [5:0]   s_axi_awaddr,
    input  wire         s_axi_awvalid,
    output wire         s_axi_awready,
    input  wire [31:0]  s_axi_wdata,
    input  wire [3:0]   s_axi_wstrb,
    input  wire         s_axi_wvalid,
    output wire         s_axi_wready,
    output wire [1:0]   s_axi_bresp,
    output wire         s_axi_bvalid,
    input  wire         s_axi_bready,
    input  wire [5:0]   s_axi_araddr,
    input  wire         s_axi_arvalid,
    output wire         s_axi_arready,
    output wire [31:0]  s_axi_rdata,
    output wire [1:0]   s_axi_rresp,
    output wire         s_axi_rvalid,
    input  wire         s_axi_rready,

    // AXI4 leitura (MM2S) - memória de 34 bits (dado + taint)
    output wire [31:0]  m_axi_mm2s_araddr,
    output wire [7:0]   m_axi_mm2s_arlen,
    output wire [2:0]   m_axi_mm2s_arsize,
    output wire [1:0]   m_axi_mm2s_arburst,
    output wire         m_axi_mm2s_arvalid,
    input  wire         m_axi_mm2s_arready,
    input  wire [33:0]  m_axi_mm2s_rdata,
    input  wire [1:0]   m_axi_mm2s_rresp,
    input  wire         m_axi_mm2s_rvalid,
    output wire         m_axi_mm2s_rready,
    input  wire         m_axi_mm2s_rlast,

    // AXI4 escrita (S2MM)
    output wire [31:0]  m_axi_s2mm_awaddr,
    output wire [7:0]   m_axi_s2mm_awlen,
    output wire [2:0]   m_axi_s2mm_awsize,
    output wire [1:0]   m_axi_s2mm_awburst,
    output wire         m_axi_s2mm_awvalid,
    input  wire         m_axi_s2mm_awready,
    output wire [33:0]  m_axi_s2mm_wdata,
    output wire [3:0]   m_axi_s2mm_wstrb,
    output wire         m_axi_s2mm_wlast,
    output wire         m_axi_s2mm_wvalid,
    input  wire         m_axi_s2mm_wready,
    input  wire [1:0]   m_axi_s2mm_bresp,
    input  wire         m_axi_s2mm_bvalid,
    output wire         m_axi_s2mm_bready,

    // Configuração do ChaCha20 / política de taint
    input  wire [255:0] key,
    input  wire [95:0]  nonce,
    input  wire [31:0]  initial_counter,
    input  wire [1:0]   requested_taint,
    input  wire         declassify_authorized,
    input  wire         declassify_match,
    input  wire         sink_secure,
    output wire         policy_violation,

    // Sondas: stream entre DMA e cifra (plaintext) e depois da cifra
    output wire         plain_tvalid,
    output wire         plain_tready,
    output wire [31:0]  plain_tdata,
    output wire [1:0]   plain_tuser,
    output wire [3:0]   plain_tdest,
    output wire         plain_tlast,
    output wire         cipher_tvalid,
    output wire         cipher_tready,
    output wire [31:0]  cipher_tdata,
    output wire [1:0]   cipher_tuser,
    output wire [3:0]   cipher_tdest,
    output wire         cipher_tlast
);

    axi_dma #(
        .C_MM2S_FIFO_DEPTH(FIFO_DEPTH),
        .C_S2MM_FIFO_DEPTH(FIFO_DEPTH)
    ) u_dma (
        .clk(clk), .rst_n(rst_n),
        .s_axi_awaddr(s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata), .s_axi_wstrb(s_axi_wstrb), .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp), .s_axi_bvalid(s_axi_bvalid), .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr), .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata), .s_axi_rresp(s_axi_rresp), .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),

        .m_axi_mm2s_araddr(m_axi_mm2s_araddr), .m_axi_mm2s_arlen(m_axi_mm2s_arlen),
        .m_axi_mm2s_arsize(m_axi_mm2s_arsize), .m_axi_mm2s_arburst(m_axi_mm2s_arburst),
        .m_axi_mm2s_arvalid(m_axi_mm2s_arvalid), .m_axi_mm2s_arready(m_axi_mm2s_arready),
        .m_axi_mm2s_rdata(m_axi_mm2s_rdata), .m_axi_mm2s_rresp(m_axi_mm2s_rresp),
        .m_axi_mm2s_rvalid(m_axi_mm2s_rvalid), .m_axi_mm2s_rready(m_axi_mm2s_rready),
        .m_axi_mm2s_rlast(m_axi_mm2s_rlast),

        .m_axis_mm2s_tvalid(plain_tvalid), .m_axis_mm2s_tdata(plain_tdata),
        .m_axis_mm2s_tuser(plain_tuser), .m_axis_mm2s_tdest(plain_tdest),
        .m_axis_mm2s_tlast(plain_tlast), .m_axis_mm2s_tready(plain_tready),

        .s_axis_s2mm_tvalid(cipher_tvalid), .s_axis_s2mm_tdata(cipher_tdata),
        .s_axis_s2mm_tuser(cipher_tuser), .s_axis_s2mm_tdest(cipher_tdest),
        .s_axis_s2mm_tlast(cipher_tlast), .s_axis_s2mm_tready(cipher_tready),

        .m_axi_s2mm_awaddr(m_axi_s2mm_awaddr), .m_axi_s2mm_awlen(m_axi_s2mm_awlen),
        .m_axi_s2mm_awsize(m_axi_s2mm_awsize), .m_axi_s2mm_awburst(m_axi_s2mm_awburst),
        .m_axi_s2mm_awvalid(m_axi_s2mm_awvalid), .m_axi_s2mm_awready(m_axi_s2mm_awready),
        .m_axi_s2mm_wdata(m_axi_s2mm_wdata), .m_axi_s2mm_wstrb(m_axi_s2mm_wstrb),
        .m_axi_s2mm_wlast(m_axi_s2mm_wlast), .m_axi_s2mm_wvalid(m_axi_s2mm_wvalid),
        .m_axi_s2mm_wready(m_axi_s2mm_wready),
        .m_axi_s2mm_bresp(m_axi_s2mm_bresp), .m_axi_s2mm_bvalid(m_axi_s2mm_bvalid),
        .m_axi_s2mm_bready(m_axi_s2mm_bready)
    );

    axis_chacha20_wrapper u_chacha (
        .clk(clk), .rst_n(rst_n),
        .key(key), .nonce(nonce), .initial_counter(initial_counter),
        .s_axis_tvalid(plain_tvalid), .s_axis_tready(plain_tready),
        .s_axis_tdata(plain_tdata), .s_axis_tuser(plain_tuser),
        .s_axis_tdest(plain_tdest), .s_axis_tlast(plain_tlast),
        .requested_taint(requested_taint),
        .declassify_authorized(declassify_authorized),
        .declassify_match(declassify_match),
        .sink_secure(sink_secure),
        .policy_violation(policy_violation),
        .m_axis_tvalid(cipher_tvalid), .m_axis_tready(cipher_tready),
        .m_axis_tdata(cipher_tdata), .m_axis_tuser(cipher_tuser),
        .m_axis_tdest(cipher_tdest), .m_axis_tlast(cipher_tlast)
    );

    initial begin
        $dumpfile("waves.vcd");
        $dumpvars(0, tb_dma_chacha);
    end
endmodule
