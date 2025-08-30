# Repository Guidelines

This document standardizes how to work on Fish Cloud. Keep it short, practical, and aligned with long‑running, 30fps visual performance goals.

## Project Structure & Module Organization
- `src/metal/`: Metal (MSL) compute kernels and utilities.
- `src/processing/`: Processing (Java) sketch, UI, and rendering.
- `tests/`: Unit/integration tests mirroring `src/` (e.g., `tests/processing`, `tests/metal`).
- `scripts/`: Developer scripts (build, profiling). Keep them executable.
- `docs/` and `assets/`: Specs, notes, and static resources.
- `.env.example`: Document required env vars (ports, toggles). Do not commit secrets.

## Build, Test, and Development Commands
- `make setup`: Install toolchains, hooks.
- `make dev`: Run the Processing sketch (mic/synthetic audio).
- `make dev-osc`: Run the OSC-enabled sketch (requires `oscP5`).
- `make test`: Execute tests with coverage.
- `make lint` / `make fmt`: Lint and auto‑format all code.
- `make build`: Produce a distributable bundle.
No Makefile? Use common equivalents:
- Processing: `processing-java --sketch=src/processing/FishCloudSketch --run`
- Metal app/lib build: Xcode scheme or `xcodebuild -scheme FishCloud -configuration Release`

## Coding Style & Naming Conventions
- Indentation: 4 spaces (Java/MSL). Line length ≤ 100.
- Java/Processing: PascalCase classes; camelCase methods/fields; constants in UPPER_SNAKE_CASE.
- MSL: lowerCamelCase functions, snake_case uniforms/struct fields; prefer explicit types and bounds checks.
- Formatting: Java via `google-java-format`; MSL via `clang-format` with LLVM style.

## Testing Guidelines
- Frameworks: Java → JUnit; headless checks for Processing logic; micro‑bench for kernels.
- Layout: mirror `src/`; names like `*Test.java` and `test_*.metal` harnesses.
- Coverage: target ≥ 80% for logic; exclude sketch boilerplate. Run with `make test`.

## Commit & Pull Request Guidelines
- Commits: Conventional Commits (`feat:`, `fix:`, `perf:`, `docs:`, `refactor:`, `chore:`). Imperative, concise.
- PRs: purpose, linked issues, before/after screenshots or short videos, perf notes (fps, CPU/GPU), and test evidence. Update docs and `.env.example` on config changes.

## Security & Configuration Tips
- Never commit secrets; use `.env` locally and CI secret store.
- Validate inputs and guard frame‑rate‑critical paths; add minimal logging around I/O and IPC.
