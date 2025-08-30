#!/bin/sh
set -eu

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)

if command -v clang-format >/dev/null 2>&1; then
  echo "[fmt] Formatting Metal files with clang-format"
  for f in $(find "$ROOT_DIR/src/metal" -name "*.metal" 2>/dev/null); do
    [ -f "$f" ] || continue
    clang-format -i "$f"
  done
else
  echo "[fmt] clang-format not found; skipping Metal formatting."
fi

if command -v shfmt >/dev/null 2>&1; then
  echo "[fmt] Formatting shell scripts with shfmt"
  shfmt -w "$ROOT_DIR/scripts"
fi

echo "[fmt] Done."
