.DEFAULT_GOAL := help

.PHONY: docs-examples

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
# The framework packages build in release mode in their own directory, so a dependency
# missing from an .opam file or a library reaching into the application fails here.
PACKAGE_BUILD_DIR ?= _build_package
FRAMEWORK_PACKAGES := orest-web,orest-web-client-unix,orest-web-otel
# The test directories the packages' run-test fields name; the application's tests are
# not part of any framework package.
FRAMEWORK_TEST_DIRS := orest-web support/api_contract_diff support/api_client_unix support/otel_telemetry
TEST ?=
# The framework's contract tools over this application's specs, one command each.
API_TOOL = $(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/api_tool.exe --

TEST_SOURCES := $(wildcard test/*_test.ml orest-web/test/*_test.ml)
TEST_NAMES := $(sort $(basename $(notdir $(TEST_SOURCES))))
SELECTED_TEST := $(filter %/$(strip $(TEST)).ml,$(TEST_SOURCES))

ifneq ($(strip $(TEST)),)
TEST_COMMAND = exec --build-dir "$(BUILD_DIR)" $(TEST_WATCH_FLAGS) ./$(SELECTED_TEST:.ml=.exe)
else
TEST_COMMAND = runtest --build-dir "$(BUILD_DIR)" $(TEST_WATCH_FLAGS)
endif

.PHONY: help dev dev-ui doctor build test test-watch validate-test test-framework package-check check check-client client client-watch contract-check contract-baseline routes routes-baseline schemas schemas-baseline errors errors-baseline conventions hygiene docs-check trace trace-check architecture architecture-check architecture-baseline architecture-rules module-map module-map-check module-map-baseline quickstart-check review new-dto new-endpoint verify docs observability-up observability-down format fix clean-builds watch run openapi mock seed-demo generate-queries mutation

help:
	@echo "dev             Start the database, migrate, and restart the API on edits"
	@echo "dev-ui          Start the UI dev server and keep the client in sync (needs Node)"
	@echo "doctor          Diagnose tools, configuration, API port, and database access"
	@echo "build           Compile all targets"
	@echo "test            Run all tests, or one suite with TEST=registry_test"
	@echo "test-watch      Rerun tests on edits; optionally set TEST=registry_test"
	@echo "test-transactions Run PostgreSQL transaction tests (needs DATABASE_URL)"
	@echo "test-framework  Run only the reusable HTTP framework tests"
	@echo "package-check   Build and test the framework opam packages on their own"
	@echo "check           Build, test, and check formatting (same as CI)"
	@echo "verify          check + docs + check-client; everything CI enforces"
	@echo "review          Print the change budget, review risks, and semantic delta of the working tree"
	@echo "check-client    Regenerate the OpenAPI client and build the UI (needs Node)"
	@echo "client          Regenerate the OpenAPI document and TypeScript client (needs Node)"
	@echo "client-watch    Regenerate the TypeScript client while the API contract changes"
	@echo "contract-check  Fail if the contract breaks an existing client or an index is stale"
	@echo "contract-baseline  Rewrite the contract baseline and the generated indices"
	@echo "routes          Print the endpoint index with source locations (file:line)"
	@echo "routes-baseline  Rewrite contract/routes.md from the endpoint contract"
	@echo "schemas         Print the component/field index with source locations"
	@echo "schemas-baseline  Rewrite contract/schemas.md from the contract"
	@echo "errors          Print the error-code table"
	@echo "errors-baseline  Rewrite contract/errors.md from the framework"
	@echo "conventions     Check operation-id, tag, and summary conventions"
	@echo "quickstart-check  Build the README quickstart exactly as written"
	@echo "architecture    Print the generated library dependency map"
	@echo "architecture-check  Fail if docs/product/architecture-map.md is stale"
	@echo "architecture-baseline  Rewrite docs/product/architecture-map.md"
	@echo "architecture-rules  Fail if a library depends on a forbidden layer"
	@echo "module-map      Print the generated module reading map"
	@echo "module-map-check  Fail if docs/product/module-map.md is stale"
	@echo "hygiene         Check for escape hatches, suppressed warnings, and skipped tests"
	@echo "docs-check      Fail on a broken documentation link or an unreachable page"
	@echo "trace           Print the handler -> service -> port -> adapter -> query chain"
	@echo "trace-check     Fail if the trace conventions do not hold"
	@echo "new-dto         Print a DTO skeleton (name=Widget)"
	@echo "new-endpoint    Print an endpoint skeleton (name=getWidget)"
	@echo "mutation        Run mutation testing on the framework (needs mutaml; use the devcontainer)"
	@echo "docs            Build the odoc HTML API reference (needs odoc)"
	@echo "docs-examples   Compile and run the executable Markdown tutorials"
	@echo "observability-up  Start the collector, Tempo, Prometheus, and Grafana"
	@echo "observability-down  Stop the observability stack"
	@echo "format          Apply the project's formatting rules"
	@echo "fix             Apply formatting and regenerate the architecture and module maps"
	@echo "clean-builds    Delete _build and every _build_* directory (stop watchers first)"
	@echo "watch           Rebuild on changes using the active OPAM switch"
	@echo "run             Start the API using environment configuration"
	@echo "openapi         Export the API contract without starting the server"
	@echo "mock            Serve the contract as a mock on :8080 without a database"
	@echo "generate-queries Regenerate lib/infrastructure/queries*.ml with sqlc-ocaml"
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

package-check:
	$(DUNE) build --build-dir "$(PACKAGE_BUILD_DIR)" -p $(FRAMEWORK_PACKAGES) @install
	$(DUNE) runtest --build-dir "$(PACKAGE_BUILD_DIR)" -p $(FRAMEWORK_PACKAGES) $(FRAMEWORK_TEST_DIRS)

check:
	$(DUNE) build --build-dir "$(BUILD_DIR)" @all @runtest @fmt
	@$(MAKE) --no-print-directory package-check
	@$(MAKE) --no-print-directory contract-check
	@$(MAKE) --no-print-directory conventions
	@$(MAKE) --no-print-directory hygiene
	@$(MAKE) --no-print-directory architecture-check
	@$(MAKE) --no-print-directory architecture-rules
	@$(MAKE) --no-print-directory module-map-check
	@$(MAKE) --no-print-directory docs-check
	@$(MAKE) --no-print-directory trace-check
	@$(MAKE) --no-print-directory quickstart-check

# The README quickstart's code and dune stanza, built as a newcomer would copy them.
quickstart-check:
	@DUNE="$(DUNE)" BUILD_DIR="$(BUILD_DIR)" sh scripts/quickstart_check.sh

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

# Fail when the current endpoint contract would break an existing client. The baseline
# is committed; regenerate it with `make contract-baseline` after an intended change.
contract-check:
	$(API_TOOL) contract
	$(API_TOOL) routes --check contract/routes.md
	$(API_TOOL) schemas --check contract/schemas.md
	$(API_TOOL) errors --check contract/errors.md

contract-baseline:
	$(API_TOOL) contract --update
	$(API_TOOL) routes --update contract/routes.md
	$(API_TOOL) schemas --update contract/schemas.md
	$(API_TOOL) errors --update contract/errors.md

# The endpoint index, with each operation linked to its declaration. Read this instead
# of the OpenAPI document to see the server's surface; contract/routes.md is the stable,
# source-free copy that contract-check verifies.
routes:
	$(API_TOOL) routes --source

routes-baseline:
	$(API_TOOL) routes --update contract/routes.md

# The schema index, with each component linked to its declaration. Read this instead of
# the generated OpenAPI document to see the data surface; contract/schemas.md is the
# stable, source-free copy that contract-check verifies.
schemas:
	$(API_TOOL) schemas --source

schemas-baseline:
	$(API_TOOL) schemas --update contract/schemas.md

# Every error code, with its status and the constructors that produce it, derived from
# the same exhaustive match the server answers with.
errors:
	$(API_TOOL) errors

errors-baseline:
	$(API_TOOL) errors --update contract/errors.md

# Conventions that make the endpoint surface readable but are not type errors.
conventions:
	$(API_TOOL) conventions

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

# The documentation graph: a broken relative link or a page linked from nowhere fails.
docs-check:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/check_docs.exe

docs-examples:
	$(DUNE) runtest --build-dir "$(BUILD_DIR)" orest-web/test/docs

# The chain an operation follows: declaration -> handler -> service -> ports -> adapters
# -> queries. `make trace operation=getProjectRegistryEntry` prints one; `trace` alone
# lists the operation ids. See docs/decisions/0002-handler-to-sql-trace.md.
trace:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/trace.exe -- $(operation)

trace-check:
	$(DUNE) build --build-dir "$(BUILD_DIR)" ./scripts/trace.exe
	@sh test/trace_test.sh "$(BUILD_DIR)/default/scripts/trace.exe"

# Print the semantic delta of the working tree against HEAD, for review.
review:
	@sh scripts/review.sh

# The canonical skeleton for a new DTO or endpoint, to fill in rather than invent.
new-dto:
	@$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/scaffold.exe dto "$(name)"

new-endpoint:
	@$(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/scaffold.exe endpoint "$(name)"

# Mutation testing: does a test actually catch a broken implementation? `mutaml`
# instruments the framework library (see the `instrumentation` field in orest-web/dune),
# so this only runs where mutaml is installed. It needs OCaml 5.3; run it in the
# devcontainer. See docs/decisions/0001-reviewer-tooling-ocaml-version.md.
mutation:
	@command -v mutaml-runner >/dev/null 2>&1 || { \
	  echo "mutaml is not installed on this switch (it needs OCaml 5.3)."; \
	  echo "Run 'make mutation' in the devcontainer; see docs/decisions/0001-reviewer-tooling-ocaml-version.md"; \
	  exit 2; \
	}
	$(DUNE) build --build-dir "$(BUILD_DIR)" orest-web/test --instrument-with mutaml
	mutaml-runner "$(BUILD_DIR)/default/orest-web/test/property_test.exe"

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

# Everything `make check` can fail on that has exactly one right answer: formatting and
# the two maps derived from the source tree. The contract baseline and its indices are
# left out on purpose, because refreshing them accepts an API change; review that with
# `make review` and run `make contract-baseline` yourself. `dune fmt` exits non-zero
# whenever it rewrites a file, so its status is ignored; a file it cannot parse fails
# the map builds that follow.
fix:
	@$(DUNE) fmt --build-dir "$(BUILD_DIR)" >/dev/null 2>&1 || true
	@$(MAKE) --no-print-directory architecture-baseline
	@$(MAKE) --no-print-directory module-map-baseline
	@git status --short

# Every build directory is a disposable cache. Old ones keep deleted sources and stale
# results, which then show up in searches and can mask a failing check.
clean-builds:
	rm -rf _build _build_*/

watch:
	$(DUNE) build --build-dir "$(BUILD_DIR)" --watch @all

run:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./bin/main.exe

openapi:
	$(API_TOOL) openapi --output "$(OPENAPI_OUTPUT)"

# Serve the API contract as a mock on :8080, without a database. Run this instead of
# `make dev` to develop a frontend against the documented shapes; every documented
# operation answers an example of its first success response.
mock:
	$(API_TOOL) mock --port 8080

# Regenerate the sqlc-ocaml query modules from db/schema.sql and db/queries/*.sql.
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

.PHONY: test-transactions
test-transactions:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./test/integration/transaction_test.exe
