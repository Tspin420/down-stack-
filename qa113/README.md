# Downstack 240 Hz desktop QA

The standard Neon desktop project under `qa113/desktop` is based on 11.3. It runs 240 simulation steps per second with a maximum of 16 catch-up steps per frame. Rendering is uncapped. Existing DAS/ARR settings retain their millisecond values. Rotation presses during the last 50 ms of entry are buffered once.

Changes under `qa113` on `main` run isolated Windows jobs using Godot 4.7.2. The source at the repository root and the published clients are separate.

* The regression job covers timing, inputs, redraws, garbage, audio, mock EOS and sessions. It includes two accelerated hours of board simulation and 90 seconds of dummy audio.
* Four seeded jobs compare immediate input against the fixed-step reference for 75,000 placements each. Without `--quick`, a seeded lane targets 250,000 placements.
* The network job launches separate game processes with disposable profiles and a loopback-only host. It checks admission, game start and remote boards in both directions at four matched and four mixed frame cap pairs.

The regression job also compares 120 and 240 Hz board outcomes at equal elapsed times using both queued and immediate inputs.

For local Linux runs with Godot on PATH, work in a disposable checkout under `qa113`. Set GITHUB_STEP_SUMMARY to a temporary file path. Run `python3 run.py`, `python3 run.py network`, or `python3 run.py 0 --quick`. Each parallel job needs a separate checkout because the runner writes a temporary test scene.

The public QA copy excludes the native Epic bridge and credentials. It cannot verify live Epic relay connectivity, physical controller latency, GPU performance or actual speaker output.
