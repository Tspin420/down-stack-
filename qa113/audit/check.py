"""Independent desktop timing reference and mutation checks. Python 3.10+."""
import json
import math
import os
from pathlib import Path
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
PROJECTS = {"Neon": HERE.parent / "desktop", "root": HERE.parents[1]}
ENGINE = (Path(os.environ["RUNNER_TEMP"]) / "engine/Godot_v4.7.2-stable_win64_console.exe"
          if os.name == "nt" and "RUNNER_TEMP" in os.environ else os.getenv("GODOT_BIN", "godot"))

# Frozen from the 120 Hz handling contract (a82ca566). Do not read expected
# rates from the candidate. ARR is in thirds of a millisecond.
DAS = (20, 36, 32, 28, 24, 20, 18, 16, 14, 12, 10)
ARR = (100, 300, 250, 200, 150, 100, 90, 80, 70, 60, 50)
RESETS = (0, 1, 14, 15, 16, 20)


def reference():
    expected = {"gravity": [], "arr": [], "lock": []}
    for level in range(15):
        ticks = 240 * (0.8 - 0.007 * level) ** level
        # Empty 40-row field, default orientation, 19 rows after spawn.
        for shape in range(7):
            expected["gravity"].append([math.ceil(row*ticks - 0.000024) for row in range(1, 20)])
    for das in DAS:
        for arr in ARR:
            for direction in (-1, 1):
                moves = [[0, direction]]
                i = 0
                while (tick := 2*das + (arr*i*2 + 24)//25) < 480:
                    moves.append([tick, direction])
                    i += 1
                expected["arr"].append(moves)
    for shape in range(7):
        for n in RESETS:
            expected["lock"].append([120 + 24*min(15, n), min(n, 15), 1])
    return expected


# Each change must match once and trip the specified check. A crash, timeout,
# parse error, unrelated failure or missing measurement never counts as detection.
FAULTS = [
    ("double gravity", "gravity", "board", "gravity_clock += dt_ms", "gravity_clock += 2*dt_ms"),
    ("half ARR interval", "arr", "board", "repeat_clock += float(handling.arr)", "repeat_clock += 0.5*float(handling.arr)"),
    ("250 ms lock", "lock", "board", '"lock_ms":500.0', '"lock_ms":250.0'),
    ("level 15 slower", "gravity", "board", "return 1000.0*pow", "return (1100.0 if stage==14 else 1000.0)*pow"),
    ("ARR 6 at 35 ms", "arr", "handling", "33.333333,30.0", "33.333333,35.0"),
    ("one extra lock step", "lock", "board", '"lock_ms":500.0', '"lock_ms":504.16'),
]


def measure(project, fault=None):
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        (work / "scripts").mkdir()
        # Use the actual physics section without importing art or running menus.
        physics = (project / "project.godot").read_text().split("[physics]", 1)[1].split("[", 1)[0]
        (work / "project.godot").write_text("config_version=5\n[physics]" + physics)
        for name in ("board", "handling"):
            path = Path("scripts") / (name + ".gd")
            source = (project / path).read_text(encoding="utf8")
            if fault and name == fault[2]:
                if source.count(fault[3]) != 1:
                    raise RuntimeError("Mutation target changed: " + fault[0])
                source = source.replace(fault[3], fault[4])
            (work / path).write_text(source, encoding="utf8")
        (work / "measure.gd").write_bytes((HERE / "measure.gd").read_bytes())
        run = subprocess.run([ENGINE, "--headless", "-s", "res://measure.gd"], cwd=work,
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=90)
        if run.returncode or "ERROR:" in run.stdout or "MEASURED" not in run.stdout:
            raise RuntimeError(run.stdout[:2000])
        return json.loads((work / "observations.json").read_text())


def check(project, fault=None):
    actual = measure(project, fault)
    expected = reference()
    if actual.keys() != expected.keys():
        raise RuntimeError("Missing or unexpected measurements")
    failures = {}
    for key, rows in expected.items():
        for i, (got, want) in enumerate(zip(actual[key], rows, strict=True)):
            if got != want:
                failures.setdefault(key, []).append(i)
    if not fault and not failures:
        print("REFERENCE PASS", project, {k: len(v) for k, v in expected.items()})
        return
    if fault and set(failures) == {fault[1]}:
        print("DETECTED", fault[0], len(failures[fault[1]]), "cases")
        return
    for key, indices in failures.items():
        i = indices[0]
        print(key, "case", i, "expected", expected[key][i], "observed", actual[key][i])
    raise RuntimeError(f"Unexpected result for {fault or project}: {failures}")


if __name__ == "__main__":
    mode, = sys.argv[1:]
    if mode == "reference":
        for project in PROJECTS.values():
            check(project)
    elif mode == "mutation":
        check(PROJECTS["Neon"])
        for fault in FAULTS:
            check(PROJECTS["Neon"], fault)
        print("MUTATION PASS", len(FAULTS))
    else:
        raise SystemExit("Use reference or mutation")
