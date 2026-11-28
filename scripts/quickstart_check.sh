#!/bin/sh
# Build the framework README's quickstart exactly as a newcomer copies it.
#
# make check compiles the quickstart's OCaml with the rest of the README, but inside a
# library that already links what the README needs, so a dune stanza that omits a
# library still passes there. This copies the section's dune block verbatim into a
# directory of its own and builds two programs with it:
#
# 1. the section's first ocaml block, the complete program a newcomer copies, with the
#    project's warnings as they are;
# 2. all of the section's ocaml blocks in order, so a later snippet is checked in the
#    context it extends. A snippet defines something the reader then adds to the
#    program (an endpoint to serve), so it is unused here: this build alone disables the
#    unused-value warning (32), and every other warning stays an error.
#
# The directory is removed on exit. A missing section or block fails, so the check
# cannot pass by finding nothing.
set -eu
cd "$(dirname "$0")/.."

DUNE="${DUNE:-opam exec -- dune}"
BUILD_DIR="${BUILD_DIR:-_build}"
README=orest-web/README.md
DIR=quickstart_check

# Print the fenced blocks of language $1 inside the "## Quickstart" section, in order;
# with a second argument "first", only the first one.
blocks() {
  awk -v lang="$1" -v only_first="${2:-}" '
    /^## / { in_section = ($0 == "## Quickstart") }
    in_section && !inside && !done && $0 == "```" lang { inside = 1; next }
    inside && $0 == "```" { inside = 0; done = (only_first == "first"); next }
    inside { print }
  ' "$README"
}

build() { $DUNE build --build-dir "$BUILD_DIR" "./$DIR/main.exe"; }

trap 'rm -rf "$DIR"' EXIT HUP INT TERM
rm -rf "$DIR"
mkdir "$DIR"
blocks dune first > "$DIR/dune"
blocks ocaml first > "$DIR/main.ml"
for file in dune main.ml; do
  if [ ! -s "$DIR/$file" ]; then
    echo "quickstart: no $file block in the \"## Quickstart\" section of $README" >&2
    exit 1
  fi
done
build

blocks ocaml > "$DIR/main.ml"
# The stanza as written, with one more field before its closing parenthesis.
sed '$ s/)$//' "$DIR/dune" > "$DIR/dune.with_flags"
echo ' (flags (:standard -w -32)))' >> "$DIR/dune.with_flags"
mv "$DIR/dune.with_flags" "$DIR/dune"
build
echo "quickstart in $README builds as written"
