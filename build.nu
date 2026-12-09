#!/usr/bin/env nu

def main [
    action?: string
    --gmail_demo
    --card_canvas
    --shaders
    --shared-sdl
] {
    cd $env.FILE_PWD

    let modes = [$gmail_demo $card_canvas] | where $it
    if $action != null and $action != "run" { error make {msg: $"Unknown action: ($action). Use 'run'."} }
    if ($modes | length) > 1 { error make {msg: "Choose only one example."} }
    if $action == "run" and ($modes | is-empty) {
        error make {msg: "Choose an example to run: --gmail_demo or --card_canvas."}
    }
    if $shaders {
        for shader in [quad.vert quad.frag present.vert present.frag] {
            let source = $"src/shaders/($shader)"
            ^glslc --target-env=vulkan1.0 $source -o $"($source).spv"
            if $env.LAST_EXIT_CODE != 0 { error make {msg: $"glslc failed for ($source)"} }
        }
        if $card_canvas {
            let source = "examples/card_canvas/cards.frag"
            ^glslc --target-env=vulkan1.0 -O $source -o $"($source).spv"
            if $env.LAST_EXIT_CODE != 0 { error make {msg: $"glslc failed for ($source)"} }
        }
    }

    let linker_flag = if $nu.os-info.name == "linux" and not (which ld.lld | is-empty) { "-linker:lld" } else { "-linker:default" }
    let is_windows = ($nu.os-info.name == "windows")
    let sdl_linkage_flag = $"-define:SATI_SYSTEM_SDL=($shared_sdl)"
    if ($modes | is-empty) {
        if $shared_sdl {
            ^odin check src -no-entry-point $sdl_linkage_flag
        } else {
            ^odin check src -no-entry-point
        }
        if $env.LAST_EXIT_CODE != 0 { error make {msg: "Odin source check failed for src."} }
        return
    }

    let name = if $gmail_demo { "gmail_demo" } else { "card_canvas" }
    let target = if $gmail_demo { "examples/gmail" } else { "examples/card_canvas" }
    let suffix = if $is_windows { ".exe" } else { "" }
    let out = $"./($name)($suffix)"
    let optimization = if $card_canvas { "-o:speed" } else { "-o:none" }
    ^odin build $target -build-mode:exe $optimization $linker_flag $sdl_linkage_flag $"-out:($out)"
    if $env.LAST_EXIT_CODE != 0 { error make {msg: $"Odin build failed for ($target)"} }
    if $action == "run" {
        if $is_windows { ^$out } else { exec $out }
    }
}
