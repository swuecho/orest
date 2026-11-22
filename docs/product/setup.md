# Project setup

This guide sets up the Orest registry API project for local
development. The commands mirror the important parts of GitHub Actions and
pin the same qb revision used by CI.

## Prerequisites

Install the following tools:

- Git
- OPAM
- OCaml 5.4
- Dune 3.19 or newer
- PostgreSQL client libraries
- `pkg-config`
- `libev`

On macOS with Homebrew:

```sh
brew install opam libev libpq pkgconf
```

On Debian or Ubuntu:

```sh
sudo apt-get update
sudo apt-get install --yes opam libev-dev libpq-dev pkg-config
```

Initialize OPAM if this is a new installation, then create or select an OCaml
5.4 switch:

```sh
opam init
opam switch create 5.4.1 ocaml-base-compiler.5.4.1
eval "$(opam env --switch=5.4.1)"
```

If a suitable switch already exists, select it instead:

```sh
opam switch set 5.4.1
eval "$(opam env)"
```

Confirm the active compiler:

```sh
ocamlc -version
```

## Clone and pin qb

qb is not on opam yet. Clone it beside this repository and pin its packages; keeping
it in a stable location matters because the pins refer to that directory.
`qb-pg-parse` and `qb-migrate` need libpg_query, Postgres's parser
(`brew install libpg_query`, or build it from source as CI does).

```sh
cd ..
git clone https://github.com/swuecho/qb.git
cd orest
for package in qb qb-lwt qb-pg-parse qb-migrate; do
  opam pin add --no-action "$package" ../qb
done
```

The pinned revision must follow `QB_VERSION` in `.github/workflows/ci.yml`.

## Install OCaml dependencies

Install the dependencies declared in `orest.opam`, including test and
development tools:

```sh
opam install . --deps-only --with-test --with-dev-setup
```

Homebrew installs `libpq` as keg-only. If OPAM reports that
`conf-postgresql` failed at `pkg-config libpq`, rerun the installation with
its metadata path exposed:

```sh
PKG_CONFIG_PATH="$(brew --prefix libpq)/lib/pkgconfig" \
  opam install . --deps-only --with-test --with-dev-setup
```

## Build and test

Run all commands through the active OPAM environment:

```sh
make check
# Apply formatting fixes and regenerate the derived maps when needed:
make fix
```

The unit tests do not require PostgreSQL. `make check` uses the same command as
CI and never rewrites source files. Use `make help` for focused test and watch
commands. If a watcher is already running, use
`make check BUILD_DIR=_build_check` to avoid Dune lock contention.

## Run with PostgreSQL

For the everyday development loop, install Docker Compose, then run:

```sh
opam install migra
make dev
```

This checks the toolchain and API configuration, waits for the Compose database
to become healthy, applies pending migrations, and starts a local API watcher.
There is no API container image to build. Visit `http://localhost:8080/docs`.
Ctrl-C stops the watcher and API while retaining the database and its data;
`docker compose stop db` stops that database without deleting it.

Use `make doctor` when setup fails. It reports missing tools, compile errors,
invalid configuration, occupied API ports, and database connectivity problems.
On a first run, an unavailable database is expected until `make dev` starts it.
The database check uses the application adapter to validate a connection, with
a three-second timeout, and never applies migrations. It does not require `psql`.
Diagnostics do not print the database URL or credentials.

```sh
PORT=8081 make dev                       # Changes the API port
DATABASE_URL=postgresql://localhost/mydb make dev  # Uses and migrates your existing DB
make dev DEV_BUILD_DIR=_build_my_dev     # Optional separate watcher directory
make doctor DOCTOR_BUILD_DIR=_build_check
```

Development commands default to listening on `127.0.0.1`. Set `INTERFACE` to
change that. Explicit environment values always win, and `.env` is not loaded.
The watcher uses `_build_dev`; diagnostics use `_build_doctor`, so neither
competes with an editor using `_build`. These directories are ignored by Git.
They are caches: `make clean-builds` deletes `_build` and every `_build_*`
directory, which is worth doing when an old one holds sources that no longer
exist. Stop any running watcher first.

For manual control, the equivalent steps follow.

One convenient option is to start only the Compose database, which listens on
host port 5439:

```sh
docker compose up -d db
```

Install the migration tool, apply migrations, and start the server:

```sh
opam install migra
DATABASE_URL=postgresql://orest:orest@localhost:5439/orest \
  opam exec -- migra migrate --dir db/migrations
DATABASE_URL=postgresql://orest:orest@localhost:5439/orest \
JWT_SECRET=local-development-secret \
  opam exec -- dune exec ./bin/main.exe
```

The API is then available at:

- Registry API: `http://localhost:8080/api/projects/{project}/entries`
- Accounts: `http://localhost:8080/api/users`
- Readiness check: `http://localhost:8080/health/ready`
- OpenAPI document: `http://localhost:8080/openapi.json`
- Interactive API docs: `http://localhost:8080/docs`

For a fully containerized API, the `api` and `migrate` services need a base image
that is built outside this repository and tagged `orest-base:local`
(override with `EXAMPLE_BASE_IMAGE`). They are behind the `api` Compose profile,
so the default `docker compose up` starts only the database and the observability
stack and never tries to build them:

```sh
docker compose --profile api up --build
```

Without that base image, run the API on the host with `make dev` and keep the
database — and, optionally, the observability stack — in Compose. See
[observability-and-deadlines.md](observability-and-deadlines.md).

## Regenerate database queries

After changing a file in `db/queries/` or `db/migrations/`, regenerate the
checked-in `lib/infrastructure/queries.ml` (needs `qb-pg-parse`):

```sh
make generate-queries
opam exec -- dune runtest
```

See [typed queries](typed-queries.md).

Runtime schema changes must be added as new files under `db/migrations`.
Never edit a migration after it has been applied.

## Troubleshooting

### Libraries such as `dream`, `ppxlib`, or `ounit2` are not found

The project dependencies are missing from the active switch, or the shell is
using a different switch. Refresh the environment and reinstall dependencies:

```sh
eval "$(opam env)"
opam install . --deps-only --with-test --with-dev-setup
```

### `qb` or `qb-lwt` is an unknown package

qb is not obtained from the configured OPAM repository. Repeat the pinning step
above before installing dependencies.

### Dune cannot connect to `_build/.rpc/dune`

A Dune watch process or editor integration owns the build directory. Stop the
running watch task and then ask Dune to shut down cleanly:

```sh
dune shutdown
```

If the owner cannot be stopped immediately, verify the project independently
with another generated build directory:

```sh
opam exec -- dune build --build-dir _build_check @all
opam exec -- dune runtest --build-dir _build_check
dune clean --build-dir _build_check
```
