# Uso:
#   make                                  roda tudo com o RTL original (pasta rtl/)
#   make RTL=rtl_fixed                    roda com o RTL com as correções sugeridas
#   make COCOTB_TEST_FILTER=test_basic    roda só os testes cujo nome casa com o filtro
#   (as formas de onda ficam em waves.vcd -> gtkwave waves.vcd)

RTL ?= rtl
SIM ?= icarus
SIM_BUILD = sim_build_$(RTL)
TOPLEVEL_LANG = verilog

VERILOG_SOURCES = $(sort $(wildcard $(PWD)/$(RTL)/*.v)) $(PWD)/tb_dma_chacha.v
COCOTB_TOPLEVEL = tb_dma_chacha
COCOTB_TEST_MODULES = test_dma_chacha

COMPILE_ARGS += -g2012

include $(shell cocotb-config --makefiles)/Makefile.sim
