ARG EXAMPLE_BASE_IMAGE=sqlc-ocaml-example-base:local
FROM ${EXAMPLE_BASE_IMAGE}

WORKDIR /home/opam/app
RUN opam install -y ppx_deriving_yojson
COPY --chown=opam:opam dune-project dune main.ml queries.ml queries.mli ./
RUN opam exec -- dune build ./main.exe

ENTRYPOINT ["opam", "exec", "--", "dune", "exec", "./main.exe"]
