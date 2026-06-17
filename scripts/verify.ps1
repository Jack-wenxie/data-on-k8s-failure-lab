[CmdletBinding()]
param(
    [switch]$KeepCluster
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

function Resolve-Tool {
    param(
        [string]$EnvName,
        [string]$CommandName
    )
    $configured = [Environment]::GetEnvironmentVariable($EnvName)
    if ($configured) {
        return $configured
    }
    $command = Get-Command $CommandName -ErrorAction SilentlyContinue
    if ($command) {
        return $command.Source
    }
    throw "Required tool not found. Set $EnvName or add $CommandName to PATH."
}

$Kind = Resolve-Tool -EnvName "K8S_LAB_KIND" -CommandName "kind"
$Kubectl = Resolve-Tool -EnvName "K8S_LAB_KUBECTL" -CommandName "kubectl"
$Helm = Resolve-Tool -EnvName "K8S_LAB_HELM" -CommandName "helm"
$ClusterName = "dp-failure-lab-day1"
$Namespace = "dp-failure-lab"
$PinnedImage = "kindest/node:v1.36.1-dp-pin"
$RecoveryImage = "registry.k8s.io/pause:3.10"
$RecoveryImageRepo = "registry.k8s.io/pause"
$RecoveryImageTag = "3.10"
$ManifestDir = Join-Path $RepoRoot "manifests"
$RawDir = Join-Path $RepoRoot "benchmarks\raw"
$ResultDir = Join-Path $RepoRoot "results"
$GoldenPath = Join-Path $RepoRoot "tests\golden\expected.json"
$RunLog = Join-Path $RawDir "verification-log.txt"

New-Item -ItemType Directory -Force -Path $RawDir, $ResultDir | Out-Null
Get-ChildItem -LiteralPath $RawDir -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -ne ".gitkeep" } |
    Remove-Item -Force
Get-ChildItem -LiteralPath $ResultDir -File -ErrorAction SilentlyContinue | Remove-Item -Force
Set-Content -LiteralPath $RunLog -Value "data-on-k8s-failure-lab verification" -Encoding UTF8

function Write-Log {
    param([string]$Message)
    $line = "$(Get-Date -Format o) $Message"
    Write-Host $line
    Add-Content -LiteralPath $RunLog -Value $line -Encoding UTF8
}

function Assert-True {
    param(
        [bool]$Condition,
        [string]$Message
    )
    if (-not $Condition) {
        throw "ASSERTION FAILED: $Message"
    }
}

function Require-File {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Required file not found: $Path"
    }
}

function Invoke-Logged {
    param(
        [string]$Exe,
        [string[]]$ArgumentList,
        [string]$LogName,
        [switch]$AllowFailure
    )

    $commandLine = "$Exe $($ArgumentList -join ' ')"
    Write-Log "RUN $commandLine"
    $oldErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = & $Exe @ArgumentList 2>&1
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $oldErrorActionPreference
    }
    if ($null -eq $exitCode) {
        $exitCode = 0
    }
    $text = ($output | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
    $logPath = Join-Path $RawDir $LogName
    Set-Content -LiteralPath $logPath -Value $text -Encoding UTF8
    Add-Content -LiteralPath $RunLog -Value $text -Encoding UTF8
    Write-Log "EXIT $exitCode -> $LogName"
    if ($exitCode -ne 0 -and -not $AllowFailure) {
        throw "Command failed with exit code $exitCode`: $commandLine"
    }
    return [pscustomobject]@{
        ExitCode = $exitCode
        Output = $text
        LogPath = $logPath
    }
}

function Write-JsonFile {
    param(
        [object]$Object,
        [string]$Path
    )
    $Object | ConvertTo-Json -Depth 32 | Set-Content -LiteralPath $Path -Encoding UTF8
}

