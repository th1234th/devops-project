#!/usr/bin/env bash
# Generate the Grafana admin credentials and commit-safe SealedSecret for them.
# The plaintext password is only stored in a private local file.
#
# Usage: scripts/seal-grafana-admin.sh
# Requires: kubectl, kubeseal and the sealed-secrets controller in kube-system.
# SealedSecrets can only be decrypted by the cluster that sealed them: re-run
# this script (and commit the result) after recreating the cluster.
set -euo pipefail

CONTEXT="${KUBE_CONTEXT:-devops-lab}"
NAMESPACE="${MONITORING_NAMESPACE:-monitoring}"
PASSWORD_FILE="${GRAFANA_PASSWORD_FILE:-${HOME}/.config/devops-lab/grafana-admin-password}"
OUTPUT="$(cd "$(dirname "$0")/.." && pwd)/platform/monitoring/manifests/grafana-admin-sealedsecret.yaml"

command -v kubeseal >/dev/null || { echo "kubeseal not found (run: make tools)" >&2; exit 1; }

umask 077
mkdir -p "$(dirname "$PASSWORD_FILE")"
if [ ! -s "$PASSWORD_FILE" ]; then
  python3 -c 'import secrets; print(secrets.token_urlsafe(24), end="")' > "$PASSWORD_FILE"
fi

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT
printf 'admin' > "$workdir/admin-user"
cp "$PASSWORD_FILE" "$workdir/admin-password"

kubectl create secret generic grafana-admin -n "$NAMESPACE" --dry-run=client -o yaml \
    --from-file="$workdir/admin-user" --from-file="$workdir/admin-password" \
  | kubeseal --context "$CONTEXT" --controller-namespace kube-system \
      --controller-name sealed-secrets-controller --format yaml \
  > "$OUTPUT"
chmod 644 "$OUTPUT"

echo "Wrote ${OUTPUT#"$PWD"/}; Grafana password stored in ${PASSWORD_FILE} (mode 600)."
