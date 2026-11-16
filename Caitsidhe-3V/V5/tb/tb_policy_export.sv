`timescale 1ns/1ps
module tb_policy_export;
  import caitsithe_pkg::*;
  reg clk=0; always #5 clk=~clk;
  reg rst_n=0, plan_valid=0, grant=0, abort=0;
  reg provision_valid=0, provision_slot=0;
  reg [255:0] provision_key=0;
  reg [95:0] provision_nonce_seed=0;
  reg [31:0] authorized_key_policy_id=32'd3;
  reg [31:0] export_base=32'h3000;
  reg [32:0] export_limit=33'h4000;
  execution_plan_t plan;
  wire plan_ready, provision_ready, aad_ready, payload_ready;
  reg [15:0] aad_length=12;
  reg aad_valid=0,payload_valid=0,stage_ready=0,publish_ready=0;
  reg [7:0] aad_data=0,payload_data=0;
  wire stage_valid,stage_last,stage_cancel,publish_valid;
  wire [7:0] stage_data;
  wire [127:0] publish_tag;
  wire [95:0] publish_nonce;
  wire [31:0] publish_addr,publish_length;
  wire [63:0] publish_object_id;
  wire job_done,job_rejected,job_error,busy;
  policy_export dut (
    .clk(clk),.rst_n(rst_n),.plan_valid(plan_valid),.plan_ready(plan_ready),
    .plan(plan),.trusted_export_grant(grant),
    .authorized_key_policy_id(authorized_key_policy_id),
    .export_base(export_base),.export_limit(export_limit),.abort(abort),
    .provision_valid(provision_valid),.provision_slot(provision_slot),
    .provision_key(provision_key),.provision_nonce_seed(provision_nonce_seed),
    .provision_ready(provision_ready),.aad_length(aad_length),
    .aad_valid(aad_valid),.aad_ready(aad_ready),.aad_data(aad_data),
    .payload_valid(payload_valid),.payload_ready(payload_ready),.payload_data(payload_data),
    .stage_valid(stage_valid),.stage_ready(stage_ready),.stage_data(stage_data),
    .stage_last(stage_last),.stage_cancel(stage_cancel),
    .publish_valid(publish_valid),.publish_ready(publish_ready),
    .publish_tag(publish_tag),.publish_nonce(publish_nonce),
    .publish_addr(publish_addr),.publish_length(publish_length),
    .publish_object_id(publish_object_id),
    .job_done(job_done),.job_rejected(job_rejected),.job_error(job_error),.busy(busy)
  );
  `include "tb/fixtures/aead_vectors.vh"
  reg [7:0] aad_mem[0:11], pt_mem[0:31], ct_mem[0:31];
  integer rx=0, done_count=0, deny_count=0, error_count=0, cancel_count=0;
  always @(posedge clk) if(rst_n) begin
    if(job_done) done_count<=done_count+1;
    if(job_rejected) deny_count<=deny_count+1;
    if(job_error) error_count<=error_count+1;
    if(stage_cancel) cancel_count<=cancel_count+1;
  end
  task automatic request_plan;
  begin
    @(negedge clk);
    while(!plan_ready) @(negedge clk);
    plan_valid=1;
    @(negedge clk);plan_valid=0;
  end endtask
  task automatic put_aad(input [7:0] b);
  begin
    @(negedge clk);aad_data=b;aad_valid=1;
    do @(posedge clk); while(!aad_ready);
    @(negedge clk);aad_valid=0;
  end endtask
  task automatic put_pt(input [7:0] b);
  begin
    @(negedge clk);payload_data=b;payload_valid=1;
    do @(posedge clk); while(!payload_ready);
    @(negedge clk);payload_valid=0;
  end endtask
  integer i, cycles;
  initial begin
    $readmemh("tb/fixtures/aead_aad.mem",aad_mem);
    $readmemh("tb/fixtures/aead_plaintext.mem",pt_mem);
    $readmemh("tb/fixtures/aead_ciphertext.mem",ct_mem);
    plan='0;
    plan.object_id=64'h1024;plan.object_version=64'd1;
    plan.src_addr=32'h1080;plan.dst_addr=32'h3000;
    plan.length_bytes=32;plan.operation=OP_ENCRYPT_EXPORT;
    plan.route=ROUTE_ENCRYPT;plan.key_policy_id=3;
    plan.src_label=LABEL_CONFIDENTIAL;plan.dst_label=LABEL_PUBLIC;
    plan.require_auth=1;plan.export_allowed=1;plan.require_commit=1;
    repeat(4) @(negedge clk);rst_n=1;
    @(negedge clk);provision_valid=1;provision_key=KEY;
    provision_nonce_seed=NONCE;
    @(negedge clk);provision_valid=0;
    // Reject if authority doesn't grant, no output may be staged/published.
    request_plan();
    repeat(3) @(negedge clk);
    if(deny_count!=1 || stage_valid || publish_valid || busy)
       $fatal(1,"POLICY_EXPORT ungated request did not fail closed");
    grant=1;
    plan.route=ROUTE_BYPASS;
    request_plan();
    repeat(3) @(negedge clk);
    if(deny_count!=2) $fatal(1,"POLICY_EXPORT bypass used for export");
    plan.route=ROUTE_ENCRYPT;
    plan.key_policy_id=32'd99;
    request_plan();
    repeat(3) @(negedge clk);
    if(deny_count!=3) $fatal(1,"POLICY_EXPORT key-policy mismatch accepted");
    plan.key_policy_id=3;
    plan.dst_addr=32'h3ff0; // ciphertext+tag would leave region
    request_plan();
    repeat(3) @(negedge clk);
    if(deny_count!=4) $fatal(1,"POLICY_EXPORT destination overflow accepted");
    plan.dst_addr=32'h3000;
    request_plan();
    for(i=0;i<12;i=i+1) put_aad(aad_mem[i]);
    for(i=0;i<32;i=i+1) put_pt(pt_mem[i]);
    if(publish_valid || stage_valid) $fatal(1,"POLICY_EXPORT leaked pre-auth ciphertext");
    rx=0; cycles=0;
    while(rx<32) begin
      @(negedge clk);stage_ready = ((cycles%4)!=1);
      @(posedge clk);
      cycles=cycles+1;
      if(stage_valid && stage_ready) begin
        if(stage_data !== ct_mem[rx]) $fatal(1,"POLICY_EXPORT ciphertext mismatch index=%0d got=%02x exp=%02x",rx,stage_data,ct_mem[rx]);
        if(stage_last !== (rx==31)) $fatal(1,"POLICY_EXPORT incorrect final beat");
        if(publish_valid) $fatal(1,"POLICY_EXPORT published while still streaming ciphertext");
        rx=rx+1;
      end
    end
    @(negedge clk);stage_ready=0;
    wait(publish_valid);
    repeat(4) begin
      @(posedge clk);
      if(!publish_valid || publish_tag !== TAG || publish_nonce !== NONCE ||
         publish_addr !== 32'h3000 || publish_length !== 32'd32 ||
         publish_object_id !== 64'h1024)
        $fatal(1,"POLICY_EXPORT commit metadata unstable / wrong tag=%h exp=%h",publish_tag,TAG);
    end
    if(done_count!=0) $fatal(1,"POLICY_EXPORT done asserted before publish ack");
    @(negedge clk);publish_ready=1;
    @(negedge clk);publish_ready=0;
    repeat(6) @(negedge clk);
    if(done_count!=1 || error_count!=0 || cancel_count!=0 || busy)
      $fatal(1,"POLICY_EXPORT completion error done=%0d errors=%0d cancel=%0d busy=%b",done_count,error_count,cancel_count,busy);
    $display("PASS: POLICY_EXPORT policy denies bypass/key mismatch/untrusted export");
    $display("PASS: POLICY_EXPORT AEAD encrypt -> protected staging -> authenticated commit");
    $finish;
  end
  initial begin #1000000; $fatal(1,"POLICY_EXPORT timeout state=%d aead=%d rx=%d done=%d denied=%d",dut.state,dut.aead.state,rx,done_count,deny_count); end
endmodule
