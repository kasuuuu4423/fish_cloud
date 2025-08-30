#!/bin/sh
set -eu

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
SRC_METAL="$ROOT_DIR/src/metal/kernels.metal"
BUILD_DIR="$ROOT_DIR/build"

mkdir -p "$BUILD_DIR"

if ! command -v xcrun >/dev/null 2>&1; then
  echo "[build] xcrun not found. Install Xcode Command Line Tools." >&2
  echo "        Falling back to placeholder build (no metallib produced)." >&2
  exit 0
fi

# Check that the 'metal' tool exists within the SDK
if ! xcrun -sdk macosx --find metal >/dev/null 2>&1; then
  echo "[build] 'metal' tool not available in current Xcode/SDK. Skipping metallib build." >&2
  exit 0
fi

if [ ! -f "$SRC_METAL" ]; then
  echo "[build] Metal source not found: $SRC_METAL" >&2
  exit 1
fi

echo "[build] Compiling Metal kernels → AIR"
xcrun -sdk macosx metal -c "$SRC_METAL" -o "$BUILD_DIR/kernels.air"
echo "[build] Linking → metallib"
xcrun -sdk macosx metallib "$BUILD_DIR/kernels.air" -o "$BUILD_DIR/kernels.metallib"
echo "[build] Output: $BUILD_DIR/kernels.metallib"
