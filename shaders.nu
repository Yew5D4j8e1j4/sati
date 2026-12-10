#!/usr/bin/env nu

def main [] {
    cd $env.FILE_PWD
    for shader in [quad.vert quad.frag present.vert present.frag] {
        let source = $"src/renderer/shaders/($shader)"
        ^glslc --target-env=vulkan1.0 $source -o $"($source).spv"
        if $env.LAST_EXIT_CODE != 0 { error make {msg: $"glslc failed for ($source)"} }
    }
}
