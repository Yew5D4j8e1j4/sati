# Bundled Clay

The Odin bindings link against prebuilt Clay 0.14 libraries. They are based on
[upstream `e6cc369`](https://github.com/nicbarker/clay/tree/e6cc36941ab2af5d81107617039d6f527a1c660b)
with [`text-measurement.patch`](text-measurement.patch) applied. Sati's measurement
callback measures a shaped run, including letter spacing. The patch makes Clay
use those widths for natural size, wrapping and alignment rather than adding
independently shaped word widths.
It also preserves a single render command for `CLAY_TEXT_WRAP_NONE`, leaving
the backend to display explicit line breaks inline.

[`floating-clips.patch`](floating-clips.patch) preserves the source clipping
element and its axes for floating paint scopes and uses those same axes for
pointer hit testing.

To regenerate the libraries, check out that upstream commit and run
`sh sati/vendor/clay/rebuild.sh /path/to/upstream/clay.h` with Clang, `llvm-ar` and `patch`.
Normal Odin builds use the committed libraries and do not require Clang.
