`timescale 1ns/1ps
module tb_crypto_session;
 reg clk=0; always #5 clk=~clk;
 reg rst_n=0, provision_valid=0, provision_slot=0;
 reg [255:0] provision_key=0; reg [95:0] provision_nonce_seed=0;
 wire provision_ready;
 reg job_valid=0, job_slot=0; wire job_ready,job_accepted,job_rejected;
 wire [95:0] job_nonce;
 reg abort=0,s_valid=0; wire s_ready;
 reg [31:0] s_data=0; reg [3:0] s_keep=4'hf; reg [1:0] s_user=2'b01;
 reg s_last=0,m_ready=0;
 wire m_valid,m_last,job_done,job_error,busy;
 wire [31:0] m_data;wire [3:0] m_keep;wire [1:0] m_user;
 crypto_session_top dut(.*);
 reg [31:0] expected [0:15];
 integer rx=0, done_count=0, rejected_count=0, err_count=0;
 integer j;
 reg check_vector=0;
 // Backpressure generator runs independently of send_word(): the source
 // must never wait on s_ready while also withholding m_ready indefinitely.
 reg stall_enable=0;
 integer stall_cycle=0;
 always @(negedge clk) begin
   if (!rst_n) begin
     stall_cycle = 0;
     m_ready = 0;
   end else if (stall_enable) begin
     stall_cycle = stall_cycle + 1;
     m_ready = ((stall_cycle % 5) != 0) && ((stall_cycle % 5) != 1);
   end
 end
 always @(posedge clk) if (rst_n) begin
   if (m_valid && m_ready) begin
     if (check_vector) begin
       if (rx >= 16 || m_data !== expected[rx])
          $fatal(1,"CRYPTO_SESSION RFC mismatch rx=%0d got=%h expected=%h",rx,m_data,expected[rx]);
       if (m_user !== 2'b01 || m_keep !== 4'hf || m_last !== (rx==15))
          $fatal(1,"CRYPTO_SESSION sideband mismatch at word %0d",rx);
     end
     rx=rx+1;
   end
   if (job_done) done_count=done_count+1;
   if (job_rejected) rejected_count=rejected_count+1;
   if (job_error) err_count=err_count+1;
 end
 task automatic submit(input bit slot);
 begin
   @(negedge clk); job_slot=slot;job_valid=1;
   do @(posedge clk); while (!job_ready);
   @(negedge clk); job_valid=0;
 end endtask
 task automatic send_word(input [31:0] word_data,input bit last_flag);
 begin
   @(negedge clk); s_data=word_data;s_last=last_flag;s_valid=1;
   do @(posedge clk); while (!s_ready);
   @(negedge clk); s_valid=0;
 end endtask
 initial begin
    expected[0]=32'he4e7f110; expected[1]=32'h15593bd1;
    expected[2]=32'h1fdd0f50; expected[3]=32'hc47120a3;
    expected[4]=32'hc7f4d1c7; expected[5]=32'h0368c033;
    expected[6]=32'h9aaa2204; expected[7]=32'h4e6cd4c3;
    expected[8]=32'h466482d2; expected[9]=32'h09aa9f07;
    expected[10]=32'h05d7c214; expected[11]=32'ha2028bd9;
    expected[12]=32'hd19c12b5; expected[13]=32'hb94e16de;
    expected[14]=32'he883d0cb; expected[15]=32'h4e3c50a2;
    repeat(3) @(negedge clk);rst_n=1;
    // RFC 8439 section 2.3.2 test vector, byte-oriented key and nonce.
    @(negedge clk);
    for(j=0;j<32;j=j+1) provision_key[8*j +: 8]=j;
    provision_nonce_seed=96'h000000004a00000009000000; // memory bytes: 00 00 00 09 00 00 00 4a 00 00 00 00
    provision_valid=1;
    @(negedge clk);provision_valid=0;
    submit(1'b1); // unprovisioned slot
    wait(rejected_count==1);
    submit(1'b0);
    wait(job_accepted);
    if(job_nonce !== 96'h000000004a00000009000000) $fatal(1,"wrong nonce %h",job_nonce);
    rx=0;check_vector=1;
    @(posedge clk); stall_enable=1;
    for(j=0;j<16;j=j+1)
        send_word(32'h0,j==15);
    wait(done_count==1);
    @(posedge clk); stall_enable=0;
    if(rx!=16) $fatal(1,"CRYPTO_SESSION expected 16 output words got %0d",rx);
    check_vector=0;
    repeat(5) @(negedge clk);
    submit(1'b0);
    wait(job_accepted);
    if(job_nonce !== 96'h000000004a00000009000001) $fatal(1,"nonce was reused %h",job_nonce);
    m_ready=1;
    send_word(32'h12345678,1'b1);
    wait(done_count==2);
    repeat(4) @(negedge clk);
    $display("PASS: CRYPTO_SESSION RFC8439 ChaCha20, vault slots, nonce increment, stalls, TLAST");
    $finish;
 end
 initial begin #500000;$fatal(1,"CRYPTO_SESSION timeout busy=%b rx=%0d done=%0d rej=%0d err=%0d",busy,rx,done_count,rejected_count,err_count);end
endmodule
