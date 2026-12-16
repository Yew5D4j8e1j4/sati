#!/usr/bin/env python3
"""Compare six lossless, client-aligned captures of matching showcase states."""

import argparse
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw


PAGES = ("controls", "editors", "views", "dialogs", "layouts", "kde-widgets")


def compare(reference: Path, candidate: Path, output: Path) -> bool:
    output.mkdir(parents=True, exist_ok=True)
    exact = True
    report = ["page\twidth\theight\tchanged_pixels\tmax_channel_error\tdiff_bounds"]
    for index, name in enumerate(PAGES):
        filename = f"page-{index}.png"
        qt = Image.open(reference / filename).convert("RGB")
        sati = Image.open(candidate / filename).convert("RGB")
        if qt.size != sati.size:
            raise ValueError(f"{name}: reference {qt.size} != candidate {sati.size}; do not rescale")
        diff = ImageChops.difference(qt, sati)
        bounds = diff.getbbox()
        red, green, blue = diff.split()
        peak = ImageChops.lighter(red, ImageChops.lighter(green, blue))
        changed = sum(peak.histogram()[1:])
        maximum = max(high for _, high in diff.getextrema())
        width, height = qt.size
        report.append(f"{name}\t{width}\t{height}\t{changed}\t{maximum}\t{bounds}")
        exact = exact and bounds is None

        diff.save(output / f"{name}-difference.png")
        board = Image.new("RGB", (width * 3, height + 24), "white")
        draw = ImageDraw.Draw(board)
        for column, (label, image) in enumerate((
            ("Sati", sati), ("Qt", qt),
            ("Absolute difference x6", diff.point(lambda channel: min(255, channel * 6))),
        )):
            x = column * width
            draw.text((x + 8, 6), label, fill="black")
            board.paste(image, (x, 24))
        board.save(output / f"{name}.png")

    results = "\n".join(report) + "\n"
    (output / "pixels.tsv").write_text(results)
    print(results, end="")
    return exact


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    return 0 if compare(args.reference, args.candidate, args.output) else 1


if __name__ == "__main__":
    raise SystemExit(main())
