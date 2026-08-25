ARG EXAMPLE_BASE_IMAGE=sqlc-ocaml-example-base:local
FROM ${EXAMPLE_BASE_IMAGE}

WORKDIR /home/opam/app
RUN opam install -y passe base64 digestif hex migra mirage-crypto-rng ppx_deriving_yojson
COPY --chown=opam:opam dune-project ./
COPY --chown=opam:opam todo_backend.opam ./
COPY --chown=opam:opam db/migrations ./db/migrations
COPY --chown=opam:opam lib ./lib
COPY --chown=opam:opam support ./support
COPY --chown=opam:opam bin ./bin
RUN opam exec -- dune build ./bin/main.exe

ENTRYPOINT ["opam", "exec", "--", "dune", "exec", "./bin/main.exe"]
