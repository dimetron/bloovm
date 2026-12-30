#!/usr/bin/env python3
"""Reports which functions of app/ ran, from the counters of an instrumented program.

usage: coverage.py PROFDATA_TEXT MINIMUM_PERCENT
PROFDATA_TEXT is the output of `llvm-profdata show --all-functions --counts`.
"""
import pathlib
import re
import sys

APP = pathlib.Path(__file__).resolve().parent.parent / "app"


def defined():
    """{function: file:line}, of everything but tests."""
    out = {}
    for path in sorted(APP.glob("*.blood")):
        if path.name.endswith("_tests.blood"):
            continue
        space = ""
        for number, line in enumerate(path.read_text().splitlines(), 1):
            if m := re.match(r"namespace ([\w.]+)", line):
                space = m[1]
            elif m := re.match(r"(?:pub )?fn ([\w.]+)", line):
                out[f"{space}.{m[1]}"] = f"{path.name}:{number}"
    return out


def counters(text):
    """{function: [counters]}. One source function can have several copies; their counters are joined."""
    out = {}
    name = None
    for line in text.splitlines():
        if m := re.match(r"  (\S.*):$", line):
            m = re.search(r"\$bloovm_(bloovm\.[\w.]+?)(?:_[0-9a-f]{20,})?\$", m[1])
            name = m[1] if m else None
        elif name and (m := re.match(r"    Block counts: \[(.*)\]", line)):
            out.setdefault(name, []).extend(int(n) for n in m[1].split(",") if n.strip())
    return out


def main():
    places, counts = defined(), counters(pathlib.Path(sys.argv[1]).read_text())
    files, missed, unknown = {}, [], []
    for name, place in places.items():
        row = files.setdefault(place.split(":")[0], [0, 0, 0, 0])
        if name not in counts:
            unknown.append(f"{place} {name}")
            continue
        blocks = counts[name]
        ran = any(blocks)
        row[0] += ran
        row[1] += 1
        row[2] += sum(1 for b in blocks if b)
        row[3] += len(blocks)
        if not ran:
            missed.append(f"{place} {name}")
    if not counts:
        sys.exit("no counters of bloovm in this profile")
    total = [sum(column) for column in zip(*files.values())]
    print(f"{'file':20}{'functions':>16}{'blocks':>18}")
    for name, r in [*files.items(), ("all", total)]:
        if r[1]:
            print(f"{name:20}{r[0]:>5}/{r[1]:<4}{100 * r[0] / r[1]:>5.0f}%{r[2]:>7}/{r[3]:<5}{100 * r[2] / r[3]:>4.0f}%")
    print("\nnever ran:", *(missed or ["nothing"]), sep="\n  ")
    if unknown:
        print("\nnot in the program (unused, or merged into a caller):", *unknown, sep="\n  ")
    percent = 100 * total[0] / total[1]
    if percent < float(sys.argv[2]):
        sys.exit(f"\n{percent:.1f}% of the functions ran, at least {sys.argv[2]}% must")


if __name__ == "__main__":
    main()
