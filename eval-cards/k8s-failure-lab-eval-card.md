# Eval Card: Kubernetes Failure Lab

## Evaluation Target

Verify that a local Kubernetes failure can be injected, detected, recovered, and
cleaned up with prepared local assets.

## Assertions

- Required CLIs exist and report versions.
- Docker daemon is available.
- The pinned kind node image is present locally before execution.
- A real kind cluster is created.
- The recovery image `registry.k8s.io/pause:3.10` is preloaded in the node.
- The failure pod reaches `PodScheduled=False` with reason `Unschedulable`.
- The recovery pod reaches `Ready=True`.
- The namespace and cluster are removed after verification.

## Non-Goals

- Production-grade HA testing.
- Remote cloud Kubernetes.
- Prometheus/Grafana dashboards.
- Chaos framework installation.

Those belong to later stages after readiness is explicitly prepared.
