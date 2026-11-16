#!/usr/bin/env python3
"""Build freestanding RV32I C firmware and a full, word-oriented RAM image."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys

ROOT=Path(__file__).resolve().parent.parent
RAM_BASE=0x10000
RAM_BYTES=65536

def convert_elf(elf, destination):
    data=elf.read_bytes()
    if data[:7] != b'\x7fELF\x01\x01\x01':
        raise RuntimeError('Expected little-endian ELF32')
    header=struct.unpack_from('<HHIIIIIHHHHHH',data,16)
    elf_type,machine,version,entry,phoff,_,_,_,phsize,phnum,_,_,_=header
    if elf_type!=2 or machine!=243 or entry!=RAM_BASE:
        raise RuntimeError('Expected linked RISC-V executable starting at 0x10000')
    # Fill non-file-backed RAM with a nonzero value: startup must clear BSS.
    image=bytearray([0xa5]*RAM_BYTES)
    loaded=0
    for index in range(phnum):
        kind,offset,vaddr,_,filesz,memsz,_,_=struct.unpack_from('<IIIIIIII',data,phoff+index*phsize)
        if kind!=1 or memsz==0:continue
        if filesz>memsz or offset+filesz>len(data):raise RuntimeError('Invalid ELF segment')
        if vaddr<RAM_BASE or vaddr+memsz>RAM_BASE+RAM_BYTES:
            raise RuntimeError(f'ELF segment outside CPU RAM: 0x{vaddr:x}')
        start=vaddr-RAM_BASE
        image[start:start+filesz]=data[offset:offset+filesz]
        loaded+=filesz
    if not loaded:raise RuntimeError('No loadable firmware segment')
    destination.write_text(''.join(f'{word[0]:08x}\n' for word in struct.iter_unpack('<I',image)),encoding='ascii')
    return {'entry':entry,'ram_base':RAM_BASE,'ram_bytes':RAM_BYTES,'loaded_file_bytes':loaded,
            'uninitialized_ram_fill':'0xa5 (BSS cleared by startup)',
            'elf_sha256':hashlib.sha256(data).hexdigest(),
            'mem_sha256':hashlib.sha256(destination.read_bytes()).hexdigest()}

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--cc',default='clang',help='Clang with RISC-V support, or riscv*-unknown-elf-gcc')
    p.add_argument('--out',type=Path,default=ROOT/'firmware/open_riscv/images')
    a=p.parse_args()
    cc=shutil.which(a.cc) or (str(Path(a.cc).resolve()) if Path(a.cc).is_file() else None)
    if not cc:raise RuntimeError('RISC-V compiler not found; pass --cc with its path')
    a.out=a.out.resolve();a.out.mkdir(parents=True,exist_ok=True)
    env=os.environ.copy();env['PATH']=str(Path(cc).parent)+os.pathsep+env.get('PATH','')
    version=subprocess.run([cc,'--version'],capture_output=True,text=True,env=env,check=True).stdout.splitlines()[0]
    for mode in ('export','bus_fault'):
        elf=a.out/(mode+'.elf');mem=a.out/(mode+'.mem')
        for generated in (elf, mem):
            if generated.exists(): generated.unlink()
        flags=['--target=riscv32-unknown-elf','-fuse-ld=lld'] if 'clang' in Path(cc).name.lower() else []
        command=[cc,*flags,'-march=rv32i','-mabi=ilp32','-mno-relax','-msmall-data-limit=0',
            '-ffreestanding','-fno-builtin','-fno-stack-protector','-nostdlib','-O1','-g',
            '-Wall','-Wextra','-Werror','-ffunction-sections','-fdata-sections',
            '-Ifirmware/driver','-Ifirmware/open_riscv',
            '-Wl,-T,firmware/open_riscv/linker.ld','-Wl,--no-relax','-Wl,--gc-sections',
            '-Wl,-Map,'+str(a.out/(mode+'.map')),
            'firmware/open_riscv/start.S','firmware/open_riscv/main.c',
            'firmware/open_riscv/caitsithe_riscv_io.c','firmware/driver/caitsithe.c',
            '-o',str(elf)]
        if mode=='bus_fault':command.insert(1,'-DDEMO_BUS_FAULT=1')
        print('BUILD:',subprocess.list2cmdline(command),flush=True)
        process=subprocess.run(command,cwd=ROOT,env=env,capture_output=True,text=True)
        (a.out/(mode+'_build.log')).write_text(process.stdout+process.stderr,encoding='utf-8')
        if process.returncode:raise RuntimeError(process.stdout+process.stderr)
        info=convert_elf(elf,mem)
        info.update(compiler=version,command=command,mode=mode)
        (a.out/(mode+'.json')).write_text(json.dumps(info,indent=2),encoding='utf-8')
        objdump=Path(cc).parent/('llvm-objdump.exe' if os.name=='nt' else 'llvm-objdump')
        if objdump.is_file():
            dis=subprocess.run([str(objdump),'-d',str(elf)],capture_output=True,text=True,check=True)
            (a.out/(mode+'.disasm')).write_text(dis.stdout,encoding='utf-8')
        print(f'PASS FIRMWARE: {mode}, {info["loaded_file_bytes"]} loaded bytes, entry=0x10000',flush=True)
    return 0

if __name__=='__main__':
    try:sys.exit(main())
    except (RuntimeError,subprocess.SubprocessError) as error:
        print(f'FAIL FIRMWARE: {error}',file=sys.stderr);sys.exit(1)
