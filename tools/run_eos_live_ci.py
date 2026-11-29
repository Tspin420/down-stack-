"""Run one role of the cross-runner EOS relay smoke test without logging secrets."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]

if __name__ == "__main__":
    role = os.environ.get("EOS_TEST_ROLE", "")
    if role not in ("host", "client"):
        raise SystemExit("EOS_TEST_ROLE must be host or client.")
    run = os.environ.get("GITHUB_RUN_ID", "")
    attempt = os.environ.get("GITHUB_RUN_ATTEMPT", "")
    if not run or not attempt:
        raise SystemExit("This wrapper requires a GitHub workflow run ID and attempt.")
    pair = os.environ.get("EOS_TEST_PAIR", "default")
    alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    digest = hashlib.sha256((run + ":" + attempt + ":" + pair).encode()).digest()
    code = "DS8-" + "".join(alphabet[b % len(alphabet)] for b in digest[:12])
    result = subprocess.run([os.environ.get("GODOT_BIN", "godot"), "--headless", "--path", str(ROOT),
                             "--script", "tests/eos_live_test.gd", "--", "--role=" + role,
                             "--code=" + code, "--force-relays"], cwd=ROOT, timeout=240)
    sys.exit(result.returncode)
