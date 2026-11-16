// OBJECT_AUTH functional SHA-256 / HMAC-SHA-256 reference datapath.
// Fixed 32-byte key; SOF header message is the first 96 bytes.
// This combinational implementation is deliberately NOT optimized for FPGA timing.
// Input bytes are indexed from the LSB upward; output tag is conventional SHA byte order.
module hmac_sha256 (
    input  wire [255:0] key_bytes,
    input  wire [767:0] message_bytes,
    output wire [255:0] tag_bytes
);
  localparam [2047:0] K = {
    32'h428a2f98,32'h71374491,32'hb5c0fbcf,32'he9b5dba5,
    32'h3956c25b,32'h59f111f1,32'h923f82a4,32'hab1c5ed5,
    32'hd807aa98,32'h12835b01,32'h243185be,32'h550c7dc3,
    32'h72be5d74,32'h80deb1fe,32'h9bdc06a7,32'hc19bf174,
    32'he49b69c1,32'hefbe4786,32'h0fc19dc6,32'h240ca1cc,
    32'h2de92c6f,32'h4a7484aa,32'h5cb0a9dc,32'h76f988da,
    32'h983e5152,32'ha831c66d,32'hb00327c8,32'hbf597fc7,
    32'hc6e00bf3,32'hd5a79147,32'h06ca6351,32'h14292967,
    32'h27b70a85,32'h2e1b2138,32'h4d2c6dfc,32'h53380d13,
    32'h650a7354,32'h766a0abb,32'h81c2c92e,32'h92722c85,
    32'ha2bfe8a1,32'ha81a664b,32'hc24b8b70,32'hc76c51a3,
    32'hd192e819,32'hd6990624,32'hf40e3585,32'h106aa070,
    32'h19a4c116,32'h1e376c08,32'h2748774c,32'h34b0bcb5,
    32'h391c0cb3,32'h4ed8aa4a,32'h5b9cca4f,32'h682e6ff3,
    32'h748f82ee,32'h78a5636f,32'h84c87814,32'h8cc70208,
    32'h90befffa,32'ha4506ceb,32'hbef9a3f7,32'hc67178f2
  };
  localparam [255:0] IV = {
    32'h6a09e667,32'hbb67ae85,32'h3c6ef372,32'ha54ff53a,
    32'h510e527f,32'h9b05688c,32'h1f83d9ab,32'h5be0cd19
  };
  function automatic [31:0] rotr(input [31:0] x, input integer n);
    rotr = (x >> n) | (x << (32-n));
  endfunction
  function automatic [255:0] compress(input [255:0] h, input [511:0] blk);
    reg [31:0] w [0:63];
    reg [31:0] a,b,c,d,e,f,g,hh,t1,t2;
    integer i;
    begin
      for (i=0;i<16;i=i+1) w[i]=blk[511-32*i -:32];
      for (i=16;i<64;i=i+1)
        w[i]=(rotr(w[i-2],17)^rotr(w[i-2],19)^(w[i-2]>>10)) + w[i-7]
             +(rotr(w[i-15],7)^rotr(w[i-15],18)^(w[i-15]>>3)) + w[i-16];
      a=h[255:224]; b=h[223:192]; c=h[191:160]; d=h[159:128];
      e=h[127:96]; f=h[95:64]; g=h[63:32]; hh=h[31:0];
      for (i=0;i<64;i=i+1) begin
        t1=hh+(rotr(e,6)^rotr(e,11)^rotr(e,25))+((e&f)^(~e&g))
           +K[2047-32*i -:32]+w[i];
        t2=(rotr(a,2)^rotr(a,13)^rotr(a,22))+((a&b)^(a&c)^(b&c));
        hh=g; g=f; f=e; e=d+t1; d=c; c=b; b=a; a=t1+t2;
      end
      compress={h[255:224]+a,h[223:192]+b,h[191:160]+c,h[159:128]+d,
                h[127:96]+e,h[95:64]+f,h[63:32]+g,h[31:0]+hh};
    end
  endfunction
  reg [511:0] inner_key, outer_key, msg_a, msg_b, digest_msg;
  reg [255:0] inner_digest, outer_digest;
  reg [255:0] h1,h2;
  integer i;
  always @* begin
    inner_key='0; outer_key='0; msg_a='0; msg_b='0; digest_msg='0;
    for (i=0;i<64;i=i+1) begin
      inner_key[511-i*8 -:8] = (i<32 ? key_bytes[(i%32)*8 +:8] : 8'h00) ^ 8'h36;
      outer_key[511-i*8 -:8] = (i<32 ? key_bytes[(i%32)*8 +:8] : 8'h00) ^ 8'h5c;
    end
    for (i=0;i<64;i=i+1) msg_a[511-i*8 -:8]=message_bytes[i*8 +:8];
    for (i=0;i<32;i=i+1) msg_b[511-i*8 -:8]=message_bytes[(i+64)*8 +:8];
    msg_b[511-32*8 -:8]=8'h80;
    msg_b[63:0]=64'd1280; // (64+96)*8
    h1=compress(IV,inner_key);
    h2=compress(h1,msg_a);
    inner_digest=compress(h2,msg_b);
    for (i=0;i<32;i=i+1)
      digest_msg[511-i*8 -:8]=inner_digest[255-i*8 -:8];
    digest_msg[511-32*8 -:8]=8'h80;
    digest_msg[63:0]=64'd768; // (64+32)*8
    outer_digest=compress(compress(IV,outer_key),digest_msg);
  end
  genvar n;
  generate for (n=0;n<32;n=n+1) begin: byte_out
    assign tag_bytes[n*8 +:8]=outer_digest[255-n*8 -:8];
  end endgenerate
endmodule
