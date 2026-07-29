`timescale 1ns/1ps

module axis_skid_buffer #(
    parameter integer DATA_W  = 32,
    parameter integer TUSER_W = 2,
    parameter integer TDEST_W = 4
) (
    input  wire                 clk,
    input  wire                 rst_n,

    // Interface Slave (Entrada)
    input  wire                 s_valid,
    output wire                 s_ready,
    input  wire [DATA_W-1:0]    s_data,
    input  wire [TUSER_W-1:0]   s_user,
    input  wire [TDEST_W-1:0]   s_dest,
    input  wire                 s_last,

    // Interface Master (Saída)
    output wire                 m_valid,
    input  wire                 m_ready,
    output wire [DATA_W-1:0]    m_data,
    output wire [TUSER_W-1:0]   m_user,
    output wire [TDEST_W-1:0]   m_dest,
    output wire                 m_last
);

    localparam PAYLOAD_W = DATA_W + TUSER_W + TDEST_W + 1; // +1 para o TLAST

    wire [PAYLOAD_W-1:0] s_payload = {s_last, s_dest, s_user, s_data};
    reg  [PAYLOAD_W-1:0] m_payload;
    reg  [PAYLOAD_W-1:0] skid_payload;

    reg m_valid_reg;
    reg skid_valid_reg;
    reg s_ready_reg;

    assign m_valid = m_valid_reg;
    assign s_ready = s_ready_reg;
    assign {m_last, m_dest, m_user, m_data} = m_payload;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_valid_reg    <= 1'b0;
            skid_valid_reg <= 1'b0;
            s_ready_reg    <= 1'b1;
            m_payload      <= {PAYLOAD_W{1'b0}};
            skid_payload   <= {PAYLOAD_W{1'b0}};
        end else begin
            // Condição 1: Saída flui normalmente
            if (m_ready || !m_valid_reg) begin
                if (skid_valid_reg) begin
                    m_payload      <= skid_payload;
                    m_valid_reg    <= 1'b1;
                    skid_valid_reg <= 1'b0;
                    s_ready_reg    <= 1'b1;
                end else if (s_valid) begin
                    m_payload      <= s_payload;
                    m_valid_reg    <= 1'b1;
                    s_ready_reg    <= 1'b1;
                end else begin
                    m_valid_reg    <= 1'b0;
                end
            end 
            // Condição 2: Saída travada (m_ready = 0), mas entrada tem dado válido e skid está livre
            else if (s_valid && s_ready_reg) begin
                skid_payload   <= s_payload;
                skid_valid_reg <= 1'b1;
                s_ready_reg    <= 1'b0; // Trava entrada, buffer cheio
            end
        end
    end
endmodule