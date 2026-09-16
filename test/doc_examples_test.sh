#!/bin/sh
# Check extraction boundaries and diagnostics independently of the tutorial.
set -eu
extractor="$1"
case "$extractor" in /*) ;; *) extractor="$PWD/$extractor" ;; esac
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM
cd "$work"
cat > example.md <<'DOC'
# Example
```sh
not OCaml
```
```ocaml
let value = 42
```
Prose is not code.
```ocaml
let () = assert (value = 42)
```
DOC
cat > expected.ml <<'ML'

# 6 "example.md"
let value = 42

# 10 "example.md"
let () = assert (value = 42)

ML
"$extractor" example.md > actual.ml
diff -u expected.ml actual.ml
printf 'No examples\n' > empty.md
if "$extractor" empty.md > actual.ml 2> error; then
  echo 'Expected missing examples to fail' >&2
  exit 1
fi
grep -q 'no OCaml examples found' error
test ! -s actual.ml
printf '```ocaml\nlet value = 42\n' > unclosed.md
if "$extractor" unclosed.md > actual.ml 2> error; then
  echo 'Expected an unclosed fence to fail' >&2
  exit 1
fi
grep -q 'unclosed.md:3: unclosed code fence' error
test ! -s actual.ml
