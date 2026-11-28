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
FRAMEWORK_PACKAGES := orest-web,orest-http-cohttp,orest-web-client-unix,orest-web-otel,orest-web-qb
# The test directories the packages' run-test fields name; the application's tests are
# not part of any framework package.
FRAMEWORK_TEST_DIRS := orest-web support/orest_http_cohttp support/api_contract_diff support/api_client_unix support/otel_telemetry support/orest_qb
RELEASE_PLATFORM ?= linux/amd64
RELEASE_DIR ?= dist
TEST ?=
# The framework's contract tools over this application's specs, one command each.
API_TOOL = $(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/api_tool.exe --
# This repository's own checks and generators, which link no application library.
REPO_TOOL = $(DUNE) exec --build-dir "$(BUILD_DIR)" ./scripts/repo_tool.exe --

TEST_SOURCES := $(wildcard test/*_test.ml orest-web/test/*_test.ml)
TEST_NAMES := $(sort $(basename $(notdir $(TEST_SOURCES))))
SELECTED_TEST := $(filter %/$(strip $(TEST)).ml,$(TEST_SOURCES))

ifneq ($(strip $(TEST)),)
TEST_COMMAND = exec --build-dir "$(BUILD_DIR)" $(TEST_WATCH_FLAGS) ./$(SELECTED_TEST:.ml=.exe)
else
TEST_COMMAND = runtest --build-dir "$(BUILD_DIR)" $(TEST_WATCH_FLAGS)
endif

.PHONY: help tests-and-format repo-check dev dev-ui doctor build test test-watch validate-test test-framework package-check check check-client client client-watch contract-check contract-baseline routes schemas errors conventions hygiene docs-check trace trace-check architecture architecture-rules module-map quickstart-check review new-dto new-endpoint verify docs observability-up observability-down format fix clean-builds watch run openapi mock seed-demo generate-queries mutation release-binary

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
	@echo "check           Build, then run every check and list the ones that failed (same as CI)"
	@echo "repo-check      Check the maps, layer rules, hygiene, and documentation graph"
	@echo "verify          check + docs + check-client; everything CI enforces"
	@echo "review          Print the change budget, review risks, and semantic delta of the working tree"
	@echo "check-client    Regenerate the OpenAPI client and build the UI (needs Node)"
	@echo "client          Regenerate the OpenAPI document and TypeScript client (needs Node)"
	@echo "client-watch    Regenerate the TypeScript client while the API contract changes"
	@echo "contract-check  Fail if the contract breaks a client, an index is stale, or a convention is violated"
	@echo "contract-baseline  Rewrite the contract baseline and the generated indices"
	@echo "routes          Print the endpoint index with source locations (file:line)"
	@echo "schemas         Print the component/field index with source locations"
	@echo "errors          Print the error-code table"
	@echo "conventions     Check operation-id, tag, and summary conventions"
	@echo "quickstart-check  Build the README quickstart exactly as written"
	@echo "architecture    Print the generated library dependency map"
	@echo "architecture-rules  Fail if a library depends on a forbidden layer"
	@echo "module-map      Print the generated module reading map"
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
	@echo "generate-queries Regenerate lib/infrastructure/queries.ml with qb-pg-parse"
	@echo "seed-demo       Load registry demo data (idempotent)"
	@echo "release-binary  Build static Linux binaries into $(RELEASE_DIR)/bin/ (needs Docker Buildx)"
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

# The build is the gate: if it fails, nothing else can run. After it every step runs,
# so one `make check` reports everything that is wrong instead of the first failure.
CHECK_STEPS := tests-and-format package-check contract-check repo-check trace-check quickstart-check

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
	$(API_TOOL) check

contract-baseline:
	$(API_TOOL) update

# The endpoint index, with each operation linked to its declaration. Read this instead
# of the OpenAPI document to see the server's surface; contract/routes.md is the stable,
# source-free copy that contract-check verifies.
routes:
	$(API_TOOL) routes --source

# The schema index, with each component linked to its declaration. Read this instead of
# the generated OpenAPI document to see the data surface; contract/schemas.md is the
# stable, source-free copy that contract-check verifies.
schemas:
	$(API_TOOL) schemas --source

# Every error code, with its status and the constructors that produce it, derived from
# the same exhaustive match the server answers with.
errors:
	$(API_TOOL) errors

# Conventions that make the endpoint surface readable but are not type errors.
conventions:
	$(API_TOOL) conventions

# The repository's own checks in one run: the architecture and module maps against
# their committed copies, the layer rules, source hygiene, and the documentation graph.
# `make fix` rewrites the two maps. The targets below it run one of them alone.
repo-check:
	$(REPO_TOOL) check

# The library/executable dependency map, derived from the dune files.
architecture:
	$(REPO_TOOL) architecture

# Layer direction rules, independent of the golden map: a silently added dependency
# fails with a reason rather than only making the map stale.
architecture-rules:
	$(REPO_TOOL) architecture --rules

# The module-level reading map: one row per interface, with its first doc line.
module-map:
	$(REPO_TOOL) module-map

# Escape hatches that make a plausible change wrong: Obj.magic, assert false,
# unreviewed failwith, suppressed warnings, TODO/FIXME, skipped tests.
hygiene:
	$(REPO_TOOL) hygiene

# The documentation graph: a broken relative link or a page linked from nowhere fails.
docs-check:
	$(REPO_TOOL) docs

docs-examples:
	$(DUNE) runtest --build-dir "$(BUILD_DIR)" orest-web/test/docs

# The chain an operation follows: declaration -> handler -> service -> ports -> adapters
# -> queries. `make trace operation=getProjectRegistryEntry` prints one; `trace` alone
# lists the operation ids. See docs/decisions/0002-handler-to-sql-trace.md.
trace:
	$(API_TOOL) trace $(operation)

trace-check:
	$(DUNE) build --build-dir "$(BUILD_DIR)" ./scripts/api_tool.exe
	@sh test/trace_test.sh "$(BUILD_DIR)/default/scripts/api_tool.exe"

# Print the semantic delta of the working tree against HEAD, for review.
review:
	@sh scripts/review.sh

# The canonical skeleton for a new DTO or endpoint, to fill in rather than invent.
new-dto:
	@$(REPO_TOOL) new dto "$(name)"

new-endpoint:
	@$(REPO_TOOL) new endpoint "$(name)"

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
	@$(REPO_TOOL) update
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

# Regenerate lib/infrastructure/queries.ml from db/queries/*.sql and the migrations, and
# promote it into the source tree. Needs qb-pg-parse (and libpg_query); see
# docs/product/typed-queries.md. `dune test` fails while the committed copy is stale.
generate-queries:
	@command -v qb-pg-parse >/dev/null 2>&1 || { echo "qb-pg-parse is not installed; see docs/product/typed-queries.md"; exit 2; }
	$(DUNE) build @lib/infrastructure/runtest --auto-promote

seed-demo:
	@sh scripts/seed_demo.sh

# Build fully static Alpine/musl Linux binaries (orest, qb-migrate, api_tool) into
# $(RELEASE_DIR)/bin/ using the same Dockerfile CI uses. Override RELEASE_PLATFORM
# (e.g. linux/arm64) or RELEASE_DIR as needed.
release-binary:
	docker buildx build --platform "$(RELEASE_PLATFORM)" \
		-f Dockerfile --target artifacts \
		--output "type=local,dest=$(RELEASE_DIR)" .

.PHONY: test-transactions
test-transactions:
	$(DUNE) exec --build-dir "$(BUILD_DIR)" ./test/integration/transaction_test.exe
