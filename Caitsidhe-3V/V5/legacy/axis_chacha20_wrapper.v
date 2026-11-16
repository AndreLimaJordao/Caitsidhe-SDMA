`timescale 1ns/1ps

// Processador AXI-Stream ChaCha20-20: um bloco de 64 bytes por vez.
// A chave, o nonce e o contador devem permanecer estáveis durante o pacote.
module axis_chacha20_wrapper #(
    parameter integer DATA_W  = 32,
    parameter integer TUSER_W = 2,
    parameter integer TDEST_W = 4
) (
    input  wire                    clk,
    input  wire                    rst_n,
    input  wire [255:0]            key,
    input  wire [95:0]             nonce,
    input  wire [31:0]             initial_counter,

    input  wire                    s_axis_tvalid,
    output wire                    s_axis_tready,
    input  wire [DATA_W-1:0]       s_axis_tdata,
    input  wire [TUSER_W-1:0]      s_axis_tuser,
    input  wire [TDEST_W-1:0]      s_axis_tdest,
    input  wire                    s_axis_tlast,
    input  wire [TUSER_W-1:0]      requested_taint,
    input  wire                    declassify_authorized,
    input  wire                    declassify_match,
    input  wire                    sink_secure,
    output wire                    policy_violation,

    output wire                    m_axis_tvalid,
    input  wire                    m_axis_tready,
    output wire [DATA_W-1:0]       m_axis_tdata,
    output wire [TUSER_W-1:0]      m_axis_tuser,
    output wire [TDEST_W-1:0]      m_axis_tdest,
    output wire                    m_axis_tlast
);

    localparam integer WORDS_PER_BLOCK = 16;

    wire [TUSER_W-1:0] policy_taint;
    wire policy_stream_allowed;
    wire output_slot_available = !m_axis_tvalid || m_axis_tready;
    wire input_fire = s_axis_tvalid && s_axis_tready;
    reg [3:0] word_index;
    reg [31:0] block_counter;
    reg block_started;
    reg output_valid;
    reg [DATA_W-1:0] output_data;
    reg [TUSER_W-1:0] output_taint;
    reg [TDEST_W-1:0] output_dest;
    reg output_last;
    wire [511:0] block_keystream;
    wire [31:0] effective_counter = block_started ? block_counter : initial_counter;
    wire [DATA_W-1:0] keystream_word = block_keystream[DATA_W*word_index +: DATA_W];

    assign m_axis_tvalid = output_valid;
    assign m_axis_tdata  = output_data;
    assign m_axis_tuser  = output_taint;
    assign m_axis_tdest  = output_dest;
    assign m_axis_tlast  = output_last;

    taint_policy #(
        .TUSER_WIDTH(TUSER_W)
    ) u_taint_policy (
        .input_taint           (s_axis_tuser),
        .requested_taint       (requested_taint),
        .declassify_authorized (declassify_authorized),
        .declassify_match      (declassify_match),
        .sink_secure           (sink_secure),
        .output_taint          (policy_taint),
        .stream_allowed        (policy_stream_allowed),
        .policy_violation      (policy_violation)
    );

    assign s_axis_tready = policy_stream_allowed && output_slot_available;

    chacha20_core u_chacha20_core (
        .key      (key),
        .counter  (effective_counter),
        .nonce    (nonce),
        .keystream(block_keystream)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            word_index   <= 4'd0;
            block_counter <= 32'd0;
            block_started <= 1'b0;
            output_valid <= 1'b0;
            output_data  <= {DATA_W{1'b0}};
            output_taint <= {TUSER_W{1'b0}};
            output_dest  <= {TDEST_W{1'b0}};
            output_last  <= 1'b0;
        end else begin
            if (output_slot_available)
                output_valid <= 1'b0;

            if (input_fire) begin
                block_started <= 1'b1;
                output_valid <= 1'b1;
                output_data  <= s_axis_tdata ^ keystream_word;
                output_taint <= policy_taint;
                output_dest  <= s_axis_tdest;
                output_last  <= s_axis_tlast;

                if (s_axis_tlast || word_index == WORDS_PER_BLOCK - 1) begin
                    word_index    <= 4'd0;
                    // FIX: o bloco seguinte usa (contador do bloco atual)+1, e o contador
                    // do 1o bloco e' initial_counter (antes block_counter partia de 0).
                    block_counter <= effective_counter + 1'b1;
                end else begin
                    word_index <= word_index + 1'b1;
                    // FIX: memoriza initial_counter ja' na 1a palavra, senao a 2a palavra
                    // passa a usar block_counter (=0) com o bloco ainda em andamento.
                    if (!block_started)
                        block_counter <= initial_counter;
                end
            end
        end
    end

endmodule