function Get-Sha256 {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-ClusterExists {
    $clusters = Invoke-Logged -Exe $Kind -ArgumentList @("get", "clusters") -LogName "kind-get-clusters.log" -AllowFailure
    if ($clusters.ExitCode -ne 0) {
        return $false
    }
    $names = $clusters.Output -split "\r?\n" | Where-Object { $_.Trim().Length -gt 0 }
    return @($names) -contains $ClusterName
}

function Remove-LabCluster {
    if (Get-ClusterExists) {
        Invoke-Logged -Exe $Kind -ArgumentList @("delete", "cluster", "--name", $ClusterName) -LogName "kind-delete.log" -AllowFailure | Out-Null
    }
}

$clusterCreated = $false
$cleanupPass = $false

try {
    Require-File $Kind
    Require-File $Kubectl
    Require-File $Helm
    Require-File (Join-Path $ManifestDir "kind-config.yaml")
    Require-File (Join-Path $ManifestDir "namespace.yaml")
    Require-File (Join-Path $ManifestDir "failure-unschedulable-pod.yaml")
    Require-File (Join-Path $ManifestDir "recovery-pod.yaml")
    Require-File $GoldenPath

    $golden = Get-Content -LiteralPath $GoldenPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-True ($golden.cluster_name -eq $ClusterName) "Golden cluster name matches script."
    Assert-True ($golden.namespace -eq $Namespace) "Golden namespace matches script."
    Assert-True ($golden.pinned_image -eq $PinnedImage) "Golden pinned image matches script."
    Assert-True ($golden.recovery_image -eq $RecoveryImage) "Golden recovery image matches script."

    $kindVersion = Invoke-Logged -Exe $Kind -ArgumentList @("version") -LogName "kind-version.log"
    $kubectlVersion = Invoke-Logged -Exe $Kubectl -ArgumentList @("version", "--client") -LogName "kubectl-version.log"
    $helmVersion = Invoke-Logged -Exe $Helm -ArgumentList @("version", "--short") -LogName "helm-version.log"
    $dockerInfo = Invoke-Logged -Exe "docker" -ArgumentList @("info") -LogName "docker-info.log"
    Assert-True ($dockerInfo.ExitCode -eq 0) "Docker daemon is available."

    $imageInspectRaw = Invoke-Logged -Exe "docker" -ArgumentList @("image", "inspect", $PinnedImage) -LogName "docker-image-inspect.json"
    $imageInspect = $imageInspectRaw.Output | ConvertFrom-Json
    Assert-True (@($imageInspect).Count -ge 1) "Pinned Docker image exists locally."
    $imageId = $imageInspect[0].Id
    $repoDigest = $null
    if ($imageInspect[0].RepoDigests -and @($imageInspect[0].RepoDigests).Count -gt 0) {
        $repoDigest = $imageInspect[0].RepoDigests[0]
    }

    $pinnedManifest = [ordered]@{
        image = $PinnedImage
        image_id = $imageId
        repo_digest = $repoDigest
        recovery_image = $RecoveryImage
        source = "local Docker image inspect plus kind-node preloaded image list; no registry pull in verify"
        kind = ($kindVersion.Output.Trim())
        kubectl = ($kubectlVersion.Output.Trim())
        helm = ($helmVersion.Output.Trim())
    }
    Write-JsonFile -Object $pinnedManifest -Path (Join-Path $ResultDir "pinned-images-manifest.json")

    Remove-LabCluster
    Invoke-Logged -Exe $Kind -ArgumentList @(
        "create", "cluster",
        "--name", $ClusterName,
        "--image", $PinnedImage,
        "--config", (Join-Path $ManifestDir "kind-config.yaml"),
        "--wait", "120s"
    ) -LogName "kind-create.log" | Out-Null
    $clusterCreated = $true

    $nodeImageList = Invoke-Logged -Exe "docker" -ArgumentList @("exec", "$ClusterName-control-plane", "crictl", "images") -LogName "node-preloaded-images.txt"
    $recoveryImagePattern = [regex]::Escape($RecoveryImageRepo) + "\s+" + [regex]::Escape($RecoveryImageTag)
    Assert-True ($nodeImageList.Output -match $recoveryImagePattern) "Recovery image is preloaded in the kind node."
    $pinnedManifest.recovery_image_verified = $true
    $pinnedManifest.recovery_image_source = "crictl images inside $ClusterName-control-plane"
    Write-JsonFile -Object $pinnedManifest -Path (Join-Path $ResultDir "pinned-images-manifest.json")

    Invoke-Logged -Exe $Kubectl -ArgumentList @("apply", "-f", (Join-Path $ManifestDir "namespace.yaml")) -LogName "kubectl-apply-namespace.log" | Out-Null
    Invoke-Logged -Exe $Kubectl -ArgumentList @("apply", "-f", (Join-Path $ManifestDir "failure-unschedulable-pod.yaml")) -LogName "kubectl-apply-failure.log" | Out-Null

    $failureDetected = $false
    $failureReason = $null
    $failureMessage = $null
    $detectStarted = Get-Date
    for ($i = 1; $i -le 30; $i++) {
        Start-Sleep -Seconds 2
        $status = Invoke-Logged -Exe $Kubectl -ArgumentList @("-n", $Namespace, "get", "pod", "dp-unschedulable", "-o", "json") -LogName "failure-pod-status.json" -AllowFailure
        if ($status.ExitCode -eq 0 -and $status.Output.Trim().Length -gt 0) {
            $pod = $status.Output | ConvertFrom-Json
            foreach ($condition in @($pod.status.conditions)) {
                if ($condition.type -eq "PodScheduled" -and $condition.status -eq "False") {
                    $failureReason = $condition.reason
                    $failureMessage = $condition.message
                    if ($condition.reason -eq $golden.expected_failure_reason) {
                        $failureDetected = $true
                    }
                }
            }
        }
        if ($failureDetected) {
            break
        }
    }
    $detectFinished = Get-Date
    $detectionSeconds = [math]::Round(($detectFinished - $detectStarted).TotalSeconds, 3)
    Assert-True $failureDetected "Failure pod reached PodScheduled=False with reason Unschedulable."
    Assert-True ($detectionSeconds -le 60) "Failure detected within 60 seconds."

    $events = Invoke-Logged -Exe $Kubectl -ArgumentList @(
        "-n", $Namespace,
        "get", "events",
        "--field-selector", "involvedObject.name=dp-unschedulable",
        "--sort-by=.lastTimestamp",
        "-o", "json"
    ) -LogName "failure-events.json" -AllowFailure

    $detectionLog = @"
# Detection Log

- cluster: $ClusterName
- namespace: $Namespace
- failure_mode: unschedulable-node-selector
- condition: PodScheduled=False
- reason: $failureReason
- detection_seconds: $detectionSeconds
- message: $failureMessage

Raw event JSON: benchmarks\raw\failure-events.json
"@
    Set-Content -LiteralPath (Join-Path $RawDir "detection-log.md") -Value $detectionLog -Encoding UTF8

    Invoke-Logged -Exe $Kubectl -ArgumentList @("-n", $Namespace, "delete", "pod", "dp-unschedulable", "--ignore-not-found=true", "--wait=true") -LogName "kubectl-delete-failure-pod.log" | Out-Null

    $recoveryStarted = Get-Date
    Invoke-Logged -Exe $Kubectl -ArgumentList @("apply", "-f", (Join-Path $ManifestDir "recovery-pod.yaml")) -LogName "kubectl-apply-recovery.log" | Out-Null
    Invoke-Logged -Exe $Kubectl -ArgumentList @("-n", $Namespace, "wait", "--for=condition=Ready", "pod/dp-recovered", "--timeout=120s") -LogName "kubectl-wait-recovery.log" | Out-Null
    $recoveryFinished = Get-Date
    $recoverySeconds = [math]::Round(($recoveryFinished - $recoveryStarted).TotalSeconds, 3)
    Assert-True ($recoverySeconds -le 120) "Recovery pod became Ready within 120 seconds."

    $recoveryPodRaw = Invoke-Logged -Exe $Kubectl -ArgumentList @("-n", $Namespace, "get", "pod", "dp-recovered", "-o", "json") -LogName "recovery-pod-status.json"
    $recoveryPod = $recoveryPodRaw.Output | ConvertFrom-Json
    $readyCondition = @($recoveryPod.status.conditions) | Where-Object { $_.type -eq "Ready" } | Select-Object -First 1
    Assert-True ($readyCondition.status -eq "True") "Recovery pod Ready condition is True."
    Set-Content -LiteralPath (Join-Path $RawDir "recovery-log.txt") -Value @(
        "recovery_seconds=$recoverySeconds",
        "pod=$($recoveryPod.metadata.name)",
        "phase=$($recoveryPod.status.phase)",
        "ready=True",
        "image=$RecoveryImage"
    ) -Encoding UTF8

    if (-not $KeepCluster) {
        Invoke-Logged -Exe $Kubectl -ArgumentList @("delete", "namespace", $Namespace, "--wait=true") -LogName "kubectl-delete-namespace.log" -AllowFailure | Out-Null
        Invoke-Logged -Exe $Kind -ArgumentList @("delete", "cluster", "--name", $ClusterName) -LogName "kind-delete.log" | Out-Null
        $clusterCreated = $false
    }

    $cleanupPass = -not (Get-ClusterExists)
    Assert-True $cleanupPass "Kind cluster was deleted after verification."

    $baseline = [ordered]@{
        cluster_name = $ClusterName
        namespace = $Namespace
        pinned_image = $PinnedImage
        recovery_image = $RecoveryImage
        failure_mode = $golden.failure_mode
        failure_detected = $failureDetected
        failure_reason = $failureReason
        failure_condition = "PodScheduled=False"
        detection_seconds = $detectionSeconds
        recovery_ready = $true
        recovery_pod = $recoveryPod.metadata.name
        recovery_seconds = $recoverySeconds
        cleanup_pass = $cleanupPass
        slo = [ordered]@{
            detection_seconds_max = 60
            recovery_seconds_max = 120
        }
        logs = [ordered]@{
            detection = "benchmarks/raw/detection-log.md"
            recovery = "benchmarks/raw/recovery-log.txt"
            run = "benchmarks/raw/verification-log.txt"
        }
    }
    Write-JsonFile -Object $baseline -Path (Join-Path $ResultDir "baseline.json")

    Assert-True ($baseline.failure_detected -eq [bool]$golden.expected_detection) "Golden detection assertion matched."
    Assert-True ($baseline.recovery_ready -eq [bool]$golden.expected_recovery) "Golden recovery assertion matched."
    Assert-True ($baseline.cleanup_pass -eq [bool]$golden.expected_cleanup) "Golden cleanup assertion matched."

    $manifestFiles = @(
        "README.md",
        "EVIDENCE_MATRIX.md",
        "scripts/verify.ps1",
        "manifests/kind-config.yaml",
        "manifests/namespace.yaml",
        "manifests/failure-unschedulable-pod.yaml",
        "manifests/recovery-pod.yaml",
        "tests/golden/expected.json",
        "docs/recovery-runbook.md",
        "docs/rca.md",
        "docs/slo.md",
        "docs/adr/0001-day1-kind-failure-lab.md",
        "dataset-cards/k8s-failure-lab-dataset-card.md",
        "eval-cards/k8s-failure-lab-eval-card.md",
        "results/pinned-images-manifest.json"
    )
    $fileEntries = foreach ($relative in $manifestFiles) {
        $path = Join-Path $RepoRoot $relative
        Require-File $path
        [ordered]@{
            path = $relative.Replace("\", "/")
            sha256 = Get-Sha256 $path
        }
    }
    $stableManifest = [ordered]@{
        project = "data-on-k8s-failure-lab"
        cluster_name = $ClusterName
        namespace = $Namespace
        pinned_image = $PinnedImage
        recovery_image = $RecoveryImage
        failure_mode = "unschedulable-node-selector"
        expected_failure_reason = "Unschedulable"
        required_evidence = @(
            "kind cluster create/delete",
            "pinned images manifest",
            "failure injection",
            "detection log",
            "recovery runbook",
            "verify.ps1",
            "RCA",
            "SLO"
        )
        files = $fileEntries
    }
    $stablePath = Join-Path $ResultDir "stable-manifest.json"
    Write-JsonFile -Object $stableManifest -Path $stablePath
    Set-Content -LiteralPath (Join-Path $ResultDir "stable-manifest.sha256") -Value (Get-Sha256 $stablePath) -Encoding UTF8

    Write-Log "PASS data-on-k8s-failure-lab verification"
    exit 0
}
finally {
    if ($clusterCreated -and -not $KeepCluster) {
        Write-Log "Final cleanup guard deleting $ClusterName"
        try {
            Remove-LabCluster
        }
        catch {
            Write-Log "Final cleanup guard failed: $($_.Exception.Message)"
        }
    }
}
