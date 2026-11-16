#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v iverilog >/dev/null || ! command -v vvp >/dev/null; then
 echo 'ERROR: iverilog/vvp not installed' >&2; exit 127
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
iverilog -g2012 -s tb_caitsithe_top -o "$tmp/tagged_export" -f scripts/caitsithe_sources.f tb/tb_caitsithe_top.sv
vvp "$tmp/tagged_export"
