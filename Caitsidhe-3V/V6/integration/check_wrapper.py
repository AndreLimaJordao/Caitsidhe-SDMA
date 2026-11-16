"""Elaborate wrappers and check every generated RTL port and width against Migen."""
import re
from pathlib import Path
from migen import ClockDomain, Module, Signal
from migen.fhdl import verilog
from litex_sdma import SecureDMA, SecureMemoryFirewall, SecureMemorySubsystem, _ports

ROOT = Path(__file__).resolve().parents[1]


def export_ports(design, ports):
    ios = {design.cd_sys.clk, design.cd_sys.rst}
    design.cd_sys.clk.name_override = "clk"
    design.cd_sys.rst.name_override = "reset"
    for name, signal in ports.items():
        if isinstance(signal, Signal):
            signal.name_override = name.removeprefix("i_").removeprefix("o_")
            ios.add(signal)
    return ios


class Platform:
    def add_source(self, path):
        assert Path(path).is_file(), path


for cls, name in ((SecureDMA, "SdmaTop"), (SecureMemoryFirewall, "CoreFirewall")):
    wrapper = cls(Platform())
    design = Module()
    design.clock_domains.cd_sys = ClockDomain("sys")
    design.submodules.unit = wrapper
    fragment = design.get_fragment()
    instances = [item for item in fragment.specials if getattr(item, "of", None) == name]
    assert len(instances) == 1
    instance = instances[0]
    ports = {}
    for direction, width, port in re.findall(
        r"^\s*(input|output)\s+(?:wire|reg)\s*(\[[^\]]+\])?\s*(\w+)",
        (ROOT / "generated" / f"{name}.v").read_text(), re.M
    ):
        bits = int(width.strip("[]").split(":")[0]) + 1 if width else 1
        ports[port] = (direction, bits)
    connections = {item.name: item for item in instance.items if hasattr(item, "expr")}
    assert ports.keys() == connections.keys(), (ports.keys() ^ connections.keys())
    for port, (direction, width) in ports.items():
        connection = connections[port]
        assert len(connection.expr) == width, (port, len(connection.expr), width)
        assert connection.__class__.__name__.lower() == direction, (port, direction)
    ios = export_ports(design, {item.name: item.expr for item in connections.values()})
    output = verilog.convert(fragment, ios=ios, name=f"{name}LiteXWrapper")
    (ROOT / "generated" / f"{name}LiteXWrapper.v").write_text(str(output))
    print(f"PASS: {name} LiteX elaboration; {len(ports)} RTL ports match widths and directions")

design = Module()
design.clock_domains.cd_sys = ClockDomain("sys")
design.submodules.memory_subsystem = SecureMemorySubsystem(Platform())
unit = design.memory_subsystem
ios = export_ports(design, {
    **_ports("io_ctrl", unit.control, master=False, lite=True),
    **_ports("io_core", unit.core_memory, master=False),
    **_ports("io_mem", unit.memory, master=True),
    "o_io_irq": unit.irq,
})
output = verilog.convert(design, ios=ios, name="SecureMemorySubsystem")
(ROOT / "generated" / "SecureMemorySubsystem.v").write_text(str(output))
print("PASS: LiteX subsystem elaboration (Core -> firewall -> arbiter <- SDMA -> RAM)")
