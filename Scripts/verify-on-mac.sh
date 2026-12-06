#!/bin/bash
set -euo pipefail
task_project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$task_project_dir"
swift test
xcodebuild -project SwimUltra.xcodeproj -scheme SwimUltra -sdk watchsimulator -destination 'generic/platform=watchOS Simulator' -configuration Debug CODE_SIGNING_ALLOWED=NO build
