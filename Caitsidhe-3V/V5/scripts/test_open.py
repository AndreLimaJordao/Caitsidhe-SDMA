#!/usr/bin/env python3
"""License-independent Caitsithe tests using Icarus/VVP and a host C compiler."""
import argparse
import concurrent.futures
import os
import re
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
TESTS = {
    'axi_master': ('tb_axi_master', [
        'rtl/soc/picorv32_axi_master.sv', 'tb/soc/tb_axi_master.sv'], 'PASS MASTER:'),
    'axi_fabric': ('tb_axi_fabric', [
        'rtl/cpu/caitsithe_mmio.sv', 'rtl/axi/caitsithe_axi_lite.sv',
        'rtl/soc/caitsithe_axi_memory.sv', 'tb/soc/tb_axi_fabric.sv'], 'PASS FABRIC:'),
    'axi_lite': ('tb_caitsithe_axi_lite', [
        'rtl/cpu/caitsithe_mmio.sv', 'rtl/axi/caitsithe_axi_lite.sv',
        'tb/axi_lite/tb_caitsithe_axi_lite.sv'], 'PASS AXI_LITE:'),
    'axi_export': ('tb_caitsithe_axi_export', [
        '-f', 'scripts/caitsithe_sources.f', 'rtl/cpu/caitsithe_mmio.sv',
        'rtl/axi/caitsithe_axi_lite.sv', 'tb/axi_lite/tb_caitsithe_axi_export.sv'],
        'PASS: AXI_LITE integrated AXI status/length'),
    'tagged_export': ('tb_caitsithe_top', [
        '-f', 'scripts/caitsithe_sources.f', 'tb/tb_caitsithe_top.sv'],
        'PASS: TAGGED_EXPORT tag-RAM-backed top forbidden route'),
    'rv32_export': ('tb_rv32_export', [
        '-f', 'scripts/caitsithe_sources.f', 'rtl/cpu/rv32_demo_core.sv',
        'rtl/cpu/caitsithe_mmio.sv', 'tb/tb_rv32_export.sv'],
        'PASS: RV32_EXPORT CPU observes commit status/length'),
    'aead': ('tb_aead', [
        'legacy/chacha20_core.v', 'rtl/operators/poly1305_stream.sv',
        'rtl/operators/aead_buffered.sv', 'tb/tb_aead.sv'],
        'PASS: AEAD invalid tag prevents plaintext release'),
}
SOC_CASES = {'soc_export': 0, 'soc_tampered': 1, 'soc_bad_tag': 2, 'soc_private_read': 3}
SOC_MARKERS = {
    'soc_export': 'PASS SOC: ciphertext, tag, nonce, RAM startup/strobes and protected publication',
    'soc_tampered': 'PASS SOC: CPU C driver observes rejection of tampered object',
    'soc_bad_tag': 'PASS SOC: CPU C driver observes tag-classification failure',
    'soc_private_read': 'PASS SOC: private-memory address receives DECERR',
}
for soc_name in SOC_CASES:
    TESTS[soc_name] = ('tb_caitsithe_soc', [
        '-f', 'scripts/open_soc_sources.f', 'tb/soc/tb_caitsithe_soc.sv'], SOC_MARKERS[soc_name])


def executable(name):
    located = shutil.which(name)
    if located:
        return str(Path(located).resolve())
    path = Path(name)
    if path.is_file():
        return str(path.resolve())
    raise RuntimeError(f'Tool not found: {name}. Install it or supply its full path.')


def run(command, log, timeout):
    env = os.environ.copy()
    env['PATH'] = str(Path(command[0]).parent) + os.pathsep + env.get('PATH', '')
    # Some Windows compiler drivers mis-handle special characters in the
    # inherited temporary directory. Use an explicit writable build directory.
    temporary = log.parent/'tmp'
    temporary.mkdir(parents=True, exist_ok=True)
    for variable in ('TMPDIR', 'TMP', 'TEMP'):
        env[variable] = str(temporary)
    print('RUN:', subprocess.list2cmdline(command), flush=True)
    try:
        process = subprocess.run(command, cwd=ROOT, env=env,
            capture_output=True, text=True, errors='replace', timeout=timeout)
    except subprocess.TimeoutExpired as error:
        log.write_text(f'TIMEOUT: {error}\n', encoding='utf-8')
        raise RuntimeError(f'Process timeout. See {log}') from error
    except OSError as error:
        log.write_text(f'LAUNCH ERROR: {error}\n', encoding='utf-8')
        raise RuntimeError(f'Cannot start tool. See {log}') from error
    output = process.stdout + process.stderr
    log.write_text(f'COMMAND: {subprocess.list2cmdline(command)}\n'
                   f'EXIT: {process.returncode}\n{output}', encoding='utf-8')
    print(output, end='', flush=True)
    if process.returncode != 0:
        raise RuntimeError(f'Tool returned {process.returncode}. See {log}. '
                           'A generated artifact does not override a failed compilation.')
    return output


