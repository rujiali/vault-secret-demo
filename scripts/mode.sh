#!/usr/bin/env bash
# Flip the running app to a different secret strategy (recreates only the app).
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:?usage: mode.sh <hardcoded|kv|dynamic>}"
case "$MODE" in
  hardcoded|kv|dynamic) ;;
  *) echo "invalid mode: $MODE (want hardcoded|kv|dynamic)"; exit 1 ;;
esac

SECRET_MODE="$MODE" podman-compose up -d --no-deps --force-recreate app >/dev/null
echo ">>> App now running in mode: $MODE"
echo ">>> Open http://localhost:8080  (hard-refresh to see the change)"
