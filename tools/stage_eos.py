"""Verify and stage the game-specific EOS bridge/runtime used by CI and exports.

Only redistributable runtime libraries are kept here. Building the bridge from
source still requires an EOS SDK downloaded through Epic's developer portal.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parents[1]
NATIVE = ROOT / "native/eos"
ADDON = ROOT / "addons/downstack_eos"
PREBUILT = NATIVE / "prebuilt"
FILES = {
    "linux": ("libdownstack_eos.linux.so", "libEOSSDK-Linux-Shipping.so"),
    "windows": ("downstack_eos.windows.dll", "EOSSDK-Win64-Shipping.dll"),
}


def sha256(path):
    with Path(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def source_hash():
    digest = hashlib.sha256()
    paths = [NATIVE / "SConstruct", NATIVE / "build_profile.json"]
    paths += sorted((NATIVE / "src").glob("*.h")) + sorted((NATIVE / "src").glob("*.cpp"))
    # WindowsPath ordering is case-insensitive; hash in the same explicit
    # POSIX spelling order on every operating system.
    for path in sorted(paths, key=lambda item: item.relative_to(NATIVE).as_posix()):
        digest.update(str(path.relative_to(NATIVE)).replace("\\", "/").encode())
        digest.update(b"\0")
        # Git checkouts can use CRLF; compile-equivalent line endings don't
        # invalidate an otherwise identical reviewed source snapshot.
        digest.update(path.read_bytes().replace(b"\r\n", b"\n"))
        digest.update(b"\0")
    return digest.hexdigest()


def record(platform, compiler, expected_source_hash):
    from build_eos import GODOT_CPP_COMMIT, SDK_VERSION
    if source_hash() != expected_source_hash:
        raise SystemExit("Native sources changed after the build; refusing to record stale binaries.")
    PREBUILT.mkdir(parents=True, exist_ok=True)
    hashes = {}
    archive = PREBUILT / (platform + ".zip")
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zipped:
        for name in FILES[platform]:
            source = ADDON / "bin" / name
            zipped.write(source, name)
            hashes[name] = sha256(source)
    manifest = {
        "platform": platform + "-x86_64", "native_source_sha256": expected_source_hash,
        "godot_cpp_commit": GODOT_CPP_COMMIT, "eos_sdk_version": SDK_VERSION,
        "compiler": compiler, "sha256": hashes,
        "purpose": "Downstack game-specific GDExtension and redistributable EOS runtime; no SDK headers",
    }
    (PREBUILT / (platform + ".json")).write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")


def stage(platform):
    from build_eos import write_descriptor, GODOT_CPP_COMMIT, SDK_VERSION
    archive = PREBUILT / (platform + ".zip")
    manifest_file = PREBUILT / (platform + ".json")
    if not manifest_file.is_file():
        raise SystemExit("No reviewed EOS bridge is available for " + platform + ". Rebuild it using tools/build_eos.py.")
    manifest = json.loads(manifest_file.read_text(encoding="utf-8"))
    if (manifest.get("native_source_sha256") != source_hash()
            or manifest.get("godot_cpp_commit") != GODOT_CPP_COMMIT
            or manifest.get("eos_sdk_version") != SDK_VERSION
            or manifest.get("platform") != platform + "-x86_64"):
        raise SystemExit("EOS prebuilt provenance does not match this source. Rebuild before staging.")
    if not archive.is_file():
        raise SystemExit("EOS prebuilt archive is missing: " + platform)
    with zipfile.ZipFile(archive) as zipped:
        if set(zipped.namelist()) != set(FILES[platform]) or len(zipped.namelist()) != len(FILES[platform]):
            raise SystemExit("EOS prebuilt archive has unexpected files.")
        libraries = {}
        for name in FILES[platform]:
            if zipped.getinfo(name).file_size > 64 * 1024 * 1024:
                raise SystemExit("EOS prebuilt library exceeds the size limit.")
            data = zipped.read(name)
            if hashlib.sha256(data).hexdigest() != manifest.get("sha256", {}).get(name):
                raise SystemExit("EOS prebuilt checksum mismatch: " + name)
            libraries[name] = data
    ADDON.joinpath("bin").mkdir(parents=True, exist_ok=True)
    for name, data in libraries.items():
        (ADDON / "bin" / name).write_bytes(data)
    write_descriptor()
    print("Verified and staged Downstack EOS runtime for " + platform + " x86_64.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=("linux", "windows"), default="windows" if os.name == "nt" else "linux")
    stage(parser.parse_args().platform)
