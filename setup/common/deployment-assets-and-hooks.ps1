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

function Get-SetupDeploymentRepositoryFile {
    <#
    .SYNOPSIS
        Lists the files in the application repository for the deployment path picker.
    .DESCRIPTION
        Uses git ls-files so ignored build output is excluded. Returns an empty array when
        the folder is not a git work tree, and the editor then falls back to typed paths.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$RepositoryRoot)

    if (-not (Test-Path -LiteralPath (Join-Path $RepositoryRoot '.git'))) {
        return @()
    }
    $files = & git -C $RepositoryRoot ls-files 2>$null
    if ($LASTEXITCODE -ne 0) {
        return @()
    }
    return @($files | Where-Object { $_ -and $_ -notmatch '^\.github/' -and $_ -notmatch '^\.azuredevops/' } | Sort-Object)
}

function Read-SetupDeploymentRepositoryPath {
    <#
    .SYNOPSIS
        Prompts for a repository-relative path, offering the repository files as choices.
    .DESCRIPTION
        Returns the chosen path, or null when the user keeps the current value. Typed paths
        are accepted even when they are not in the listing, so files the user is about to
        commit can be selected. Validation happens in the caller.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][string]$CurrentValue = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $files = @(Get-SetupDeploymentRepositoryFile -RepositoryRoot $RepositoryRoot)
    $typed = 'Type a path'
    $keep = 'Keep current value'
    $items = [System.Collections.Generic.List[string]]::new()
    $items.Add($keep)
    $items.Add($typed)
    foreach ($file in $files) { $items.Add($file) }

    $selection = Select-FromMenu `
        -Title $Title `
        -Items $items.ToArray() `
        -ActionItems @($keep) `
        -ActionSectionTitle '---' `
        -PreserveExistingContent `
        -SkipPromptGuidance
    if ($null -eq $selection -or $items[$selection] -eq $keep) {
        return $null
    }
    if ($items[$selection] -ne $typed) {
        return [string]$items[$selection]
    }
    return Read-TextWithDefault `
        -Prompt 'Repository-relative path' `
        -DefaultValue $CurrentValue `
        -PromptGuidanceLines @(
            'Use forward slashes. Paths are relative to the repository root and cannot contain .. or wildcards.',
            'Hook paths may start with [alm] to refer to the ALM4Dataverse checkout.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
}

function Invoke-SetupDeploymentAssetAndHookEditor {
    <#
    .SYNOPSIS
        Edits deployment assets and lifecycle hooks in guided setup.
    .DESCRIPTION
        Shows one menu entry for the asset list and one per hook stage. Each entry shows its
        current value. Hook scripts are selected from repository files and are never edited
        inline. Returns the edited configuration with a Changed flag, or null when the user
        cancels the whole editor. Validation is shown for the current configuration on
        every redraw, and the caller must block apply while Error issues remain.
    .PARAMETER Configuration
        Object from Get-SetupDeploymentAssetAndHookConfiguration. Its Assets and Hooks are
        copied, so cancelling leaves the caller's values untouched.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowEmptyCollection()][string[]]$DataPath = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $original = $Configuration
    $current = [pscustomobject]@{
        Assets = @($Configuration.Assets)
        Hooks  = [ordered]@{}
    }
    foreach ($stage in $Configuration.Hooks.Keys) {
        $current.Hooks[[string]$stage] = @($Configuration.Hooks[$stage])
    }
    $stages = @(Get-SetupDeploymentHookStageName)

    while ($true) {
        $issues = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $RepositoryRoot -Configuration $current -DataPath $DataPath)
        Write-Section `
            -Message 'Configure deployment assets and hooks' `
            -GuidanceLines @(
                'Assets are repository files or folders copied into the build artifact.',
                'Hooks run trusted source files at fixed lifecycle stages. Setup cannot write their code; edit the files directly.'
            ) `
            -GuidanceDocRelativePath $HelpDocRelativePath `
            -GuidanceRef $HelpRef
        Write-Host "Assets: $(@($current.Assets).Count)"
        foreach ($stage in $stages) {
            $count = if ($current.Hooks.Contains($stage)) { @($current.Hooks[$stage]).Count } else { 0 }
            if ($count -gt 0) { Write-Host "  $stage : $(@($current.Hooks[$stage]) -join ', ')" }
        }
        foreach ($issue in $issues) {
            Write-Host "$($issue.Severity): $($issue.Message)" -ForegroundColor Yellow
        }
        Write-Host ''

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $items.Add("Edit assets ($(@($current.Assets).Count) configured)"); $actions.Add([pscustomobject]@{ Kind = 'Assets' })
        foreach ($stage in $stages) {
            $stageValue = if ($current.Hooks.Contains($stage) -and @($current.Hooks[$stage]).Count -gt 0) { @($current.Hooks[$stage]) -join ', ' } else { 'not set' }
            $items.Add("Edit hook: $stage ($stageValue)"); $actions.Add([pscustomobject]@{ Kind = 'Hook'; Stage = $stage })
        }
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })

        $selection = Select-FromMenu `
            -Title 'Configure deployment assets and hooks' `
            -Items $items.ToArray() `
            -ActionItems @('Done') `
            -ActionSectionTitle '---' `
            -PreserveExistingContent `
            -SkipPromptGuidance
        if ($null -eq $selection) {
            return $null
        }

        $action = $actions[$selection]
        switch ($action.Kind) {
            'Assets' {
                $assetItems = [System.Collections.Generic.List[string]]::new()
                $assetItems.Add('Add an asset')
                $assetItems.Add('Remove an asset')
                $assetItems.Add('Clear all assets')
                $assetItems.Add('Back')
                $assetSelection = Select-FromMenu -Title 'Assets' -Items $assetItems.ToArray() -ActionItems @('Back') -ActionSectionTitle '---' -PreserveExistingContent -SkipPromptGuidance
                if ($null -eq $assetSelection) { continue }
                switch ($assetItems[$assetSelection]) {
                    'Add an asset' {
                        $path = Read-SetupDeploymentRepositoryPath -RepositoryRoot $RepositoryRoot -Title 'Choose an asset' -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                        if ($path -and $path -notin $current.Assets) { $current.Assets = @($current.Assets) + @($path) }
                    }
                    'Remove an asset' {
                        if (@($current.Assets).Count -gt 0) {
                            $removeSelection = Select-FromMenu -Title 'Remove an asset' -Items @($current.Assets) -ActionItems @() -PreserveExistingContent -SkipPromptGuidance
                            if ($null -ne $removeSelection) { $current.Assets = @(@($current.Assets) | Where-Object { $_ -ne $current.Assets[$removeSelection] }) }
                        }
                    }
                    'Clear all assets' { $current.Assets = @() }
                }
            }
            'Hook' {
                $stage = $action.Stage
                $existing = if ($current.Hooks.Contains($stage)) { @($current.Hooks[$stage]) } else { @() }
                $hookItems = @('Add a script', 'Remove a script', 'Clear all scripts', 'Back')
                $hookSelection = Select-FromMenu -Title "Hook: $stage" -Items $hookItems -ActionItems @('Back') -ActionSectionTitle '---' -PreserveExistingContent -SkipPromptGuidance
                if ($null -eq $hookSelection) { continue }
                switch ($hookItems[$hookSelection]) {
                    'Add a script' {
                        $path = Read-SetupDeploymentRepositoryPath -RepositoryRoot $RepositoryRoot -Title "Choose a $stage script" -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                        if ($path) { $current.Hooks[$stage] = @($existing) + @($path) }
                    }
                    'Remove a script' {
                        if ($existing.Count -gt 0) {
                            $removeSelection = Select-FromMenu -Title "Remove from $stage" -Items $existing -ActionItems @() -PreserveExistingContent -SkipPromptGuidance
                            if ($null -ne $removeSelection) {
                                $remaining = @($existing | Where-Object { $_ -ne $existing[$removeSelection] })
                                if ($remaining.Count -gt 0) { $current.Hooks[$stage] = $remaining } else { $current.Hooks.Remove($stage) }
                            }
                        }
                    }
                    'Clear all scripts' { $current.Hooks.Remove($stage) }
                }
            }
            'Done' {
                $changedAssets = Get-SetupDeploymentAssetAndHookChange -Current $original -Proposed $current
                return [pscustomobject]@{
                    Configuration = $current
                    Changed       = [bool]$changedAssets.HasChanges
                    Issues        = $issues
                }
            }
        }
    }
}
