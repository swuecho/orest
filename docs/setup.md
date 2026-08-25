# Project setup

This guide sets up the OCaml Todo and RealWorld API project for local
development. The commands mirror the important parts of GitHub Actions and
pin the same `sqlc-ocaml` revision used by CI.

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

## Clone and pin the sqlc runtime

Clone `sqlc-ocaml` beside this repository. Keeping it in a stable location is
important because the OPAM pin refers to that directory.

```sh
cd ..
git clone https://github.com/swuecho/sqlc-ocaml.git
git -C sqlc-ocaml checkout 858a927643a48fcd17362056d2b3993ddeedd8de
cd orest
opam pin add --no-action sqlc-ocaml-runtime-lwt ../sqlc-ocaml/runtime
```

The pinned commit must be updated deliberately when the revision in
`.github/workflows/ci.yml` changes.

## Install OCaml dependencies

Install the dependencies declared in `todo_backend.opam`, including test and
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
opam exec -- dune fmt
opam exec -- dune build @all
opam exec -- dune runtest
```

The unit tests do not require PostgreSQL.

## Run with PostgreSQL

One convenient option is to start only the Compose database, which listens on
host port 5439:

```sh
docker compose up -d db
```

Install the migration tool, apply migrations, and start the server:

```sh
opam install migra
DATABASE_URL=postgresql://todo:todo@localhost:5439/todobackend \
  opam exec -- migra migrate --dir db/migrations
DATABASE_URL=postgresql://todo:todo@localhost:5439/todobackend \
JWT_SECRET=local-development-secret \
  opam exec -- dune exec ./bin/main.exe
```

The API is then available at:

- Todo API: `http://localhost:8080/todos`
- RealWorld API: `http://localhost:8080/api`
- Readiness check: `http://localhost:8080/health/ready`
- OpenAPI document: `http://localhost:8080/openapi.json`
- Interactive API docs: `http://localhost:8080/docs`

For a fully containerized setup, use:

```sh
docker compose up --build
./e2e.sh
```

## Regenerate database queries

The sibling `sqlc-ocaml` checkout also provides `bin/sqlc-gen-ocaml`, which is
expected by `sqlc.yaml`. After changing `db/schema.sql` or `db/queries.sql`,
regenerate the checked-in query modules with:

```sh
sqlc generate
opam exec -- dune build @all
opam exec -- dune runtest
```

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

### `sqlc-ocaml-runtime-lwt` is an unknown package

This runtime is not obtained from the configured OPAM repository. Repeat the
pinning step above before installing dependencies.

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
