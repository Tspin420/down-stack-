"""Read the game version and validate its matching Windows resource metadata."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def read_version(root=ROOT):
    project = (root / "project.godot").read_text(encoding="utf-8")
    match = re.search(r'^config/version="([0-9]+(?:\.[0-9]+){2,3})"$', project, re.M)
    if not match:
        raise ValueError("Project version must have three or four numeric components.")
    version = match.group(1)
    parts = version.split(".")
    if any(int(part) > 65535 for part in parts):
        raise ValueError("Windows version components must be between 0 and 65535.")
    windows_version = ".".join(parts + ["0"] * (4 - len(parts)))
    preset = (root / "export_presets.cfg").read_text(encoding="utf-8")
    for field in ("file_version", "product_version"):
        if not re.search(r'^application/' + field + r'="' + re.escape(windows_version) + r'"$',
                         preset, re.M):
            raise ValueError("Windows version metadata differs from project.godot")
    return version


if __name__ == "__main__":
    try:
        print(read_version())
    except ValueError as error:
        raise SystemExit(str(error)) from error
