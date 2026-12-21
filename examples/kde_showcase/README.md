# Sati KDE widget showcase

From the repository root:

```sh
odin run examples/kde_showcase -o:speed
```

Or run `odin run . -o:speed` from this directory. The six-page demo ships its Breeze
images and uses the installed fonts. Qt, KDE development headers, and an asset
export step are unnecessary to run it.

The comparison target is Qt 6.12.1, Breeze 6.8.4, KDE Frameworks 6.32, and the
desktop's measured BreezeGhost color scheme. Pass `--screenshot-palette` to
use the older screenshot colors without changing the icon assets. The separate
[reference exporter](../../tools/kde_showcase_reference/README.md) is only
for regenerating assets or comparing another desktop theme. Screen-color
picking uses KWin's color picker through `busctl` when available.
The title, question, color and font dialogs open as separate modal windows.
On Windows, drag the empty space beside **Go** and **View** or the page heading
to move the window. Menu items, editors, and other controls keep their own input.

## Drag and drop

Open **Drag and drop** in the sidebar to move items between **To review**
and **Reviewed**. On Windows, drag the release-notes text into another app
that accepts dropped text,
or drop files or selected text from another app onto the showcase window.
`--trace-input` prints drag results.

The interactive CPU showcase uses Sati's native Wayland backend when
`WAYLAND_DISPLAY` is set. Pass `--sdl` for the SDL CPU backend, including its
desktop file picker. GPU modes, `--capture`, and the SDL event-injection
benchmark below use SDL.

## Live-window benchmark

```sh
odin build examples/kde_showcase -o:speed -linker:lld -out:/tmp/opencode/kde-showcase
/tmp/opencode/kde-showcase --cpu --bench-live layouts_divider --bench-out /tmp/opencode/layouts.csv
```

The other scenarios are `views_divider`, `window_resize`, and
`window_resize_views`. Pass `--igpu` to exercise the SDL GPU path. Divider
steps inject SDL events and record release separately; resize steps change the
client size programmatically. Use `drain_limit` to identify steps cut short
by the attempt cap. `published` describes Sati geometry;
`render_result` and `cpu_output` identify backend work. A GPU `Unchanged`
frame can publish geometry without submitting a new image. GPU intervals time
CPU calls into the driver. For compositor-driven resize and presentation
measurements, see [showcase latency](../../docs/kde-showcase-latency.md).

## Verification

```sh
out=/tmp/opencode/sati-kde
mkdir -p "$out/sati"
odin build examples/kde_showcase -out:"$out/kde-showcase"
"$out/kde-showcase" --capture "$out/sati"
examples/kde_showcase/verify-input.sh "$out/kde-showcase" "$out/input"
```

The replay uses `xdotool` and ImageMagick's `import` against an actual XWayland
window. It checks tab selection on press, no reorder below threshold, reorder
while held, selection after release, and keyboard navigation. It also checks
slider page-repeat, left and middle dragging, release outside the slider,
dial values across the bottom gap, editable fields, calendar navigation and Escape,
shortcut recording and completion, dialog results, editor undo, and KDE date,
indicator, swatch, and editable-list interactions.
It also checks sidebar search across page content and combo choices, no-match
and clear behavior, and opening, using, and dismissing the Go and View menus
by mouse and keyboard. View opens a menu with a checkable Inspector action.
The Inspector shows the current page heading and supports closing and resizing
in place.
On Editors it also checks splitting and unlisting a bullet, Undo/Redo of
block changes, structured copy/paste, toolbar Bold, and splitter dragging.
The dialog portion checks the child window dimensions, transient parent,
modality, title-dialog movement and focus return. It also resizes the font
picker, edits the centered sample, and checks font-size navigation and cancel.

The reference showcase defaults to stationary tabs. The drag comparison
explicitly enables `setMovable(true)`; [QTabBar's implementation](https://github.com/qt/qtbase/blob/v6.12.1/src/widgets/widgets/qtabbar.cpp)
supplies the animation and drag behavior for horizontal left-to-right tabs.

The screenshots demonstrate layout and painting differences, particularly font
rasterization and some popup and control states.
Replay coordinates and font-picker expectations target the reference desktop at
scale 1 with Noto Sans. The replay verifies interactions; its screenshots are
artifacts for the separate pixel comparison.

The date/time editors target the reference desktop's US short format. Other
locales, overflow and RTL tabs, and all focus, keyboard, and hover combinations
have not been verified. The font preview uses
the selected face, including indexed faces in collections. Discovery through
Fontconfig provides the Any writing-system view; the optional reference
catalog also provides writing-system groups.
