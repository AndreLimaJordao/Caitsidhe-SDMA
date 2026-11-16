`timescale 1ns/1ps
module tb_sha256;
reg clk=0;always #5 clk=~clk;
reg rst_n=0,start=0,byte_valid=0,digest_ready=0;
reg [7:0] byte_data=0; reg [31:0] msg_len=0;
wire byte_ready,digest_valid,busy,error;
wire [255:0] digest;
sha256_stream dut(.*);
reg [255:0] exp;
task automatic run(input integer n, input [255:0] expected);
 integer i;
 begin
  @(negedge clk);start=1;msg_len=n;
  @(negedge clk);start=0;
  for(i=0;i<n;i=i+1) begin
   while(!byte_ready) @(negedge clk);
   byte_valid=1;byte_data=8'h61+i; // pattern a,b,c...
   @(negedge clk);byte_valid=0;
  end
  wait(digest_valid);
  if(digest!==expected) $fatal(1,"SHA mismatch size=%0d got %h expected %h",n,digest,expected);
  repeat(3) @(posedge clk);
  if(!digest_valid) $fatal(1,"hash digest lost on stall");
  @(negedge clk);digest_ready=1;
  @(negedge clk);digest_ready=0;
  $display("SHA OK len=%0d",n);
 end
endtask
initial begin
 repeat(3) @(negedge clk);rst_n=1;
 run(0,256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855);
 run(1,256'hca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb);
 run(3,256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad);
 run(55,256'h64938487f49f7264a667a999c238a8bf78390f306bf1a4fc97c8110356fb593d);
 run(56,256'h162fd87fdb5a2170cfd6c283b44c8c215beac66636d5d1a7b78e1fe546ba0bae);
 run(63,256'h8e1ab863d52af324fa48648cce38a78a5c4ea5f1584878723660fbee48c7f8c0);
 run(64,256'hc071fb5b95d7560616f63c0a90d1d462b91f1c992a49cb60dcb85c7e07540e36);
 run(65,256'h022821d21f2bc4a3dee9814a89260110613182980de6aa5d3b5b2f58e6b53da0);
 run(100,256'h5df167fc63e9f150f4fe2f472c23906cfa064381ceca73705bc6275d448e3719);
 $display("PASS: OBJECT_VERIFICATION SHA-256 incremental, padding, held digest");$finish;
end
initial begin #1000000;$fatal(1,"OBJECT_VERIFICATION SHA timeout st=%d count=%d",dut.st,dut.count);end
endmodule
