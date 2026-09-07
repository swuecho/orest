# Shared defaults for local development. Explicit environment values always win.
# This file is sourced by dev.sh and doctor.sh; it does not load or evaluate .env.
DEV_MANAGED_DB=0
if [ "${DATABASE_URL+x}" != x ]; then
  DATABASE_URL=postgresql://todo:todo@localhost:5439/todobackend
  DEV_MANAGED_DB=1
fi
export DATABASE_URL
export PORT="${PORT-8080}"
export INTERFACE="${INTERFACE-127.0.0.1}"
export PUBLIC_TODOS_URL="${PUBLIC_TODOS_URL-http://localhost:$PORT/todos}"
