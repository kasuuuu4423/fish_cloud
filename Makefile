SHELL := /bin/sh

.PHONY: help setup dev dev-osc build build-metal-host run-metal-sender test lint fmt clean

help:
	@echo "Targets: setup, dev, build, test, lint, fmt, clean"

setup:
	@echo "[setup] Checking toolchain..."
	@command -v processing-java >/dev/null 2>&1 && echo " - processing-java: OK" || echo " - processing-java: MISSING (Install Processing CLI)"
	@command -v xcrun >/dev/null 2>&1 && echo " - xcrun: OK" || echo " - xcrun: MISSING (Xcode Command Line Tools)"
	@echo "[setup] Done. Consider installing clang-format and shellcheck for linting."

dev:
	@sh scripts/dev_processing.sh

dev-osc:
	@sh scripts/dev_processing_osc.sh

build:
	@sh scripts/build_metal.sh

build-metal-host:
	@sh scripts/build_metal_host.sh

test:
	@sh scripts/test.sh

lint:
	@sh scripts/lint.sh

fmt:
	@sh scripts/fmt.sh

clean:
	@rm -rf build
	@echo "Cleaned build artifacts."

.PHONY: run-sender
run-sender:
	@echo "[sender] Starting UDP particle sender (Ctrl+C to stop)"
	@python3 scripts/udp_send_particles.py

.PHONY: run-metal-sender
run-metal-sender: build-metal-host
	@echo "[metal] Starting Metal UDP sender (Ctrl+C to stop)"
	@BUILD_DIR=build METAL_LIB=build/kernels.metallib \
		PORT=${PORT-5005} COUNT=${COUNT-20000} FPS=${FPS-30} \
		HALF_W=${HALF_W-960} HALF_H=${HALF_H-540} HALF_Z=${HALF_Z-300} \
		MARGIN=${MARGIN-80} K_IN=${K_IN-0.08} K_FRIC=${K_FRIC-0.12} \
		./build/metal_sender
