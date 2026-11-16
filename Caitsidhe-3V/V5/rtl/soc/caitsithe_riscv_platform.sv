`timescale 1ns/1ps
// CPU + AXI4-Lite master + address fabric + RAM + Caitsithe control aperture.
// The trusted processing core and provisioning are connected outside this
// module, preserving the privileged interface separation.
module caitsithe_riscv_platform #(
 parameter FIRMWARE_FILE="firmware/open_riscv/images/export.mem"
)(
 input wire clk,resetn,cpu_run,
 output wire cpu_trap,bus_fault,
 output wire cmd_valid,input wire cmd_ready,
 output wire [63:0] cmd_object_id,output wire [31:0] cmd_operation,cmd_dst_addr,
 input wire job_done,job_error,job_rejected,result_published,
 input wire [31:0] result_length,
 output wire sim_done,sim_pass,
 output wire [31:0] sim_stage,sim_status,sim_length,sim_rc
);
 wire mem_valid,mem_instr,mem_ready;
 wire [31:0] mem_addr,mem_wdata,mem_rdata;wire [3:0] mem_wstrb;
 wire awvalid,awready,wvalid,wready,bvalid,bready,arvalid,arready,rvalid,rready;
 wire [31:0] awaddr,wdata,araddr,rdata;wire [3:0] wstrb;wire [1:0] bresp,rresp;
 picorv32 #(.PROGADDR_RESET(32'h10000),.STACKADDR(32'h20000),
  .ENABLE_COUNTERS(0),.ENABLE_COUNTERS64(0),.ENABLE_IRQ(0),
  .COMPRESSED_ISA(0),.ENABLE_MUL(0),.ENABLE_DIV(0),.BARREL_SHIFTER(1)) cpu(
  .clk(clk),.resetn(resetn && cpu_run && !bus_fault),.trap(cpu_trap),
  .mem_valid(mem_valid),.mem_instr(mem_instr),.mem_ready(mem_ready),
  .mem_addr(mem_addr),.mem_wdata(mem_wdata),.mem_wstrb(mem_wstrb),.mem_rdata(mem_rdata),
  .mem_la_read(),.mem_la_write(),.mem_la_addr(),.mem_la_wdata(),.mem_la_wstrb(),
  .pcpi_valid(),.pcpi_insn(),.pcpi_rs1(),.pcpi_rs2(),
  .pcpi_wr(1'b0),.pcpi_rd(32'd0),.pcpi_wait(1'b0),.pcpi_ready(1'b0),
  .irq(32'd0),.eoi(),.trace_valid(),.trace_data());
 picorv32_axi_master master(
  .clk(clk),.resetn(resetn && cpu_run),
  .mem_valid(mem_valid),.mem_addr(mem_addr),.mem_wdata(mem_wdata),.mem_wstrb(mem_wstrb),
  .mem_ready(mem_ready),.mem_rdata(mem_rdata),.fault(bus_fault),
  .awaddr(awaddr),.awvalid(awvalid),.awready(awready),
  .wdata(wdata),.wstrb(wstrb),.wvalid(wvalid),.wready(wready),
  .bresp(bresp),.bvalid(bvalid),.bready(bready),
  .araddr(araddr),.arvalid(arvalid),.arready(arready),
  .rdata(rdata),.rresp(rresp),.rvalid(rvalid),.rready(rready));
 caitsithe_axi_memory #(.FIRMWARE_FILE(FIRMWARE_FILE)) fabric(
  .clk(clk),.resetn(resetn),
  .awaddr(awaddr),.awvalid(awvalid),.awready(awready),
  .wdata(wdata),.wstrb(wstrb),.wvalid(wvalid),.wready(wready),
  .bresp(bresp),.bvalid(bvalid),.bready(bready),
  .araddr(araddr),.arvalid(arvalid),.arready(arready),
  .rdata(rdata),.rresp(rresp),.rvalid(rvalid),.rready(rready),
  .cmd_valid(cmd_valid),.cmd_ready(cmd_ready),.cmd_object_id(cmd_object_id),
  .cmd_operation(cmd_operation),.cmd_dst_addr(cmd_dst_addr),
  .job_done(job_done),.job_error(job_error),.job_rejected(job_rejected),
  .result_published(result_published),.result_length(result_length),
  .sim_done(sim_done),.sim_pass(sim_pass),.sim_stage(sim_stage),
  .sim_status(sim_status),.sim_length(sim_length),.sim_rc(sim_rc));
endmodule
