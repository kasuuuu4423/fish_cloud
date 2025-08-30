#!/bin/sh
set -eu

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
SKETCH_DIR="$ROOT_DIR/src/processing/FishCloudSketch"
BUILD_DIR="$ROOT_DIR/build"
LOG_DIR="$ROOT_DIR/logs"

# Defaults (can be overridden via env)
PORT=${PORT:-5005}
COUNT=${COUNT:-5000}
FPS=${FPS:-30}
HALF_W=${HALF_W:-640}
HALF_H=${HALF_H:-360}
HALF_Z=${HALF_Z:-300}
MARGIN=${MARGIN:-80}
K_IN=${K_IN:-0.08}
K_FRIC=${K_FRIC:-0.12}
MAX_BYTES=${MAX_BYTES:-8000}

# Build Metal host + metallib (invoke via sh to avoid exec perms issues)
sh "$ROOT_DIR/scripts/build_metal_host.sh"
mkdir -p "$LOG_DIR"

if [ ! -x "$BUILD_DIR/metal_sender" ]; then
  echo "[run] metal_sender not built. Aborting." >&2
  exit 1
fi

# Start Processing (external UDP mode)
if ! command -v processing-java >/dev/null 2>&1; then
  echo "[run] processing-java not found in PATH." >&2
  exit 1
fi

echo "[run] Starting Processing (external UDP on $PORT)"
(
  EXTERNAL_UDP=1 PORT="$PORT" processing-java --sketch="$SKETCH_DIR" --run 2>&1 \
  | awk '{ cmd="date +[%Y-%m-%d %H:%M:%S]"; cmd | getline d; close(cmd); print d, $0; fflush(); }'
) | tee -a "$LOG_DIR/processing.out" &
P_PID=$!

cleanup() {
  echo "[run] Stopping..."
  kill "$P_PID" 2>/dev/null || true
}
trap cleanup INT TERM EXIT

sleep 2

if pgrep -f "/build/metal_sender" >/dev/null 2>&1; then
  echo "[run] Killing existing metal_sender processes"
  pkill -f "/build/metal_sender" || true
  sleep 1
fi

if [ -x "$BUILD_DIR/metal_sender" ]; then
  echo "[run] Starting Metal sender → 127.0.0.1:$PORT (COUNT=$COUNT FPS=$FPS)"
  (
    METAL_LIB="$BUILD_DIR/kernels.metallib" PORT="$PORT" COUNT="$COUNT" FPS="$FPS" MAX_BYTES="$MAX_BYTES" \
    HALF_W="$HALF_W" HALF_H="$HALF_H" HALF_Z="$HALF_Z" \
    MARGIN="$MARGIN" K_IN="$K_IN" K_FRIC="$K_FRIC" \
    "$BUILD_DIR/metal_sender" 2>&1 \
    | awk '{ cmd="date +[%Y-%m-%d %H:%M:%S]"; cmd | getline d; close(cmd); print d, $0; fflush(); }'
  ) | tee -a "$LOG_DIR/metal_sender.out"
elif command -v python3 >/dev/null 2>&1; then
  echo "[run] Metal toolchain not available. Falling back to Python UDP sender."
  (
    COUNT="$COUNT" FPS="$FPS" PORT="$PORT" python3 "$ROOT_DIR/scripts/udp_send_particles.py" 2>&1 \
    | awk '{ cmd="date +[%Y-%m-%d %H:%M:%S]"; cmd | getline d; close(cmd); print d, $0; fflush(); }'
  ) | tee -a "$LOG_DIR/python_sender.out"
else
  echo "[run] No Metal or Python available. Showing internal CPU swarm only. Press Ctrl+C to quit."
  wait "$P_PID"
fi
