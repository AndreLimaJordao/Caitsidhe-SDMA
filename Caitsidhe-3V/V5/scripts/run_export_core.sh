#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v iverilog >/dev/null || ! command -v vvp >/dev/null; then
  echo 'ERROR: iverilog/vvp not installed' >&2; exit 127
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Use the same fixture and semantics as the OBJECT_EXPORT validated end-to-end test,
# but instantiate the stable EXPORT_CORE top facade.
iverilog -g2012 -s tb_export_core -o "$tmp/export_core" \
  -f scripts/export_core_sources.f tb/tb_export_core.sv
vvp "$tmp/export_core"
# Also compile the canonical top without any testbench.
iverilog -g2012 -s caitsithe_export_core -o "$tmp/top" -f scripts/export_core_sources.f
echo 'PASS: EXPORT_CORE canonical top compiled and OBJECT_EXPORT end-to-end behavior preserved'
