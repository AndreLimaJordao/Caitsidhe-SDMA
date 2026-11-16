#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v iverilog >/dev/null || ! command -v vvp >/dev/null; then
  echo 'ERROR: iverilog/vvp not installed' >&2
  exit 127
fi
TMPDIR_TEST=$(mktemp -d)
trap 'rm -rf "$TMPDIR_TEST"' EXIT
iverilog -g2012 -s tb_header_parser -o "$TMPDIR_TEST/hdr" \
  rtl/common/caitsithe_pkg.sv rtl/objects/sof_header_parser.sv tb/tb_header_parser.sv
vvp "$TMPDIR_TEST/hdr"
iverilog -g2012 -s tb_policy -o "$TMPDIR_TEST/policy" \
  rtl/common/caitsithe_pkg.sv rtl/objects/caitsithe_object_index.sv \
  rtl/control/object_policy_engine.sv tb/tb_policy.sv
vvp "$TMPDIR_TEST/policy"
iverilog -g2012 -s tb_execution_controller -o "$TMPDIR_TEST/controller" \
  rtl/common/caitsithe_pkg.sv rtl/objects/caitsithe_object_index.sv \
  rtl/control/object_policy_engine.sv rtl/control/execution_controller.sv \
  tb/tb_execution_controller.sv
vvp "$TMPDIR_TEST/controller"

iverilog -g2012 -s tb_stream_dispatch -o "$TMPDIR_TEST/stream_dispatch" \
  rtl/common/caitsithe_pkg.sv rtl/stream/caitsithe_stream_router.sv \
  rtl/operators/stream_demo_transform.sv rtl/control/execution_dispatch.sv \
  tb/tb_stream_dispatch.sv
vvp "$TMPDIR_TEST/stream_dispatch"

iverilog -g2012 -s tb_range_dma -o "$TMPDIR_TEST/range_dma" \
  rtl/common/caitsithe_pkg.sv rtl/security/range_memory_guard.sv \
  rtl/stream/caitsithe_stream_router.sv rtl/operators/stream_demo_transform.sv \
  rtl/control/execution_dispatch.sv rtl/dma/range_dma_datapath.sv tb/tb_range_dma.sv
vvp "$TMPDIR_TEST/range_dma"

# Compile-only smoke test of POLICY_CONTROL controller -> guarded AXI DMA top.
iverilog -g2012 -s range_object_dma_top -o "$TMPDIR_TEST/range_dma_top" \
  rtl/common/caitsithe_pkg.sv rtl/objects/caitsithe_object_index.sv \
  rtl/control/object_policy_engine.sv rtl/control/execution_controller.sv \
  rtl/security/range_memory_guard.sv rtl/stream/caitsithe_stream_router.sv \
  rtl/operators/stream_demo_transform.sv rtl/control/execution_dispatch.sv \
  rtl/dma/range_dma_datapath.sv rtl/control/range_object_dma_top.sv

iverilog -g2012 -s tb_tagged_dma -o "$TMPDIR_TEST/tagged_dma" \
  rtl/common/caitsithe_pkg.sv rtl/security/tagged_memory_guard.sv \
  rtl/security/classification_tag_ram.sv rtl/stream/caitsithe_stream_router.sv \
  rtl/control/tagged_execution_dispatch.sv \
  rtl/operators/stream_demo_transform.sv rtl/control/execution_dispatch.sv \
  rtl/dma/tagged_dma_datapath.sv tb/tb_tagged_dma.sv
vvp "$TMPDIR_TEST/tagged_dma"

iverilog -g2012 -s tagged_object_dma_top -o "$TMPDIR_TEST/tagged_dma_top" \
  rtl/common/caitsithe_pkg.sv rtl/objects/caitsithe_object_index.sv \
  rtl/control/object_policy_engine.sv rtl/control/execution_controller.sv \
  rtl/security/tagged_memory_guard.sv rtl/security/classification_tag_ram.sv \
  rtl/stream/caitsithe_stream_router.sv rtl/operators/stream_demo_transform.sv \
  rtl/control/tagged_execution_dispatch.sv rtl/dma/tagged_dma_datapath.sv \
  rtl/control/tagged_object_dma_top.sv

iverilog -g2012 -s tb_object_auth -o "$TMPDIR_TEST/object_auth" \
  rtl/common/caitsithe_pkg.sv rtl/security/hmac_sha256.sv \
  rtl/objects/sof_authenticator.sv tb/tb_object_auth.sv
