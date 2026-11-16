`timescale 1ns/1ps
module tb_authenticated_control;
  import caitsithe_pkg::*;
  reg clk=0; always #5 clk=~clk;
  reg rst_n=0,cmd_valid=0,provision_valid=0,header_valid=0, rsp_ready=0;
  wire cmd_ready,provision_ready,header_ready,rsp_valid,rsp_allow;
  wire [2:0] rsp_error;
  reg [63:0] cmd_id=64'h1024;
  reg [31:0] cmd_op=OP_INTERNAL_COPY,cmd_dst=32'h2000;
  reg [1:0] provision_slot=0;
  object_entry_t provision_entry;
  execution_plan_t rsp_plan;
  reg [1023:0] raw;
  reg digest_ok=1;
  reg [255:0] key;
  // Icarus: pass a concretely sized net instead of a package constant at a port.
  wire [31:0] authority_ops = 32'h0000_0001; // OP_INTERNAL_COPY
  authenticated_control_top #(.OBJECT_COUNT(4)) dut (
    .clk(clk),.rst_n(rst_n),.cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
    .cmd_object_id(cmd_id),.cmd_operation(cmd_op),.cmd_dst_addr(cmd_dst),
    .provision_valid(provision_valid),.provision_ready(provision_ready),
    .provision_slot(provision_slot),.provision_entry(provision_entry),
    .trusted_header_valid(header_valid),.trusted_header_ready(header_ready),
    .trusted_raw_header(raw),.trusted_payload_digest_ok(digest_ok),
    .trusted_mac_key(key),
    .authority_operations(authority_ops),.authority_routes(32'h0000_0001),
    .authority_key_policy_id(32'd2),.authority_destination_ok(1'b1),
    .authority_declassify_ok(1'b0),
    .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_allow(rsp_allow),
    .rsp_error(rsp_error),.rsp_plan(rsp_plan)
  );
  task automatic submit(input bit expected_ok);
    begin
      @(negedge clk); cmd_valid=1;
      @(negedge clk); cmd_valid=0;
      wait(header_ready);
      @(negedge clk); header_valid=1;
      @(posedge clk); if (!header_ready) $fatal(1,"header not taken");
      @(negedge clk); header_valid=0;
      wait(rsp_valid);
      if (rsp_allow!==expected_ok) begin
        $display("OBJECT_AUTH.1 DEBUG: expected=%b actual=%b error=%d",expected_ok,rsp_allow,rsp_error);
        $display("  request: op=%h object=%h dst=%h", dut.controller.request_op, dut.controller.request_id, dut.controller.request_dst);
        $display("  controller: state=%d auth_ok=%b route_supported=%b",dut.controller.state,dut.controller.auth_ok_reg,dut.controller.policy_route_supported);
        $display("  authority: operations=%h routes=%h destination=%b declassify=%b",dut.controller.authority_ops_reg,dut.controller.authority_routes_reg,dut.controller.dest_grant_reg,dut.controller.declass_grant_reg);
        $display("  header: id=%h version=%h length=%h policy=%h operations=%h routes=%h",dut.controller.header_reg.object_id,dut.controller.header_reg.object_version,dut.controller.header_reg.payload_length,dut.controller.header_reg.policy_id,dut.controller.header_reg.allowed_operations,dut.controller.header_reg.allowed_routes);
        $display("  entry: valid=%b state=%d id=%h version=%h addr=%h len=%h policy=%h label=%b",dut.controller.entry_reg.valid,dut.controller.entry_reg.state,dut.controller.entry_reg.object_id,dut.controller.entry_reg.object_version,dut.controller.entry_reg.payload_addr,dut.controller.entry_reg.payload_bytes,dut.controller.entry_reg.policy_id,dut.controller.entry_reg.classification);
        $display("  policy: onehot=%b allowed=%b route=%d can_execute=%b",dut.controller.policy_inst.req_onehot,dut.controller.policy_inst.decision_allow,dut.controller.policy_inst.route_selected,dut.controller.policy_inst.can_execute);
        $fatal(1,"controller decision mismatch");
      end
      if (expected_ok && (rsp_plan.route!=ROUTE_BYPASS || rsp_plan.src_addr!=32'h1080))
        $fatal(1,"invalid authorized plan");
      if (!expected_ok && rsp_plan!=='0) $fatal(1,"denial leaked plan");
      @(negedge clk);rsp_ready=1;
      @(negedge clk);rsp_ready=0;
    end
  endtask
  initial begin
    raw=1024'he4d3c8a4c4e1453c446181fc7b84e99c0abacce77e01c3cc88c8caf90cdfa510ab3506431ecf0e19027cc4961c350d7957bfd4b6d5109218bac374b351cc569c00000000000000000000000200000001000000010000000300000000000000010000000000000008000000000000000700000000000010240080000131464f53;
    key=256'h1f1e1d1c1b1a191817161514131211100f0e0d0c0b0a09080706050403020100;
    provision_entry='0; provision_entry.valid=1;provision_entry.state=OBJ_SEALED;
    provision_entry.object_id=64'h1024;provision_entry.object_version=7;
    provision_entry.header_addr=32'h1000;provision_entry.payload_addr=32'h1080;
    provision_entry.payload_bytes=8;provision_entry.policy_id=3;
    provision_entry.classification=LABEL_CONFIDENTIAL;
    repeat(3) @(negedge clk);rst_n=1;
    provision_valid=1; @(negedge clk);provision_valid=0;
    submit(1);
    raw[41*8]=~raw[41*8]; submit(0);
    raw[41*8]=~raw[41*8]; digest_ok=0; submit(0);
    $display("PASS: OBJECT_AUTH authenticated header gate connected to POLICY_CONTROL policy controller");
    $finish;
  end
  initial begin #100000; $fatal(1,"OBJECT_AUTH integrated timeout"); end
endmodule
