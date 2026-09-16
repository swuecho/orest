.DEFAULT_GOAL := help

DUNE ?= opam exec -- dune
BUILD_DIR ?= _build
OPENAPI_OUTPUT ?= openapi.json
DEV_BUILD_DIR ?= _build_dev
DOCTOR_BUILD_DIR ?= _build_doctor
# The OpenAPI export gets its own build directory. Reusing a directory that a
# `dune --watch` owns makes the export attach to that watcher's RPC and hang, so
# `make dev` and `make dev-ui` can run side by side.
CLIENT_BUILD_DIR ?= _build_client
TEST_WATCH_BUILD_DIR ?= _build_test_watch
TEST ?=

TEST_SOURCES := $(wildcard test/*_test.ml orest-web/test/*_test.ml)
TEST_NAMES := $(sort $(basename $(notdir $(TEST_SOURCES))))
SELECTED_TEST := $(filter %/$(strip $(TEST)).ml,$(TEST_SOURCES))

ifneq ($(strip $(TEST)),)
TEST_COMMAND = exec --build-dir "$(BUILD_DIR)" $(TEST_WATCH_FLAGS) ./$(SELECTED_TEST:.ml=.exe)
else
TEST_COMMAND = runtest --build-dir "$(BUILD_DIR)" $(TEST_WATCH_FLAGS)
endif

.PHONY: help dev dev-ui doctor build test test-watch validate-test test-framework check check-client client client-watch client-ocaml contract-check contract-baseline routes routes-baseline conventions hygiene architecture architecture-check architecture-baseline architecture-rules module-map module-map-check module-map-baseline review new-dto new-endpoint verify docs observability-up observability-down format watch run openapi mock seed-demo generate-queries coverage mutation

help:
	@echo "dev             Start the database, migrate, and restart the API on edits"
	@echo "dev-ui          Start the UI dev server and keep the client in sync (needs Node)"
	@echo "doctor          Diagnose tools, configuration, API port, and database access"
	@echo "build           Compile all targets"
	@echo "test            Run all tests, or one suite with TEST=registry_test"
	@echo "test-watch      Rerun tests on edits; optionally set TEST=registry_test"
	@echo "test-framework  Run only the reusable HTTP framework tests"
	@echo "check           Build, test, and check formatting (same as CI)"
	@echo "verify          check + docs + check-client; everything CI enforces"
	@echo "review          Print the semantic delta of the working tree, for review"
	@echo "check-client    Regenerate the OpenAPI client and build the UI (needs Node)"
	@echo "client          Regenerate the OpenAPI document and TypeScript client (needs Node)"
	@echo "client-watch    Regenerate the TypeScript client while the API contract changes"
	@echo "client-ocaml    Regenerate the OCaml client from the endpoint contract"
	@echo "contract-check  Fail if the contract breaks an existing client or the route index is stale"
	@echo "contract-baseline  Rewrite the contract baseline after an intended change"
	@echo "routes          Print the endpoint index with source locations (file:line)"
	@echo "routes-baseline  Rewrite contract/routes.md from the endpoint contract"
	@echo "conventions     Check operation-id, tag, and summary conventions"
	@echo "architecture    Print the generated library dependency map"
	@echo "architecture-check  Fail if docs/product/architecture-map.md is stale"
	@echo "architecture-baseline  Rewrite docs/product/architecture-map.md"
	@echo "architecture-rules  Fail if a library depends on a forbidden layer"
	@echo "module-map      Print the generated module reading map"
	@echo "module-map-check  Fail if docs/product/module-map.md is stale"
	@echo "hygiene         Check for escape hatches, suppressed warnings, and skipped tests"
	@echo "new-dto         Print a DTO skeleton (name=Widget)"
	@echo "new-endpoint    Print an endpoint skeleton (name=getWidget)"
	@echo "coverage        Run tests with bisect_ppx and write an HTML report (needs bisect_ppx)"
	@echo "mutation        Run mutation testing on the core (needs mutaml)"
	@echo "docs            Build the odoc HTML API reference (needs odoc)"
	@echo "observability-up  Start the collector, Tempo, Prometheus, and Grafana"
	@echo "observability-down  Stop the observability stack"
	@echo "format          Apply the project's formatting rules"
	@echo "watch           Rebuild on changes using the active OPAM switch"
	@echo "run             Start the API using environment configuration"
	@echo "openapi         Export the API contract without starting the server"
	@echo "mock            Serve the contract as a mock on :8080 without a database"
	@echo "generate-queries Regenerate lib/infrastructure/queries.ml with sqlc-ocaml"
	@echo "seed-demo       Load registry demo data (idempotent)"
	@echo "Set BUILD_DIR=_build_check to work alongside a running watcher."
	@echo "Set CLIENT_BUILD_DIR to move the client export off its own build directory."

dev:
	@DEV_BUILD_DIR="$(DEV_BUILD_DIR)" DOCTOR_BUILD_DIR="$(DOCTOR_BUILD_DIR)" sh scripts/dev.sh

# Run the UI dev server against the running API. Generates the typed client first, then
# keeps it fresh as the API contract changes, so no manual `make client` is needed. Pair
# with `make dev` in another shell.
dev-ui:
	@CLIENT_BUILD_DIR="$(CLIENT_BUILD_DIR)" sh scripts/dev_ui.sh

doctor:
	@DOCTOR_BUILD_DIR="$(DOCTOR_BUILD_DIR)" sh scripts/doctor.sh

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

# A command-line BUILD_DIR still takes precedence over this watcher default.
test-watch: BUILD_DIR = $(TEST_WATCH_BUILD_DIR)
test-watch: TEST_WATCH_FLAGS = --watch
test-watch: validate-test
	$(DUNE) $(TEST_COMMAND)

test-framework:
	$(DUNE) runtest --build-dir "$(BUILD_DIR)" orest-web/test

check:
	$(DUNE) build --build-dir "$(BUILD_DIR)" @all @runtest @fmt
	@$(MAKE) --no-print-directory contract-check
	@$(MAKE) --no-print-directory conventions
	@$(MAKE) --no-print-directory hygiene
	@$(MAKE) --no-print-directory architecture-check
	@$(MAKE) --no-print-directory architecture-rules
	@$(MAKE) --no-print-directory module-map-check

# Everything CI enforces, in one command, so `make check` and CI cannot diverge. Needs
# odoc and Node for the doc build and the client build.
verify: check docs check-client

# The generated TypeScript client and the UI compile against the exported OpenAPI
# document. Regenerating both from the contract here means a contract change that
# breaks a consumer fails in CI rather than in the browser.
check-client:
	cd client && npm ci
	@sh scripts/generate_client.sh
	cd client && npm run typecheck
	cd ui && npm ci && npm run build

# Refresh the generated contract in place, e.g. after pulling API changes. The
# generated client is not committed, so run this before starting the UI.
client:
	@CLIENT_BUILD_DIR="$(CLIENT_BUILD_DIR)" sh scripts/generate_client.sh

# Regenerate the TypeScript client whenever the running API's /openapi.json changes.
# `make dev-ui` runs this for you; use it directly to keep a separately started UI
# in sync. Honors PORT/INTERFACE for an API that is not on the default port.
client-watch:
	node scripts/watch_client.mjs

# Refresh the generated OCaml client from the contract. Unlike the TypeScript client it
# is transport-agnostic and is not compiled into this repository; it is a starting point
# for an OCaml consumer.
client-ocaml:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/generate_client.exe -- \
	  --output client/ocaml/orest_api_client.ml

# Fail when the current endpoint contract would break an existing client. The baseline
# is committed; regenerate it with `make contract-baseline` after an intended change.
contract-check:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/check_contract.exe
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/route_index.exe -- --check contract/routes.md

contract-baseline:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/check_contract.exe -- --update
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/route_index.exe -- --update contract/routes.md

# The endpoint index, with each operation linked to its declaration. Read this instead
# of the OpenAPI document to see the server's surface; contract/routes.md is the stable,
# source-free copy that contract-check verifies.
routes:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/route_index.exe -- --source

routes-baseline:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/route_index.exe -- --update contract/routes.md

# Conventions that make the endpoint surface readable but are not type errors.
conventions:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/check_conventions.exe

# The library/executable dependency map, derived from the dune files.
architecture:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/architecture_map.exe

architecture-check:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/architecture_map.exe -- \
	  --check docs/product/architecture-map.md

architecture-baseline:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/architecture_map.exe -- \
	  --update docs/product/architecture-map.md

# Layer direction rules, independent of the golden map: a silently added dependency
# fails with a reason rather than only making the map stale.
architecture-rules:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/architecture_map.exe -- --rules

# The module-level reading map: one row per interface, with its first doc line.
module-map:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/module_map.exe

module-map-check:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/module_map.exe -- \
	  --check docs/product/module-map.md

module-map-baseline:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/module_map.exe -- \
	  --update docs/product/module-map.md

# Escape hatches that make a plausible change wrong: Obj.magic, assert false,
# unreviewed failwith, suppressed warnings, TODO/FIXME, skipped tests.
hygiene:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/check_hygiene.exe

# Print the semantic delta of the working tree against HEAD, for review.
review:
	@sh scripts/review.sh

# The canonical skeleton for a new DTO or endpoint, to fill in rather than invent.
new-dto:
	@$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/scaffold.exe dto "$(name)"

new-endpoint:
	@$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/scaffold.exe endpoint "$(name)"

# Optional reviewer aids. Coverage needs bisect_ppx; mutation testing needs mutaml.
# Both make tests accountable for the behaviour they claim to pin.
coverage:
	@command -v bisect-ppx-report >/dev/null 2>&1 || { \
	  echo "bisect_ppx is not installed; run: opam install bisect_ppx"; exit 2; \
	}
	BISECT_ENABLE=yes $(DUNE) runtest --build-dir "$(BUILD_DIR)" --instrument-with bisect_ppx
	bisect-ppx-report html --build-dir "$(BUILD_DIR)"
	@echo "coverage/_coverage_report/index.html"

mutation:
	@command -v mutaml >/dev/null 2>&1 || { \
	  echo "mutaml is not installed; run: opam install mutaml"; exit 2; \
	}
	mutaml-run -m orest_web -m orest_domain -- dune runtest --build-dir "$(BUILD_DIR)"

# Build the browsable API reference. Odoc warnings are fatal (see the root dune file),
# so a doc comment that cannot be cross-referenced or a missing link fails here.
docs:
	@opam exec -- which odoc >/dev/null 2>&1 || { \
	  echo "odoc is not installed; run: opam install odoc"; exit 2; \
	}
	$(DUNE) build --build-dir "$(BUILD_DIR)" @doc

# The API runs on the host (see docs/product/setup.md); this starts only the observability
# stack. Point the API at the collector with OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318.
observability-up:
	docker compose up -d otel-collector tempo prometheus grafana

observability-down:
	docker compose stop otel-collector tempo prometheus grafana

format:
	$(DUNE) fmt --build-dir "$(BUILD_DIR)"

watch:
	$(DUNE) build --build-dir "$(BUILD_DIR)" --watch @all

run:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./bin/main.exe

openapi:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/export_openapi.exe -- --output "$(OPENAPI_OUTPUT)"

# Serve the API contract as a mock on :8080, without a database. Run this instead of
# `make dev` to develop a frontend against the documented shapes; every documented
# operation answers an example of its first success response.
mock:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/mock_server.exe -- --port 8080

# Regenerate the sqlc-ocaml query modules from db/schema.sql and db/queries.sql.
# Requires the sqlc CLI and a built plugin (see sqlc.yaml); see
# docs/product/sqlc-generation.md.
generate-queries:
	@command -v sqlc >/dev/null 2>&1 || { echo "sqlc is not installed (https://sqlc.dev)"; exit 2; }
	@test -x ../sqlc-ocaml/bin/sqlc-gen-ocaml || { \
	  echo "Build the plugin first:"; \
	  echo "  (cd ../sqlc-ocaml && go build -o bin/sqlc-gen-ocaml ./cmd/sqlc-gen-ocaml)"; \
	  exit 2; }
	sqlc generate

seed-demo:
	@sh scripts/seed_demo.sh
