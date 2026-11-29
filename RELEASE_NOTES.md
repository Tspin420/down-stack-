# Downstack 0.9.2.1

Download **Downstack_Windows_0.9.2.1.zip**, extract the entire ZIP into a new
folder, and open **Downstack.exe**. Keep all packaged files together.
Both the host and every guest should use 0.9.2.1 for online play.

## Changes

- Online rooms with shareable codes and automatic guest sign-in through Epic
  Online Services. Players do not need an Epic account or router port forwarding.
- Fixed a hosting race that could leave a guest at "Connecting to host": the host
  now initiates the handshake after confirming the guest's room membership.
- Online connections use Epic relays, avoiding direct host-reachability differences.
- Each connection stage has its own timeout, visible failure messages, and safe
  progress logging. Handshake retries handle dropped initial contact.
- Board snapshots go only to admitted players, including while an incompatible
  LAN client is being disconnected.
- Bundled the verified Windows online runtime and Microsoft runtime dependencies.
- Version 0.9.2.1 appears in game metadata, Windows file/product properties,
  the ZIP name, and BUILD_INFO.json.

Godot remains 4.7.2 stable. Protocol 8, 120 Hz gameplay, 20 Hz remote snapshots,
uncapped rendering, VSync off, controls, and game rules are retained.

## Online play

Choose **Network play → Online → Create room**, then **Copy code**.
Your friend chooses **Network play → Online**, pastes the code, and clicks
**Join room**. Add players on each computer; the host starts the match.

## Verification

Publication is gated on the gameplay, input, online transport, native lifecycle,
configuration, and version tests; five-process LAN tests; and live EOS tests
between separate Linux-host/Windows-guest and Windows-host/Windows-guest runners.
The Windows package must pass export, executable startup, online-runtime
readiness, runtime-signature verification, and ZIP-integrity checks.

The release publishes that verified package after checking its checksum,
version, and exact source commit. See the
[Windows release workflow](https://github.com/Tspin420/down-stack-/actions/workflows/release.yml)
for the results. BUILD_INFO.json identifies the source and engine used.

A full graphical match on your two Windows PCs, controller behavior, frame
pacing, and long-session behavior still need playtesting. The executable is unsigned.

## Updating

Close the old game and extract the new ZIP to a new folder. Saved settings and
Sprint records remain in their existing per-user location. Recreate your desktop
shortcut from the new folder. No separate Godot installation or settings reset is needed.
