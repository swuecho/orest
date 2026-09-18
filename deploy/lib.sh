# Shared helpers. Sourced by install.sh and bootstrap.sh; not executable.

set -euo pipefail

deploy_root() {
  CDPATH= cd -- "$(dirname -- "$1")" && pwd
}

# Load deploy.env and check that every setting the scripts rely on is present.
load_config() {
  root=$1
  if [ ! -f "$root/deploy.env" ]; then
    echo "deploy: $root/deploy.env not found; copy deploy.env.example to it and edit" >&2
    exit 1
  fi
  # shellcheck disable=SC1091
  set -a
  . "$root/deploy.env"
  set +a
  for name in DOMAIN TLS_EMAIL APP_USER APP_DIR APP_PORT DB_ROLE DB_NAME DB_HOST DB_PORT; do
    eval "value=\${$name:-}"
    if [ -z "$value" ]; then
      echo "deploy: $name is not set in $root/deploy.env" >&2
      exit 1
    fi
  done
  : "${CADDY_MANAGE_SITE:=1}"
}

# Substitute @NAME@ placeholders in a template. Values are host names, paths,
# and ports, so a plain sed pass is enough; no value may contain a newline.
render() {
  template=$1
  sed \
    -e "s#@DOMAIN@#${DOMAIN}#g" \
    -e "s#@TLS_EMAIL@#${TLS_EMAIL}#g" \
    -e "s#@APP_USER@#${APP_USER}#g" \
    -e "s#@APP_DIR@#${APP_DIR}#g" \
    -e "s#@APP_PORT@#${APP_PORT}#g" \
    "$template"
}

# The application's database password, read back from the environment file so
# that it is never passed on a command line or stored in a second place.
read_db_password() {
  password=$(sed -n "s#^DATABASE_URL=postgresql://[^:]*:\([^@]*\)@.*#\1#p" "$APP_DIR/orest.env")
  if [ -z "$password" ]; then
    echo "deploy: could not read the database password from $APP_DIR/orest.env" >&2
    exit 1
  fi
  printf '%s' "$password"
}
