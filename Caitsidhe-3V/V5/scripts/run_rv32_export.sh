#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v iverilog >/dev/null || ! command -v vvp >/dev/null; then
  echo 'ERROR: iverilog/vvp not installed' >&2; exit 127
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
iverilog -g2012 -s tb_rv32_export -o "$tmp/rv32_export" -f scripts/caitsithe_sources.f \
  rtl/cpu/rv32_demo_core.sv rtl/cpu/caitsithe_mmio.sv tb/tb_rv32_export.sv
vvp "$tmp/rv32_export"
