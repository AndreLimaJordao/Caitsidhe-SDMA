"""
Runner cocotb em Python puro (funciona no Windows, sem make e sem cocotb-config).

Uso:
    python run_tests.py                       # RTL original (pasta rtl/)
    python run_tests.py --rtl rtl_fixed       # RTL com as correções sugeridas
    python run_tests.py --filter test_basic_encrypt   # só esse teste (no cocotb 1.x use o nome exato)
    python run_tests.py --sim verilator       # outro simulador (se instalado)

Pré-requisitos:  python -m pip install -U cocotb   +   Icarus Verilog (iverilog) no PATH
"""
import argparse
import shutil
import sys
from pathlib import Path

try:
    from cocotb_tools.runner import get_runner      # cocotb >= 2.0
    COCOTB2 = True
except ImportError:
    try:
        from cocotb.runner import get_runner        # cocotb 1.8 / 1.9
        COCOTB2 = False
    except ImportError:
        sys.exit("cocotb não encontrado. Rode:  python -m pip install -U cocotb")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rtl", default="rtl", help="pasta com os .v do DUT (default: rtl)")
    ap.add_argument("--sim", default="icarus")
    ap.add_argument("--filter", default=None, help="filtro de nome de teste")
    args = ap.parse_args()

    root = Path(__file__).resolve().parent
    rtl_dir = root / args.rtl
    sources = sorted(rtl_dir.glob("*.v")) + [root / "tb_dma_chacha.v"]
    if not sources[:-1]:
        sys.exit(f"Nenhum .v encontrado em {rtl_dir}")

    if args.sim == "icarus" and shutil.which("iverilog") is None:
        sys.exit("iverilog não encontrado no PATH. Instale o Icarus Verilog e reabra o terminal.")

    build_dir = root / f"sim_build_{args.rtl}"
    runner = get_runner(args.sim)
    runner.build(
        **({"sources": sources} if COCOTB2 else {"verilog_sources": sources}),
        hdl_toplevel="tb_dma_chacha",
        build_args=["-g2012"] if args.sim == "icarus" else [],
        build_dir=build_dir,
        always=True,
    )
    results = runner.test(
        hdl_toplevel="tb_dma_chacha",
        test_module="test_dma_chacha",
        **({"test_filter": args.filter} if COCOTB2 else {"testcase": args.filter}),
        build_dir=build_dir,
        test_dir=root,
    )

    # runner.test devolve o caminho do results.xml; retorna erro se houver falhas
    import xml.etree.ElementTree as ET
    tree = ET.parse(results)
    fails = sum(1 for tc in tree.iter("testcase") if tc.find("failure") is not None)
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()