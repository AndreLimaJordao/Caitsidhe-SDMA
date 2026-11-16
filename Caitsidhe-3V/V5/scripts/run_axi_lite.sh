#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/axi_lite
iverilog -g2012 -s tb_caitsithe_axi_lite -o build/axi_lite/axi_tb.vvp \
  rtl/cpu/caitsithe_mmio.sv rtl/axi/caitsithe_axi_lite.sv tb/axi_lite/tb_caitsithe_axi_lite.sv
vvp build/axi_lite/axi_tb.vvp
