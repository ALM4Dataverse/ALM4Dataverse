function Get-SetupDeploymentHookStageName {
    <#
    .SYNOPSIS
        Returns the hook stages that the runtime invokes from alm-config.psd1 hooks.
    .DESCRIPTION
        Matches the hook names documented in docs/config/alm-config.md. Stages outside
        this list are preserved by setup but reported as unknown because the runtime
        never invokes them.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    return @(
        'preBuild'
        'postBuild'
        'preExport'
        'preExportSolution'
        'parallelExportSolution'
        'postExportSolution'
        'postExport'
        'preDeploy'
        'dataMigrations'
        'postDeploy'
    )
}

function Get-SetupDeploymentAssetAndHookConfiguration {
    <#
    .SYNOPSIS
        Reads the assets and hooks values from an imported alm-config.psd1 hashtable.
    .DESCRIPTION
        Returns every configured stage, including unknown ones, so that a later write
        can preserve values setup does not edit. Missing keys return empty collections.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $assets = @()
    $hooks = [ordered]@{}
    if ($Config -and $Config.Contains('assets') -and $Config['assets']) {
        $assets = @($Config['assets'] | ForEach-Object { [string]$_ })
    }
    if ($Config -and $Config.Contains('hooks') -and $Config['hooks'] -is [System.Collections.IDictionary]) {
        foreach ($stage in $Config['hooks'].GetEnumerator()) {
            $hooks[[string]$stage.Key] = @($stage.Value | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
        }
    }

    return [pscustomobject]@{
        Assets = $assets
        Hooks  = $hooks
    }
}

function Get-SetupDeploymentRepositoryPathError {
    <#
    .SYNOPSIS
        Returns why a repository-relative deployment path is unsafe, or nothing when valid.
    .DESCRIPTION
        Rejects empty, rooted, traversal and wildcard paths. The [alm] placeholder is
        allowed only with -AllowAlmPlaceholder, and then only as a prefix followed by a
        relative path, which mirrors how the runtime resolves hook paths. Existence is
        checked separately because [alm] paths resolve against the ALM4Dataverse checkout.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][string]$Path,
        [Parameter()][switch]$AllowAlmPlaceholder
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return 'The path is empty.'
    }

    $relativePath = $Path.Trim().Replace('\', '/')
    if ($relativePath.Contains('[alm]')) {
        if (-not $AllowAlmPlaceholder) {
            return 'The [alm] placeholder is supported only for hook scripts.'
        }
        if (-not $relativePath.StartsWith('[alm]/', [System.StringComparison]::Ordinal)) {
            return 'The [alm] placeholder must be the first path segment, for example [alm]/custom-hooks/script.ps1.'
        }
        $relativePath = $relativePath.Substring('[alm]/'.Length)
    }

    if ([string]::IsNullOrWhiteSpace($relativePath)) {
        return 'The path must name a file or folder after [alm].'
    }
    if ($relativePath.StartsWith('/') -or [System.IO.Path]::IsPathRooted($relativePath) -or $relativePath -match '^[A-Za-z]:') {
        return 'The path must be relative to the repository root.'
    }
    if (@($relativePath.Split('/') | Where-Object { $_ -eq '..' }).Count -gt 0) {
        return 'The path must not contain ".." segments.'
    }
    if ($relativePath -match '[\*\?\[\]]') {
        return 'The path must be literal and must not contain wildcard characters.'
    }

    return $null
}

