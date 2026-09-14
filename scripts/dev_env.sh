# Shared defaults for local development. Explicit environment values always win.
# This file is sourced by dev.sh and doctor.sh; it does not load or evaluate .env.
DEV_MANAGED_DB=0
if [ "${DATABASE_URL+x}" != x ]; then
  DATABASE_URL=postgresql://orest:orest@localhost:5439/orest
  DEV_MANAGED_DB=1
fi
export DATABASE_URL
export PORT="${PORT-8080}"
export INTERFACE="${INTERFACE-127.0.0.1}"
