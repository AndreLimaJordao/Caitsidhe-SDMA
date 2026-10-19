`timescale 1ns/1ps

// =============================================================================
// s2mm_engine.v
// -----------------------------------------------------------------------------
// Motor S2MM (Stream to Memory-Mapped).
// Recebe dados via AXI4-Stream escravo vindos do periférico externo (TDATA +
// TUSER + TDEST), empacota tudo junto e empilha na FIFO de entrada, e drena a
// FIFO escrevendo LENGTH palavras em DEST_ADDR via AXI4 (mestre, apenas
// canais de escrita: AW/W/B).
//
// Cada palavra escrita em memória tem DATA_WIDTH+TUSER_WIDTH bits (ex.: 34
// bits = 32 de dado + 2 de metadado de segurança): o TUSER recebido de cada
// beat do stream é escrito DIRETAMENTE junto com o TDATA correspondente nos
// bits mais significativos de m_axi_wdata — não é mais descartado.
//
// TDEST recebido não tem destino na escrita em memória (é uma tag de
// roteamento, não um dado a persistir); por isso apenas o último TUSER/TDEST
// recebidos seguem também capturados em registradores de status
// (last_tuser/last_tdest) para inspeção/depuração via software.
//
// Implementação em rajadas de 1 beat (awlen=0) por simplicidade, simétrica ao
// mm2s_engine.
// =============================================================================

module s2mm_engine #(
    parameter integer ADDR_WIDTH  = 32,
    parameter integer DATA_WIDTH  = 32,
    parameter integer TUSER_WIDTH = 2,  // largura do TUSER (ex.: tag de taint)
    parameter integer TDEST_WIDTH = 4   // largura do TDEST (ex.: id de roteamento/bypass)
) (
    input  wire                        clk,
    input  wire                        rst_n,

    // ---- Controle vindo dos registradores ----
    input  wire                        start,        // pulso de start
    input  wire [ADDR_WIDTH-1:0]       dest_addr,
    input  wire [31:0]                 length,       // número de palavras de 32 bits
    output reg                         busy,
    output reg                         done,         // pulso de 1 ciclo ao concluir
    output reg                         error,

    // ---- Status somente-leitura: último TUSER/TDEST recebidos do stream ----
    output reg  [TUSER_WIDTH-1:0]      last_tuser,
    output reg  [TDEST_WIDTH-1:0]      last_tdest,

    // ---- AXI4-Stream escravo (vindo do periférico externo) ----
    input  wire                        s_axis_tvalid,
    input  wire [DATA_WIDTH-1:0]       s_axis_tdata,
    input  wire [TUSER_WIDTH-1:0]      s_axis_tuser,
    input  wire [TDEST_WIDTH-1:0]      s_axis_tdest,
    input  wire                        s_axis_tlast,
    output wire                        s_axis_tready,

    // ---- Escrita na FIFO de entrada (dado+TUSER+TDEST empacotados) ----
    output wire                               fifo_wr_valid,
    output wire [DATA_WIDTH+TUSER_WIDTH+TDEST_WIDTH-1:0] fifo_wr_data,
    input  wire                               fifo_wr_ready,

    // ---- Leitura da FIFO de entrada (dado+TUSER+TDEST empacotados) ----
    input  wire                               fifo_rd_valid,
    input  wire [DATA_WIDTH+TUSER_WIDTH+TDEST_WIDTH-1:0] fifo_rd_data,
    output wire                               fifo_rd_ready,

    // ---- AXI4 mestre: canal de endereço de escrita ----
    output reg  [ADDR_WIDTH-1:0]       m_axi_awaddr,
    output reg  [7:0]                  m_axi_awlen,
    output wire [2:0]                  m_axi_awsize,
    output wire [1:0]                  m_axi_awburst,
    output reg                         m_axi_awvalid,
    input  wire                        m_axi_awready,

    // ---- AXI4 mestre: canal de dado de escrita ----
    // Largura = DATA_WIDTH + TUSER_WIDTH: bits [DATA_WIDTH-1:0] são o dado,
    // bits [DATA_WIDTH+TUSER_WIDTH-1:DATA_WIDTH] são o TUSER/metadado de
    // segurança daquele beat, gravado junto com a palavra na memória.
    output reg  [DATA_WIDTH+TUSER_WIDTH-1:0] m_axi_wdata,
    // wstrb cobre apenas os bytes de TDATA; os TUSER_WIDTH bits de metadado
    // não têm granularidade de byte (não há escrita parcial nesta engine,
    // que sempre escreve rajadas de 1 beat completo) e são sempre gravados
    // junto com o dado.
    output wire [(DATA_WIDTH/8)-1:0]   m_axi_wstrb,
    output reg                         m_axi_wlast,
    output reg                         m_axi_wvalid,
    input  wire                        m_axi_wready,

    // ---- AXI4 mestre: canal de resposta de escrita ----
    input  wire [1:0]                  m_axi_bresp,
    input  wire                        m_axi_bvalid,
    output reg                         m_axi_bready
);

    // awsize descreve apenas os 4 bytes de TDATA por beat: os TUSER_WIDTH
    // bits de metadado de segurança não são endereçáveis por byte, viajam
    // "de carona" em cada beat de 1 palavra (awlen=0) sem afetar o
    // dimensionamento de rajada do AXI4.
    assign m_axi_awsize  = 3'b010; // 4 bytes por beat
    assign m_axi_awburst = 2'b01;  // INCR
    assign m_axi_wstrb   = {(DATA_WIDTH/8){1'b1}}; // todos os bytes válidos (dado)

    // -------------------------------------------------------------------
    // Entrada: AXI4-Stream escravo -> FIFO de entrada (dado+TUSER+TDEST)
    // -------------------------------------------------------------------
    assign s_axis_tready = fifo_wr_ready;
    assign fifo_wr_valid = s_axis_tvalid && fifo_wr_ready;
    assign fifo_wr_data  = {s_axis_tdest, s_axis_tuser, s_axis_tdata};

    // Captura do último TUSER/TDEST aceitos no stream de entrada (para status)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            last_tuser <= {TUSER_WIDTH{1'b0}};
            last_tdest <= {TDEST_WIDTH{1'b0}};
        end else if (s_axis_tvalid && s_axis_tready) begin
            last_tuser <= s_axis_tuser;
            last_tdest <= s_axis_tdest;
        end
    end

    // -------------------------------------------------------------------
    // FSM: FIFO de entrada -> memória (AW + W + B)
    // -------------------------------------------------------------------
    localparam [1:0] S_IDLE = 2'd0,
                      S_ADDR = 2'd1,
                      S_DATA = 2'd2,
                      S_RESP = 2'd3;

    reg [1:0]            state;
    reg [31:0]            word_cnt;
    reg [31:0]            total_len;
    reg [ADDR_WIDTH-1:0]  cur_addr;

    // dado e TUSER desempacotados do pacote da FIFO (TDEST fica de fora: não
    // é escrito em memória, só é usado para o registrador de status via
    // last_tdest). Juntos, {tuser, tdata} formam a palavra de memória.
    wire [DATA_WIDTH-1:0]  fifo_rd_tdata = fifo_rd_data[DATA_WIDTH-1:0];
    wire [TUSER_WIDTH-1:0] fifo_rd_tuser = fifo_rd_data[DATA_WIDTH+TUSER_WIDTH-1:DATA_WIDTH];

    // Só emite novo AW quando há dado disponível na FIFO de entrada para escrever
    // FIX: sem o flag aw_accepted, se AWREADY chega antes de WREADY o motor emite um
    // 2o AW para o mesmo endereço (awvalid cai, state ainda é S_ADDR e a FIFO tem dado).
    // O flag é limpo pela resposta B (que sempre vem depois do AW aceito).
    reg aw_accepted;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)                              aw_accepted <= 1'b0;
        else if (m_axi_bvalid && m_axi_bready)   aw_accepted <= 1'b0;
        else if (m_axi_awvalid && m_axi_awready) aw_accepted <= 1'b1;
    end
    wire aw_start_cond = (state == S_ADDR) && !m_axi_awvalid && !aw_accepted && fifo_rd_valid;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axi_awvalid <= 1'b0;
        end else if (aw_start_cond) begin
            m_axi_awvalid <= 1'b1;
        end else if (m_axi_awvalid && m_axi_awready) begin
            m_axi_awvalid <= 1'b0;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axi_awaddr <= {ADDR_WIDTH{1'b0}};
            m_axi_awlen  <= 8'd0;
        end else if (aw_start_cond) begin
            m_axi_awaddr <= cur_addr;
            m_axi_awlen  <= 8'd0; // 1 beat por transação
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axi_wvalid <= 1'b0;
            m_axi_wdata  <= {(DATA_WIDTH+TUSER_WIDTH){1'b0}};
            m_axi_wlast  <= 1'b0;
        end else if ((state == S_ADDR) && !m_axi_wvalid && fifo_rd_valid) begin
            m_axi_wvalid <= 1'b1;
            m_axi_wdata  <= {fifo_rd_tuser, fifo_rd_tdata}; // TUSER + TDATA -> palavra de 34 bits
            m_axi_wlast  <= 1'b1; // rajada de 1 beat -> sempre último
        end else if (m_axi_wvalid && m_axi_wready) begin
            m_axi_wvalid <= 1'b0;
        end
    end

    // Consome da FIFO de entrada exatamente quando os dados são capturados em wdata
    assign fifo_rd_ready = (state == S_ADDR) && !m_axi_wvalid && fifo_rd_valid;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axi_bready <= 1'b0;
        end else if (state == S_DATA) begin
            m_axi_bready <= 1'b1;
        end else if (m_axi_bvalid && m_axi_bready) begin
            m_axi_bready <= 1'b0;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= S_IDLE;
            busy      <= 1'b0;
            done      <= 1'b0;
            error     <= 1'b0;
            word_cnt  <= 32'd0;
            total_len <= 32'd0;
            cur_addr  <= {ADDR_WIDTH{1'b0}};
        end else begin
            done <= 1'b0; // pulso de 1 ciclo

            case (state)
                S_IDLE: begin
                    if (start) begin
                        total_len <= length;
                        cur_addr  <= dest_addr;
                        word_cnt  <= 32'd0;
                        error     <= 1'b0;
                        busy      <= 1'b1;
                        state     <= (length == 32'd0) ? S_IDLE : S_ADDR;
                        if (length == 32'd0) begin
                            busy <= 1'b0;
                            done <= 1'b1;
                        end
                    end
                end

                S_ADDR: begin
                    if (m_axi_wvalid && m_axi_wready)
                        state <= S_DATA;
                end

                S_DATA: begin
                    if (m_axi_bvalid && m_axi_bready) begin
                        if (m_axi_bresp != 2'b00)
                            error <= 1'b1;

                        word_cnt <= word_cnt + 1'b1;
                        cur_addr <= cur_addr + 32'd4;

                        if ((word_cnt + 1'b1) >= total_len) begin
                            busy  <= 1'b0;
                            done  <= 1'b1;
                            state <= S_IDLE;
                        end else begin
                            state <= S_ADDR;
                        end
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
