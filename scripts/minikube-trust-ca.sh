#!/usr/bin/env bash
# Make the Minikube node trust extra CA certificates (e.g. a corporate
# TLS-inspection proxy such as Netskope) so containerd can pull images.
#
# Usage: scripts/minikube-trust-ca.sh [CERT_FILE ...]
# Defaults to the Netskope CA chain installed on the host.
set -euo pipefail

PROFILE="${MINIKUBE_PROFILE:-devops-lab}"

if [ "$#" -eq 0 ]; then
  set -- /usr/local/share/ca-certificates/NetskopeCA.crt \
         /usr/local/share/ca-certificates/NetskopeIntermediateAmadeus.crt
fi

mkdir -p "${HOME}/.minikube/certs"

for cert in "$@"; do
  [ -r "$cert" ] || { echo "Cannot read $cert" >&2; exit 1; }
  name="$(basename "${cert%.*}")"
  # Re-applied by minikube on every `minikube start --embed-certs`.
  cp "$cert" "${HOME}/.minikube/certs/${name}.pem"
  # Install into the running node right away.
  minikube -p "$PROFILE" cp "$cert" "/usr/local/share/ca-certificates/${name}.crt"
done

minikube -p "$PROFILE" ssh -- "sudo update-ca-certificates >/dev/null && sudo systemctl restart containerd"
echo "CA certificates trusted by minikube profile '${PROFILE}'."
