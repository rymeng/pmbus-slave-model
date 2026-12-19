# Run with: vivado -mode batch -source pmbus-slave-model.scripts/build/build.tcl
# Optional parallelism: add -tclargs 4 (default: 4 jobs).

set project_root [file normalize [file join [file dirname [info script]] .. ..]]
set project_file [file join $project_root pmbus-slave-model.xpr]

if {![file isfile $project_file]} {
    error "Vivado project not found: $project_file"
}

set jobs 4
if {[llength $argv] > 1} {
    error "Expected at most one argument: number of parallel jobs"
}
if {[llength $argv] == 1} {
    set jobs [lindex $argv 0]
    if {![string is integer -strict $jobs] || $jobs < 1} {
        error "Parallel job count must be a positive integer: $jobs"
    }
}

proc check_run {name} {
    set run [get_runs $name]
    set status [get_property STATUS $run]
    set progress [get_property PROGRESS $run]
    puts "$name: $status ($progress)"
    if {$progress ne "100%" || ![string match "*Complete*" $status]} {
        error "$name did not complete successfully: $status ($progress)"
    }
}

cd $project_root
open_project $project_file

reset_run impl_1
reset_run synth_1

puts "Starting synthesis with $jobs job(s)"
launch_runs synth_1 -jobs $jobs
wait_on_run synth_1
check_run synth_1

puts "Starting implementation and bitstream generation with $jobs job(s)"
launch_runs impl_1 -to_step write_bitstream -jobs $jobs
wait_on_run impl_1
check_run impl_1

set bit_dir [file join $project_root pmbus-slave-model.runs impl_1]
set bit_files [glob -nocomplain -directory $bit_dir *.bit]
if {[llength $bit_files] != 1} {
    error "Expected one bitstream in $bit_dir, found [llength $bit_files]"
}

puts "Bitstream: [file normalize [lindex $bit_files 0]]"
close_project
