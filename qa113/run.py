"""Exercise the 240 Hz desktop preview on a disposable Windows runner."""
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent
PROJECT = ROOT / "desktop"
ENGINE = Path(os.environ["RUNNER_TEMP"]) / "engine/Godot_v4.7.2-stable_win64_console.exe" if os.name=="nt" else "godot"
CASES = {
    "rate_parity": "RATE PARITY PASS",
    "cadence": "CADENCE PASS",
    "immediate_input": "IMMEDIATE INPUT PASS",
    "deadlines": "DEADLINES PASS",
    "render_work": "RENDER WORK PASS",
    "board_snapshot": "RENDER SNAPSHOTS",
    "garbage_test": "GARBAGE TESTS:",
    "downstack_rows": "ROW CONSERVATION",
    "session_test": "SESSION TESTS:",
    "mock_eos": "EOS TRANSPORT TESTS:",
    "timing_probe": "CONTROL TESTS",
    "counter": "PASS simultaneous quads",
    "desktop_check": "DESKTOP CHECKS",
    "audio_music": "MUSIC LIFECYCLE",
    "desktop_soak": "BOARD SOAK 1728000 steps, 18000 placements, 36000 lines",
    "solo_practice_audio": "SOLO MIX END failures=0",
}
ERROR = re.compile(r"ERROR:|\bFAIL(?:ED)?\b|[1-9]\d* failures\b|failures[= ][1-9]")
LANE = sys.argv[1] if len(sys.argv) > 1 else ""
if LANE == "audio":
    CASES = {"solo_practice_audio": "SOLO MIX END failures=0"}
elif LANE and LANE != "network":
    assert LANE in ("0", "1", "2", "3")
    CASES = {"fuzz": "FUZZ PASS "}
def run(args, timeout, marker=None):
    with tempfile.TemporaryDirectory() as home:
        env = os.environ.copy()
        for key in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_CONFIG_HOME"):
            p = Path(home) / key
            p.mkdir()
            env[key] = str(p)
        p = subprocess.run([ENGINE, "--headless", "--audio-driver", "Dummy", *args],
            cwd=PROJECT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, errors="replace", timeout=timeout)
        print(p.stdout)
        for line in p.stdout.splitlines():
            if line.startswith(("FUZZ PASS ", "BOARD SOAK ", "solo mix seconds=", "settled output peak=", "FAIL ")):
                with open(os.environ["GITHUB_STEP_SUMMARY"],"a",encoding="utf8") as summary:
                    print("| Details | `" + line.replace("|","/")[:1400] + "` |", file=summary)
        return p.returncode == 0 and not ERROR.search(p.stdout) and (not marker or marker in p.stdout)

def test(name, marker):
    source, = (ROOT / "tests").glob("*/" + name + ".gd")
    args = ["--max-fps", "120"]
    (PROJECT / "qa.gd").write_bytes(source.read_bytes())
    if "extends SceneTree" in source.read_text(encoding="utf-8"):
        args += ["--script", "res://qa.gd"]
    else:
        (PROJECT / "qa.tscn").write_text(
            '[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://qa.gd" id="1"]\n'
            '[node name="QA" type="Node"]\nscript=ExtResource("1")\n')
        args.append("res://qa.tscn")
    if name == "solo_practice_audio":
        args += ["--", "--seconds=3600" if LANE else "--seconds=90"]
    if name == "fuzz":
        args += ["--", LANE]
        if "--quick" in sys.argv: args.append("--quick")
    if LANE:
        return run(args, 4600, marker)
    return run(args, 210 if name in ("desktop_soak", "solo_practice_audio") else 65, marker)

if 'config/version="0.9.2.1-preview11.3"' not in (PROJECT / "project.godot").read_text():
    sys.exit("Wrong preview source")
if not run(["--import"], 160):
    sys.exit("Project import failed")
failed = []
if LANE == "network":
    subprocess.run([sys.executable, ROOT / "loopback.py", ENGINE], check=True)
    sys.exit(0)
with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf8") as report:
    print("### 240 Hz desktop preview\n" + (("One hour of hosted practice with dummy audio." if LANE=="audio" else "Seeded input and state checks, batch "+LANE) if LANE else "Headless with dummy audio, simulated EOS and a two-hour accelerated board test.") + "\n\n| Suite | Result |\n|---|---|", file=report)
    for name, marker in CASES.items():
        print("::group::" + name)
        try:
            ok = test(name, marker)
        except subprocess.TimeoutExpired as exc:
            print("Timed out", exc.stdout)
            ok = False
        print("::endgroup::")
        print(f"| {name} | {'Pass' if ok else 'FAIL'} |", file=report, flush=True)
        if not ok:
            failed.append(name)
            print("::error::Check " + name)
if failed:
    sys.exit("Failed: " + ", ".join(failed))
print("Passed", len(CASES), "suites")
