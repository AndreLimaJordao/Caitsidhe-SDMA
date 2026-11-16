`timescale 1ns/1ps
module tb_aead;
 reg clk=0; always #5 clk=~clk;
 reg rst_n=0, start=0,abort=0, decrypt=0,s_valid=0,result_ready=0,m_ready=0;
 reg [255:0] key=0; reg [95:0] nonce=0;
 reg [15:0] aad_length=0,payload_length=0;
 reg [127:0] expected_tag=0;
 reg [7:0] s_data=0;
 wire start_ready,s_ready,result_valid,result_ok,m_valid,done,error,busy;
 wire [127:0] result_tag; wire [7:0] m_data;
 aead_buffered #(.MAX_AAD(128),.MAX_PAYLOAD(256)) dut(
 .clk(clk),.rst_n(rst_n),.start(start),.start_ready(start_ready),.abort(abort),
 .decrypt(decrypt),.key(key),.nonce(nonce),.aad_length(aad_length),
 .payload_length(payload_length),.expected_tag(expected_tag),
 .s_valid(s_valid),.s_ready(s_ready),.s_data(s_data),
 .result_valid(result_valid),.result_ready(result_ready),
 .result_ok(result_ok),.result_tag(result_tag),
 .m_valid(m_valid),.m_ready(m_ready),.m_data(m_data),
 .done(done),.error(error),.busy(busy));
 `include "tb/fixtures/aead_vectors.vh"
 reg [7:0] aad [0:11],pt[0:31],ct[0:31];
 integer j,rx;
 task automatic begin_job(input bit is_decrypt,input [127:0] tag_input);
 begin
   @(negedge clk); if(!start_ready) $fatal(1,"AEAD not ready");
   decrypt=is_decrypt; key=KEY;nonce=NONCE;expected_tag=tag_input;
   aad_length=12;payload_length=32;start=1;
   @(negedge clk);start=0;
 end endtask
 task automatic put(input [7:0] b);
 begin
   @(negedge clk);s_data=b;s_valid=1;
   do @(posedge clk); while(!s_ready);
   @(negedge clk);s_valid=0;
 end endtask
 task automatic feed(input bit is_decrypt);
 begin
   for(integer t=0;t<12;t=t+1) put(aad[t]);
   for(integer t=0;t<32;t=t+1) put(is_decrypt?ct[t]:pt[t]);
 end endtask
 task automatic take_result(input bit should_pass);
 begin
   wait(result_valid);
   if(result_ok!==should_pass || result_tag!==TAG)
      $fatal(1,"AEAD auth mismatch ok=%b tag=%h expected=%h",result_ok,result_tag,TAG);
   repeat(3) begin @(posedge clk); if(!result_valid || result_tag!==TAG) $fatal(1,"AEAD result not stable");end
   @(negedge clk);result_ready=1;
   @(negedge clk);result_ready=0;
 end endtask
 task automatic collect(input bit is_decrypt);
 integer cycle_count;
 begin
   rx=0; cycle_count=0;
   while(rx<32) begin
     @(negedge clk);m_ready=(cycle_count%5)!=2;
     @(posedge clk);
     if(m_valid && m_ready) begin
       if(m_data !== (is_decrypt?pt[rx]:ct[rx]))
         $fatal(1,"AEAD payload mismatch rx=%0d got=%02x expected=%02x",rx,m_data,is_decrypt?pt[rx]:ct[rx]);
       rx=rx+1;
     end
     cycle_count=cycle_count+1;
   end
   @(negedge clk);m_ready=0;
   wait(start_ready);
 end endtask
 initial begin
   $readmemh("tb/fixtures/aead_aad.mem",aad);
   $readmemh("tb/fixtures/aead_plaintext.mem",pt);
   $readmemh("tb/fixtures/aead_ciphertext.mem",ct);
   repeat(4) @(negedge clk);rst_n=1;
   begin_job(0,0);feed(0);take_result(1);collect(0);
   $display("PASS: AEAD encrypt RFC8439 construction (independent ChaCha20Poly1305 vector)");
   begin_job(1,TAG);feed(1);take_result(1);collect(1);
   $display("PASS: AEAD decrypt authenticates before plaintext release");
   begin_job(1,TAG ^ 128'd1);feed(1);
   wait(result_valid);
   if(result_ok!==0 || m_valid!==0) $fatal(1,"AEAD released unauthenticated data");
   @(negedge clk);result_ready=1;
   @(negedge clk);result_ready=0;
   repeat(5) @(posedge clk);
   if(m_valid || busy) $fatal(1,"AEAD failed to reject tampered tag");
   $display("PASS: AEAD invalid tag prevents plaintext release");
   $finish;
 end
 initial begin #300000; $fatal(1,"AEAD timeout state=%d mac_idx=%d poly_state=%d",dut.state,dut.mac_idx,dut.poly.state);end
endmodule
