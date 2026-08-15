#!/usr/bin/env bash
# Stream Vault's audit log. Every secret access is recorded: identity, action,
# path, timestamp. Values are HMAC'd — the audit trail itself never leaks the
# secret. Contrast with hardcoded, where the DB only ever sees "app_static".
set -euo pipefail
CONTAINER="${VAULT_CONTAINER:-sm-vault}"

echo "Streaming Vault audit log (Ctrl-C to stop)..."
echo "-------------------------------------------------------------"
if command -v jq >/dev/null 2>&1; then
  podman logs -f "$CONTAINER" 2>&1 | jq -R -r '
    fromjson? | select(.type=="response") |
    "\(.time[11:19])  identity=\(.auth.display_name // "-")  \(.request.operation | ascii_upcase) \(.request.path)"'
else
  echo "(install jq for readable output — showing raw JSON audit lines)"
  podman logs -f "$CONTAINER" 2>&1 | grep '"type":"response"'
fi
