`timescale 1ns/1ps

// =============================================================================
// dma_fifo.v
// -----------------------------------------------------------------------------
// FIFO síncrona genérica, com protocolo valid/ready (compatível com AXI-Stream)
// nas duas pontas. Parametrizável em largura de dado e profundidade.
// Usada como bloco importado tanto pelo caminho MM2S (memória -> stream)
// quanto pelo caminho S2MM (stream -> memória) do DMA.
//
// DEPTH deve ser potência de 2.
// =============================================================================

module dma_fifo #(
    parameter integer DATA_WIDTH = 32,
    parameter integer DEPTH      = 16   // potência de 2
) (
    input  wire                      clk,
    input  wire                      rst_n,      // reset assíncrono, ativo baixo

    // ---- Porta de escrita (push) ----
    input  wire                      wr_valid,
    input  wire [DATA_WIDTH-1:0]     wr_data,
    output wire                      wr_ready,   // = !full

    // ---- Porta de leitura (pop) ----
    output wire                      rd_valid,   // = !empty
    output wire [DATA_WIDTH-1:0]     rd_data,
    input  wire                      rd_ready,

    // ---- Flags auxiliares ----
    output wire                      full,
    output wire                      empty,
    output wire [$clog2(DEPTH+1)-1:0] count
);

    localparam integer PTR_W = $clog2(DEPTH);

    // Memória interna (infere BRAM/LUTRAM dependendo da ferramenta de síntese)
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    reg [PTR_W-1:0]  wr_ptr, rd_ptr;
    reg [PTR_W:0]    fifo_cnt; // 1 bit extra para representar "cheio" corretamente

    wire wr_en = wr_valid && wr_ready;
    wire rd_en = rd_valid && rd_ready;

    assign full     = (fifo_cnt == DEPTH[PTR_W:0]);
    assign empty    = (fifo_cnt == {(PTR_W+1){1'b0}});
    assign wr_ready = !full;
    assign rd_valid = !empty;
    assign rd_data  = mem[rd_ptr];
    assign count    = fifo_cnt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr   <= {PTR_W{1'b0}};
        end else if (wr_en) begin
            mem[wr_ptr] <= wr_data;
            wr_ptr      <= wr_ptr + 1'b1;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_ptr <= {PTR_W{1'b0}};
        end else if (rd_en) begin
            rd_ptr <= rd_ptr + 1'b1;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fifo_cnt <= {(PTR_W+1){1'b0}};
        end else begin
            case ({wr_en, rd_en})
                2'b10:   fifo_cnt <= fifo_cnt + 1'b1; // só escreve
                2'b01:   fifo_cnt <= fifo_cnt - 1'b1; // só lê
                default: fifo_cnt <= fifo_cnt;         // ambos ou nenhum -> mantém
            endcase
        end
    end

endmodule
