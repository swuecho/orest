#!/bin/sh
# Build the framework README's quickstart exactly as a newcomer copies it.
#
# make check compiles the quickstart's OCaml with the rest of the README, but inside a
# library that already links what the README needs, so a dune stanza that omits a
# library still passes there. This copies the section's ocaml and dune blocks, verbatim,
# into a directory of their own and builds the executable they describe. The directory
# is removed on exit. A missing section or block fails, so the check cannot pass by
# finding nothing.
set -eu
cd "$(dirname "$0")/.."

DUNE="${DUNE:-opam exec -- dune}"
BUILD_DIR="${BUILD_DIR:-_build}"
README=orest-web/README.md
DIR=quickstart_check

# Print the first fenced block of language $1 inside the "## Quickstart" section.
block() {
  awk -v lang="$1" '
    /^## / { in_section = ($0 == "## Quickstart") }
    in_section && !inside && !done && $0 == "```" lang { inside = 1; next }
    inside && $0 == "```" { inside = 0; done = 1; next }
    inside { print }
  ' "$README"
}

trap 'rm -rf "$DIR"' EXIT HUP INT TERM
rm -rf "$DIR"
mkdir "$DIR"
block ocaml > "$DIR/main.ml"
block dune > "$DIR/dune"
for file in main.ml dune; do
  if [ ! -s "$DIR/$file" ]; then
    echo "quickstart: no $file block in the \"## Quickstart\" section of $README" >&2
    exit 1
  fi
done
$DUNE build --build-dir "$BUILD_DIR" "./$DIR/main.exe"
echo "quickstart in $README builds as written"
