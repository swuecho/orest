<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# Build a deployable bundle in CI, and document the deployment

## What changed

A workflow that builds everything needed to run the registry on a host with no
Docker and no OCaml toolchain, and a guide explaining the deployment it feeds.
This is what was used to put the application on `vultr.meihao.us`.

**The build runs in CI because it cannot run anywhere else.** The binary has to
match the host's glibc, OCaml does not cross-compile conveniently, the host has
1 vCPU and under 1 GB of RAM, and emulating linux/amd64 on an arm64 developer
machine is slow enough to discourage deploying. A native x86-64 runner has none
of those problems.

**The runner is pinned to `ubuntu-22.04`.** The host is Ubuntu 22.04
(glibc 2.35) and `ubuntu-latest` is 24.04 (glibc 2.39); a binary built on the
latter does not start on the host. This is the one line in the workflow most
likely to be "tidied" into `ubuntu-latest` later, so it carries a comment
saying why it is not.

**migra is relinked so it is self-contained.** The published binary depends on
`caqti-dynload` and lists the drivers under `depopts`, so it resolves
`caqti-driver-postgresql` through findlib at run time and aborts on a host with
no opam tree, looking for the build machine's `_opam` path. The workflow builds
it from source with the driver in the executable's `libraries`, so it registers
at link time, and `-linkall`, so the linker cannot drop a module reached only by
that registration side effect. The alternative — shipping a findlib package
subtree and pointing `OCAMLFIND_CONF` at it — meant reconstructing part of an
opam switch on the server, and was dropped once this worked.

**The generated client is rebuilt before the UI.** The TypeScript client and
`openapi.json` are gitignored, so a clean checkout has no `@api` modules and the
UI typecheck fails. The workflow runs the same `scripts/generate_client.sh` that
`make check-client` does, after Node is set up and under the opam environment it
needs to build the OpenAPI exporter.

The bundle carries the server binary, migra, the non-glibc shared libraries the
host lacks (it has `libpq` but not `libev`), the migrations, and the built UI, so
nothing has to be installed as root.

**The deployment itself is scripted, not written down as prose.** The steps that
produced the running host are parameterised in [`deploy/`](deploy/README.md):
one `deploy.env` names the domain, account, directory, port, and database, and
the systemd unit and Caddy site are rendered from templates. `install.sh` is
unprivileged and generates the secrets on first run; `bootstrap.sh` does the
three things that need root; `ship.sh` downloads a bundle and installs it.
Applying this to another machine is a config file and two commands.

[`docs/product/deployment.md`](docs/product/deployment.md) records the host
constraints that drove these choices, the layout on the host, why the Caddy site
block uses `handle` blocks (the SPA fallback `try_files` runs in the rewrite
phase, before `reverse_proxy`, and would otherwise capture paths belonging to
other services on the domain), and how to ship a new version.

## Verification

The bundle from this workflow is running on `vultr.meihao.us`: all six
migrations applied, `/health/ready` returns `{"status":"up"}`, and
`POST /api/users` returned `201` with a signed token, exercising Argon2 hashing,
the database write, and JWT signing. migra was confirmed self-contained by
running it on the host with `OCAMLFIND_CONF` unset and no findlib tree present.

## Notes for the reviewer

The workflow triggers on pushes to `deploy-build` and on `workflow_dispatch`;
the latter only appears in the Actions UI once this is on the default branch.

The `ocaml` lower bound in the four `.opam` files is corrected here as well. It
declared `>= "5.0"`, but the code uses `Result.Syntax`, which reached the stdlib
in 5.4: compiling on 5.1, 5.2, and 5.3 all fail on it, which is how the first
build attempt for this deployment was lost. `orest-web` uses it too
(`request_decoder.ml`, and `validation_support`), so the bound applies to the
framework and not only to the application. CI has always pinned 5.4, so the bad
bound was never exercised there; the two workflows now carry a comment tying
that pin to the opam bound.
