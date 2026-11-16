# Synthesizes TAGGED_EXPORT tag-RAM-backed top. Reference Artix-7 only; no pin constraints.
set root [file normalize [file join [file dirname [info script]] ..]]
set part_name xc7a35tcpg236-1
if {[info exists ::env(CAITSITHE_PART)]} {set part_name $::env(CAITSITHE_PART)}
create_project caitsithe_tagged_export_build [file join $root build vivado_tagged_export] -part $part_name -force
set fh [open [file join $root scripts caitsithe_sources.f] r]
set lines [split [read $fh] "\n"]
close $fh
foreach rel $lines {
 set rel [string trim $rel]
 if {$rel eq ""} {continue}
 set src [file join $root $rel]
 if {[file extension $src] eq ".v"} {read_verilog $src} else {read_verilog -sv $src}
}
set_property top caitsithe_top [current_fileset]
update_compile_order -fileset sources_1
launch_runs synth_1 -jobs 2
wait_on_run synth_1
open_run synth_1
report_utilization -file [file join $root build tagged_export_utilization.rpt]
report_timing_summary -file [file join $root build tagged_export_timing.rpt]
puts "TAGGED_EXPORT reference reports in build/"
