#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
CL_BIN="${CL_BIN:-/media/alamgir-zk/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang/bin/cl}"
if [ ! -x "$CL_BIN" ]; then
    CL_BIN="$(command -v cl)"
fi
mkdir -p bin
echo "[1/1] Building cl-wireless (pure Cluster -> CL-IL -O3): bin/cl-wireless"
"$CL_BIN" build src/main.cl -o bin/cl-wireless --clil -O3
ls -lh bin/cl-wireless
