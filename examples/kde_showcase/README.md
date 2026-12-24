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

Open **Drag and drop** in the sidebar or launch with `--drag-and-drop`. Move
items between **To review** and **Reviewed**. On Windows and native Wayland,
drag the release-notes text into an app that accepts dropped text, or drop
files or selected text onto the showcase window. The example accepts Copy
drops while this page is open. On Wayland it reads local paths from
`text/uri-list` and UTF-8 from the text MIME offers. `--trace-input` prints
drag results.

On Linux, the showcase uses Sati's native Wayland backend.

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

## Native Wayland input replay on Niri

```sh
out=/tmp/opencode/sati-kde
mkdir -p "$out"
for renderer in cpu igpu dgpu; do
    odin build examples/kde_showcase -o:speed -linker:lld \
        -define:SATI_SHOWCASE_GPU="$renderer" -out:"examples/kde_showcase/kde-showcase_$renderer"
done
examples/kde_showcase/verify-input.sh examples/kde_showcase/kde-showcase_cpu "$out/input"
```

Run from a Niri session with one scale-1 output and an empty workspace other
than workspace 1. The replay uses the running compositor, opens the showcase on
that spare workspace, then returns focus to the original window. Keep the
replay workspace focused until it finishes. It requires Python 3, a C compiler,
`pkg-config`, `wayland-scanner`, and the Wayland and xkbcommon development
libraries. It injects real Wayland pointer and keyboard events and saves
screenshots, app logs, and compositor/protocol traces in the output directory.
Niri's screenshot action also puts the captured image on the clipboard.

Set `SATI_REPLAY_CASE` to a comma-separated list to run selected scenarios:
`controls,layouts,dialogs,editors,views,kde-widgets,navigation,drag-and-drop,window-move`.
The coordinates and expected widget text target the 1010×690 Noto Sans fixture
with a US keyboard layout and US date/time formatting.

For separate page captures without the replay:

```sh
mkdir -p "$out/pages"
examples/kde_showcase/kde-showcase_cpu --capture "$out/pages"
```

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
