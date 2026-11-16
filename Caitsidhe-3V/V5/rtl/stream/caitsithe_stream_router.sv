module caitsithe_stream_router import caitsithe_pkg::*; #(
  parameter int DATA_W=32
)(
  input logic clk, rst_n,
  input logic route_load, input route_t route_id,
  output logic route_ready,
  input logic abort,
  // Single input stream and two demonstration destinations: bypass, crypto.
  input logic s_valid, output logic s_ready,
  input logic [DATA_W-1:0] s_data,
  input logic [DATA_W/8-1:0] s_keep,
  input logic [1:0] s_user,
  input logic s_last,
  output logic bypass_valid, input logic bypass_ready,
  output logic [DATA_W-1:0] bypass_data,
  output logic [DATA_W/8-1:0] bypass_keep,
  output logic [1:0] bypass_user,
  output logic bypass_last,
  output logic crypto_valid, input logic crypto_ready,
  output logic [DATA_W-1:0] crypto_data,
  output logic [DATA_W/8-1:0] crypto_keep,
  output logic [1:0] crypto_user,
  output logic crypto_last,
  output logic busy, done, error
);
  route_t active_route;
  logic active;
  assign route_ready = !active;
  assign busy = active;
  assign bypass_data=s_data;
  assign bypass_keep=s_keep;
  assign bypass_user=s_user;
  assign bypass_last=s_last;
  assign crypto_data=s_data;
  assign crypto_keep=s_keep;
  assign crypto_user=s_user;
  assign crypto_last=s_last;
  assign bypass_valid=active && !abort && active_route == ROUTE_BYPASS && s_valid;
  assign crypto_valid=active && !abort && active_route == ROUTE_ENCRYPT && s_valid;
  assign s_ready = active && !abort &&
     ((active_route == ROUTE_BYPASS && bypass_ready) ||
      (active_route == ROUTE_ENCRYPT && crypto_ready));
  // IMPORTANT: done means final input beat routed, NOT downstream completion.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin active<=0; active_route<=ROUTE_BYPASS; done<=0; error<=0; end
    else begin
      done<=0;
      if (abort) begin active<=0; error<=1; end
      else if (route_load && route_ready) begin
        if (route_id==ROUTE_BYPASS || route_id==ROUTE_ENCRYPT) begin
          active<=1; active_route<=route_id; error<=0;
        end else error<=1;
      end
      if (active && s_valid && s_ready && s_last) begin active<=0; done<=1; end
    end
  end
endmodule
