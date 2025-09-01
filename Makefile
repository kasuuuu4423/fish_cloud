SHELL := /bin/bash

.PHONY: setup dev dev-osc build test lint fmt

setup:
	@echo "No setup needed. Ensure Xcode tools and Processing are installed."

build:
	@chmod +x scripts/build_metal.sh
	@scripts/build_metal.sh

dev: build
	@echo "Running Processing sketch..."
	@processing-java --sketch=$(PWD)/src/processing/FishCloudSketch --run

dev-osc: build
	@echo "OSC variant not implemented; running default dev."
	@processing-java --sketch=$(PWD)/src/processing/FishCloudSketch --run

test:
	@echo "No tests yet."

lint fmt:
	@echo "Use google-java-format and clang-format per guidelines."

