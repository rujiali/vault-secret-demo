#!/usr/bin/env bash
# "A credential leaks. What happens next?"
#
# Plays an attacker who exfiltrated a database credential and uses it DIRECTLY
# against Postgres (bypassing the app entirely — the real threat model), then
# uses the SAME stolen credential again a moment later:
#
#   STATIC  (hardcoded / Vault-KV) : app_static  -> works now  AND  works later
#   DYNAMIC (Vault-minted)         : v-approle-* -> works now  BUT  dead moments
#                                    later (TTL expiry, or one revoke command)
#
# The "attacker" connects from a throwaway container over the demo network, so
# Postgres enforces real password auth (scram) — this genuinely tests the
# stolen credential, it doesn't just check whether a role exists.
set -uo pipefail

STATIC_USER="app_static"
STATIC_PW="Sup3rSecretProdDB!"        # the hardcoded/KV credential (same one)
PGIMG="docker.io/library/postgres:16"

command -v jq >/dev/null 2>&1 || { echo "this demo needs jq (brew install jq)"; exit 1; }

# Demo network (podman-compose names it <project>_default).
NET="${DEMO_NET:-$(podman network ls --format '{{.Name}}' | grep -i 'secret-management-demo' | head -1)}"
NET="${NET:-secret-management-demo_default}"

vault() { podman exec -e VAULT_ADDR=http://127.0.0.1:8200 -e VAULT_TOKEN=root sm-vault vault "$@"; }

# Attacker uses a stolen credential directly against the DB.
try_cred() {  # $1=user  $2=password
  out=$(podman run --rm --network "$NET" -e PGPASSWORD="$2" "$PGIMG" \
          psql -h sm-postgres -U "$1" -d demoapp -tAc \
          "SELECT current_user || ' read ' || count(*) || ' customer rows' FROM customers" 2>&1)
  if printf '%s' "$out" | grep -q 'customer rows'; then
    echo "   WORKS  -> $(printf '%s' "$out" | tr -s ' \n' ' ' | sed 's/^ *//')"
  else
    reason=$(printf '%s' "$out" | grep -ioE 'password authentication failed[^"]*|role "[^"]*" does not exist|[Ff][Aa][Tt][Aa][Ll]:.*' | head -1)
    echo "   DEAD   -> ${reason:-connection refused / credential rejected}"
  fi
}

echo "##############################################################"
echo "#   A credential leaks. Same stolen credential, used twice.  #"
echo "##############################################################"

echo
echo "=== 1) STATIC credential  (what hardcoded AND Vault-KV both hand out) ==="
echo "Attacker exfiltrates:  ${STATIC_USER} / ${STATIC_PW}"
echo " [now]    first use:"
try_cred "$STATIC_USER" "$STATIC_PW"
echo " [later]  ...time passes, nothing rotates... same credential again:"
try_cred "$STATIC_USER" "$STATIC_PW"
echo " >>> A leaked static credential stays valid until a human NOTICES and rotates."
echo "     In practice: indefinitely."

echo
echo "=== 2) DYNAMIC credential  (what Vault mints per request) ==="
creds=$(vault read -format=json database/creds/app-role 2>/dev/null)
DUSER=$(printf '%s' "$creds" | jq -r '.data.username')
DPASS=$(printf '%s' "$creds" | jq -r '.data.password')
DLEASE=$(printf '%s' "$creds" | jq -r '.lease_id')
echo "Attacker exfiltrates a freshly-issued dynamic credential:"
echo "  leaked user: ${DUSER}"
echo " [now]    first use (inside its short TTL):"
try_cred "$DUSER" "$DPASS"
echo
echo " --- incident response: revoke the lease (or just wait out the 2m TTL) ---"
vault lease revoke "$DLEASE" >/dev/null 2>&1 && echo "   revoked lease: ${DLEASE}"
sleep 2
echo " [later]  SAME stolen credential, moments later:"
try_cred "$DUSER" "$DPASS"
echo " >>> The exfiltrated dynamic credential is already worthless. Vault dropped"
echo "     the user. Blast radius = minutes, not forever."

echo
echo "----------------------------------------------------------------"
echo "  STATIC   :  now WORKS   |  later WORKS   -> leak = lasting compromise"
echo "  DYNAMIC  :  now WORKS   |  later DEAD    -> leak = expired before use"
echo "----------------------------------------------------------------"
