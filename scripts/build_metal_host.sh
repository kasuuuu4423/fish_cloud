#!/bin/sh
set -eu

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
BUILD_DIR="$ROOT_DIR/build"
SRC_METAL="$ROOT_DIR/src/metal/kernels.metal"
SRC_HOST="$ROOT_DIR/src/metal_host/main.mm"
OUT_LIB="$BUILD_DIR/kernels.metallib"
OUT_BIN="$BUILD_DIR/metal_sender"

mkdir -p "$BUILD_DIR"

if ! command -v xcrun >/dev/null 2>&1; then
  echo "[metal-host] xcrun not found. Install Xcode Command Line Tools." >&2
  exit 0
fi

if ! xcrun -sdk macosx --find metal >/dev/null 2>&1; then
  echo "[metal-host] 'metal' tool not available. Skipping build." >&2
  exit 0
fi

if [ ! -f "$SRC_METAL" ] || [ ! -f "$SRC_HOST" ]; then
  echo "[metal-host] sources missing." >&2
  exit 1
fi

echo "[metal-host] Compiling Metal kernels"
xcrun -sdk macosx metal -c "$SRC_METAL" -o "$BUILD_DIR/kernels.air"
xcrun -sdk macosx metallib "$BUILD_DIR/kernels.air" -o "$OUT_LIB"

echo "[metal-host] Building host binary"
clang++ -fobjc-arc -std=c++17 "$SRC_HOST" -o "$OUT_BIN" \
  -framework Metal -framework Foundation

echo "[metal-host] Done: $OUT_BIN"
