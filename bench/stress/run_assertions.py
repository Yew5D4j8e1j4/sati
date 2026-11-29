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
    "ui": {"box-outside-frame": "state.in_frame", "text-outside-frame": "state.in_frame"},
    "animation": {"animate-outside-frame": "state.in_frame"},
    "input": {
        "nil-event": "event != nil",
        "feed-in-frame": "!state.in_frame",
        "resize-hits-in-frame": "Sati: set hit targets between frames",
    },
    "fonts": {"font-in-frame": "Sati: load fonts between frames"},
    "image": {
        "load-image-headless": "!state.headless",
        "destroy-image-in-frame": "!state.in_frame",
        "image-width-range": "Sati: image width cannot be less than zero",
        "image-height-range": "Sati: image height cannot be less than zero",
    },
    "widgets": {
        "checkbox-nil": "checked != nil",
        "slider-nil": "value != nil",
        "slider-range": "high >= low && !math.is_inf(low) && !math.is_inf(high)",
        "slider-step": "step >= 0",
        "tree-expansion-short": "len(expanded) >= len(nodes)",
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