def build_native_verilator(objdir, out, options):
    """Compile the generated class manifest directly, without a shell/make."""
    root_hint = options.verilator_root or os.environ.get('VERILATOR_ROOT')
    if root_hint:
        runtime = Path(root_hint)/'include'
    else:
        candidate = Path(executable(options.verilator)).parent.parent/'share/verilator/include'
        runtime = candidate if candidate.is_dir() else Path('/usr/share/verilator/include')
    if not (runtime/'verilated.h').is_file():
        raise RuntimeError('Verilator runtime headers not found; use --verilator-root')
    manifest = (objdir/'Vcaitsithe_classes.mk').read_text().replace('\\\n', ' ')
    sources = []
    for match in re.finditer(r'^(VM_(?:CLASSES|SUPPORT|GLOBAL)_(?:FAST|SLOW))[ \t]*\+=[ \t]*([^\n]*)', manifest, re.M):
        folder = runtime if 'GLOBAL' in match[1] else objdir
        for name in match[2].split():
            if name.startswith('#'): break
            sources.append(folder/(name+'.cpp'))
    if not sources: raise RuntimeError('No generated C++ classes found')
    cxx = executable(options.cxx)
    flags = ['-std=c++20', '-O0', '-pthread', '-I'+str(objdir), '-I'+str(runtime),
        '-I'+str(runtime/'vltstd'), '-DVERILATOR=1', '-DVL_TIME_CONTEXT',
        '-DVM_PREFIX_INCLUDE=<Vcaitsithe.h>', '-DVM_COVERAGE=0', '-DVM_SC=0',
        '-DVM_TIMING=1', '-DVM_TRACE='+str(int(options.trace)),
        '-DVM_TRACE_VCD='+str(int(options.trace)), '-DVM_TRACE_FST=0',
        '-DVM_TRACE_SAIF=0', '-DVM_VPI=0']
    def compile_one(source):
        obj = objdir/(source.stem+'.o')
        if obj.exists(): obj.unlink()
        run([cxx,*flags,'-c',str(source),'-o',str(obj)],
            out/('cpp_'+source.stem+'.log'), options.timeout)
        return obj
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        objects = list(pool.map(compile_one, sources))
    program = objdir/('Vcaitsithe.exe' if os.name=='nt' else 'Vcaitsithe')
    if program.exists(): program.unlink()
    run([cxx,'-pthread',*[str(obj) for obj in objects],'-o',str(program)],
        out/'link.log',options.timeout)
    return program


