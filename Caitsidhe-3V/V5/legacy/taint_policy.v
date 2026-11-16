`timescale 1ns/1ps

// Política de fluxo para rótulos de confidencialidade:
// 00 = público, 01 = confidencial/declassificável, 1x = isolado.
// A política não autentica a autorização; isso pertence ao declassificador confiável.
module taint_policy #(
    parameter integer TUSER_WIDTH = 2
) (
    input  wire [TUSER_WIDTH-1:0] input_taint,
    input  wire [TUSER_WIDTH-1:0] requested_taint,
    input  wire                    declassify_authorized,
    input  wire                    declassify_match,
    input  wire                    sink_secure,
    output wire [TUSER_WIDTH-1:0] output_taint,
    output wire                    stream_allowed,
    output wire                    policy_violation
);

    wire input_isolated = input_taint[TUSER_WIDTH-1];
    wire [1:0] input_level = input_isolated ? 2'd2 : input_taint[0];
    wire [1:0] requested_level = requested_taint[TUSER_WIDTH-1] ? 2'd2 : requested_taint[0];
    wire requested_downgrade = (requested_level < input_level);
    wire valid_declassification = declassify_authorized && declassify_match &&
                                   (input_taint == 2'b01) &&
                                   (requested_taint == 2'b00);
    wire unauthorized_downgrade = requested_downgrade && !valid_declassification;

    assign output_taint = valid_declassification ? requested_taint :
                          unauthorized_downgrade ? input_taint :
                          (requested_level > input_level ? requested_taint : input_taint);
    assign stream_allowed = !input_isolated || sink_secure;
    assign policy_violation = unauthorized_downgrade || !stream_allowed;

endmodule
