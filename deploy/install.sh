#!/usr/bin/env bash
# Unpack a release bundle into APP_DIR. Runs as the application account and
# needs no privileges; run bootstrap.sh once, afterwards, for the parts that do.
#
#   ./install.sh path/to/orest-bundle.tar.gz
#
# Safe to re-run: it replaces the binaries, migrations, and UI, and
# leaves orest.env alone once it exists.

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$ROOT/lib.sh"
load_config "$ROOT"

bundle=${1:-}
if [ -z "$bundle" ] || [ ! -f "$bundle" ]; then
  echo "usage: $0 path/to/orest-bundle.tar.gz" >&2
  exit 1
fi

mkdir -p "$APP_DIR"
# Remove any bundled shared libraries left behind by an earlier dynamic release.
rm -rf "$APP_DIR/lib"
tar -xzf "$bundle" -C "$APP_DIR"
chmod +x "$APP_DIR/bin/orest" "$APP_DIR/bin/qb-migrate" "$APP_DIR/bin/adopt-migra-database"

# Caddy serves the UI directly and reaches it as a member of the application
# account's group, so the tree has to be group-readable and group-traversable.
chmod -R g+rX "$APP_DIR/ui"
chmod g+rx "$APP_DIR"

if [ ! -f "$APP_DIR/orest.env" ]; then
  if ! command -v openssl >/dev/null 2>&1; then
    echo "deploy: openssl is required to generate the initial secrets" >&2
    exit 1
  fi
  db_password=$(openssl rand -hex 24)
  jwt_secret=$(openssl rand -hex 32)
  # Written before the database exists; bootstrap.sh reads the password back
  # from here, so the secret lives in exactly one place.
  umask 077
  cat > "$APP_DIR/orest.env" <<ENV
DATABASE_URL=postgresql://${DB_ROLE}:${db_password}@${DB_HOST}:${DB_PORT}/${DB_NAME}
PUBLIC_API_URL=https://${DOMAIN}
JWT_SECRET=${jwt_secret}
PORT=${APP_PORT}
TRUSTED_PROXIES=127.0.0.1
REQUEST_TIMEOUT_SECONDS=30
DATABASE_STATEMENT_TIMEOUT_MS=15000
OTEL_SERVICE_NAME=orest
ENV
  echo "generated $APP_DIR/orest.env with fresh secrets"
else
  echo "kept the existing $APP_DIR/orest.env"
fi
chmod 600 "$APP_DIR/orest.env"

echo "OK: bundle installed in $APP_DIR"
if systemctl is-active --quiet orest 2>/dev/null; then
  echo "next: sudo systemctl restart orest"
else
  echo "next: sudo $ROOT/bootstrap.sh"
fi
