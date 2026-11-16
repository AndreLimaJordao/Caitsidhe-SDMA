`timescale 1ns/1ps
module tb_sdma;
`include "sdma_ports.svh"
always #5 clk = ~clk;
integer cycles = 0;
always @(posedge clk) begin
  cycles <= cycles + 1;
  if (cycles > 100000) $fatal(1, "SDMA watchdog");
end

reg [31:0] memory [0:32767];
integer reads = 0, writes = 0;
reg have_aw = 0, have_w = 0;
reg [31:0] saved_aw, saved_w;
reg fail_read = 0, fail_write = 0;
integer lane;
// Deliberately different AW/W stalls and read stalls.
always @(negedge clk) begin
  io_mem_ar_ready = !io_mem_r_valid && cycles % 3 != 0;
  io_mem_aw_ready = !have_aw && !io_mem_b_valid && cycles % 4 == 0;
  io_mem_w_ready  = !have_w && !io_mem_b_valid && cycles % 5 == 0;
end
always @(posedge clk) begin
  if (reset) begin
    have_aw <= 0; have_w <= 0; io_mem_r_valid <= 0; io_mem_b_valid <= 0;
  end else begin
    if (io_mem_ar_valid && io_mem_ar_ready) begin
      if (io_mem_ar_payload_len != 0 || io_mem_ar_payload_size != 2 ||
          io_mem_ar_payload_addr < 'h40000000 || io_mem_ar_payload_addr >= 'h40020000)
        $fatal(1, "invalid MM2S access");
      reads <= reads + 1;
      io_mem_r_valid <= 1;
      io_mem_r_payload_data <= memory[(io_mem_ar_payload_addr-'h40000000)>>2];
      io_mem_r_payload_last <= 1; io_mem_r_payload_id <= 0;
      io_mem_r_payload_resp <= fail_read ? 2 : 0;
    end
    if (io_mem_r_valid && io_mem_r_ready) io_mem_r_valid <= 0;
    if (io_mem_aw_valid && io_mem_aw_ready) begin
      if (io_mem_aw_payload_len != 0 || io_mem_aw_payload_size != 2 ||
          io_mem_aw_payload_addr < 'h40000000 || io_mem_aw_payload_addr >= 'h40020000)
        $fatal(1, "invalid S2MM access");
      saved_aw <= io_mem_aw_payload_addr; have_aw <= 1;
    end
    if (io_mem_w_valid && io_mem_w_ready) begin
      if (!io_mem_w_payload_last || io_mem_w_payload_strb != 15) $fatal(1, "bad S2MM framing");
      saved_w <= io_mem_w_payload_data; have_w <= 1;
    end
    if (have_aw && have_w && !io_mem_b_valid) begin
      if (!fail_write) memory[(saved_aw-'h40000000)>>2] <= saved_w;
      writes <= writes + 1; have_aw <= 0; have_w <= 0;
      io_mem_b_valid <= 1; io_mem_b_payload_resp <= fail_write ? 2 : 0; io_mem_b_payload_id <= 0;
    end
    if (io_mem_b_valid && io_mem_b_ready) io_mem_b_valid <= 0;
  end
end

// Assert that each outgoing channel remains stable while stalled.
reg ar_stall = 0, aw_stall = 0, w_stall = 0;
reg [31:0] prev_ar, prev_aw, prev_w;
always @(posedge clk) if (!reset) begin
  if (ar_stall && (!io_mem_ar_valid || io_mem_ar_payload_addr !== prev_ar)) $fatal(1,"AR changed under stall");
  if (aw_stall && (!io_mem_aw_valid || io_mem_aw_payload_addr !== prev_aw)) $fatal(1,"AW changed under stall");
  if (w_stall && (!io_mem_w_valid || io_mem_w_payload_data !== prev_w)) $fatal(1,"W changed under stall");
  ar_stall <= io_mem_ar_valid && !io_mem_ar_ready; prev_ar <= io_mem_ar_payload_addr;
  aw_stall <= io_mem_aw_valid && !io_mem_aw_ready; prev_aw <= io_mem_aw_payload_addr;
  w_stall <= io_mem_w_valid && !io_mem_w_ready; prev_w <= io_mem_w_payload_data;
end

task axil_aw(input [7:0] address);
  begin
    @(negedge clk); io_ctrl_aw_payload_addr = address; io_ctrl_aw_valid = 1;
    @(posedge clk); while (!io_ctrl_aw_ready) @(posedge clk);
    @(negedge clk); io_ctrl_aw_valid = 0;
  end
endtask
task axil_w(input [31:0] value, input [3:0] strobes);
  begin
    @(negedge clk); io_ctrl_w_payload_data = value; io_ctrl_w_payload_strb = strobes; io_ctrl_w_valid = 1;
    @(posedge clk); while (!io_ctrl_w_ready) @(posedge clk);
    @(negedge clk); io_ctrl_w_valid = 0;
  end
endtask
task write_reg(input [7:0] address, input [31:0] value, input [3:0] strobes, input integer order, input [1:0] expected);
  reg [1:0] saved_resp;
  begin
    // AW first, W first, or simultaneous. Exercise independent AXI-Lite channels.
    if (order == 0) begin axil_aw(address); repeat(2) @(negedge clk); axil_w(value,strobes); end
    else if (order == 1) begin axil_w(value,strobes); repeat(2) @(negedge clk); axil_aw(address); end
    else fork axil_aw(address); axil_w(value,strobes); join
    @(posedge clk); while (!io_ctrl_b_valid) @(posedge clk);
    saved_resp = io_ctrl_b_payload_resp;
    repeat(3) begin @(posedge clk); if (!io_ctrl_b_valid || io_ctrl_b_payload_resp !== saved_resp) $fatal(1,"B unstable"); end
    if (saved_resp !== expected) $fatal(1,"AXIL write %h resp %h expected %h",address,saved_resp,expected);
    @(negedge clk); io_ctrl_b_ready = 1;
    @(posedge clk); @(negedge clk); io_ctrl_b_ready = 0;
  end
endtask
task read_reg(input [7:0] address, output [31:0] value, input [1:0] expected);
  begin
    @(negedge clk); io_ctrl_ar_payload_addr = address; io_ctrl_ar_valid = 1;
    @(posedge clk); while (!io_ctrl_ar_ready) @(posedge clk);
    @(negedge clk); io_ctrl_ar_valid = 0;
    @(posedge clk); while (!io_ctrl_r_valid) @(posedge clk);
    value = io_ctrl_r_payload_data;
    repeat(3) begin @(posedge clk); if (!io_ctrl_r_valid || io_ctrl_r_payload_data !== value) $fatal(1,"R unstable"); end
    if (io_ctrl_r_payload_resp !== expected) $fatal(1,"AXIL read resp");
    @(negedge clk); io_ctrl_r_ready = 1;
    @(posedge clk); @(negedge clk); io_ctrl_r_ready = 0;
  end
endtask
task prepare_job(input [31:0] a,b,d,n,op);
  begin
    write_reg('h10,a,15,0,0); write_reg('h14,b,15,1,0);
    write_reg('h18,d,15,2,0); write_reg('h1c,n,15,0,0); write_reg('h20,op,15,1,0);
  end
endtask
task wait_job(input [7:0] expected);
  reg [31:0] status;
  begin
    wait(io_irq); read_reg('h04,status,0);
    if (status[15:8] !== expected || status[0] || !status[1])
      $fatal(1,"job status %h expected error %d",status,expected);
  end
endtask
integer count_before, read_before, i, tests = 0;
reg [31:0] value;
task job(input [31:0] a,b,d,n,op, input [7:0] expected);
  integer old_reads, old_writes;
  begin
    old_reads=reads; old_writes=writes;
    prepare_job(a,b,d,n,op); write_reg(0,1,1,2,0); wait_job(expected);
    if (expected > 0 && expected < 7 && (reads != old_reads || writes != old_writes))
      $fatal(1,"rejected command issued memory transactions");
    write_reg(0,2,1,0,0); tests=tests+1;
  end
endtask

initial begin
`include "sdma_init.svh"
  reset = 1;
  for (i=0; i<32768; i=i+1) memory[i] = 32'hbad0bad0;
  for (i=0; i<64; i=i+1) begin
    memory[i] = 'h12340000+i;
    memory['h4000+i] = 'hdead0000+i;
    memory['h4040+i] = 'hca110000+i;
  end
  repeat(5) @(negedge clk); reset=0;

  read_reg('h08,value,0); if(value != 'h10000) $fatal(1,"version");
  write_reg('h10,'haabbccdd,15,1,0); write_reg('h10,'h00110022,5,0,0);
  read_reg('h10,value,0); if(value !== 'haa11cc22) $fatal(1,"WSTRB masking %h",value);
  write_reg('h28,0,15,0,2); read_reg('h28,value,2);
  write_reg('h11,0,15,1,2); read_reg('h05,value,2);
  job('h10003,0,'h10006,4,0,4); // initially unpublished object

  job('h10000,0,'h10003,256,0,0); // public -> public, last beat at capacity
  for(i=0;i<64;i=i+1) if(memory['h40+i] !== memory[i]) $fatal(1,"COPY payload");
  job('h10000,0,'h10006,16,0,0); // public in private RAM
  job('h10001,0,'h10004,32,0,0); // private -> private
  for(i=0;i<8;i=i+1) if(memory['h4080+i] !== memory['h4000+i]) $fatal(1,"private COPY");
  job('h10001,'h10000,'h10004,32,1,0); // PRIVATE join PUBLIC
  for(i=0;i<8;i=i+1) if(memory['h4080+i] !== (memory['h4000+i]^memory[i])) $fatal(1,"XOR payload");
  job('h10002,'h10000,'h10005,16,1,0); // ISOLATED join PUBLIC
  for(i=0;i<4;i=i+1) if(memory['h40c0+i] !== (memory['h4040+i]^memory[i])) $fatal(1,"isolated XOR");
  job('h10001,0,'h10003,16,0,6); // private -> public denied
  job('h10002,0,'h10004,16,0,6); // isolated -> private denied
  job('h10001,0,'h10006,16,0,6); // private -> public-label object in private RAM denied
  job('h10000,'h10002,'h10003,16,1,6); // label join must consider B
  job('h10007,0,'h10003,16,0,1); // index outside table
  job('h20000,0,'h10003,16,0,1); // forged generation
  job('h10000,'h10007,'h10003,16,1,1);
  job('h10000,0,'h10007,16,0,1);
  job('h10000,0,'h10003,0,0,3);
  job('h10000,0,'h10003,3,0,3);
  job('h10000,0,'h10003,260,0,3);
  job('h10000,0,'h10003,'hfffffffc,0,3);
  job('h10000,0,'h10000,16,0,5); // in-place disallowed
  job('h10000,0,'h10003,16,9,2);

  // Accepted command is immutable; busy and unacknowledged completion reject START.
  write_reg('h24,'h11223344,15,2,0);
  prepare_job('h10000,0,'h10003,256,0); write_reg(0,1,1,2,0);
  write_reg(0,1,1,2,2); write_reg('h10,'h10001,15,1,0);
  write_reg('h18,'h10004,15,1,0); write_reg('h24,'h99999999,15,2,0);
  wait_job(0); read_reg('h0c,value,0); if(value !== 'h11223344) $fatal(1,"cookie not captured");
  for(i=0;i<64;i=i+1) if(memory['h40+i] !== memory[i]) $fatal(1,"job not immutable");
  write_reg(0,1,1,2,2); write_reg(0,2,1,0,0); tests=tests+1;

  fail_read=1; job('h10001,0,'h10004,16,0,7); fail_read=0;
  job('h10004,0,'h10005,16,0,4); // failed output invalid
  job('h10001,0,'h10004,8,0,0); // retry publishes only eight bytes
  job('h10004,0,'h10005,16,0,3); // stale tail not readable
  job('h10004,0,'h10005,8,0,0);
  fail_write=1; job('h10000,0,'h10003,16,0,8); fail_write=0;
  job('h10003,0,'h10006,16,0,4);
  job('h10000,0,'h10003,16,0,0); // recovery after bus errors
  $display("PASS: SDMA %0d jobs; COPY/XOR, taints, bounds, AXIL channel orders/stalls, immutable jobs, bus errors",tests);
  $finish;
end
endmodule
