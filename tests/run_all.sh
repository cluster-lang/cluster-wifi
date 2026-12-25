#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
BIN="./bin/cl-wireless"
echo "[1/4] Checking --version and --help..."
"$BIN" --version
"$BIN" --help >/dev/null
echo "[2/4] Running --self-test..."
"$BIN" --self-test
echo "[3/5] Running live wifi status & --json..."
"$BIN" wifi status
"$BIN" wifi status --json
echo "[4/5] Running wifi watch (2x50ms) & saved..."
"$BIN" wifi watch 2 50
"$BIN" wifi saved >/dev/null
echo "[5/6] Running rfkill, wifi ip, wifi qr & --json outputs..."
"$BIN" rfkill
"$BIN" wifi ip
"$BIN" wifi qr "ClusterNet" "pass1234"
"$BIN" wifi scan --json | head -c 160; echo ""
"$BIN" bt status --json
echo "[6/6] Running kernel-probe, hw-info, audit, daemon, tui, diag & guard --json..."
"$BIN" kernel-probe
"$BIN" kernel-probe --json
"$BIN" daemon 2 50 10
"$BIN" tui 1 50 >/dev/null
printf 'q' | "$BIN" tui >/dev/null
"$BIN" config show
"$BIN" service print >/dev/null
"$BIN" wifi hw-info
"$BIN" wifi audit
"$BIN" wifi dns-check github.com
"$BIN" wifi export
"$BIN" wifi auto-heal 10 "nonexistent-fallback"
"$BIN" wifi diag
"$BIN" info
"$BIN" guard --json
echo "ALL CL-WIRELESS TESTS PASSED!"
