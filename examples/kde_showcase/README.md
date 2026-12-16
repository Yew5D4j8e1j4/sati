# Sati KDE widget showcase

From the repository root:

```sh
odin run examples/kde_showcase
```

Or run `odin run .` from this directory. The six-page demo ships its Breeze
images and uses the installed fonts. Qt, KDE development headers, and an asset
export step are unnecessary to run it.

The comparison target is Qt 6.12.1, Breeze 6.8.4, KDE Frameworks 6.32, and the
desktop's measured BreezeGhost color scheme. Pass `--screenshot-palette` to
use the older screenshot colors without changing the icon assets. The separate
[reference exporter](../../tools/kde_showcase_reference/README.md) is only
for regenerating assets or comparing another desktop theme. Screen-color
picking uses KWin's color picker through `busctl` when available.
The title, question, color and font dialogs open as separate modal windows.
File selection uses Sati's native file-dialog provider.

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
