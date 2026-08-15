#!/usr/bin/env bash
# The hardcoded-secret 'aha': the production DB password is sitting in the repo
# in plain text — in the app, in the image, in the compose file — and if the
# repo is committed, in git history forever, even after you "remove" it.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== grep the working tree for the DB password =="
grep -rniI --exclude-dir=.git -e 'Sup3rSecretProdDB' -e 'password' \
  app podman-compose.yml db 2>/dev/null || true

echo
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "== and git remembers it (commits that touched the password) =="
  if ! git log --oneline -S 'Sup3rSecretProdDB' -- . 2>/dev/null | head -n 5; then
    echo "(commit this repo, then re-run, to demonstrate the git-history angle)"
  fi
else
  echo "(not a git repo yet — 'git init && git add -A && git commit' to show history)"
fi
