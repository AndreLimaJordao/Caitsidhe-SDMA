`timescale 1ns/1ps
// Single AXI4-Lite subordinate: CPU RAM + demonstration mailbox + Caitsithe.
// Captures AW/W independently, holds every response under backpressure.
// CPU RAM: 0x00010000..0x0001ffff. Caitsithe: 0x40000000..0x400000ff.
// Private object memory is NOT connected to this fabric. Unknown addresses
// receive DECERR. RAM supports byte strobes; mailbox requires full words.
module caitsithe_axi_memory #(
 parameter FIRMWARE_FILE="firmware/open_riscv/images/export.mem"
)(
 input wire clk,resetn,
 input wire [31:0] awaddr,input wire awvalid,output wire awready,
 input wire [31:0] wdata,input wire [3:0] wstrb,
 input wire wvalid,output wire wready,
 output wire [1:0] bresp,output wire bvalid,input wire bready,
 input wire [31:0] araddr,input wire arvalid,output wire arready,
 output wire [31:0] rdata,output wire [1:0] rresp,
 output wire rvalid,input wire rready,
 output wire cmd_valid,input wire cmd_ready,output wire [63:0] cmd_object_id,
 output wire [31:0] cmd_operation,cmd_dst_addr,
 input wire job_done,job_error,job_rejected,result_published,
 input wire [31:0] result_length,
 output reg sim_done,sim_pass,
 output reg [31:0] sim_stage,sim_status,sim_length,sim_rc
);
 reg [31:0] ram[0:16383];
 initial $readmemh(FIRMWARE_FILE,ram);
 reg have_aw,have_w;
 reg [31:0] aw_q,wd_q;reg [3:0] ws_q;
 reg [1:0] write_state;
 reg sent_aw,sent_w;
 reg [1:0] local_bresp;reg local_bvalid;
 reg [1:0] read_state;
 reg [31:0] ar_q,local_rdata;
 reg [1:0] local_rresp;reg local_rvalid;
 wire p_awready,p_wready,p_bvalid,p_arready,p_rvalid;
 wire [1:0] p_bresp,p_rresp;wire [31:0] p_rdata;
 wire write_ram=(aw_q>=32'h10000 && aw_q<32'h20000);
 wire write_mail=(aw_q[31:8]==24'h500000);
 wire write_periph=(aw_q[31:8]==24'h400000);
 wire read_ram=(ar_q>=32'h10000 && ar_q<32'h20000);
 wire read_mail=(ar_q[31:8]==24'h500000);
 wire read_periph=(ar_q[31:8]==24'h400000);
 assign awready=resetn && write_state==0 && !have_aw;
 assign wready=resetn && write_state==0 && !have_w;
 assign bvalid=write_state==1 ? p_bvalid : local_bvalid;
 assign bresp=write_state==1 ? p_bresp : local_bresp;
 assign arready=resetn && read_state==0 && !local_rvalid;
 assign rvalid=read_state==2 ? p_rvalid : local_rvalid;
 assign rresp=read_state==2 ? p_rresp : local_rresp;
 assign rdata=read_state==2 ? p_rdata : local_rdata;
 caitsithe_axi_lite peripheral(
  .aclk(clk),.aresetn(resetn),
  .s_axi_awaddr(aw_q),.s_axi_awvalid(write_state==1 && !sent_aw),.s_axi_awready(p_awready),
  .s_axi_wdata(wd_q),.s_axi_wstrb(ws_q),
  .s_axi_wvalid(write_state==1 && !sent_w),.s_axi_wready(p_wready),
  .s_axi_bresp(p_bresp),.s_axi_bvalid(p_bvalid),.s_axi_bready(write_state==1 && bready),
  .s_axi_araddr(ar_q),.s_axi_arvalid(read_state==1 && read_periph),.s_axi_arready(p_arready),
  .s_axi_rdata(p_rdata),.s_axi_rresp(p_rresp),.s_axi_rvalid(p_rvalid),
  .s_axi_rready(read_state==2 && rready),
  .cmd_valid(cmd_valid),.cmd_ready(cmd_ready),.cmd_object_id(cmd_object_id),
  .cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
  .job_done(job_done),.job_error(job_error),.job_rejected(job_rejected),
  .result_length(result_length),.result_published(result_published));
 integer lane;
 always @(posedge clk or negedge resetn) begin
  if(!resetn)begin
   have_aw<=0;have_w<=0;aw_q<=0;wd_q<=0;ws_q<=0;
   write_state<=0;sent_aw<=0;sent_w<=0;local_bresp<=0;local_bvalid<=0;
   read_state<=0;ar_q<=0;local_rdata<=0;local_rresp<=0;local_rvalid<=0;
   sim_done<=0;sim_pass<=0;sim_stage<=0;sim_status<=0;sim_length<=0;sim_rc<=0;
  end else begin
   if(awvalid && awready)begin have_aw<=1;aw_q<=awaddr;end
   if(wvalid && wready)begin have_w<=1;wd_q<=wdata;ws_q<=wstrb;end
   if(write_state==0 && have_aw && have_w)begin
    if(write_periph)begin write_state<=1;sent_aw<=0;sent_w<=0;end
    else begin
     write_state<=2;local_bvalid<=1;local_bresp<=0;
     if(aw_q[1:0]!=0)local_bresp<=2;
     else if(write_ram)begin
      for(lane=0;lane<4;lane=lane+1)
       if(ws_q[lane])ram[(aw_q-32'h10000)>>2][lane*8+:8]<=wd_q[lane*8+:8];
     end else if(write_mail)begin
      if(ws_q!=4'hf)local_bresp<=2;
      else case(aw_q[7:0])
       8'h00:begin sim_done<=1;sim_pass<=(wd_q==32'hc0deca17);end
       8'h04:sim_stage<=wd_q;
       8'h08:sim_status<=wd_q;
       8'h0c:sim_length<=wd_q;
       8'h10:sim_rc<=wd_q;
       default:local_bresp<=2;
      endcase
     end else local_bresp<=3;
    end
   end
   if(write_state==1)begin
    if(!sent_aw && p_awready)sent_aw<=1;
    if(!sent_w && p_wready)sent_w<=1;
   end
   if(bvalid && bready)begin
    write_state<=0;have_aw<=0;have_w<=0;local_bvalid<=0;
   end
   if(arvalid && arready)begin ar_q<=araddr;read_state<=1;end
   if(read_state==1)begin
    if(read_periph)begin if(p_arready)read_state<=2;end
    else begin
     read_state<=3;local_rvalid<=1;local_rdata<=0;local_rresp<=0;
     if(ar_q[1:0]!=0)local_rresp<=2;
     else if(read_ram)local_rdata<=ram[(ar_q-32'h10000)>>2];
     else if(read_mail)case(ar_q[7:0])
      8'h00:local_rdata<={30'd0,sim_pass,sim_done};
      8'h04:local_rdata<=sim_stage;
      8'h08:local_rdata<=sim_status;
      8'h0c:local_rdata<=sim_length;
      8'h10:local_rdata<=sim_rc;
      default:local_rresp<=2;
     endcase
     else local_rresp<=3;
    end
   end
   if(rvalid && rready)begin read_state<=0;local_rvalid<=0;end
  end
 end
endmodule
