`timescale 1ns/1ps
module tb_staged_export;
 import caitsithe_pkg::*;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,plan_valid=0,trusted_export_grant=1,abort=0;
 execution_plan_t plan;
 wire plan_ready,provision_ready,aad_ready,payload_ready;
 reg provision_valid=0,provision_slot=0;
 reg [255:0] provision_key=0;
 reg [95:0] provision_nonce_seed=0;
 reg [31:0] authorized_key_policy_id=3,export_base=32'h3000;
 reg [32:0] export_limit=33'h4000;
 reg [15:0] aad_length=12;
 reg aad_valid=0,payload_valid=0;
 reg [7:0] aad_data=0,payload_data=0;
 reg trusted_clear=0;
 reg [7:0] read_index=0;
 wire read_valid,result_published,protocol_error,job_done,job_rejected,job_error,busy;
 wire [7:0] read_data;
 wire [127:0] result_tag;
 wire [95:0] result_nonce;
 wire [31:0] result_addr,result_length;
 wire [63:0] result_object_id;
 staged_export_top dut(.*);
 `include "tb/fixtures/aead_vectors.vh"
 reg [7:0] aad_mem[0:11],pt_mem[0:31],ct_mem[0:31];
 integer dones=0,rejected=0,errors=0;
 always @(posedge clk) if(rst_n) begin
   if(job_done)dones<=dones+1;
   if(job_rejected)rejected<=rejected+1;
   if(job_error)errors<=errors+1;
 end
 task automatic send_aad(input [7:0] b);
 begin
   @(negedge clk);aad_data=b;aad_valid=1;
   do @(posedge clk);while(!aad_ready);
   @(negedge clk);aad_valid=0;
 end endtask
 task automatic send_pt(input [7:0] b);
 begin
   @(negedge clk);payload_data=b;payload_valid=1;
   do @(posedge clk);while(!payload_ready);
   @(negedge clk);payload_valid=0;
 end endtask
 task automatic request;
 begin
   @(negedge clk);while(!plan_ready)@(negedge clk);
   plan_valid=1;
   @(negedge clk);plan_valid=0;
 end endtask
 integer i;
 initial begin
   $readmemh("tb/fixtures/aead_aad.mem",aad_mem);
   $readmemh("tb/fixtures/aead_plaintext.mem",pt_mem);
   $readmemh("tb/fixtures/aead_ciphertext.mem",ct_mem);
   plan='0;plan.object_id=64'h1024;plan.object_version=1;
   plan.src_addr=32'h1080;plan.dst_addr=32'h3000;
   plan.length_bytes=32;plan.operation=OP_ENCRYPT_EXPORT;
   plan.route=ROUTE_ENCRYPT;plan.key_policy_id=3;
   plan.src_label=LABEL_CONFIDENTIAL;plan.dst_label=LABEL_PUBLIC;
   plan.require_auth=1;plan.export_allowed=1;plan.require_commit=1;
   repeat(4)@(negedge clk);rst_n=1;
   @(negedge clk);provision_valid=1;provision_key=KEY;
   provision_nonce_seed=NONCE;
   @(negedge clk);provision_valid=0;
   while(!plan_ready)@(negedge clk);request();
   for(i=0;i<12;i=i+1)send_aad(aad_mem[i]);
   for(i=0;i<32;i=i+1)send_pt(pt_mem[i]);
   if(result_published || read_valid) $fatal(1,"plaintext released before commit");
   wait(result_published);
   repeat(3)@(negedge clk);
   if(dones!=1 || rejected || errors || protocol_error)
     $fatal(1,"export status done=%d rejected=%d err=%d protocol=%b",dones,rejected,errors,protocol_error);
   if(result_tag !== TAG || result_nonce !== NONCE || result_length !== 32 ||
      result_addr !== 32'h3000 || result_object_id !== 64'h1024)
     $fatal(1,"result metadata incorrect tag=%h expected=%h",result_tag,TAG);
   for(i=0;i<32;i=i+1)begin
     read_index=i[7:0];#1;
     if(!read_valid || read_data !== ct_mem[i])
       $fatal(1,"ciphertext byte %0d got %02h expected %02h",i,read_data,ct_mem[i]);
   end
   read_index=8'd32;#1;
   if(read_valid || read_data !== 0) $fatal(1,"out-of-range public read");
   @(negedge clk);trusted_clear=1;
   #1;if(read_valid || result_published) $fatal(1,"clear must revoke immediately");
   @(negedge clk);trusted_clear=0;
   // Fresh request with bogus authority should be denied without publication.
   while(!plan_ready)@(negedge clk);
   trusted_export_grant=0;
   request();
   repeat(4)@(negedge clk);
   if(rejected!=1 || result_published) $fatal(1,"denial failed");
   $display("PASS: STAGED_EXPORT POLICY_EXPORT AEAD -> protected RAM -> commit-only public read");
   $finish;
 end
 initial begin #1000000;$fatal(1,"STAGED_EXPORT timeout stage=%d engine=%d",dut.staging.state,dut.engine.state);end
endmodule
