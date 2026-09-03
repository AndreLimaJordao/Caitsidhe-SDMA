`timescale 1ns/1ps

module axi_lite_firewall #(
    parameter integer DATA_W = 32,
    parameter integer ADDR_W = 32
) (
    input  wire clk,
    input  wire rst_n,

    // =========================================================================
    // Interface Slave (Conectada ao Master / Plano de Controle)
    // =========================================================================
    // Canal de Endereço de Escrita (AW)
    input  wire [ADDR_W-1:0]     s_axi_awaddr,
    input  wire [1:0]            s_axi_awuser, // 2 bits de Taint
    input  wire                  s_axi_awvalid,
    output wire                  s_axi_awready,
    
    // Canal de Dado de Escrita (W)
    input  wire [DATA_W-1:0]     s_axi_wdata,
    input  wire [(DATA_W/8)-1:0] s_axi_wstrb,
    input  wire                  s_axi_wvalid,
    output wire                  s_axi_wready,
    
    // Canal de Resposta de Escrita (B)
    output wire [1:0]            s_axi_bresp,
    output wire                  s_axi_bvalid,
    input  wire                  s_axi_bready,
    
    // Canal de Endereço de Leitura (AR)
    input  wire [ADDR_W-1:0]     s_axi_araddr,
    input  wire [1:0]            s_axi_aruser, // 2 bits de Taint
    input  wire                  s_axi_arvalid,
    output wire                  s_axi_arready,
    
    // Canal de Dado de Leitura (R)
    output wire [DATA_W-1:0]     s_axi_rdata,
    output wire [1:0]            s_axi_rresp,
    output wire                  s_axi_rvalid,
    input  wire                  s_axi_rready,

    // =========================================================================
    // Interface Master (Conectada ao Slave / Periférico Protegido)
    // =========================================================================
    output wire [ADDR_W-1:0]     m_axi_awaddr,
    output wire                  m_axi_awvalid,
    input  wire                  m_axi_awready,
    
    output wire [DATA_W-1:0]     m_axi_wdata,
    output wire [(DATA_W/8)-1:0] m_axi_wstrb,
    output wire                  m_axi_wvalid,
    input  wire                  m_axi_wready,
    
    input  wire [1:0]            m_axi_bresp,
    input  wire                  m_axi_bvalid,
    output wire                  m_axi_bready,
    
    output wire [ADDR_W-1:0]     m_axi_araddr,
    output wire                  m_axi_arvalid,
    input  wire                  m_axi_arready,
    
    input  wire [DATA_W-1:0]     m_axi_rdata,
    input  wire [1:0]            m_axi_rresp,
    input  wire                  m_axi_rvalid,
    output wire                  m_axi_rready,

    // =========================================================================
    // Sinal de Interrupção
    // =========================================================================
    output wire                  irq_violation
);

    // =========================================================================
    // Lógica do Canal de Escrita (AW, W, B)
    // =========================================================================
    localparam ST_W_IDLE  = 2'b00;
    localparam ST_W_PASS  = 2'b01;
    localparam ST_W_BLOCK = 2'b10;
    
    reg [1:0] w_state;
    reg block_aw_done;
    reg block_w_done;
    reg block_b_valid;
    reg irq_wr;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            w_state       <= ST_W_IDLE;
            block_aw_done <= 1'b0;
            block_w_done  <= 1'b0;
            block_b_valid <= 1'b0;
            irq_wr        <= 1'b0;
        end else begin
            irq_wr <= 1'b0; // Pulso de 1 ciclo por padrão
            
            case (w_state)
                ST_W_IDLE: begin
                    if (s_axi_awvalid) begin
                        if (s_axi_awuser == 2'b00) begin
                            w_state <= ST_W_PASS; // Taint limpo, deixa passar
                        end else begin
                            w_state <= ST_W_BLOCK; // Taint detectado, bloqueia
                            irq_wr  <= 1'b1;       // Dispara interrupção
                            
                            // Se o sinal combinacional de ready estiver alto neste ciclo, 
                            // significa que já absorvemos a requisição
                            if (s_axi_awready) block_aw_done <= 1'b1;
                            if (s_axi_wvalid && s_axi_wready) block_w_done <= 1'b1;
                        end
                    end
                end
                
                ST_W_PASS: begin
                    // Retorna a IDLE apenas quando a resposta final for entregue
                    if (s_axi_bvalid && s_axi_bready) begin
                        w_state <= ST_W_IDLE;
                    end
                end
                
                ST_W_BLOCK: begin
                    // Falsifica a absorção dos canais AW e W (podem chegar em qualquer ordem)
                    if (!block_aw_done && s_axi_awvalid && s_axi_awready) block_aw_done <= 1'b1;
                    if (!block_w_done  && s_axi_wvalid  && s_axi_wready)  block_w_done  <= 1'b1;
                    
                    // Quando absorver ambos, gera a resposta de erro
                    if (block_aw_done && block_w_done && !block_b_valid) begin
                        block_b_valid <= 1'b1;
                    end
                    
                    // Fim do bloqueio
                    if (block_b_valid && s_axi_bready) begin
                        block_b_valid <= 1'b0;
                        block_aw_done <= 1'b0;
                        block_w_done  <= 1'b0;
                        w_state       <= ST_W_IDLE;
                    end
                end
            endcase
        end
    end

    // Roteamento Combinacional (Escrita)
    wire w_is_pass  = (w_state == ST_W_PASS)  || (w_state == ST_W_IDLE && s_axi_awvalid && s_axi_awuser == 2'b00);
    wire w_is_block = (w_state == ST_W_BLOCK) || (w_state == ST_W_IDLE && s_axi_awvalid && s_axi_awuser != 2'b00);

    assign m_axi_awvalid = w_is_pass ? s_axi_awvalid : 1'b0;
    assign s_axi_awready = w_is_pass ? m_axi_awready : (w_is_block && !block_aw_done);
    assign m_axi_awaddr  = s_axi_awaddr; // Pass-through de metadados
    
    assign m_axi_wvalid  = w_is_pass ? s_axi_wvalid : 1'b0;
    assign s_axi_wready  = w_is_pass ? m_axi_wready : (w_is_block && !block_w_done);
    assign m_axi_wdata   = s_axi_wdata;
    assign m_axi_wstrb   = s_axi_wstrb;
    
    assign m_axi_bready  = w_is_pass ? s_axi_bready : 1'b0;
    assign s_axi_bvalid  = w_is_pass ? m_axi_bvalid : block_b_valid;
    assign s_axi_bresp   = w_is_pass ? m_axi_bresp  : 2'b10; // SLVERR (0x2)

    // =========================================================================
    // Lógica do Canal de Leitura (AR, R)
    // =========================================================================
    localparam ST_R_IDLE  = 2'b00;
    localparam ST_R_PASS  = 2'b01;
    localparam ST_R_BLOCK = 2'b10;
    
    reg [1:0] r_state;
    reg block_ar_done;
    reg block_r_valid;
    reg irq_rd;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_state       <= ST_R_IDLE;
            block_ar_done <= 1'b0;
            block_r_valid <= 1'b0;
            irq_rd        <= 1'b0;
        end else begin
            irq_rd <= 1'b0;
            
            case (r_state)
                ST_R_IDLE: begin
                    if (s_axi_arvalid) begin
                        if (s_axi_aruser == 2'b00) begin
                            r_state <= ST_R_PASS;
                        end else begin
                            r_state <= ST_R_BLOCK;
                            irq_rd  <= 1'b1;
                            if (s_axi_arready) block_ar_done <= 1'b1;
                        end
                    end
                end
                
                ST_R_PASS: begin
                    if (s_axi_rvalid && s_axi_rready) begin
                        r_state <= ST_R_IDLE;
                    end
                end
                
                ST_R_BLOCK: begin
                    if (!block_ar_done && s_axi_arvalid && s_axi_arready) block_ar_done <= 1'b1;
                    
                    if (block_ar_done && !block_r_valid) begin
                        block_r_valid <= 1'b1;
                    end
                    
                    if (block_r_valid && s_axi_rready) begin
                        block_r_valid <= 1'b0;
                        block_ar_done <= 1'b0;
                        r_state       <= ST_R_IDLE;
                    end
                end
            endcase
        end
    end

    // Roteamento Combinacional (Leitura)
    wire r_is_pass  = (r_state == ST_R_PASS)  || (r_state == ST_R_IDLE && s_axi_arvalid && s_axi_aruser == 2'b00);
    wire r_is_block = (r_state == ST_R_BLOCK) || (r_state == ST_R_IDLE && s_axi_arvalid && s_axi_aruser != 2'b00);

    assign m_axi_arvalid = r_is_pass ? s_axi_arvalid : 1'b0;
    assign s_axi_arready = r_is_pass ? m_axi_arready : (r_is_block && !block_ar_done);
    assign m_axi_araddr  = s_axi_araddr;
    
    assign m_axi_rready  = r_is_pass ? s_axi_rready : 1'b0;
    assign s_axi_rvalid  = r_is_pass ? m_axi_rvalid : block_r_valid;
    
    // Injeção do Dumb Value 0xDEADBEEF e erro em caso de bloqueio
    assign s_axi_rdata   = r_is_pass ? m_axi_rdata  : 32'hDEADBEEF;
    assign s_axi_rresp   = r_is_pass ? m_axi_rresp  : 2'b10; // SLVERR (0x2)

    // =========================================================================
    // Agregação de Interrupção
    // =========================================================================
    // Gera um pulso de 1 ciclo de clock quando uma violação acontece
    assign irq_violation = irq_wr | irq_rd;

endmodule