#!/usr/bin/env nu

def main [
    action?: string
    --shaders
    --shared-sdl  # Link against the installed SDL libraries instead of the static bundle.
] {
    cd $env.FILE_PWD

    if $shaders {
        for shader in [quad.vert quad.frag present.vert present.frag] {
            let source = $"shaders/($shader)"
            ^glslc --target-env=vulkan1.0 $source -o $"($source).spv"
        }
    }

    let linker_flag = if $nu.os-info.name == "linux" and not (which ld.lld | is-empty) {
        "-linker:lld"
    } else {
        "-linker:default"
    }

    let is_windows = ($nu.os-info.name == "windows")
    let demo_path = if $is_windows { "./demo.exe" } else { "./demo" }
    let sdl_linkage_flag = $"-define:SATI_SYSTEM_SDL=($shared_sdl)"
    ^odin build src -o:none $linker_flag $sdl_linkage_flag $"-out:($demo_path)"

    if $action == "run" {
        if $is_windows {
            ^$demo_path
        } else {
            exec $demo_path
        }
    }
}
