.DEFAULT_GOAL := help

DUNE ?= opam exec -- dune
BUILD_DIR ?= _build
OPENAPI_OUTPUT ?= openapi.json
DEV_BUILD_DIR ?= _build_dev
DOCTOR_BUILD_DIR ?= _build_doctor

.PHONY: help dev doctor build test test-framework check format watch run openapi

help:
	@echo "dev             Start the database, migrate, and restart the API on edits"
	@echo "doctor          Diagnose tools, configuration, API port, and database access"
	@echo "build           Compile all targets"
	@echo "test            Run all tests that do not require PostgreSQL"
	@echo "test-framework  Run only the reusable HTTP framework tests"
	@echo "check           Build, test, and check formatting (same as CI)"
	@echo "format          Apply the project's formatting rules"
	@echo "watch           Rebuild on changes using the active OPAM switch"
	@echo "run             Start the API using environment configuration"
	@echo "openapi         Export the API contract without starting the server"
	@echo "Set BUILD_DIR=_build_check to work alongside a running watcher."

dev:
	@DEV_BUILD_DIR="$(DEV_BUILD_DIR)" DOCTOR_BUILD_DIR="$(DOCTOR_BUILD_DIR)" sh scripts/dev.sh

doctor:
	@DOCTOR_BUILD_DIR="$(DOCTOR_BUILD_DIR)" sh scripts/doctor.sh

build:
	$(DUNE) build --build-dir "$(BUILD_DIR)" @all

test:
	$(DUNE) runtest --build-dir "$(BUILD_DIR)"

test-framework:
	$(DUNE) runtest --build-dir "$(BUILD_DIR)" lib/web/framework/test

check:
	$(DUNE) build --build-dir "$(BUILD_DIR)" @all @runtest @fmt

format:
	$(DUNE) fmt --build-dir "$(BUILD_DIR)"

watch:
	$(DUNE) build --build-dir "$(BUILD_DIR)" --watch @all

run:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./bin/main.exe

openapi:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/export_openapi.exe -- --output "$(OPENAPI_OUTPUT)"
