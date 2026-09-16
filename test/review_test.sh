#!/bin/sh
# The review assistant is informational, but its warnings must fire on the right shape:
# an implementation change with no test warns, and the warning clears once a test
# changes. The contract and UI sections are exercised elsewhere (they need dune/Node),
# so this runs with SKIP_UI=1 and a fixture with no baseline.
set -eu
script=$1

fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT HUP INT TERM
mkdir -p "$fixture/scripts" "$fixture/lib/web" "$fixture/contract"
cp "$script" "$fixture/scripts/review.sh"
cd "$fixture"
git init -q
git config user.email review@test
git config user.name review
printf 'let x = 1\n' >lib/web/foo.ml
printf '# Endpoint index\n' >contract/routes.md
git add -A
git commit -qm init

# An implementation change with no test change must warn.
printf 'let x = 2\n' >lib/web/foo.ml
output=$(SKIP_UI=1 sh scripts/review.sh)
case "$output" in
  *"implementation changed but no test changed"*) ;;
  *)
    echo 'expected the missing-test warning' >&2
    printf '%s\n' "$output" >&2
    exit 1
    ;;
esac

# A generated index that moved on its own must also warn.
printf '# Endpoint index\n\n| Method |\n' >contract/routes.md
output=$(SKIP_UI=1 sh scripts/review.sh)
case "$output" in
  *"contract/routes.md moved but no controller"*) ;;
  *)
    echo 'expected the golden-without-source warning' >&2
    printf '%s\n' "$output" >&2
    exit 1
    ;;
esac

# Adding a test clears the missing-test warning.
mkdir -p test
printf 'let () = ()\n' >test/foo_test.ml
git add test/foo_test.ml
output=$(SKIP_UI=1 sh scripts/review.sh)
case "$output" in
  *"implementation changed but no test changed"*)
    echo 'the missing-test warning should have cleared' >&2
    exit 1
    ;;
esac

echo 'Review checks passed.'
