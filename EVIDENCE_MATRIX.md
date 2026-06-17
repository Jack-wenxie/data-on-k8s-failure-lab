# Evidence Matrix

| Requirement | Evidence file | Verification path |
|---|---|---|
| kind cluster create/delete | `results\baseline.json` | `scripts\verify.ps1` asserts create success and cleanup absence |
| pinned image manifest | `results\pinned-images-manifest.json` | Docker image inspect must succeed before cluster creation |
| one failure injection | `manifests\failure-unschedulable-pod.yaml` | Applied by `scripts\verify.ps1` |
| detection summary | `results\baseline.json` | Pod condition must be `PodScheduled=False` reason `Unschedulable` |
| recovery runbook | `docs\recovery-runbook.md` | Same commands are exercised by `scripts\verify.ps1` |
| verify script | `scripts\verify.ps1` | Script exits nonzero on missing evidence or false assertions |
| RCA | `docs\rca.md` | Root cause matches the injected node selector |
| SLO | `docs\slo.md`, `results\baseline.json` | Detection and recovery windows asserted in the script |
