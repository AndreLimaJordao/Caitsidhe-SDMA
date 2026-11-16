`timescale 1ns/1ps
module tb_stream_dispatch;
  import caitsithe_pkg::*;
  logic clk=0; always #5 clk=~clk;
  logic rst_n=0,plan_valid=0,plan_ready,abort=0;
  execution_plan_t plan;
  logic busy,job_done,job_error;
  logic [15:0] completed_job_id;
  logic s_valid=0,s_ready,s_last=0;
  logic [31:0] s_data=0;
  logic [3:0] s_keep=0;
  logic [1:0] s_user=0;
  logic m_valid,m_ready=0,m_last;
  logic [31:0] m_data;
  logic [3:0] m_keep;
  logic [1:0] m_user;
  integer outputs=0,errors=0,completions=0;
  execution_dispatch dut(.*);
  always @(posedge clk) if (rst_n) begin
    if (job_error) errors=errors+1;
    if (job_done) completions=completions+1;
  end
  task automatic offer_plan(input logic [15:0] id, input route_t route_sel, input logic [31:0] op);
    begin
      @(negedge clk);
      while (!plan_ready) @(negedge clk);
      plan='0;
      plan.job_id=id;
      plan.object_id=64'h1024;
      plan.operation=op;
      plan.route=route_sel;
      plan.length_bytes=8;
      plan.src_label=LABEL_CONFIDENTIAL;
      plan.dst_label=route_sel==ROUTE_ENCRYPT ? LABEL_PUBLIC : LABEL_CONFIDENTIAL;
      plan.require_auth=route_sel==ROUTE_ENCRYPT;
      plan.export_allowed=route_sel==ROUTE_ENCRYPT;
      plan_valid=1;
      @(negedge clk); plan_valid=0;
      while (!busy) @(negedge clk);
      // Wait until router receives route configuration.
      repeat (2) @(negedge clk);
    end
  endtask
  task automatic beat(input logic [31:0] data, input logic last,
                      input logic [31:0] expected, input logic stall);
    integer n;
    begin
      @(negedge clk);
      s_valid=1; s_data=data; s_keep=4'hF; s_last=last;
      s_user=LABEL_CONFIDENTIAL;
      m_ready=0;
      if (stall) begin
        repeat (3) begin
          @(negedge clk);
          if (!m_valid || m_data !== expected || m_last !== last ||
              m_keep !== 4'hF || m_user !== LABEL_CONFIDENTIAL || s_ready)
            $fatal(1,"STREAM_DISPATCH changed stalled beat or metadata");
        end
      end
      m_ready=1;
      // Accept on posedge after driving on negedge.
      @(posedge clk);
      if (!s_ready || !m_valid || m_data !== expected || m_last !== last ||
          m_keep !== 4'hF || m_user !== LABEL_CONFIDENTIAL)
        $fatal(1,"STREAM_DISPATCH unexpected transfer: got=%h expected=%h", m_data,expected);
      @(negedge clk);
      s_valid=0; m_ready=0;
      outputs=outputs+1;
    end
  endtask
  initial begin
    plan='0;
    repeat(3) @(negedge clk); rst_n=1;
    offer_plan(16'd11,ROUTE_BYPASS,OP_INTERNAL_COPY);
    beat(32'h1234_5678,0,32'h1234_5678,1);
    beat(32'hCAFE_BABE,1,32'hCAFE_BABE,0);
    if (!job_done || completed_job_id != 16'd11) $fatal(1,"STREAM_DISPATCH bypass completion missing");
    offer_plan(16'd12,ROUTE_ENCRYPT,OP_ENCRYPT_EXPORT);
    beat(32'h1234_5678,0,32'hB791_0C22,1);
    beat(32'hCAFE_BABE,1,32'h6F5B_E0E4,1);
    if (!job_done || completed_job_id != 16'd12) $fatal(1,"STREAM_DISPATCH transform completion missing");
    // Unsupported plan: no stream or route must be activated.
    @(negedge clk);
    plan='0; plan.job_id=13; plan.route=ROUTE_ORACLE; plan.operation=OP_ORACLE_COMPARE;
    plan.length_bytes=8; plan.src_label=LABEL_CONFIDENTIAL;
    plan_valid=1;
    @(negedge clk); plan_valid=0;
    if (busy || !job_error || completed_job_id!=13) $fatal(1,"unsupported plan not rejected");
    // Bad TLAST: reject before handing malformed beat to downstream.
    offer_plan(16'd14,ROUTE_BYPASS,OP_INTERNAL_COPY);
    @(negedge clk);
    s_valid=1; s_data=32'h11111111; s_keep=4'hF;
    s_last=1; s_user=LABEL_CONFIDENTIAL; m_ready=1;
    #1;
    if (m_valid || s_ready) $fatal(1,"malformed TLAST escaped");
    @(negedge clk); s_valid=0;
    if (!job_error) $fatal(1,"missing error on malformed TLAST");
    // A rejected packet must not poison the next job/router state.
    offer_plan(16'd15,ROUTE_BYPASS,OP_INTERNAL_COPY);
    beat(32'h11112222,0,32'h11112222,0);
    beat(32'h33334444,1,32'h33334444,1);
    if (!job_done || completed_job_id != 16'd15)
      $fatal(1,"STREAM_DISPATCH did not recover after malformed stream");
    if (outputs != 6) $fatal(1,"incorrect accepted beat count");
    $display("PASS: STREAM_DISPATCH bypass / demo transform / stalls / rejection / malformed length");
    $finish;
  end
  initial begin
    #100000;
    $fatal(1,"STREAM_DISPATCH timeout busy=%b plan_ready=%b s_valid=%b s_ready=%b m_valid=%b",busy,plan_ready,s_valid,s_ready,m_valid);
  end
endmodule
