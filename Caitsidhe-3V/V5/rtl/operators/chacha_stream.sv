`timescale 1ns/1ps
// ChaCha20-only secure-path operator. NO AEAD and NO public output authorization.
// One 32-bit word at a time, one outstanding output beat, single active session.
// 1st payload block uses counter=1; block 0 is reserved for future Poly1305.
module chacha_stream (
    input wire clk, input wire rst_n,
    input wire start, input wire [255:0] session_key,
    input wire [95:0] session_nonce,
    output wire start_ready, input wire abort,
    input wire s_valid, output wire s_ready,
    input wire [31:0] s_data, input wire [3:0] s_keep,
    input wire [1:0] s_user, input wire s_last,
    output reg m_valid, input wire m_ready,
    output reg [31:0] m_data, output reg [3:0] m_keep,
    output reg [1:0] m_user, output reg m_last,
    output reg done, output reg error, output reg busy
);
    reg [255:0] key_reg;
    reg [95:0] nonce_reg;
    reg [31:0] counter_reg;
    reg [3:0] word_idx;
    reg draining;
    wire [511:0] block;
    wire output_space = !m_valid || m_ready;
    wire input_fire = s_valid && s_ready;
    wire output_fire = m_valid && m_ready;
    assign start_ready = !busy && !m_valid;
    assign s_ready = busy && !draining && output_space && !abort;
    chacha20_core core(.key(key_reg), .counter(counter_reg),
                       .nonce(nonce_reg), .keystream(block));
    integer k;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key_reg <= 0; nonce_reg <= 0; counter_reg <= 1;
            word_idx <= 0; m_valid <= 0; m_data <= 0;
            m_keep <= 0; m_user <= 0; m_last <= 0;
            done <= 0; error <= 0; busy <= 0; draining <= 0;
        end else begin
            done <= 0; error <= 0;
            if (abort) begin
                busy <= 0; draining <= 0; m_valid <= 0;
                key_reg <= 0; nonce_reg <= 0; word_idx <= 0;
                error <= 1;
            end else if (start && start_ready) begin
                busy <= 1; draining <= 0; m_valid <= 0;
                key_reg <= session_key; nonce_reg <= session_nonce;
                counter_reg <= 32'd1; word_idx <= 0;
            end else begin
                if (output_fire && m_last) begin
                    busy <= 0; draining <= 0; done <= 1;
                    key_reg <= 0; nonce_reg <= 0;
                end
                if (output_space) m_valid <= 0;
                if (input_fire) begin
                    // Require contiguous byte enables, and only final beat may be partial.
                    if ((s_keep != 4'b1111 && !s_last) ||
                        (s_keep != 4'b1111 && s_keep != 4'b0111 &&
                         s_keep != 4'b0011 && s_keep != 4'b0001) ||
                        s_user == 2'b11 ||
                        (word_idx == 4'd15 && counter_reg == 32'hffff_ffff && !s_last)) begin
                        busy <= 0; draining <= 0; m_valid <= 0;
                        key_reg <= 0; nonce_reg <= 0;
                        error <= 1;
                    end else begin
                        m_valid <= 1;
                        m_data <= s_data ^ block[32*word_idx +: 32];
                        m_keep <= s_keep;
                        m_user <= s_user; // NEVER reduce confidentiality here
                        m_last <= s_last;
                        if (s_last) draining <= 1;
                        if (word_idx == 4'd15) begin
                            word_idx <= 0;
                            if (!s_last) counter_reg <= counter_reg + 32'd1;
                        end else word_idx <= word_idx + 4'd1;
                    end
                end
            end
        end
    end
endmodule
