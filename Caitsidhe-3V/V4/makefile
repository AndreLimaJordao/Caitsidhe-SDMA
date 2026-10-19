IVERILOG := iverilog
VVP      := vvp
GTKWAVE  := gtkwave
YOSYS    ?= yosys

# Flags do Icarus Verilog
IVFLAGS := -g2005 -Wall

# ------------------------------------------------------------------------------
# Fontes RTL por Módulo
# ------------------------------------------------------------------------------
RTL_DMA := \
	axi_dma.v \
	axi_lite_regs.v \
	dma_fifo.v \
	mm2s_engine.v \
	s2mm_engine.v

RTL_CRYPTO := \
	axis_skid_buffer.v \
	axis_xor_wrapper.v \
	taint_policy.v \
	chacha20_core.v \
	axis_chacha20_wrapper.v

RTL_SYNTH := $(RTL_DMA) $(RTL_CRYPTO)
SYNTH_SCRIPT := synth_xilinx.ys
SYNTH_REPORT := synth_xc7a35t_report.txt

# ------------------------------------------------------------------------------
# Testbench 1: DMA Loopback Original
# ------------------------------------------------------------------------------
TB_DMA     := tb_axi_dma_loop
SRCS_DMA   := $(RTL_DMA) $(TB_DMA).v
OUT_DMA    := sim_dma.vvp
VCD_DMA    := dump_dma.vcd

# ------------------------------------------------------------------------------
# Testbench 2: Módulo Criptográfico Isolado (Unidade)
# ------------------------------------------------------------------------------
TB_CRYPTO   := tb_crypto_loop
SRCS_CRYPTO := $(RTL_CRYPTO) $(TB_CRYPTO).v
OUT_CRYPTO  := sim_crypto.vvp
VCD_CRYPTO  := dump_crypto.vcd

# ------------------------------------------------------------------------------
# Testbench 3: Integração Completa (DMA + Criptografia)
# ------------------------------------------------------------------------------
TB_INTEG   := tb_axi_dma_crypto
SRCS_INTEG := $(RTL_DMA) $(RTL_CRYPTO) $(TB_INTEG).v
OUT_INTEG  := sim_dma_crypto.vvp
VCD_INTEG  := dump_dma_crypto.vcd

# Agrupamento para limpeza
ALL_OUTS := $(OUT_DMA) $(OUT_CRYPTO) $(OUT_INTEG)
ALL_VCDS := $(VCD_DMA) $(VCD_CRYPTO) $(VCD_INTEG)

# Comando de remoção portável (Windows / Linux)
ifeq ($(OS),Windows_NT)
	RM := del /Q /F 2>NUL
else
	RM := rm -f
endif

.PHONY: all run-all compile-all synth-xilinx clean \
        sim-dma run-dma wave-dma \
        sim-crypto run-crypto wave-crypto \
        sim-dma-crypto run-dma-crypto wave-dma-crypto

# Alvo padrão: executa todas as simulações em sequência
all: run-all

run-all: run-dma run-crypto run-dma-crypto

compile-all: $(OUT_DMA) $(OUT_CRYPTO) $(OUT_INTEG)

# ============================================================================
# Síntese Xilinx Artix-7 (referência: FPGA XC7A35T, classe Basys 3)
# ============================================================================
$(SYNTH_REPORT): $(RTL_SYNTH) $(SYNTH_SCRIPT)
	$(YOSYS) -s $(SYNTH_SCRIPT) 2>&1 | tee $@

synth-xilinx: $(SYNTH_REPORT)

# ==============================================================================
# 1. Simulação: DMA Loopback Original
# ==============================================================================
$(OUT_DMA): $(SRCS_DMA)
	$(IVERILOG) $(IVFLAGS) -s $(TB_DMA) -o $@ $(SRCS_DMA)

sim-dma: $(OUT_DMA)

run-dma: $(OUT_DMA)
	@echo ""
	@echo "========================================="
	@echo " Rodando Simulação: DMA Loopback Original"
	@echo "========================================="
	$(VVP) $(OUT_DMA)

wave-dma: run-dma
	$(GTKWAVE) $(VCD_DMA) &

# ==============================================================================
# 2. Simulação: Módulo Criptográfico Isolado
# ==============================================================================
$(OUT_CRYPTO): $(SRCS_CRYPTO)
	$(IVERILOG) $(IVFLAGS) -s $(TB_CRYPTO) -o $@ $(SRCS_CRYPTO)

sim-crypto: $(OUT_CRYPTO)

run-crypto: $(OUT_CRYPTO)
	@echo ""
	@echo "========================================="
	@echo " Rodando Simulação: Criptografia Isolada"
	@echo "========================================="
	$(VVP) $(OUT_CRYPTO)

wave-crypto: run-crypto
	$(GTKWAVE) $(VCD_CRYPTO) &

# ==============================================================================
# 3. Simulação: Integração DMA + Criptografia
# ==============================================================================
$(OUT_INTEG): $(SRCS_INTEG)
	$(IVERILOG) $(IVFLAGS) -s $(TB_INTEG) -o $@ $(SRCS_INTEG)

sim-dma-crypto: $(OUT_INTEG)

run-dma-crypto: $(OUT_INTEG)
	@echo ""
	@echo "========================================="
	@echo " Rodando Simulação: DMA + Criptografia"
	@echo "========================================="
	$(VVP) $(OUT_INTEG)

wave-dma-crypto: run-dma-crypto
	$(GTKWAVE) $(VCD_INTEG) &

# ==============================================================================
# Limpeza
# ==============================================================================
clean:
	$(RM) $(ALL_OUTS) $(ALL_VCDS)