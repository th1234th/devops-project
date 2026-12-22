#!/usr/bin/env bash
# Replace the Argo CD bootstrap admin password with a random one, store it in a
# private file (never printed) and delete argocd-initial-admin-secret.
#
# Usage: scripts/argocd-rotate-admin-password.sh
# Requires: kubectl, python3 with the bcrypt module.
set -euo pipefail

CONTEXT="${KUBE_CONTEXT:-devops-lab}"
NAMESPACE="${ARGOCD_NAMESPACE:-argocd}"
PASSWORD_FILE="${ARGOCD_PASSWORD_FILE:-${HOME}/.config/devops-lab/argocd-admin-password}"
kc=(kubectl --context "$CONTEXT" -n "$NAMESPACE")

python3 -c 'import bcrypt' 2>/dev/null || { echo "python3 bcrypt module is required" >&2; exit 1; }

umask 077
mkdir -p "$(dirname "$PASSWORD_FILE")"
tmp="$(mktemp "${PASSWORD_FILE}.XXXXXX")"
trap 'rm -f "$tmp"' EXIT

# Password goes to the file only; the hash is read from the file (not argv).
python3 -c 'import secrets; print(secrets.token_urlsafe(24), end="")' > "$tmp"
hash="$(python3 -c 'import bcrypt, sys; print(bcrypt.hashpw(open(sys.argv[1], "rb").read(), bcrypt.gensalt(10)).decode())' "$tmp")"
mtime="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

"${kc[@]}" patch secret argocd-secret --type merge \
  -p "{\"stringData\": {\"admin.password\": \"${hash}\", \"admin.passwordMtime\": \"${mtime}\"}}" >/dev/null
mv "$tmp" "$PASSWORD_FILE"
trap - EXIT

"${kc[@]}" delete secret argocd-initial-admin-secret --ignore-not-found >/dev/null

echo "Argo CD admin password rotated; stored in ${PASSWORD_FILE} (mode 600)."
echo "Existing sessions are invalidated. Read it with: cat ${PASSWORD_FILE}"
