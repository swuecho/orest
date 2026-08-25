ARG EXAMPLE_BASE_IMAGE=sqlc-ocaml-example-base:local
FROM ${EXAMPLE_BASE_IMAGE}

USER root
RUN apt-get update \
    && apt-get install --yes --no-install-recommends libargon2-dev \
    && rm -rf /var/lib/apt/lists/*
USER opam

WORKDIR /home/opam/app
RUN opam install -y argon2 base64 digestif hex migra mirage-crypto-rng ppx_deriving_yojson
COPY --chown=opam:opam dune-project ./
COPY --chown=opam:opam todo_backend.opam ./
COPY --chown=opam:opam db/migrations ./db/migrations
COPY --chown=opam:opam lib ./lib
COPY --chown=opam:opam ppx ./ppx
COPY --chown=opam:opam bin ./bin
RUN opam exec -- dune build ./bin/main.exe

ENTRYPOINT ["opam", "exec", "--", "dune", "exec", "./bin/main.exe"]
