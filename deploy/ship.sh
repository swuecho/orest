#!/usr/bin/env bash
# Download a bundle built by .github/workflows/release-binary.yml and install it
# on a host. Runs on a workstation with gh and ssh; the host needs nothing.
#
#   ./ship.sh user@host            # newest successful build
#   ./ship.sh user@host 1234567890 # a specific workflow run id
#
# The first deployment to a host also needs deploy/ copied there and
# bootstrap.sh run once; see README.md.

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
set -euo pipefail

target=${1:-}
run_id=${2:-}
if [ -z "$target" ]; then
  echo "usage: $0 user@host [run-id]" >&2
  exit 1
fi
if [ -z "$run_id" ]; then
  run_id=$(gh run list --workflow=release-binary.yml --status=success \
    --limit 1 --json databaseId --jq '.[0].databaseId')
  if [ -z "$run_id" ]; then
    echo "deploy: no successful release-binary run to download" >&2
    exit 1
  fi
  echo "using the newest successful run: $run_id"
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
gh run download "$run_id" -n orest-bundle -D "$work"

scp -q "$work/orest-bundle.tar.gz" "$target:/tmp/orest-bundle.tar.gz"
# shellcheck disable=SC2029  # the remote path is meant to expand remotely
ssh "$target" 'set -e
  ~/deploy/install.sh /tmp/orest-bundle.tar.gz
  rm -f /tmp/orest-bundle.tar.gz'

echo
echo "Installed on $target. To start serving the new build:"
echo "  ssh $target 'sudo systemctl restart orest'"
