`timescale 1ns/1ps
module tb_protected_staging;
  reg clk=0; always #5 clk=~clk;
  reg rst_n=0,stage_valid=0,stage_last=0,cancel=0,publish_valid=0,trusted_clear=0;
  reg [7:0] stage_data=0;
  wire stage_ready,publish_ready,read_valid,result_published,protocol_error,busy;
  reg [3:0] read_index=0;
  wire [7:0] read_data;
  reg [127:0] publish_tag=128'hcafe;
  reg [95:0] publish_nonce=96'h102030;
  reg [31:0] publish_addr=32'h3000,publish_length=3;
  reg [63:0] publish_object_id=64'h1024;
  wire [127:0] result_tag;
  wire [95:0] result_nonce;
  wire [31:0] result_addr,result_length;
  wire [63:0] result_object_id;
  protected_staging #(.MAX_BYTES(16),.ADDR_W(4)) dut(.*);
  task automatic send(input [7:0] b,input last);
    begin
      @(negedge clk);stage_data=b;stage_last=last;stage_valid=1;
      do @(posedge clk); while (!stage_ready);
      @(negedge clk);stage_valid=0;stage_last=0;
    end
  endtask
  task automatic await_ready;
    integer n;
    begin
      n=0;
      while (!stage_ready && n<40) begin @(negedge clk);n=n+1;end
      if(!stage_ready) $fatal(1,"staging scrub did not finish");
    end
  endtask
  initial begin
    repeat(3) @(negedge clk); rst_n=1;
    await_ready();
    send(8'h11,0);send(8'h22,0);send(8'h33,1);
    if(read_valid || result_published || read_data!==0)
      $fatal(1,"uncommitted ciphertext readable");
    // Invalid declared length must revoke staging, not publish anything.
    @(negedge clk); publish_length=2;publish_valid=1;
    @(negedge clk);publish_valid=0;
    if(result_published || !protocol_error) $fatal(1,"invalid commit accepted");
    await_ready();
    @(negedge clk);publish_length=3;
    send(8'h11,0);send(8'h22,0);send(8'h33,1);
    if(read_valid || result_published) $fatal(1,"premature public read");
    @(negedge clk);publish_valid=1;
    if(!publish_ready) $fatal(1,"valid commit not ready");
    @(negedge clk);publish_valid=0;
    if(!result_published || result_length!==3 || result_tag!==128'hcafe ||
       result_nonce!==96'h102030 || result_object_id!==64'h1024)
      $fatal(1,"commit metadata incorrect");
    read_index=0;#1;if(!read_valid || read_data!==8'h11) $fatal(1,"byte 0");
    read_index=1;#1;if(!read_valid || read_data!==8'h22) $fatal(1,"byte 1");
    read_index=2;#1;if(!read_valid || read_data!==8'h33) $fatal(1,"byte 2");
    read_index=3;#1;if(read_valid || read_data!==8'h00) $fatal(1,"out-of-range disclosure");
    @(negedge clk);trusted_clear=1;
    #1;if(read_valid || result_published || read_data!==0) $fatal(1,"clear disclosure");
    @(negedge clk);trusted_clear=0;
    await_ready();
    send(8'h55,0);
    @(negedge clk);cancel=1;
    #1;if(read_valid || result_published) $fatal(1,"abort disclosure");
    @(negedge clk);cancel=0;
    await_ready();
    if(result_published || read_valid) $fatal(1,"abort persisted data");
    $display("PASS: STAGED_EXPORT isolated staging, invalid commit, visibility, clear, abort");
    $finish;
  end
  initial begin #200000; $fatal(1,"STAGED_EXPORT staging timeout state=%d written=%d",dut.state,dut.written);end
endmodule
