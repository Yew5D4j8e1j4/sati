#!/usr/bin/env nu

def main [
    action?: string
    --shaders
] {
    cd $env.FILE_PWD

    if $shaders {
        for shader in [quad.vert quad.frag present.vert present.frag] {
            let source = $"shaders/($shader)"
            ^glslc --target-env=vulkan1.0 $source -o $"($source).spv"
        }
    }

    let linker = if $nu.os-info.name == "linux" and not (which ld.lld | is-empty) {
        "-linker:lld"
    } else {
        "-linker:default"
    }

    let windows = ($nu.os-info.name == "windows")
    let executable = if $windows { "./demo.exe" } else { "./demo" }
    ^odin build src -o:none $linker $"-out:($executable)"

    if $action == "run" {
        if $windows {
            ^$executable
        } else {
            exec $executable
        }
    }
}
