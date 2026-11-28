.DEFAULT_GOAL := help

.PHONY: docs-examples

DUNE ?= opam exec -- dune
BUILD_DIR ?= _build
TEST_WATCH_BUILD_DIR ?= _build_test_watch
# The framework packages build in release mode in their own directory, so a dependency
# missing from an .opam file fails here.
PACKAGE_BUILD_DIR ?= _build_package
FRAMEWORK_PACKAGES := orest-web,orest-http-cohttp,orest-web-client-unix,orest-web-otel,orest-web-qb
FRAMEWORK_TEST_DIRS := orest-web support/orest_http_cohttp support/api_contract_diff support/api_client_unix support/otel_telemetry support/orest_qb
TEST ?=
# This repository's own checks and generators.
REPO_TOOL = $(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/repo_tool.exe --

TEST_SOURCES := $(wildcard test/*_test.ml orest-web/test/*_test.ml)
TEST_NAMES := $(sort $(basename $(notdir $(TEST_SOURCES))))
SELECTED_TEST := $(filter %/$(strip $(TEST)).ml,$(TEST_SOURCES))

ifneq ($(strip $(TEST)),)
TEST_COMMAND = exec --build-dir "$(BUILD_DIR)" $(TEST_WATCH_FLAGS) ./$(SELECTED_TEST:.ml=.exe)
else
TEST_COMMAND = runtest --build-dir "$(BUILD_DIR)" $(TEST_WATCH_FLAGS)
endif

.PHONY: help tests-and-format repo-check build test test-watch validate-test test-framework package-check check hygiene docs-check architecture architecture-rules module-map quickstart-check review new-dto new-endpoint verify docs format fix clean-builds watch mutation

help:
	@echo "build           Compile all targets"
	@echo "test            Run all tests, or one suite with TEST=property_test"
	@echo "test-watch      Rerun tests on edits; optionally set TEST=property_test"
	@echo "test-framework  Run only the reusable HTTP framework tests"
	@echo "package-check   Build and test the framework opam packages on their own"
	@echo "check           Build, then run every check and list the ones that failed (same as CI)"
	@echo "repo-check      Check the maps, layer rules, hygiene, and documentation graph"
	@echo "verify          check + docs; everything CI enforces"
	@echo "review          Print the change budget, review risks, and semantic delta of the working tree"
	@echo "quickstart-check  Build the README quickstart exactly as written"
	@echo "architecture    Print the generated library dependency map"
	@echo "architecture-rules  Fail if a library depends on a forbidden layer"
	@echo "module-map      Print the generated module reading map"
	@echo "hygiene         Check for escape hatches, suppressed warnings, and skipped tests"
	@echo "docs-check      Fail on a broken documentation link or an unreachable page"
	@echo "new-dto         Print a DTO skeleton (name=Widget)"
	@echo "new-endpoint    Print an endpoint skeleton (name=getWidget)"
	@echo "mutation        Run mutation testing on the framework (needs mutaml; use the devcontainer)"
	@echo "docs            Build the odoc HTML API reference (needs odoc)"
	@echo "docs-examples   Compile and run the executable Markdown tutorials"
	@echo "format          Apply the project's formatting rules"
	@echo "fix             Apply formatting and regenerate the architecture and module maps"
	@echo "clean-builds    Delete _build and every _build_* directory (stop watchers first)"
	@echo "watch           Rebuild on changes using the active OPAM switch"

build:
	$(DUNE) build --build-dir "$(BUILD_DIR)" @all

validate-test:
ifneq ($(strip $(TEST)),)
ifneq ($(words $(SELECTED_TEST)),1)
	$(error TEST must name exactly one OCaml suite. Available: $(TEST_NAMES))
endif
endif

test: validate-test
	$(DUNE) $(TEST_COMMAND)

test-watch: BUILD_DIR = $(TEST_WATCH_BUILD_DIR)
test-watch: TEST_WATCH_FLAGS = --watch
test-watch: validate-test
	$(DUNE) $(TEST_COMMAND)

test-framework:
	$(DUNE) runtest --build-dir "$(BUILD_DIR)" orest-web/test

package-check:
	$(DUNE) build --build-dir "$(PACKAGE_BUILD_DIR)" -p $(FRAMEWORK_PACKAGES) @install
	$(DUNE) runtest --build-dir "$(PACKAGE_BUILD_DIR)" -p $(FRAMEWORK_PACKAGES) $(FRAMEWORK_TEST_DIRS)

CHECK_STEPS := tests-and-format package-check repo-check quickstart-check

check:
	@$(DUNE) build --build-dir "$(BUILD_DIR)" @all || { \
	  echo "make check: the build failed, so no check was run"; exit 1; }
	@failed=""; \
	for step in $(CHECK_STEPS); do \
	  echo "== $$step"; \
	  $(MAKE) --no-print-directory $$step || failed="$$failed $$step"; \
	done; \
	echo; \
	if [ -n "$$failed" ]; then echo "make check FAILED:$$failed"; exit 1; fi; \
	echo "make check passed ($(words $(CHECK_STEPS)) steps)"

tests-and-format:
	$(DUNE) build --build-dir "$(BUILD_DIR)" @runtest @fmt

quickstart-check:
	@DUNE="$(DUNE)" BUILD_DIR="$(BUILD_DIR)" sh scripts/quickstart_check.sh

verify: check docs

repo-check:
	$(REPO_TOOL) check

architecture:
	$(REPO_TOOL) architecture

architecture-rules:
	$(REPO_TOOL) architecture --rules

module-map:
	$(REPO_TOOL) module-map

hygiene:
	$(REPO_TOOL) hygiene

docs-check:
	$(REPO_TOOL) docs

docs-examples:
	$(DUNE) runtest --build-dir "$(BUILD_DIR)" orest-web/test/docs

review:
	@sh scripts/review.sh

new-dto:
	@$(REPO_TOOL) new dto "$(name)"

new-endpoint:
	@$(REPO_TOOL) new endpoint "$(name)"

mutation:
	@command -v mutaml-runner >/dev/null 2>&1 || { \
	  echo "mutaml is not installed on this switch (it needs OCaml 5.3)."; \
	  echo "Run 'make mutation' in the devcontainer; see docs/decisions/0001-reviewer-tooling-ocaml-version.md"; \
	  exit 2; \
	}
	$(DUNE) build --build-dir "$(BUILD_DIR)" orest-web/test --instrument-with mutaml
	mutaml-runner "$(BUILD_DIR)/default/orest-web/test/property_test.exe"

docs:
	@opam exec -- which odoc >/dev/null 2>&1 || { \
	  echo "odoc is not installed; run: opam install odoc"; exit 2; \
	}
	$(DUNE) build --build-dir "$(BUILD_DIR)" @doc

format:
	$(DUNE) fmt --build-dir "$(BUILD_DIR)"

fix:
	@$(DUNE) fmt --build-dir "$(BUILD_DIR)" >/dev/null 2>&1 || true
	@$(REPO_TOOL) update
	@git status --short

clean-builds:
	rm -rf _build _build_*/

watch:
	$(DUNE) build --build-dir "$(BUILD_DIR)" --watch @all
