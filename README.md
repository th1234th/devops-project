# DevOps Kubernetes Lab

Local GitOps platform on Minikube: an nginx web app packaged with Docker and
Helm, namespaces managed by Terraform, deployed to **dev** and **prod** by
Argo CD (app-of-apps), built, scanned, signed and released by GitHub Actions,
with Prometheus/Grafana monitoring and Sealed Secrets.

## Architecture

```text
 PR ──► CI: hadolint · helm lint · kubeconform · terraform validate ·
 │          Trivy (IaC config → code scanning, image CVEs)
 ▼ merge (branch ruleset: PR + green CI required)
 main ──► Release (app/** changes):
 │          build ─► Trivy ─► push ghcr.io/th1234th/devops-web:sha-<commit>
 │          (+ SBOM + SLSA provenance) ─► cosign sign (keyless)
 │          └─► commit tag to helm/myapp/values-dev.yaml
 │        Promote to production (manual, "production" environment approval):
 │          cosign verify ─► commit tag to helm/myapp/values-prod.yaml
 ▼
 Minikube (profile/context: devops-lab)
 ├─ argocd          Argo CD ── root app (argocd/root.yaml) ──► argocd/apps/
 │                    ├─ AppProjects apps, platform-addons        (wave -2)
 │                    ├─ sealed-secrets  → kube-system            (wave -1)
 │                    ├─ monitoring      → monitoring             (wave  0)
 │                    └─ ApplicationSet myapp → myapp-dev, myapp-prod (wave 1)
 ├─ platform-dev    myapp (1 replica)         http://dev.myapp.local
 ├─ platform-prod   myapp (HPA 2-5, PDB)      http://myapp.local
 │                  each: Deployment (nginx + metrics exporter) · Service ·
 │                  Ingress · NetworkPolicy · ServiceMonitor · platform-config
 ├─ monitoring      kube-prometheus-stack (Prometheus, Grafana, exporters)
 └─ kube-system     sealed-secrets-controller · Terraform state Secret
```

| Path | Purpose |
|------|---------|
| [`app/`](app) | Static site served by a hardened, non-root nginx image (port 8080, `/healthz`, `stub_status` on 127.0.0.1:8081) |
| [`helm/myapp/`](helm/myapp) | Helm chart; `values-dev.yaml` / `values-prod.yaml` hold the per-environment image tag and settings |
| [`argocd/root.yaml`](argocd/root.yaml) | App-of-apps; the only Argo CD manifest applied by hand |
| [`argocd/apps/`](argocd/apps) | Projects, add-ons and the `myapp` ApplicationSet (managed from Git) |
| [`argocd/install/`](argocd/install) | Pinned Argo CD release + local patches |
| [`platform/monitoring/`](platform/monitoring) | kube-prometheus-stack values, Grafana dashboard, sealed Grafana credentials |
| [`terraform/kubernetes/`](terraform/kubernetes) | Namespaces (Pod Security labels) and per-env ConfigMaps; state in a cluster Secret |
| [`.github/`](.github) | Workflows `ci`, `release`, `promote`, and Dependabot config |
| [`scripts/`](scripts) | Corporate CA for Minikube, Argo CD password rotation, Grafana secret sealing |

## Prerequisites

Docker, Minikube, kubectl, Helm 3, Terraform >= 1.5, `make` and python3 with
`bcrypt`. `make tools` installs `kubeseal` and `cosign` into `~/.local/bin`.

## Setup

```bash
# 1. Cluster (4 GiB is enough; the monitoring stack is trimmed for it)
minikube start -p devops-lab --driver=docker --embed-certs --memory 4g

# 2. Everything else
make tools
make bootstrap
```

`make bootstrap` runs these targets, which can also be run one by one:

