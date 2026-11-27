ARG EXAMPLE_BASE_IMAGE=orest-base:local
FROM ${EXAMPLE_BASE_IMAGE}

WORKDIR /home/opam/app
# qb, qb-lwt and qb-migrate are not on opam: the base image pins them from the qb
# repository (see docs/product/setup.md).
RUN opam install -y passe base64 digestif hex ppx_deriving_yojson httpun-lwt-unix
COPY --chown=opam:opam dune-project ./
COPY --chown=opam:opam *.opam ./
COPY --chown=opam:opam db/migrations ./db/migrations
COPY --chown=opam:opam lib ./lib
COPY --chown=opam:opam support ./support
COPY --chown=opam:opam bin ./bin
RUN opam exec -- dune build ./bin/main.exe

ENTRYPOINT ["opam", "exec", "--", "dune", "exec", "./bin/main.exe"]
