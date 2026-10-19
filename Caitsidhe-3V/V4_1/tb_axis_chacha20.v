`timescale 1ns/1ps

module tb_axis_chacha20;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    always #5 clk = ~clk;

    reg [255:0] key;
    reg [95:0] nonce;
    reg [31:0] initial_counter;
    reg s_valid;
    wire s_ready;
    reg [31:0] s_data;
    reg [1:0] s_user;
    reg [3:0] s_dest;
    reg s_last;
    reg [1:0] requested_taint;
    reg declassify_authorized;
    reg declassify_match;
    reg sink_secure;
    wire policy_violation;
    wire m_valid;
    reg m_ready;
    wire [31:0] m_data;
    wire [1:0] m_user;
    wire [3:0] m_dest;
    wire m_last;

    axis_chacha20_wrapper dut (
        .clk(clk), .rst_n(rst_n), .key(key), .nonce(nonce),
        .initial_counter(initial_counter),
        .s_axis_tvalid(s_valid), .s_axis_tready(s_ready),
        .s_axis_tdata(s_data), .s_axis_tuser(s_user),
        .s_axis_tdest(s_dest), .s_axis_tlast(s_last),
        .requested_taint(requested_taint),
        .declassify_authorized(declassify_authorized),
        .declassify_match(declassify_match), .sink_secure(sink_secure),
        .policy_violation(policy_violation),
        .m_axis_tvalid(m_valid), .m_axis_tready(m_ready),
        .m_axis_tdata(m_data), .m_axis_tuser(m_user),
        .m_axis_tdest(m_dest), .m_axis_tlast(m_last)
    );

    initial begin
        key = 256'h1f1e1d1c1b1a191817161514131211100f0e0d0c0b0a09080706050403020100;
        nonce = 96'h000000004a00000009000000;
        initial_counter = 32'd1;
        s_valid = 1'b0;
        s_data = 32'd0;
        s_user = 2'b01;
        s_dest = 4'h3;
        s_last = 1'b1;
        requested_taint = 2'b00;
        declassify_authorized = 1'b1;
        declassify_match = 1'b1;
        sink_secure = 1'b0;
        m_ready = 1'b1;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        s_valid = 1'b1;
        while (!s_ready) @(posedge clk);
        @(posedge clk);
        s_valid = 1'b0;
        while (!m_valid) @(posedge clk);

        if (m_data !== 32'he4e7f110 || m_user !== 2'b00 ||
            m_dest !== 4'h3 || !m_last || policy_violation) begin
            $display("FALHA: data=%h taint=%b dest=%h last=%b violation=%b",
                     m_data, m_user, m_dest, m_last, policy_violation);
            $fatal;
        end

        $display("SUCESSO: ChaCha20 RFC 8439 e declassificacao autorizada validados.");
        $finish;
    end
endmodule
