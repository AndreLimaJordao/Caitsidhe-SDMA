`timescale 1ns/1ps
// Educational RV32I subset: LUI, ADDI, ANDI, LW, SW, BEQ, BNE, EBREAK.
// One instruction at a time, read-only instruction ROM, data MMIO only.
// This is a *real instruction-executing core*, not a software-driven bus BFM.
// Not a general-purpose RV32I implementation; no traps, interrupts, byte/halfword loads.
module rv32_demo_core(
 input wire clk, rst_n,
 output wire bus_valid, output wire bus_write,
 output wire [31:0] bus_addr, bus_wdata,
 input wire bus_ready, input wire [31:0] bus_rdata,
 input wire bus_error,
 output reg halted, output reg fault,
 output wire [31:0] debug_pc, output wire [31:0] debug_a0
);
 reg [31:0] rom[0:63];
 reg [31:0] regs[0:31];
 reg [31:0] pc;
 reg [1:0] state;
 localparam FETCH=2'd0, EXEC=2'd1, MEM=2'd2;
 reg [31:0] insn;
 reg [31:0] pending_addr,pending_wdata;
 reg pending_write;
 reg [4:0] pending_rd;
 wire [6:0] opcode=insn[6:0];
 wire [2:0] funct3=insn[14:12];
 wire [4:0] rd=insn[11:7], rs1=insn[19:15],rs2=insn[24:20];
 wire [31:0] iimm={{20{insn[31]}},insn[31:20]};
 wire [31:0] simm={{20{insn[31]}},insn[31:25],insn[11:7]};
 wire [31:0] bimm={{19{insn[31]}},insn[31],insn[7],insn[30:25],insn[11:8],1'b0};
 assign bus_valid=(state==MEM)&&!halted;
 assign bus_write=pending_write;
 assign bus_addr=pending_addr;
 assign bus_wdata=pending_wdata;
 assign debug_pc=pc;
 assign debug_a0=regs[10];
 integer k;
 initial $readmemh("tb/fixtures/rv32_program.mem",rom);
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin
   state<=FETCH;pc<=0;insn<=0;pending_addr<=0;pending_wdata<=0;
   pending_write<=0;pending_rd<=0;halted<=0;fault<=0;
   for(k=0;k<32;k=k+1) regs[k]<=0;
  end else if(!halted) begin
   case(state)
    FETCH: begin
     if(pc[1:0]!=0 || pc>=256) begin halted<=1;fault<=1;end
     else begin insn<=rom[pc[7:2]];state<=EXEC;end
    end
    EXEC: begin
     case(opcode)
      7'h37: begin if(rd!=0) regs[rd]<={insn[31:12],12'b0};pc<=pc+4;state<=FETCH;end
      7'h13: begin
       if(funct3==3'b000) begin if(rd!=0)regs[rd]<=regs[rs1]+iimm;pc<=pc+4;state<=FETCH;end
       else if(funct3==3'b111) begin if(rd!=0)regs[rd]<=regs[rs1]&iimm;pc<=pc+4;state<=FETCH;end
       else begin halted<=1;fault<=1;end
      end
      7'h03: begin
       if(funct3!=3'b010) begin halted<=1;fault<=1;end
       else begin pending_addr<=regs[rs1]+iimm;pending_write<=0;pending_rd<=rd;state<=MEM;end
      end
      7'h23: begin
       if(funct3!=3'b010) begin halted<=1;fault<=1;end
       else begin pending_addr<=regs[rs1]+simm;pending_wdata<=regs[rs2];pending_write<=1;pending_rd<=0;state<=MEM;end
      end
      7'h63: begin
       if(funct3==3'b000) pc<=pc+((regs[rs1]==regs[rs2])?bimm:32'd4);
       else if(funct3==3'b001)pc<=pc+((regs[rs1]!=regs[rs2])?bimm:32'd4);
       else begin halted<=1;fault<=1;end
       state<=FETCH;
      end
      7'h73: begin
       if(insn==32'h00100073) halted<=1;
       else begin halted<=1;fault<=1;end
      end
      default:begin halted<=1;fault<=1;end
     endcase
    end
    MEM: if(bus_ready)begin
     if(bus_error)begin halted<=1;fault<=1;end
     else begin
      if(!pending_write && pending_rd!=0) regs[pending_rd]<=bus_rdata;
      pc<=pc+4;state<=FETCH;
     end
    end
    default:begin halted<=1;fault<=1;end
   endcase
  end
 end
endmodule
