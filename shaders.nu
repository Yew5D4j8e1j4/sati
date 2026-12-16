#!/usr/bin/env nu

def main [] {
    cd $env.FILE_PWD
    for shader in [bin_coarse.comp bin_fine.comp paint_tiles.comp present.vert present.frag] {
        let source = $"src/renderer/shaders/($shader)"
        ^glslc --target-env=vulkan1.1 $source -o $"($source).spv"
        if $env.LAST_EXIT_CODE != 0 { error make {msg: $"glslc failed for ($source)"} }
    }
}
