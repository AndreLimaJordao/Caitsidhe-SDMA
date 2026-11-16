`timescale 1ns/1ps
// OBJECT_EXPORT: bounded, trusted, read-only, single-beat AXI4 payload reader.
// Only accepts a source range from the locked/verified execution plan.
// A separate system-level memory firewall must protect the memory image.
module locked_payload_reader (
 input wire clk, rst_n,
 input wire start, input wire abort,
 input wire [31:0] base_addr, length_bytes,
 output wire [31:0] m_axi_araddr,
 output wire [7:0] m_axi_arlen,
 output wire [2:0] m_axi_arsize,
 output wire [1:0] m_axi_arburst,
 output wire m_axi_arvalid, input wire m_axi_arready,
 input wire [31:0] m_axi_rdata,
 input wire [1:0] m_axi_rresp,
 input wire m_axi_rlast, m_axi_rvalid, output wire m_axi_rready,
 output wire byte_valid, input wire byte_ready, output wire [7:0] byte_data,
 output reg done, output reg error, output wire busy
);
 localparam [2:0] IDLE=0, AR=1, R=2, BYTE=3, FINISH=4, FAIL=5;
 reg [2:0] state;
 reg [31:0] base_r, len_r, pos, word_r;
 wire [31:0] aligned_addr = (base_r + pos) & 32'hffff_fffc;
 assign m_axi_araddr=aligned_addr;
 assign m_axi_arlen=8'd0;
 assign m_axi_arsize=3'd2;
 assign m_axi_arburst=2'd1;
 assign m_axi_arvalid=(state==AR) && !abort;
 assign m_axi_rready=(state==R);
 assign byte_valid=(state==BYTE) && !abort;
 assign byte_data=word_r >> (8*((base_r+pos)&32'd3));
 assign busy=(state!=IDLE);
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin state<=IDLE;base_r<=0;len_r<=0;pos<=0;word_r<=0;done<=0;error<=0;end
  else begin
   done<=0;error<=0;
   // Abort is only issued once the outstanding read response has been drained.
   // Never abandon AXI R mid-transaction.
   if(abort && state!=R) state<=IDLE;
   else case(state)
    IDLE: if(start) begin
      base_r<=base_addr;len_r<=length_bytes;pos<=0;
      if(length_bytes==0 || ({1'b0,base_addr}+{1'b0,length_bytes})>33'h1_0000_0000)
        state<=FAIL;
      else state<=AR;
    end
    AR: if(m_axi_arvalid && m_axi_arready) state<=R;
    R: if(m_axi_rvalid && m_axi_rready) begin
      if(m_axi_rresp!=2'b00 || !m_axi_rlast || abort) state<=FAIL;
      else begin word_r<=m_axi_rdata;state<=BYTE;end
    end
    BYTE: if(byte_valid && byte_ready) begin
      if(pos+1==len_r) state<=FINISH;
      else begin
        pos<=pos+1;
        if(((base_r+pos)&32'd3)==3) state<=AR;
      end
    end
    FINISH: begin done<=1;state<=IDLE;end
    FAIL: begin error<=1;state<=IDLE;end
    default: state<=FAIL;
   endcase
  end
 end
endmodule
