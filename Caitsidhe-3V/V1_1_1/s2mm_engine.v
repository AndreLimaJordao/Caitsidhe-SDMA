// =============================================================================
// s2mm_engine.v
// -----------------------------------------------------------------------------
// Motor S2MM (Stream to Memory-Mapped).
// Recebe dados via AXI4-Stream escravo vindos do periférico externo (TDATA +
// TUSER + TDEST), empacota tudo junto e empilha na FIFO de entrada, e drena a
// FIFO escrevendo LENGTH palavras em DEST_ADDR via AXI4 (mestre, apenas
// canais de escrita: AW/W/B) numa MEMÓRIA "TAGGED" (dado de DATA_WIDTH bits +
// tag de segurança de TUSER_WIDTH bits, por exemplo 32+2=34 bits).
//
// >>> NOTA DE PROJETO (desvio deliberado do AXI4 "puro") <<<
// O barramento físico de escrita (m_axi_wdata) tem largura MEM_DATA_WIDTH =
// DATA_WIDTH + TUSER_WIDTH. O TUSER recebido de cada beat do stream (a tag de
// segurança daquela palavra) é escrito junto com o dado, ocupando os bits
// mais significativos do mesmo beat físico — análogo a um bit de tag/ECC
// numa memória "tagged" (mesmo princípio de arquiteturas como CHERI). Por
// isso AWSIZE continua descrevendo o tamanho lógico da palavra (4 bytes), e
// WSTRB é dimensionado para cobrir a largura física completa mas sempre
// totalmente asserted, já que este motor só realiza escritas de palavra
// inteira (sem suporte a escrita parcial). Isso é uma simplificação
// intencional para uma memória privada/dedicada a este DMA, e não um slave
// AXI4 genérico de interconnect.
//
// Implementação em rajadas de 1 beat (awlen=0) por simplicidade, simétrica ao
// mm2s_engine.
// =============================================================================

module s2mm_engine #(
    parameter integer ADDR_WIDTH  = 32,
    parameter integer DATA_WIDTH  = 32, // largura da palavra de dado (TDATA)
    parameter integer TUSER_WIDTH = 2,  // largura da tag de segurança em memória == largura do TUSER
    parameter integer TDEST_WIDTH = 4   // largura do TDEST (ex.: id de roteamento/bypass)
) (
    input  wire                        clk,
    input  wire                        rst_n,

    // ---- Controle vindo dos registradores ----
    input  wire                        start,        // pulso de start
    input  wire [ADDR_WIDTH-1:0]       dest_addr,
    input  wire [31:0]                 length,       // número de palavras a transferir
    output reg                         busy,
    output reg                         done,         // pulso de 1 ciclo ao concluir
    output reg                         error,

    // ---- Status somente-leitura: último TUSER/TDEST recebidos do stream ----
    output reg  [TUSER_WIDTH-1:0]      last_tuser,
    output reg  [TDEST_WIDTH-1:0]      last_tdest,

    // ---- AXI4-Stream escravo (vindo do periférico externo) ----
    input  wire                        s_axis_tvalid,
    input  wire [DATA_WIDTH-1:0]       s_axis_tdata,
    input  wire [TUSER_WIDTH-1:0]      s_axis_tuser,  // tag de segurança da palavra (vai para a memória)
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
    // Largura física = DATA_WIDTH (dado) + TUSER_WIDTH (tag de segurança),
    // ver nota de projeto no cabeçalho do arquivo.
    output reg  [DATA_WIDTH+TUSER_WIDTH-1:0] m_axi_wdata,
    output wire [((DATA_WIDTH+TUSER_WIDTH+7)/8)-1:0] m_axi_wstrb,
    output reg                         m_axi_wlast,
    output reg                         m_axi_wvalid,
    input  wire                        m_axi_wready,

    // ---- AXI4 mestre: canal de resposta de escrita ----
    input  wire [1:0]                  m_axi_bresp,
    input  wire                        m_axi_bvalid,
    output reg                         m_axi_bready
);

    localparam integer MEM_DATA_WIDTH = DATA_WIDTH + TUSER_WIDTH;
    localparam integer WSTRB_WIDTH    = (MEM_DATA_WIDTH + 7) / 8;

    assign m_axi_awsize  = 3'b010; // descreve o tamanho lógico da palavra (4 bytes); ver nota de projeto
    assign m_axi_awburst = 2'b01;  // INCR
    // Todos os bytes físicos válidos: este motor só escreve a palavra+tag inteiras
    assign m_axi_wstrb   = {WSTRB_WIDTH{1'b1}};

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

    // dado + tag de segurança já desempacotados da FIFO, prontos para o canal W
    wire [DATA_WIDTH-1:0]  fifo_rd_tdata = fifo_rd_data[DATA_WIDTH-1:0];
    wire [TUSER_WIDTH-1:0] fifo_rd_tuser = fifo_rd_data[DATA_WIDTH+TUSER_WIDTH-1:DATA_WIDTH];

    // Só emite novo AW quando há dado disponível na FIFO de entrada para escrever
    wire aw_start_cond = (state == S_ADDR) && !m_axi_awvalid && fifo_rd_valid;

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
            m_axi_wdata  <= {MEM_DATA_WIDTH{1'b0}};
            m_axi_wlast  <= 1'b0;
        end else if ((state == S_ADDR) && !m_axi_wvalid && fifo_rd_valid) begin
            m_axi_wvalid <= 1'b1;
            // tag de segurança (vinda do TUSER do stream) + dado, no mesmo beat físico
            m_axi_wdata  <= {fifo_rd_tuser, fifo_rd_tdata};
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
