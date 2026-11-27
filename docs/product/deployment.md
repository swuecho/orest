# Deploying to a single host

This explains why the deployment has the shape it does. The scripts that carry
it out, and the runbook for applying them to a host, are in
[`deploy/`](../../deploy/README.md).

The arrangement suits a host that has no Docker. One that does would be served
better by [`compose.yaml`](../../compose.yaml).

## What the host provides

The target is a 1 vCPU / 1 GB Ubuntu 22.04 box that already runs other
services. Three properties of it decide the whole design:

- **No Docker.** The `Dockerfile` and the `api` Compose profile are unusable,
  so the application ships as a native binary.
- **Caddy already terminates TLS** on 80/443 for the domain and reverse-proxies
  other services on localhost ports. The registry joins that arrangement rather
  than replacing it.
- **PostgreSQL 14 already runs** on 5432, so the application uses a dedicated
  role and database in the existing cluster instead of its own server.

Ordinary operation needs no root: the service runs as an unprivileged user from
its home directory. Root is needed only to create the database role, install
the systemd unit, and edit the Caddy configuration.

## Static Linux binaries on Alpine/musl

Building on the host is impractical on 1 vCPU with under 1 GB of RAM, and linking
dynamically against a runner's glibc ties the binary to a specific Ubuntu release
and forces the bundle to carry shared libraries.

Instead, the root [`Dockerfile`](../../Dockerfile) (`--target artifacts`) builds
fully static Linux binaries on Alpine (`ocaml/opam:alpine-ocaml-5.4`, musl libc)
using the `static` profile in the root [`dune`](../../dune) file. Every C
dependency (`libpq`, `OpenSSL`, `libev`, `GMP`, `zlib`, and `libpg_query`) is
linked from static `.a` archives (`-ccopt -static -ccopt -no-pie`), and the
build verifies with `file` that every emitted executable is statically linked.
Its default `runtime` stage packages those same binaries into a minimal Alpine
container for `docker compose --profile api up --build`.

[`.github/workflows/release-binary.yml`](../../.github/workflows/release-binary.yml)
runs that Dockerfile via Docker Buildx on `ubuntu-latest` (with GitHub Actions
layer caching), and a developer can run the same build locally — including from
macOS — with `make release-binary`. Two details are load-bearing:

- **No glibc coupling, no bundled `.so` files.** The binaries run on Ubuntu
  22.04, Ubuntu 24.04, Debian, Alpine, or a `scratch` container with no
  `LD_LIBRARY_PATH` and no runtime packages installed on the host.
- **The generated TypeScript client is regenerated before the UI build.** The
  client and `openapi.json` are gitignored, so a clean checkout has no `@api`
  modules and the UI typecheck fails. The workflow runs the exported static
  `api_tool` binary to write `openapi.json`, then regenerates the client and
  builds `ui/`.

The workflow publishes one `orest-bundle.tar.gz` containing the static server
binary, static `qb-migrate`, the one-time `adopt-migra-database` helper, the
migrations, and the built UI.

## Two binaries, static linking

Neither executable can assume anything is installed on the host.

**`orest` links PostgreSQL's static client archives explicitly.** Alpine ships
`libpq.a` alongside `libpgcommon_shlib.a` and `libpgport_shlib.a` (which export
the un-suffixed encoding helpers `libpq.a` calls), plus static archives for
OpenSSL, `libev`, GMP, and `zlib`. The `static` Dune profile passes those
archives together with `-ccopt -static -ccopt -no-pie`, producing a single
executable with `ldd` reporting `not a dynamic executable`.

**`qb-migrate` is built with the same `static` profile.** It already links
`caqti-driver-postgresql` directly (so it needs no findlib or opam tree at
runtime) and `libpg_query.a` (Postgres's SQL parser, compiled from source inside
the `Dockerfile`). Building it with the same static profile produces a matching
self-contained executable.

## Layout on the host

Everything the deployment owns lives under one directory, so an unprivileged
user can replace it:

```text
~/apps/orest/
  bin/orest                  statically linked API server
  bin/qb-migrate             statically linked migration runner
  bin/adopt-migra-database   one-time helper for hosts migrating from migra
  db/migrations/             applied by qb-migrate before the service starts
  ui/                        static files, served directly by Caddy
  orest.env                  configuration and secrets, mode 600
  deploy/                    the unit, the Caddyfile, and the privileged scripts
```

`orest.env` holds `DATABASE_URL`, `JWT_SECRET`, and `PORT`; it is the only file
carrying secrets, and it is never committed. The systemd unit reads it with
`EnvironmentFile` and runs the migrations as `ExecStartPre`, so a restart always
reaches a migrated schema.

## Routing

Caddy serves the UI at the domain root and proxies the API. The site block uses
`handle` blocks rather than named matchers, which is a correctness requirement
and not a style choice: the SPA fallback `try_files` runs in Caddy's *rewrite*
phase, which is ordered before `reverse_proxy`, so as a plain appended directive
it would rewrite paths belonging to the other services on the domain. `handle`
blocks are mutually exclusive and evaluated in written order, so each service
keeps its own paths.

## Deploying a new version

Build a bundle by pushing to `deploy-build` or dispatching the workflow, then:

```sh
deploy/ship.sh user@host
ssh user@host 'sudo systemctl restart orest'
```

The unit runs the pending migrations before the server starts. Only the first
deployment to a host needs `deploy/bootstrap.sh`, which creates the role and
database, installs the unit, and publishes the Caddy site.

## A trap worth remembering

The first run of the privileged setup left the UI returning 403. Caddy is added
to the owning user's group so it can traverse into the home directory, but the
script then *reloaded* Caddy. Supplementary groups are applied when a process
starts, so a reload — which signals the running process — keeps the old group
set. Caddy must be **restarted** after a group change.
