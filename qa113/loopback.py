"""Launch separate headless host and guest instances with isolated profiles."""
import os, socket, subprocess, tempfile, sys
from pathlib import Path

project = Path(__file__).resolve().parent / "desktop"
engine = sys.argv[1]
for fps in (30,60,144,240):
    with tempfile.TemporaryDirectory() as tmp:
        with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as sock:
            sock.bind(("127.0.0.1",0))
            port = sock.getsockname()[1]
        jobs = {}
        try:
            for role in ("host","guest"):
                env = os.environ.copy()
                for key in ("APPDATA","LOCALAPPDATA","XDG_DATA_HOME","XDG_CONFIG_HOME","XDG_CACHE_HOME"):
                    path = Path(tmp)/role/key
                    path.mkdir(parents=True)
                    env[key] = str(path)
                jobs[role] = subprocess.Popen([engine,"--headless","--audio-driver","Dummy","--max-fps",str(fps),
                    "--","--room-check="+role,"--room-check-lan","--room-check-port="+str(port),
                    "--room-file="+str(Path(tmp)/"ready")],cwd=project,env=env,stdout=subprocess.PIPE,
                    stderr=subprocess.STDOUT,text=True,encoding="utf-8",errors="replace")
            failed = False
            for role,job in jobs.items():
                log = job.communicate(timeout=35)[0]
                print(fps,role,log,flush=True)
                failed |= bool(job.returncode or "ROOM CHECK PASS:" not in log or "ERROR:" in log)
            if failed:
                raise SystemExit("Loopback failed")
        finally:
            for job in jobs.values():
                if job.poll() is None:
                    job.kill()
                    job.wait()
print("LOOPBACK PASS")
