# Dataset Card: Kubernetes Failure Lab Logs

## Dataset

Local, generated logs from a single kind cluster run. The dataset is produced by
`scripts\verify.ps1`; no external dataset is downloaded.

## Scope

Included:

- CLI version outputs.
- Docker image inspection for the pinned kind node image.
- Kubernetes pod status and event logs.
- Recovery pod status.
- Cleanup checks.

Excluded:

- Registry credentials.
- User documents.
- Remote cluster data.
- Machine-specific host identifiers in the stable manifest.

## Reproducibility

The run depends on prepared local tools available on `PATH` or via environment
variables:

- `K8S_LAB_KIND` or `kind`
- `K8S_LAB_KUBECTL` or `kubectl`
- `K8S_LAB_HELM` or `helm`
- `kindest/node:v1.36.1-dp-pin` in local Docker
- `registry.k8s.io/pause:3.10` preloaded inside the kind node image

The raw evidence is intentionally regenerated on each verification run.
Public summaries are retained in `results/baseline.json`,
`results/stable-manifest.json`, and `results/pinned-images-manifest.json`.
