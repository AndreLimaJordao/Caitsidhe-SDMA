`timescale 1ns/1ps

module tb_axi_dma_crypto;

    localparam ADDR_W  = 32;
    localparam DATA_W  = 32;
    localparam TUSER_W = 2;
    localparam TDEST_W = 4;
    localparam MEM_W   = DATA_W + TUSER_W; // 34 bits (32 dado + 2 TUSER)
    localparam NWORDS  = 8;

    reg clk   = 0;
    reg rst_n = 0;
    always #5 clk = ~clk; // Clock de 100 MHz

    // -------------------------------------------------------------------------
    // Sinais AXI4-Lite (Barramento de Configuração)
    // -------------------------------------------------------------------------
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

    // -------------------------------------------------------------------------
    // Sinais AXI4 Mestre MM2S (Leitura da Memória Fonte)
    // -------------------------------------------------------------------------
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

    // -------------------------------------------------------------------------
    // Interconexão AXI4-Stream: DMA MM2S -> Wrapper Criptográfico
    // -------------------------------------------------------------------------
    wire                mm2s_axis_tvalid;
    wire [DATA_W-1:0]   mm2s_axis_tdata;
    wire [TUSER_W-1:0]  mm2s_axis_tuser;
    wire [TDEST_W-1:0]  mm2s_axis_tdest;
    wire                mm2s_axis_tlast;
    wire                mm2s_axis_tready;

    // -------------------------------------------------------------------------
    // Interconexão AXI4-Stream: Wrapper Criptográfico -> DMA S2MM
    // -------------------------------------------------------------------------
    wire                crypto_axis_tvalid;
    wire [DATA_W-1:0]   crypto_axis_tdata;
    wire [TUSER_W-1:0]  crypto_axis_tuser;
    wire [TDEST_W-1:0]  crypto_axis_tdest;
    wire                crypto_axis_tlast;
    wire                crypto_axis_tready;

    // -------------------------------------------------------------------------
    // Sinais AXI4 Mestre S2MM (Escrita na Memória Destino)
    // -------------------------------------------------------------------------
    wire [ADDR_W-1:0] m_axi_s2mm_awaddr;
    wire [7:0]        m_axi_s2mm_awlen;
    wire [2:0]        m_axi_s2mm_awsize;
    wire [1:0]        m_axi_s2mm_awburst;
    wire              m_axi_s2mm_awvalid;
    reg               m_axi_s2mm_awready;
    wire [MEM_W-1:0]  m_axi_s2mm_wdata;
    wire [3:0]        m_axi_s2mm_wstrb;
    wire              m_axi_s2mm_wlast;
    wire              m_axi_s2mm_wvalid;
    reg               m_axi_s2mm_wready;
    reg  [1:0]        m_axi_s2mm_bresp;
    reg               m_axi_s2mm_bvalid;
    wire              m_axi_s2mm_bready;

    // -------------------------------------------------------------------------
    // Controle do Módulo Criptográfico
    // -------------------------------------------------------------------------
    reg [DATA_W-1:0]  reg_xor_key;
    reg               reg_bypass_en;

    // -------------------------------------------------------------------------
    // Memórias Comportamentais (34 bits por palavra: 32 Dado + 2 TUSER)
    // -------------------------------------------------------------------------
    reg [MEM_W-1:0] src_mem [0:1023];
    reg [MEM_W-1:0] dst_mem [0:1023];

    // Variáveis auxiliares de simulação (compatíveis com Verilog-2005)
    integer i;
    reg [31:0] status_val;
    reg [31:0] raw_data;
    reg [31:0] encrypted_data;
    reg [31:0] expected_xor;
    reg [31:0] final_data;

    // =========================================================================
    // Instanciação dos Módulos (DUT)
    // =========================================================================

    // 1. Instância do Controlador DMA
    axi_dma #(
        .C_S_AXI_LITE_ADDR_WIDTH (6),
        .C_M_AXI_ADDR_WIDTH      (ADDR_W),
        .C_DATA_WIDTH            (DATA_W),
        .C_TUSER_WIDTH           (TUSER_W),
        .C_TDEST_WIDTH           (TDEST_W),
        .C_MM2S_FIFO_DEPTH       (16),
        .C_S2MM_FIFO_DEPTH       (16)
    ) u_axi_dma (
        .clk   (clk),
        .rst_n (rst_n),

        // AXI-Lite
        .s_axi_awaddr (s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_wdata  (s_axi_wdata),  .s_axi_wstrb (s_axi_wstrb),   .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
        .s_axi_bresp  (s_axi_bresp),  .s_axi_bvalid(s_axi_bvalid),  .s_axi_bready(s_axi_bready),
        .s_axi_araddr (s_axi_araddr), .s_axi_arvalid(s_axi_arvalid),.s_axi_arready(s_axi_arready),
        .s_axi_rdata  (s_axi_rdata),  .s_axi_rresp (s_axi_rresp),   .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),

        // AXI4 Read
        .m_axi_mm2s_araddr (m_axi_mm2s_araddr), .m_axi_mm2s_arlen(m_axi_mm2s_arlen),
        .m_axi_mm2s_arsize (m_axi_mm2s_arsize),  .m_axi_mm2s_arburst(m_axi_mm2s_arburst),
        .m_axi_mm2s_arvalid(m_axi_mm2s_arvalid), .m_axi_mm2s_arready(m_axi_mm2s_arready),
        .m_axi_mm2s_rdata  (m_axi_mm2s_rdata),   .m_axi_mm2s_rresp(m_axi_mm2s_rresp),
        .m_axi_mm2s_rvalid (m_axi_mm2s_rvalid),  .m_axi_mm2s_rready(m_axi_mm2s_rready),
        .m_axi_mm2s_rlast  (m_axi_mm2s_rlast),

        // AXI-Stream Out (MM2S)
        .m_axis_mm2s_tvalid(mm2s_axis_tvalid), .m_axis_mm2s_tdata(mm2s_axis_tdata),
        .m_axis_mm2s_tuser (mm2s_axis_tuser),  .m_axis_mm2s_tdest(mm2s_axis_tdest),
        .m_axis_mm2s_tlast (mm2s_axis_tlast),  .m_axis_mm2s_tready(mm2s_axis_tready),

        // AXI-Stream In (S2MM)
        .s_axis_s2mm_tvalid(crypto_axis_tvalid), .s_axis_s2mm_tdata(crypto_axis_tdata),
        .s_axis_s2mm_tuser (crypto_axis_tuser),  .s_axis_s2mm_tdest(crypto_axis_tdest),
        .s_axis_s2mm_tlast (crypto_axis_tlast),  .s_axis_s2mm_tready(crypto_axis_tready),

        // AXI4 Write
        .m_axi_s2mm_awaddr (m_axi_s2mm_awaddr), .m_axi_s2mm_awlen(m_axi_s2mm_awlen),
        .m_axi_s2mm_awsize (m_axi_s2mm_awsize),  .m_axi_s2mm_awburst(m_axi_s2mm_awburst),
        .m_axi_s2mm_awvalid(m_axi_s2mm_awvalid), .m_axi_s2mm_awready(m_axi_s2mm_awready),
        .m_axi_s2mm_wdata  (m_axi_s2mm_wdata),   .m_axi_s2mm_wstrb(m_axi_s2mm_wstrb),
        .m_axi_s2mm_wlast  (m_axi_s2mm_wlast),   .m_axi_s2mm_wvalid(m_axi_s2mm_wvalid),
        .m_axi_s2mm_wready (m_axi_s2mm_wready),
        .m_axi_s2mm_bresp  (m_axi_s2mm_bresp),   .m_axi_s2mm_bvalid(m_axi_s2mm_bvalid),
        .m_axi_s2mm_bready (m_axi_s2mm_bready)
    );

    // 2. Instância do Wrapper Criptográfico (Conectado em Loop na Stream)
    axis_xor_wrapper #(
        .DATA_W  (DATA_W),
        .TUSER_W (TUSER_W),
        .TDEST_W (TDEST_W)
    ) u_crypto_wrapper (
        .clk           (clk),
        .rst_n         (rst_n),
        .reg_xor_key   (reg_xor_key),
        .reg_bypass_en (reg_bypass_en),

        // Entrada Slave (Vem do MM2S do DMA)
        .s_axis_tvalid (mm2s_axis_tvalid),
        .s_axis_tready (mm2s_axis_tready),
        .s_axis_tdata  (mm2s_axis_tdata),
        .s_axis_tuser  (mm2s_axis_tuser),
        .s_axis_tdest  (mm2s_axis_tdest),
        .s_axis_tlast  (mm2s_axis_tlast),
        .requested_taint(mm2s_axis_tuser), .declassify_authorized(1'b0),
        .declassify_match(1'b0), .sink_secure(1'b1), .policy_violation(),

        // Saída Master (Vai para o S2MM do DMA)
        .m_axis_tvalid (crypto_axis_tvalid),
        .m_axis_tready (crypto_axis_tready),
        .m_axis_tdata  (crypto_axis_tdata),
        .m_axis_tuser  (crypto_axis_tuser),
        .m_axis_tdest  (crypto_axis_tdest),
        .m_axis_tlast  (crypto_axis_tlast)
    );

    // =========================================================================
    // Modelos Comportamentais de Memória (BFM AXI4 Read / Write)
    // =========================================================================

    // Modelo AXI Read (MM2S)
    reg [1:0] rd_state;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axi_mm2s_arready <= 1'b0;
            m_axi_mm2s_rvalid  <= 1'b0;
            m_axi_mm2s_rresp   <= 2'b00;
            m_axi_mm2s_rlast   <= 1'b0;
            rd_state           <= 2'b00;
        end else begin
            case (rd_state)
                2'b00: begin
                    m_axi_mm2s_arready <= 1'b1;
                    if (m_axi_mm2s_arvalid && m_axi_mm2s_arready) begin
                        m_axi_mm2s_arready <= 1'b0;
                        m_axi_mm2s_rdata   <= src_mem[m_axi_mm2s_araddr[11:2]];
                        m_axi_mm2s_rresp   <= 2'b00;
                        m_axi_mm2s_rlast   <= 1'b1;
                        m_axi_mm2s_rvalid  <= 1'b1;
                        rd_state           <= 2'b01;
                    end
                end
                2'b01: begin
                    if (m_axi_mm2s_rvalid && m_axi_mm2s_rready) begin
                        m_axi_mm2s_rvalid <= 1'b0;
                        rd_state          <= 2'b00;
                    end
                end
                default: rd_state <= 2'b00;
            endcase
        end
    end

    // Modelo AXI Write (S2MM)
    reg [1:0] wr_state;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axi_s2mm_awready <= 1'b0;
            m_axi_s2mm_wready  <= 1'b0;
            m_axi_s2mm_bvalid  <= 1'b0;
            m_axi_s2mm_bresp   <= 2'b00;
            wr_state           <= 2'b00;
        end else begin
            case (wr_state)
                2'b00: begin
                    m_axi_s2mm_awready <= 1'b1;
                    m_axi_s2mm_wready  <= 1'b1;
                    if (m_axi_s2mm_wvalid && m_axi_s2mm_wready && m_axi_s2mm_awvalid && m_axi_s2mm_awready) begin
                        dst_mem[m_axi_s2mm_awaddr[11:2]] <= m_axi_s2mm_wdata;
                        m_axi_s2mm_awready <= 1'b0;
                        m_axi_s2mm_wready  <= 1'b0;
                        m_axi_s2mm_bvalid  <= 1'b1;
                        m_axi_s2mm_bresp   <= 2'b00;
                        wr_state           <= 2'b01;
                    end
                end
                2'b01: begin
                    if (m_axi_s2mm_bvalid && m_axi_s2mm_bready) begin
                        m_axi_s2mm_bvalid <= 1'b0;
                        wr_state          <= 2'b00;
                    end
                end
                default: wr_state <= 2'b00;
            endcase
        end
    end

    // =========================================================================
    // Tarefas AXI-Lite para Controle do DMA
    // =========================================================================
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
            s_axi_bready  <= 1'b0;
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
            s_axi_rready  <= 1'b0;
        end
    endtask

    // =========================================================================
    // Sequência de Teste Principal
    // =========================================================================
    initial begin
        $dumpfile("dump_dma_crypto.vcd");
        $dumpvars(0, tb_axi_dma_crypto);

        // Inicialização de Sinais
        s_axi_awaddr=0; s_axi_awvalid=0; s_axi_wdata=0; s_axi_wstrb=0; s_axi_wvalid=0; s_axi_bready=0;
        s_axi_araddr=0; s_axi_arvalid=0; s_axi_rready=0;

        reg_xor_key   = 32'hA5A5_5A5A; // Chave de Criptografia
        reg_bypass_en = 0;             // Criptografia ATIVADA

        // Popula memória fonte com dados brutos conhecidos
        for (i = 0; i < NWORDS; i = i + 1) begin
            src_mem[i] = {i[1:0], 32'h1000_0000 + (i * 32'h1111_1111)};
            dst_mem[64 + i] = {MEM_W{1'b0}};
        end

        // Reset do sistema
        rst_n = 0;
        repeat (5) @(posedge clk);
        rst_n = 1;
        repeat (5) @(posedge clk);

        $display("\n==========================================================================");
        $display(" RUNNING TEST 1: TRANSFERENCIA VIA DMA COM CRIPTOGRAFIA XOR ATIVA");
        $display(" Chave Registrada: 0x%h", reg_xor_key);
        $display("==========================================================================");

        // Configura e Dispara DMA via AXI-Lite
        axil_write(6'h00, 32'h0000_0000); // BASE_ADDR (0x00)
        axil_write(6'h04, NWORDS);        // LENGTH (8 palavras)
        axil_write(6'h08, 32'h0000_0100); // DEST_ADDR (0x100 -> índice 64)
        axil_write(6'h1C, 32'h0000_0003); // TDEST
        axil_write(6'h10, 32'h0000_0001); // START

        // Polling do registrador STATUS até a conclusão
        status_val = 0;
        while (status_val[3:1] !== 3'b101) begin
            axil_read(6'h0C, status_val);
            @(posedge clk);
        end

        repeat (5) @(posedge clk);

        // Exibição e verificação dos resultados da Criptografia
        $display("\n--------------------------------------------------------------------------");
        $display(" PALAVRA |  DADO BRUTO (FONTE)  | CRIPTOGRAFADO (DESTINO) | ESPERADO (XOR)");
        $display("--------------------------------------------------------------------------");
        for (i = 0; i < NWORDS; i = i + 1) begin
            raw_data       = src_mem[i][31:0];
            encrypted_data = dst_mem[64 + i][31:0];
            expected_xor   = raw_data ^ reg_xor_key;

            $display("   [%0d]   |      0x%h      |       0x%h       |   0x%h", 
                      i, raw_data, encrypted_data, expected_xor);

            if (encrypted_data !== expected_xor) begin
                $display("\n[ERRO] Falha no dado criptografado na palavra %0d!", i);
                $fatal;
            end
        end
        $display("--------------------------------------------------------------------------");
        $display(" SUCCESS: Todos os dados foram criptografados e escritos corretamente!");

        // ---------------------------------------------------------------------
        // TESTE 2: BYPASS ATIVADO
        // ---------------------------------------------------------------------
        repeat (10) @(posedge clk);
        reg_bypass_en = 1; // Ativa o Bypass do Skid Buffer

        $display("\n==========================================================================");
        $display(" RUNNING TEST 2: TRANSFERENCIA VIA DMA COM BYPASS (DADOS BRUTOS)");
        $display("==========================================================================");

        axil_write(6'h00, 32'h0000_0000); // BASE_ADDR
        axil_write(6'h04, NWORDS);        // LENGTH
        axil_write(6'h08, 32'h0000_0200); // DEST_ADDR (0x200 -> índice 128)
        axil_write(6'h10, 32'h0000_0001); // START

        status_val = 0;
        while (status_val[3:1] !== 3'b101) begin
            axil_read(6'h0C, status_val);
            @(posedge clk);
        end

        repeat (5) @(posedge clk);

        $display("\n--------------------------------------------------------------------------");
        $display(" PALAVRA |  DADO BRUTO (FONTE)  |  DADO FINAL (DESTINO)   | STATUS BYPASS");
        $display("--------------------------------------------------------------------------");
        for (i = 0; i < NWORDS; i = i + 1) begin
            raw_data   = src_mem[i][31:0];
            final_data = dst_mem[128 + i][31:0];

            $display("   [%0d]   |      0x%h      |       0x%h       | OK (PASS)", 
                      i, raw_data, final_data);

            if (final_data !== raw_data) begin
                $display("\n[ERRO] Falha no modo Bypass na palavra %0d!", i);
                $fatal;
            end
        end
        $display("--------------------------------------------------------------------------");
        $display(" SUCCESS: Todos os dados passaram sem alteracao no modo Bypass!\n");

        $finish;
    end

    // Timeout Watchdog
    initial begin
        #30000;
        $display("\n[TIMEOUT] A simulacao ultrapassou o tempo limite.");
        $fatal;
    end

endmodule