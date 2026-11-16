`timescale 1ns/1ps
module tb_locked_dma;
import caitsithe_pkg::*;
reg clk=0;always #5 clk=~clk;
reg rst_n=0, cmd_valid=0,provision_valid=0,tag_init_valid=0;
reg [63:0] cmd_object_id=64'h1024;
reg [31:0] cmd_operation=OP_INTERNAL_COPY, cmd_dst_addr=32'h1200;
reg [0:0] provision_slot=0;
object_entry_t provision_entry;
reg [9:0] tag_init_index=0;
reg [1:0] tag_init_value=0;
wire cmd_ready,provision_ready,tag_init_ready,lock_active,dma_busy,job_done,job_error,rejected;
wire [63:0] lock_object_id;
wire [2:0] reject_reason;
wire [15:0] completed_job_id;
wire [31:0] transferred_bytes;
reg ext_wr_valid=0;reg [31:0] ext_wr_addr=0,ext_wr_bytes=0;
wire ext_wr_ready,ext_wr_denied,ext_mem_wr_valid;
reg writer_quiescent=1;
wire [31:0] va,da,wa,wd;
wire vv,vr,dr,drdy,dav,wrdy,dwv,wl,brdy;
wire [7:0] al,wlens;
wire [2:0] asz,wsz;
wire [1:0] ab,wb;
wire [3:0] ws;
reg v_rvalid=0,d_rvalid=0,d_rlast=0,bvalid=0;
reg [31:0] v_rdata=0,d_rdata=0;
reg [1:0] v_rresp=0,d_rresp=0,bresp=0;
reg fail_dma_read=0;
reg [7:0] memory[0:4095];
wire [255:0] key=256'h1f1e1d1c1b1a191817161514131211100f0e0d0c0b0a09080706050403020100;
reg aw_pending=0,w_resp_pending=0;
reg [31:0] aw_latched=0;
integer writes=0;
integer injected_read_errors=0;
// Diagnostic-only event counters: avoid misdiagnosing a missed 1-cycle pulse
// as a datapath deadlock. They are sampled at negedge after DUT NBA updates.
integer done_edges=0, error_edges=0, reject_edges=0;
integer diagnostic_stage=0;
reg prev_done=0, prev_error=0, prev_rejected=0;
always @(negedge clk) begin
 if (!rst_n) begin
   done_edges=0; error_edges=0; reject_edges=0;
   prev_done=0; prev_error=0; prev_rejected=0;
 end else begin
   if (job_done && !prev_done) begin
     done_edges=done_edges+1;
     $display("LOCKED_DMA TRACE t=%0t JOB_DONE count=%0d transferred=%0d",$time,done_edges,transferred_bytes);
   end
   if (job_error && !prev_error) begin
     error_edges=error_edges+1;
     $display("LOCKED_DMA TRACE t=%0t JOB_ERROR count=%0d",$time,error_edges);
   end
   if (rejected && !prev_rejected) begin
     reject_edges=reject_edges+1;
     $display("LOCKED_DMA TRACE t=%0t REJECT count=%0d reason=%0d",$time,reject_edges,reject_reason);
   end
   prev_done=job_done; prev_error=job_error; prev_rejected=rejected;
 end
end

locked_dma_top #(.OBJECT_COUNT(1)) dut(
 .clk(clk),.rst_n(rst_n),.cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
 .cmd_object_id(cmd_object_id),.cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
 .provision_valid(provision_valid),.provision_ready(provision_ready),
 .provision_slot(provision_slot),.provision_entry(provision_entry),
 .trusted_mac_key(key),.authority_operations(32'h1),.authority_routes(32'h1),
 .authority_key_policy_id(32'h0),.authority_destination_ok(1'b1),
 .authority_declassify_ok(1'b0),
 .verify_arvalid(vv),.verify_arready(1'b1),.verify_araddr(va),
 .verify_rvalid(v_rvalid),.verify_rready(vr),.verify_rdata(v_rdata),.verify_rresp(v_rresp),
 .writer_quiescent(writer_quiescent),
 .ext_wr_valid(ext_wr_valid),.ext_wr_ready(ext_wr_ready),.ext_wr_addr(ext_wr_addr),
 .ext_wr_bytes(ext_wr_bytes),.ext_wr_denied(ext_wr_denied),
 .ext_mem_wr_valid(ext_mem_wr_valid),.ext_mem_wr_ready(1'b1),
 .tag_init_valid(tag_init_valid),.tag_init_index(tag_init_index),
 .tag_init_value(tag_init_value),.tag_init_ready(tag_init_ready),
 .m_axi_araddr(da),.m_axi_arlen(al),.m_axi_arsize(asz),.m_axi_arburst(ab),
 .m_axi_arvalid(dav),.m_axi_arready(1'b1),
 .m_axi_rdata(d_rdata),.m_axi_rresp(d_rresp),.m_axi_rlast(d_rlast),
 .m_axi_rvalid(d_rvalid),.m_axi_rready(drdy),
 .m_axi_awaddr(wa),.m_axi_awlen(wlens),.m_axi_awsize(wsz),.m_axi_awburst(wb),
 .m_axi_awvalid(wrdy),.m_axi_awready(!aw_pending),
 .m_axi_wdata(wd),.m_axi_wstrb(ws),.m_axi_wlast(wl),
 .m_axi_wvalid(dwv),.m_axi_wready(aw_pending && !w_resp_pending),
 .m_axi_bresp(bresp),.m_axi_bvalid(bvalid),.m_axi_bready(brdy),
 .lock_active(lock_active),.lock_object_id(lock_object_id),
 .dma_busy(dma_busy),.job_done(job_done),.job_error(job_error),
 .rejected(rejected),.reject_reason(reject_reason),
 .completed_job_id(completed_job_id),.transferred_bytes(transferred_bytes)
);
// Both read ports and DMA write port share the same byte-array memory.
// In hardware all accesses must be subject to a trusted arbitration policy.
always @(posedge clk or negedge rst_n) begin
 if(!rst_n) begin
   v_rvalid<=0;d_rvalid<=0;d_rlast<=0;bvalid<=0;
   aw_pending<=0;w_resp_pending<=0;writes<=0;injected_read_errors<=0;
 end else begin
   if(v_rvalid && vr) v_rvalid<=0;
   if(vv) begin
     if(v_rvalid) $fatal(1,"LOCKED_DMA verify overlapping reads");
     if(va<32'h1000 || va>32'h1ffc) $fatal(1,"LOCKED_DMA verify read out of bounds");
     v_rdata<={memory[va-32'h1000+3],memory[va-32'h1000+2],
               memory[va-32'h1000+1],memory[va-32'h1000]};
     v_rresp<=0;v_rvalid<=1;
   end
   if(d_rvalid && drdy) d_rvalid<=0;
   if(dav) begin
     if(d_rvalid || al!=0 || asz!=2 || ab!=1) $fatal(1,"LOCKED_DMA bad DMA read");
     if(da<32'h1000 || da>32'h1ffc) $fatal(1,"LOCKED_DMA DMA read out of bounds");
     d_rdata<={memory[da-32'h1000+3],memory[da-32'h1000+2],
               memory[da-32'h1000+1],memory[da-32'h1000]};
     d_rresp<=fail_dma_read ? 2'b10:2'b00;
     if (fail_dma_read) begin
       injected_read_errors<=injected_read_errors+1;
       $display("LOCKED_DMA TRACE t=%0t injected DMA AXI read error at %h", $time, da);
     end
     fail_dma_read<=0;d_rlast<=1;d_rvalid<=1;
   end
   if(wrdy && !aw_pending) begin
     if(wlens!=0 || wsz!=2 || wb!=1) $fatal(1,"LOCKED_DMA bad DMA write address");
     aw_pending<=1;aw_latched<=wa;
   end
   if(dwv && aw_pending && !w_resp_pending) begin
     if(!wl || aw_latched<32'h1000 || aw_latched>32'h1ffc)
        $fatal(1,"LOCKED_DMA invalid DMA write");
     for(integer i=0;i<4;i=i+1)
       if(ws[i]) memory[aw_latched-32'h1000+i]<=wd[8*i+:8];
     aw_pending<=0;w_resp_pending<=1;writes<=writes+1;
   end
   if(w_resp_pending && !bvalid) begin
     bresp<=0;bvalid<=1;w_resp_pending<=0;
   end
   if(bvalid && brdy) bvalid<=0;
 end
end
task automatic init_tag(input [9:0] idx,input [1:0] label_value);
 begin
 @(negedge clk);if(!tag_init_ready) $fatal(1,"tag busy");
 tag_init_index=idx;tag_init_value=label_value;tag_init_valid=1;
 @(negedge clk);tag_init_valid=0;
 end
endtask
task automatic send_command(input [31:0] dest);
 begin
 @(negedge clk);cmd_dst_addr=dest;cmd_valid=1;
 @(posedge clk);if(!cmd_ready) $fatal(1,"LOCKED_DMA command not ready");
 @(negedge clk);cmd_valid=0;
 end
endtask
task automatic check_writer_denied(input [31:0] addr,input bit denied_expected);
 begin
 @(negedge clk);ext_wr_addr=addr;ext_wr_bytes=4;ext_wr_valid=1;
 #1;
 if(ext_wr_denied!==denied_expected || ext_mem_wr_valid!==!denied_expected)
   $fatal(1,"LOCKED_DMA writer gate addr=%h denied=%b expected=%b",addr,ext_wr_denied,denied_expected);
 @(negedge clk);ext_wr_valid=0;
 end
endtask
task automatic wait_unlock;
 integer n;
 begin: wait_loop
 for(n=0;n<3000;n=n+1) begin
 @(negedge clk);
 if(!lock_active && !dma_busy && cmd_ready) disable wait_loop;
 end
 $fatal(1,"LOCKED_DMA unlock timeout owner_state=%d dma_state=%d",dut.owner.state,dut.dma.state);
 end
endtask
initial begin
 for(integer i=0;i<4096;i=i+1) memory[i]=0;
 $readmemh("tb/fixtures/verified_object.mem",memory,0,139);
 provision_entry='0;provision_entry.valid=1;provision_entry.state=OBJ_SEALED;
 provision_entry.object_id=64'h1024;provision_entry.object_version=7;
 provision_entry.header_addr=32'h1000;provision_entry.payload_addr=32'h1080;
 provision_entry.payload_bytes=8;provision_entry.policy_id=3;
 provision_entry.classification=LABEL_CONFIDENTIAL;
 repeat(3) @(negedge clk);rst_n=1;
 @(negedge clk);provision_valid=1;
 @(negedge clk);provision_valid=0;
 init_tag(10'd32,LABEL_CONFIDENTIAL);
 init_tag(10'd33,LABEL_CONFIDENTIAL);
 init_tag(10'd128,LABEL_PUBLIC);
 init_tag(10'd129,LABEL_PUBLIC);
 diagnostic_stage=1; $display("LOCKED_DMA STAGE 1 first copy t=%0t",$time);
 // First job: destination is independent and protected, source remains locked.
 send_command(32'h1200);
 wait(lock_active);
 check_writer_denied(32'h1080,1);
 check_writer_denied(32'h1000,1);
 // Verify must complete before TAGGED_DMA makes any memory reads.
 wait(dma_busy);
 if(!lock_active) $fatal(1,"LOCKED_DMA lost lock at DMA start");
 check_writer_denied(32'h1084,1);
 wait(job_done);
 if(!lock_active) $fatal(1,"LOCKED_DMA lock released ahead of DMA completion");
 if(transferred_bytes!==8 || writes!==2) $fatal(1,"LOCKED_DMA DMA did not finish two writes");
 wait_unlock();
 for(integer j=0;j<8;j=j+1)
   if(memory[32'h200+j]!==memory[32'h80+j]) $fatal(1,"LOCKED_DMA copied bytes mismatch %d",j);
 if(dut.dma.tag_memory.tags[128]!==LABEL_CONFIDENTIAL ||
    dut.dma.tag_memory.tags[129]!==LABEL_CONFIDENTIAL)
   $fatal(1,"LOCKED_DMA destination tags missing");
 check_writer_denied(32'h1080,0);
 diagnostic_stage=2; $display("LOCKED_DMA STAGE 2 overlap rejection t=%0t done=%0d",$time,done_edges);
 // Attempt to overwrite the authenticated header: LOCKED_DMA preflight must reject.
 send_command(32'h1000);
 wait(lock_active);
 wait(rejected);
 if(reject_reason!==3'd5) $fatal(1,"LOCKED_DMA wrong preflight rejection code");
 wait_unlock();
 if(writes!==2) $fatal(1,"LOCKED_DMA rejected job wrote to memory");
 diagnostic_stage=3; $display("LOCKED_DMA STAGE 3 DMA read error t=%0t rejected=%0d",$time,reject_edges);
 // Prepare destination tags BEFORE injecting an AXI error. Otherwise the
 // TAGGED_DMA CHECK_TAG state fails first, leaving fail_dma_read armed for recovery.
 init_tag(10'd130,LABEL_PUBLIC);
 init_tag(10'd131,LABEL_PUBLIC);
 @(negedge clk); fail_dma_read=1;
 send_command(32'h1208);
 wait(lock_active);
 wait(job_error);
 if (injected_read_errors!==1 || fail_dma_read!==0)
   $fatal(1,"LOCKED_DMA expected exactly one consumed AXI read fault; injections=%0d armed=%b",
          injected_read_errors,fail_dma_read);
 if(!lock_active) $fatal(1,"LOCKED_DMA released early on AXI error");
 wait_unlock();
 diagnostic_stage=4; $display("LOCKED_DMA STAGE 4 recovery t=%0t errors=%0d",$time,error_edges);
 // Next job must work, demonstrating recovery from aborted execution.
 // Recovery: there must be no stale error injection and tags stay valid.
 if (fail_dma_read!==0) $fatal(1,"LOCKED_DMA residual error injection before recovery");
 send_command(32'h1208);
 wait(job_done);
 wait_unlock();
 for(integer k=0;k<8;k=k+1)
   if(memory[32'h208+k]!==memory[32'h80+k]) $fatal(1,"LOCKED_DMA recovery copy mismatch");
 $display("PASS: LOCKED_DMA OBJECT_VERIFICATION auth + LOCKED_EXECUTION source lock + TAGGED_DMA tagged DMA copy, blocked writer, preflight deny and error recovery");
 $finish;
end
initial begin
 #2000000;
 $display("LOCKED_DMA DIAG stage=%0d owner=%0d controller=%0d dma=%0d lock=%b cmd_ready=%b",diagnostic_stage,dut.owner.state,dut.owner.controller.state,dut.dma.state,lock_active,cmd_ready);
 $display("LOCKED_DMA DIAG pulses done=%0d error=%0d rejected=%0d writes=%0d injected=%0d armed=%b",done_edges,error_edges,reject_edges,writes,injected_read_errors,fail_dma_read);
 $display("LOCKED_DMA DIAG decision valid=%b ready=%b allow=%b preflight=%b send_plan=%b",dut.decision_valid,dut.decision_ready,dut.decision_allow,dut.preflight,dut.send_plan);
 $display("LOCKED_DMA DIAG verify ARVALID=%b RVALID=%b RREADY=%b DMA ARVALID=%b RVALID=%b",vv,v_rvalid,vr,dav,d_rvalid);
 $fatal(1,"LOCKED_DMA timeout; see diagnostics above");
end
endmodule
