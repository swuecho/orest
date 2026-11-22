#!/bin/sh
# The trace reconstructs the chain from source conventions: the handler passed to
# Endpoint.defer after the operation's spec. These two operations pin a registry
# handler and an account handler.
set -eu
trace=$1

"$trace" trace --check >/dev/null

registry=$("$trace" trace getProjectRegistryEntry)
case "$registry" in
  *"Entry_service.get"*) ;;
  *)
    echo 'expected Entry_service.get in the registry trace' >&2
    printf '%s\n' "$registry" >&2
    exit 1
    ;;
esac
case "$registry" in
  *get_registry_entry*) ;;
  *)
    echo 'expected the get_registry_entry query in the registry trace' >&2
    exit 1
    ;;
esac

account=$("$trace" trace loginUser)
case "$account" in
  *"Account_service.login"*) ;;
  *)
    echo 'expected Account_service.login in the account trace' >&2
    printf '%s\n' "$account" >&2
    exit 1
    ;;
esac

echo 'Trace checks passed.'
