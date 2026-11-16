`timescale 1ns/1ps
// Untrusted CPU MMIO aperture. No key, tag provisioning, raw-source or RAM bypass ports.
// 0x40000000 ID_LO, +04 ID_HI, +08 OP, +0C DEST, +10 DOORBELL (write 1)
// +14 STATUS (bit 0 done, bit 1 error, bit 2 rejected), +18 result length.
module caitsithe_mmio #(
 parameter [31:0] BASE_ADDR=32'h4000_0000
)(
 input wire clk,rst_n,
 input wire bus_valid,bus_write,input wire [31:0] bus_addr,bus_wdata,
 output wire bus_ready,output reg [31:0] bus_rdata,output wire bus_error,
 output wire cmd_valid,input wire cmd_ready,
 output wire [63:0] cmd_object_id,output wire [31:0] cmd_operation,cmd_dst_addr,
 input wire job_done,job_error,job_rejected,
 input wire [31:0] result_length,input wire result_published
);
 reg [63:0] object_id;
 reg [31:0] operation,destination;
 reg [2:0] status;
 wire aligned=(bus_addr[1:0]==0);
 wire base_ok=(bus_addr[31:8]==BASE_ADDR[31:8]);
 wire doorbell=base_ok&&aligned&&bus_addr[7:0]==8'h10&&bus_write&&bus_wdata[0];
 assign cmd_valid=bus_valid&&doorbell;
 assign bus_ready=bus_valid&&(!doorbell || cmd_ready);
 assign bus_error=bus_valid&&(!base_ok || !aligned ||
                 (bus_write && !(bus_addr[7:0]==8'h00||bus_addr[7:0]==8'h04||
                                  bus_addr[7:0]==8'h08||bus_addr[7:0]==8'h0c||
                                  bus_addr[7:0]==8'h10)) ||
                 (!bus_write && !(bus_addr[7:0]==8'h14||bus_addr[7:0]==8'h18)));
 assign cmd_object_id=object_id;
 assign cmd_operation=operation;
 assign cmd_dst_addr=destination;
 always @* begin
  case(bus_addr[7:0])
   8'h14:bus_rdata={29'd0,status};
   8'h18:bus_rdata=result_published?result_length:32'd0;
   default:bus_rdata=0;
  endcase
 end
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin object_id<=0;operation<=0;destination<=0;status<=0;end
  else begin
   if(job_done)status[0]<=1;
   if(job_error)status[1]<=1;
   if(job_rejected)status[2]<=1;
   if(bus_valid&&bus_ready&&bus_write&&!bus_error)begin
    case(bus_addr[7:0])
     8'h00:object_id[31:0]<=bus_wdata;
     8'h04:object_id[63:32]<=bus_wdata;
     8'h08:operation<=bus_wdata;
     8'h0c:destination<=bus_wdata;
     8'h10:if(bus_wdata[0])status<=0;
    endcase
   end
  end
 end
endmodule
