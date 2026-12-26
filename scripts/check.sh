#!/bin/zsh
# The debugging loop: build, unit tests, then live checks against the real apps (about a minute).
#   scripts/check.sh            everything
#   scripts/check.sh motion     only live checks with "motion" in the name
#   KEEP=1 scripts/check.sh     keep the files the live checks create
# Details of every command the server ran: ~/Library/Logs/Kurbel/bridge.log
set -euo pipefail
cd "$(dirname "$0")/.."
swift build 2>&1 | { grep -E "error:|warning: [^s]|BridgeCore.*warning" || true }
swift test 2>&1 | grep -E "failed|recorded|Test run with"
swift build >/dev/null 2>&1
python3 scripts/live_check.py "$@"
