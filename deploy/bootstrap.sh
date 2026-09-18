#!/usr/bin/env bash
# One-time privileged setup: the database role and database, the systemd unit,
# and the Caddy site. Run it once per host, after install.sh has placed the
# bundle and generated orest.env.
#
#   sudo ./bootstrap.sh
#
# Re-running is safe: the database and role are created only when missing, and
# the Caddy configuration is validated before it is adopted.

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$ROOT/lib.sh"
load_config "$ROOT"

if [ "$(id -u)" -ne 0 ]; then
  echo "deploy: run this with sudo" >&2
  exit 1
fi
if [ ! -f "$APP_DIR/orest.env" ]; then
  echo "deploy: $APP_DIR/orest.env not found; run install.sh first" >&2
  exit 1
fi

# --- database -------------------------------------------------------------
db_password=$(read_db_password)
sudo -u postgres psql -v ON_ERROR_STOP=1 -q <<SQL
DO \$do\$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${DB_ROLE}') THEN
    ALTER ROLE ${DB_ROLE} LOGIN PASSWORD '${db_password}';
  ELSE
    CREATE ROLE ${DB_ROLE} LOGIN PASSWORD '${db_password}';
  END IF;
END
\$do\$;
SQL
if sudo -u postgres psql -tAc "SELECT 1 FROM pg_database WHERE datname = '${DB_NAME}'" | grep -q 1; then
  echo "database ${DB_NAME} already exists; left as is"
else
  sudo -u postgres createdb -O "${DB_ROLE}" "${DB_NAME}"
  echo "created database ${DB_NAME}"
fi

# --- service --------------------------------------------------------------
render "$ROOT/templates/orest.service.in" > /etc/systemd/system/orest.service
chmod 644 /etc/systemd/system/orest.service
systemctl daemon-reload
systemctl enable --now orest
systemctl restart orest
systemctl --no-pager --full status orest | head -15

# --- caddy ----------------------------------------------------------------
if [ "$CADDY_MANAGE_SITE" != "1" ]; then
  echo
  echo "CADDY_MANAGE_SITE=0: no Caddy configuration written."
  echo "Add the handle blocks from $ROOT/templates/caddy-site.in to the"
  echo "existing $DOMAIN site block by hand, then: systemctl restart caddy"
  exit 0
fi

# Caddy reads the UI out of the application account's home, so it needs that
# group. Supplementary groups are applied when a process starts, so Caddy is
# restarted rather than reloaded below; a reload would keep its old group set
# and still be unable to traverse the directory.
usermod -aG "$APP_USER" caddy

mkdir -p /etc/caddy/sites
render "$ROOT/templates/caddy-site.in" > "/etc/caddy/sites/${DOMAIN}.caddy"
chmod 644 "/etc/caddy/sites/${DOMAIN}.caddy"

backup="/etc/caddy/Caddyfile.bak-$(date +%Y%m%d%H%M%S)"
cp /etc/caddy/Caddyfile "$backup"
if ! grep -q '^import sites/\*\.caddy$' /etc/caddy/Caddyfile; then
  printf '\nimport sites/*.caddy\n' >> /etc/caddy/Caddyfile
fi

# Validate before adopting: a host that already defines this domain elsewhere
# would otherwise lose its existing sites on reload.
if ! caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile; then
  cp "$backup" /etc/caddy/Caddyfile
  rm -f "/etc/caddy/sites/${DOMAIN}.caddy"
  echo >&2
  echo "deploy: the Caddy configuration did not validate and was rolled back." >&2
  echo "If $DOMAIN is already served for another service, set" >&2
  echo "CADDY_MANAGE_SITE=0 and merge the handle blocks by hand." >&2
  exit 1
fi
systemctl restart caddy

echo "OK: https://${DOMAIN}/ should now serve the UI, and /health/ready the API"
