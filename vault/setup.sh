#!/bin/sh
# Configures Vault for the demo. Idempotent — safe to re-run.
set -e

echo "[setup] waiting for Vault..."
until vault status >/dev/null 2>&1; do sleep 1; done
echo "[setup] Vault is up."

# --- Audit device ----------------------------------------------------------
# Log every request/response to stdout so `podman logs sm-vault` (and
# `make audit`) can show who accessed which secret, when. Secret VALUES are
# HMAC'd in the log — even the audit trail doesn't leak the password.
vault audit enable file file_path=stdout 2>/dev/null \
  || echo "[setup] audit device already enabled"

# --- KV v2 static secret ---------------------------------------------------
# Dev mode mounts KV v2 at secret/. We store the SAME static credential that
# is otherwise hardcoded. This is Vault "rung 2": managed, but still static.
vault kv put secret/database/app \
  username="app_static" \
  password="Sup3rSecretProdDB!" >/dev/null
echo "[setup] wrote KV  secret/database/app"

# --- Policies --------------------------------------------------------------
vault policy write kv-read      /vault/config/policies/kv-read.hcl      >/dev/null
vault policy write dynamic-read /vault/config/policies/dynamic-read.hcl >/dev/null
echo "[setup] wrote policies kv-read, dynamic-read"

# --- Database secrets engine (Vault "rung 3": dynamic) ---------------------
vault secrets enable database 2>/dev/null || echo "[setup] database engine already enabled"

echo "[setup] configuring DB connection (retries until Postgres is ready)..."
until vault write database/config/demoapp \
    plugin_name=postgresql-database-plugin \
    allowed_roles="app-role" \
    connection_url="postgresql://{{username}}:{{password}}@postgres:5432/demoapp?sslmode=disable" \
    username="vault_admin" \
    password="vaultadminpass" >/dev/null 2>&1; do
  echo "[setup]   ...Postgres not ready, retrying"
  sleep 2
done
echo "[setup] DB connection configured."

# Short TTL so the "watch it expire" moment happens fast during the demo.
vault write database/roles/app-role \
  db_name=demoapp \
  creation_statements="CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}'; GRANT SELECT ON ALL TABLES IN SCHEMA public TO \"{{name}}\";" \
  revocation_statements="REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM \"{{name}}\"; DROP ROLE IF EXISTS \"{{name}}\";" \
  default_ttl="2m" \
  max_ttl="10m" >/dev/null
echo "[setup] wrote dynamic role database/roles/app-role (default_ttl=2m, max_ttl=10m)"

# --- AppRole: the app's identity (NOT a root token) ------------------------
# This is how the app authenticates to Vault. It is "secret zero" — see the
# README. role_id + secret_id are handed to the app via a shared volume.
vault auth enable approle 2>/dev/null || echo "[setup] approle already enabled"
vault write auth/approle/role/demo-app \
  token_policies="kv-read,dynamic-read" \
  token_ttl=20m token_max_ttl=1h secret_id_ttl=24h >/dev/null

ROLE_ID="$(vault read -field=role_id auth/approle/role/demo-app/role-id)"
SECRET_ID="$(vault write -f -field=secret_id auth/approle/role/demo-app/secret-id)"

mkdir -p /creds
printf '%s' "$ROLE_ID"   > /creds/role_id
printf '%s' "$SECRET_ID" > /creds/secret_id
echo "[setup] wrote AppRole role_id/secret_id to shared volume /creds"

echo "[setup] DONE."
