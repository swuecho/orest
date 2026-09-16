#!/bin/sh
# The trace reconstructs the chain from source conventions; these two operations pin the
# two shapes it handles: a controller built through Endpoint.Controller.Make (registry)
# and one built through Endpoint.Json directly (account).
set -eu
trace=$1

"$trace" --check >/dev/null

registry=$("$trace" getProjectRegistryEntry)
case "$registry" in
  *"Entry_service.get"*) ;;
  *)
    echo 'expected Entry_service.get in the registry trace' >&2
    printf '%s\n' "$registry" >&2
    exit 1
    ;;
esac
case "$registry" in
  *GetRegistryEntry*) ;;
  *)
    echo 'expected the GetRegistryEntry query in the registry trace' >&2
    exit 1
    ;;
esac

account=$("$trace" loginUser)
case "$account" in
  *"Account_service.login"*) ;;
  *)
    echo 'expected Account_service.login in the account trace' >&2
    printf '%s\n' "$account" >&2
    exit 1
    ;;
esac

echo 'Trace checks passed.'