vvp "$TMPDIR_TEST/object_auth"

iverilog -g2012 -s authenticated_control_top -o "$TMPDIR_TEST/object_auth_top" \
  rtl/common/caitsithe_pkg.sv rtl/objects/caitsithe_object_index.sv \
  rtl/control/object_policy_engine.sv rtl/control/execution_controller.sv \
  rtl/security/hmac_sha256.sv rtl/objects/sof_authenticator.sv \
  rtl/control/authenticated_control_top.sv

iverilog -g2012 -s tb_authenticated_control -o "$TMPDIR_TEST/object_auth_ctrl" \
  rtl/common/caitsithe_pkg.sv rtl/objects/caitsithe_object_index.sv \
  rtl/control/object_policy_engine.sv rtl/control/execution_controller.sv \
  rtl/security/hmac_sha256.sv rtl/objects/sof_authenticator.sv \
  rtl/control/authenticated_control_top.sv tb/tb_authenticated_control.sv
vvp "$TMPDIR_TEST/object_auth_ctrl"

# OBJECT_VERIFICATION: iterative SHA-256 vectors and trusted memory reader -> OBJECT_AUTH -> POLICY_CONTROL.
iverilog -g2012 -s tb_sha256 -o "$TMPDIR_TEST/object_verification_sha" \
  rtl/security/sha256_stream.sv tb/tb_sha256.sv
vvp "$TMPDIR_TEST/object_verification_sha"

iverilog -g2012 -s tb_verified_control -o "$TMPDIR_TEST/object_verification" \
  rtl/common/caitsithe_pkg.sv rtl/objects/caitsithe_object_index.sv \
  rtl/control/object_policy_engine.sv rtl/control/execution_controller.sv \
  rtl/security/hmac_sha256.sv rtl/objects/sof_authenticator.sv \
  rtl/security/sha256_stream.sv rtl/objects/verified_object_reader.sv \
  rtl/objects/object_verifier.sv rtl/control/verified_control_top.sv \
  tb/tb_verified_control.sv
vvp "$TMPDIR_TEST/object_verification"

iverilog -g2012 -s verified_control_top -o "$TMPDIR_TEST/object_verification_top" \
  rtl/common/caitsithe_pkg.sv rtl/objects/caitsithe_object_index.sv \
  rtl/control/object_policy_engine.sv rtl/control/execution_controller.sv \
  rtl/security/hmac_sha256.sv rtl/objects/sof_authenticator.sv \
  rtl/security/sha256_stream.sv rtl/objects/verified_object_reader.sv \
  rtl/objects/object_verifier.sv rtl/control/verified_control_top.sv

# LOCKED_EXECUTION: locked object lifetime around OBJECT_VERIFICATION verified control + transaction write gate.
iverilog -g2012 -s tb_locked_execution -o "$TMPDIR_TEST/locked_execution" \
  rtl/common/caitsithe_pkg.sv rtl/objects/caitsithe_object_index.sv \
  rtl/control/object_policy_engine.sv rtl/control/execution_controller.sv \
  rtl/security/hmac_sha256.sv rtl/objects/sof_authenticator.sv \
  rtl/security/sha256_stream.sv rtl/objects/verified_object_reader.sv \
  rtl/objects/object_verifier.sv rtl/security/object_lock.sv \
  rtl/security/write_admission.sv rtl/control/locked_execution_top.sv \
  tb/tb_locked_execution.sv
vvp "$TMPDIR_TEST/locked_execution"

# LOCKED_DMA: locked authenticated source -> tagged DMA real memory copy.
iverilog -g2012 -s tb_locked_dma -o "$TMPDIR_TEST/locked_dma" \
  rtl/common/caitsithe_pkg.sv rtl/objects/caitsithe_object_index.sv \
  rtl/control/object_policy_engine.sv rtl/control/execution_controller.sv \
  rtl/security/hmac_sha256.sv rtl/objects/sof_authenticator.sv \
  rtl/security/sha256_stream.sv rtl/objects/verified_object_reader.sv \
  rtl/objects/object_verifier.sv rtl/security/object_lock.sv \
  rtl/security/write_admission.sv rtl/control/locked_execution_top.sv \
  rtl/security/tagged_memory_guard.sv rtl/security/classification_tag_ram.sv \
  rtl/stream/caitsithe_stream_router.sv rtl/operators/stream_demo_transform.sv \
  rtl/control/execution_dispatch.sv rtl/control/tagged_execution_dispatch.sv \
  rtl/dma/tagged_dma_datapath.sv rtl/control/locked_dma_top.sv \
  tb/tb_locked_dma.sv
