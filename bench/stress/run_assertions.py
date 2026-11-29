#!/usr/bin/env python3
"""Run each invalid API call in its own process and check the exact assertion."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CASES = {
    "layout": {
        "fit-min": "Sati: fit minimum cannot be negative",
        "fit-max": "Sati: fit maximum cannot be negative",
        "fit-order": "Sati: fit minimum cannot exceed its maximum",
        "grow-min": "Sati: grow minimum cannot be negative",
        "grow-max": "Sati: grow maximum cannot be negative",
        "grow-order": "Sati: grow minimum cannot exceed its maximum",
        "fixed-negative": "Sati: fixed size cannot be negative",
        "percent-negative": "Sati: percent must be a 0..1 fraction",
        "percent-big": "Sati: percent must be a 0..1 fraction",
        "scroll-outside-frame": "state.in_frame",
    },
    "app": {
        "uninitialized": "Sati: init must succeed first",
        "double-init": "Sati: context is already initialized",
        "copied-context": "Sati: a live context was copied or moved",
        "end-before-begin": "state.in_frame",
        "begin-twice": "!state.in_frame",
        "deinit-in-frame": "Sati: end the frame before deinit",
        "box-outlives-frame": "Sati: a box scope outlived its frame",
    },
    "ui": {
        "box-outside-frame": "state.in_frame",
        "text-outside-frame": "state.in_frame",
        "focusable-outside-frame": "state.in_frame",
        "gradient-empty": "ui: a linear gradient needs 2..GRADIENT_STOP_MAX stops",
        "gradient-too-many": "ui: a linear gradient needs 2..GRADIENT_STOP_MAX stops",
        "gradient-nested": "Sati: gradient stops must be solid colors",
    },
    "animation": {"animate-outside-frame": "state.in_frame"},
    "input": {
        "nil-event": "event != nil",
        "feed-in-frame": "!state.in_frame",
        "resize-hits-in-frame": "Sati: set hit targets between frames",
        "zero-mouse-button": "event.button.button != 0",
    },
    "fonts": {
        "font-in-frame": "Sati: load fonts between frames",
        "destroy-font-in-frame": "Sati: destroy fonts between frames",
        "fallback-in-frame": "Sati: change font fallbacks between frames",
        "default-font-in-frame": "Sati: change the default font between frames",
    },
    "image": {
        "load-image-headless": "!state.headless",
        "destroy-image-in-frame": "!state.in_frame",
        "image-width-range": "Sati: image width cannot be less than zero",
        "image-height-range": "Sati: image height cannot be less than zero",
    },
    "widget_layouts": {
        "grid-negative-track": "Grid: tracks must be finite and nonnegative",
        "grid-span-overflow": "column >= 0 && column < columns && column_span > 0 && column_span <= columns - column",
        "tilepane-zero-width": "config.tile_width > 0 && !math.is_inf(config.tile_width)",
    },
    "widget_rows": {"list-row-order": "submit visible rows in ascending order"},
    "widgets": {
        "checkbox-nil": "checked != nil",
        "slider-nil": "value != nil",
        "slider-range": "high >= low && !math.is_inf(low) && !math.is_inf(high)",
        "slider-step": "step >= 0",
        "tabs-nil": "selected != nil",
        "radio-nil": "selected != nil",
        "list-nil": "count >= 0 && count <= int(max(u32)) && selected != nil",
        "list-multi-short": "len(config.multi.items) == count",
        "vlist-nil-label": "label != nil",
        "vlist-negative-count": "count >= 0 && count <= int(max(u32)) && selected != nil",
        "disclosure-nil": "expanded != nil",
        "accordion-nil-selection": "selected != nil && draw != nil",
        "accordion-nil-draw": "selected != nil && draw != nil",
        "popup-open-nil": "popup != nil",
        "popup-anchor-empty": "popup.anchor.id != 0",
        "popup-close-nil": "popup != nil",
        "popup-nil": "popup != nil",
        "dropdown-nil-selection": "selected != nil && popup != nil",
        "dropdown-nil-popup": "selected != nil && popup != nil",
        "icon-negative-size": "size >= 0",
        "split-nil-ratio": "ratio != nil && draw != nil",
        "split-nil-draw": "ratio != nil && draw != nil",
        "split-zero-divider": "divider > 0",
        "split-negative-min-first": "first_min >= 0 && second_min >= 0",
        "split-negative-min-second": "first_min >= 0 && second_min >= 0",
        "tree-nil-selection": "selected != nil",
        "tree-expansion-short": "len(expanded) >= len(nodes)",
        "tree-multi-short": "len(config.multi.items) == len(nodes)",
        "tree-cache-short": "len(cache.rows) >= count && len(cache.disabled_rows) >= count && len(cache.entries) >= count",
        "table-negative-count": "row_count >= 0 && row_count <= int(max(u32)) && selected != nil",
        "table-nil-selection": "row_count >= 0 && row_count <= int(max(u32)) && selected != nil",
        "table-nil-sort": "sort_column != nil && sort_descending != nil",
        "table-nil-direction": "sort_column != nil && sort_descending != nil",
        "table-no-columns": "len(config.columns) > 0",
        "table-multi-short": "len(config.multi.items) == row_count",
        "table-no-compare": "!sortable || config.compare != nil",
        "table-cache-short": "len(cache.order) >= row_count",
        "table-column-outside-row": "ui != nil && get_state(ui).layout.ui_box_depth == scope.body.depth + 1",
    },
}


def main():
    failed = 0
    count = 0
    with tempfile.TemporaryDirectory(prefix="sati-assertions-") as temp:
        directory = Path(temp)
        source = directory / "driver.odin"
        binary = directory / ("driver.exe" if os.name == "nt" else "driver")
        shutil.copyfile(HERE / "assertion_driver.odin.in", source)
        subprocess.run(
            ["odin", "build", str(source), "-file", f"-collection:project={ROOT}", f"-out:{binary}"],
            check=True, cwd=ROOT, timeout=60,
        )
        for module, cases in CASES.items():
            for scenario, message in cases.items():
                count += 1
                expected = f"runtime assertion: {ROOT / 'sati' / (module + '.odin')}: {message}"
                try:
                    child = subprocess.run(
                        [str(binary), scenario], capture_output=True, text=True, cwd=ROOT, timeout=5,
                    )
                except subprocess.TimeoutExpired:
                    failed += 1
                    print(f"FAIL {scenario}: timed out")
                    continue
                if child.returncode != 42 or expected not in child.stderr.splitlines():
                    failed += 1
                    print(f"FAIL {scenario}: exit {child.returncode}; {child.stderr.strip()}")
    print(f"{count - failed}/{count} assertion scenarios passed")
    return int(failed != 0)


if __name__ == "__main__":
    raise SystemExit(main())
