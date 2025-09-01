# Boids Demo (Metal + Processing)

This demo runs a Metal compute kernel to update boid positions and streams them to a Processing sketch for rendering. A CPU fallback is included when the Metal runner is unavailable.

## Prereqs
- macOS with Xcode Command Line Tools (for `xcrun`, `clang++`, Metal SDK)
- Processing with `processing-java` on PATH

## Build

- `make build` — compiles `src/metal/boids.metal` to `build/boids.metallib` and the runner to `bin/boids_metal`.

## Run

- `make dev` — builds Metal pieces and launches Processing sketch `FishCloudSketch`.
- Env overrides (optional): set in shell or `.env` (manually export)
  - `FC_BOID_COUNT`, `FC_WIDTH`, `FC_HEIGHT`,
    `FC_NEIGHBOR_RADIUS`, `FC_SEPARATION_RADIUS`,
    `FC_ALIGN_WEIGHT`, `FC_COHESION_WEIGHT`, `FC_SEPARATION_WEIGHT`,
    `FC_MAX_SPEED`, `FC_MIN_SPEED`, `FC_DT`, `FC_WANDER_WEIGHT`,
    `FC_ALIGN_RADIUS`, `FC_COHESION_RADIUS`,
    `FC_CROWD_THRESHOLD`, `FC_CROWD_SEP_BOOST`, `FC_CROWD_PUSH_WEIGHT`,
    `FC_BACKEND`.

## Notes
- The Processing sketch starts `bin/boids_metal` and reads frames from stdout:
  - header: `frame <index> <count>`
  - data line: `x y x y ...` (count pairs)
- For portability, the sketch falls back to CPU boids if the Metal runner can’t start.
- Kernel now uses a uniform grid for neighbor search (3x3 adjacent cells), reducing per‑boid checks to O(1) on average. This allows higher counts (e.g., ~10k) at higher FPS.
- You can throttle stdout to reduce I/O overhead with `FC_OUTPUT_EVERY` (e.g., `2` to output every other frame).
- To avoid over-convergence, the simulation adds:
  - inverse-distance-squared separation (stronger when crowded),
  - a small per-boid wander term (`FC_WANDER_WEIGHT`), and
  - a minimum speed clamp (`FC_MIN_SPEED`). Tune these to taste.

### Anti-Crowding
- When local neighbor count exceeds `FC_CROWD_THRESHOLD`, separation is boosted by
  `1 + FC_CROWD_SEP_BOOST * crowdFactor` and an outward push from the local centroid
  is applied with weight `FC_CROWD_PUSH_WEIGHT * crowdFactor`.
  - `crowdFactor = max((neighbors - threshold)/threshold, 0)`.
- Alignment/cohesion can use separate radii (`FC_ALIGN_RADIUS`, `FC_COHESION_RADIUS`); defaults make them equal to `FC_NEIGHBOR_RADIUS`.
