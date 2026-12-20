# Downstack 240 Hz desktop QA

The standard Neon desktop project under `qa113/desktop` is based on 11.3. It runs 240 simulation steps per second with a maximum of 16 catch-up steps per frame. Rendering is uncapped. Existing DAS/ARR settings retain their millisecond values. Rotation presses during the last 50 ms of entry are buffered once.

## Automatic checks

The Windows QA workflow runs on relevant pushes to main, pull requests, or a manual run from GitHub Actions. Jobs use verified Godot 4.7.2 and read-only repository permissions. Open the named job to see its measurements. No game binaries are published by this workflow.

1. **Regression** checks the root clock and runs the Neon suites covering timing, inputs, redraws, garbage, audio, sessions and simulated Epic connections. This includes two simulated hours of play, 90 seconds of dummy audio, and matched-time 120 and 240 Hz replays. A terminal clock difference of at most one 240 Hz step is allowed after both boards top out.
2. **Reference** checks both desktop projects against fixed values from the 120 Hz baseline at a82ca566. The test measures all seven pieces at 15 gravity levels, 121 DAS/ARR pairs in both directions, and 42 grounded lock cases including the 15-reset cap. It recenters pieces horizontally during the two-second repeat test. Expected times are computed separately in Python. Review any future change to these constants against the intended rules.
3. **Mutation** requires a clean Neon control. It then injects six faults separately in temporary copies. Each must produce a mismatch in the intended category. Missing targets, crashes, timeouts and unexpected results fail the job.
4. **Stress** uses four batches of 75,000 placements comparing immediate and fixed-step input. Each run number selects fresh seeds. Re-running the same run repeats the seeds. To replay locally, set GITHUB_RUN_NUMBER to the logged batch number before launching that shard.
5. **Network** checks eight direct frame-cap pairs and three additional impaired connections between separate local processes. The latter use 80 ms one-way delay, variable 15–90 ms delay, or 35 ms delay with loss of the first datagram in each direction and every tenth datagram during the first 2.5 seconds. Both processes must exchange boards and the host must observe guest departure. The simulated Epic suite also checks host disconnects, handshake retries and timeouts.

## Local checks

With Python 3.10+ and Godot on PATH, run `python audit/check.py reference` or `python audit/check.py mutation` from `qa113`. Keep the root project alongside the Neon project for the reference job.

For local Linux runs with Godot on PATH, work in a disposable checkout under `qa113`. Set GITHUB_STEP_SUMMARY to a temporary file path. Run `python3 run.py`, `python3 run.py network`, or `python3 run.py 0 --quick`. Each parallel job needs a separate checkout because the runner writes a temporary test scene.

The public QA copy excludes the native Epic bridge and credentials. It cannot verify live Epic relay connectivity, physical controller latency, GPU performance or actual speaker output.
