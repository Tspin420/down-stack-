# Repository and releases

Downstack's source lives at [Tspin420/down-stack-](https://github.com/Tspin420/down-stack-).
The repository root contains the Godot project, scripts, assets, tests and documentation.
Playable ZIPs belong in [Releases](https://github.com/Tspin420/down-stack-/releases).

## Automated Windows release

`.github/workflows/release.yml` runs on `main` when `project.godot` or the release
workflow changes. It can also run manually from Actions on `main`.

1. Validate the project version and matching four-part Windows metadata.
   Leave an already-published version unchanged.
2. Call the reusable EOS workflow on the exact release commit. It installs the
   checksum-pinned Godot 4.7.2 editor/templates, verifies and stages the native
   runtime, and runs gameplay, online, version, configuration, and five-process
   LAN regression tests with isolated preferences.
3. Use the existing `EOS_CLIENT_SECRET` repository secret to configure the player
   client for separate Linux-host/Windows-guest and Windows-host/Windows-guest
   live relay checks.
4. Export, smoke-test and package Windows x64 on the Windows host runner.
   Verify executable/runtime identity, online readiness, Microsoft signatures,
   notices, and ZIP integrity. Upload the version-named artifact.
5. Only after all four runners succeed, download that same artifact; check its
   checksum and BUILD_INFO.json against the release version and source commit;
   publish the ZIP and checksum with `RELEASE_NOTES.md`.

Only the publication job has `contents: write`. Publishing runs only on `main`.
A pull request or development-branch run cannot publish a release. The EOS secret
is passed only to the configuration step and is never printed; temporary local
configuration is removed even when a check fails. See EOS_SETUP.md.

For a release, update `project.godot`, both Windows version fields in
`export_presets.cfg`, and the release documentation. Three-part project versions
map to a Windows version with a trailing zero; four-part hotfix versions map
directly. Merge the checked changes to `main` and watch the release workflow.

## Local verification and packaging

Install Python 3.11+, Godot 4.7.2 Standard, and matching official Windows export
templates. Set `GODOT_BIN` to the engine executable; on Windows use its console
executable. Stage/configure EOS using EOS_SETUP.md before packaging an online build.

```text
python tools/release_version.py
python tools/run_checks.py
python tools/build_release.py --output ../release
```

The current package is `Downstack_Windows_0.9.2.1.zip` plus `.zip.sha256`.
Packaging refuses to replace an existing ZIP. BUILD_INFO.json records the source
commit, working-tree status, runtime and online-readiness result. Publish from a
clean committed checkout. A native Windows EOS package requires Windows to run
its executable checks; Linux export alone does not establish Windows readiness.

Keep assets, import settings, UID files, source and required notices in Git.
Generated caches, staged runtimes, credentials, exports and preferences remain ignored.
