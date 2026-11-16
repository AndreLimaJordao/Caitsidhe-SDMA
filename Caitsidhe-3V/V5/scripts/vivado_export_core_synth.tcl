# Vivado batch: vivado -mode batch -source scripts/vivado_export_core_synth.tcl
# Uses an explicitly selected reference part for estimation only.
# No board constraints, pin assignments, or assurance of timing closure.
set project_root [file normalize [file join [file dirname [info script]] ..]]
set part_name xc7a35tcpg236-1
if {[info exists ::env(CAITSITHE_PART)]} {set part_name $::env(CAITSITHE_PART)}
create_project caitsithe_export_core_build [file join $project_root build vivado_export_core] -part $part_name -force
set fh [open [file join $project_root scripts export_core_sources.f] r]
set source_lines [split [read $fh] "\n"]
close $fh
foreach rel $source_lines {
    set rel [string trim $rel]
    if {$rel eq ""} {continue}
    set src [file join $project_root $rel]
    if {[file extension $src] eq ".v"} {
        read_verilog $src
    } else {
        read_verilog -sv $src
    }
}
set_property top caitsithe_export_core [current_fileset]
update_compile_order -fileset sources_1
# Non-project synthesis alternative can be used if project-run restrictions apply.
launch_runs synth_1 -jobs 2
wait_on_run synth_1
open_run synth_1
report_utilization -file [file join $project_root build export_core_utilization.rpt]
report_timing_summary -file [file join $project_root build export_core_timing.rpt]
puts "EXPORT_CORE synthesis reports generated in build/"
