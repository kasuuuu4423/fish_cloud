#!/bin/sh
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
exec sh "$SCRIPT_DIR/scripts/run_with_metal.sh"

