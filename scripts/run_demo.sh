#!/usr/bin/env bash
set -euo pipefail

# One-shot script: build Metal kernel + runner, then launch Processing sketch.

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
SKETCH_DIR="$ROOT_DIR/src/processing/FishCloudSketch"
BUILD_SH="$ROOT_DIR/scripts/build_metal.sh"

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

Options:
  --cpu | --metal         Choose backend (default: metal)
  -n, --count N           Boid count (default: 512)
  --width W               Width (default: 960)
  --height H              Height (default: 640)
  --nr R                  Neighbor radius (default: 48)
  --sr R                  Separation radius (default: 18)
  --aw F                  Align weight (default: 0.05)
  --cw F                  Cohesion weight (default: 0.01)
  --sw F                  Separation weight (default: 0.15)
  --max F                 Max speed (default: 2.5)
  --dt F                  Delta time scale (default: 1.0)
  -h, --help              Show this help

Also reads overrides from .env if present (FC_* variables).
EOF
}

# Defaults (match .env.example)
FC_BACKEND=${FC_BACKEND:-metal}
FC_BOID_COUNT=${FC_BOID_COUNT:-512}
FC_WIDTH=${FC_WIDTH:-960}
FC_HEIGHT=${FC_HEIGHT:-640}
FC_NEIGHBOR_RADIUS=${FC_NEIGHBOR_RADIUS:-48}
FC_SEPARATION_RADIUS=${FC_SEPARATION_RADIUS:-18}
FC_ALIGN_WEIGHT=${FC_ALIGN_WEIGHT:-0.05}
FC_COHESION_WEIGHT=${FC_COHESION_WEIGHT:-0.01}
FC_SEPARATION_WEIGHT=${FC_SEPARATION_WEIGHT:-0.15}
FC_MAX_SPEED=${FC_MAX_SPEED:-2.5}
FC_DT=${FC_DT:-1.0}

# Load .env if exists
if [[ -f "$ROOT_DIR/.env" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$ROOT_DIR/.env"
  set +a
fi

# Parse args
while [[ $# -gt 0 ]]; do
  case "$1" in
    --cpu) FC_BACKEND=cpu; shift ;;
    --metal) FC_BACKEND=metal; shift ;;
    -n|--count) FC_BOID_COUNT="$2"; shift 2 ;;
    --width) FC_WIDTH="$2"; shift 2 ;;
    --height) FC_HEIGHT="$2"; shift 2 ;;
    --nr) FC_NEIGHBOR_RADIUS="$2"; shift 2 ;;
    --sr) FC_SEPARATION_RADIUS="$2"; shift 2 ;;
    --aw) FC_ALIGN_WEIGHT="$2"; shift 2 ;;
    --cw) FC_COHESION_WEIGHT="$2"; shift 2 ;;
    --sw) FC_SEPARATION_WEIGHT="$2"; shift 2 ;;
    --max) FC_MAX_SPEED="$2"; shift 2 ;;
    --dt) FC_DT="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

command -v xcrun >/dev/null || { echo "xcrun not found (Xcode Command Line Tools required)" >&2; exit 1; }
command -v processing-java >/dev/null || { echo "processing-java not found (add Processing to PATH)" >&2; exit 1; }

echo "[run] Building Metal artifacts..."
chmod +x "$BUILD_SH" 2>/dev/null || true
"$BUILD_SH"

echo "[run] Launching Processing sketch ($FC_BACKEND)"
export FC_BACKEND FC_BOID_COUNT FC_WIDTH FC_HEIGHT \
       FC_NEIGHBOR_RADIUS FC_SEPARATION_RADIUS FC_ALIGN_WEIGHT \
       FC_COHESION_WEIGHT FC_SEPARATION_WEIGHT FC_MAX_SPEED FC_DT

processing-java --sketch="$SKETCH_DIR" --run

