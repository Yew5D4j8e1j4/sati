#!/bin/sh
# Build sati.
#
#   ./build.sh            both backends, into build/
#   ./build.sh sdl        SDL_Renderer backend only
#   ./build.sh gpu        SDL_GPU backend only
#   ./build.sh run        build both, then run the SDL_GPU backend
#
# Shaders are compiled first, every time: src/renderer_gpu.odin #load-s them
# into the binary at compile time, so a stale .spv would build successfully and
# silently draw the previous shader.
set -eu
cd "$(dirname "$0")"

OUT_DIR=build
SHADER_TARGET=vulkan1.0

for tool in odin glslc; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		echo "build.sh: $tool not found in PATH" >&2
		echo "build.sh: odin is required; glslc comes with shaderc or the Vulkan SDK" >&2
		exit 1
	fi
done

mkdir -p "$OUT_DIR"

echo "shaders: $SHADER_TARGET"
glslc --target-env="$SHADER_TARGET" shaders/quad.vert -o shaders/quad.vert.spv
glslc --target-env="$SHADER_TARGET" shaders/quad.frag -o shaders/quad.frag.spv
glslc --target-env="$SHADER_TARGET" shaders/present.vert -o shaders/present.vert.spv
glslc --target-env="$SHADER_TARGET" shaders/present.frag -o shaders/present.frag.spv

build_sdl() {
	echo "build: $OUT_DIR/sati (SDL_Renderer)"
	odin build src -out:"$OUT_DIR/sati"
}

build_gpu() {
	echo "build: $OUT_DIR/sati_gpu (SDL_GPU)"
	odin build src -out:"$OUT_DIR/sati_gpu" -define:GPU=true
}

case "${1:-all}" in
	all)
		build_sdl
		build_gpu
		;;
	sdl)
		build_sdl
		;;
	gpu)
		build_gpu
		;;
	run)
		build_sdl
		build_gpu
		exec "$OUT_DIR/sati_gpu"
		;;
	*)
		echo "usage: $0 [all|sdl|gpu|run]" >&2
		exit 2
		;;
esac
