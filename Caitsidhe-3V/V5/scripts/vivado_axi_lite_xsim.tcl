# Execute from project root: vivado -mode batch -source scripts/vivado_axi_lite_xsim.tcl
# Standalone behavioral AXI4-Lite simulation; no board/part or MicroBlaze IP required.
set root [file normalize [file join [file dirname [info script]] ..]]
cd $root
file mkdir build/axi_lite/xsim
exec xvlog -sv -work xil_defaultlib rtl/cpu/caitsithe_mmio.sv rtl/axi/caitsithe_axi_lite.sv tb/axi_lite/tb_caitsithe_axi_lite.sv
exec xelab -debug typical -s caitsithe_axi_snapshot tb_caitsithe_axi_lite
exec xsim caitsithe_axi_snapshot -runall
