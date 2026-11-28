"""Install the pinned official Godot editor; Windows builds also get export templates."""
import hashlib
import os
from pathlib import Path
import shutil
import urllib.request
import zipfile

VERSION = "4.7.2"
BASE = f"https://github.com/godotengine/godot-builds/releases/download/{VERSION}-stable/"
ASSETS = {
    f"Godot_v{VERSION}-stable_win64.exe.zip": "731980f9608d61333e5baf54a2ef17210acc7a538446c0cb9969f002aca1e953",
    f"Godot_v{VERSION}-stable_export_templates.tpz": "f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011",
}


if __name__ == "__main__":
    work = Path(os.environ["RUNNER_TEMP"]) / "downstack-godot"
    work.mkdir(parents=True, exist_ok=True)
    windows = os.name == "nt"
    template_dir = (Path(os.environ["APPDATA"]) / "Godot/export_templates" / f"{VERSION}.stable"
                    if windows else work / "unused-templates")
    if windows:
        template_dir.mkdir(parents=True, exist_ok=True)
    assets = ASSETS if windows else {
        f"Godot_v{VERSION}-stable_linux.x86_64.zip": "cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4"
    }
    for name, expected in assets.items():
        archive = work / name
        with urllib.request.urlopen(BASE + name, timeout=180) as source, archive.open("wb") as target:
            shutil.copyfileobj(source, target)
        with archive.open("rb") as source:
            actual = hashlib.file_digest(source, "sha256").hexdigest()
        if actual != expected:
            raise SystemExit(f"Official asset checksum mismatch: {name}")
        print(f"Verified {name}")
        with zipfile.ZipFile(archive) as zipped:
            for member in zipped.namelist():
                filename = Path(member).name
                if name.endswith(".tpz"):
                    if filename == "version.txt" or filename.startswith("windows_") and "x86_64" in filename:
                        (template_dir / filename).write_bytes(zipped.read(member))
                elif filename.endswith(".exe") or filename == f"Godot_v{VERSION}-stable_linux.x86_64":
                    (work / filename).write_bytes(zipped.read(member))
        archive.unlink()
    engine = work / (f"Godot_v{VERSION}-stable_win64_console.exe" if windows else f"Godot_v{VERSION}-stable_linux.x86_64")
    if not windows and engine.exists():
        engine.chmod(0o755)
    if not engine.is_file():
        raise SystemExit("Console editor executable is missing")
    with open(os.environ["GITHUB_ENV"], "a", encoding="utf-8") as output:
        output.write(f"GODOT_BIN={engine}\n")
