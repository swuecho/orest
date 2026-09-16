# A development image for the optional reviewer aids.
#
# It is pinned to OCaml 5.3 because `bisect_ppx` and `mutaml` cannot be installed into
# the OCaml 5.4 switch CI uses without downgrading `lwt` and `ppx_deriving_yojson`; see
# docs/decisions/0001-reviewer-tooling-ocaml-version.md. Everything else about the
# project is installed by the devcontainer's postCreateCommand from the workspace.
FROM ocaml/opam:debian-12-ocaml-5.3

USER root
RUN apt-get update \
    && apt-get install --yes --no-install-recommends \
        ca-certificates \
        git \
        libpq-dev \
        m4 \
        pkg-config \
        postgresql-client \
    && rm -rf /var/lib/apt/lists/*

USER opam

# The reviewer aid: mutation testing. `make mutation` builds the framework tests with
# `--instrument-with mutaml` (see the `instrumentation` field in orest-web/dune) and runs
# `mutaml-runner`. Coverage (`bisect_ppx`) is intentionally not installed: see
# docs/decisions/0001-reviewer-tooling-ocaml-version.md.
RUN opam install --yes mutaml
