// OBJECT_VERIFICATION trusted verification service: internally computes SHA-256 of payload,
// then supplies the OBJECT_AUTH authenticator with the actual digest comparison.
// Does not accept payload_digest_ok from the CPU or any external source.
module object_verifier import caitsithe_pkg::*; #(
 parameter integer MAX_PAYLOAD_BYTES=4096
)(
 input wire clk,rst_n,
 input wire req_valid,output wire req_ready,input object_entry_t req_entry,
 input wire [255:0] trusted_mac_key,
 output wire mem_arvalid,input wire mem_arready,output wire [31:0] mem_araddr,
 input wire mem_rvalid,output wire mem_rready,input wire [31:0] mem_rdata,input wire [1:0] mem_rresp,
 output wire rsp_valid,input wire rsp_ready,output wire rsp_ok,
 output wire [3:0] rsp_error,output object_header_t rsp_header
);
 localparam [1:0] IDLE=0,READ=1,AUTH=2,REPLY=3;
 reg [1:0] st;
 object_entry_t entry_locked;
 wire reader_req_ready,reader_rsp_valid,reader_rsp_ok;
 wire [2:0] reader_error;
 wire [1023:0] raw;
 wire [255:0] calculated_digest;
 wire [255:0] digest_sof;
 genvar bi;
 generate for(bi=0;bi<32;bi=bi+1) begin: digest_order
   assign digest_sof[bi*8 +:8] = calculated_digest[255-bi*8 -:8];
 end endgenerate
 wire auth_req_ready,auth_rsp_valid,auth_rsp_ok;
 wire [3:0] auth_error;
 object_header_t auth_header;
 reg fail_valid;
 reg [3:0] fail_error;
 assign req_ready=(st==IDLE && reader_req_ready);
 verified_object_reader #(.MAX_PAYLOAD_BYTES(MAX_PAYLOAD_BYTES)) reader(
  .clk(clk),.rst_n(rst_n),.req_valid(req_valid && req_ready),
  .req_ready(reader_req_ready),.req_entry(req_entry),
  .mem_arvalid(mem_arvalid),.mem_arready(mem_arready),.mem_araddr(mem_araddr),
  .mem_rvalid(mem_rvalid),.mem_rready(mem_rready),.mem_rdata(mem_rdata),.mem_rresp(mem_rresp),
  .rsp_valid(reader_rsp_valid),.rsp_ready(st==READ),.rsp_ok(reader_rsp_ok),
  .rsp_error(reader_error),.rsp_raw_header(raw),.rsp_payload_digest(calculated_digest));
 sof_authenticator auth(
  .clk(clk),.rst_n(rst_n),.req_valid(st==AUTH),.req_ready(auth_req_ready),
  .req_entry(entry_locked),.req_raw_header(raw),
  .req_payload_digest_ok(digest_sof==raw[512 +:256]),
  .trusted_mac_key(trusted_mac_key),
  .rsp_valid(auth_rsp_valid),.rsp_ready(st==REPLY && rsp_ready && !fail_valid),
  .rsp_ok(auth_rsp_ok),.rsp_error(auth_error),.rsp_header(auth_header));
 assign rsp_valid=(st==REPLY) && (fail_valid || auth_rsp_valid);
 assign rsp_ok= !fail_valid && auth_rsp_ok;
 assign rsp_error=fail_valid ? fail_error : auth_error;
 assign rsp_header=fail_valid ? '0 : auth_header;
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin st<=IDLE;entry_locked<='0;fail_valid<=0;fail_error<=0;end
  else case(st)
    IDLE: if(req_valid && req_ready) begin
      entry_locked<=req_entry;fail_valid<=0;fail_error<=0;st<=READ;
    end
    READ: if(reader_rsp_valid) begin
      if(!reader_rsp_ok) begin fail_valid<=1;fail_error<=4'd5;st<=REPLY;end
      else st<=AUTH;
    end
    AUTH: if(auth_req_ready) st<=REPLY;
    REPLY: if(rsp_valid && rsp_ready) st<=IDLE;
    default: st<=IDLE;
  endcase
 end
endmodule
