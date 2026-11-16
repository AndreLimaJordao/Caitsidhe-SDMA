"""Run self-checking tests on actual Spinal-generated Verilog with Icarus.

Usage: python sim/run.py [--iverilog /path/to/iverilog] [--vvp /path/to/vvp]
Requires RTL from: sbt "runMain sdma.Generate"
"""
import argparse
from pathlib import Path
import re
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "sim" / "build"


def run():
    parser = argparse.ArgumentParser()
    parser.add_argument("--iverilog", default=shutil.which("iverilog"))
    parser.add_argument("--vvp", default=shutil.which("vvp"))
    args = parser.parse_args()
    if not args.iverilog or not args.vvp:
        parser.error("install Icarus or provide --iverilog and --vvp")
    BUILD.mkdir(exist_ok=True)
    for name, bench in (("SdmaTop", "sdma"), ("CoreFirewall", "firewall")):
        rtl = ROOT / "generated" / f"{name}.v"
        ports = re.findall(r"^\s*(input|output)\s+(?:wire|reg)\s*(\[[^\]]+\])?\s*(\w+)", rtl.read_text(), re.M)
        assert ports, f"No ports found in {rtl}"
        declarations = []
        initializers = []
        for direction, width, port in ports:
            declarations.append(f"{'reg' if direction == 'input' else 'wire'} {width} {port};")
            if direction == "input":
                initializers.append(f"{port} = 0;")
        declarations.append(f"{name} dut (" + ",".join(f".{p}({p})" for _, _, p in ports) + ");")
        (BUILD / f"{bench}_ports.svh").write_text("\n".join(declarations))
        (BUILD / f"{bench}_init.svh").write_text("\n".join(initializers))
        binary = BUILD / f"tb_{bench}.vvp"
        subprocess.run([args.iverilog, "-g2012", "-Wall", "-s", f"tb_{bench}",
                        "-I", str(BUILD), "-o", str(binary), str(rtl),
                        str(ROOT / "sim" / f"tb_{bench}.sv")], check=True)
        subprocess.run([args.vvp, str(binary)], check=True)
    subsystem = ROOT / "generated" / "SecureMemorySubsystem.v"
    if subsystem.exists():
        subprocess.run([args.iverilog, "-g2012", "-Wall", "-s", "SecureMemorySubsystem", "-tnull",
                        str(ROOT / "generated" / "SdmaTop.v"),
                        str(ROOT / "generated" / "CoreFirewall.v"), str(subsystem)], check=True)
        print("PASS: Icarus elaboration of the LiteX subsystem and generated Spinal RTL")


if __name__ == "__main__":
    run()
