# EOS development setup

Downstack's optional EOS transport uses Connect Device ID guest login, EOS lobbies
with shareable room codes, and EOS P2P with forced relays in this test build.
Friends do not need to register an Epic account. The host remains authoritative
for the room and match; there is no host migration. Local play and direct LAN/IP
connections continue to use their existing paths.

This development branch does not publish a release or change the existing
0.9.2 download. Successful Windows checks provide a separate
**Downstack-EOS-Host-Fix-1-Windows** Actions artifact, retained for 14 days. Extract the
artifact, then extract its game ZIP into a new folder for testing.

## Host-fix test 1

Both players must extract and use this same test build, then create a new room.
The host now initiates the P2P handshake only after its native bridge confirms
and pre-accepts the guest's EOS lobby membership. Guests wait for that authenticated
host contact before sending their handshake. This avoids early guest traffic
being rejected while the host's membership update is still pending. The old
test build's host does not initiate this handshake; update both PCs.

Online play forces Epic relay on both ends. Login, lobby lookup, and host
handshake each get a separate timeout budget. Progress and errors identify the
stage reached, and safe `[EOS]` log lines record those stages without room codes,
user IDs, credentials, or tokens. If joining still fails, the Windows log is
`%APPDATA%\\Godot\\app_userdata\\Downstack\\logs\\godot.log`.

The relay workflow now covers Linux host/Windows guest and Windows host/Windows
guest pairs on separate runners. A fresh room code is generated for each pair.
The Windows host job exports the downloadable test build after its live test.

## Source checkout

The ordinary source checkout works without EOS credentials or native libraries.
The online room option becomes available after the reviewed bridge is staged and
a local client configuration is present:

```sh
python tools/stage_eos.py
python tools/configure_eos.py
```

The second command reads `EOS_CLIENT_SECRET` from the environment. The default
public Product, Sandbox, Deployment, and Client IDs identify Downstack. They can
be overridden using `EOS_PRODUCT_ID`, `EOS_SANDBOX_ID`, `EOS_DEPLOYMENT_ID`, and
`EOS_CLIENT_ID`. It writes `eos_credentials.cfg`, ignored by Git and explicitly
included in Godot exports. Never paste a secret into a tracked file or pass it as
a command-line argument. It is deliberately not printed in build logs.

The bundled client credential belongs to the **Peer2Peer player-client policy**.
It is extractable from a distributed game and must not grant trusted-server or
administrative privileges. GitHub Actions storage keeps it out of public source
and logs; it cannot turn a client credential into a server secret.

## Native bridge provenance and rebuilding

`native/eos/prebuilt/<platform>.zip` contains only Downstack's compiled bridge and the
redistributable EOS runtime library. It does not contain the EOS development
headers, import libraries, tools, samples, or complete SDK archive. Each adjacent JSON manifest
records the compiled native source hash, dependency versions, compiler label,
and SHA-256 hashes. `stage_eos.py` rejects stale source or altered binaries.
`native/.gdignore` and the export filters exclude this build-input directory from
the Godot resource pack. Only staged addon libraries are exported.

To rebuild, obtain EOS C SDK **1.20.0.3** from the Epic developer portal and place
its `Include`, `Bin`, and `Lib` directories under `native/eos/sdk`, or pass `--sdk`.
Keep the accompanying `ThirdPartySoftwareNotice.txt` under `licenses/eos`.
Install Python 3.11+, Git, a C++17 compiler, and SCons **4.9.1**:

```sh
python -m pip install scons==4.9.1
python tools/build_eos.py --record-prebuilt --compiler-label "your exact compiler version"
```

The script fetches and verifies godot-cpp commit
`714c9e2c165db2dcb7e6ea57e62a04204d3cfbfa` (Godot 4.4 stable bindings), a compatible
baseline for the game's Godot 4.7.2 engine. A trimmed class profile reduces the
build. Windows native builds use MSVC; Linux native builds use GCC. A Linux host
can cross-compile Windows with an installed LLVM-MinGW toolchain:

```sh
python tools/build_eos.py --platform windows --mingw-prefix /path/to/llvm-mingw --record-prebuilt --compiler-label "LLVM-MinGW release and Clang version"
```

The initial Windows bridge uses LLVM-MinGW **20261117**, Clang **23.1.6**, official
`llvm-mingw-20261117-ucrt-ubuntu-22.04-x86_64.tar.xz`, SHA-256
`e7a15a49a2ea95e9f3d8a9d0cfabe5052a4b10fb4777cc54de5a8c27b64bb701`.
Compiler/runtime notices ship in `licenses`; the EOS notices are supplied with
the SDK and the godot-cpp MIT notice is copied from its pinned checkout.

Windows packaging also copies the official x64 Visual C++ CRT redistributable
DLLs beside `Downstack.exe`, because the EOS runtime imports `msvcp140.dll`,
`vcruntime140.dll`, and `vcruntime140_1.dll`. The source is the registered Visual
Studio `VC/Redist/MSVC/<version>/x64/Microsoft.VC*.CRT` directory, optionally
selected with `DOWNSTACK_VC_CRT_DIR`; system folders are never used. Each DLL
must have a valid Microsoft Authenticode signature and x64 PE architecture.
Versions, source directory and hashes are included in `BUILD_INFO.json` and
`licenses/microsoft-vc-runtime/PROVENANCE.json`. Microsoft redistribution terms
are linked in its notice. These application-local files are updated with future
game packages and require no separate prerequisite installer.

The SDK is intentionally not fetched from a public mirror or committed. CI uses
the checked-in, hash-verified game runtimes. Future source rebuild CI needs an
authorized private SDK source; repository access alone does not supply one.

## Validation

`python tools/run_checks.py` includes existing gameplay/LAN checks plus offline
EOS transport and menu checks. The dedicated **EOS development checks** workflow
runs Linux-host/Windows-guest and Windows-host/Windows-guest pairs on separate GitHub-hosted runners. It
stages each reviewed runtime, runs regressions, then uses the repository's
`EOS_CLIENT_SECRET` for `tests/eos_live_test.gd` with forced relays. Both roles
use a shared test room code derived from the workflow run ID, attempt, and pair. After
successful Windows host live checks, the workflow exports and smoke-tests the Windows
game, then uploads only the packaged game ZIP and checksum. The player-client
configuration is bundled inside the game pack, as required for guest login;
the loose configuration file is deleted and never uploaded or printed. A missing
secret or failed live test fails the job. This workflow does not publish a release.

The live relay checks passed on November 28, 2026 in
[workflow run 46200870877](https://github.com/Tspin420/down-stack-/actions/runs/46200870877)
at commit `c362a9c6`. Separate Linux-host and Windows-client runners authenticated
as guests, joined the same room by code, and exchanged game RPCs, board state,
and garbage through forced EOS relays.

The remaining player-facing check is a graphical match on **two Windows PCs on
different networks**: create/join by code, play a complete match, disconnect,
cancel a pending connection, and reconnect. Confirm that players are not asked
to register an account or forward a router port. Automated relay tests do not
replace this full-match check. Networks that block required outbound traffic
can still prevent EOS connectivity.
