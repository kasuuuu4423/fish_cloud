#!/bin/sh
set -eu

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)

status=0

if command -v clang-format >/dev/null 2>&1; then
  echo "[lint] Checking Metal files with clang-format --dry-run"
  for f in $(find "$ROOT_DIR/src/metal" -name "*.metal" 2>/dev/null); do
    [ -f "$f" ] || continue
    clang-format --dry-run --Werror "$f" || status=1
  done
else
  echo "[lint] clang-format not found; skipping Metal formatting check."
fi

if command -v shellcheck >/dev/null 2>&1; then
  echo "[lint] shellcheck scripts/*.sh"
  # shellcheck disable=SC2046
  shellcheck $(find "$ROOT_DIR/scripts" -name "*.sh") || status=1
else
  echo "[lint] shellcheck not found; skipping shell script lint."
fi

exit $status
