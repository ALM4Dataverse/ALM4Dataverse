function Get-AnalysisArtifactHookFile {
    <#
    .SYNOPSIS
        Resolves a configured hook path to a file inside a build artifact.
    .DESCRIPTION
        Returns null when the path cannot be resolved to a file under the artifact
        root. Hook paths outside the artifact are not packaged deployment inputs and
        must stay unassessed rather than being read from the analysis host.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)][string]$HookPath
    )

    try {
        $root = [System.IO.Path]::GetFullPath($ArtifactsPath)
        $candidate = [System.IO.Path]::GetFullPath((Join-Path $root $HookPath))
        $relative = [System.IO.Path]::GetRelativePath($root, $candidate)
        if ($relative -eq '..' -or
            $relative.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal) -or
            [System.IO.Path]::IsPathRooted($relative)) {
            return $null
        }
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return $null
        }
        return $candidate
    }
    catch {
        return $null
    }
}

function Get-AnalysisFileHash {
    <#
    .SYNOPSIS
        Returns the SHA-256 content hash used for read-only file comparison.
    .DESCRIPTION
        Opens the file read-only and returns an upper-case hexadecimal hash. The
        caller decides whether a missing or unreadable file is unassessed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)

    $stream = [System.IO.File]::OpenRead($Path)
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try {
        return [Convert]::ToHexString($sha256.ComputeHash($stream))
    }
    finally {
        $sha256.Dispose()
        $stream.Dispose()
    }
}

function Get-AnalysisConfiguredHookPath {
    <#
    .SYNOPSIS
        Flattens deployment hook configuration into comparable path entries.
    .DESCRIPTION
        Returns one entry per non-empty deployment hook stage entry, in resolved
        execution order, preserving order for review. Paths are normalized to
        forward slashes for stable comparison; no hook is opened or executed.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()]$Config
    )

    if ($null -eq $Config -or
        $Config -isnot [System.Collections.IDictionary] -or
        -not $Config.Contains('hooks') -or
        $Config['hooks'] -isnot [System.Collections.IDictionary]) {
        return @()
    }

    $hooks = [System.Collections.Generic.List[object]]::new()
    foreach ($hookType in @(
            'preDeploy', 'preImport', 'preSolutionImport', 'postSolutionImport', 'postImport',
            'dataMigrations', 'postSolutionUpgrade', 'afterUpgrade', 'afterActivation',
            'afterPublish', 'beforeData', 'afterData', 'afterSharePoint', 'postDeploy',
            'postDeployVerification'
        )) {
        foreach ($hookEntry in @(Get-AlmHookEntries -Config $Config -HookType $hookType)) {
            $hooks.Add([pscustomobject]@{
                    HookType    = $hookType
                    ConfigIndex = [int]$hookEntry.ConfigIndex
                    Path        = $hookEntry.Path.Replace('\', '/')
                    SkipWhenDataverseDisabled = [bool]$hookEntry.SkipWhenDataverseDisabled
                })
        }
    }
    return @($hooks.ToArray())
}

