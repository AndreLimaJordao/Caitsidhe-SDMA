`timescale 1ns/1ps
// AEAD reference AEAD: bounded, byte-stream ChaCha20-Poly1305 (RFC 8439).
// Inputs: AAD bytes, then payload bytes. For encryption, input is plaintext;
// for decryption, input is ciphertext. Captured ciphertext is authenticated.
// Outputs: result_valid/ok/tag, then result_ready handshakes release ciphertext
// (encrypt) or authenticated plaintext (decrypt). No output on bad tag.
// This reference is NOT an AXI DMA adapter, HSM security boundary, nor an
// optimized FPGA implementation. A session key is given by trusted logic.
module aead_buffered #(
    parameter integer MAX_AAD = 128,
    parameter integer MAX_PAYLOAD = 256
) (
    input wire clk, input wire rst_n,
    input wire start, output wire start_ready, input wire abort,
    input wire decrypt,
    input wire [255:0] key, input wire [95:0] nonce,
    input wire [15:0] aad_length, input wire [15:0] payload_length,
    input wire [127:0] expected_tag,
    input wire s_valid, output wire s_ready, input wire [7:0] s_data,
    output reg result_valid, input wire result_ready,
    output reg result_ok, output reg [127:0] result_tag,
    output wire m_valid, input wire m_ready, output wire [7:0] m_data,
    output reg done, output reg error, output wire busy
);
    localparam [3:0] IDLE=0, AAD=1, PAYLOAD=2, MAC_START=3,
                     MAC_SEND=4, MAC_FINISH=5, MAC_WAIT=6,
                     RESULT=7, OUTPUT=8;
    reg [3:0] state;
    reg [255:0] key_reg;
    reg [95:0] nonce_reg;
    reg [127:0] expected_reg;
    reg dec_reg;
    reg [15:0] aad_len_reg, payload_len_reg;
    reg [15:0] aad_count, in_count, out_count;
    reg [17:0] mac_idx;
    reg [7:0] aad_mem [0:MAX_AAD-1];
    reg [7:0] ct_mem [0:MAX_PAYLOAD-1];
    wire [17:0] padded_aad = ({2'b00,aad_len_reg}+18'd15) & 18'h3fff0;
    wire [17:0] padded_payload = ({2'b00,payload_len_reg}+18'd15) & 18'h3fff0;
    wire [17:0] mac_length = padded_aad + padded_payload + 18'd16;
    wire [15:0] ks_offset = state==PAYLOAD ? in_count : out_count;
    wire [31:0] block_counter = 32'd1 + {16'd0, ks_offset[15:6]};
    wire [511:0] stream_block;
    wire [511:0] block0;
    wire [255:0] poly_key = block0[255:0];
    wire [7:0] ks_byte = stream_block[(ks_offset[5:0]*8) +: 8];
    chacha20_core enc_core(.key(key_reg),.nonce(nonce_reg),
                           .counter(block_counter),.keystream(stream_block));
    chacha20_core mac_key_core(.key(key_reg),.nonce(nonce_reg),
                               .counter(32'd0),.keystream(block0));

    reg [7:0] mac_byte;
    reg poly_start, poly_finish;
    wire poly_start_ready, poly_s_ready, poly_tag_valid, poly_busy, poly_error;
    wire [127:0] poly_tag;
    wire poly_s_valid = state==MAC_SEND && mac_idx < mac_length;
    wire poly_tag_ready = state==MAC_WAIT;
    poly1305_stream poly(
        .clk(clk),.rst_n(rst_n),.start(poly_start),.otk(poly_key),
        .start_ready(poly_start_ready),.abort(abort),
        .s_valid(poly_s_valid),.s_ready(poly_s_ready),.s_data(mac_byte),
        .finish(poly_finish),.tag_valid(poly_tag_valid),
        .tag_ready(poly_tag_ready),.tag(poly_tag),
        .busy(poly_busy),.error(poly_error));

    // MAC input: padded AAD || padded ciphertext || LE64(aad_len) || LE64(ct_len)
    always @* begin
        mac_byte = 8'h00;
        if (mac_idx < padded_aad) begin
            if (mac_idx < {2'b00,aad_len_reg}) mac_byte=aad_mem[mac_idx];
        end else if (mac_idx < padded_aad + padded_payload) begin
            if (mac_idx - padded_aad < {2'b00,payload_len_reg})
                mac_byte=ct_mem[mac_idx-padded_aad];
        end else if (mac_idx < padded_aad+padded_payload+18'd8) begin
            case(mac_idx-(padded_aad+padded_payload))
                0: mac_byte=aad_len_reg[7:0];
                1: mac_byte=aad_len_reg[15:8];
                default: mac_byte=0;
            endcase
        end else begin
            case(mac_idx-(padded_aad+padded_payload+18'd8))
                0: mac_byte=payload_len_reg[7:0];
                1: mac_byte=payload_len_reg[15:8];
                default: mac_byte=0;
            endcase
        end
    end
    assign start_ready = state==IDLE;
    assign busy = state!=IDLE;
    assign s_ready = (state==AAD || state==PAYLOAD) && !abort;
    assign m_valid = (state==OUTPUT) && out_count < payload_len_reg;
    assign m_data = ct_mem[out_count] ^ (dec_reg ? ks_byte : 8'h00);

    always @(posedge clk or negedge rst_n) begin
      if (!rst_n) begin
        state<=IDLE;key_reg<=0;nonce_reg<=0;expected_reg<=0;dec_reg<=0;
        aad_len_reg<=0;payload_len_reg<=0;aad_count<=0;in_count<=0;
        out_count<=0;mac_idx<=0;poly_start<=0;poly_finish<=0;
        result_valid<=0;result_ok<=0;result_tag<=0;done<=0;error<=0;
      end else begin
        done<=0;error<=0;poly_start<=0;poly_finish<=0;
        if (abort) begin
          state<=IDLE;key_reg<=0;nonce_reg<=0;expected_reg<=0;
          result_valid<=0;result_ok<=0;result_tag<=0;
          aad_count<=0;in_count<=0;out_count<=0;mac_idx<=0;error<=1;
        end else case(state)
          IDLE: if(start) begin
            if(aad_length>MAX_AAD || payload_length>MAX_PAYLOAD) begin
              error<=1;
            end else begin
              key_reg<=key;nonce_reg<=nonce;expected_reg<=expected_tag;
              dec_reg<=decrypt;aad_len_reg<=aad_length;
              payload_len_reg<=payload_length;aad_count<=0;in_count<=0;
              out_count<=0;mac_idx<=0;result_valid<=0;result_ok<=0;
              result_tag<=0;
              state <= aad_length!=0 ? AAD : (payload_length!=0 ? PAYLOAD : MAC_START);
            end
          end
          AAD: if(s_valid && s_ready) begin
            aad_mem[aad_count] <= s_data;
            aad_count<=aad_count+1'b1;
            if(aad_count+1'b1==aad_len_reg)
                state <= payload_len_reg!=0 ? PAYLOAD : MAC_START;
          end
          PAYLOAD: if(s_valid && s_ready) begin
            ct_mem[in_count] <= dec_reg ? s_data : (s_data ^ ks_byte);
            in_count<=in_count+1'b1;
            if(in_count+1'b1==payload_len_reg) state<=MAC_START;
          end
          MAC_START: if(poly_start_ready) begin
            poly_start<=1;
            mac_idx<=0;
            state<=MAC_SEND;
          end
          MAC_SEND: if(poly_s_valid && poly_s_ready) begin
            mac_idx<=mac_idx+1'b1;
            if(mac_idx+1'b1==mac_length) state<=MAC_FINISH;
          end
          MAC_FINISH: begin
            // Following the last handshake, Poly1305 has to complete CALC
            // before finish. s_ready=0 while it is performing that CALC.
            if(poly_s_ready) begin
                poly_finish<=1;
                state<=MAC_WAIT;
            end
          end
          MAC_WAIT: if(poly_tag_valid) begin
            result_tag<=poly_tag;
            result_ok<=(!dec_reg || poly_tag==expected_reg);
            result_valid<=1;
            state<=RESULT;
          end
          RESULT: if(result_valid && result_ready) begin
            result_valid<=0;
            if(dec_reg && !result_ok) begin
              state<=IDLE;key_reg<=0;nonce_reg<=0;error<=1;
            end else if(payload_len_reg==0) begin
              state<=IDLE;key_reg<=0;nonce_reg<=0;done<=1;
            end else begin
              out_count<=0;state<=OUTPUT;
            end
          end
          OUTPUT: if(m_valid && m_ready) begin
            out_count<=out_count+1'b1;
            if(out_count+1'b1==payload_len_reg) begin
              state<=IDLE;key_reg<=0;nonce_reg<=0;done<=1;
            end
          end
          default: begin state<=IDLE;error<=1;end
        endcase
      end
    end
endmodule
