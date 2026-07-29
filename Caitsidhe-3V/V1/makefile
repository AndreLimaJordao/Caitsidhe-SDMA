IVERILOG := iverilog
VVP      := vvp
GTKWAVE  := gtkwave
 
TOP  := tb_axi_dma_loop
OUT  := sim.vvp
VCD  := dump.vcd
 
# Ordem não importa para o Icarus, mas mantém explícito quais fontes entram
SRCS := \
	axi_dma.v \
	axi_lite_regs.v \
	dma_fifo.v \
	mm2s_engine.v \
	s2mm_engine.v \
	tb_axi_dma_loop.v
 
# Flags: -g2005 = Verilog-2005 (suficiente para este projeto); -Wall = avisos
IVFLAGS := -g2005 -Wall
 
# Comando de remoção portável (Windows cmd/PowerShell x Git Bash/MSYS)
ifeq ($(OS),Windows_NT)
	RM := del /Q /F 2>NUL
else
	RM := rm -f
endif
 
.PHONY: all sim run wave clean
 
all: run
 
# Compila todas as fontes em um único executável de simulação (sim.vvp)
$(OUT): $(SRCS)
	$(IVERILOG) $(IVFLAGS) -s $(TOP) -o $(OUT) $(SRCS)
 
sim: $(OUT)
 
# Roda a simulação já compilada
run: $(OUT)
	$(VVP) $(OUT)
 
# Roda e abre o GTKWave. Só funciona se o testbench tiver $dumpfile/$dumpvars
# (não está presente no tb_axi_dma_loop.v atual — adicione algo como:
#    initial begin
#        $dumpfile("dump.vcd");
#        $dumpvars(0, tb_axi_dma_loop);
#    end
#  no topo do initial de teste, se quiser inspecionar as formas de onda).
wave: run
	$(GTKWAVE) $(VCD) &
 
clean:
	$(RM) $(OUT) $(VCD)