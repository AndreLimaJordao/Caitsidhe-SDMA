`timescale 1ns/1ps
// CRYPTO_SESSION teaching/reference vault. Trusted provisioning port MUST be isolated from CPU.
// nonce_next is volatile: provisioning must use a fresh nonce seed across resets.
module key_vault #(
    parameter integer SLOTS = 2,
    parameter integer SLOT_W = 1
) (
    input wire clk, input wire rst_n,
    input wire provision_valid, input wire [SLOT_W-1:0] provision_slot,
    input wire [255:0] provision_key, input wire [95:0] provision_nonce_seed,
    output wire provision_ready,
    input wire acquire_valid, output wire acquire_ready,
    input wire [SLOT_W-1:0] acquire_slot,
    output reg acquire_ok, output reg acquire_error,
    output reg [255:0] active_key, output reg [95:0] active_nonce,
    input wire session_release, output reg session_active
);
    reg [255:0] keys [0:SLOTS-1];
    reg [95:0] next_nonce [0:SLOTS-1];
    reg valid [0:SLOTS-1];
    integer i;
    assign provision_ready = !session_active;
    assign acquire_ready = !session_active && !provision_valid;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            session_active <= 1'b0;
            acquire_ok <= 1'b0;
            acquire_error <= 1'b0;
            active_key <= 256'd0;
            active_nonce <= 96'd0;
            for (i=0;i<SLOTS;i=i+1) begin
                valid[i] <= 1'b0;
                keys[i] <= 256'd0;
                next_nonce[i] <= 96'd0;
            end
        end else begin
            acquire_ok <= 1'b0;
            acquire_error <= 1'b0;
            if (session_release && session_active) begin
                session_active <= 1'b0;
                active_key <= 256'd0;
                active_nonce <= 96'd0;
            end else if (provision_valid && provision_ready) begin
                if (provision_slot < SLOTS) begin
                    keys[provision_slot] <= provision_key;
                    next_nonce[provision_slot] <= provision_nonce_seed;
                    valid[provision_slot] <= 1'b1;
                end
            end else if (acquire_valid && acquire_ready) begin
                if (acquire_slot < SLOTS && valid[acquire_slot] &&
                    next_nonce[acquire_slot] != {96{1'b1}}) begin
                    active_key <= keys[acquire_slot];
                    active_nonce <= next_nonce[acquire_slot];
                    next_nonce[acquire_slot] <= next_nonce[acquire_slot] + 96'd1;
                    session_active <= 1'b1;
                    acquire_ok <= 1'b1;
                end else begin
                    acquire_error <= 1'b1;
                end
            end
        end
    end
endmodule
