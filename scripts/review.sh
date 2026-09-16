#!/bin/sh
# Print the semantic delta of the working tree, so a reviewer reads the change rather
# than the whole repository. The contract change is shown against the committed
# baseline at HEAD (so it survives the baseline being regenerated); route, architecture,
# and module-map changes are the diff of the committed goldens.
set -eu
cd "$(dirname "$0")/.."

DUNE="${DUNE:-opam exec -- dune}"
BUILD_DIR="${BUILD_DIR:-_build}"

echo "## Changed files"
git --no-pager diff --stat HEAD || true
echo

echo "## Contract change"
if git cat-file -e HEAD:contract/baseline.json 2>/dev/null; then
  tmp="$(mktemp -d)"
  git show HEAD:contract/baseline.json > "$tmp/baseline.json"
  # check_contract prints every change and exits non-zero on a breaking one. A breaking
  # change is exactly what the reviewer must see, so the exit status is expected here.
  $DUNE exec --build-dir "$BUILD_DIR" ./scripts/check_contract.exe \
    -- --baseline "$tmp/baseline.json" || true
  rm -rf "$tmp"
else
  echo "(no contract/baseline.json at HEAD)"
fi
echo

echo "## Route index change"
git --no-pager diff HEAD -- contract/routes.md || true
echo

echo "## Architecture and module map change"
git --no-pager diff HEAD -- docs/product/architecture-map.md docs/product/module-map.md || true
