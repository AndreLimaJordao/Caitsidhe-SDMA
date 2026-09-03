`timescale 1ns/1ps

module tb_taint_policy;
    reg  [1:0] input_taint;
    reg  [1:0] requested_taint;
    reg        declassify_authorized;
    reg        declassify_match;
    reg        sink_secure;
    wire [1:0] output_taint;
    wire       stream_allowed;
    wire       policy_violation;

    taint_policy dut (
        .input_taint(input_taint),
        .requested_taint(requested_taint),
        .declassify_authorized(declassify_authorized),
        .declassify_match(declassify_match),
        .sink_secure(sink_secure),
        .output_taint(output_taint),
        .stream_allowed(stream_allowed),
        .policy_violation(policy_violation)
    );

    task check;
        input [1:0] expected_taint;
        input expected_allowed;
        input expected_violation;
        begin
            #1;
            if (output_taint !== expected_taint || stream_allowed !== expected_allowed ||
                policy_violation !== expected_violation) begin
                $display("FALHA: input=%b requested=%b auth=%b match=%b sink_secure=%b -> output=%b allowed=%b violation=%b",
                         input_taint, requested_taint, declassify_authorized,
                         declassify_match, sink_secure, output_taint,
                         stream_allowed, policy_violation);
                $fatal;
            end
        end
    endtask

    initial begin
        declassify_authorized = 1'b0;
        declassify_match = 1'b0;
        sink_secure = 1'b1;

        input_taint = 2'b00; requested_taint = 2'b00;
        check(2'b00, 1'b1, 1'b0);

        input_taint = 2'b00; requested_taint = 2'b01;
        check(2'b01, 1'b1, 1'b0);

        input_taint = 2'b01; requested_taint = 2'b00;
        check(2'b01, 1'b1, 1'b1);

        declassify_authorized = 1'b1;
        declassify_match = 1'b1;
        check(2'b00, 1'b1, 1'b0);

        input_taint = 2'b10; requested_taint = 2'b00;
        declassify_authorized = 1'b0;
        declassify_match = 1'b0;
        check(2'b10, 1'b1, 1'b1);

        input_taint = 2'b10; requested_taint = 2'b10;
        sink_secure = 1'b0;
        check(2'b10, 1'b0, 1'b1);

        input_taint = 2'b10; requested_taint = 2'b11;
        sink_secure = 1'b1;
        check(2'b10, 1'b1, 1'b0);

        $display("SUCESSO: politica de taint validada.");
        $finish;
    end
endmodule
