`timescale 1ns/1ps
module tb_poly1305;
 reg clk=0; always #5 clk=~clk;
 reg rst_n=0,start=0,abort=0,s_valid=0,finish=0,tag_ready=0;
 reg [255:0] otk=0;
 reg [7:0] s_data=0;
 wire start_ready,s_ready,tag_valid,busy,error;
 wire [127:0] tag;
 poly1305_stream dut(
 .clk(clk),.rst_n(rst_n),.start(start),.otk(otk),.start_ready(start_ready),
 .abort(abort),.s_valid(s_valid),.s_ready(s_ready),.s_data(s_data),
 .finish(finish),.tag_valid(tag_valid),.tag_ready(tag_ready),
 .tag(tag),.busy(busy),.error(error));
 reg [7:0] msg[0:33];
 integer i, seen;
 task automatic begin_mac(input [255:0] key);
 begin
  @(negedge clk); if (!start_ready) $fatal(1,"not ready for new poly job");
  otk=key;start=1;
  @(negedge clk);start=0;
 end endtask
 task automatic byte_in(input [7:0] b);
 begin
  @(negedge clk); s_data=b;s_valid=1;
  do @(posedge clk); while (!s_ready);
  @(negedge clk); s_valid=0;
 end endtask
 task automatic finalize_and_check(input [127:0] expected);
 begin
  @(negedge clk);finish=1;
  @(negedge clk);finish=0;
  wait(tag_valid);
  if (tag !== expected) $fatal(1,"poly tag mismatch got=%032h expected=%032h", tag,expected);
  // Assert output remains stable when downstream stalls.
  repeat(3) begin
    @(posedge clk);
    if (!tag_valid || tag !== expected) $fatal(1,"tag changed under backpressure");
  end
  @(negedge clk);tag_ready=1;
  @(negedge clk);tag_ready=0;
  if (busy || tag_valid || !start_ready) $fatal(1,"failed to finish MAC");
 end endtask
 initial begin
   // RFC 8439 section 2.5.2: key and tag are reversed for SV numeric literals
   // because Poly1305 serialization uses little-endian bytes.
   msg[0]="C";msg[1]="r";msg[2]="y";msg[3]="p";
   msg[4]="t";msg[5]="o";msg[6]="g";msg[7]="r";
   msg[8]="a";msg[9]="p";msg[10]="h";msg[11]="i";
   msg[12]="c";msg[13]=" ";msg[14]="F";msg[15]="o";
   msg[16]="r";msg[17]="u";msg[18]="m";msg[19]=" ";
   msg[20]="R";msg[21]="e";msg[22]="s";msg[23]="e";
   msg[24]="a";msg[25]="r";msg[26]="c";msg[27]="h";
   msg[28]=" ";msg[29]="G";msg[30]="r";msg[31]="o";
   msg[32]="u";msg[33]="p";
   repeat(4) @(negedge clk);rst_n=1;
   begin_mac(256'h1bf54941aff6bf4afdb20dfb8a800301a806d542fe52447f336d555778bed685);
   for (i=0;i<34;i=i+1) byte_in(msg[i]);
   finalize_and_check(128'ha927010caf8b2bc2c6365130c11d06a8);
   $display("PASS: POLY1305 Poly1305 RFC8439 known-answer, partial block, backpressure");
   // Regression: changing two nibble positions in the one-time key MUST
   // change the MAC. Cross-checked independently using big-integer Poly1305.
   // This was the accidental key used by the initial POLY1305 testbench.
   begin_mac(256'h1bf54941aff6bfa4fdb20dfb8a800301a806d542fe52447f336d555778bed685);
   for (i=0;i<34;i=i+1) byte_in(msg[i]);
   finalize_and_check(128'ha927010caf8b2c1cc6365130c11d06a8);
   $display("PASS: POLY1305 Poly1305 alternate key regression");
   // Empty message: accumulator=0 => tag is s.
   begin_mac({128'h1234567890abcdef1234567890abcdef,128'h112233445566778899aabbccddeeff00});
   finalize_and_check(128'h1234567890abcdef1234567890abcdef);
   $display("PASS: POLY1305 Poly1305 empty input");
   $finish;
 end
 initial begin #100000; $fatal(1,"POLY1305 timeout state=%d count=%d busy=%b",dut.state,dut.byte_count,busy); end
endmodule
