#!/bin/sh
set -eu

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)

echo "[test] No formal tests configured yet."
if [[ -d "$ROOT_DIR/tests" ]]; then
  echo "[test] Placeholder suites in tests/processing and tests/metal."
fi
echo "[test] Consider adding JUnit tests for Processing logic and kernel harnesses for Metal."
