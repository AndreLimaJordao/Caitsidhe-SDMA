#!/usr/bin/env python3
"""Assemble fixed RV32I subset demonstration program, without an external toolchain."""
from pathlib import Path

def chk12(v):
    assert -2048 <= v <= 2047
    return v & 0xfff

def lui(rd,upper): return ((upper & 0xfffff)<<12)|(rd<<7)|0x37
def imm(rd,rs,funct,im): return (chk12(im)<<20)|(rs<<15)|(funct<<12)|(rd<<7)|0x13
def lw(rd,base,off): return (chk12(off)<<20)|(base<<15)|(2<<12)|(rd<<7)|0x03
def sw(rs,base,off):
    x=chk12(off)
    return ((x>>5)<<25)|(rs<<20)|(base<<15)|(2<<12)|((x&31)<<7)|0x23
def branch(rs1,rs2,funct,offset):
    assert offset%2==0 and -4096<=offset<=4094
    x=offset&8191
    return (((x>>12)&1)<<31)|(((x>>5)&63)<<25)|(rs2<<20)|(rs1<<15)|(funct<<12)|(((x>>1)&15)<<8)|(((x>>11)&1)<<7)|0x63

program=[
 lui(1,0x40000),        # MMIO base 0x4000_0000
 lui(2,1), imm(2,2,0,0x24), # object_id 0x1024
 sw(2,1,0),sw(0,1,4),
 imm(2,0,0,2),sw(2,1,8), # OP_ENCRYPT_EXPORT
 lui(2,3),sw(2,1,12),  # destination 0x3000
 imm(2,0,0,1),sw(2,1,16), # GO
 lw(3,1,20),          # poll:
 imm(3,3,7,1),        # andi
 branch(3,0,0,-8),   # beq x3,x0,poll
 lw(4,1,24),          # committed result length
 imm(5,0,0,8),
 branch(4,5,1,12),    # bne -> fail (skip success and ebreak)
 imm(10,0,0,1),       # a0=1 success
 0x00100073,         # ebreak
 imm(10,0,0,0),       # fail: a0=0
 0x00100073,
]
out=Path('tb/fixtures/rv32_program.mem')
out.write_text(''.join(f'{ins:08x}\n' for ins in program))
print('RV32_EXPORT ROM instructions:',len(program), 'bytes:',len(program)*4)
