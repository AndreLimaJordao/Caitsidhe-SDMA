package caitsithe_pkg;
  // SOF1: 128 bytes, little-endian 32-bit words, indices 0..31.
  localparam logic [31:0] SOF_MAGIC = 32'h31464F53; // bytes "SOF1"
  localparam logic [15:0] SOF_VERSION = 16'd1;
  localparam logic [15:0] SOF_HEADER_BYTES = 16'd128;
  localparam int SOF_WORDS = 32;
  localparam logic [1:0] LABEL_PUBLIC = 2'b00;
  localparam logic [1:0] LABEL_CONFIDENTIAL = 2'b01;
  localparam logic [1:0] LABEL_ISOLATED = 2'b10;
  localparam logic [1:0] LABEL_INVALID = 2'b11;

  localparam logic [31:0] OP_INTERNAL_COPY  = 32'h0000_0001;
  localparam logic [31:0] OP_ENCRYPT_EXPORT = 32'h0000_0002;
  localparam logic [31:0] OP_DECRYPT_IMPORT = 32'h0000_0004;
  localparam logic [31:0] OP_ORACLE_COMPARE = 32'h0000_0008;
  localparam logic [31:0] OP_TRANSFORM      = 32'h0000_0010;
  localparam logic [31:0] OP_MASK_V1        = 32'h0000_001F;
  // route bit numbers match enum values
  typedef enum logic [2:0] {
    ROUTE_BYPASS  = 3'd0,
    ROUTE_ENCRYPT = 3'd1,
    ROUTE_DECRYPT = 3'd2,
    ROUTE_ORACLE  = 3'd3,
    ROUTE_TRANSFORM_ENCRYPT = 3'd4
  } route_t;
  typedef enum logic [2:0] {
    OBJ_INVALID=3'd0, OBJ_SEALED=3'd1, OBJ_BUSY=3'd2,
    OBJ_PENDING=3'd3, OBJ_REVOKED=3'd4
  } object_state_t;
  typedef struct packed {
    logic [63:0] object_id;
    logic [63:0] object_version;
    logic [63:0] payload_length;
    logic [31:0] object_type;
    logic [31:0] flags;
    logic [31:0] policy_id;
    logic [31:0] allowed_operations;
    logic [31:0] allowed_routes;
    logic [31:0] key_policy_id;
    logic [31:0] export_policy_id;
    logic [31:0] oracle_policy_id;
    logic [255:0] payload_digest;
    logic [255:0] header_auth_tag;
  } object_header_t; // header fields excluding the first 8 bytes

  typedef struct packed {
    logic valid;
    object_state_t state;
    logic [63:0] object_id;
    logic [63:0] object_version;
    logic [31:0] header_addr;
    logic [31:0] payload_addr;
    logic [31:0] payload_bytes;
    logic [31:0] policy_id;
    logic [31:0] owner_domain;
    logic [1:0] classification;
  } object_entry_t;

  typedef struct packed {
    logic [15:0] job_id;
    logic [63:0] object_id;
    logic [63:0] object_version;
    logic [31:0] src_addr;
    logic [31:0] dst_addr;
    logic [31:0] length_bytes;
    logic [31:0] operation;
    route_t route;
    logic [31:0] key_policy_id;
    logic [1:0] src_label;
    logic [1:0] dst_label;
    logic require_auth;
    logic export_allowed;
    logic require_commit;
  } execution_plan_t;
endpackage