def test_hdl(name, options):
    top, sources, marker = TESTS[name]
    out = ROOT/'build/open'/name
    out.mkdir(parents=True, exist_ok=True)
    artifact = out/'simulation.vvp'
    if artifact.exists():
        artifact.unlink()
    parameters = ''
    overrides = []
    if name in SOC_CASES:
        image = 'bus_fault' if name == 'soc_private_read' else 'export'
        image_path = f'firmware/open_riscv/images/{image}.mem'
        if not (ROOT/image_path).is_file():
            raise RuntimeError('Firmware image missing; run scripts/build_open_firmware.py')
        parameters = f'#(.SCENARIO({SOC_CASES[name]}), .FIRMWARE_FILE("{image_path}"))'
        overrides = [f'-P{top}.SCENARIO={SOC_CASES[name]}', f'-P{top}.FIRMWARE_FILE="{image_path}"']
    if options.trace:
        wrapper = out/'trace_wrapper.sv'
        wave_path = out/'trace.vcd'
        if wave_path.exists():
            wave_path.unlink()
        waveform = wave_path.as_posix().replace('"', '\\"')
        wrapper.write_text('`timescale 1ns/1ps\nmodule caitsithe_trace;\n'
            f'{top} {parameters} dut();\ninitial begin\n$dumpfile("{waveform}");\n'
            '$dumpvars(0, dut);\nend\nendmodule\n', encoding='utf-8')
        top = 'caitsithe_trace'
        sources = [*sources, str(wrapper)]
        overrides = []
    if options.simulator == 'verilator':
        objdir = out/'obj'
        generic = []
        if name in SOC_CASES and not options.trace:
            generic = [f'-GSCENARIO={SOC_CASES[name]}', f'-GFIRMWARE_FILE="{image_path}"']
        command = [executable(options.verilator), '--cc', '--exe', '--main', '--timing',
            '-Wno-fatal', '--top-module', top, '--prefix', 'Vcaitsithe',
            '--Mdir', objdir.as_posix(), *generic, *sources]
        if options.trace: command.insert(1, '--trace')
        run(command, out/'verilate.log', options.timeout)
        if options.build_tool == 'native':
            program = build_native_verilator(objdir,out,options)
        else:
            run([executable(options.make), '-C', objdir.as_posix(), '-f', 'Vcaitsithe.mk',
                '-j2', 'PYTHON3='+Path(sys.executable).as_posix(),
                'CXX='+Path(executable(options.cxx)).as_posix(),
                'LINK='+Path(executable(options.cxx)).as_posix()], out/'build.log', options.timeout)
            program = objdir/('Vcaitsithe.exe' if os.name == 'nt' else 'Vcaitsithe')
        output = run([str(program)], out/'simulation.log', options.timeout)
        if marker not in output or 'FATAL:' in output:
            raise RuntimeError(f'{name}: acceptance marker missing or fatal error. See {out}')
        print(f'PASS OPEN (Verilator): {name}', flush=True)
        return
    run([executable(options.iverilog), '-g2012', '-s', top, *overrides,
         '-o', str(artifact), *sources], out/'compile.log', options.timeout)
    output = run([executable(options.vvp), str(artifact)], out/'simulation.log', options.timeout)
    if marker not in output or 'FATAL:' in output:
        raise RuntimeError(f'{name}: acceptance marker missing or fatal error. See {out}')
    print(f'PASS OPEN: {name}', flush=True)
    if options.trace:
        print(f'WAVEFORM: {out / "trace.vcd"}', flush=True)


def test_driver(options):
    out = ROOT/'build/open/driver'
    out.mkdir(parents=True, exist_ok=True)
    binary = out/('test_driver.exe' if os.name == 'nt' else 'test_driver')
    if binary.exists():
        binary.unlink()
    run([executable(options.cc), '-std=c11', '-Wall', '-Wextra', '-Werror', '-pedantic',
        'firmware/driver/caitsithe.c', 'firmware/driver/test_caitsithe.c',
        '-o', str(binary)], out/'compile.log', options.timeout)
    output = run([str(binary)], out/'simulation.log', options.timeout)
    if 'PASS DRIVER: all host contract tests completed' not in output:
        raise RuntimeError('Driver acceptance marker missing')
    print('PASS OPEN: driver', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--test', choices=[*TESTS, 'driver', 'all'], default='axi_lite')
    parser.add_argument('--iverilog', default='iverilog')
    parser.add_argument('--vvp', default='vvp')
    parser.add_argument('--cc', default='gcc')
    parser.add_argument('--simulator', choices=['icarus','verilator'], default='icarus')
    parser.add_argument('--verilator', default='verilator')
    parser.add_argument('--make', default='make')
    parser.add_argument('--cxx', default='g++')
    parser.add_argument('--verilator-root', help='Verilator directory containing include/verilated.h')
    parser.add_argument('--build-tool', choices=['native','make'], default='native')
    parser.add_argument('--trace', action='store_true', help='Generate VCD for HDL tests')
    parser.add_argument('--timeout', type=int, default=120, help='Seconds per external process')
    options = parser.parse_args()
    if options.verilator_root:
        os.environ['VERILATOR_ROOT'] = str(Path(options.verilator_root).resolve())
    if options.timeout <= 0:
        parser.error('--timeout must be positive')
    selected = [*TESTS, 'driver'] if options.test == 'all' else [options.test]
    try:
        for name in selected:
            if name == 'driver':
                test_driver(options)
            else:
                test_hdl(name, options)
    except RuntimeError as error:
        print(f'FAIL OPEN: {error}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
