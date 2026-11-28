"""Package official x64 Visual C++ CRT files beside the Windows game executable.

Only the Visual Studio VC/Redist tree is accepted; System32 is never a source.
App-local redistribution remains subject to the installed Visual Studio license.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess

REQUIRED = {"msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll"}
REDIST_DOC = "https://learn.microsoft.com/en-us/visualstudio/releases/2022/redistribution"
DEPLOY_DOC = "https://learn.microsoft.com/en-us/cpp/windows/redistributing-visual-cpp-files"


def _official_layout(path):
    parts = [part.lower() for part in path.parts]
    return (len(parts) >= 6 and parts[-6:-3] == ["vc", "redist", "msvc"]
            and parts[-2] == "x64" and bool(re.fullmatch(r"microsoft\.vc\d+\.crt", parts[-1])))


def find_crt():
    explicit = os.environ.get("DOWNSTACK_VC_CRT_DIR")
    if explicit:
        candidates = [Path(explicit).resolve()]
    else:
        roots = []
        redist = os.environ.get("VCToolsRedistDir")
        if redist:
            roots.append(Path(redist))
        vc = os.environ.get("VCINSTALLDIR")
        if vc:
            roots.extend((Path(vc) / "Redist/MSVC").glob("*"))
        vswhere = Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")) / "Microsoft Visual Studio/Installer/vswhere.exe"
        if vswhere.is_file():
            result = subprocess.run([str(vswhere), "-all", "-products", "*", "-format", "json", "-utf8"],
                                    check=True, capture_output=True, text=True, encoding="utf-8", timeout=30)
            for install in json.loads(result.stdout):
                roots.extend((Path(install["installationPath"]) / "VC/Redist/MSVC").glob("*"))
        candidates = [path.resolve() for root in roots for path in root.glob("x64/Microsoft.VC*.CRT")]
    candidates = [path for path in candidates if path.is_dir() and _official_layout(path)
                  and REQUIRED.issubset({p.name.lower() for p in path.glob("*.dll")})]
    if not candidates:
        raise SystemExit("Official x64 Visual Studio CRT redistribution files are missing. Configure DOWNSTACK_VC_CRT_DIR to the installed VC/Redist/MSVC/<version>/x64/Microsoft.VC*.CRT directory.")
    return max(candidates, key=lambda p: tuple(int(n) for n in re.findall(r"\d+", p.parent.parent.name)))


def _x64(path):
    data = path.read_bytes()
    if len(data) < 64 or data[:2] != b"MZ":
        return False
    offset = struct.unpack_from("<I", data, 0x3C)[0]
    return (offset + 6 <= len(data) and data[offset:offset + 4] == b"PE\0\0"
            and struct.unpack_from("<H", data, offset + 4)[0] == 0x8664)


def package(stage):
    if os.name != "nt":
        raise SystemExit("EOS-enabled Windows packages require a Windows host with official CRT redistribution files.")
    source = find_crt()
    script = r'''
$ErrorActionPreference = 'Stop'
# A PowerShell 7 job can pass its module search path to Windows PowerShell 5.
# Load the verifier from the running shell's own version instead.
Import-Module (Join-Path $PSHOME 'Modules/Microsoft.PowerShell.Security/Microsoft.PowerShell.Security.psd1') -ErrorAction Stop
$rows = @(Get-ChildItem -LiteralPath $env:DOWNSTACK_VC_CRT_DIR -Filter '*.dll' -File | ForEach-Object {
    $signature = Get-AuthenticodeSignature -LiteralPath $_.FullName
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') {
        throw ('CRT signature rejected: ' + $_.Name + '; status=' + $signature.Status + '; signer=' + $signature.SignerCertificate.Subject + '; detail=' + $signature.StatusMessage)
    }
    [PSCustomObject]@{name=$_.Name; version=$_.VersionInfo.FileVersion; signer=$signature.SignerCertificate.Subject}
})
ConvertTo-Json -InputObject $rows -Compress
'''
    shell = shutil.which("pwsh") or shutil.which("powershell.exe")
    if not shell:
        raise SystemExit("PowerShell is required to verify the Microsoft runtime files.")
    result = subprocess.run([shell, "-NoProfile", "-NonInteractive", "-Command", script],
                            env={**os.environ, "DOWNSTACK_VC_CRT_DIR": str(source)},
                            capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60)
    if result.returncode:
        raise SystemExit("Microsoft CRT verifier failed: " + result.stderr.strip())
    verified = json.loads(result.stdout)
    if not REQUIRED.issubset({entry["name"].lower() for entry in verified}):
        raise SystemExit("Microsoft CRT verification did not include every EOS dependency.")
    files = []
    for entry in verified:
        name = entry["name"]
        if Path(name).name != name or not name.lower().endswith(".dll") or not _x64(source / name):
            raise SystemExit("Invalid x64 Microsoft CRT file: " + name)
        destination = Path(stage) / name
        shutil.copy2(source / name, destination)
        with destination.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        files.append({"name": name, "version": entry["version"], "sha256": digest,
                      "signer": entry["signer"]})
    parts = source.parts
    vc_index = next(i for i in range(len(parts) - 2) if [p.lower() for p in parts[i:i + 3]] == ["vc", "redist", "msvc"])
    provenance = {"source": "/".join(parts[vc_index:]), "deployment": "app-local, unchanged Microsoft-signed x64 CRT", "files": files}
    notices = Path(stage) / "licenses/microsoft-vc-runtime"
    notices.mkdir(parents=True, exist_ok=True)
    (notices / "NOTICE.txt").write_text(
        "Microsoft Visual C++ Runtime\nCopyright (c) Microsoft Corporation. All rights reserved.\n\n"
        "These unmodified Microsoft-signed runtime DLLs support the EOS component of Downstack.\n"
        "They are copied from the installed Visual Studio VC/Redist directory under the\n"
        "Visual Studio redistribution terms. They are proprietary Microsoft components,\n"
        "not covered by Downstack's source license. No system-wide installation is performed.\n\n"
        "Microsoft's redistributable file list and deployment documentation:\n"
        + REDIST_DOC + "\n" + DEPLOY_DOC + "\n"
        "Visual Studio license directory: https://visualstudio.microsoft.com/license-terms/\n\n"
        "Origin, file versions, Microsoft signatures, and SHA-256 hashes are recorded in\n"
        "PROVENANCE.json. Application-local runtimes are updated with game packages.\n",
        encoding="utf-8")
    (notices / "PROVENANCE.json").write_text(json.dumps(provenance, indent=2) + "\n", encoding="utf-8")
    print("Packaged verified Microsoft x64 CRT files: " + ", ".join(entry["name"] for entry in files))
    return provenance
