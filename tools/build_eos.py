"""Build and stage the optional EOS GDExtension. Requires Python, Git and C++.

Use an SDK obtained through the Epic developer portal. This script does not
publish the licensed SDK or fetch it from an unofficial mirror.
"""
import argparse
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
NATIVE = ROOT / "native/eos"
ADDON = ROOT / "addons/downstack_eos"
GODOT_CPP_COMMIT = "714c9e2c165db2dcb7e6ea57e62a04204d3cfbfa"
GODOT_CPP_URL = "https://github.com/godotengine/godot-cpp.git"
SDK_VERSION = "1.20.0.3"


def run(command, **kwargs):
    subprocess.run(command, check=True, **kwargs)


def sdk_root(path):
    path = Path(path).resolve()
    for candidate in (path, path / "SDK"):
        if (candidate / "Include/eos_version.h").is_file():
            return candidate
    raise SystemExit("EOS SDK not found: provide a folder containing Include, Bin and Lib.")


def verify_sdk(sdk, target):
    header = (sdk / "Include/eos_version.h").read_text(encoding="utf-8")
    version = ".".join(re.search(r"#define EOS_" + part + r"_VERSION\s+(\d+)", header).group(1)
                       for part in ("MAJOR", "MINOR", "PATCH", "HOTFIX"))
    if version != SDK_VERSION:
        raise SystemExit("Expected the reviewed EOS SDK version " + SDK_VERSION + ".")
    required = ["Include/eos_sdk.h", "Include/eos_connect.h", "Include/eos_lobby.h", "Include/eos_p2p.h"]
    if target == "windows":
        required += ["Bin/EOSSDK-Win64-Shipping.dll", "Lib/EOSSDK-Win64-Shipping.lib"]
    else:
        required += ["Bin/libEOSSDK-Linux-Shipping.so"]
    for item in required:
        if not (sdk / item).is_file():
            raise SystemExit("EOS SDK is incomplete: missing " + item)


def dependency(path):
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        run(["git", "init", str(path)])
        run(["git", "-C", str(path), "remote", "add", "origin", GODOT_CPP_URL])
        run(["git", "-C", str(path), "fetch", "--depth", "1", "origin", GODOT_CPP_COMMIT])
        run(["git", "-C", str(path), "checkout", "--detach", GODOT_CPP_COMMIT])
    result = subprocess.check_output(["git", "-C", str(path), "rev-parse", "HEAD"], text=True).strip()
    if result != GODOT_CPP_COMMIT:
        raise SystemExit("godot-cpp checkout does not match the pinned commit. Use a clean dependency directory.")
    if subprocess.check_output(["git", "-C", str(path), "status", "--porcelain", "--untracked-files=no"], text=True).strip():
        raise SystemExit("godot-cpp has tracked changes; refusing an unreviewed dependency build.")


def write_descriptor():
    lines = ['[configuration]', 'entry_symbol = "downstack_eos_library_init"',
             'compatibility_minimum = "4.4"', 'reloadable = false', '', '[libraries]']
    dependencies = []
    for target, library, runtime in (
        ("linux", "libdownstack_eos.linux.so", "libEOSSDK-Linux-Shipping.so"),
        ("windows", "downstack_eos.windows.dll", "EOSSDK-Win64-Shipping.dll"),
    ):
        if (ADDON / "bin" / library).is_file():
            lines.append(f'{target}.x86_64 = "res://addons/downstack_eos/bin/{library}"')
            dependencies.append(f'{target}.x86_64 = {{ "res://addons/downstack_eos/bin/{runtime}": "" }}')
    lines += ['', '[dependencies]', *dependencies, '']
    (ADDON / "downstack_eos.gdextension").write_text("\n".join(lines), encoding="utf-8")


