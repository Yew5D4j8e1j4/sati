#!/bin/sh
# Build sati.
#
#   ./build.sh              build into builds/sati
#   ./build.sh run          build, then run it
#   ./build.sh --shaders    compile shaders/*.vert and *.frag before building
#
# The flag composes with the action, so `./build.sh run --shaders` recompiles the
# shaders, builds, then runs.
#
# Shaders are opt-in because they change far less often than the code.
# sati/renderer_pipeline.odin #load-s them into the binary at compile time, so a stale
# .spv builds cleanly and silently draws the previous shader: after editing a
# shader, the --shaders flag is what makes the change real.
set -eu
cd "$(dirname "$0")"

OUT=builds/sati
SHADER_TARGET=vulkan1.0

action=build
shaders=0
for arg in "$@"; do
	case "$arg" in
		--shaders)
			shaders=1
			;;
		run)
			action=run
			;;
		*)
			echo "usage: $0 [run] [--shaders]" >&2
			exit 2
			;;
	esac
done

if [ "$shaders" -eq 1 ]; then
	if ! command -v glslc >/dev/null 2>&1; then
		echo "build.sh: glslc not found in PATH" >&2
		echo "build.sh: glslc comes with shaderc or the Vulkan SDK" >&2
		exit 1
	fi
	echo "shaders: $SHADER_TARGET"
	glslc --target-env="$SHADER_TARGET" shaders/quad.vert -o shaders/quad.vert.spv
	glslc --target-env="$SHADER_TARGET" shaders/quad.frag -o shaders/quad.frag.spv
	glslc --target-env="$SHADER_TARGET" shaders/present.vert -o shaders/present.vert.spv
	glslc --target-env="$SHADER_TARGET" shaders/present.frag -o shaders/present.frag.spv
fi

if ! command -v odin >/dev/null 2>&1; then
	echo "build.sh: odin not found in PATH" >&2
	exit 1
fi

mkdir -p builds

echo "build: $OUT"
odin build src -o:none -out:"$OUT"

if [ "$action" = run ]; then
	exec "$OUT"
fi
