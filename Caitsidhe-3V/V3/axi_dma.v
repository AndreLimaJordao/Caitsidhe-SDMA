`timescale 1ns/1ps

// =============================================================================
// axi_dma.v
// -----------------------------------------------------------------------------
// DMA com MM2S e S2MM operando SIMULTANEAMENTE, pensado para formar um loop
// com um periférico externo via AXI4-Stream, incluindo os canais laterais
// TUSER e TDEST (larguras configuráveis por parâmetro):
//
//   memória --(AXI4 read)--> [FIFO MM2S: TDATA+TUSER+TDEST] --(AXI4-Stream M)--> periférico
//                                                                                    |
//   memória <--(AXI4 write)-- [FIFO S2MM: TDATA+TUSER+TDEST] <--(AXI4-Stream S)------+
//
// TUSER e TDEST trafegam empacotados junto com o dado dentro da MESMA FIFO
// genérica (dma_fifo.v) usada para TDATA — não foi necessário alterar o
// módulo de FIFO, que continua largura-agnóstico.
//
// MEMÓRIA COM METADADO DE SEGURANÇA (TUSER) EMBUTIDO POR PALAVRA:
//   A memória por trás dos canais AXI4 mestre (m_axi_mm2s_* / m_axi_s2mm_*)
//   guarda C_DATA_WIDTH+C_TUSER_WIDTH bits por palavra (ex.: 34 bits = 32 de
//   dado + 2 de bits de segurança). Os TUSER_WIDTH bits mais significativos
//   de cada palavra são os mesmos bits que trafegam no TUSER do AXI4-Stream:
//     - MM2S: o wrapper AXI4 lê a palavra de 34 bits da memória e separa
//       TDATA/TUSER, jogando ambos no canal AXI4-Stream por beat.
//     - S2MM: o wrapper AXI4 recebe TDATA/TUSER do canal AXI4-Stream e os
//       junta de volta em uma palavra de 34 bits para escrever na memória.
//   TDEST continua sendo apenas uma tag de roteamento (não é persistida em
//   memória):
//   - No MM2S, TDEST é um valor fixo por transferência, vindo do registrador
//     MM2S_TDEST (útil para marcar toda uma transferência com um destino de
//     roteamento fixo).
//   - No S2MM, o último TUSER/TDEST recebidos do periférico também ficam
//     disponíveis em registradores de status (S2MM_LAST_TUSER /
//     S2MM_LAST_TDEST) para inspeção via software, além do TUSER já ter
//     sido persistido palavra a palavra na memória de destino.
//
// Configuração via registradores AXI4-Lite (32 bits cada) — ver axi_lite_regs.v
// para o mapa de endereços completo.
//
// Mapa de bits do STATUS:
//   bit0 mm2s_busy      bit1 mm2s_done (sticky até próximo start)
//   bit2 s2mm_busy      bit3 s2mm_done (sticky até próximo start)
//   bit4 mm2s_error     bit5 s2mm_error
//   bit6 mm2s_security_error  bit7 s2mm_security_error
//
// As FIFOs (dma_fifo.v) são módulos separados, importados aqui, com
// profundidade e largura (TDATA+TUSER+TDEST) configuráveis via parâmetro.
// =============================================================================

module axi_dma #(
    parameter integer C_S_AXI_LITE_ADDR_WIDTH = 6,
    parameter integer C_M_AXI_ADDR_WIDTH       = 32,
    parameter integer C_DATA_WIDTH             = 32,   // largura fixa de palavra: 32 bits
    parameter integer C_TUSER_WIDTH            = 2,    // largura do TUSER (ex.: tag de taint)
    parameter integer C_TDEST_WIDTH            = 4,    // largura do TDEST (ex.: id de roteamento/bypass)
    parameter integer C_MM2S_FIFO_DEPTH        = 16,   // profundidade da FIFO de saída (config.)
    parameter integer C_S2MM_FIFO_DEPTH        = 16,   // profundidade da FIFO de entrada (config.)
    parameter [C_M_AXI_ADDR_WIDTH-1:0] SECURE_BASE_ADDR = 32'h8000_0000
) (
    input  wire                                clk,
    input  wire                                rst_n,

    // =====================================================================
    // Interface de configuração AXI4-Lite (lado CPU/interconnect)
    // =====================================================================
    input  wire [C_S_AXI_LITE_ADDR_WIDTH-1:0]  s_axi_awaddr,
    input  wire                                s_axi_awvalid,
    output wire                                s_axi_awready,

    input  wire [C_DATA_WIDTH-1:0]             s_axi_wdata,
    input  wire [(C_DATA_WIDTH/8)-1:0]         s_axi_wstrb,
    input  wire                                s_axi_wvalid,
    output wire                                s_axi_wready,

    output wire [1:0]                          s_axi_bresp,
    output wire                                s_axi_bvalid,
    input  wire                                s_axi_bready,

    input  wire [C_S_AXI_LITE_ADDR_WIDTH-1:0]  s_axi_araddr,
    input  wire                                s_axi_arvalid,
    output wire                                s_axi_arready,

    output wire [C_DATA_WIDTH-1:0]             s_axi_rdata,
    output wire [1:0]                          s_axi_rresp,
    output wire                                s_axi_rvalid,
    input  wire                                s_axi_rready,

    // =====================================================================
    // AXI4 mestre - canal de leitura (MM2S: lê da memória)
    // =====================================================================
    output wire [C_M_AXI_ADDR_WIDTH-1:0]       m_axi_mm2s_araddr,
    output wire [7:0]                          m_axi_mm2s_arlen,
    output wire [2:0]                          m_axi_mm2s_arsize,
    output wire [1:0]                          m_axi_mm2s_arburst,
    output wire                                m_axi_mm2s_arvalid,
    input  wire                                m_axi_mm2s_arready,

    // Largura = C_DATA_WIDTH + C_TUSER_WIDTH (ex.: 34 bits): bits baixos são
    // o dado, bits altos são o metadado de segurança (TUSER) daquela palavra.
    input  wire [C_DATA_WIDTH+C_TUSER_WIDTH-1:0] m_axi_mm2s_rdata,
    input  wire [1:0]                          m_axi_mm2s_rresp,
    input  wire                                m_axi_mm2s_rvalid,
    output wire                                m_axi_mm2s_rready,
    input  wire                                m_axi_mm2s_rlast,

    // =====================================================================
    // AXI4-Stream mestre (MM2S -> periférico externo), com TUSER/TDEST
    // =====================================================================
    output wire                                m_axis_mm2s_tvalid,
    output wire [C_DATA_WIDTH-1:0]             m_axis_mm2s_tdata,
    output wire [C_TUSER_WIDTH-1:0]            m_axis_mm2s_tuser,
    output wire [C_TDEST_WIDTH-1:0]            m_axis_mm2s_tdest,
    output wire                                m_axis_mm2s_tlast,
    input  wire                                m_axis_mm2s_tready,

    // =====================================================================
    // AXI4-Stream escravo (periférico externo -> S2MM), com TUSER/TDEST
    // =====================================================================
    input  wire                                s_axis_s2mm_tvalid,
    input  wire [C_DATA_WIDTH-1:0]             s_axis_s2mm_tdata,
    input  wire [C_TUSER_WIDTH-1:0]            s_axis_s2mm_tuser,
    input  wire [C_TDEST_WIDTH-1:0]            s_axis_s2mm_tdest,
    input  wire                                s_axis_s2mm_tlast,
    output wire                                s_axis_s2mm_tready,

    // =====================================================================
    // AXI4 mestre - canal de escrita (S2MM: escreve na memória)
    // =====================================================================
    output wire [C_M_AXI_ADDR_WIDTH-1:0]       m_axi_s2mm_awaddr,
    output wire [7:0]                          m_axi_s2mm_awlen,
    output wire [2:0]                          m_axi_s2mm_awsize,
    output wire [1:0]                          m_axi_s2mm_awburst,
    output wire                                m_axi_s2mm_awvalid,
    input  wire                                m_axi_s2mm_awready,

    // Largura = C_DATA_WIDTH + C_TUSER_WIDTH (ex.: 34 bits): bits baixos são
    // o dado, bits altos são o metadado de segurança (TUSER) daquela palavra.
    output wire [C_DATA_WIDTH+C_TUSER_WIDTH-1:0] m_axi_s2mm_wdata,
    // wstrb cobre só os bytes de dado (C_DATA_WIDTH); os bits de metadado
    // não têm granularidade de byte e são sempre escritos por inteiro.
    output wire [(C_DATA_WIDTH/8)-1:0]         m_axi_s2mm_wstrb,
    output wire                                m_axi_s2mm_wlast,
    output wire                                m_axi_s2mm_wvalid,
    input  wire                                m_axi_s2mm_wready,

    input  wire [1:0]                          m_axi_s2mm_bresp,
    input  wire                                m_axi_s2mm_bvalid,
    output wire                                m_axi_s2mm_bready
);

    localparam integer PKT_WIDTH = C_DATA_WIDTH + C_TUSER_WIDTH + C_TDEST_WIDTH;

    // -------------------------------------------------------------------
    // Registradores de configuração
    // -------------------------------------------------------------------
    wire [31:0] reg_base_addr;
    wire [31:0] reg_length;
    wire [31:0] reg_dest_addr;
    wire [31:0] reg_config; // reservado; não conectado ao datapath por enquanto
    wire [31:0] reg_mm2s_tuser; // reservado; TUSER agora vem da própria memória, por palavra
    wire [31:0] reg_mm2s_tdest;
    wire        start_pulse;
    wire [31:0] status_word;
    wire [31:0] s2mm_last_tuser_word;
    wire [31:0] s2mm_last_tdest_word;

    // A fronteira divide a memória em [0, X-1] público e [X, fim] seguro.
    // O cálculo em 64 bits também detecta wrap-around no espaço de endereços.
    wire [63:0] mm2s_end_addr = {32'd0, reg_base_addr} +
                                 ({32'd0, reg_length} << 2) - 64'd1;
    wire [63:0] s2mm_end_addr = {32'd0, reg_dest_addr} +
                                 ({32'd0, reg_length} << 2) - 64'd1;
    wire [63:0] secure_base_ext = {{(64-C_M_AXI_ADDR_WIDTH){1'b0}}, SECURE_BASE_ADDR};
    wire mm2s_range_ok = (reg_length == 32'd0) ||
                          ((mm2s_end_addr[63:C_M_AXI_ADDR_WIDTH] == 0) &&
                           ((reg_base_addr < SECURE_BASE_ADDR) ==
                            (mm2s_end_addr < secure_base_ext)));
    wire s2mm_range_ok = (reg_length == 32'd0) ||
                          ((s2mm_end_addr[63:C_M_AXI_ADDR_WIDTH] == 0) &&
                           ((reg_dest_addr < SECURE_BASE_ADDR) ==
                            (s2mm_end_addr < secure_base_ext)));
    wire transfer_region_ok = (reg_length == 32'd0) ||
                               ((reg_base_addr < SECURE_BASE_ADDR) ==
                                (reg_dest_addr < SECURE_BASE_ADDR));
    wire security_start_ok = mm2s_range_ok && s2mm_range_ok && transfer_region_ok;
    wire validated_start = start_pulse && security_start_ok;
    wire mm2s_security_violation = start_pulse && !mm2s_range_ok;
    wire s2mm_security_violation = start_pulse && !s2mm_range_ok;
    wire cross_region_violation = start_pulse && !transfer_region_ok;

    axi_lite_regs #(
        .ADDR_WIDTH(C_S_AXI_LITE_ADDR_WIDTH),
        .DATA_WIDTH(C_DATA_WIDTH)
    ) u_regs (
        .s_axi_aclk    (clk),
        .s_axi_aresetn (rst_n),

        .s_axi_awaddr  (s_axi_awaddr),
        .s_axi_awvalid (s_axi_awvalid),
        .s_axi_awready (s_axi_awready),

        .s_axi_wdata   (s_axi_wdata),
        .s_axi_wstrb   (s_axi_wstrb),
        .s_axi_wvalid  (s_axi_wvalid),
        .s_axi_wready  (s_axi_wready),

        .s_axi_bresp   (s_axi_bresp),
        .s_axi_bvalid  (s_axi_bvalid),
        .s_axi_bready  (s_axi_bready),

        .s_axi_araddr  (s_axi_araddr),
        .s_axi_arvalid (s_axi_arvalid),
        .s_axi_arready (s_axi_arready),

        .s_axi_rdata   (s_axi_rdata),
        .s_axi_rresp   (s_axi_rresp),
        .s_axi_rvalid  (s_axi_rvalid),
        .s_axi_rready  (s_axi_rready),

        .reg_base_addr  (reg_base_addr),
        .reg_length     (reg_length),
        .reg_dest_addr  (reg_dest_addr),
        .reg_config     (reg_config),
        .reg_mm2s_tuser (reg_mm2s_tuser),
        .reg_mm2s_tdest (reg_mm2s_tdest),
        .start_pulse    (start_pulse),
        .status_in      (status_word),
        .s2mm_last_tuser(s2mm_last_tuser_word),
        .s2mm_last_tdest(s2mm_last_tdest_word)
    );

    // -------------------------------------------------------------------
    // Sinais de status dos motores MM2S / S2MM
    // -------------------------------------------------------------------
    wire mm2s_busy, mm2s_done, mm2s_error;
    wire s2mm_busy, s2mm_done, s2mm_error;
    reg  mm2s_security_error, s2mm_security_error;
    wire [C_TUSER_WIDTH-1:0] s2mm_last_tuser;
    wire [C_TDEST_WIDTH-1:0] s2mm_last_tdest;

    assign s2mm_last_tuser_word = {{(32-C_TUSER_WIDTH){1'b0}}, s2mm_last_tuser};
    assign s2mm_last_tdest_word = {{(32-C_TDEST_WIDTH){1'b0}}, s2mm_last_tdest};

    // "done" sticky: fica em 1 até o próximo start_pulse
    reg mm2s_done_sticky, s2mm_done_sticky;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mm2s_done_sticky <= 1'b0;
        end else if (start_pulse) begin
            mm2s_done_sticky <= 1'b0;
        end else if (mm2s_done) begin
            mm2s_done_sticky <= 1'b1;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s2mm_done_sticky <= 1'b0;
        end else if (start_pulse) begin
            s2mm_done_sticky <= 1'b0;
        end else if (s2mm_done) begin
            s2mm_done_sticky <= 1'b1;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mm2s_security_error <= 1'b0;
            s2mm_security_error <= 1'b0;
        end else if (start_pulse) begin
            mm2s_security_error <= mm2s_security_violation || cross_region_violation;
            s2mm_security_error <= s2mm_security_violation || cross_region_violation;
        end
    end

    assign status_word = {24'd0,
                           s2mm_security_error, // bit7
                           mm2s_security_error, // bit6
                           s2mm_error,        // bit5
                           mm2s_error,        // bit4
                           s2mm_done_sticky,  // bit3
                           s2mm_busy,         // bit2
                           mm2s_done_sticky,  // bit1
                           mm2s_busy};        // bit0

    // -------------------------------------------------------------------
    // FIFO de saída do MM2S (memória -> stream): TDATA+TUSER+TDEST empacotados
    // -------------------------------------------------------------------
    wire                  mm2s_fifo_wr_valid, mm2s_fifo_wr_ready;
    wire [PKT_WIDTH-1:0]  mm2s_fifo_wr_data;
    wire                  mm2s_fifo_rd_valid, mm2s_fifo_rd_ready;
    wire [PKT_WIDTH-1:0]  mm2s_fifo_rd_data;

    dma_fifo #(
        .DATA_WIDTH (PKT_WIDTH),
        .DEPTH      (C_MM2S_FIFO_DEPTH)
    ) u_mm2s_fifo (
        .clk      (clk),
        .rst_n    (rst_n),
        .wr_valid (mm2s_fifo_wr_valid),
        .wr_data  (mm2s_fifo_wr_data),
        .wr_ready (mm2s_fifo_wr_ready),
        .rd_valid (mm2s_fifo_rd_valid),
        .rd_data  (mm2s_fifo_rd_data),
        .rd_ready (mm2s_fifo_rd_ready),
        .full     (),
        .empty    (),
        .count    ()
    );

    // -------------------------------------------------------------------
    // FIFO de entrada do S2MM (stream -> memória): TDATA+TUSER+TDEST empacotados
    // -------------------------------------------------------------------
    wire                  s2mm_fifo_wr_valid, s2mm_fifo_wr_ready;
    wire [PKT_WIDTH-1:0]  s2mm_fifo_wr_data;
    wire                  s2mm_fifo_rd_valid, s2mm_fifo_rd_ready;
    wire [PKT_WIDTH-1:0]  s2mm_fifo_rd_data;

    dma_fifo #(
        .DATA_WIDTH (PKT_WIDTH),
        .DEPTH      (C_S2MM_FIFO_DEPTH)
    ) u_s2mm_fifo (
        .clk      (clk),
        .rst_n    (rst_n),
        .wr_valid (s2mm_fifo_wr_valid),
        .wr_data  (s2mm_fifo_wr_data),
        .wr_ready (s2mm_fifo_wr_ready),
        .rd_valid (s2mm_fifo_rd_valid),
        .rd_data  (s2mm_fifo_rd_data),
        .rd_ready (s2mm_fifo_rd_ready),
        .full     (),
        .empty    (),
        .count    ()
    );

    // -------------------------------------------------------------------
    // Motor MM2S
    // -------------------------------------------------------------------
    mm2s_engine #(
        .ADDR_WIDTH  (C_M_AXI_ADDR_WIDTH),
        .DATA_WIDTH  (C_DATA_WIDTH),
        .TUSER_WIDTH (C_TUSER_WIDTH),
        .TDEST_WIDTH (C_TDEST_WIDTH)
    ) u_mm2s (
        .clk         (clk),
        .rst_n       (rst_n),

        .start       (validated_start),
        .base_addr   (reg_base_addr),
        .length      (reg_length),
        .tdest_cfg   (reg_mm2s_tdest[C_TDEST_WIDTH-1:0]),
        .busy        (mm2s_busy),
        .done        (mm2s_done),
        .error       (mm2s_error),

        .m_axi_araddr  (m_axi_mm2s_araddr),
        .m_axi_arlen   (m_axi_mm2s_arlen),
        .m_axi_arsize  (m_axi_mm2s_arsize),
        .m_axi_arburst (m_axi_mm2s_arburst),
        .m_axi_arvalid (m_axi_mm2s_arvalid),
        .m_axi_arready (m_axi_mm2s_arready),

        .m_axi_rdata   (m_axi_mm2s_rdata),
        .m_axi_rresp   (m_axi_mm2s_rresp),
        .m_axi_rvalid  (m_axi_mm2s_rvalid),
        .m_axi_rready  (m_axi_mm2s_rready),
        .m_axi_rlast   (m_axi_mm2s_rlast),

        .fifo_wr_valid (mm2s_fifo_wr_valid),
        .fifo_wr_data  (mm2s_fifo_wr_data),
        .fifo_wr_ready (mm2s_fifo_wr_ready),

        .fifo_rd_valid (mm2s_fifo_rd_valid),
        .fifo_rd_data  (mm2s_fifo_rd_data),
        .fifo_rd_ready (mm2s_fifo_rd_ready),

        .m_axis_tvalid (m_axis_mm2s_tvalid),
        .m_axis_tdata  (m_axis_mm2s_tdata),
        .m_axis_tuser  (m_axis_mm2s_tuser),
        .m_axis_tdest  (m_axis_mm2s_tdest),
        .m_axis_tlast  (m_axis_mm2s_tlast),
        .m_axis_tready (m_axis_mm2s_tready)
    );

    // -------------------------------------------------------------------
    // Motor S2MM
    // -------------------------------------------------------------------
    s2mm_engine #(
        .ADDR_WIDTH  (C_M_AXI_ADDR_WIDTH),
        .DATA_WIDTH  (C_DATA_WIDTH),
        .TUSER_WIDTH (C_TUSER_WIDTH),
        .TDEST_WIDTH (C_TDEST_WIDTH)
    ) u_s2mm (
        .clk         (clk),
        .rst_n       (rst_n),

        .start       (validated_start),
        .dest_addr   (reg_dest_addr),
        .length      (reg_length),
        .busy        (s2mm_busy),
        .done        (s2mm_done),
        .error       (s2mm_error),

        .last_tuser  (s2mm_last_tuser),
        .last_tdest  (s2mm_last_tdest),

        .s_axis_tvalid (s_axis_s2mm_tvalid),
        .s_axis_tdata  (s_axis_s2mm_tdata),
        .s_axis_tuser  (s_axis_s2mm_tuser),
        .s_axis_tdest  (s_axis_s2mm_tdest),
        .s_axis_tlast  (s_axis_s2mm_tlast),
        .s_axis_tready (s_axis_s2mm_tready),

        .fifo_wr_valid (s2mm_fifo_wr_valid),
        .fifo_wr_data  (s2mm_fifo_wr_data),
        .fifo_wr_ready (s2mm_fifo_wr_ready),

        .fifo_rd_valid (s2mm_fifo_rd_valid),
        .fifo_rd_data  (s2mm_fifo_rd_data),
        .fifo_rd_ready (s2mm_fifo_rd_ready),

        .m_axi_awaddr  (m_axi_s2mm_awaddr),
        .m_axi_awlen   (m_axi_s2mm_awlen),
        .m_axi_awsize  (m_axi_s2mm_awsize),
        .m_axi_awburst (m_axi_s2mm_awburst),
        .m_axi_awvalid (m_axi_s2mm_awvalid),
        .m_axi_awready (m_axi_s2mm_awready),

        .m_axi_wdata   (m_axi_s2mm_wdata),
        .m_axi_wstrb   (m_axi_s2mm_wstrb),
        .m_axi_wlast   (m_axi_s2mm_wlast),
        .m_axi_wvalid  (m_axi_s2mm_wvalid),
        .m_axi_wready  (m_axi_s2mm_wready),

        .m_axi_bresp   (m_axi_s2mm_bresp),
        .m_axi_bvalid  (m_axi_s2mm_bvalid),
        .m_axi_bready  (m_axi_s2mm_bready)
    );

endmodule