function Get-AnalysisDeploymentHookImpact {
    <#
    .SYNOPSIS
        Compares configured deployment hook files between two build artifacts.
    .DESCRIPTION
        Reports added, changed and removed hook files by path and content hash.
        The report never runs hook code and never claims to know what a hook will
        change. Paths that resolve outside the build artifact or cannot be read from
        one of the builds are reported as unassessed. A missing last-deployed build
        leaves the whole comparison unassessed, while an empty hook configuration
        is NotConfigured.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowEmptyString()][string]$BaselineArtifactsPath = '',
        [Parameter(Mandatory)][string]$CandidateArtifactsPath,
        [Parameter()][AllowNull()]$BaselineConfig,
        [Parameter(Mandatory)][System.Collections.IDictionary]$CandidateConfig
    )

    $candidateHooks = @(Get-AnalysisConfiguredHookPath -Config $CandidateConfig)
    $baselineHooks = @(Get-AnalysisConfiguredHookPath -Config $BaselineConfig)
    if ($baselineHooks.Count -eq 0 -and $candidateHooks.Count -eq 0) {
        return [pscustomobject]@{
            Status     = 'NotConfigured'
            Operations = @()
            Reason     = 'No deployment hooks are configured.'
        }
    }

    if ($null -eq $BaselineConfig -or [string]::IsNullOrWhiteSpace($BaselineArtifactsPath)) {
        return [pscustomobject]@{
            Status     = 'NotAssessed'
            Operations = @()
            Reason     = 'No last deployed build is recorded, so hook files cannot be compared between builds.'
        }
    }

    $baselineByKey = @{}
    foreach ($hook in $baselineHooks) {
        $baselineByKey["$($hook.HookType)|$($hook.Path)"] = $hook
    }
    $candidateByKey = @{}
    foreach ($hook in $candidateHooks) {
        $candidateByKey["$($hook.HookType)|$($hook.Path)"] = $hook
    }

    $operations = [System.Collections.Generic.List[object]]::new()
    $keys = @($baselineByKey.Keys + $candidateByKey.Keys | Sort-Object -Unique)
    foreach ($key in $keys) {
        $baselineHook = $baselineByKey[$key]
        $candidateHook = $candidateByKey[$key]
        $displayHook = if ($null -ne $candidateHook) { $candidateHook } else { $baselineHook }
        $reason = 'The deployment runs this hook, but the report cannot determine its effects without executing it.'
        $change = ''

        if ($displayHook.Path -match '\[alm\]') {
            $change = 'Unassessed'
            $reason = 'The hook path uses the [alm] placeholder, which resolves outside the build artifact.'
        }
        elseif ($null -eq $candidateHook) {
            $baselineFile = Get-AnalysisArtifactHookFile -ArtifactsPath $BaselineArtifactsPath -HookPath $displayHook.Path
            if ($null -eq $baselineFile) {
                $change = 'Unassessed'
                $reason = 'The removed hook is not packaged in the last deployed build, so its file cannot be compared or read from the artifact.'
            }
            else {
                $change = 'Removed'
                $reason = 'The proposed build no longer runs this hook. The report cannot determine what its earlier executions changed.'
            }
        }
        elseif ($null -eq $baselineHook) {
            $candidateFile = Get-AnalysisArtifactHookFile -ArtifactsPath $CandidateArtifactsPath -HookPath $displayHook.Path
            if ($null -eq $candidateFile) {
                $change = 'Unassessed'
                $reason = 'The added hook is not packaged in the proposed build, so its file cannot be compared or read from the artifact.'
            }
            else {
                $change = 'Added'
                $reason = 'The proposed build adds this hook, but the report cannot determine its effects without executing it.'
            }
        }
        else {
            $baselineFile = Get-AnalysisArtifactHookFile -ArtifactsPath $BaselineArtifactsPath -HookPath $displayHook.Path
            $candidateFile = Get-AnalysisArtifactHookFile -ArtifactsPath $CandidateArtifactsPath -HookPath $displayHook.Path
            if ($null -eq $baselineFile -or $null -eq $candidateFile) {
                $change = 'Unassessed'
                $reason = 'The hook file is not packaged in both builds, so its content cannot be compared. Deployment runs hooks from the artifact.'
            }
            else {
                try {
                    $baselineHash = Get-AnalysisFileHash -Path $baselineFile
                    $candidateHash = Get-AnalysisFileHash -Path $candidateFile
                }
                catch {
                    $change = 'Unassessed'
                    $reason = 'The hook file could not be read from both builds.'
                }
                if (-not $change) {
                    if ($baselineHash -ne $candidateHash) {
                        $change = 'Changed'
                    }
                    elseif ([bool]$baselineHook.SkipWhenDataverseDisabled -ne [bool]$candidateHook.SkipWhenDataverseDisabled) {
                        $change = 'Changed'
                        $reason = if ($candidateHook.SkipWhenDataverseDisabled) {
                            'The hook file is unchanged but is now marked skipWhenDataverseDisabled, so Dataverse-independent deployments skip it.'
                        }
                        else {
                            'The hook file is unchanged but no longer sets skipWhenDataverseDisabled, so Dataverse-independent deployments run it again.'
                        }
                    }
                    else {
                        continue
                    }
                }
            }
        }

        if ($null -ne $candidateHook -and
            [bool]$candidateHook.SkipWhenDataverseDisabled -and
            -not (Test-AlmRequiresDataverse -Config $CandidateConfig)) {
            $reason = 'The proposed deployment skips this hook because requiresDataverse is $false and the hook sets skipWhenDataverseDisabled.'
        }

        $operations.Add([pscustomobject]@{
                HookType = $displayHook.HookType
                Change   = $change
                Path     = $displayHook.Path
                Effect   = 'Unknown'
                Reason   = $reason
            })
    }

    [pscustomobject]@{
        Status     = 'PartiallyAssessed'
        Operations = @($operations.ToArray())
        Reason     = 'Hook files are compared by content. Their effects are never assessed or executed.'
    }
}
