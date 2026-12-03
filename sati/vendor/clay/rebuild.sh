#!/bin/sh
# Rebuild the checked-in libraries from the pinned Clay header.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

if [ "$#" -ne 1 ]; then
	printf 'Usage: sh %s /path/to/upstream/clay.h\n' "$0" >&2
	exit 2
fi
if [ "$(git hash-object "$1")" != "7d9cf4cc7a918d1bdd766867c180851c949a3310" ]; then
	printf 'Expected the Clay header from e6cc36941ab2af5d81107617039d6f527a1c660b\n' >&2
	exit 1
fi

tmp=$(mktemp -d)
trap 'rm -f "$tmp"/clay.h "$tmp"/clay-*.o "$tmp"/clay-*.a "$tmp"/clay.lib && rmdir "$tmp"' EXIT
cp "$1" "$tmp/clay.h"
patch -s "$tmp/clay.h" "$here/text-measurement.patch"
patch -s "$tmp/clay.h" "$here/floating-clips.patch"
patch -s "$tmp/clay.h" "$here/capacity.patch"
patch -s "$tmp/clay.h" "$here/root-sort.patch"
patch -s "$tmp/clay.h" "$here/measurement-reclamation.patch"

compile() {
	clang --target="$1" -x c -std=c99 -ffreestanding -DCLAY_IMPLEMENTATION -O2 -c "$tmp/clay.h" -o "$tmp/$2"
}

compile x86_64-unknown-linux-gnu clay-linux.o
compile x86_64-apple-darwin clay-mac.o
compile arm64-apple-darwin clay-arm.o
compile x86_64-pc-windows-msvc clay.lib
compile wasm32 clay-wasm.o

llvm-ar rcs "$tmp/clay-linux.a" "$tmp/clay-linux.o"
llvm-ar --format=darwin rcs "$tmp/clay-mac.a" "$tmp/clay-mac.o"
llvm-ar --format=darwin rcs "$tmp/clay-arm.a" "$tmp/clay-arm.o"

mv "$tmp/clay-linux.a" "$here/linux/clay.a"
mv "$tmp/clay-mac.a" "$here/macos/clay.a"
mv "$tmp/clay-arm.a" "$here/macos-arm64/clay.a"
mv "$tmp/clay.lib" "$here/windows/clay.lib"
mv "$tmp/clay-wasm.o" "$here/wasm/clay.o"
