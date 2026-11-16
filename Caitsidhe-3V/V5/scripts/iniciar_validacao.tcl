# Execute with source in the Tcl Console of the Vivado opened by the user.
# Does not create a MicroBlaze system or close the GUI.
set validation_root [file normalize [file join [file dirname [info script]] ..]]
set validation_script [file join $validation_root scripts vivado_review_xsim.tcl]
puts "Caitsithe: Vivado [version -short]"
puts "Dispositivos encontrados nesta sessao: [llength [get_parts -quiet]]"
foreach scenario {axi_lite axi_export tagged_export} {
    puts "Caitsithe: iniciando $scenario"
    set argc 1
    set argv [list $scenario]
    if {[catch {source $validation_script} validation_error]} {
        error "Caitsithe: $scenario nao concluiu. Preserve o primeiro erro mostrado acima. Detalhe: $validation_error"
    }
}
puts "Caitsithe: tres cenarios RTL concluidos. A integracao MicroBlaze V e a proxima etapa."
