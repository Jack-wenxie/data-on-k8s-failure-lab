# RCA

## Summary

The injected failure is an unschedulable workload caused by an impossible
`nodeSelector`. It models a data-platform class of failure where placement
constraints make a workload unavailable even when the cluster itself is healthy.

## Root Cause

`dp-unschedulable` requires the label
`failure-lab.example.com/missing-zone=true`, but the day-1 kind cluster does
not contain any node with that label. The scheduler therefore sets
`PodScheduled=False` with reason `Unschedulable`.

## Impact

- Workload does not start.
- No application readiness signal exists.
- Cluster control plane remains healthy.

## Detection Signal

Primary signal: pod condition `PodScheduled=False` with reason
`Unschedulable`.

Supporting signal: Kubernetes events for `dp-unschedulable`, captured in
`benchmarks\raw\detection-log.md` and the raw event logs.

## Recovery

Delete the failed pod and reapply a corrected pod spec without the impossible
selector. The corrected pod must become Ready with the local pinned image.

## Prevention

- Admission or CI checks should flag impossible node selectors before deploy.
- Runbooks should classify scheduling failures separately from image-pull,
  crash-loop, and node-health failures.
- SLO checks should include both scheduler status and recovery time.
