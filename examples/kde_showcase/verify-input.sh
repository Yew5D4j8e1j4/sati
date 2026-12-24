#!/usr/bin/env bash
set -euo pipefail

case $# in
    2|3) ;;
    *) echo "Usage: $0 GALLERY_BINARY [ICON_DIRECTORY] OUTPUT_DIRECTORY" >&2; exit 2 ;;
esac

source_dir=$(dirname "$(realpath "$0")")/verify
build=$(mktemp -d)
trap 'rm -f "$build"/{pointer,keyboard}.{c,h} "$build/wayland-input"; rmdir "$build"' EXIT

for protocol in pointer keyboard; do
    wayland-scanner client-header "$source_dir/$protocol.xml" "$build/$protocol.h"
    wayland-scanner private-code "$source_dir/$protocol.xml" "$build/$protocol.c"
done
read -ra flags <<< "$(pkg-config --cflags --libs wayland-client xkbcommon)"
"${CC:-cc}" -O2 -I"$build" "$source_dir/wayland-input.c" "$build/pointer.c" "$build/keyboard.c" \
    -o "$build/wayland-input" "${flags[@]}"

python3 -B "$source_dir/replay.py" "$build/wayland-input" "$@"