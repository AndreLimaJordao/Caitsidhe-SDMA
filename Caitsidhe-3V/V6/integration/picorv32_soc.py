"""Simulation-only LiteX/Migen SoC executing real RV32I firmware.

The exported probe is a trusted testbench memory port, NEVER a CPU mapping.
Do not instantiate this debug-equipped top in a production SoC.
"""
import argparse
from pathlib import Path
import sys

from migen import (Cat, ClockDomain, ClockSignal, Constant, If, Instance,
                   Module, ResetSignal, Signal, Case)
from litex.gen.fhdl import verilog
from litex.gen import LiteXModule
from litex.soc.interconnect.axi import (
    AXILiteInterface, AXILiteDecoder, AXILiteSRAM, AXILite2AXI,
)

from litex_sdma import SecureMemorySubsystem
from sim_axi_ram import SingleBeatAxiRAM

ROOT = Path(__file__).resolve().parents[1]


class SimControl(LiteXModule):
    def __init__(self, read_faults, write_faults, irq, cycles, error_only=False):
        self.bus = bus = AXILiteInterface()
        self.console_valid = Signal()
        self.console_data = Signal(8)
        self.finished = Signal()
        self.result = Signal(32)
        self.checkpoint_valid = Signal()
        self.checkpoint_tag = Signal(32)
        aw_pending, w_pending, b_valid, r_valid = (Signal() for _ in range(4))
        aw_addr, w_data, r_data = (Signal(32) for _ in range(3))
        w_strb = Signal(4)
        b_resp, r_resp = Signal(2), Signal(2)
        self.comb += [
            bus.aw.ready.eq(~aw_pending & ~b_valid), bus.w.ready.eq(~w_pending & ~b_valid),
            bus.b.valid.eq(b_valid), bus.b.resp.eq(b_resp),
            bus.ar.ready.eq(~r_valid), bus.r.valid.eq(r_valid),
            bus.r.data.eq(r_data), bus.r.resp.eq(r_resp),
        ]
        self.sync += [
            self.console_valid.eq(0),
            self.checkpoint_valid.eq(0),
            If(bus.aw.valid & bus.aw.ready, aw_pending.eq(1), aw_addr.eq(bus.aw.addr)),
            If(bus.w.valid & bus.w.ready, w_pending.eq(1), w_data.eq(bus.w.data), w_strb.eq(bus.w.strb)),
            If(bus.b.valid & bus.b.ready, b_valid.eq(0)),
            If(aw_pending & w_pending & ~b_valid,
                aw_pending.eq(0), w_pending.eq(0), b_valid.eq(1), b_resp.eq(2),
                *([] if error_only else [Case(aw_addr[:8], {
                    0: [b_resp.eq(0), If(w_strb[0], self.console_valid.eq(1), self.console_data.eq(w_data[:8]))],
                    4: [If(w_strb == 15, b_resp.eq(0), self.finished.eq(1), self.result.eq(w_data))],
                    24: [If(w_strb == 15, b_resp.eq(0), self.checkpoint_valid.eq(1), self.checkpoint_tag.eq(w_data))],
                })])
            ),
            If(bus.r.valid & bus.r.ready, r_valid.eq(0)),
            If(bus.ar.valid & bus.ar.ready,
                r_valid.eq(1), r_data.eq(0), r_resp.eq(2),
                *([] if error_only else [Case(bus.ar.addr[:8], {
                    8: [r_resp.eq(0), r_data.eq(read_faults)],
                    12: [r_resp.eq(0), r_data.eq(write_faults)],
                    16: [r_resp.eq(0), r_data.eq(irq)],
                    20: [r_resp.eq(0), r_data.eq(cycles)],
                })])
            ),
        ]


