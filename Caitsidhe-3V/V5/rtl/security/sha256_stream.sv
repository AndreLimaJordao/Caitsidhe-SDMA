// OBJECT_VERIFICATION: iterative SHA-256, one byte input, 64 compression rounds per block.
// Input bytes in message order, digest output in SHA-256 standard word order.
// start accepted only when idle; exactly msg_len bytes must be supplied.
// No CPU-exposed trust inputs. Intended for authenticated object payloads.
module sha256_stream (
  input wire clk, rst_n,
  input wire start,
  input wire [31:0] msg_len,
  output wire busy,
  input wire byte_valid,
  output wire byte_ready,
  input wire [7:0] byte_data,
  output reg digest_valid,
  input wire digest_ready,
  output reg [255:0] digest,
  output reg error
);
  localparam [2047:0] K = {32'h428a2f98,32'h71374491,32'hb5c0fbcf,32'he9b5dba5,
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
    32'h90befffa,32'ha4506ceb,32'hbef9a3f7,32'hc67178f2};
  localparam [255:0] IV = {
    32'h6a09e667,32'hbb67ae85,32'h3c6ef372,32'ha54ff53a,
    32'h510e527f,32'h9b05688c,32'h1f83d9ab,32'h5be0cd19
  };
  localparam [2:0] IDLE=0, RECEIVE=1, PAD=2, PREP=3, ROUND=4, DONE=5;
  reg [2:0] st;
  reg [511:0] block_data;
  reg [6:0] count;
  reg [31:0] bytes_seen, length_reg;
  reg pad_started, pad_complete, final_block;
  reg [6:0] round_idx;
  reg [31:0] h0,h1,h2,h3,h4,h5,h6,h7;
  reg [31:0] a,b,c,d,e,f,g,hh;
  reg [31:0] schedule [0:15];
  integer j;
  function automatic [31:0] rotr(input [31:0] v,input integer s);
    rotr=(v>>s)|(v<<(32-s));
  endfunction
  wire [3:0] idx = round_idx[3:0];
  wire [31:0] wt = round_idx<16 ? schedule[idx] :
     ((rotr(schedule[(idx-2)&4'hf],17)^rotr(schedule[(idx-2)&4'hf],19)^(schedule[(idx-2)&4'hf]>>10))
     + schedule[(idx-7)&4'hf]
     + (rotr(schedule[(idx-15)&4'hf],7)^rotr(schedule[(idx-15)&4'hf],18)^(schedule[(idx-15)&4'hf]>>3))
     + schedule[idx]);
  wire [31:0] t1 = hh+(rotr(e,6)^rotr(e,11)^rotr(e,25)) + ((e&f)^(~e&g))
                        + K[2047-round_idx*32 -:32] + wt;
  wire [31:0] t2 = (rotr(a,2)^rotr(a,13)^rotr(a,22))+((a&b)^(a&c)^(b&c));
  wire [31:0] na=t1+t2, nb=a,nc=b,nd=c,ne=d+t1,nf=e,ng=f,nh=g;
  wire [255:0] updated={h0+na,h1+nb,h2+nc,h3+nd,h4+ne,h5+nf,h6+ng,h7+nh};
  assign busy=(st!=IDLE);
  assign byte_ready=(st==RECEIVE) && bytes_seen<length_reg;
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st<=IDLE; block_data<=0;count<=0;bytes_seen<=0;length_reg<=0;
      pad_started<=0;pad_complete<=0;final_block<=0;round_idx<=0;
      h0<=0;h1<=0;h2<=0;h3<=0;h4<=0;h5<=0;h6<=0;h7<=0;
      a<=0;b<=0;c<=0;d<=0;e<=0;f<=0;g<=0;hh<=0;
      digest<=0;digest_valid<=0;error<=0;
      for(j=0;j<16;j=j+1) schedule[j]<=0;
    end else begin
      case (st)
        IDLE: if(start) begin
          {h0,h1,h2,h3,h4,h5,h6,h7}<=IV;
          block_data<=0; count<=0; bytes_seen<=0; length_reg<=msg_len;
          pad_started<=0;pad_complete<=0;final_block<=0;
          digest_valid<=0;error<=0;
          st<=msg_len==0 ? PAD : RECEIVE;
        end
        RECEIVE: if(byte_valid && byte_ready) begin
          block_data[511-count*8 -:8]<=byte_data;
          bytes_seen<=bytes_seen+1;
          count<=count+1;
          if (count==63) begin
            final_block<=0;
            st<=PREP;
          end else if (bytes_seen+1==length_reg) st<=PAD;
        end
        PAD: begin
          if (!pad_started) begin
            block_data[511-count*8 -:8]<=8'h80;
            count<=count+1;
            pad_started<=1;
            if (count==63) begin final_block<=0;st<=PREP;end
          end else if(count==56) begin
            block_data[63:0]<={29'd0,length_reg,3'b000}; // bit length, max 32-bit bytes
            final_block<=1;st<=PREP;
          end else if(count==64) begin
            block_data<=0;count<=0;
          end else begin
            block_data[511-count*8 -:8]<=0;
            count<=count+1;
            if(count==63) begin final_block<=0;st<=PREP;end
          end
        end
        PREP: begin
          a<=h0;b<=h1;c<=h2;d<=h3;e<=h4;f<=h5;g<=h6;hh<=h7;
          for(j=0;j<16;j=j+1) schedule[j]<=block_data[511-j*32 -:32];
          round_idx<=0;
          st<=ROUND;
        end
        ROUND: begin
          if(round_idx>=16) schedule[idx]<=wt;
          a<=na;b<=nb;c<=nc;d<=nd;e<=ne;f<=nf;g<=ng;hh<=nh;
          if(round_idx==63) begin
            {h0,h1,h2,h3,h4,h5,h6,h7}<=updated;
            block_data<=0;count<=0;
            if(final_block) begin
              digest<=updated;digest_valid<=1;st<=DONE;
            end else if(bytes_seen==length_reg) st<=PAD;
            else st<=RECEIVE;
          end else round_idx<=round_idx+1;
        end
        DONE: if(digest_valid && digest_ready) begin
          digest_valid<=0;st<=IDLE;
        end
        default: st<=IDLE;
      endcase
    end
  end
endmodule
