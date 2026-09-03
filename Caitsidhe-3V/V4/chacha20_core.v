`timescale 1ns/1ps

// Gerador de bloco ChaCha20-20 conforme RFC 8439, seção 2.3.
// Palavras e portas usam little-endian: a palavra 0 ocupa os bits [31:0].
module chacha20_core (
    input  wire [255:0] key,
    input  wire [31:0]  counter,
    input  wire [95:0]  nonce,
    output wire [511:0] keystream
);

    function [31:0] rotl32;
        input [31:0] value;
        input integer amount;
        begin
            rotl32 = (value << amount) | (value >> (32 - amount));
        end
    endfunction

    function [127:0] quarter_round;
        input [31:0] a_in;
        input [31:0] b_in;
        input [31:0] c_in;
        input [31:0] d_in;
        reg [31:0] a;
        reg [31:0] b;
        reg [31:0] c;
        reg [31:0] d;
        begin
            a = a_in;
            b = b_in;
            c = c_in;
            d = d_in;
            a = a + b; d = rotl32(d ^ a, 16);
            c = c + d; b = rotl32(b ^ c, 12);
            a = a + b; d = rotl32(d ^ a, 8);
            c = c + d; b = rotl32(b ^ c, 7);
            quarter_round = {d, c, b, a};
        end
    endfunction

    function [511:0] make_block;
        input [255:0] key_in;
        input [31:0]  counter_in;
        input [95:0]  nonce_in;
        reg [31:0] x [0:15];
        reg [31:0] initial_state [0:15];
        reg [127:0] qr_result;
        integer i;
        integer round;
        begin
            initial_state[0]  = 32'h61707865;
            initial_state[1]  = 32'h3320646e;
            initial_state[2]  = 32'h79622d32;
            initial_state[3]  = 32'h6b206574;
            initial_state[4]  = key_in[31:0];
            initial_state[5]  = key_in[63:32];
            initial_state[6]  = key_in[95:64];
            initial_state[7]  = key_in[127:96];
            initial_state[8]  = key_in[159:128];
            initial_state[9]  = key_in[191:160];
            initial_state[10] = key_in[223:192];
            initial_state[11] = key_in[255:224];
            initial_state[12] = counter_in;
            initial_state[13] = nonce_in[31:0];
            initial_state[14] = nonce_in[63:32];
            initial_state[15] = nonce_in[95:64];

            for (i = 0; i < 16; i = i + 1)
                x[i] = initial_state[i];

            for (round = 0; round < 10; round = round + 1) begin
                qr_result = quarter_round(x[0], x[4], x[8], x[12]);
                x[0] = qr_result[31:0]; x[4] = qr_result[63:32];
                x[8] = qr_result[95:64]; x[12] = qr_result[127:96];
                qr_result = quarter_round(x[1], x[5], x[9], x[13]);
                x[1] = qr_result[31:0]; x[5] = qr_result[63:32];
                x[9] = qr_result[95:64]; x[13] = qr_result[127:96];
                qr_result = quarter_round(x[2], x[6], x[10], x[14]);
                x[2] = qr_result[31:0]; x[6] = qr_result[63:32];
                x[10] = qr_result[95:64]; x[14] = qr_result[127:96];
                qr_result = quarter_round(x[3], x[7], x[11], x[15]);
                x[3] = qr_result[31:0]; x[7] = qr_result[63:32];
                x[11] = qr_result[95:64]; x[15] = qr_result[127:96];

                qr_result = quarter_round(x[0], x[5], x[10], x[15]);
                x[0] = qr_result[31:0]; x[5] = qr_result[63:32];
                x[10] = qr_result[95:64]; x[15] = qr_result[127:96];
                qr_result = quarter_round(x[1], x[6], x[11], x[12]);
                x[1] = qr_result[31:0]; x[6] = qr_result[63:32];
                x[11] = qr_result[95:64]; x[12] = qr_result[127:96];
                qr_result = quarter_round(x[2], x[7], x[8], x[13]);
                x[2] = qr_result[31:0]; x[7] = qr_result[63:32];
                x[8] = qr_result[95:64]; x[13] = qr_result[127:96];
                qr_result = quarter_round(x[3], x[4], x[9], x[14]);
                x[3] = qr_result[31:0]; x[4] = qr_result[63:32];
                x[9] = qr_result[95:64]; x[14] = qr_result[127:96];
            end

            for (i = 0; i < 16; i = i + 1)
                make_block[32*i +: 32] = x[i] + initial_state[i];
        end
    endfunction

    assign keystream = make_block(key, counter, nonce);

endmodule
