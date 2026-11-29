# Project setup

This guide sets up the `orest` framework repository for local development. The commands
mirror GitHub Actions and pin the same `qb` branch/revision used by CI.

## Prerequisites

Install the following tools:

- Git
- OPAM
- OCaml 5.4
- Dune 3.19 or newer
- PostgreSQL client libraries (`libpq`)
- `libpg_query` (PostgreSQL's parser, required by `qb-migrate` and `qb-pg-parse`)
- `pkg-config`
- `libev`
- Docker Compose (for the local PostgreSQL database used by `starter/` and `orest-web-qb` tests)

On macOS with Homebrew:

```sh
brew install opam libev libpq libpg_query pkgconf
```

On Debian or Ubuntu:

```sh
sudo apt-get update
sudo apt-get install --yes opam libev-dev libpq-dev pkg-config build-essential
```

Debian/Ubuntu does not ship `libpg_query` as a system package, so build and install
the version pinned in `.github/workflows/ci.yml` (`LIBPG_QUERY_VERSION`):

```sh
git clone --depth 1 --branch 17-6.1.0 https://github.com/pganalyze/libpg_query.git /tmp/libpg_query
make -C /tmp/libpg_query -j"$(nproc)"
sudo make -C /tmp/libpg_query install
sudo ldconfig
```

Initialize OPAM if this is a new installation, then create or select an OCaml
5.4 switch:

```sh
opam init
opam switch create 5.4.1 ocaml-base-compiler.5.4.1
eval "$(opam env --switch=5.4.1)"
```

Confirm the active compiler:

```sh
ocamlc -version
```

## Pin qb

[`qb`](https://github.com/swuecho/qb) is a public repository but not on opam yet. Pin
its packages straight from GitHub, at the branch or revision named by `QB_VERSION` in
`.github/workflows/ci.yml`:

```sh
for package in qb qb-lwt qb-pg-parse qb-migrate; do
  opam pin add --no-action "$package" "git+https://github.com/swuecho/qb.git#master"
done
```

To work on `qb` alongside `orest`, clone it beside this repository and pin the local
checkout instead (`opam pin add --no-action "$package" ../qb`); keep that checkout on
`QB_VERSION`.

## Install OCaml dependencies

Install the dependencies declared in the repository's `.opam` files, including test,
dev (`ocamlformat`), and documentation (`odoc`) tools:

```sh
opam install . --deps-only --with-test --with-dev-setup --with-doc
```

Homebrew installs `libpq` as keg-only. If OPAM reports that
`conf-postgresql` failed at `pkg-config libpq`, rerun with its metadata path exposed:

```sh
PKG_CONFIG_PATH="$(brew --prefix libpq)/lib/pkgconfig" \
  opam install . --deps-only --with-test --with-dev-setup --with-doc
```

## Build and test

The `starter/` and `orest-web-qb` tests run against PostgreSQL (creating a fresh database
per test process), so start the Compose database first or set `DATABASE_URL`:

```sh
docker compose up -d db
make check
# Apply formatting fixes and regenerate the derived maps when needed:
make fix
```

`make check` uses the same command as CI and never rewrites source files. To run only
the in-memory HTTP framework tests without PostgreSQL, use `make test-framework`. Run
`make verify` for everything CI enforces (`check` + `docs`, requiring `odoc`). Use
`make help` for focused test and watch commands. If a watcher is already running, use
`make check BUILD_DIR=_build_check` to avoid Dune lock contention.
