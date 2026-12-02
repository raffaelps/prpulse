#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/swift-env.sh
if [[ "${PRPULSE_OFFLINE_BUILD:-0}" == "1" ]]; then swift_options+=(--scratch-path .build/offline); fi
swift test "${swift_options[@]}"
python3 -m unittest discover -s Tests/ReleaseTests -p 'test_*.py'
