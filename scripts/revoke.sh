#!/usr/bin/env bash
# Revoke every live dynamic DB lease. Vault runs the revocation SQL, so the
# v-approle-* Postgres users are DROPPED immediately (watch them vanish in
# `make watch`). The app just mints a fresh one on its next request — this is
# the "breach response with zero downtime and zero code change" moment.
set -euo pipefail
CONTAINER="${VAULT_CONTAINER:-sm-vault}"

podman exec -e VAULT_ADDR=http://127.0.0.1:8200 -e VAULT_TOKEN=root "$CONTAINER" \
  vault lease revoke -prefix database/creds/app-role
echo ">>> Revoked all leases under database/creds/app-role"
echo ">>> Refresh the app — it self-heals with a brand-new short-lived user."
