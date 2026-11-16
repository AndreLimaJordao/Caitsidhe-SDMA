`timescale 1ns/1ps
module tb_execution_controller;
  import caitsithe_pkg::*;
  logic clk=0;
  always #5 clk=~clk;
  logic rst_n=0;
  logic cmd_valid=0, cmd_ready;
  logic [63:0] cmd_object_id=0;
  logic [31:0] cmd_operation=0, cmd_dst_addr=0;
  logic provision_valid=0, provision_ready;
  logic [1:0] provision_slot=0;
  object_entry_t provision_entry;
  logic verify_valid, verify_ready=1;
  object_entry_t verify_entry;
  logic verified_valid=0, verified_ready, verified_ok=1;
  object_header_t verified_header;
  logic [31:0] verified_authority_operations=OP_INTERNAL_COPY|OP_ENCRYPT_EXPORT;
  logic [31:0] verified_authority_routes=32'h3;
  logic [31:0] verified_key_policy_id=32'd9;
  logic verified_destination_authorized=1, verified_declassify_authorized=1;
  logic rsp_valid, rsp_ready=0, rsp_allow;
  logic [2:0] rsp_error;
  execution_plan_t rsp_plan;

  execution_controller #(.OBJECT_COUNT(4)) dut (
    .clk(clk),.rst_n(rst_n),.cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
    .cmd_object_id(cmd_object_id),.cmd_operation(cmd_operation),
    .cmd_dst_addr(cmd_dst_addr),.provision_valid(provision_valid),
    .provision_ready(provision_ready),.provision_slot(provision_slot),
    .provision_entry(provision_entry),.verify_valid(verify_valid),
    .verify_ready(verify_ready),.verify_entry(verify_entry),
    .verified_valid(verified_valid),.verified_ready(verified_ready),
    .verified_ok(verified_ok),.verified_header(verified_header),
    .verified_authority_operations(verified_authority_operations),
    .verified_authority_routes(verified_authority_routes),
    .verified_key_policy_id(verified_key_policy_id),
    .verified_destination_authorized(verified_destination_authorized),
    .verified_declassify_authorized(verified_declassify_authorized),
    .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),
    .rsp_allow(rsp_allow),.rsp_error(rsp_error),.rsp_plan(rsp_plan)
  );

  // Response from trusted verifier TEST STUB only: NOT AUTHENTICATION.
  task automatic send_verified;
    begin
      wait(verify_valid);
      if (verify_entry.object_id != 64'h1024)
        $fatal(1,"incorrect indexed object forwarded");
      // The request is accepted on a rising edge of verify_valid && verify_ready.
      // Do not assert a response before that handshake.
      @(posedge clk);
      if (!verify_valid || !verify_ready)
        $fatal(1,"verifier request handshake was not accepted");
      @(negedge clk);
      verified_valid=1;
      // Keep VALID asserted through a rising edge where READY is high.
      // Waiting only for READY to become high can drop VALID before sampling.
      do begin
        @(posedge clk);
      end while (!verified_ready);
      @(negedge clk);
      verified_valid=0;
    end
  endtask
  task automatic send_command(input logic [63:0] id,
       input logic [31:0] op);
    begin
      @(negedge clk);
      wait(cmd_ready);
      cmd_object_id=id;
      cmd_operation=op;
      cmd_dst_addr=32'h00002000;
      cmd_valid=1;
      @(negedge clk);
      cmd_valid=0;
    end
  endtask
  task automatic check_result(input logic expect_allow,
      input logic [2:0] expect_error);
    logic [15:0] captured_job;
    begin
      wait(rsp_valid);
      #1;
      if (rsp_allow !== expect_allow || rsp_error !== expect_error)
        $fatal(1,"unexpected decision: allow=%b error=%d",rsp_allow,rsp_error);
      if (expect_allow) begin
        if (rsp_plan.object_id != 64'h1024 || rsp_plan.route != ROUTE_ENCRYPT)
          $fatal(1,"unexpected plan");
      end else if (rsp_plan !== '0)
        $fatal(1,"denied request leaked a plan");
      captured_job=rsp_plan.job_id;
      repeat(3) begin
        @(negedge clk);
        if (!rsp_valid || rsp_allow !== expect_allow || rsp_error !== expect_error)
          $fatal(1,"response did not hold during backpressure");
        if (expect_allow && rsp_plan.job_id != captured_job)
          $fatal(1,"plan changed during backpressure");
        if (cmd_ready) $fatal(1,"new request accepted while response pending");
      end
      rsp_ready=1;
      @(negedge clk);
      rsp_ready=0;
    end
  endtask

  initial begin
    provision_entry='0;
    verified_header='0;
    repeat(3) @(negedge clk); rst_n=1;
    provision_entry.valid=1;
    provision_entry.state=OBJ_SEALED;
    provision_entry.object_id=64'h1024;
    provision_entry.object_version=1;
    provision_entry.header_addr=32'h80000000;
    provision_entry.payload_addr=32'h80000080;
    provision_entry.payload_bytes=64;
    provision_entry.policy_id=3;
    provision_entry.classification=LABEL_CONFIDENTIAL;
    provision_valid=1;
    @(negedge clk);
    provision_valid=0;

    verified_header.object_id=64'h1024;
    verified_header.object_version=1;
    verified_header.payload_length=64;
    verified_header.policy_id=3;
    verified_header.key_policy_id=9;
    verified_header.allowed_operations=OP_INTERNAL_COPY|OP_ENCRYPT_EXPORT;
    verified_header.allowed_routes=32'h3;

    // Approved export: should return plan from the trusted index, not caller address.
    fork
      send_command(64'h1024,OP_ENCRYPT_EXPORT);
      send_verified();
    join
    check_result(1'b1,3'd0);

    // Disallow export despite file declaring it; trusted grant wins.
    verified_declassify_authorized=0;
    fork
      send_command(64'h1024,OP_ENCRYPT_EXPORT);
      send_verified();
    join
    check_result(1'b0,3'd4);
    verified_declassify_authorized=1;

    // Unauthenticated header is rejected before policy evaluation.
    verified_ok=0;
    fork
      send_command(64'h1024,OP_ENCRYPT_EXPORT);
      send_verified();
    join
    check_result(1'b0,3'd3);
    verified_ok=1;

    // Lookup miss does not request header verification.
    send_command(64'hDEAD,OP_ENCRYPT_EXPORT);
    check_result(1'b0,3'd1);
    $display("PASS: POLICY_CONTROL controller lookup, verification gate, policy, response backpressure");
    $finish;
  end
  initial begin
    #100000;
    $display("DEBUG timeout: state=%0d cmd_ready=%b lookup_valid=%b lookup_ready=%b index_rsp_valid=%b index_rsp_found=%b verify_valid=%b verified_ready=%b verified_valid=%b rsp_valid=%b", dut.state, cmd_ready, dut.lookup_valid, dut.lookup_ready, dut.index_rsp_valid, dut.index_rsp_found, verify_valid, verified_ready, verified_valid, rsp_valid);
    $fatal(1,"timeout");
  end
endmodule
