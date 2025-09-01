#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
BUILD_DIR="$ROOT_DIR/build"
BIN_DIR="$ROOT_DIR/bin"
METAL_SRC="$ROOT_DIR/src/metal/boids.metal"
RUNNER_SRC="$ROOT_DIR/src/metal/boids_runner.mm"

mkdir -p "$BUILD_DIR" "$BIN_DIR"

echo "[build] Compiling Metal kernel -> .air"
xcrun -sdk macosx metal -O3 -c "$METAL_SRC" -o "$BUILD_DIR/boids.air"

echo "[build] Linking .air -> .metallib"
xcrun -sdk macosx metallib "$BUILD_DIR/boids.air" -o "$BUILD_DIR/boids.metallib"

echo "[build] Building runner"
clang++ -std=c++17 -fobjc-arc \
  -framework Foundation -framework Metal \
  "$RUNNER_SRC" -o "$BIN_DIR/boids_metal"

echo "[done] Built $BIN_DIR/boids_metal and $BUILD_DIR/boids.metallib"

