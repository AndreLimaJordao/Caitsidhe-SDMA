`timescale 1ns/1ps
module tb_caitsithe_soc #(
 parameter integer SCENARIO=0,
 parameter FIRMWARE_FILE="firmware/open_riscv/images/export.mem"
);
 import caitsithe_pkg::*;
 reg clk=0; always #5 clk=~clk;
 reg rst_n=0,provision_valid=0;
 wire cmd_valid,cmd_ready;
 wire [63:0] cmd_object_id;
 wire [31:0] cmd_operation,cmd_dst_addr;
 reg [0:0] provision_slot=0;
 object_entry_t provision_entry;
 wire provision_ready,crypto_provision_ready;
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
 reg trusted_tag_init_valid=0;
 reg [6:0] trusted_tag_init_index=0;
 reg [1:0] trusted_tag_init_value=LABEL_CONFIDENTIAL;
 wire trusted_tag_init_ready;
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
 reg cpu_rst_n=0;
 wire cpu_trap,bus_fault,sim_done,sim_pass;
 wire [31:0] sim_stage,sim_status,sim_length,sim_rc;
 integer command_count=0,instruction_fetches=0;
 reg lock_checked=0;
 caitsithe_riscv_platform #(.FIRMWARE_FILE(FIRMWARE_FILE)) platform(
  .clk(clk),.resetn(rst_n),.cpu_run(cpu_rst_n),.cpu_trap(cpu_trap),.bus_fault(bus_fault),
  .cmd_valid(cmd_valid),.cmd_ready(cmd_ready),.cmd_object_id(cmd_object_id),
  .cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
  .job_done(job_done),.job_error(job_error),.job_rejected(job_rejected),
  .result_published(result_published),.result_length(result_length),
  .sim_done(sim_done),.sim_pass(sim_pass),.sim_stage(sim_stage),
  .sim_status(sim_status),.sim_length(sim_length),.sim_rc(sim_rc));
 always @(posedge clk) if(rst_n && cpu_rst_n) begin
  if(cpu_trap)$fatal(1,"PicoRV32 trapped while executing firmware");
  if(platform.mem_valid && platform.mem_ready && platform.mem_instr)
   instruction_fetches<=instruction_fetches+1;
  if(cmd_valid && cmd_ready)begin
   if((command_count==0 && cmd_object_id!==64'hdead) ||
      (command_count==1 && cmd_object_id!==64'h1024) || command_count>1 ||
      cmd_operation!==OP_ENCRYPT_EXPORT || cmd_dst_addr!==32'h3000)
      $fatal(1,"Unexpected CPU command id=%h count=%d",cmd_object_id,command_count);
   command_count<=command_count+1;
  end
 end
 initial begin
  wait(cpu_rst_n);
  if(SCENARIO!=3)begin
   wait(lock_active);
   @(negedge clk);wr_valid=1;wr_addr=32'h1080;wr_bytes=4;#1;
   if(!wr_denied || mem_wr_valid)$fatal(1,"Concurrent private write allowed");
   lock_checked=1;
   @(negedge clk);wr_valid=0;
  end
 end
 initial begin
  wait(cpu_rst_n);
  wait(source_reads>0);
  if(result_published || read_valid)$fatal(1,"Publication before source processing completed");
 end
 caitsithe_top #(.OBJECT_COUNT(1)) dut(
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
  .trusted_tag_init_valid(trusted_tag_init_valid),
  .trusted_tag_init_index(trusted_tag_init_index),
  .trusted_tag_init_value(trusted_tag_init_value),
  .trusted_tag_init_ready(trusted_tag_init_ready),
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
 integer i;
 initial begin
  for(i=0;i<256;i=i+1)memory[i]=0;
  $readmemh("tb/fixtures/export_object.mem",memory,0,139);
  $readmemh("tb/fixtures/export_expected.mem",expected);
  if(SCENARIO==1)memory[128]=memory[128]^8'h01;
  provision_entry='0;provision_entry.valid=1;provision_entry.state=OBJ_SEALED;
  provision_entry.object_id=64'h1024;provision_entry.object_version=7;
  provision_entry.header_addr=32'h1000;provision_entry.payload_addr=32'h1080;
  provision_entry.payload_bytes=8;provision_entry.policy_id=3;
  provision_entry.classification=LABEL_CONFIDENTIAL;
  repeat(4)@(negedge clk);rst_n=1;
  // STAGED_EXPORT staging RAM scrubs all 256 bytes after reset. The integrated top
  // remains busy until this secure initialization finishes; do not provision
  // tags before the trusted ready/valid handshake is available.
  // Payload at 0x1080, 0x1084 maps to word indices 32,33.
  while (trusted_tag_init_ready !== 1'b1) @(negedge clk);
  @(negedge clk);trusted_tag_init_index=7'd32;trusted_tag_init_value=(SCENARIO==2 ? LABEL_PUBLIC : LABEL_CONFIDENTIAL);trusted_tag_init_valid=1;
  #1;
  if(trusted_tag_init_ready !== 1'b1) $fatal(1,"TAGGED_EXPORT tag init unexpectedly deasserted ready");
  @(negedge clk);trusted_tag_init_index=7'd33;
  @(negedge clk);trusted_tag_init_valid=0;
  @(negedge clk);provision_valid=1;
  @(negedge clk);provision_valid=0;
  @(negedge clk);crypto_provision_valid=1;
  crypto_provision_key=256'h1f1e1d1c1b1a191817161514131211100f0e0d0c0b0a09080706050403020100;
  @(negedge clk);crypto_provision_valid=0;
  @(negedge clk);cpu_rst_n=1;
  if(SCENARIO==3)begin
   wait(bus_fault);
   repeat(5)@(negedge clk);
   if(sim_done || sim_pass || command_count!=0 || source_reads!=0 || result_published)
    $fatal(1,"Private address access did not fail closed");
   if(sim_stage!=2 || instruction_fetches<50)
    $fatal(1,"Firmware did not reach the private-read probe");
   $display("PASS SOC: private-memory address receives DECERR and halts the CPU master");
  end else begin
   wait(sim_done);
   repeat(4)@(negedge clk);
   if(bus_fault || cpu_trap || command_count!=2 || instruction_fetches<100 || !lock_checked)
    $fatal(1,"CPU did not execute expected commands/fetches");
   if(SCENARIO==0)begin
    if(!sim_pass || sim_stage!=4 || sim_rc!=0 || sim_status!=1 || sim_length!=8)
     $fatal(1,"Firmware failed stage=%h rc=%h status=%h length=%h",sim_stage,sim_rc,sim_status,sim_length);
    if(done_count!=1 || error_count!=0 || rejected_count!=1 || source_reads!=2)
     $fatal(1,"Incorrect job counts done=%d error=%d rejected=%d source=%d",done_count,error_count,rejected_count,source_reads);
    if(!result_published || result_length!=8 || result_object_id!=64'h1024 ||
       result_addr!=32'h3000 || result_nonce!==crypto_nonce_seed)
     $fatal(1,"Incorrect committed metadata");
    for(i=0;i<8;i=i+1)begin
     read_index=i[7:0];#1;
     if(!read_valid || read_data!==expected[i])$fatal(1,"Ciphertext mismatch byte %d",i);
    end
    for(i=0;i<16;i=i+1)
     if(result_tag[8*i+:8]!==expected[8+i])$fatal(1,"Authentication tag mismatch byte %d",i);
    $display("PASS SOC: PicoRV32 executes C driver over AXI4-Lite; denied ID then authorized export");
    $display("PASS SOC: ciphertext, tag, nonce, RAM startup/strobes and protected publication");
   end else if(SCENARIO==1)begin
    if(sim_pass || sim_rc!=2 || sim_status!=4 || sim_length!=0 || result_published || read_valid ||
       done_count!=0 || error_count!=0 || rejected_count!=2 || source_reads!=0)
     $fatal(1,"Tampered object was not rejected before payload DMA");
    $display("PASS SOC: CPU C driver observes rejection of tampered object before source DMA");
   end else if(SCENARIO==2)begin
    if(sim_pass || sim_rc!=1 || sim_status!=2 || sim_length!=0 || result_published || read_valid ||
       done_count!=0 || error_count!=1 || rejected_count!=1 || source_reads!=1)
     $fatal(1,"Invalid classification: pass=%b rc=%h status=%h len=%h published=%b read=%b done=%d error=%d reject=%d source=%d",sim_pass,sim_rc,sim_status,sim_length,result_published,read_valid,done_count,error_count,rejected_count,source_reads);
    $display("PASS SOC: CPU C driver observes tag-classification failure without public output");
   end else $fatal(1,"Unknown scenario");
  end
  $display("SOC METRICS: instruction_fetches=%0d commands=%0d source_reads=%0d",instruction_fetches,command_count,source_reads);
  $finish;
 end
 initial begin #10000000;
  $fatal(1,"SOC timeout stage=%h rc=%h status=%h done=%b fault=%b trap=%b commands=%d fetches=%d",sim_stage,sim_rc,sim_status,sim_done,bus_fault,cpu_trap,command_count,instruction_fetches);
 end
endmodule
