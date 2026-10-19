`timescale 1ns/1ps

module tb_crypto_loop;

    localparam DATA_W  = 32;
    localparam TUSER_W = 2;
    localparam TDEST_W = 4;

    reg clk = 0;
    reg rst_n = 0;
    always #5 clk = ~clk;

    // Sinais AXI-Stream de Entrada (Master Gerador)
    reg                s_valid;
    wire               s_ready;
    reg  [DATA_W-1:0]  s_data;
    reg  [TUSER_W-1:0] s_user;
    reg  [TDEST_W-1:0] s_dest;
    reg                s_last;

    // Sinais AXI-Stream de Saída (Slave Consumidor)
    wire               m_valid;
    reg                m_ready;
    wire [DATA_W-1:0]  m_data;
    wire [TUSER_W-1:0] m_user;
    wire [TDEST_W-1:0] m_dest;
    wire               m_last;

    // Configuração do Wrapper
    reg [DATA_W-1:0]   reg_xor_key;
    reg                reg_bypass_en;

    // Instância do DUT (Wrapper)
    axis_xor_wrapper #(
        .DATA_W(DATA_W), .TUSER_W(TUSER_W), .TDEST_W(TDEST_W)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .reg_xor_key(reg_xor_key),
        .reg_bypass_en(reg_bypass_en),
        .s_axis_tvalid(s_valid), .s_axis_tready(s_ready),
        .s_axis_tdata(s_data), .s_axis_tuser(s_user), .s_axis_tdest(s_dest), .s_axis_tlast(s_last),
        .requested_taint(s_user), .declassify_authorized(1'b0), .declassify_match(1'b0),
        .sink_secure(1'b1), .policy_violation(),
        .m_axis_tvalid(m_valid), .m_axis_tready(m_ready),
        .m_axis_tdata(m_data), .m_axis_tuser(m_user), .m_axis_tdest(m_dest), .m_axis_tlast(m_last)
    );

    integer i;
    reg [DATA_W-1:0] test_vectors [0:3];

    initial begin
        // Valores iniciais
        test_vectors[0] = 32'hAAAA_BBBB;
        test_vectors[1] = 32'h1111_2222;
        test_vectors[2] = 32'hDEAD_BEEF;
        test_vectors[3] = 32'hCAFE_F00D;

        s_valid = 0; s_data = 0; s_user = 0; s_dest = 0; s_last = 0;
        m_ready = 1; // Sempre pronto para receber
        reg_xor_key   = 32'hFFFF_0000;
        reg_bypass_en = 0;

        // Reset
        rst_n = 0;
        repeat (5) @(posedge clk);
        rst_n = 1;
        repeat (2) @(posedge clk);

        $display("\n=======================================================");
        $display("TESTE 1: BYPASS ATIVO (Dados Brutos == Dados Finais)");
        $display("=======================================================");
        reg_bypass_en = 1;
        
        for (i = 0; i < 4; i = i + 1) begin
            @(posedge clk);
            s_valid = 1;
            s_data  = test_vectors[i];
            s_last  = (i == 3);
            
            while (!s_ready) @(posedge clk);
            @(posedge clk); // Espera propagar pelo Skid Buffer
            s_valid = 0;
            
            if (m_valid) begin
                $display("Dado Bruto Injetado: %h | Dado Final Muxed/Skid: %h", test_vectors[i], m_data);
            end
        end

        repeat (3) @(posedge clk);

        $display("\n=======================================================");
        $display("TESTE 2: CRIPTOGRAFIA ATIVA (Chave XOR: %h)", reg_xor_key);
        $display("=======================================================");
        reg_bypass_en = 0; // Ativa XOR
        
        for (i = 0; i < 4; i = i + 1) begin
            @(posedge clk);
            s_valid = 1;
            s_data  = test_vectors[i];
            s_last  = (i == 3);
            
            while (!s_ready) @(posedge clk);
            @(posedge clk);
            s_valid = 0;
            
            if (m_valid) begin
                $display("Dado Bruto Injetado: %h | Dado Final Criptografado: %h", test_vectors[i], m_data);
            end
        end
        
        repeat (5) @(posedge clk);
        $display("=======================================================\n");
        $finish;
    end
endmodule