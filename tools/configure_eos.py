"""Write the local, untracked EOS player-client configuration from environment.

Never pass the client secret on a command line or print it. This file is bundled
into an EOS-enabled game export; it is not a trusted-server credential.
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PUBLIC_IDS = {
    "product_id": "ff4dfdf83f244852ba0b795d6417d7dc",
    "sandbox_id": "fde721df18214b7881e7bc9f39b4190b",
    "deployment_id": "f3c337694b48429bb8017176507ebb09",
    "client_id": "xyza7891n3UQ5xTdZJVjqyRjuUPtmWan",
}


def write_config(destination, environment):
    secret = environment.get("EOS_CLIENT_SECRET", "").strip()
    if not secret:
        raise ValueError("EOS_CLIENT_SECRET is missing; no credential file was written.")
    if len(secret) > 4096 or any(ord(c) < 32 for c in secret):
        raise ValueError("EOS_CLIENT_SECRET has an invalid format.")
    values = {key: environment.get("EOS_" + key.upper(), default)
              for key, default in PUBLIC_IDS.items()}
    values["client_secret"] = secret
    body = "[eos]\n" + "".join(f"{key}={json.dumps(value)}\n" for key, value in values.items())
    destination = Path(destination)
    destination.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=".eos_credentials.", dir=destination.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as stream:
            stream.write(body)
        os.chmod(name, 0o600)
        os.replace(name, destination)
    finally:
        Path(name).unlink(missing_ok=True)


if __name__ == "__main__":
    destination = ROOT / "eos_credentials.cfg"
    tracked = subprocess.run(["git", "ls-files", "--error-unmatch", destination.name],
                             cwd=ROOT, capture_output=True).returncode == 0
    if tracked:
        raise SystemExit("Refusing to write credentials into a tracked source file.")
    try:
        write_config(destination, os.environ)
    except ValueError as error:
        raise SystemExit(str(error)) from None
    print("EOS player-client configuration written locally; values were not logged.")