function Get-SetupDeploymentAssetAndHookIssue {
    <#
    .SYNOPSIS
        Validates configured assets and hooks against the application repository.
    .DESCRIPTION
        Returns one issue per problem; an empty result means the values can be applied.
        Error issues cover unsafe or missing paths, unknown hook stages, and hook scripts
        that are not packaged. The runtime packages only assets, so a repository hook must
        be an asset or inside an asset folder. [alm] hooks resolve against the ALM4Dataverse
        checkout, which setup cannot inspect, so only their syntax is checked.
    .PARAMETER RepositoryRoot
        Root of the application repository that contains alm-config.psd1.
    .PARAMETER DataPath
        Configured data folder paths. The runtime copies each data folder into the artifact,
        so a hook inside one is packaged even when no asset covers it.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [string[]]$DataPath = @()
    )

    $issues = [System.Collections.Generic.List[object]]::new()
    $knownStages = Get-SetupDeploymentHookStageName
    $normalizedAssets = @()
    $normalizedDataPaths = @($DataPath | ForEach-Object { ([string]$_).Trim().Replace('\', '/').TrimEnd('/') } | Where-Object { $_ })

    foreach ($asset in @($Configuration.Assets)) {
        $pathError = Get-SetupDeploymentRepositoryPathError -Path $asset
        if ($pathError) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Asset'; Stage = ''; Path = [string]$asset; Message = $pathError })
            continue
        }
        $normalizedAsset = $asset.Trim().Replace('\', '/').TrimEnd('/')
        $normalizedAssets += $normalizedAsset
        if (-not (Test-Path -LiteralPath (Join-Path $RepositoryRoot $normalizedAsset))) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Asset'; Stage = ''; Path = $asset; Message = 'The asset path does not exist in the repository.' })
        }
    }

    foreach ($stage in $Configuration.Hooks.Keys) {
        if ($stage -notin $knownStages) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Hook'; Stage = $stage; Path = ''; Message = "Unknown hook stage '$stage'. The runtime does not invoke it." })
            continue
        }

        foreach ($hook in @($Configuration.Hooks[$stage])) {
            $isAlmHook = ([string]$hook).Trim().Replace('\', '/').StartsWith('[alm]/', [System.StringComparison]::Ordinal)
            $pathError = Get-SetupDeploymentRepositoryPathError -Path $hook -AllowAlmPlaceholder:($stage -in $knownStages)
            if ($pathError) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Hook'; Stage = $stage; Path = [string]$hook; Message = $pathError })
                continue
            }
            if ($isAlmHook) {
                continue
            }

            $normalizedHook = $hook.Trim().Replace('\', '/').TrimEnd('/')
            $hookFile = Join-Path $RepositoryRoot $normalizedHook
            if (-not (Test-Path -LiteralPath $hookFile -PathType Leaf)) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Hook'; Stage = $stage; Path = $hook; Message = 'The hook script does not exist as a file in the repository.' })
            }

            $packagedBy = @(@($normalizedAssets) + $normalizedDataPaths | Where-Object {
                $normalizedHook -eq $_ -or $normalizedHook.StartsWith("$_/", [System.StringComparison]::OrdinalIgnoreCase)
            })
            if ($packagedBy.Count -eq 0) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Hook'; Stage = $stage; Path = $hook; Message = 'The hook script is not packaged. Add it, or a folder containing it, to assets or data.' })
            }
        }
    }

    return $issues.ToArray()
}

function Get-SetupDeploymentAssetAndHookChange {
    <#
    .SYNOPSIS
        Lists the hook stages and assets that differ between two configurations.
    .DESCRIPTION
        Hook stages are compared as ordered lists, so reordering counts as a change.
        A stage missing on one side is equivalent to an empty list.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Current,
        [Parameter(Mandatory)][pscustomobject]$Proposed
    )

    $stages = @(@($Current.Hooks.Keys) + @($Proposed.Hooks.Keys) | Select-Object -Unique)
    $changedStages = @($stages | Where-Object {
        $currentHooks = @(if ($Current.Hooks.Contains($_)) { $Current.Hooks[$_] })
        $proposedHooks = @(if ($Proposed.Hooks.Contains($_)) { $Proposed.Hooks[$_] })
        ($currentHooks -join "`n") -cne ($proposedHooks -join "`n")
    })

    $currentAssets = @($Current.Assets)
    $proposedAssets = @($Proposed.Assets)
    $addedAssets = @($proposedAssets | Where-Object { $_ -notin $currentAssets })
    $removedAssets = @($currentAssets | Where-Object { $_ -notin $proposedAssets })
    return [pscustomobject]@{
        ChangedHookStages = $changedStages
        AddedAssets       = $addedAssets
        RemovedAssets     = $removedAssets
        HasChanges        = ($changedStages.Count -gt 0) -or ($addedAssets.Count -gt 0) -or ($removedAssets.Count -gt 0)
    }
}

function Set-AlmDeploymentAssetsAndHooksInFile {
    <#
    .SYNOPSIS
        Writes the assets and hooks values to alm-config.psd1.
    .DESCRIPTION
        Replaces only the assets and hooks values, or inserts them when missing, using
        Set-AlmConfigSetupSettingsInFile so unrelated text and comments remain. Setup
        does not validate here; call Get-SetupDeploymentAssetAndHookIssue first.
        Returns whether the file text changed.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update deployment assets and hooks')) {
        return $false
    }

    $hooks = [ordered]@{}
    foreach ($stage in $Configuration.Hooks.Keys) {
        $hooks[[string]$stage] = @($Configuration.Hooks[$stage])
    }

    return Set-AlmConfigSetupSettingsInFile -ConfigPath $ConfigPath -Settings @{
        assets = @($Configuration.Assets)
        hooks  = $hooks
    }
}
