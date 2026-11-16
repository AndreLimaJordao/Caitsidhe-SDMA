# Standalone RTL simulation, not a MicroBlaze V system.
# vivado -mode batch -source scripts/vivado_review_xsim.tcl -tclargs axi_lite
# Tests: axi_lite, axi_export, tagged_export, rv32_export, aead. Run one per invocation.
set root [file normalize [file join [file dirname [info script]] ..]]
set test axi_lite
if {$argc > 0} {set test [lindex $argv 0]}
set sources {}
switch -- $test {
    axi_lite {
        set top tb_caitsithe_axi_lite
        set sources {rtl/cpu/caitsithe_mmio.sv rtl/axi/caitsithe_axi_lite.sv tb/axi_lite/tb_caitsithe_axi_lite.sv}
        set pass {PASS AXI_LITE:}
    }
    axi_export - tagged_export - rv32_export {
        set f [open [file join $root scripts caitsithe_sources.f] r]
        foreach line [split [read $f] \n] {
            set line [string trim $line]
            if {$line ne ""} {lappend sources $line}
        }
        close $f
        switch -- $test {
            axi_export {
                set top tb_caitsithe_axi_export
                lappend sources rtl/cpu/caitsithe_mmio.sv rtl/axi/caitsithe_axi_lite.sv tb/axi_lite/tb_caitsithe_axi_export.sv
                set pass {PASS: AXI_LITE integrated AXI status/length}
            }
            tagged_export {
                set top tb_caitsithe_top
                lappend sources tb/tb_caitsithe_top.sv
                set pass {PASS: TAGGED_EXPORT tag-RAM-backed top forbidden route}
            }
            rv32_export {
                set top tb_rv32_export
                lappend sources rtl/cpu/rv32_demo_core.sv rtl/cpu/caitsithe_mmio.sv tb/tb_rv32_export.sv
                set pass {PASS: RV32_EXPORT CPU observes commit status/length}
            }
        }
    }
    aead {
        set top tb_aead
        set sources {legacy/chacha20_core.v rtl/operators/poly1305_stream.sv rtl/operators/aead_buffered.sv tb/tb_aead.sv}
        set pass {PASS: AEAD invalid tag prevents plaintext release}
    }
    default {error "Unknown test: $test"}
}
set out [file join $root build review xsim $test]
file mkdir $out
# Keep relative fixture paths valid without polluting the source directory.
file mkdir [file join $out tb]
file copy -force [file join $root tb fixtures] [file join $out tb]
cd $out
proc run_tool {name args} {
    set executable [auto_execok $name]
    if {[llength $executable] == 0 && [info exists ::env(XILINX_VIVADO)]} {
        set candidate [file join $::env(XILINX_VIVADO) bin ${name}.bat]
        if {[file exists $candidate]} {set executable [auto_execok $candidate]}
    }
    if {[llength $executable] == 0} {error "$name is not available; use the Vivado environment"}
    puts "Running $name"
    set failed [catch {exec {*}$executable {*}$args 2>@1} output options]
    puts $output
    set log [open ${name}_review.log w]
    puts $log $output
    close $log
    if {$failed} {return -options $options $output}
    return $output
}
set absolute_sources {}
foreach source $sources {lappend absolute_sources [file join $root $source]}
run_tool xvlog -sv -i $root -work xil_defaultlib {*}$absolute_sources
run_tool xelab -debug typical -s review_snapshot xil_defaultlib.$top
set f [open run_review.tcl w]
puts $f {log_wave -r /*}
puts $f {run all}
puts $f {quit}
close $f
set output [run_tool xsim review_snapshot -tclbatch run_review.tcl -wdb review.wdb]
if {[string first $pass $output] < 0 || [regexp -nocase {fatal:|error:} $output]} {
    error "Test did not meet acceptance criteria; inspect $out"
}
puts "REVIEW PASS: $test. Logs and waveform: $out"
