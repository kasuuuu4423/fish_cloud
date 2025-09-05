SHELL := /bin/bash

# Paths
BUILD_DIR := build
BIN_DIR := bin
SRC_METAL := src/metal
SRC_PROCESSING := src/processing/FishCloudSketch

# Load .env if present and export vars to subprocesses
ifneq (,$(wildcard .env))
  include .env
  # Export all keys (NAME=VALUE lines) to environment for child processes
  export $(shell sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p' .env)
endif

# Tools
METAL := xcrun metal
METALLIB := xcrun metallib
SWIFTC := xcrun swiftc
SDK := $(shell xcrun --show-sdk-path --sdk macosx)

all: build

.PHONY: setup
setup:
	@echo "Setup complete (ensure Processing and Xcode CLT installed)."

.PHONY: build
build: $(BIN_DIR)/boids_metal

metal-lib: $(BUILD_DIR)/boids.metallib

$(BUILD_DIR)/boids.metallib: $(SRC_METAL)/boids.metal | $(BUILD_DIR)/.mkdir
	$(METAL) -c -o $(BUILD_DIR)/boids.air $<
	$(METALLIB) -o $@ $(BUILD_DIR)/boids.air


$(BIN_DIR)/boids_metal: src/metal/BoidsHost.swift | $(BIN_DIR)/.mkdir
	$(SWIFTC) -O -sdk $(SDK) -framework Metal -framework Foundation $< -o $@

$(BUILD_DIR)/.mkdir:
	mkdir -p $(BUILD_DIR)
	@touch $@

$(BIN_DIR)/.mkdir:
	mkdir -p $(BIN_DIR)
	@touch $@

.PHONY: dev
dev: build
	processing-java --sketch=$(SRC_PROCESSING) --run

.PHONY: dev-osc
dev-osc: dev ## placeholder (OSC variant can be added later)

.PHONY: test
test:
	@echo "No tests yet. Add JUnit and Metal micro-bench harness under tests/."

.PHONY: lint
lint:
	@echo "Run formatters (google-java-format/clang-format) if configured."

.PHONY: fmt
fmt:
	@echo "Formatting not configured; skipping."

.PHONY: clean
clean:
	rm -rf $(BUILD_DIR) $(BIN_DIR)
