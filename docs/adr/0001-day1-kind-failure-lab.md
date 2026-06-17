# ADR 0001: Use a Local kind Scheduling Failure for Day-1

## Status

Accepted.

## Context

The project must demonstrate Kubernetes failure handling without runtime
downloads. Prepared assets already include `kind.exe`, `kubectl.exe`,
`helm.exe`, Docker Desktop on the D drive, and the pinned image
`kindest/node:v1.36.1-dp-pin`.

## Decision

Day-1 uses a local kind cluster and a deterministic unschedulable pod. The
failure is injected by an impossible node selector. Recovery removes the bad
selector and starts a corrected pod from `registry.k8s.io/pause:3.10`, verified
as preloaded inside the pinned kind node image.

## Consequences

- No registry pull, monitoring stack, or chaos framework is required for day-1.
- The failure is observable from native Kubernetes status and events.
- Stage-2 can add Prometheus, Grafana, Chaos Mesh, or Litmus after readiness is
  prepared separately.
