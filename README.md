# data-on-k8s-failure-lab

Day-1 Kubernetes failure lab for the data-platform job evidence line.

The lab creates a local kind cluster from the pinned local image
`kindest/node:v1.36.1-dp-pin`, injects one scheduling failure, detects it from
Kubernetes pod conditions and events, runs the documented recovery path, then
cleans up the namespace and cluster.

## Evidence Contract

- Create/delete a real kind cluster.
- Use only already-prepared local tools and images.
- Produce a pinned image manifest.
- Inject one observable failure.
- Write detection and recovery logs.
- Provide a recovery runbook, RCA, and SLO.
- Verify all required evidence with `scripts\verify.ps1`.

The public evidence summary is kept in `results\baseline.json` and
`results\stable-manifest.json`. Per-run raw Kubernetes and Docker logs are
regenerated under `benchmarks\raw\` and are intentionally not part of the
public tree.

No commit, push, public release, external download, or registry pull is part of
day-1.

## Run

```powershell
.\scripts\verify.ps1
```

Expected result: exit code `0` and fresh files under `benchmarks\raw\` and
`results\`.
