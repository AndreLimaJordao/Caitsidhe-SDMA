`timescale 1ns/1ps
// One native PicoRV32 request at a time -> AXI4-Lite, 32 bits.
// AW/W complete independently. Non-OKAY responses or timeout halt this master
// with a sticky fault; recovery requires resetting the platform.
module picorv32_axi_master #(
 parameter integer TIMEOUT_CYCLES=65536
)(
 input wire clk,resetn,
 input wire mem_valid,input wire [31:0] mem_addr,mem_wdata,
 input wire [3:0] mem_wstrb,
 output wire mem_ready,output reg [31:0] mem_rdata,
 output reg fault,
 output reg [31:0] awaddr,output reg awvalid,input wire awready,
 output reg [31:0] wdata,output reg [3:0] wstrb,
 output reg wvalid,input wire wready,
 input wire [1:0] bresp,input wire bvalid,output wire bready,
 output reg [31:0] araddr,output reg arvalid,input wire arready,
 input wire [31:0] rdata,input wire [1:0] rresp,
 input wire rvalid,output wire rready
);
 localparam IDLE=0,WRITE=1,READ=2,DONE=3,FAILED=4;
 reg [2:0] state;
 integer waited;
 assign mem_ready=(state==DONE) && !fault;
 assign bready=(state==WRITE) && !awvalid && !wvalid;
 assign rready=(state==READ) && !arvalid;
 always @(posedge clk or negedge resetn) begin
  if(!resetn) begin
   state<=IDLE;fault<=0;mem_rdata<=0;waited<=0;
   awaddr<=0;awvalid<=0;wdata<=0;wstrb<=0;wvalid<=0;
   araddr<=0;arvalid<=0;
  end else begin
   if(awvalid && awready)awvalid<=0;
   if(wvalid && wready)wvalid<=0;
   if(arvalid && arready)arvalid<=0;
   case(state)
    IDLE: if(mem_valid) begin
     waited<=0;
     if(|mem_wstrb) begin
      awaddr<=mem_addr;wdata<=mem_wdata;wstrb<=mem_wstrb;
      awvalid<=1;wvalid<=1;state<=WRITE;
     end else begin araddr<=mem_addr;arvalid<=1;state<=READ;end
    end
    WRITE,READ: begin
     waited<=waited+1;
     if((bvalid && bready) || (rvalid && rready)) begin
      if((state==WRITE && bresp!=0) || (state==READ && rresp!=0)) begin
       fault<=1;state<=FAILED;
      end else begin
       if(state==READ)mem_rdata<=rdata;
       state<=DONE;
      end
     end else if(waited>=TIMEOUT_CYCLES-1)begin
      fault<=1;state<=FAILED;awvalid<=0;wvalid<=0;arvalid<=0;
     end
    end
    DONE: state<=IDLE;
    FAILED: begin awvalid<=0;wvalid<=0;arvalid<=0;end
    default: begin fault<=1;state<=FAILED;end
   endcase
  end
 end
endmodule
