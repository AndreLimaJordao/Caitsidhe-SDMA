`timescale 1ns/1ps
module tb_guarded_export;
 import caitsithe_pkg::*;
 reg clk=0; always #5 clk=~clk;
 reg rst_n=0, cmd_valid=0,provision_valid=0;
 reg [63:0] cmd_object_id=64'h1024;
 reg [31:0] cmd_operation=OP_ENCRYPT_EXPORT,cmd_dst_addr=32'h3000;
 reg [0:0] provision_slot=0;
 object_entry_t provision_entry;
 wire cmd_ready,provision_ready,crypto_provision_ready;
 reg crypto_provision_valid=0,crypto_provision_slot=0;
 reg [255:0] crypto_provision_key=0;
 reg [95:0] crypto_nonce_seed=96'h5b5a59585756555453525150;
 wire [255:0] trusted_mac_key=256'h1f1e1d1c1b1a191817161514131211100f0e0d0c0b0a09080706050403020100;
 wire verify_arvalid,verify_rready,source_arvalid,source_rready;
 wire [31:0] verify_araddr,source_araddr;
 wire [7:0] source_arlen;
 wire [2:0] source_arsize;
 wire [1:0] source_arburst;
 reg verify_rvalid=0,source_rvalid=0;
 reg [31:0] verify_rdata=0,source_rdata=0;
 reg [1:0] verify_rresp=0,source_rresp=0;
 reg source_rlast=0,inject_source_error=0;
 reg [1:0] source_tag=LABEL_CONFIDENTIAL;
 reg source_tag_valid=1;
 reg wr_valid=0; reg [31:0] wr_addr=0,wr_bytes=0;
 wire wr_ready,wr_denied,mem_wr_valid;
 reg trusted_clear=0;reg [7:0] read_index=0;
 wire read_valid,result_published,lock_active,busy,job_done,job_error,job_rejected;
 wire [7:0] read_data;
 wire [127:0] result_tag;
 wire [95:0] result_nonce;
 wire [31:0] result_addr,result_length;
 wire [63:0] result_object_id;
 wire [2:0] reject_reason;
 reg [7:0] memory[0:255];
 reg [7:0] expected[0:23];
 integer done_count=0,error_count=0,rejected_count=0,source_reads=0;
 caitsithe_export_core #(.OBJECT_COUNT(1),.ENFORCE_SOURCE_TAGS(1)) dut(
  .clk(clk),.rst_n(rst_n),.cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
  .cmd_object_id(cmd_object_id),.cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
  .provision_valid(provision_valid),.provision_ready(provision_ready),
  .provision_slot(provision_slot),.provision_entry(provision_entry),
  .trusted_mac_key(trusted_mac_key),
  .authority_operations(32'h2),.authority_routes(32'h2),
  .authority_key_policy_id(32'd3),.authority_destination_ok(1'b1),
  .authority_declassify_ok(1'b1),
  .verify_arvalid(verify_arvalid),.verify_arready(1'b1),.verify_araddr(verify_araddr),
  .verify_rvalid(verify_rvalid),.verify_rready(verify_rready),
  .verify_rdata(verify_rdata),.verify_rresp(verify_rresp),
  .source_arvalid(source_arvalid),.source_arready(1'b1),.source_araddr(source_araddr),
  .source_arlen(source_arlen),.source_arsize(source_arsize),.source_arburst(source_arburst),
  .source_rvalid(source_rvalid),.source_rready(source_rready),
  .source_rdata(source_rdata),.source_rresp(source_rresp),.source_rlast(source_rlast),
  .source_tag_valid(source_tag_valid),.source_tag(source_tag),
  .writer_quiescent(1'b1),.wr_valid(wr_valid),.wr_ready(wr_ready),
  .wr_addr(wr_addr),.wr_bytes(wr_bytes),.wr_denied(wr_denied),
  .mem_wr_valid(mem_wr_valid),.mem_wr_ready(1'b1),
  .crypto_provision_valid(crypto_provision_valid),
  .crypto_provision_slot(crypto_provision_slot),
  .crypto_provision_key(crypto_provision_key),
  .crypto_nonce_seed(crypto_nonce_seed),
  .crypto_provision_ready(crypto_provision_ready),
  .trusted_clear(trusted_clear),.read_index(read_index),
  .read_valid(read_valid),.read_data(read_data),
  .result_published(result_published),.result_tag(result_tag),
  .result_nonce(result_nonce),.result_addr(result_addr),
  .result_length(result_length),.result_object_id(result_object_id),
  .lock_active(lock_active),.busy(busy),
  .job_done(job_done),.job_error(job_error),.job_rejected(job_rejected),
  .reject_reason(reject_reason)
 );
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin
   verify_rvalid<=0;source_rvalid<=0;source_rlast<=0;source_reads<=0;
  end else begin
   if(verify_rvalid && verify_rready) verify_rvalid<=0;
   if(verify_arvalid) begin
    if(verify_rvalid) $fatal(1,"overlapping header reads");
    if(verify_araddr<32'h1000 || verify_araddr>32'h10fc) $fatal(1,"header address outside object");
    verify_rdata<={memory[verify_araddr-32'h1000+3],memory[verify_araddr-32'h1000+2],
                  memory[verify_araddr-32'h1000+1],memory[verify_araddr-32'h1000]};
    verify_rresp<=0;verify_rvalid<=1;
   end
   if(source_rvalid && source_rready) source_rvalid<=0;
   if(source_arvalid) begin
    if(source_rvalid || source_arlen!=0 || source_arsize!=2 || source_arburst!=1)
      $fatal(1,"source protocol violation");
    if(source_araddr<32'h1080 || source_araddr>32'h1084) $fatal(1,"source read outside payload");
    source_rdata<={memory[source_araddr-32'h1000+3],memory[source_araddr-32'h1000+2],
                  memory[source_araddr-32'h1000+1],memory[source_araddr-32'h1000]};
    source_rresp<=inject_source_error ? 2'b10 : 2'b00;
    source_rlast<=1;source_rvalid<=1;source_reads<=source_reads+1;
    inject_source_error<=0;
   end
  end
 end
 always @(negedge clk) if(rst_n) begin
  if(job_done)done_count=done_count+1;
  if(job_error)error_count=error_count+1;
  if(job_rejected)rejected_count=rejected_count+1;
 end
 task automatic send_command;
 begin
  @(negedge clk);while(!cmd_ready)@(negedge clk);
  cmd_valid=1;
  @(negedge clk);cmd_valid=0;
 end endtask
 integer i;
 initial begin
  for(i=0;i<256;i=i+1)memory[i]=0;
  $readmemh("tb/fixtures/export_object.mem",memory,0,139);
  $readmemh("tb/fixtures/export_expected.mem",expected);
  provision_entry='0;provision_entry.valid=1;provision_entry.state=OBJ_SEALED;
  provision_entry.object_id=64'h1024;provision_entry.object_version=7;
  provision_entry.header_addr=32'h1000;provision_entry.payload_addr=32'h1080;
  provision_entry.payload_bytes=8;provision_entry.policy_id=3;
  provision_entry.classification=LABEL_CONFIDENTIAL;
  repeat(4)@(negedge clk);rst_n=1;
  @(negedge clk);provision_valid=1;
  @(negedge clk);provision_valid=0;
  @(negedge clk);crypto_provision_valid=1;
  crypto_provision_key=256'h1f1e1d1c1b1a191817161514131211100f0e0d0c0b0a09080706050403020100;
  @(negedge clk);crypto_provision_valid=0;
  send_command();
  wait(lock_active);
  @(negedge clk);wr_valid=1;wr_addr=32'h1080;wr_bytes=4;#1;
  if(!wr_denied || mem_wr_valid) $fatal(1,"OBJECT_EXPORT concurrent plaintext write allowed");
  @(negedge clk);wr_valid=0;
  wait(source_reads>0);
  if(result_published || read_valid) $fatal(1,"OBJECT_EXPORT public visibility before commit");
  wait(result_published);
  repeat(4)@(negedge clk);
  if(done_count!=1 || error_count!=0 || rejected_count!=0)
    $fatal(1,"OBJECT_EXPORT failed: done=%d error=%d reject=%d",done_count,error_count,rejected_count);
  if(result_length!=8 || result_object_id!=64'h1024 || result_addr!=32'h3000)
    $fatal(1,"OBJECT_EXPORT publication metadata");
  for(i=0;i<8;i=i+1) begin
   read_index=i[7:0];#1;
   if(!read_valid || read_data!==expected[i]) $fatal(1,"OBJECT_EXPORT ciphertext mismatch i=%d got=%h want=%h",i,read_data,expected[i]);
  end
  for(i=0;i<16;i=i+1)
    if(result_tag[8*i+:8]!==expected[8+i]) $fatal(1,"OBJECT_EXPORT authentication tag mismatch byte %d",i);
  wait(!lock_active);
  // Clear committed staging before trying another command.
  @(negedge clk);trusted_clear=1;
  @(negedge clk);trusted_clear=0;
  while(result_published || busy) @(negedge clk);
  // GUARDED_EXPORT: a stale/invalid tag in protected source metadata must abort BEFORE
  // the AXI payload reader emits bytes, regardless of successful SHA/HMAC.
  source_tag=LABEL_PUBLIC;
  send_command();
  wait(error_count==1);
  if(result_published || read_valid) $fatal(1,"GUARDED_EXPORT untrusted tag became public");
  wait(!busy);
  if(source_reads!=3) $fatal(1,"GUARDED_EXPORT tag gate did not reject first source word");
  $display("PASS: GUARDED_EXPORT taint mismatch aborts authenticated export before AEAD release");
  source_tag=LABEL_CONFIDENTIAL;
  // A request for a non-authorized route must never read plaintext.
  cmd_operation=OP_INTERNAL_COPY;
  send_command();
  wait(rejected_count==1);
  if(source_reads!=3 || result_published) $fatal(1,"OBJECT_EXPORT route denial leaked payload");
  while(!cmd_ready) @(negedge clk);
  // Payload tampering must fail the full OBJECT_VERIFICATION/OBJECT_AUTH verification before the AXI source reader.
  memory[128]=memory[128]^8'h01;
  cmd_operation=OP_ENCRYPT_EXPORT;
  send_command();
  wait(rejected_count==2);
  if(source_reads!=3 || result_published) $fatal(1,"OBJECT_EXPORT tampered source reached AEAD");
  $display("PASS: GUARDED_EXPORT guarded top object ID -> lock+SOF auth -> AXI payload -> AEAD -> protected commit");
  $display("PASS: GUARDED_EXPORT guarded top forbidden route and modified payload denied before source DMA");
  $finish;
 end
 initial begin #2000000;
  $fatal(1,"GUARDED_EXPORT timeout state=%d owner=%d exporter=%d reader=%d source_reads=%d done=%d err=%d reject=%d",dut.implementation.state,dut.implementation.owner.state,dut.implementation.exporter.engine.state,dut.implementation.reader.state,source_reads,done_count,error_count,rejected_count);
 end
endmodule
