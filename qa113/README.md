# Downstack 11.3 Windows checks

This branch tests the source in developer/ from Downstack-Windows-Neon-Preview-11.3.zip (SHA256 01d167dee19ff0f414c1a825501369f6eec161e050d08b45bb75724c80eb898e). The repository root is the older release. Only qa113 is checked out. The public test copy excludes the native bridge, private configuration, exports and templates.

Pushes to ci/preview-11.3 run the Windows suites. Open Actions and select the latest Downstack 11.3 Windows QA run to see its table or use Re-run all jobs. No publication, signing, tokens for EOS, or installation on a personal PC is required.

The board test simulates two hours and the mixer runs for 90 real seconds. Headless tests cannot certify physical audio, controller latency, GPU performance, native EOS relay privacy or real internet conditions. No changes on this branch update the published game.
