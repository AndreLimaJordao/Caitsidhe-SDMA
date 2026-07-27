`timescale 1ns/1ps
// =============================================================================
// tb_axi_dma_stream_loop.v
// -----------------------------------------------------------------------------
// Testbench de fumaça (smoke test): programa o DMA via AXI4-Lite, faz loopback
// direto do AXI4-Stream de saída (MM2S) para o de entrada (S2MM) simulando um
// periférico "pass-through", e verifica se os dados + tags de segurança
// escritos em DEST_ADDR batem com os originais lidos de BASE_ADDR — inclusive
// com uma tag de segurança DIFERENTE por palavra, provando que ela viaja
// junto com a palavra (e não é um valor fixo por transferência).
// =============================================================================

module tb_axi_dma_stream_loop;

    localparam ADDR_W  = 32;
    localparam DATA_W  = 32;
    localparam TUSER_W = 2;  // largura da tag de segurança (== largura do TUSER)
    localparam TDEST_W = 4;
    localparam MEM_W   = DATA_W + TUSER_W; // largura física da memória "tagged" (34 bits)
    localparam NWORDS  = 8;

    reg clk = 0;
    reg rst_n = 0;
    always #5 clk = ~clk; // 100 MHz

    // ---- AXI4-Lite (config) ----
    reg  [5:0]  s_axi_awaddr;
    reg         s_axi_awvalid;
    wire        s_axi_awready;
    reg  [31:0] s_axi_wdata;
    reg  [3:0]  s_axi_wstrb;
    reg         s_axi_wvalid;
    wire        s_axi_wready;
    wire [1:0]  s_axi_bresp;
    wire        s_axi_bvalid;
    reg         s_axi_bready;
    reg  [5:0]  s_axi_araddr;
    reg         s_axi_arvalid;
    wire        s_axi_arready;
    wire [31:0] s_axi_rdata;
    wire [1:0]  s_axi_rresp;
    wire        s_axi_rvalid;
    reg         s_axi_rready;

    // ---- AXI4 mm2s (read) -- barramento físico de MEM_W bits (dado+tag) ----
    wire [ADDR_W-1:0] m_axi_mm2s_araddr;
    wire [7:0]        m_axi_mm2s_arlen;
    wire [2:0]        m_axi_mm2s_arsize;
    wire [1:0]        m_axi_mm2s_arburst;
    wire              m_axi_mm2s_arvalid;
    reg               m_axi_mm2s_arready;
    reg  [MEM_W-1:0]  m_axi_mm2s_rdata;
    reg  [1:0]        m_axi_mm2s_rresp;
    reg               m_axi_mm2s_rvalid;
    wire              m_axi_mm2s_rready;
    reg               m_axi_mm2s_rlast;

    // ---- stream mm2s -> s2mm (loopback direto = "periférico") ----
    wire                axis_tvalid;
    wire [DATA_W-1:0]   axis_tdata;
    wire [TUSER_W-1:0]  axis_tuser;
    wire [TDEST_W-1:0]  axis_tdest;
    wire                axis_tlast;
    wire                axis_tready;

    // ---- AXI4 s2mm (write) -- barramento físico de MEM_W bits (dado+tag) ----
    wire [ADDR_W-1:0] m_axi_s2mm_awaddr;
    wire [7:0]        m_axi_s2mm_awlen;
    wire [2:0]        m_axi_s2mm_awsize;
    wire [1:0]        m_axi_s2mm_awburst;
    wire              m_axi_s2mm_awvalid;
    reg               m_axi_s2mm_awready;
    wire [MEM_W-1:0]  m_axi_s2mm_wdata;
    wire [((MEM_W+7)/8)-1:0] m_axi_s2mm_wstrb;
    wire              m_axi_s2mm_wlast;
    wire              m_axi_s2mm_wvalid;
    reg               m_axi_s2mm_wready;
    reg  [1:0]        m_axi_s2mm_bresp;
    reg               m_axi_s2mm_bvalid;
    wire              m_axi_s2mm_bready;

    // ---- memórias comportamentais "tagged" (dado + tag de segurança) ----
    reg [MEM_W-1:0] src_mem [0:1023];
    reg [MEM_W-1:0] dst_mem [0:1023];

    integer i;

    // =====================================================================
    // DUT
    // =====================================================================
    axi_dma #(
        .C_S_AXI_LITE_ADDR_WIDTH (6),
        .C_M_AXI_ADDR_WIDTH      (ADDR_W),
        .C_DATA_WIDTH            (DATA_W),
        .C_TUSER_WIDTH           (TUSER_W),
        .C_TDEST_WIDTH           (TDEST_W),
        .C_MM2S_FIFO_DEPTH       (16),
        .C_S2MM_FIFO_DEPTH       (16)
    ) dut (
        .clk   (clk),
        .rst_n (rst_n),

        .s_axi_awaddr (s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_wdata  (s_axi_wdata),  .s_axi_wstrb (s_axi_wstrb),   .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
        .s_axi_bresp  (s_axi_bresp),  .s_axi_bvalid(s_axi_bvalid),  .s_axi_bready(s_axi_bready),
        .s_axi_araddr (s_axi_araddr), .s_axi_arvalid(s_axi_arvalid),.s_axi_arready(s_axi_arready),
        .s_axi_rdata  (s_axi_rdata),  .s_axi_rresp (s_axi_rresp),   .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),

        .m_axi_mm2s_araddr (m_axi_mm2s_araddr), .m_axi_mm2s_arlen(m_axi_mm2s_arlen),
        .m_axi_mm2s_arsize (m_axi_mm2s_arsize),  .m_axi_mm2s_arburst(m_axi_mm2s_arburst),
        .m_axi_mm2s_arvalid(m_axi_mm2s_arvalid), .m_axi_mm2s_arready(m_axi_mm2s_arready),
        .m_axi_mm2s_rdata  (m_axi_mm2s_rdata),   .m_axi_mm2s_rresp(m_axi_mm2s_rresp),
        .m_axi_mm2s_rvalid (m_axi_mm2s_rvalid),  .m_axi_mm2s_rready(m_axi_mm2s_rready),
        .m_axi_mm2s_rlast  (m_axi_mm2s_rlast),

        .m_axis_mm2s_tvalid(axis_tvalid), .m_axis_mm2s_tdata(axis_tdata),
        .m_axis_mm2s_tuser (axis_tuser),  .m_axis_mm2s_tdest(axis_tdest),
        .m_axis_mm2s_tlast (axis_tlast),  .m_axis_mm2s_tready(axis_tready),

        .s_axis_s2mm_tvalid(axis_tvalid), .s_axis_s2mm_tdata(axis_tdata),
        .s_axis_s2mm_tuser (axis_tuser),  .s_axis_s2mm_tdest(axis_tdest),
        .s_axis_s2mm_tlast (axis_tlast),  .s_axis_s2mm_tready(axis_tready),

        .m_axi_s2mm_awaddr (m_axi_s2mm_awaddr), .m_axi_s2mm_awlen(m_axi_s2mm_awlen),
        .m_axi_s2mm_awsize (m_axi_s2mm_awsize),  .m_axi_s2mm_awburst(m_axi_s2mm_awburst),
        .m_axi_s2mm_awvalid(m_axi_s2mm_awvalid), .m_axi_s2mm_awready(m_axi_s2mm_awready),
        .m_axi_s2mm_wdata  (m_axi_s2mm_wdata),   .m_axi_s2mm_wstrb(m_axi_s2mm_wstrb),
        .m_axi_s2mm_wlast  (m_axi_s2mm_wlast),   .m_axi_s2mm_wvalid(m_axi_s2mm_wvalid),
        .m_axi_s2mm_wready (m_axi_s2mm_wready),
        .m_axi_s2mm_bresp  (m_axi_s2mm_bresp),   .m_axi_s2mm_bvalid(m_axi_s2mm_bvalid),
        .m_axi_s2mm_bready (m_axi_s2mm_bready)
    );

    // NOTA: aqui conectamos m_axis_mm2s diretamente em s_axis_s2mm para simular
    // um periférico "pass-through" simplesmente para fins de teste. Em um
    // sistema real, essas portas iriam para o periférico AXI4-Stream externo.

    // =====================================================================
    // Modelo comportamental da memória "tagged" de LEITURA (canal AR/R do MM2S)
    // =====================================================================
    reg [1:0] rd_state;
    localparam RD_IDLE=0, RD_WAIT=1, RD_DATA=2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axi_mm2s_arready <= 1'b0;
            m_axi_mm2s_rvalid  <= 1'b0;
            m_axi_mm2s_rresp   <= 2'b00;
            m_axi_mm2s_rlast   <= 1'b0;
            rd_state <= RD_IDLE;
        end else begin
            case (rd_state)
                RD_IDLE: begin
                    m_axi_mm2s_arready <= 1'b1;
                    if (m_axi_mm2s_arvalid && m_axi_mm2s_arready) begin
                        m_axi_mm2s_arready <= 1'b0;
                        m_axi_mm2s_rdata   <= src_mem[m_axi_mm2s_araddr[11:2]];
                        m_axi_mm2s_rresp   <= 2'b00;
                        m_axi_mm2s_rlast   <= 1'b1;
                        m_axi_mm2s_rvalid  <= 1'b1;
                        rd_state <= RD_DATA;
                    end
                end
                RD_DATA: begin
                    if (m_axi_mm2s_rvalid && m_axi_mm2s_rready) begin
                        m_axi_mm2s_rvalid <= 1'b0;
                        rd_state <= RD_IDLE;
                    end
                end
                default: rd_state <= RD_IDLE;
            endcase
        end
    end

    // =====================================================================
    // Modelo comportamental da memória "tagged" de ESCRITA (AW/W/B do S2MM)
    // =====================================================================
    reg [1:0] wr_state;
    localparam WR_IDLE=0, WR_DATA=1, WR_RESP=2;
    reg [ADDR_W-1:0] wr_addr_latched;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axi_s2mm_awready <= 1'b0;
            m_axi_s2mm_wready  <= 1'b0;
            m_axi_s2mm_bvalid  <= 1'b0;
            m_axi_s2mm_bresp   <= 2'b00;
            wr_state <= WR_IDLE;
        end else begin
            case (wr_state)
                WR_IDLE: begin
                    m_axi_s2mm_awready <= 1'b1;
                    m_axi_s2mm_wready  <= 1'b1;
                    if (m_axi_s2mm_awvalid && m_axi_s2mm_awready) begin
                        wr_addr_latched <= m_axi_s2mm_awaddr;
                        m_axi_s2mm_awready <= 1'b0;
                    end
                    if (m_axi_s2mm_wvalid && m_axi_s2mm_wready) begin
                        dst_mem[m_axi_s2mm_awaddr[11:2]] <= m_axi_s2mm_wdata; // arlen=0: aw e w chegam juntos
                        m_axi_s2mm_wready <= 1'b0;
                        m_axi_s2mm_bvalid <= 1'b1;
                        m_axi_s2mm_bresp  <= 2'b00;
                        wr_state <= WR_RESP;
                    end
                end
                WR_RESP: begin
                    if (m_axi_s2mm_bvalid && m_axi_s2mm_bready) begin
                        m_axi_s2mm_bvalid <= 1'b0;
                        wr_state <= WR_IDLE;
                    end
                end
                default: wr_state <= WR_IDLE;
            endcase
        end
    end

    // =====================================================================
    // Tarefas de acesso ao barramento AXI4-Lite (bus functional model simples)
    // =====================================================================
    task axil_write(input [5:0] addr, input [31:0] data);
        begin
            @(posedge clk);
            s_axi_awaddr  <= addr;
            s_axi_awvalid <= 1'b1;
            s_axi_wdata   <= data;
            s_axi_wstrb   <= 4'hF;
            s_axi_wvalid  <= 1'b1;
            s_axi_bready  <= 1'b1;
            @(posedge clk);
            while (!s_axi_awready) @(posedge clk);
            s_axi_awvalid <= 1'b0;
            s_axi_wvalid  <= 1'b0;
            while (!s_axi_bvalid) @(posedge clk);
            @(posedge clk);
            s_axi_bready <= 1'b0;
        end
    endtask

    task axil_read(input [5:0] addr, output [31:0] data);
        begin
            @(posedge clk);
            s_axi_araddr  <= addr;
            s_axi_arvalid <= 1'b1;
            s_axi_rready  <= 1'b1;
            @(posedge clk);
            while (!s_axi_arready) @(posedge clk);
            s_axi_arvalid <= 1'b0;
            while (!s_axi_rvalid) @(posedge clk);
            data = s_axi_rdata;
            @(posedge clk);
            s_axi_rready <= 1'b0;
        end
    endtask

    reg [31:0] status_val;
    reg [TUSER_W-1:0] expected_sec;

    // =====================================================================
    // Sequência principal do teste
    // =====================================================================
    initial begin
        s_axi_awaddr=0; s_axi_awvalid=0; s_axi_wdata=0; s_axi_wstrb=0; s_axi_wvalid=0; s_axi_bready=0;
        s_axi_araddr=0; s_axi_arvalid=0; s_axi_rready=0;

        // inicializa memória fonte: dado conhecido + tag de segurança POR PALAVRA
        // (tag = índice mod 2^TUSER_W), para provar que ela viaja com a palavra
        // e não é um valor fixo aplicado à transferência inteira.
        for (i = 0; i < NWORDS; i = i + 1) begin
            src_mem[i] = {(i[TUSER_W-1:0]), 32'hA000_0000 + i[31:0]};
            dst_mem[i] = {MEM_W{1'b0}};
        end

        rst_n = 0;
        repeat (5) @(posedge clk);
        rst_n = 1;
        repeat (5) @(posedge clk);

        // Programa registradores: BASE_ADDR=0, LENGTH=NWORDS, DEST_ADDR=0x100
        axil_write(6'h00, 32'h0000_0000); // BASE_ADDR
        axil_write(6'h04, NWORDS);        // LENGTH
        axil_write(6'h08, 32'h0000_0100); // DEST_ADDR (offset 0x100 -> índice 64)
        axil_write(6'h1C, 32'h0000_0007); // MM2S_TDEST (destino de roteamento de teste)
        axil_write(6'h10, 32'h0000_0001); // START

        // Aguarda conclusão via polling do STATUS (bit1=mm2s_done, bit3=s2mm_done)
        status_val = 0;
        while (status_val[3:1] !== 3'b101) begin
            axil_read(6'h0C, status_val);
            @(posedge clk);
        end

        repeat (5) @(posedge clk);

        // Verifica dado + tag de segurança na memória destino, palavra a palavra
        for (i = 0; i < NWORDS; i = i + 1) begin
            if (dst_mem[64 + i] !== src_mem[i]) begin
                $display("FALHA na palavra %0d: esperado(dado+tag)=%h obtido=%h", i, src_mem[i], dst_mem[64+i]);
                $fatal;
            end
        end

        // Verifica se a ÚLTIMA tag de segurança recebida pelo S2MM corresponde
        // à tag da última palavra da transferência (prova de que é por palavra)
        expected_sec = (NWORDS-1);
        axil_read(6'h20, status_val);
        if (status_val[TUSER_W-1:0] !== expected_sec) begin
            $display("FALHA: S2MM_LAST_TUSER esperado=%h obtido=%h", expected_sec, status_val[TUSER_W-1:0]);
            $fatal;
        end

        // Verifica TDEST (fixo por transferência, vindo do registrador MM2S_TDEST)
        axil_read(6'h24, status_val);
        if (status_val !== 32'h0000_0007) begin
            $display("FALHA: S2MM_LAST_TDEST esperado=7 obtido=%h", status_val);
            $fatal;
        end

        $display("SUCESSO: todas as %0d palavras (dado + tag de seguranca por palavra) foram transferidas corretamente via loop MM2S->Stream->S2MM.", NWORDS);
        $finish;
    end

    // watchdog
    initial begin
        #20000;
        $display("TIMEOUT: simulação não terminou a tempo.");
        $fatal;
    end

endmodule
