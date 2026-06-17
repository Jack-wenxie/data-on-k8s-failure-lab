# Recovery Runbook

## Incident

The workload `dp-unschedulable` is intentionally created with a node selector
that no node has:

`failure-lab.example.com/missing-zone=true`

This creates a deterministic scheduling failure without downloading any image or
starting a workload container.

## Detection

Run:

```powershell
kubectl -n dp-failure-lab get pod dp-unschedulable -o json
kubectl -n dp-failure-lab get events --field-selector involvedObject.name=dp-unschedulable --sort-by=.lastTimestamp
```

The failure is confirmed only when `PodScheduled=False` and the reason is
`Unschedulable`. Event text is supporting evidence, not the only assertion.

## Recovery

1. Delete the bad pod:

   ```powershell
   kubectl -n dp-failure-lab delete pod dp-unschedulable --wait=true
   ```

2. Apply `manifests\recovery-pod.yaml`, which removes the impossible selector
   and uses `registry.k8s.io/pause:3.10`, verified as preloaded inside the
   pinned kind node image.

3. Wait for recovery:

   ```powershell
   kubectl -n dp-failure-lab wait --for=condition=Ready pod/dp-recovered --timeout=120s
   ```

4. Cleanup:

   ```powershell
   kubectl delete namespace dp-failure-lab --wait=true
   kind delete cluster --name dp-failure-lab-day1
   ```

## Success Criteria

- Failure is detected from Kubernetes status.
- Recovery pod becomes Ready using the preloaded pause image from the pinned
  kind node image.
- The cluster is deleted at the end of the run.
