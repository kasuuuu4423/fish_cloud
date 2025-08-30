#!/bin/sh
set -eu

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
SKETCH_DIR="$ROOT_DIR/src/processing/FishCloudSketch"

# Load local env if present
if [ -f "$ROOT_DIR/.env" ]; then
  . "$ROOT_DIR/.env"
fi

if ! command -v processing-java >/dev/null 2>&1; then
  echo "[dev] processing-java not found. Install Processing and add CLI to PATH." >&2
  echo "      https://processing.org/reference/environment/#command-line" >&2
  exit 1
fi

if [ ! -d "$SKETCH_DIR" ]; then
  echo "[dev] Sketch directory not found: $SKETCH_DIR" >&2
  exit 1
fi

echo "[dev] Running Processing sketch: $SKETCH_DIR"
processing-java --sketch="$SKETCH_DIR" --run
