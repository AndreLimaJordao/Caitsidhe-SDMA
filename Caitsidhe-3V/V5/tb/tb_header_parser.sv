`timescale 1ns/1ps
module tb_header_parser;
 import caitsithe_pkg::*;
 logic clk=0; always #5 clk=~clk;
 logic rst_n=0,start=0,in_valid=0,in_ready,result_valid,structurally_valid;
 logic [31:0] in_data=0;
 object_header_t header;
 logic [1023:0] raw_header;
 sof_header_parser dut(.clk(clk),.rst_n(rst_n),.start(start),.in_valid(in_valid),
  .in_ready(in_ready),.in_data(in_data),.result_valid(result_valid),
  .result_ready(1'b1),.structurally_valid(structurally_valid),
  .header(header),.raw_header(raw_header));
 initial begin
  repeat(2) @(negedge clk); rst_n=1; start=1;
  @(negedge clk);start=0;
  for(int i=0;i<32;i++) begin
   in_valid=1;
   case(i)
    0:in_data=SOF_MAGIC;
    1:in_data={SOF_HEADER_BYTES,SOF_VERSION};
    2:in_data=32'h1024;
    6:in_data=32'd64;
    11:in_data=OP_ENCRYPT_EXPORT;
    12:in_data=32'h2;
    default:in_data='0;
   endcase
   @(negedge clk);
  end
  in_valid=0; #1;
  if(!result_valid || !structurally_valid || header.object_id!=64'h1024)
   $fatal(1,"SOF header parser error");
  $display("PASS: SOF structural header parser (NOT authentication)"); $finish;
 end
endmodule