| Target | What it does |
|--------|--------------|
| `make trust-ca` | Installs the corporate CA in the Minikube node (see [Troubleshooting](#troubleshooting)) |
| `make addons` | Enables the Minikube `ingress` and `metrics-server` addons |
| `make terraform` | Creates `argocd`, `monitoring`, `platform-dev`, `platform-prod` (state: Secret `tfstate-default-devops-lab` in `kube-system`) |
| `make argocd` | Installs the pinned Argo CD release (`kubectl apply -k argocd/install`) |
| `make root` | Applies the app-of-apps; Argo CD installs everything else from Git |
| `make argocd-password` | Replaces the initial Argo CD admin password (see [Access](#access)) |

On a **new cluster**, the committed Grafana SealedSecret cannot be decrypted
(the sealing key is per cluster): run `make seal-grafana`, commit
`platform/monitoring/manifests/grafana-admin-sealedsecret.yaml` through a PR.

Run `make help` for all targets.

## Access

Add the ingress hosts to `/etc/hosts` for a browser:
`echo "$(minikube -p devops-lab ip) myapp.local dev.myapp.local" | sudo tee -a /etc/hosts`

| What | How |
|------|-----|
| App (prod) | `make test ENV=prod` or <http://myapp.local> |
| App (dev) | `make test` or <http://dev.myapp.local> |
| Argo CD | `kubectl -n argocd port-forward svc/argocd-server 8443:443` → <https://localhost:8443>, user `admin`, password in `~/.config/devops-lab/argocd-admin-password` |
| Grafana | `make grafana` → <http://localhost:3000>, user `admin`, password in `~/.config/devops-lab/grafana-admin-password`; dashboard *DevOps Lab / myapp* |
| Prometheus | `make prometheus` → <http://localhost:9090> |

Password files are created with mode 600 and never printed by the scripts.

## Delivery workflow

`main` is protected by the `protect-main` ruleset: changes go through a pull
request and the CI checks must pass (no direct pushes, no force-push). Only the
release/promote workflows may push to `main`, using the `release-bot` deploy key
(secret `RELEASE_DEPLOY_KEY`), the only bypass actor of the ruleset.

1. Open a PR; CI validates it. Merge it.
2. If `app/` changed, `release.yaml` builds the image, fails on fixable
   HIGH/CRITICAL CVEs, pushes `ghcr.io/th1234th/devops-web:sha-<commit>` with an
   SBOM and provenance attestation, signs it with cosign and commits the tag to
   `helm/myapp/values-dev.yaml`. Argo CD deploys it to **dev**.
3. Check dev (`make test`), then run **Actions → Promote to production → Run
   workflow** (optionally with a specific tag). After a reviewer approves the
   `production` environment, the workflow verifies the image signature and
   commits the tag to `values-prod.yaml`; Argo CD deploys it to **prod**.

Rollouts have zero downtime (`maxUnavailable: 0`, readiness on `/healthz`).
Image tags are immutable, so never rebuild an existing tag. Chart-only changes
are deployed by Argo CD directly to both environments.

Verify a deployed image signature: `make verify-image ENV=prod`. To test an
image without the registry: `make load TAG=dev-1`, then set that tag in a values
file.

`make lint` and `make scan` run the same checks as CI. Dependabot opens weekly
PRs for the base image, GitHub Actions and the Terraform provider.

## Security

- Image: non-root, read-only root FS, no capabilities, seccomp `RuntimeDefault`,
  pinned base digest; signed with cosign, SBOM + provenance attached.
- Namespaces enforce the Pod Security `restricted` profile (`monitoring` is
  `privileged` for node-exporter).
- NetworkPolicy: app pods accept traffic only from `ingress-nginx` (HTTP) and
  `monitoring` (metrics) and have no egress.
- Argo CD projects limit sources, destinations and resource kinds.
- Secrets in Git are SealedSecrets; only the in-cluster controller can decrypt them.

## Autoscaling

Prod runs an HPA (2–5 replicas, 70% CPU) fed by `metrics-server`:

```bash
make loadtest ENV=prod        # 120 s of load (hey, 50 workers) through the ingress
kubectl -n platform-prod get hpa myapp -w
```

## Troubleshooting

**`ErrImagePull` / `x509: certificate signed by unknown authority`**
The corporate proxy (Netskope) re-signs HTTPS traffic. The host trusts its CA,
the Minikube node does not. Run `make trust-ca` (or
`scripts/minikube-trust-ca.sh /path/to/ca.crt ...`). The certificates are also
copied to `~/.minikube/certs`, so `minikube start --embed-certs` re-applies them
after the node is recreated.

**`403 Forbidden` from nginx**
The page is not readable by the nginx user. The Dockerfile copies files with
`--chmod=644`; keep that when adding files.

**Pods rejected with `violates PodSecurity "restricted"`**
Set `securityContext` as in [`helm/myapp/values.yaml`](helm/myapp/values.yaml)
(non-root, no privilege escalation, drop all capabilities, seccomp).

**App unreachable from another pod**
Expected: the NetworkPolicy only admits the ingress controller and Prometheus.

**Argo CD shows `OutOfSync` / `SyncError`**
`kubectl -n argocd get applications` and
`kubectl -n argocd get application <name> -o yaml`. Resource kinds not listed in
[`argocd/apps/projects.yaml`](argocd/apps/projects.yaml) are rejected.

**Grafana login fails / `grafana-admin` secret missing**
The SealedSecret was sealed for another cluster: `make seal-grafana` and commit.

**Release or promotion push rejected**
Check that the `release-bot` deploy key (write access) exists and matches the
`RELEASE_DEPLOY_KEY` secret; it is the only bypass actor of `protect-main`.

**Re-applying Argo CD**
Always use `make argocd`, not the upstream `stable` manifest, so the version
stays pinned.