vvp "$TMPDIR_TEST/locked_dma"

# CRYPTO_SESSION: internal-only ChaCha20 stream + two-slot key vault + nonce allocation.
iverilog -g2012 -s tb_crypto_session -o "$TMPDIR_TEST/crypto_session" \
  legacy/chacha20_core.v rtl/security/key_vault.sv \
  rtl/operators/chacha_stream.sv rtl/control/crypto_session_top.sv \
  tb/tb_crypto_session.sv
vvp "$TMPDIR_TEST/crypto_session"

# POLY1305: standalone Poly1305 authenticator; no public export path.
iverilog -g2012 -s tb_poly1305 -o "$TMPDIR_TEST/poly1305" \
  rtl/operators/poly1305_stream.sv tb/tb_poly1305.sv
vvp "$TMPDIR_TEST/poly1305"

# AEAD: bounded RFC8439 ChaCha20-Poly1305 composition; no public export.
iverilog -g2012 -s tb_aead -o "$TMPDIR_TEST/aead" \
  legacy/chacha20_core.v rtl/operators/poly1305_stream.sv \
  rtl/operators/aead_buffered.sv tb/tb_aead.sv
vvp "$TMPDIR_TEST/aead"

# POLICY_EXPORT: trusted export policy + vault + buffered AEAD + staged publication.
iverilog -g2012 -s tb_policy_export -o "$TMPDIR_TEST/policy_export" \
  rtl/common/caitsithe_pkg.sv legacy/chacha20_core.v \
  rtl/security/key_vault.sv rtl/operators/poly1305_stream.sv \
  rtl/operators/aead_buffered.sv rtl/control/policy_export.sv \
  tb/tb_policy_export.sv
vvp "$TMPDIR_TEST/policy_export"

# STAGED_EXPORT: real protected staging storage, visibility gate and POLICY_EXPORT integration.
iverilog -g2012 -s tb_protected_staging -o "$TMPDIR_TEST/staged_export_staging" \
  rtl/security/protected_staging.sv tb/tb_protected_staging.sv
vvp "$TMPDIR_TEST/staged_export_staging"

iverilog -g2012 -s tb_staged_export -o "$TMPDIR_TEST/staged_export_export" \
  rtl/common/caitsithe_pkg.sv legacy/chacha20_core.v \
  rtl/security/key_vault.sv rtl/operators/poly1305_stream.sv \
  rtl/operators/aead_buffered.sv rtl/control/policy_export.sv \
  rtl/security/protected_staging.sv rtl/control/staged_export_top.sv \
  tb/tb_staged_export.sv
vvp "$TMPDIR_TEST/staged_export_export"

# OBJECT_EXPORT: authenticated object-ID export to real protected staging (single job).
iverilog -g2012 -s tb_object_export -o "$TMPDIR_TEST/object_export" \
  rtl/common/caitsithe_pkg.sv rtl/objects/caitsithe_object_index.sv \
  rtl/control/object_policy_engine.sv rtl/control/execution_controller.sv \
  rtl/security/hmac_sha256.sv rtl/objects/sof_authenticator.sv \
  rtl/security/sha256_stream.sv rtl/objects/verified_object_reader.sv \
  rtl/objects/object_verifier.sv rtl/security/object_lock.sv \
  rtl/security/write_admission.sv rtl/control/locked_execution_top.sv \
  legacy/chacha20_core.v rtl/security/key_vault.sv \
  rtl/operators/poly1305_stream.sv rtl/operators/aead_buffered.sv \
  rtl/control/policy_export.sv rtl/security/protected_staging.sv \
  rtl/control/staged_export_top.sv rtl/dma/locked_payload_reader.sv \
  rtl/control/object_export_top.sv tb/tb_object_export.sv
vvp "$TMPDIR_TEST/object_export"

# EXPORT_CORE: canonical facade; regression must keep the OBJECT_EXPORT behavior unchanged.
bash scripts/run_export_core.sh

# GUARDED_EXPORT: trusted source tag per AXI response; abort on invalid classification.
bash scripts/run_guarded_export.sh

bash scripts/run_tagged_export.sh

# RV32_EXPORT: real RV32I subset firmware drives CAITSITHE via untrusted MMIO.
bash scripts/run_rv32_export.sh
