"""Build C examples and run a real PicoRV32 + LiteX + Caitsidhe RTL simulation.

Requires generated/SdmaTop.v and generated/CoreFirewall.v, Clang/LLD, llvm-objcopy,
Icarus and the Python dependencies in integration/requirements.txt.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import threading

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "integration"))
from picorv32_soc import generate

EXAMPLES = {"public_copy": 1, "private_xor": 2, "policy_denials": 3,
            "async_poll": 4, "firewall_probe": 5}


def tool(name, directory=None):
    candidate = Path(directory) / (name + (".exe" if os.name == "nt" else "")) if directory else None
    found = str(candidate) if candidate and candidate.is_file() else shutil.which(name)
    if not found:
        raise SystemExit(f"Missing tool: {name}; provide its directory or add it to PATH")
    return str(Path(found).resolve())


def checked(command, **kwargs):
    return subprocess.run([str(arg) for arg in command], check=True, **kwargs)


def simulate(command, output, timeout, live=False, step=False):
    if not live:
        try:
            run = subprocess.run(command, cwd=output, text=True, capture_output=True, timeout=timeout)
        except subprocess.TimeoutExpired as exc:
            def as_text(value):
                return value.decode(errors="replace") if isinstance(value, bytes) else (value or "")
            transcript = as_text(exc.stdout) + as_text(exc.stderr)
            (output / "run.log").write_text(transcript)
            print(transcript, end="", flush=True)
            raise
        transcript = run.stdout + run.stderr
        (output / "run.log").write_text(transcript)
        print(transcript, end="", flush=True)
        run.check_returncode()
        return transcript
    # In live mode the simulator inherits stdin, so $fgets can wait for Enter.
    # A timer bounds batch runs even if stdout stops producing complete lines.
    expired = threading.Event()
    with subprocess.Popen(command, cwd=output, text=True, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, bufsize=1) as process:
        def stop():
            expired.set()
            process.kill()
        timer = None if step else threading.Timer(timeout, stop)
        if timer is not None:
            timer.start()
        parts = []
        try:
            with (output / "run.log").open("w") as log:
                for line in process.stdout:
                    parts.append(line)
                    print(line, end="", flush=True)
                    log.write(line)
                    log.flush()
            process.wait()
        except BaseException:
            process.kill()
            process.wait()
            raise
        finally:
            if timer is not None:
                timer.cancel()
        if expired.is_set():
            raise TimeoutError(f"simulation exceeded {timeout}s; see {output / 'run.log'}")
        if process.returncode:
            raise subprocess.CalledProcessError(process.returncode, command)
        return "".join(parts)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--llvm-bin", help="directory with clang, ld.lld, llvm-objcopy")
    parser.add_argument("--iverilog-bin", help="directory with iverilog and vvp")
    parser.add_argument("--host-cc", help="optional native C compiler: run the C API unit tests too")
    parser.add_argument("--timeout", type=int, default=120, help="wall time limit per RTL simulation")
    parser.add_argument("--trace", action="store_true", help="print boot/progress bus trace for debugging")
    parser.add_argument("--dump", action="store_true", help="dump all object slots before/after execution and at checkpoints")
    parser.add_argument("--live", action="store_true", help="stream firmware/observer output while running")
    parser.add_argument("--step", action="store_true", help="wait for Enter after snapshots; implies --dump --live")
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("--example", choices=list(EXAMPLES), action="append", help="default: all examples")
    selection.add_argument("--source", type=Path, help="compile your own C main; generic safety monitors, no fixture payload assertions")
    args = parser.parse_args()
    if args.step:
        args.dump = args.live = True
    if args.source is not None and not args.source.is_file():
        parser.error(f"C source does not exist: {args.source}")
    clang, objcopy = tool("clang", args.llvm_bin), tool("llvm-objcopy", args.llvm_bin)
    ar = tool("llvm-ar", args.llvm_bin)
    iverilog, vvp = tool("iverilog", args.iverilog_bin), tool("vvp", args.iverilog_bin)
    build = ROOT / "sim" / "build" / "soc"
    build.mkdir(parents=True, exist_ok=True)
    if args.host_cc:
        native = build / ("test_caitsidhe.exe" if os.name == "nt" else "test_caitsidhe")
        checked([args.host_cc, "-std=c11", "-Wall", "-Wextra", "-Werror", "-pedantic",
                 "-I", ROOT / "software/include", ROOT / "software/src/caitsidhe.c",
                 ROOT / "software/tests/test_caitsidhe.c", "-o", native])
        checked([native])
    cflags = ["--target=riscv32-unknown-elf", "-march=rv32i", "-mabi=ilp32", "-std=c11",
              "-Os", "-g", "-ffreestanding", "-fno-builtin", "-fno-stack-protector",
              "-ffunction-sections", "-fdata-sections", "-Wall", "-Wextra", "-Werror"]
    library_object, library = build / "caitsidhe.o", build / "libcaitsidhe.a"
    checked([clang, *cflags, "-I", ROOT / "software/include", "-c",
             ROOT / "software/src/caitsidhe.c", "-o", library_object])
    checked([ar, "rcs", library, library_object])
    results = []
    (build / "results.json").write_text("[]\n")
    programs = [(name, EXAMPLES[name], ROOT / "software/examples" / f"{name}.c")
                for name in args.example or EXAMPLES] if args.source is None else [("custom", 0, args.source.resolve())]
    for example, example_id, source in programs:
        output = build / example
        output.mkdir(exist_ok=True)
        source_copy = output / "source.c"
        source_copy.write_bytes(source.read_bytes())
        print(f"\n[BUILD] {source.name} -> PicoRV32 RV32I", flush=True)
        elf, binary = output / "firmware.elf", output / "firmware.bin"
        command = [clang, *cflags, "-nostdlib", "-fuse-ld=lld",
                   "-I", ROOT / "software/include", "-I", ROOT / "software/platform",
                   ROOT / "software/platform/start.S", ROOT / "software/platform/demo_platform.c",
                   ROOT / "software/platform/runtime.c",
                   "-I", source.parent, source_copy, library,
                   "-Wl,-T," + str(ROOT / "software/platform/linker.ld"),
                   "-Wl,-Map," + str(output / "firmware.map"), "-Wl,--gc-sections", "-o", elf]
        checked(command)
        checked([objcopy, "-O", "binary", elf, binary])
        sources = generate(binary, output)
        simulation = output / "soc.vvp"
        checked([iverilog, "-g2012", "-s", "tb_soc", "-o", simulation,
                 output / "PicoCaitsidheSoC.v", *sources, ROOT / "sim/soc/tb_soc.sv"])
        runtime_args = [str(simulation), f"+example={example_id}"]
        for enabled, flag in ((args.trace, "+trace"), (args.dump, "+dump"), (args.step, "+step")):
            if enabled:
                runtime_args.append(flag)
        transcript = simulate([vvp] + (["-v"] if args.trace else []) + runtime_args,
                              output, args.timeout, args.live, args.step)
        if "PASS SoC example" not in transcript:
            raise RuntimeError(f"Simulation ended without success: {example}")
        results.append({"example": example, "firmware_bytes": binary.stat().st_size,
                        "source": str(source), "source_sha256": hashlib.sha256(source_copy.read_bytes()).hexdigest(),
                        "result": "PASS", "log": str(output / "run.log")})
        if args.dump:
            from memory_report import write_report
            write_report(output / "memory.csv")
            print(f"[DUMP] {output / 'memory.csv'}\n[DIFF] {output / 'memory_diff.txt'}", flush=True)
        (build / "results.json").write_text(json.dumps(results, indent=2))
    (build / "results.json").write_text(json.dumps(results, indent=2))
    print(f"PASS: {len(results)} C firmware examples executed on PicoRV32 RTL")


if __name__ == "__main__":
    main()
