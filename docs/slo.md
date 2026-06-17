# SLO

## Day-1 SLO

For the local failure lab, a workload-placement failure is considered handled
when all conditions hold:

- Detection: `PodScheduled=False` and reason `Unschedulable` are observed within
  60 seconds after applying the bad workload.
- Recovery: the corrected workload reaches `Ready=True` within 120 seconds.
- Cleanup: namespace and kind cluster are removed after the run.

## Evidence

The verification script writes:

- `benchmarks\raw\detection-log.md`
- `benchmarks\raw\recovery-log.txt`
- `results\baseline.json`
- `results\pinned-images-manifest.json`
- `results\stable-manifest.json`
- `results\stable-manifest.sha256`

The stable manifest intentionally excludes volatile durations and local machine
identifiers.
