# Deploying to a single host

Scripts for running the registry on an ordinary Linux host: no Docker, no OCaml
toolchain, and no build on the host itself. The binary is built by
[`release-binary.yml`](../.github/workflows/release-binary.yml) on a GitHub
runner and shipped as one bundle.

[`docs/product/deployment.md`](../docs/product/deployment.md) explains why the
deployment has this shape. This file is the runbook.

## What the host must already have

- **systemd**, and an unprivileged account to own the application. The scripts
  never create accounts.
- **Caddy**, if you want it to serve the UI and terminate TLS. Any other reverse
  proxy works; you then write its configuration yourself and set
  `CADDY_MANAGE_SITE=0`.
- **PostgreSQL**, reachable from the host. The scripts create a role and a
  database in an existing cluster; they do not install or tune a server.
- **Any modern Linux host matching the target architecture** (`linux/amd64` by
  default, or `linux/arm64` via workflow dispatch). The binaries are statically
  linked on Alpine/musl, so they have no glibc version requirement and carry no
  shared libraries.

You can also build the exact same static binaries locally (including from macOS)
with Docker Buildx:

```sh
make release-binary                             # linux/amd64 -> dist/bin/
make release-binary RELEASE_PLATFORM=linux/arm64
```

## First deployment

1. Build a bundle: push to `deploy-build`, or dispatch the workflow.

2. Configure, on your workstation:

   ```sh
   cp deploy/deploy.env.example deploy/deploy.env
   $EDITOR deploy/deploy.env
   ```

3. Copy `deploy/` to the host and install the bundle:

   ```sh
   scp -r deploy user@host:~/
   deploy/ship.sh user@host
   ```

   `install.sh` unpacks the bundle and, on a first run, generates
   `orest.env` with a fresh database password and JWT secret. That file is the
   only place either secret lives, and it is never committed.

4. Run the privileged setup once:

   ```sh
   ssh user@host 'sudo ~/deploy/bootstrap.sh'
   ```

   This creates the role and database, installs and starts the systemd unit
   (which migrates before serving), and publishes the Caddy site.

Then check `https://<domain>/` for the UI and `https://<domain>/health/ready`
for the API.

## Later deployments

```sh
deploy/ship.sh user@host
ssh user@host 'sudo systemctl restart orest'
```

The unit runs pending migrations as `ExecStartPre` (`qb-migrate up`), so a
restart always reaches a migrated schema. `install.sh` keeps the existing `orest.env`, so a variable
added to the generated file later must be added to an existing one by hand. In
particular, an `orest.env` without `TRUSTED_PROXIES=127.0.0.1` sees every request
as coming from Caddy, and the login rate limit then applies to all clients
together.

## Moving a deployment from migra to qb-migrate

A host deployed before the switch to qb has a database that migra migrated, and
`qb-migrate up` would try to apply every migration again. Adopt it once, after
`ship.sh` installs the new bundle and before restarting the unit, with `APP_DIR`
replaced by the host's application directory (`APP_DIR` in `deploy.env`):

```sh
ssh user@host 'cd "$APP_DIR" && set -a && . ./orest.env && set +a && \
  QB_MIGRATE=bin/qb-migrate bin/adopt-migra-database db/migrations'
ssh user@host 'sudo systemctl restart orest'
```

It moves migra's `schema_migrations` table to the `migra_archive` schema and records
every migration as applied, refusing (and changing nothing) unless the database
matches the migrations. Running it again does nothing. See
[decision 0007](../docs/decisions/0007-qb-replaces-sqlc.md).

## A shared domain

`bootstrap.sh` writes a complete site block to `/etc/caddy/sites/<domain>.caddy`
and imports it. That works when the domain is this application's alone. If Caddy
already serves the domain for something else, the second definition will not
validate — the script rolls back and says so.

In that case set `CADDY_MANAGE_SITE=0` and merge the `handle` blocks from
[`templates/caddy-site.in`](templates/caddy-site.in) into the existing site
block by hand. Keep them as `handle` blocks: the SPA fallback uses `try_files`,
which Caddy runs in its rewrite phase, ahead of `reverse_proxy`. Written as a
plain directive it would capture paths belonging to the other services on that
domain. `handle` blocks are mutually exclusive and run in written order, so each
service keeps its own paths.

## When something is wrong

```sh
systemctl status orest
journalctl -u orest -n 50 --no-pager
```

- **The API answers but the UI is 403.** Caddy cannot traverse into the
  application directory. It is added to the owning account's group by
  `bootstrap.sh`, but supplementary groups are only applied when a process
  starts: `systemctl restart caddy`, not `reload`.
- **The service fails on start with a database error.** Check that
  `DATABASE_URL` in `orest.env` matches the role `bootstrap.sh` created, and
  that the cluster accepts password authentication from the host.
- **The binary will not execute at all.** Check that the bundle's architecture
  (`linux/amd64` vs. `linux/arm64`) matches the host (`uname -m`).
