# syntax=docker/dockerfile:1.7
#
# Multi-stage Alpine/musl static build for orest.
# Every C dependency (libpq, OpenSSL, libev, GMP, zlib, libpg_query, musl) is
# linked statically, producing both:
#   - `--target artifacts`: stripped static binaries (/bin/{orest,qb-migrate,api_tool})
#     for bare-metal deployment (`make release-binary` and release-binary.yml).
#   - default (`runtime`): a minimal Alpine container carrying only the static
#     binaries, SQL migrations, and CA certificates (~35 MB, non-root).

ARG ALPINE_OCAML_IMAGE=ocaml/opam:alpine-ocaml-5.4
FROM ${ALPINE_OCAML_IMAGE} AS deps

ARG QB_REPO=https://github.com/swuecho/qb.git
ARG QB_VERSION=master
ARG LIBPG_QUERY_VERSION=17-6.1.0

USER root
RUN apk add --no-cache \
    file \
    gmp-dev \
    gmp-static \
    libev-dev \
    libpq-dev \
    openssl-dev \
    openssl-libs-static \
    pkgconf \
    zlib-dev \
    zlib-static

# Build libpg_query (Postgres's parser, a static library) which qb-migrate links.
RUN git clone --quiet --depth 1 --branch "${LIBPG_QUERY_VERSION}" \
      https://github.com/pganalyze/libpg_query.git /tmp/libpg_query \
    && make -C /tmp/libpg_query -j"$(nproc)" \
    && make -C /tmp/libpg_query install \
    && rm -rf /tmp/libpg_query

USER opam
WORKDIR /home/opam/src

# Refresh opam-repository in its own layer so qb ref bumps reuse it.
RUN git -C /home/opam/opam-repository pull --quiet origin master \
    && opam update --quiet

# Pin qb packages matching CI.
RUN git clone --quiet --depth 1 --branch "${QB_VERSION}" "${QB_REPO}" /tmp/qb \
    && for package in qb qb-lwt qb-pg-parse qb-migrate; do \
         opam pin add --yes --no-action "$package" /tmp/qb; \
       done

# Install OCaml dependencies for orest and qb-migrate in a single opam solve so
# source edits reuse this layer. --no-depexts is required on Alpine because
# conf-postgresql's depext metadata still names postgresql14-dev, whereas we
# explicitly install libpq-dev (and all static archives) above.
COPY --chown=opam:opam dune-project *.opam ./
RUN opam install --yes --no-depexts . /tmp/qb/qb-migrate.opam --deps-only

FROM deps AS build

COPY --chown=opam:opam dune ./
COPY --chown=opam:opam bin ./bin
COPY --chown=opam:opam lib ./lib
COPY --chown=opam:opam orest-web ./orest-web
COPY --chown=opam:opam support ./support
COPY --chown=opam:opam scripts ./scripts

# Build the server and OpenAPI export tool statically.
RUN opam exec -- dune build --profile static ./bin/main.exe ./scripts/api_tool.exe

# Build qb-migrate statically (it links both libpg_query.a and libpq.a, which both
# embed Postgres's src/common and src/port helpers, so allow duplicate definitions
# across those archives).
RUN cat > /tmp/qb/dune <<'EOF'
(env
 (static
  (link_flags
   (:standard
    -ccopt -static
    -ccopt -no-pie
    -ccopt -Wl,--allow-multiple-definition
    -cclib -lpgcommon_shlib
    -cclib -lpgport_shlib
    -cclib -lssl
    -cclib -lcrypto
    -cclib -lz))))
EOF
RUN cd /tmp/qb \
    && opam exec -- dune build --profile static ./migrate/bin/main.exe

# Strip and verify every produced binary is genuinely statically linked.
RUN mkdir -p /home/opam/out/bin \
    && install -m 755 _build/default/bin/main.exe /home/opam/out/bin/orest \
    && install -m 755 /tmp/qb/_build/default/migrate/bin/main.exe /home/opam/out/bin/qb-migrate \
    && install -m 755 _build/default/scripts/api_tool.exe /home/opam/out/bin/api_tool \
    && strip /home/opam/out/bin/orest /home/opam/out/bin/qb-migrate /home/opam/out/bin/api_tool \
    && for bin in /home/opam/out/bin/orest /home/opam/out/bin/qb-migrate /home/opam/out/bin/api_tool; do \
         info=$(file "$bin"); \
         echo "$info"; \
         case "$info" in \
           *"statically linked"* | *"static-pie linked"*) ;; \
           *) echo "ERROR: $bin is not statically linked" >&2; exit 1 ;; \
         esac; \
       done

# Export stage for `docker buildx build --target artifacts --output type=local,dest=...`.
FROM scratch AS artifacts
COPY --from=build /home/opam/out/bin/orest /bin/orest
COPY --from=build /home/opam/out/bin/qb-migrate /bin/qb-migrate
COPY --from=build /home/opam/out/bin/api_tool /bin/api_tool

# Minimal runtime image: carries only the static binaries, migrations, and CA certs.
FROM alpine:3.21 AS runtime

RUN apk add --no-cache ca-certificates \
    && addgroup -S orest \
    && adduser -S -G orest -h /app orest

WORKDIR /app
COPY --from=build /home/opam/out/bin/orest /usr/local/bin/orest
COPY --from=build /home/opam/out/bin/qb-migrate /usr/local/bin/qb-migrate
COPY --chown=orest:orest db/migrations ./db/migrations

USER orest
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/orest"]