class PicoCaitsidheSoC(LiteXModule):
    def __init__(self, platform, firmware_words):
        self.cpu = cpu = AXILiteInterface()
        self.trap = Signal()
        self.secure_memory = secure = SecureMemorySubsystem(platform)
        platform.add_source(str(ROOT / "third_party" / "picorv32" / "picorv32.v"))
        self.specials += Instance(
            "picorv32_axi",
            p_PROGADDR_RESET=0, p_STACKADDR=0x10000, p_ENABLE_COUNTERS=0,
            p_ENABLE_IRQ=0, p_REGS_INIT_ZERO=1, p_BARREL_SHIFTER=1,
            i_clk=ClockSignal(), i_resetn=~ResetSignal(), o_trap=self.trap,
            o_mem_axi_awvalid=cpu.aw.valid, i_mem_axi_awready=cpu.aw.ready,
            o_mem_axi_awaddr=cpu.aw.addr, o_mem_axi_awprot=cpu.aw.prot,
            o_mem_axi_wvalid=cpu.w.valid, i_mem_axi_wready=cpu.w.ready,
            o_mem_axi_wdata=cpu.w.data, o_mem_axi_wstrb=cpu.w.strb,
            i_mem_axi_bvalid=cpu.b.valid, o_mem_axi_bready=cpu.b.ready,
            o_mem_axi_arvalid=cpu.ar.valid, i_mem_axi_arready=cpu.ar.ready,
            o_mem_axi_araddr=cpu.ar.addr, o_mem_axi_arprot=cpu.ar.prot,
            i_mem_axi_rvalid=cpu.r.valid, o_mem_axi_rready=cpu.r.ready,
            i_mem_axi_rdata=cpu.r.data,
            i_pcpi_wr=0, i_pcpi_rd=Constant(0, 32), i_pcpi_wait=0, i_pcpi_ready=0,
            i_irq=Cat(secure.irq, Constant(0, 31)),
        )

        self.cycles = Signal(32)
        self.read_faults, self.write_faults = Signal(32), Signal(32)
        self.dma_reads, self.dma_writes = Signal(32), Signal(32)
        self.sync += [
            self.cycles.eq(self.cycles + 1),
            If(cpu.r.valid & cpu.r.ready & (cpu.r.resp != 0), self.read_faults.eq(self.read_faults + 1)),
            If(cpu.b.valid & cpu.b.ready & (cpu.b.resp != 0), self.write_faults.eq(self.write_faults + 1)),
            If(secure.sdma.memory.ar.valid & secure.sdma.memory.ar.ready, self.dma_reads.eq(self.dma_reads + 1)),
            If(secure.sdma.memory.aw.valid & secure.sdma.memory.aw.ready, self.dma_writes.eq(self.dma_writes + 1)),
        ]
        self.sim_control = sim = SimControl(self.read_faults, self.write_faults, secure.irq, self.cycles)
        self.error_slave = error = SimControl(self.read_faults, self.write_faults, secure.irq, self.cycles, error_only=True)
        self.boot = AXILiteSRAM(0x10000, init=firmware_words, name="boot_memory")
        self.cpu_ram = cpu_ram = AXILiteInterface()
        self.cpu_ram_bridge = AXILite2AXI(cpu_ram, secure.core_memory)

        boot_match = lambda a: a < (0x10000 >> 2)
        control_match = lambda a: (a >= (0x20000000 >> 2)) & (a < (0x20000100 >> 2))
        sim_match = lambda a: (a >= (0x20000100 >> 2)) & (a < (0x20000200 >> 2))
        ram_match = lambda a: (a >= (0x40000000 >> 2)) & (a < (0x40020000 >> 2))
        default_match = lambda a: ~(boot_match(a) | control_match(a) | sim_match(a) | ram_match(a))
        self.cpu_decoder = AXILiteDecoder(cpu, [
            (boot_match, self.boot.bus), (control_match, secure.control),
            (sim_match, sim.bus), (ram_match, cpu_ram), (default_match, error.bus),
        ])

        # A trusted simulation fixture provisions the payloads before CPU reset is released.
        image = [0xbad0bad0] * (0x20000 // 4)
        for i in range(64):
            image[i] = 0x12340000 + i
            image[0x10000 // 4 + i] = 0xdead0000 + i
            image[0x10100 // 4 + i] = 0xca110000 + i
        self.ram = SingleBeatAxiRAM(0x40000000, 0x20000, image)
        self.comb += secure.memory.connect(self.ram.bus)

        # Testbench-only observation; deliberately absent from the CPU's address decoder.
        probe = self.ram.mem.get_port(async_read=True)
        self.specials += probe
        self.probe_addr, self.probe_data = Signal(15), Signal(32)
        self.comb += [probe.adr.eq(self.probe_addr), self.probe_data.eq(probe.dat_r)]
        self.core_read_valid, self.core_write_valid = Signal(), Signal()
        self.core_read_addr, self.core_write_addr = Signal(32), Signal(32)
        self.comb += [
            self.core_read_valid.eq(secure.firewall.ram.ar.valid & secure.firewall.ram.ar.ready),
            self.core_read_addr.eq(secure.firewall.ram.ar.addr),
            self.core_write_valid.eq(secure.firewall.ram.aw.valid & secure.firewall.ram.aw.ready),
            self.core_write_addr.eq(secure.firewall.ram.aw.addr),
        ]
        self.finished, self.result = sim.finished, sim.result
        self.console_valid, self.console_data = sim.console_valid, sim.console_data
        self.irq = secure.irq
        self.checkpoint_valid, self.checkpoint_tag = sim.checkpoint_valid, sim.checkpoint_tag
        self.cpu_request_addr, self.cpu_request_valid = Signal(32), Signal()
        self.cpu_response_valid = Signal()
        self.comb += [self.cpu_request_addr.eq(cpu.ar.addr),
                      self.cpu_request_valid.eq(cpu.ar.valid),
                      self.cpu_response_valid.eq(cpu.r.valid)]
        self.dma_response_fire, self.dma_response_last = Signal(), Signal()
        self.dma_response_id, self.dma_response_resp = Signal(), Signal(2)
        self.comb += [
            self.dma_response_fire.eq(secure.sdma.memory.r.valid & secure.sdma.memory.r.ready),
            self.dma_response_last.eq(secure.sdma.memory.r.last),
            self.dma_response_id.eq(secure.sdma.memory.r.id),
            self.dma_response_resp.eq(secure.sdma.memory.r.resp),
        ]
        self.ram_ar_valid, self.ram_ar_ready, self.ram_r_valid, self.ram_r_ready = (Signal() for _ in range(4))
        self.core_r_valid, self.core_r_ready = Signal(), Signal()
        self.ram_ar_addr, self.arbiter_read_grant = Signal(32), Signal()
        self.core_out_ar_valid, self.core_out_ar_ready = Signal(), Signal()
        self.comb += [self.ram_ar_valid.eq(self.ram.bus.ar.valid), self.ram_ar_ready.eq(self.ram.bus.ar.ready),
                      self.ram_r_valid.eq(self.ram.bus.r.valid), self.ram_r_ready.eq(self.ram.bus.r.ready),
                      self.core_r_valid.eq(secure.core_memory.r.valid), self.core_r_ready.eq(secure.core_memory.r.ready),
                      self.ram_ar_addr.eq(self.ram.bus.ar.addr), self.arbiter_read_grant.eq(secure.arbiter.rr_read.grant),
                      self.core_out_ar_valid.eq(secure.firewall.ram.ar.valid), self.core_out_ar_ready.eq(secure.firewall.ram.ar.ready)]


class Platform:
    def __init__(self):
        self.sources = []

    def add_source(self, path):
        path = Path(path)
        if not path.is_file():
            raise FileNotFoundError(path)
        self.sources.append(path)


def generate(firmware, output_dir):
    data = Path(firmware).read_bytes()
    if len(data) > 0xf000:
        raise ValueError("firmware is too large for boot SRAM plus stack")
    data += bytes((-len(data)) % 4)
    words = [int.from_bytes(data[i:i+4], "little") for i in range(0, len(data), 4)]
    # Pad boot SRAM to deterministic data for BSS/stack and readmemh bounds.
    words += [0] * (0x10000 // 4 - len(words))
    top = Module()
    top.clock_domains.cd_sys = ClockDomain("sys")
    platform = Platform()
    top.submodules.soc = soc = PicoCaitsidheSoC(platform, words)
    top.cd_sys.clk.name_override = "clk"
    top.cd_sys.rst.name_override = "reset"
    ios = {top.cd_sys.clk, top.cd_sys.rst}
    for name in ("trap", "cycles", "read_faults", "write_faults", "dma_reads", "dma_writes",
                 "finished", "result", "console_valid", "console_data", "irq",
                 "probe_addr", "probe_data", "core_read_valid", "core_write_valid",
                 "core_read_addr", "core_write_addr", "cpu_request_addr",
                 "cpu_request_valid", "cpu_response_valid", "dma_response_fire",
                 "dma_response_last", "dma_response_id", "dma_response_resp",
                 "ram_ar_valid", "ram_ar_ready", "ram_r_valid", "ram_r_ready", "core_r_valid", "core_r_ready",
                 "ram_ar_addr", "arbiter_read_grant", "core_out_ar_valid", "core_out_ar_ready",
                 "checkpoint_valid", "checkpoint_tag"):
        signal = getattr(soc, name)
        signal.name_override = name
        ios.add(signal)
    # LiteX's simulation lowering splits combinational groups by target, avoiding
    # spurious delta-cycle feedback in event-driven simulators with legacy Migen.
    # Use the explicit reset, not declaration initializers: initially constant grants
    # and ready signals otherwise need not trigger legacy always @(*) blocks in Icarus.
    converted = verilog.convert(top, ios=ios, name="PicoCaitsidheSoC",
                               regular_comb=False, regs_init=False)
    output_dir = Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    (output_dir / "PicoCaitsidheSoC.v").write_text("`timescale 1ns/1ps\n" + converted.main_source)
    for filename, contents in converted.data_files.items():
        (output_dir / filename).write_text(contents)
    return platform.sources


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("firmware")
    parser.add_argument("--output-dir", default=str(ROOT / "sim" / "build" / "soc"))
    args = parser.parse_args()
    generate(args.firmware, args.output_dir)
    print(f"Generated PicoCaitsidheSoC in {args.output_dir}")
