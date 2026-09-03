`timescale 1ns/1ps

module axis_xor_wrapper #(
    parameter integer DATA_W  = 32,
    parameter integer TUSER_W = 2,
    parameter integer TDEST_W = 4
) (
    input  wire                 clk,
    input  wire                 rst_n,

    // Registradores de Configuração (vindos do AXI4-Lite)
    input  wire [DATA_W-1:0]    reg_xor_key,
    input  wire                 reg_bypass_en,

    // Interface Slave (Vindo do MM2S ou Periférico Anterior)
    input  wire                 s_axis_tvalid,
    output wire                 s_axis_tready,
    input  wire [DATA_W-1:0]    s_axis_tdata,
    input  wire [TUSER_W-1:0]   s_axis_tuser,
    input  wire [TDEST_W-1:0]   s_axis_tdest,
    input  wire                 s_axis_tlast,
    input  wire [TUSER_W-1:0]   requested_taint,
    input  wire                 declassify_authorized,
    input  wire                 declassify_match,
    input  wire                 sink_secure,
    output wire                 policy_violation,

    // Interface Master (Indo para o S2MM ou Próximo Periférico)
    output wire                 m_axis_tvalid,
    input  wire                 m_axis_tready,
    output wire [DATA_W-1:0]    m_axis_tdata,
    output wire [TUSER_W-1:0]   m_axis_tuser,
    output wire [TDEST_W-1:0]   m_axis_tdest,
    output wire                 m_axis_tlast
);

    // Lógica Combinacional de Criptografia e Bypass
    wire [DATA_W-1:0] crypto_data = s_axis_tdata ^ reg_xor_key;
    wire [DATA_W-1:0] muxed_data  = reg_bypass_en ? s_axis_tdata : crypto_data;
    wire [TUSER_W-1:0] policy_taint;
    wire               policy_stream_allowed;
    wire               policy_input_valid = s_axis_tvalid && policy_stream_allowed;
    wire               skid_s_ready;

    taint_policy #(
        .TUSER_WIDTH(TUSER_W)
    ) u_taint_policy (
        .input_taint          (s_axis_tuser),
        .requested_taint      (requested_taint),
        .declassify_authorized(declassify_authorized),
        .declassify_match     (declassify_match),
        .sink_secure          (sink_secure),
        .output_taint         (policy_taint),
        .stream_allowed       (policy_stream_allowed),
        .policy_violation     (policy_violation)
    );

    assign s_axis_tready = policy_stream_allowed && skid_s_ready;

    // Instância do Skid Buffer para registrar a saída combinacional
    axis_skid_buffer #(
        .DATA_W  (DATA_W),
        .TUSER_W (TUSER_W),
        .TDEST_W (TDEST_W)
    ) u_skid_buffer (
        .clk     (clk),
        .rst_n   (rst_n),
        
        .s_valid (policy_input_valid),
        .s_ready (skid_s_ready),
        .s_data  (muxed_data),
        .s_user  (policy_taint),
        .s_dest  (s_axis_tdest),
        .s_last  (s_axis_tlast),
        
        .m_valid (m_axis_tvalid),
        .m_ready (m_axis_tready),
        .m_data  (m_axis_tdata),
        .m_user  (m_axis_tuser),
        .m_dest  (m_axis_tdest),
        .m_last  (m_axis_tlast)
    );

endmodule