def build(args):
    if platform.machine().lower() not in ("x86_64", "amd64"):
        raise SystemExit("The EOS bridge build currently requires an x86_64 host.")
    host = "windows" if os.name == "nt" else "linux"
    target = args.platform
    cross = host == "linux" and target == "windows" and args.mingw_prefix is not None
    if target != host and not cross:
        raise SystemExit("Use a native build host, or --mingw-prefix for Linux to Windows cross-compilation.")
    sdk = sdk_root(args.sdk)
    verify_sdk(sdk, target)
    if not (ROOT / "licenses/eos/ThirdPartySoftwareNotice.txt").is_file():
        raise SystemExit("The SDK ThirdPartySoftwareNotice.txt is required for packaging.")
    cpp = Path(args.godot_cpp).resolve()
    dependency(cpp)
    try:
        import SCons
    except ImportError:
        raise SystemExit("Install the pinned build tool: python -m pip install scons==4.9.1") from None
    if SCons.__version__ != "4.9.1":
        raise SystemExit("Use the pinned SCons version: python -m pip install scons==4.9.1")
    from stage_eos import source_hash
    initial_source_hash = source_hash()
    env = {**os.environ, "EOS_SDK_PATH": str(sdk), "DOWNSTACK_GODOT_CPP": str(cpp)}
    # Credentials are not needed by the compiler or Git dependency fetch.
    env.pop("EOS_CLIENT_SECRET", None)
    extra = (["use_mingw=yes", "use_llvm=yes", "mingw_prefix=" + str(args.mingw_prefix.resolve())]
             if cross else [])
    run([sys.executable, "-m", "SCons", "-C", str(NATIVE), f"platform={target}",
         "arch=x86_64", "target=template_release", "debug_symbols=no",
         "build_profile=" + str(NATIVE / "build_profile.json"), f"-j{args.jobs}", *extra], env=env)
    if source_hash() != initial_source_hash:
        raise SystemExit("Native sources changed during the build; rebuild before recording or staging.")
    ADDON.joinpath("bin").mkdir(parents=True, exist_ok=True)
    library = "downstack_eos.windows.dll" if target == "windows" else "libdownstack_eos.linux.so"
    runtime = "EOSSDK-Win64-Shipping.dll" if target == "windows" else "libEOSSDK-Linux-Shipping.so"
    shutil.copy2(NATIVE / "bin" / library, ADDON / "bin" / library)
    shutil.copy2(sdk / "Bin" / runtime, ADDON / "bin" / runtime)
    license_file = cpp / "LICENSE.md"
    if not license_file.is_file():
        license_file = cpp / "LICENSE"
    shutil.copy2(license_file, ROOT / "licenses/godot-cpp.txt")
    if cross:
        notices = ROOT / "licenses/llvm-mingw"
        notices.mkdir(parents=True, exist_ok=True)
        shutil.copy2(args.mingw_prefix / "LICENSE.TXT", notices / "LLVM-LICENSE.TXT")
        for notice in (args.mingw_prefix / "x86_64-w64-mingw32/share/mingw32").glob("COPYING*"):
            shutil.copy2(notice, notices / notice.name)
    write_descriptor()
    if args.record_prebuilt:
        from stage_eos import record
        record(target, args.compiler_label, initial_source_hash)
    print("EOS bridge staged for " + target + " x86_64. No credentials were required or printed.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sdk", type=Path, default=Path(os.environ.get("EOS_SDK_PATH", NATIVE / "sdk")))
    parser.add_argument("--godot-cpp", type=Path, default=NATIVE / "deps/godot-cpp")
    parser.add_argument("--platform", choices=("linux", "windows"), default="windows" if os.name == "nt" else "linux")
    parser.add_argument("--mingw-prefix", type=Path, help="LLVM-MinGW root for Linux-to-Windows builds")
    parser.add_argument("--record-prebuilt", action="store_true", help="Record game runtime binaries and provenance for CI")
    parser.add_argument("--compiler-label", default="native platform C++ toolchain", help="Compiler version recorded in prebuilt provenance")
    parser.add_argument("--jobs", type=int, default=min(4, os.cpu_count() or 1))
    args = parser.parse_args()
    if not 1 <= args.jobs <= 64:
        parser.error("--jobs must be between 1 and 64")
    build(args)
