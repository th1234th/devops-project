# DevOps Kubernetes Lab

Local GitOps platform on Minikube: an nginx web app packaged with Docker and
Helm, namespaces managed by Terraform, deployed by Argo CD, and built, scanned
and released by GitHub Actions.

## Architecture

```text
 git push ──► GitHub Actions ──────────────────────────────────────────┐
              ├─ CI: hadolint · helm lint · kubeconform · terraform     │
              │      validate · image build + Trivy scan                │
              └─ Release (app/** changes on main):                      │
                   build ─► Trivy ─► push ghcr.io/th1234th/devops-web:sha-<commit>
                   └─► commit new tag to helm/myapp/values.yaml ────────┤
                                                                        ▼
 Minikube (profile/context: devops-lab)                     GitHub repo (main)
 ├─ argocd        Argo CD ◄──────────── watches helm/myapp ─────────────┘
 │                  │ auto-sync (prune + self-heal)
 ├─ platform-lab  ◄─┘ Deployment · Service · Ingress · PDB (· HPA)
 │                  ConfigMap platform-config (Terraform)
 └─ ingress-nginx   http://myapp.local ─► Service myapp ─► pods :8080
```

| Path | Purpose |
|------|---------|
| [`app/`](app) | Static site served by a hardened, non-root nginx image (port 8080, `/healthz`) |
| [`helm/myapp/`](helm/myapp) | Helm chart: Deployment, Service, Ingress, PodDisruptionBudget, optional HPA |
| [`argocd/`](argocd) | Argo CD `AppProject` + `Application`; [`argocd/install/`](argocd/install) pins the Argo CD release |
| [`terraform/kubernetes/`](terraform/kubernetes) | Namespaces `argocd` and `platform-lab`, ConfigMap `platform-config` |
| [`.github/workflows/`](.github/workflows) | `ci.yaml` (validation on every push/PR), `release.yaml` (build, scan, publish, deploy) |
| [`scripts/`](scripts) | Helper scripts (corporate CA for Minikube) |

## Prerequisites

Docker, Minikube, kubectl, Helm 3, Terraform >= 1.5 and `make`.

## Setup

```bash
# 1. Cluster
minikube start -p devops-lab --driver=docker --embed-certs

# 2. Everything else: CA trust, ingress addon, Terraform, Argo CD, application
make bootstrap
```

`make bootstrap` runs these targets, which can also be run one by one:

| Target | What it does |
|--------|--------------|
| `make trust-ca` | Installs the corporate CA in the Minikube node (see [Troubleshooting](#troubleshooting)) |
| `make addons` | Enables the Minikube `ingress` addon |
| `make terraform` | `terraform apply` in `terraform/kubernetes` |
| `make argocd` | Installs the pinned Argo CD release (`kubectl apply -k argocd/install`) |
| `make app` | Registers the `platform-lab` project and the `myapp` application |

Run `make help` for all targets.

## Access

**Application** (ingress):

```bash
make test
# or
curl -H "Host: myapp.local" http://$(minikube -p devops-lab ip)/
```

To use a browser, add `$(minikube -p devops-lab ip) myapp.local` to `/etc/hosts`
and open <http://myapp.local>. Without the ingress:
`kubectl -n platform-lab port-forward svc/myapp 8080:80`.

**Argo CD UI**:

```bash
kubectl -n argocd port-forward svc/argocd-server 8443:443
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
```

Open <https://localhost:8443> and log in as `admin`.

## Delivery workflow

1. Change something under `app/` and push to `main` (or merge a PR).
2. `release.yaml` builds the image, fails on fixable HIGH/CRITICAL CVEs,
   pushes `ghcr.io/th1234th/devops-web:sha-<commit>` and commits that tag to
   `helm/myapp/values.yaml` (`[skip ci]`).
3. Argo CD detects the new commit and rolls out the new version with zero
   downtime (`maxUnavailable: 0`, readiness probe on `/healthz`).

Image tags are immutable, so never rebuild an existing tag. Chart-only changes
(e.g. `replicaCount`) are deployed by Argo CD directly without a new image.

To test an image locally without the registry: `make load TAG=dev-1`, then set
`image.tag: "dev-1"` in `helm/myapp/values.yaml`.

`make lint` and `make scan` run the same checks as CI.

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

**`ImagePullBackOff` on `ghcr.io/th1234th/devops-web`**
The GHCR package must be public (GitHub → Packages → `devops-web` → Package
settings → Change visibility), or add a pull secret through `imagePullSecrets`
in the chart values.

**Ingress returns 404 or is not reachable**
Check `minikube -p devops-lab addons list | grep ingress` and that the request
uses the `Host: myapp.local` header.

**Argo CD shows `OutOfSync`**
`kubectl -n argocd get application myapp -o yaml` shows the sync status and
errors. Resource kinds not listed in [`argocd/project.yaml`](argocd/project.yaml)
are rejected by the project.

**Re-applying Argo CD**
Always use `make argocd`, not the upstream `stable` manifest, so the version
stays pinned.
