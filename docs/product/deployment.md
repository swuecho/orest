# Deploying to a single host

This describes how the registry is deployed to `vultr.meihao.us`, and why the
shape is what it is. It is a record of a working deployment, not a general
recipe: another host with Docker available would be served better by
[`compose.yaml`](../../compose.yaml).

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

## Why the build happens in CI

The binary must match the host's glibc, and OCaml does not cross-compile
conveniently. Building on the host is impractical on 1 vCPU with under 1 GB of
RAM, and building on an arm64 developer machine means emulating linux/amd64,
which is slow enough to discourage deploying at all.

[`.github/workflows/release-binary.yml`](../../.github/workflows/release-binary.yml)
builds on a native x86-64 runner instead. Two details of it are load-bearing:

- **The runner is pinned to `ubuntu-22.04`, not `ubuntu-latest`.** The host is
  Ubuntu 22.04 (glibc 2.35); `ubuntu-latest` is 24.04 (glibc 2.39), and a
  binary built there will not start on the host.
- **The generated TypeScript client is regenerated before the UI build.** The
  client and `openapi.json` are gitignored, so a clean checkout has no `@api`
  modules and the UI typecheck fails. The workflow runs the same
  `scripts/generate_client.sh` the Makefile uses.

The workflow publishes one `orest-bundle.tar.gz` containing the server binary,
`migra`, the shared libraries the host lacks, the migrations, and the built UI.

## Two binaries, two linking problems

Neither executable can assume anything is installed on the host, and each
needed different work to get there.

**`orest` needs its shared libraries carried alongside it.** The host has
`libpq` but not `libev`, which Lwt uses. Rather than install build dependencies
as root, the workflow copies every non-glibc library the binaries resolve into
`lib/`, and the systemd unit sets `LD_LIBRARY_PATH` to it.

**`migra` needed to be relinked.** The published `migra` depends on
`caqti-dynload` and lists the database drivers under `depopts`, so it resolves
`caqti-driver-postgresql` through findlib *at run time*. On a host with no opam
tree it aborts looking for the build machine's `_opam` path. The workflow
therefore builds migra from source with two changes to its `bin/dune`:
`caqti-driver-postgresql` is added to `libraries`, so the driver registers
itself at link time, and `(link_flags (-linkall))` is added so the linker cannot
drop a module that is reached only by that registration side effect. The result
is self-contained, which is verifiable by running it with `OCAMLFIND_CONF`
unset.

## Layout on the host

Everything the deployment owns lives under one directory, so an unprivileged
user can replace it:

```text
~/apps/orest/
  bin/{orest,migra}   the two executables
  lib/                bundled shared libraries (LD_LIBRARY_PATH)
  db/migrations/      applied by migra before the service starts
  ui/                 static files, served directly by Caddy
  orest.env           configuration and secrets, mode 600
  deploy/             the unit, the Caddyfile, and the privileged scripts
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

1. Push to the `deploy-build` branch, or dispatch the workflow, and wait for it.
2. Download and unpack the bundle:

   ```sh
   gh run download <run-id> -n orest-bundle -D /tmp/orest
   scp /tmp/orest/orest-bundle.tar.gz <host>:/tmp/
   ssh <host> 'tar -xzf /tmp/orest-bundle.tar.gz -C ~/apps/orest'
   ```

3. Restart the service: `sudo systemctl restart orest`. The unit runs the
   pending migrations before the server starts.

Only the first deployment needs the privileged steps in `deploy/`: creating the
role and database, installing the unit, and publishing the Caddy route.

## A trap worth remembering

The first run of the privileged setup left the UI returning 403. Caddy is added
to the owning user's group so it can traverse into the home directory, but the
script then *reloaded* Caddy. Supplementary groups are applied when a process
starts, so a reload — which signals the running process — keeps the old group
set. Caddy must be **restarted** after a group change.
