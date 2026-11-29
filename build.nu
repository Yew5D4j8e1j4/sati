#!/usr/bin/env nu

# Build the Sati demo into builds/sati. Pass `run` to launch it after building.
# Shader compilation is opt-in: Odin embeds the existing SPIR-V files.
def main [
    action?: string # Pass `run` to launch the demo.
    --shaders       # Recompile the shaders before building.
] {
    if $action != null and $action != "run" {
        error make {msg: "usage: ./build.nu [run] [--shaders]"}
    }
    cd $env.FILE_PWD

    if (which odin | is-empty) {
        error make {msg: "odin not found in PATH"}
    }

    if $shaders {
        if (which glslc | is-empty) {
            error make {msg: "glslc not found in PATH; install shaderc or the Vulkan SDK"}
        }

        let target = "--target-env=vulkan1.0"
        print "shaders: vulkan1.0"
        for shader in [quad.vert quad.frag present.vert present.frag] {
            let source = $"shaders/($shader)"
            ^glslc $target $source -o $"($source).spv"
        }
    }

    let out = "builds/sati"
    let linker = if $nu.os-info.name == "linux" and not (which ld.lld | is-empty) {
        "-linker:lld"
    } else {
        "-linker:default"
    }
    mkdir builds
    print $"build: ($out)"
    ^odin build src -overlay:production.overlay.json -o:none $linker $"-out:($out)"

    if $action == "run" {
        exec $"./($out)"
    }
}
