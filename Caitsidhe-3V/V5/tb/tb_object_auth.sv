`timescale 1ns/1ps
module tb_object_auth;
  import caitsithe_pkg::*;
  reg clk=0;
  always #5 clk=~clk;
  reg rst_n=0, req_valid=0, rsp_ready=0, payload_ok=1;
  reg [1023:0] raw;
  reg [255:0] key;
  object_entry_t entry;
  wire req_ready,rsp_valid,rsp_ok;
  wire [3:0] rsp_error;
  object_header_t rsp_header;
  sof_authenticator dut(
    .clk(clk),.rst_n(rst_n),.req_valid(req_valid),.req_ready(req_ready),
    .req_entry(entry),.req_raw_header(raw),
    .req_payload_digest_ok(payload_ok),.trusted_mac_key(key),
    .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_ok(rsp_ok),
    .rsp_error(rsp_error),.rsp_header(rsp_header));
  task automatic check(input bit expect_ok,input [3:0] expect_error);
    begin
      @(negedge clk); req_valid=1;
      @(posedge clk); if (!req_ready) $fatal(1,"request not ready");
      @(negedge clk);req_valid=0;
      wait(rsp_valid);
      if (rsp_ok!==expect_ok || rsp_error!==expect_error)
        $fatal(1,"verification: got ok=%b error=%d expected ok=%b err=%d",rsp_ok,rsp_error,expect_ok,expect_error);
      if (!expect_ok && rsp_header!=='0) $fatal(1,"rejected header leaked");
      if (expect_ok && rsp_header.object_id!==64'h1024) $fatal(1,"wrong decoded id");
      // Hold response across backpressure.
      repeat(2) begin
        @(posedge clk);
        if (!rsp_valid) $fatal(1,"response lost under stall");
      end
      @(negedge clk);rsp_ready=1;
      @(posedge clk);
      @(negedge clk);rsp_ready=0;
      if(rsp_valid) $fatal(1,"response did not retire");
    end
  endtask
  initial begin
    key=256'h1f1e1d1c1b1a191817161514131211100f0e0d0c0b0a09080706050403020100;
    raw=1024'he4d3c8a4c4e1453c446181fc7b84e99c0abacce77e01c3cc88c8caf90cdfa510ab3506431ecf0e19027cc4961c350d7957bfd4b6d5109218bac374b351cc569c00000000000000000000000200000001000000010000000300000000000000010000000000000008000000000000000700000000000010240080000131464f53;
    entry='0; entry.valid=1; entry.state=OBJ_SEALED;
    entry.object_id=64'h1024;entry.object_version=7;
    entry.header_addr=32'h1000;entry.payload_addr=32'h1080;
    entry.payload_bytes=8;entry.policy_id=3;
    repeat(3) @(negedge clk);rst_n=1;
    check(1,0);
    raw[40*8] = ~raw[40*8]; check(0,2); // authenticated policy alteration
    raw[40*8] = ~raw[40*8];
    entry.object_version=8;check(0,3); // trusted index mismatch
    entry.object_version=7;
    payload_ok=0;check(0,4); // digest verification not approved
    payload_ok=1;
    raw[0]=0;check(0,1); // invalid magic
    $display("PASS: OBJECT_AUTH HMAC-SHA256 SOF header + trusted index + payload gate");
    $finish;
  end
  initial begin #100000; $fatal(1,"OBJECT_AUTH timeout"); end
endmodule
