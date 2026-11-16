`timescale 1ns/1ps
// POLY1305: Poly1305 MAC engine, streaming BYTE input, RFC 8439 arithmetic.
// Prototype implementation: a 130x130 multiplier is combinational and is not
// area/timing optimized for Nexys 3. No DMA / public release authorization here.
// start supplies the one-time Poly1305 key (not a long-term ChaCha20 key).
// send bytes little-endian in the same order as the message, then assert finish
// after the final byte was handshaken; finish is also valid for zero bytes.
module poly1305_stream (
    input wire clk, input wire rst_n,
    input wire start, input wire [255:0] otk,
    output wire start_ready,
    input wire abort,
    input wire s_valid, output wire s_ready, input wire [7:0] s_data,
    input wire finish,
    output reg tag_valid, input wire tag_ready,
    output reg [127:0] tag,
    output reg busy, output reg error
);
    localparam [2:0] IDLE=0, RECEIVE=1, CALC=2, FINAL=3, OUT=4;
    localparam [129:0] P = (130'h3fffffffffffffffffffffffffffffffb);
    localparam [127:0] CLAMP=128'h0ffffffc0ffffffc0ffffffc0fffffff;
    reg [2:0] state;
    reg [129:0] acc, r;
    reg [127:0] s_key, buffer;
    reg [4:0] byte_count;
    reg calc_final;
    reg [129:0] block_num;
    wire [130:0] sum_full = {1'b0,acc} + {1'b0,block_num};
    wire [129:0] acc_plus_block = (sum_full >= {1'b0,P}) ? (sum_full - {1'b0,P}) : sum_full[129:0];
    wire [259:0] product = acc_plus_block * r;
    // Reduction modulo 2^130-5 using two folds. No division / modulo operator.
    wire [133:0] fold1 = {4'b0,product[129:0]} + ({4'b0,product[259:130]} * 4'd5);
    wire [133:0] fold2 = {4'b0,fold1[129:0]} + (fold1[133:130] * 4'd5);
    wire [133:0] fold3 = {4'b0,fold2[129:0]} + (fold2[133:130] * 4'd5);
    wire [129:0] reduced = (fold3 >= {4'b0,P}) ? (fold3 - {4'b0,P}) : fold3[129:0];
    assign start_ready = state == IDLE;
    assign s_ready = state == RECEIVE && !finish && !abort;
    always @(posedge clk or negedge rst_n) begin
      if (!rst_n) begin
        state<=IDLE;acc<=0;r<=0;s_key<=0;buffer<=0;byte_count<=0;
        calc_final<=0;block_num<=0;tag_valid<=0;tag<=0;busy<=0;error<=0;
      end else begin
        error <= 0;
        if (abort) begin
          state<=IDLE;acc<=0;r<=0;s_key<=0;buffer<=0;
          byte_count<=0;calc_final<=0;block_num<=0;tag_valid<=0;
          tag<=0;busy<=0;error<=1;
        end else case (state)
          IDLE: if (start) begin
            r <= {2'b0, (otk[127:0] & CLAMP)};
            s_key <= otk[255:128];
            acc<=0;buffer<=0;byte_count<=0;calc_final<=0;
            tag_valid<=0;tag<=0;busy<=1;state<=RECEIVE;
          end
          RECEIVE: begin
            if (finish) begin
              if (s_valid) begin
                error<=1; // finish and byte must not be simultaneous
              end else if (byte_count==0) state<=FINAL;
              else begin
                block_num <= {2'b0,buffer} | (130'd1 << (byte_count*8));
                calc_final<=1;state<=CALC;
              end
            end else if (s_valid && s_ready) begin
              buffer[byte_count*8 +: 8] <= s_data;
              if (byte_count==15) begin
                block_num <= {1'b0,1'b1,s_data,buffer[119:0]};
                // Bit128=1, bytes 0..15 in bits 0..127.
                byte_count<=0;buffer<=0;calc_final<=0;state<=CALC;
              end else byte_count<=byte_count+1'b1;
            end
          end
          CALC: begin
            acc<=reduced;
            state<=calc_final ? FINAL : RECEIVE;
          end
          FINAL: begin
            tag <= acc[127:0] + s_key;
            tag_valid<=1;state<=OUT;
          end
          OUT: if (tag_ready) begin
            tag_valid<=0;state<=IDLE;busy<=0;
            r<=0;s_key<=0;acc<=0;buffer<=0;block_num<=0;
          end
          default: begin state<=IDLE;error<=1;busy<=0;end
        endcase
      end
    end
endmodule
