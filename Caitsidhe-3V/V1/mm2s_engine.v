// =============================================================================
// mm2s_engine.v
// -----------------------------------------------------------------------------
// Motor MM2S (Memory-Mapped to Stream).
// Lê LENGTH palavras de 32 bits a partir de BASE_ADDR via AXI4 (mestre, apenas
// canal de leitura), empilha na FIFO de saída, e drena a FIFO para uma
// interface AXI4-Stream mestre em direção ao periférico externo.
//
// Implementação em rajadas de 1 beat (arlen=0) por simplicidade e robustez,
// já que o ritmo de consumo depende do periférico em stream. Pode ser
// estendido para rajadas maiores (INCR) se for necessário mais banda.
// =============================================================================

module mm2s_engine #(
    parameter integer ADDR_WIDTH = 32,
    parameter integer DATA_WIDTH = 32
) (
    input  wire                      clk,
    input  wire                      rst_n,

    // ---- Controle vindo dos registradores ----
    input  wire                      start,       // pulso de start
    input  wire [ADDR_WIDTH-1:0]     base_addr,
    input  wire [31:0]               length,      // número de palavras de 32 bits
    output reg                       busy,
    output reg                       done,        // pulso de 1 ciclo ao concluir
    output reg                       error,

    // ---- AXI4 mestre: canal de endereço de leitura ----
    output reg  [ADDR_WIDTH-1:0]     m_axi_araddr,
    output reg  [7:0]                m_axi_arlen,
    output wire [2:0]                m_axi_arsize,
    output wire [1:0]                m_axi_arburst,
    output reg                       m_axi_arvalid,
    input  wire                      m_axi_arready,

    // ---- AXI4 mestre: canal de dado de leitura ----
    input  wire [DATA_WIDTH-1:0]     m_axi_rdata,
    input  wire [1:0]                m_axi_rresp,
    input  wire                      m_axi_rvalid,
    output reg                       m_axi_rready,
    input  wire                      m_axi_rlast,

    // ---- Escrita na FIFO de saída (dados vindos da memória) ----
    output wire                      fifo_wr_valid,
    output wire [DATA_WIDTH-1:0]     fifo_wr_data,
    input  wire                      fifo_wr_ready,

    // ---- Leitura da FIFO de saída (dados a caminho do periférico) ----
    input  wire                      fifo_rd_valid,
    input  wire [DATA_WIDTH-1:0]     fifo_rd_data,
    output wire                      fifo_rd_ready,

    // ---- AXI4-Stream mestre (para o periférico externo) ----
    output wire                      m_axis_tvalid,
    output wire [DATA_WIDTH-1:0]     m_axis_tdata,
    output wire                      m_axis_tlast,
    input  wire                      m_axis_tready
);

    assign m_axi_arsize  = 3'b010; // 4 bytes por beat
    assign m_axi_arburst = 2'b01;  // INCR

    // -------------------------------------------------------------------
    // FSM de leitura de memória -> FIFO de saída
    // -------------------------------------------------------------------
    localparam [1:0] S_IDLE = 2'd0,
                      S_ADDR = 2'd1,
                      S_DATA = 2'd2,
                      S_DONE = 2'd3;

    reg [1:0]            state;
    reg [31:0]            word_cnt;   // palavras já lidas
    reg [31:0]            total_len;  // cópia local de LENGTH para esta transferência
    reg [ADDR_WIDTH-1:0]  cur_addr;

    // Só emite novo AR se ainda houver espaço garantido na FIFO de saída
    wire ar_start_cond = (state == S_ADDR) && !m_axi_arvalid && fifo_wr_ready;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axi_arvalid <= 1'b0;
        end else if (ar_start_cond) begin
            m_axi_arvalid <= 1'b1;
        end else if (m_axi_arvalid && m_axi_arready) begin
            m_axi_arvalid <= 1'b0;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axi_araddr <= {ADDR_WIDTH{1'b0}};
            m_axi_arlen  <= 8'd0;
        end else if (ar_start_cond) begin
            m_axi_araddr <= cur_addr;
            m_axi_arlen  <= 8'd0; // 1 beat por transação
        end
    end

    // rready fica em alto enquanto aguardamos o dado da transação corrente
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axi_rready <= 1'b0;
        end else if (m_axi_arvalid && m_axi_arready) begin
            m_axi_rready <= 1'b1;
        end else if (m_axi_rvalid && m_axi_rready) begin
            m_axi_rready <= 1'b0;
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
                        cur_addr  <= base_addr;
                        word_cnt  <= 32'd0;
                        error     <= 1'b0;
                        busy      <= 1'b1;
                        state     <= (length == 32'd0) ? S_DONE : S_ADDR;
                    end
                end

                S_ADDR: begin
                    // aguarda handshake do AR (tratado nos blocos acima)
                    if (m_axi_arvalid && m_axi_arready)
                        state <= S_DATA;
                end

                S_DATA: begin
                    if (m_axi_rvalid && m_axi_rready) begin
                        if (m_axi_rresp != 2'b00)
                            error <= 1'b1;

                        word_cnt <= word_cnt + 1'b1;
                        cur_addr <= cur_addr + 32'd4;

                        if ((word_cnt + 1'b1) >= total_len)
                            state <= S_DONE;
                        else
                            state <= S_ADDR;
                    end
                end

                S_DONE: begin
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

    // Dado lido da memória é empurrado para a FIFO de saída
    assign fifo_wr_valid = (state == S_DATA) && m_axi_rvalid && m_axi_rready;
    assign fifo_wr_data  = m_axi_rdata;

    // -------------------------------------------------------------------
    // Drenagem da FIFO de saída -> AXI4-Stream mestre
    // tlast é gerado quando o total de palavras da transferência é atingido
    // -------------------------------------------------------------------
    reg [31:0] stream_word_cnt;
    reg [31:0] stream_total_len;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            stream_word_cnt  <= 32'd0;
            stream_total_len <= 32'd0;
        end else begin
            if (start && state == S_IDLE) begin
                stream_word_cnt  <= 32'd0;
                stream_total_len <= length;
            end else if (m_axis_tvalid && m_axis_tready) begin
                stream_word_cnt <= stream_word_cnt + 1'b1;
            end
        end
    end

    assign m_axis_tvalid = fifo_rd_valid;
    assign m_axis_tdata  = fifo_rd_data;
    assign m_axis_tlast  = fifo_rd_valid && ((stream_word_cnt + 1'b1) >= stream_total_len);
    assign fifo_rd_ready = m_axis_tready;

endmodule
