# Cadence release workflow

Maintain this checkout in place. For each major update, run ./build.sh and bash test-adapter.sh locally with other media stopped. Run Cadence.app/Contents/MacOS/Cadence --smoke-test --features for interaction changes. Review git status and the staged diff. Only after tests pass, commit the intended source changes and push the tested commit to origin. Keep build products, ZIPs, local reports and credentials out of Git. Never force push. If a push fails, report the local commit and the blocker.
