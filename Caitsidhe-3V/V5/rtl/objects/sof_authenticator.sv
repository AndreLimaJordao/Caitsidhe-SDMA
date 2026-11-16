// Authenticates the SOF header, checks trusted index identity and requires
// trusted payload verification. Input data and the payload verification flag
// MUST be supplied by trusted hardware, NEVER CPU-controlled signals.
module sof_authenticator import caitsithe_pkg::*; (
  input logic clk, rst_n,
  input logic req_valid,
  output logic req_ready,
  input object_entry_t req_entry,
  input logic [1023:0] req_raw_header,
  input logic req_payload_digest_ok,
  input logic [255:0] trusted_mac_key,
  output logic rsp_valid,
  input logic rsp_ready,
  output logic rsp_ok,
  output logic [3:0] rsp_error,
  output object_header_t rsp_header
);
  // Error encoding: 1=structure, 2=MAC, 3=index mismatch,
  // 4=payload digest unverified; 0=success.
  wire [255:0] calculated_tag;
  hmac_sha256 hmac (
    .key_bytes(trusted_mac_key),
    .message_bytes(req_raw_header[0 +:768]),
    .tag_bytes(calculated_tag)
  );
  wire [255:0] expected_tag=req_raw_header[768 +:256];
  wire good_structure =
    req_raw_header[0 +:32] == SOF_MAGIC &&
    req_raw_header[32 +:16] == SOF_VERSION &&
    req_raw_header[48 +:16] == SOF_HEADER_BYTES &&
    req_raw_header[64 +:64] != 64'd0 &&
    req_raw_header[192 +:64] != 64'd0 &&
    req_raw_header[352 +:32] != 32'd0 &&
    (req_raw_header[352 +:32] & ~OP_MASK_V1) == 0 &&
    (req_raw_header[384 +:32] & ~32'h1f) == 0;
  wire identity_ok = req_entry.valid && req_entry.state == OBJ_SEALED &&
    req_entry.object_id == req_raw_header[64 +:64] &&
    req_entry.object_version == req_raw_header[128 +:64] &&
    {32'd0,req_entry.payload_bytes} == req_raw_header[192 +:64] &&
    req_entry.policy_id == req_raw_header[320 +:32] &&
    ({1'b0,req_entry.header_addr} + 33'd128 == {1'b0,req_entry.payload_addr});
  // Whole 256-bit comparison; synthesis implementation needs side-channel review.
  wire tag_ok=(calculated_tag == expected_tag);
  assign req_ready = !rsp_valid;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rsp_valid<=0; rsp_ok<=0; rsp_error<=0; rsp_header<='0;
    end else begin
      if (rsp_valid && rsp_ready) rsp_valid<=0;
      if (req_valid && req_ready) begin
        rsp_valid<=1;
        rsp_ok<=0;
        rsp_header<='0;
        if (!good_structure) rsp_error<=4'd1;
        else if (!tag_ok) rsp_error<=4'd2;
        else if (!identity_ok) rsp_error<=4'd3;
        else if (!req_payload_digest_ok) rsp_error<=4'd4;
        else begin
          rsp_ok<=1; rsp_error<=0;
          rsp_header.object_id<=req_raw_header[64 +:64];
          rsp_header.object_version<=req_raw_header[128 +:64];
          rsp_header.payload_length<=req_raw_header[192 +:64];
          rsp_header.object_type<=req_raw_header[256 +:32];
          rsp_header.flags<=req_raw_header[288 +:32];
          rsp_header.policy_id<=req_raw_header[320 +:32];
          rsp_header.allowed_operations<=req_raw_header[352 +:32];
          rsp_header.allowed_routes<=req_raw_header[384 +:32];
          rsp_header.key_policy_id<=req_raw_header[416 +:32];
          rsp_header.export_policy_id<=req_raw_header[448 +:32];
          rsp_header.oracle_policy_id<=req_raw_header[480 +:32];
          rsp_header.payload_digest<=req_raw_header[512 +:256];
          rsp_header.header_auth_tag<=expected_tag;
        end
      end
    end
  end
endmodule
