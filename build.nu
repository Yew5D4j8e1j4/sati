#!/usr/bin/env nu

def main [
    --shaders
    --shared-sdl
] {
    cd $env.FILE_PWD
    if $shaders {
        for shader in [quad.vert quad.frag present.vert present.frag] {
            let source = $"src/renderer/shaders/($shader)"
            ^glslc --target-env=vulkan1.0 $source -o $"($source).spv"
            if $env.LAST_EXIT_CODE != 0 { error make {msg: $"glslc failed for ($source)"} }
        }
    }

    if $shared_sdl {
        ^odin check src -no-entry-point -define:SATI_SYSTEM_SDL=true
    } else {
        ^odin check src -no-entry-point
    }
    if $env.LAST_EXIT_CODE != 0 { error make {msg: "Odin source check failed for src."} }
}
