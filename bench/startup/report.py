#!/usr/bin/env python3
"""Generate tables from raw run.py samples; all reported durations are milliseconds."""
import argparse
from collections import defaultdict
import csv
import gzip
import json
from math import ceil
from pathlib import Path
from statistics import median

from cases import CASES

END = dict.fromkeys(CASES, "done") | {"demo":"submit", "text-sati":"submit",
                                    "blank-sati":"submit", "gpu-clear":"submit"}
# Pin the meaningful boundaries, including teardown (which is NOT load time).
PHASES = [
    ("Spawn → main", None, "main"),
    ("Allocate/zero state", "main", "state"),
    ("SDL video init", "state", "sdl"),
    ("Hidden window", "sdl", "platform"),
    ("Scratch allocation", "platform", "scratch"),
    ("Clay setup", "scratch", "clay"),
    ("Vulkan device setup", "clay", "device"),
    ("Claim window", "device", "claim"),
    ("Two graphics pipelines", "claim", "pipelines"),
    ("Remaining GPU resources/logging", "pipelines", "init"),
    ("Load font", "init", "font"),
    ("Events and begin frame", "font", "frame_begin"),
    ("Build demo UI", "frame_begin", "end_layout_start"),
    ("Clay EndLayout", "end_layout_start", "end_layout_end"),
    ("Hit tests, paint prep, show window", "end_layout_end", "show"),
    ("Acquire, render, submit", "show", "submit"),
    ("Submit → GPU idle", "submit", "idle"),
    ("After idle → process exit", "idle", "exit"),
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("raw", type=Path)
    parser.add_argument("dest", type=Path)
    args = parser.parse_args()
    args.dest.mkdir(parents=True, exist_ok=True)
    openfile = gzip.open if args.raw.suffix == ".gz" else open
    stats = defaultdict(list)
    first = {}
    def record(key, i, ns):
        if not i:
            first[key] = ns/1e6
        else:
            stats[key].append(ns/1e6)
    with openfile(args.raw, "rt") as f:
        for line in f:
            r = json.loads(line)
            case, opt, i = r["case"], r["opt"], r["i"]
            prefix = (case,opt,r.get("variant","default"))
            if r["kind"] == "run":
                m = r["marks"] | {"exit":r["ns"]}
                for metric, ns in m.items():
                    record(prefix+(metric,),i,ns)
                if case == "demo":
                    for label, a, b in PHASES:
                        record(prefix+(label,),i,m[b]-(m[a] if a else 0))
            else:
                record(prefix+(r["kind"],),i,r["ns"])
    def p95(s):
        return sorted(s)[ceil(.95*len(s))-1]
    with (args.dest/"summary.csv").open("w") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(["case","opt","variant","metric","n_warm","first_ms","median_ms","p95_ms"])
        for k,s in sorted(stats.items()):
            w.writerow([*k,len(s),*(f"{x:.4f}" for x in [first[k],median(s),p95(s)])])
    lines = ["# Measured startup ladder", "", "Milliseconds. `median / p95` excludes round zero. "
             "Each binary starts in a fresh process. GPU endpoints are first nonempty swapchain submissions, "
             "not display scanout. `summary.csv` includes first observations, all milestones and process exit.", ""]
    def show(case,opt,metric,variant="default"):
        s = stats.get((case,opt,variant,metric))
        return f"{median(s):.2f} / {p95(s):.2f}" if s else "—"
    for opt in ("none","speed"):
        if not any(k[1]==opt for k in stats):
            continue
        lines += [f"## `-o:{opt}`", "", "| Program | Full build | Launch → main | Launch → ready¹ |",
                  "|---|---:|---:|---:|"]
        for case in CASES:
            if (case,opt,"default","main") in stats:
                lines.append(f"| {case} | {show(case,opt,'build')} | {show(case,opt,'main')} | {show(case,opt,END[case])} |")
        lines.append("")
    lines += ["¹ Ready = named operation completed; for the four rendered GPU cases, first frame submitted. "
              "`gpu` stops after claiming the hidden window; `window-clay` does not show it. "
              "`headless-sati` runs a complete headless frame.", "",
              "## Demo phase durations", "", "| Phase | `-o:none` | `-o:speed` |", "|---|---:|---:|"]
    for label,_,_ in PHASES:
        lines.append(f"| {label} | {show('demo','none',label)} | {show('demo','speed',label)} |")
    lines.extend(["", f"Optional rebuild of all four shaders: **{show('4 shaders','glslc','shader-build')} ms**."])
    if ("demo","none","icd","submit") in stats:
        lines += ["", "## Vulkan driver discovery A/B", "", "Same executable, interleaved launches. "
                  "Only the child process's `VK_DRIVER_FILES` differs.", "",
                  "| Endpoint | Mode | Default drivers | Selected ICD |", "|---|---|---:|---:|"]
        for case,metric in (("gpu","claim"),("demo","Vulkan device setup"),("demo","submit")):
            for opt in ("none","speed"):
                lines.append(f"| {case}: {metric} | {opt} | {show(case,opt,metric)} | {show(case,opt,metric,'icd')} |")
    (args.dest/"timings.md").write_text("\n".join(lines)+"\n")


if __name__ == "__main__":
    main()
