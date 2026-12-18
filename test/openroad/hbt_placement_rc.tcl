# Run with the local OpenROAD: openroad -no_init -exit test/openroad/hbt_placement_rc.tcl
set here [file dirname [file normalize [info script]]]
set platform [file normalize [file join $here ../../platforms/asap7_nangate45_3D]]
read_liberty [file join $platform lib_bottom NangateOpenCellLibrary_typical.bottom.processed.lib]
read_liberty [file join $platform lib_upper NLDM asap7sc7p5t_INVBUF_RVT_FF_nldm_220122.upper.processed.lib]
read_lef [file join $platform lef asap7_nangate45_2A6M10M.lef]
read_lef [file join $platform lef_bottom NangateOpenCellLibrary.macro.mod.bottom.processed.lef]
read_lef [file join $platform lef_upper asap7sc7p5t_28_R_1x_220121a.upper.processed.lef]
read_def [file join $here hbt_placement_rc.def]
source [file join $platform setRC_2A6M10M.tcl]

proc net_caps {spef args} {
  estimate_parasitics -placement -spef_file $spef {*}$args
  set stream [open $spef r]
  set caps {}
  while {[gets $stream line] >= 0} {
    if {[regexp {^\*D_NET (\S+) (\S+)} $line -> name cap]} {
      dict set caps $name $cap
    }
  }
  close $stream
  return $caps
}

set info_stream [file tempfile hbinfo]
set alternate_stream [file tempfile alternate]
set inline_stream [file tempfile inline]
close [file tempfile spef]
try {
  # The first site coincides with src/Z. Its two planar legs have the same
  # total length as the original two-pin wire, isolating the bond capacitance.
  set data {"grids":[{"x":2465,"y":2715},{"x":40000,"y":40000}],"hbCoordinates":{"crossing":{"x":2000,"y":2000}}}
  puts $info_stream [format "{%s}" $data]
  close $info_stream
  set index_stream [open ${hbinfo}.MapIdx.json w]
  puts $index_stream {[0]}
  close $index_stream
  puts $alternate_stream {[1]}
  close $alternate_stream
  puts $inline_stream [format {{%s,"MapIdx":[1]}} $data]
  close $inline_stream

  set flat [net_caps $spef]
  set near [net_caps $spef -hbt_info $hbinfo]
  set far [net_caps $spef -hbt_info $hbinfo -hbt_mapidx $alternate]
  set combined [net_caps $spef -hbt_info $inline]
  set restored [net_caps $spef]
  if {abs([dict get $near crossing] - [dict get $flat crossing] - 0.6) > 0.0001} {
    error "The two HBT endpoints should add 0.6 fF with the bond on the driver: $flat -> $near"
  }
  if {[dict get $far crossing] <= [dict get $near crossing]} {
    error "Moving only the HBT away from both pins should increase crossing-net capacitance: $near -> $far"
  }
  if {[dict get $near local] != [dict get $flat local] ||
      [dict get $far local] != [dict get $flat local]} {
    error "Unlisted same-tier net changed: $flat / $near / $far"
  }
  foreach net {crossing local} {
    if {[dict get $combined $net] != [dict get $far $net] ||
        [dict get $restored $net] != [dict get $flat $net]} {
      error "Incorrect inline assignment or retained mapping for $net"
    }
  }
  puts "PASS: crossing-net capacitance (SPEF units) near=[dict get $near crossing] far=[dict get $far crossing]"
} finally {
  file delete -force $hbinfo ${hbinfo}.MapIdx.json $alternate $inline $spef
}
