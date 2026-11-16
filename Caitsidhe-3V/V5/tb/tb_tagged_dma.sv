`timescale 1ns/1ps
module tb_tagged_dma;
  import caitsithe_pkg::*;
  logic clk=0; always #5 clk=~clk;
  logic rst_n=0, plan_valid=0, plan_ready, busy, done, error;
  execution_plan_t plan;
  logic [15:0] completed_job_id;
  logic [31:0] transferred_bytes;
  wire [31:0] araddr,awaddr,wdata;
  wire [7:0] arlen,awlen;
  wire [2:0] arsize,awsize;
  wire [1:0] arburst,awburst;
  wire arvalid,rready,awvalid,wvalid,wlast,bready;
  logic arready=0,rvalid=0,rlast=0,awready=0,wready=0,bvalid=0;
  logic [31:0] rdata=0;
  logic [1:0] rresp=0,bresp=0;
  wire [3:0] wstrb;
  integer cycle=0,reads=0,writes=0;
  logic fail_next_read=0,fail_next_write=0;
  logic tag_init_valid=0,tag_init_ready;
  logic [9:0] tag_init_index=0;
  logic [1:0] tag_init_value=0;
  task automatic init_tag(input logic [9:0] idx, input logic [1:0] val);
    begin
      @(negedge clk);
      if (!tag_init_ready) $fatal(1,"tag provisioning while busy");
      tag_init_valid=1; tag_init_index=idx; tag_init_value=val;
      @(negedge clk); tag_init_valid=0;
    end
  endtask
  logic [31:0] memory [0:1023];
  logic [31:0] rd_addr,wr_addr;
  logic read_pending=0, write_address_accepted=0, write_resp_pending=0;
  integer stall_ctr=0;
  tagged_dma_datapath #(.SECURE_BASE(32'h1000), .SECURE_LIMIT(33'h2000)) dut (
    .clk(clk),.rst_n(rst_n), .plan_valid(plan_valid),.plan_ready(plan_ready),
    .plan(plan),.tag_init_valid(tag_init_valid),
    .tag_init_index(tag_init_index),.tag_init_value(tag_init_value),
    .tag_init_ready(tag_init_ready),.busy(busy),.done(done),.error(error),
    .completed_job_id(completed_job_id), .transferred_bytes(transferred_bytes),
    .m_axi_araddr(araddr),.m_axi_arlen(arlen),.m_axi_arsize(arsize),
    .m_axi_arburst(arburst),.m_axi_arvalid(arvalid),.m_axi_arready(arready),
    .m_axi_rdata(rdata),.m_axi_rresp(rresp),.m_axi_rlast(rlast),
    .m_axi_rvalid(rvalid),.m_axi_rready(rready),
    .m_axi_awaddr(awaddr),.m_axi_awlen(awlen),.m_axi_awsize(awsize),
    .m_axi_awburst(awburst),.m_axi_awvalid(awvalid),.m_axi_awready(awready),
    .m_axi_wdata(wdata),.m_axi_wstrb(wstrb),.m_axi_wlast(wlast),
    .m_axi_wvalid(wvalid),.m_axi_wready(wready),
    .m_axi_bresp(bresp),.m_axi_bvalid(bvalid),.m_axi_bready(bready)
  );
  // Memory model is driven from negedges; bus handshakes sample on posedges.
  // A fixed periodic stall pattern verifies request/response holding.
  always @(negedge clk) begin
    if (!rst_n) begin
      arready=0; awready=0; wready=0;
    end else begin
      arready=(!read_pending && !rvalid && (cycle%3 != 0));
      awready=(!write_address_accepted && (cycle%4 != 0));
      wready=(write_address_accepted && !write_resp_pending && (cycle%3 != 1));
    end
  end
  always @(posedge clk) begin
    if (!rst_n) begin
      cycle <= 0; read_pending <= 0; write_address_accepted <= 0;
      write_resp_pending <= 0; rvalid <= 0; bvalid <= 0;
      rresp <= 0; bresp <= 0; rlast <= 0;
      reads <= 0; writes <= 0;
    end else begin
      cycle <= cycle + 1;
      if (arvalid && arready) begin
        if (arlen !== 0 || arsize !== 2 || arburst !== 1 || araddr[1:0] !== 0)
          $fatal(1,"invalid AXI read size/burst/alignment");
        rd_addr <= araddr;
        read_pending <= 1;
      end
      if (read_pending && !rvalid) begin
        rdata <= memory[(rd_addr-32'h1000)>>2];
        rresp <= fail_next_read ? 2'b10 : 2'b00;
        rlast <= 1;
        rvalid <= 1;
        read_pending <= 0;
        fail_next_read <= 0;
      end
      if (rvalid && rready) begin
        rvalid <= 0; reads <= reads+1;
      end
      if (awvalid && awready) begin
        if (awlen !== 0 || awsize !== 2 || awburst !== 1 || awaddr[1:0] !== 0)
          $fatal(1,"invalid AXI write size/burst/alignment");
        wr_addr <= awaddr;
        write_address_accepted <= 1;
      end
      if (wvalid && wready) begin
        if (!write_address_accepted || !wlast) $fatal(1,"W without AW or WLAST");
        for (integer k=0;k<4;k=k+1)
          if (wstrb[k]) memory[(wr_addr-32'h1000)>>2][8*k +: 8] <= wdata[8*k +: 8];
        write_address_accepted <= 0;
        write_resp_pending <= 1;
        writes <= writes+1;
      end
      if (write_resp_pending && !bvalid) begin
        bvalid <= 1;
        bresp <= fail_next_write ? 2'b10 : 2'b00;
        fail_next_write <= 0;
        write_resp_pending <= 0;
      end
      if (bvalid && bready) bvalid <= 0;
    end
  end
  task automatic offer(input logic [15:0] id,
    input logic [31:0] src, input logic [31:0] dst,
    input logic [31:0] n, input route_t route_sel,
    input logic [31:0] op);
    begin
      @(negedge clk);
      while (!plan_ready) @(negedge clk);
      plan='0;
      plan.job_id=id;
      plan.src_addr=src; plan.dst_addr=dst; plan.length_bytes=n;
      plan.route=route_sel; plan.operation=op;
      plan.src_label=LABEL_CONFIDENTIAL;
      plan.dst_label=LABEL_CONFIDENTIAL;
      plan_valid=1;
      @(negedge clk);
      plan_valid=0;
    end
  endtask
  task automatic expect_success(input logic [15:0] id, input integer bytes_expected);
    integer n;
    begin : block_wait
      for(n=0;n<500;n=n+1) begin
        @(negedge clk);
        if (error) $fatal(1,"unexpected RANGE_DMA error for %0d",id);
        if (done) begin
          if (completed_job_id !== id || transferred_bytes !== bytes_expected)
            $fatal(1,"bad job completion id=%0d bytes=%0d", completed_job_id,transferred_bytes);
          disable block_wait;
        end
      end
      $fatal(1,"missing done for job %0d",id);
    end
  endtask
  task automatic expect_denied(input logic [15:0] id);
    begin
      // offer() returns on the negedge immediately after the rejection pulse.
      if (!error || completed_job_id != id || busy)
        $fatal(1,"expected denied job id=%0d",id);
    end
  endtask
  integer r_before,w_before;
  initial begin
    plan='0;
    for(integer i=0;i<1024;i=i+1) memory[i]=32'h0;
    memory[0]=32'h11223344;
    memory[1]=32'h55667788;
    memory[2]=32'hAABBCCDD;
    memory[16]=32'hDEADBEEF;
    memory[17]=32'hFEEDFACE;
    repeat(4) @(negedge clk); rst_n=1;
    // Source/destination tags are protected and distinct from data payload.
    init_tag(0,LABEL_CONFIDENTIAL);
    init_tag(1,LABEL_PUBLIC);
    init_tag(2,LABEL_CONFIDENTIAL);
    init_tag(16,LABEL_PUBLIC);
    init_tag(17,LABEL_PUBLIC);
    init_tag(20,LABEL_PUBLIC);
    init_tag(24,LABEL_PUBLIC);
    offer(16'd1,32'h1000,32'h1040,32'd8,ROUTE_BYPASS,OP_INTERNAL_COPY);
    expect_success(16'd1,8);
    if (memory[16] !== 32'h11223344 || memory[17] !== 32'h55667788)
      $fatal(1,"bypass copy mismatch");
    if (dut.tag_memory.tags[16] !== LABEL_CONFIDENTIAL ||
        dut.tag_memory.tags[17] !== LABEL_CONFIDENTIAL)
      $fatal(1,"TAGGED_DMA destination tags not committed");
    // Length 3 exercises TKEEP/WSTRB without clobbering high destination byte.
    memory[20] = 32'hDEADBEEF;
    offer(16'd2,32'h1008,32'h1050,32'd3,ROUTE_BYPASS,OP_INTERNAL_COPY);
    expect_success(16'd2,3);
    if (dut.tag_memory.tags[20] !== LABEL_CONFIDENTIAL)
      $fatal(1,"TAGGED_DMA partial-write tag was not updated");
    if (memory[20] !== 32'hDEBBCCDD) $fatal(1,"byte strobe mismatch %h",memory[20]);
    r_before=reads; w_before=writes;
    offer(16'd3,32'h1FFC,32'h1060,32'd8,ROUTE_BYPASS,OP_INTERNAL_COPY);
    expect_denied(16'd3);
    offer(16'd4,32'h1000,32'h0000,32'd4,ROUTE_BYPASS,OP_INTERNAL_COPY);
    expect_denied(16'd4);
    offer(16'd5,32'h1000,32'h1004,32'd8,ROUTE_BYPASS,OP_INTERNAL_COPY);
    expect_denied(16'd5);
    offer(16'd6,32'h1000,32'h1040,32'd4,ROUTE_ENCRYPT,OP_ENCRYPT_EXPORT);
    expect_denied(16'd6); // demo XOR must not be exported as ciphertext
    if (reads != r_before || writes != w_before) $fatal(1,"unauthorized AXI request");
    // AXI read failure must not produce output or poison next job.
    @(negedge clk); fail_next_read=1;
    offer(16'd7,32'h1000,32'h1060,32'd4,ROUTE_BYPASS,OP_INTERNAL_COPY);
    begin : read_err
      integer j;
      for(j=0;j<500;j=j+1) begin
        @(negedge clk);
        if (error) disable read_err;
      end
      $fatal(1,"missing read error");
    end
    if (memory[24] !== 0) $fatal(1,"failed read wrote destination");
    if (dut.tag_memory.tags[24] !== LABEL_PUBLIC)
      $fatal(1,"TAGGED_DMA failed job committed a tag");
    offer(16'd8,32'h1000,32'h1060,32'd4,ROUTE_BYPASS,OP_INTERNAL_COPY);
    expect_success(16'd8,4);
    if (memory[24] !== 32'h11223344) $fatal(1,"recovery mismatch");
    if (dut.tag_memory.tags[24] !== LABEL_CONFIDENTIAL)
      $fatal(1,"TAGGED_DMA successful recovery did not commit tag");
    // Failed write response MUST discard staged tags (data remains quarantined).
    init_tag(28,LABEL_PUBLIC);
    @(negedge clk); fail_next_write=1;
    offer(16'd10,32'h1000,32'h1070,32'd4,ROUTE_BYPASS,OP_INTERNAL_COPY);
    begin : write_err
      integer j;
      for(j=0;j<500;j=j+1) begin @(negedge clk); if (error) disable write_err; end
      $fatal(1,"missing write response error");
    end
    if (dut.tag_memory.tags[28] !== LABEL_PUBLIC)
      $fatal(1,"failed write committed destination tag");
    // A plan may claim confidential, but source is actually isolated: deny.
    init_tag(0,LABEL_ISOLATED);
    r_before=reads; w_before=writes;
    offer(16'd9,32'h1000,32'h1064,32'd4,ROUTE_BYPASS,OP_INTERNAL_COPY);
    begin : taint_fail
      integer j;
      for(j=0;j<500;j=j+1) begin @(negedge clk); if (error) disable taint_fail; end
      $fatal(1,"missing taint violation");
    end
    if (reads != r_before || writes != w_before)
      $fatal(1,"tag violation caused AXI access");
    $display("PASS: TAGGED_DMA protected word tags, commit, partial writes, denial, failure recovery");
    $finish;
  end
  initial begin #100000; $fatal(1,"TAGGED_DMA testbench timeout state=%0d",dut.state); end
endmodule
