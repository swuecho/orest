#!/bin/sh
set -eu
case "$1" in
  /*) generator=$1 ;;
  *) generator="$PWD/$1" ;;
esac
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT HUP INT TERM
cd "$fixture"
mkdir -p lib
printf '(library (name fixture_library))\n' > lib/dune
"$generator" architecture --update expected.md

# CI creates a local OPAM switch containing installed libraries and executables.
# Neither dependency stanzas nor files named dune belong in the project map.
mkdir -p _opam/lib/dependency _opam/bin
printf '(library (name external_dependency))\n' > _opam/lib/dependency/dune
"$generator" architecture --check expected.md
printf ')\n' > _opam/bin/dune
"$generator" architecture --check expected.md

# Project source changes must still make the baseline stale.
printf '(library (name added_library))\n' >> lib/dune
if "$generator" architecture --check expected.md; then
  echo 'Architecture check must detect project library changes' >&2
  exit 1
fi
echo 'Architecture map checks passed.'
