// OBJECT_VERIFICATION memory-facing reader. One 32-bit outstanding read; no burst support.
// Read data must originate behind a hardware Memory Guard, NOT a CPU-controlled port.
// This module locks the trusted object entry for the full read. External writers
// must be blocked until verification and execution complete (TOCTOU protection).
module verified_object_reader import caitsithe_pkg::*; #(
  parameter integer MAX_PAYLOAD_BYTES=4096
)(
 input wire clk,rst_n,
 input wire req_valid, output wire req_ready,
 input object_entry_t req_entry,
 output wire mem_arvalid, input wire mem_arready,
 output wire [31:0] mem_araddr,
 input wire mem_rvalid,output wire mem_rready,
 input wire [31:0] mem_rdata,input wire [1:0] mem_rresp,
 output reg rsp_valid,input wire rsp_ready,
 output reg rsp_ok,output reg [2:0] rsp_error,
 output reg [1023:0] rsp_raw_header,
 output reg [255:0] rsp_payload_digest
);
 localparam [3:0] IDLE=0,HDR_REQ=1,HDR_RSP=2,HASH_START=3,
                     PAY_REQ=4,PAY_RSP=5,PAY_BYTES=6,HASH_DONE=7,DONE=8;
 reg [3:0] st;
 reg [31:0] header_base,payload_base,len_reg;
 reg [5:0] header_word;
 reg [31:0] data_reg;
 reg [31:0] payload_seen;
 reg [1:0] byte_pos;
 wire sha_ready,sha_valid,sha_busy,sha_error;
 wire [255:0] sha_digest;
 reg sha_start;
 wire [7:0] payload_byte=data_reg[byte_pos*8 +:8];
 wire byte_valid=(st==PAY_BYTES);
 sha256_stream sha(
   .clk(clk),.rst_n(rst_n),.start(sha_start),.msg_len(len_reg),
   .busy(sha_busy),.byte_valid(byte_valid),.byte_ready(sha_ready),
   .byte_data(payload_byte),.digest_valid(sha_valid),
   .digest_ready(st==HASH_DONE),.digest(sha_digest),.error(sha_error));
 assign req_ready=(st==IDLE);
 assign mem_arvalid=(st==HDR_REQ || st==PAY_REQ);
 assign mem_araddr=(st==HDR_REQ) ? header_base+{24'd0,header_word,2'b00} :
                  payload_base+{payload_seen[31:2],2'b00};
 assign mem_rready=(st==HDR_RSP || st==PAY_RSP);
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin
   st<=IDLE;header_base<=0;payload_base<=0;len_reg<=0;
   header_word<=0;payload_seen<=0;byte_pos<=0;data_reg<=0;
   rsp_valid<=0;rsp_ok<=0;rsp_error<=0;rsp_raw_header<=0;
   rsp_payload_digest<=0;sha_start<=0;
  end else begin
   sha_start<=0;
   case(st)
    IDLE: if(req_valid) begin
      rsp_valid<=0;rsp_ok<=0;rsp_error<=0;
      rsp_raw_header<=0;rsp_payload_digest<=0;
      header_base<=req_entry.header_addr;
      payload_base<=req_entry.payload_addr;
      len_reg<=req_entry.payload_bytes;
      header_word<=0;payload_seen<=0;byte_pos<=0;
      if(!req_entry.valid || req_entry.state!=OBJ_SEALED ||
         req_entry.payload_bytes>MAX_PAYLOAD_BYTES ||
         req_entry.header_addr[1:0]!=0 || req_entry.payload_addr[1:0]!=0 ||
         {1'b0,req_entry.header_addr}+33'd128 != {1'b0,req_entry.payload_addr} ||
         {1'b0,req_entry.payload_addr}+{1'b0,req_entry.payload_bytes}>33'h100000000) begin
        rsp_error<=3'd1;rsp_valid<=1;st<=DONE;
      end else st<=HDR_REQ;
    end
    HDR_REQ: if(mem_arvalid && mem_arready) st<=HDR_RSP;
    HDR_RSP: if(mem_rvalid && mem_rready) begin
      if(mem_rresp!=2'b00) begin rsp_error<=3'd2;rsp_valid<=1;st<=DONE;end
      else begin
        rsp_raw_header[header_word*32 +:32]<=mem_rdata;
        if(header_word==31) st<=HASH_START;
        else begin header_word<=header_word+1;st<=HDR_REQ;end
      end
    end
    HASH_START: begin sha_start<=1; st<=len_reg==0 ? HASH_DONE : PAY_REQ;end
    PAY_REQ: if(mem_arvalid && mem_arready) st<=PAY_RSP;
    PAY_RSP: if(mem_rvalid && mem_rready) begin
      if(mem_rresp!=2'b00) begin rsp_error<=3'd2;rsp_valid<=1;st<=DONE;end
      else begin data_reg<=mem_rdata;byte_pos<=0;st<=PAY_BYTES;end
    end
    PAY_BYTES: if(sha_ready) begin
      payload_seen<=payload_seen+1;
      if(payload_seen+1==len_reg) st<=HASH_DONE;
      else if(byte_pos==3) st<=PAY_REQ;
      else byte_pos<=byte_pos+1;
    end
    HASH_DONE: if(sha_valid) begin
      rsp_payload_digest<=sha_digest;
      rsp_ok<=!sha_error;
      rsp_error<=sha_error ? 3'd3 : 3'd0;
      rsp_valid<=1;st<=DONE;
    end
    DONE: if(rsp_valid && rsp_ready) begin rsp_valid<=0;st<=IDLE;end
    default: st<=IDLE;
   endcase
  end
 end
endmodule
