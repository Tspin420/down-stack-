"""Launch separate headless host and guest instances with isolated profiles."""
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
from impaired import Link

project = Path(__file__).resolve().parent / "desktop"
engine = sys.argv[1]

def match(rates, tmp, profile=None):
    print("ROOM", rates, profile or "direct", flush=True)
    link = None
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    ready = tmp / "ready"
    jobs = {}
    passed = True
    try:
        for role in ("host", "guest"):
            fps = rates[0 if role == "host" else 1]
            if profile and role == "guest":
                link = Link(port, profile)
            target = link.port if link else port
            env = os.environ.copy()
            for key in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
                path = tmp / role / key
                path.mkdir(parents=True)
                env[key] = str(path)
            with (tmp / role / "out.log").open("wb") as output:
                jobs[role] = subprocess.Popen([
                    engine, "--headless", "--audio-driver", "Dummy", "--max-fps", str(fps),
                    "--log-file", (tmp / role / "engine.log").as_posix(),
                    "--", "--room-check="+role, "--room-check-lan", "--room-check-port="+str(target),
                    "--room-file="+ready.as_posix()
                ], cwd=project, env=env, stdout=output, stderr=subprocess.STDOUT)
            if role == "host":
                end = time.monotonic()+15
                while not ready.exists() and jobs[role].poll() is None and time.monotonic()<end:
                    time.sleep(0.05)
                if not ready.exists():
                    print("Host did not publish the room")
                    break
        end = time.monotonic()+25
        while time.monotonic()<end and any(j.poll() is None for j in jobs.values()):
            if any(j.poll() not in (None,0) for j in jobs.values()):
                break
            if link:
                link.pump()
            else:
                time.sleep(0.1)
    finally:
        for role,job in jobs.items():
            if job.poll() is None:
                passed = False
                if os.name == "nt":
                    subprocess.run(["taskkill", "/T", "/F", "/PID", str(job.pid)], check=False)
                else:
                    job.kill()
                job.wait(timeout=10)
            log = (tmp / role / "out.log").read_text(encoding="utf-8", errors="replace")
            engine_log = tmp / role / "engine.log"
            if engine_log.exists() and "ROOM CHECK PASS:" not in log:
                log += engine_log.read_text(encoding="utf-8", errors="replace")
            print(rates[0 if role == "host" else 1], role, job.returncode, log[:5000], flush=True)
            if job.returncode or "ROOM CHECK PASS:" not in log or "ERROR:" in log:
                passed = False
        if link:
            link.finish()
    if len(jobs)!=2 or not passed:
        raise SystemExit("Loopback failed")

for rate in ((30,30),(60,60),(144,144),(240,240),(30,240),(240,30),(60,144),(144,60)):
    with tempfile.TemporaryDirectory() as folder:
        match(rate, Path(folder).resolve())
for profile in ("latency", "jitter", "loss"):
    with tempfile.TemporaryDirectory() as folder:
        match((60, 144), Path(folder).resolve(), profile)
print("LOOPBACK PASS 8 direct, 3 impaired")
