`timescale 1ns/1ps
// Standalone CRYPTO_SESSION operator demonstration (not connected to LOCKED_DMA DMA yet).
// Trusted provisioning; caller supplies an already-authorized internal job.
module crypto_session_top (
 input wire clk, input wire rst_n,
 input wire provision_valid, input wire provision_slot,
 input wire [255:0] provision_key, input wire [95:0] provision_nonce_seed,
 output wire provision_ready,
 input wire job_valid, input wire job_slot, output wire job_ready,
 output reg job_accepted, output reg job_rejected,
 output wire [95:0] job_nonce,
 input wire abort,
 input wire s_valid, output wire s_ready, input wire [31:0] s_data,
 input wire [3:0] s_keep, input wire [1:0] s_user, input wire s_last,
 output wire m_valid, input wire m_ready, output wire [31:0] m_data,
 output wire [3:0] m_keep, output wire [1:0] m_user, output wire m_last,
 output wire job_done, output wire job_error, output wire busy
);
 wire acquire_ready, acq_ok, acq_error, session_active;
 wire [255:0] key;
 wire [95:0] nonce;
 wire op_ready, op_done, op_error, op_busy;
 reg op_start, release_session;
 reg waiting_acquire;
 assign job_nonce = nonce;
 assign job_ready = acquire_ready && !waiting_acquire && !op_busy;
 assign busy = waiting_acquire || op_busy || session_active;
 assign job_done = op_done;
 assign job_error = op_error || job_rejected;
 key_vault vault(
  .clk(clk), .rst_n(rst_n), .provision_valid(provision_valid),
  .provision_slot(provision_slot), .provision_key(provision_key),
  .provision_nonce_seed(provision_nonce_seed), .provision_ready(provision_ready),
  .acquire_valid(job_valid && job_ready), .acquire_ready(acquire_ready),
  .acquire_slot(job_slot), .acquire_ok(acq_ok), .acquire_error(acq_error),
  .active_key(key), .active_nonce(nonce),
  .session_release(release_session), .session_active(session_active));
 chacha_stream operator_inst(
  .clk(clk),.rst_n(rst_n),.start(op_start),.session_key(key),
  .session_nonce(nonce),.start_ready(op_ready),.abort(abort),
  .s_valid(s_valid),.s_ready(s_ready),.s_data(s_data),.s_keep(s_keep),
  .s_user(s_user),.s_last(s_last),.m_valid(m_valid),.m_ready(m_ready),
  .m_data(m_data),.m_keep(m_keep),.m_user(m_user),.m_last(m_last),
  .done(op_done),.error(op_error),.busy(op_busy));
 always @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
   job_accepted <= 0;job_rejected<=0;op_start<=0;
   release_session<=0;waiting_acquire<=0;
  end else begin
   job_accepted<=0;job_rejected<=0;op_start<=0;release_session<=0;
   if (abort && (waiting_acquire || session_active)) begin
    waiting_acquire<=0;
    release_session<=1;
   end else if (job_valid && job_ready) begin
    waiting_acquire<=1;
   end
   if (waiting_acquire && acq_ok) begin
    waiting_acquire<=0; op_start<=1; job_accepted<=1;
   end else if (waiting_acquire && acq_error) begin
    waiting_acquire<=0; job_rejected<=1;
   end
   if (op_done || op_error) release_session<=1;
  end
 end
endmodule
