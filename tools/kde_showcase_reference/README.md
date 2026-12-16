# KDE reference asset exporter

This comparison tool is separate from the Odin showcase. From the repository
root, with the Qt 6, KWidgetsAddons, and Fontconfig development files installed:

```sh
out=/tmp/opencode/sati-kde
mkdir -p "$out"/icons
g++ -std=c++17 -fPIC -mno-direct-extern-access -I/usr/include/KF6/KWidgetsAddons \
    tools/kde_showcase_reference/export-icons.cpp $(pkg-config --cflags --libs Qt6Widgets fontconfig) \
    -lKF6WidgetsAddons -o "$out/export-kde-icons"
"$out/export-kde-icons" "$out/icons" breeze
```

Omit `breeze` to export the desktop's current theme. The output also includes
`fonts.tsv`, a reference catalog specific to the machine that exports it.
Use `--assets "$out/icons"` to compare against an alternate export.

## Compare client captures

With the original Qt showcase checkout, Qt 6 and KWidgetsAddons development
files, and Python with Pillow, run from the Sati repository root:

```sh
out=$(mktemp -d /tmp/opencode/sati-compare.XXXXXX)
mkdir "$out/sati"
QT_QPA_PLATFORM=wayland python3 tools/kde_showcase_reference/capture-pages.py \
    "$HOME/Projects/qt-widget-showcase" "$out/qt"
odin run examples/kde_showcase -- --capture "$out/sati"
python3 tools/kde_showcase_reference/compare-pages.py "$out/qt" "$out/sati" "$out/diff"
```

The Qt tool adds a timer to a temporary copy of the original entry point and
uses the original page implementations. Its log records the theme, relevant
palette values, font, locale, scale and drag threshold. The comparator rejects
different image dimensions and returns 1 if any pixel differs. Inspect
`pixels.tsv` and the side-by-side images in the output directory.

These captures exclude compositor decorations and don't synchronize focus or
hover between processes. Match the desktop profile and interaction state for
parity tests; use different-profile results as diagnostics only. The tools are
optional and aren't invoked by the Odin showcase.
