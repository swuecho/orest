#!/bin/sh
# Print the semantic delta of the working tree and flag the review risks.
set -eu
cd "$(dirname "$0")/.."

tracked() { git diff --name-only HEAD; }
untracked() { git ls-files --others --exclude-standard; }
all_changed() { { tracked; untracked; } | sort -u; }
matching() { all_changed | grep -E "$1" || true; }
has() { all_changed | grep -qE "$1"; }
implementation() { matching '^(orest-web|support|starter)/.*\.ml$' | grep -vE '(^|/)test/' || true; }
test_changes() { matching '(^|/)test/.*\.(ml|sh)$' || true; }
golden_moved() { git diff --name-only HEAD -- "$1" | grep -q .; }

warnings=0
warn() {
  warnings=$((warnings + 1))
  echo "  ! $1"
}

echo "## Change budget"
echo "  $(all_changed | wc -l | tr -d ' ') file(s) changed. $(git diff --shortstat HEAD | sed 's/^ *//')"
goldens=""
for golden in \
  docs/product/architecture-map.md docs/product/module-map.md; do
  if golden_moved "$golden"; then goldens="$goldens $golden"; fi
done
if [ -n "$goldens" ]; then echo "  generated artifacts moved:$goldens"; fi
echo

echo "## Review risks"
if [ -n "$(implementation)" ] && [ -z "$(test_changes)" ]; then
  warn "implementation changed but no test changed; what pins the behavior?"
fi
if golden_moved docs/product/architecture-map.md && ! has '(^|/)dune$|\.opam$'; then
  warn "the architecture map moved but no dune or opam file changed"
fi
if golden_moved docs/product/module-map.md && ! has '\.mli$'; then
  warn "the module map moved but no interface changed"
fi
if [ "$warnings" = 0 ]; then echo "  none"; fi
echo

echo "## Checklist"
checklist=0
if has '^(scripts/|Makefile|\.github/)'; then
  checklist=1
  echo "  Tooling: AGENTS.md and the command help still describe what the tooling does."
fi
if [ "$checklist" = 0 ]; then echo "  none specific to these files"; fi
echo

echo "## Generated index changes"
git --no-pager diff HEAD -- docs/product/architecture-map.md docs/product/module-map.md || true
echo
