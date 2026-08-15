#!/usr/bin/env bash
# Live view of Postgres LOGIN roles. In dynamic mode you'll see unique
# v-approle-* users appear when the app asks for a credential, each with its
# own expiry — and vanish when the lease expires or you run `make revoke`.
set -euo pipefail
CONTAINER="${PG_CONTAINER:-sm-postgres}"

trap 'echo; echo "(stopped)"; exit 0' INT
while true; do
  clear
  echo "Postgres login roles @ $(date '+%H:%M:%S')      (Ctrl-C to stop)"
  echo "------------------------------------------------------------------"
  printf "%-42s %s\n" "ROLE" "VALID UNTIL"
  podman exec "$CONTAINER" psql -U postgres -d demoapp -tA -F'|' -c \
    "SELECT rolname, COALESCE(to_char(rolvaliduntil,'HH24:MI:SS'),'(no expiry)')
       FROM pg_roles WHERE rolcanlogin
      ORDER BY (rolname LIKE 'v-%') DESC, rolname;" 2>/dev/null \
    | awk -F'|' '{ printf "%-42s %s\n", $1, $2 }' \
    || echo "(postgres not ready)"
  sleep 1
done
