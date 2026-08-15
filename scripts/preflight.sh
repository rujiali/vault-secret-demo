#!/usr/bin/env bash
# Fail fast with a friendly message if the Vault Enterprise license is missing,
# instead of letting the vault container crash-loop on "no license found".
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -f .env ]; then
  echo "ERROR: no .env file. Copy .env.example to .env and add your VAULT_LICENSE." >&2
  exit 1
fi

# shellcheck disable=SC1091
. ./.env

if [ -z "${VAULT_LICENSE:-}" ]; then
  echo "ERROR: VAULT_LICENSE is empty in .env." >&2
  echo "       Paste your Vault Enterprise license (one long line) and retry." >&2
  echo "       No license handy? See README 'Community fallback' to run license-free." >&2
  exit 1
fi

echo "preflight OK — Vault Enterprise license present (${#VAULT_LICENSE} chars)"
