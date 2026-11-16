#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v iverilog >/dev/null || ! command -v vvp >/dev/null; then
 echo 'ERROR: iverilog/vvp not installed' >&2; exit 127
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
iverilog -g2012 -s tb_guarded_export -o "$tmp/guarded_export" -f scripts/export_core_sources.f tb/tb_guarded_export.sv
vvp "$tmp/guarded_export"
