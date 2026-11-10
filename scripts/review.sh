#!/bin/sh
# Print the semantic delta of the working tree and flag the review risks.
#
# The diff says what changed; this says what to check. It reports the change budget,
# warns when a behavior change has no test, when a generated index moved without its
# source (or the reverse), and when the contract changed without an intent note, and —
# when Node is available — whether the UI still typechecks against the new contract.
# It is informational: a warning does not fail the command. Set SKIP_UI=1 to skip the
# client regeneration and typecheck.
set -eu
cd "$(dirname "$0")/.."

DUNE="${DUNE:-opam exec -- dune}"
BUILD_DIR="${BUILD_DIR:-_build}"

tracked() { git diff --name-only HEAD; }
untracked() { git ls-files --others --exclude-standard; }
all_changed() { { tracked; untracked; } | sort -u; }
matching() { all_changed | grep -E "$1" || true; }
has() { all_changed | grep -qE "$1"; }
implementation() { matching '^(lib|orest-web)/.*\.ml$' | grep -vE '(^|/)test/' || true; }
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
  contract/routes.md contract/schemas.md contract/errors.md contract/baseline.json \
  docs/product/architecture-map.md docs/product/module-map.md; do
  if golden_moved "$golden"; then goldens="$goldens $golden"; fi
done
if [ -n "$goldens" ]; then echo "  generated artifacts moved:$goldens"; fi
echo

echo "## Review risks"
if [ -n "$(implementation)" ] && [ -z "$(test_changes)" ]; then
  warn "implementation changed but no test changed; what pins the behavior?"
fi
if golden_moved contract/routes.md &&
  ! has '(_controller\.ml$|^lib/app/app\.ml$)'; then
  warn "contract/routes.md moved but no controller or app wiring changed"
fi
if golden_moved contract/schemas.md && ! has '(_dto\.ml$|^lib/domain/)'; then
  warn "contract/schemas.md moved but no DTO or domain type changed"
fi
if golden_moved contract/errors.md &&
  ! has '^(orest-web/error_policy|orest-web/request_error|support/app_kernel/app_error)\.ml$'; then
  warn "contract/errors.md moved but no error mapping changed"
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
if has '(_controller\.ml$|^lib/web/)'; then
  checklist=1
  echo "  Endpoint: operation id, tag, and summary follow the conventions; the contract"
  echo "  classification above is intended and explained; the route diff is reviewed."
fi
if has '(_dto\.ml$|^lib/domain/)'; then
  checklist=1
  echo "  DTO: contract/schemas.md is reviewed; a new identifier kind also has a line in"
  echo "  ui/src/api/ids.ts."
fi
if has '^db/migrations/'; then
  checklist=1
  echo "  Migration: ordered, transactional, append-only; rollback is covered by"
  echo "  test/integration/migrations.sh."
fi
if has '^(scripts/|Makefile|\.github/)'; then
  checklist=1
  echo "  Tooling: AGENTS.md and the command help still describe what the tooling does."
fi
if [ "$checklist" = 0 ]; then echo "  none specific to these files"; fi
echo

echo "## Contract change"
contract_changed=0
if golden_moved contract/routes.md || golden_moved contract/schemas.md ||
  golden_moved contract/errors.md || golden_moved contract/baseline.json; then
  contract_changed=1
fi
if git cat-file -e HEAD:contract/baseline.json 2>/dev/null; then
  tmp="$(mktemp -d)"
  git show HEAD:contract/baseline.json >"$tmp/baseline.json"
  # The contract command prints every change and exits non-zero on a breaking one. A
  # breaking change is exactly what the reviewer must see, so the exit status is
  # expected here.
  $DUNE exec --build-dir "$BUILD_DIR" ./scripts/api_tool.exe \
    -- contract --baseline "$tmp/baseline.json" || true
  rm -rf "$tmp"
else
  echo "  (no contract/baseline.json at HEAD)"
fi
echo

echo "## Generated index changes"
git --no-pager diff HEAD -- contract/routes.md contract/schemas.md contract/errors.md \
  docs/product/architecture-map.md docs/product/module-map.md || true
echo

echo "## UI impact"
if [ "${SKIP_UI:-0}" = "1" ]; then
  echo "  (skipped: SKIP_UI=1)"
elif command -v node >/dev/null 2>&1 && [ -d client/node_modules ] && [ -d ui/node_modules ]; then
  echo "  regenerating the client from the current contract..."
  if make --no-print-directory CLIENT_BUILD_DIR="${CLIENT_BUILD_DIR:-_build_client}" client >/dev/null 2>&1; then
    if ui_output="$(cd ui && npx tsc --noEmit 2>&1)"; then
      echo "  the UI typechecks against the new contract"
    else
      warn "the UI does not typecheck against the new contract; the call sites must change"
      printf '%s\n' "$ui_output" | sed 's/^/    /' | head -20
    fi
  else
    echo "  (the client could not be regenerated; run 'make client' to see why)"
  fi
else
  echo "  (skipped: node, client/node_modules, or ui/node_modules is absent)"
fi

if [ "$contract_changed" = 1 ]; then
  echo
  echo "note: the contract surface changed. State in the pull request whether it is"
  echo "breaking or compatible (the classification is above) and why it is intended."
fi
