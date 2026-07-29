`timescale 1ns/1ps

// =============================================================================
// axi_lite_regs.v
// -----------------------------------------------------------------------------
// Slave AXI4-Lite simples que expõe os registradores de configuração do DMA:
//
//   offset 0x00  BASE_ADDR        (R/W) endereço fonte do MM2S (memória -> stream)
//   offset 0x04  LENGTH           (R/W) nº de palavras de 32 bits a transferir
//   offset 0x08  DEST_ADDR        (R/W) endereço destino do S2MM (stream -> memória)
//   offset 0x0C  STATUS           (R)   status atual do datapath (somente leitura)
//   offset 0x10  START            (W)   escrever bit0=1 gera um pulso de start
//   offset 0x14  CONFIG           (R/W) reservado para uso futuro
//   offset 0x18  MM2S_TUSER       (R/W) reservado — o TUSER agora vem embutido
//                                        na própria palavra de memória (2 bits
//                                        de metadado de segurança por palavra),
//                                        não é mais um valor fixo por transferência
//   offset 0x1C  MM2S_TDEST       (R/W) valor de TDEST aplicado a todos os beats
//                                        da transferência MM2S atual
//   offset 0x20  S2MM_LAST_TUSER  (R)   último TUSER recebido pelo S2MM (debug;
//                                        também já foi persistido na memória
//                                        de destino junto com o dado)
//   offset 0x24  S2MM_LAST_TDEST  (R)   último TDEST recebido pelo S2MM (debug)
//
// Implementação em estilo "single-beat" (sem pipeline profundo), adequada para
// acesso via CPU através de um interconnect AXI4-Lite padrão.
// =============================================================================

module axi_lite_regs #(
    parameter integer ADDR_WIDTH = 6,   // cobre 10 registradores (0x00 .. 0x24)
    parameter integer DATA_WIDTH = 32
) (
    input  wire                       s_axi_aclk,
    input  wire                       s_axi_aresetn,

    // ---- Canal de endereço de escrita ----
    input  wire [ADDR_WIDTH-1:0]      s_axi_awaddr,
    input  wire                       s_axi_awvalid,
    output reg                        s_axi_awready,

    // ---- Canal de dado de escrita ----
    input  wire [DATA_WIDTH-1:0]      s_axi_wdata,
    input  wire [(DATA_WIDTH/8)-1:0]  s_axi_wstrb,
    input  wire                       s_axi_wvalid,
    output reg                        s_axi_wready,

    // ---- Canal de resposta de escrita ----
    output reg  [1:0]                 s_axi_bresp,
    output reg                        s_axi_bvalid,
    input  wire                       s_axi_bready,

    // ---- Canal de endereço de leitura ----
    input  wire [ADDR_WIDTH-1:0]      s_axi_araddr,
    input  wire                       s_axi_arvalid,
    output reg                        s_axi_arready,

    // ---- Canal de dado de leitura ----
    output reg  [DATA_WIDTH-1:0]      s_axi_rdata,
    output reg  [1:0]                 s_axi_rresp,
    output reg                        s_axi_rvalid,
    input  wire                       s_axi_rready,

    // ---- Interface com o datapath do DMA ----
    output reg  [31:0]                reg_base_addr,
    output reg  [31:0]                reg_length,
    output reg  [31:0]                reg_dest_addr,
    output reg  [31:0]                reg_config,       // reservado, não conectado ao datapath
    output reg  [31:0]                reg_mm2s_tuser,   // TUSER fixo aplicado pelo MM2S
    output reg  [31:0]                reg_mm2s_tdest,   // TDEST fixo aplicado pelo MM2S
    output wire                       start_pulse,      // pulso de 1 ciclo quando START.bit0 é escrito com 1
    input  wire [31:0]                status_in,        // valor combinacional vindo do datapath (popula STATUS)
    input  wire [31:0]                s2mm_last_tuser,  // último TUSER recebido pelo S2MM (zero-extendido)
    input  wire [31:0]                s2mm_last_tdest   // último TDEST recebido pelo S2MM (zero-extendido)
);

    localparam integer ADDR_LSB  = 2; // registradores alinhados em 4 bytes
    localparam [3:0]   REG_BASE           = 4'd0,
                        REG_LEN            = 4'd1,
                        REG_DEST           = 4'd2,
                        REG_STATUS         = 4'd3,
                        REG_START          = 4'd4,
                        REG_CONFIG         = 4'd5,
                        REG_MM2S_TUSER     = 4'd6,
                        REG_MM2S_TDEST     = 4'd7,
                        REG_S2MM_LAST_TUSER = 4'd8,
                        REG_S2MM_LAST_TDEST = 4'd9;

    reg                  start_pulse_r;

    assign start_pulse = start_pulse_r;

    // Decodificação combinacional a partir do endereço presente no barramento
    // no exato ciclo em que write_en/read_addr_en está ativo (evita usar um
    // registrador que só seria atualizado nesse mesmo ciclo).
    wire [3:0] wr_sel = s_axi_awaddr[ADDR_WIDTH-1:ADDR_LSB];
    wire [3:0] rd_sel = s_axi_araddr[ADDR_WIDTH-1:ADDR_LSB];

    // -------------------------------------------------------------------
    // Handshake do canal de escrita (AW + W aceitos juntos, modelo simples)
    // -------------------------------------------------------------------
    wire write_en = s_axi_awvalid && s_axi_wvalid && !s_axi_awready && !s_axi_bvalid;

    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
        end else begin
            s_axi_awready <= write_en;
            s_axi_wready  <= write_en;
        end
    end

    // -------------------------------------------------------------------
    // Registradores de configuração
    // -------------------------------------------------------------------
    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            reg_base_addr  <= 32'd0;
            reg_length     <= 32'd0;
            reg_dest_addr  <= 32'd0;
            reg_config     <= 32'd0;
            reg_mm2s_tuser <= 32'd0;
            reg_mm2s_tdest <= 32'd0;
            start_pulse_r  <= 1'b0;
        end else begin
            start_pulse_r <= 1'b0; // valor padrão: pulso dura apenas 1 ciclo

            if (write_en) begin
                case (wr_sel)
                    REG_BASE:       reg_base_addr  <= s_axi_wdata;
                    REG_LEN:        reg_length     <= s_axi_wdata;
                    REG_DEST:       reg_dest_addr  <= s_axi_wdata;
                    REG_CONFIG:     reg_config     <= s_axi_wdata;
                    REG_MM2S_TUSER: reg_mm2s_tuser <= s_axi_wdata;
                    REG_MM2S_TDEST: reg_mm2s_tdest <= s_axi_wdata;
                    REG_START:      if (s_axi_wdata[0]) start_pulse_r <= 1'b1;
                    default:        ; // registradores somente leitura, escrita ignorada
                endcase
            end
        end
    end

    // -------------------------------------------------------------------
    // Canal de resposta de escrita (BRESP)
    // -------------------------------------------------------------------
    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            s_axi_bvalid <= 1'b0;
            s_axi_bresp  <= 2'b00;
        end else if (write_en) begin
            s_axi_bvalid <= 1'b1;
            s_axi_bresp  <= 2'b00; // OKAY
        end else if (s_axi_bvalid && s_axi_bready) begin
            s_axi_bvalid <= 1'b0;
        end
    end

    // -------------------------------------------------------------------
    // Canal de endereço de leitura
    // -------------------------------------------------------------------
    wire read_addr_en = s_axi_arvalid && !s_axi_arready && !s_axi_rvalid;

    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            s_axi_arready <= 1'b0;
        end else begin
            s_axi_arready <= read_addr_en;
        end
    end

    // -------------------------------------------------------------------
    // Canal de dado de leitura
    // -------------------------------------------------------------------
    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rresp  <= 2'b00;
            s_axi_rdata  <= 32'd0;
        end else if (read_addr_en) begin
            s_axi_rvalid <= 1'b1;
            s_axi_rresp  <= 2'b00; // OKAY
            case (rd_sel)
                REG_BASE:            s_axi_rdata <= reg_base_addr;
                REG_LEN:             s_axi_rdata <= reg_length;
                REG_DEST:            s_axi_rdata <= reg_dest_addr;
                REG_STATUS:          s_axi_rdata <= status_in;
                REG_START:           s_axi_rdata <= 32'd0; // registrador de pulso, sempre lê 0
                REG_CONFIG:          s_axi_rdata <= reg_config;
                REG_MM2S_TUSER:      s_axi_rdata <= reg_mm2s_tuser;
                REG_MM2S_TDEST:      s_axi_rdata <= reg_mm2s_tdest;
                REG_S2MM_LAST_TUSER: s_axi_rdata <= s2mm_last_tuser;
                REG_S2MM_LAST_TDEST: s_axi_rdata <= s2mm_last_tdest;
                default:             s_axi_rdata <= 32'd0;
            endcase
        end else if (s_axi_rvalid && s_axi_rready) begin
            s_axi_rvalid <= 1'b0;
        end
    end

endmodule
