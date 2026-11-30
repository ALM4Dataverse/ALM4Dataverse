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

    return [string[]]@(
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
    if ($relativePath -match '^\[alm\]') {
        if (-not $AllowAlmPlaceholder) {
            return 'The [alm] placeholder is supported only for hook scripts.'
        }
        if ($relativePath -eq '[alm]') {
            return 'The path must name a file or folder after [alm].'
        }
        if ($relativePath -notmatch '^\[alm\]/') {
            return 'The [alm] placeholder must be the first path segment, for example [alm]/custom-hooks/script.ps1.'
        }
        $relativePath = $relativePath.Substring('[alm]/'.Length)
        if ([string]::IsNullOrWhiteSpace($relativePath)) {
            return 'The path must name a file or folder after [alm].'
        }
    }
    elseif ($relativePath -match '\[alm\]') {
        return 'The [alm] placeholder must be the first path segment, for example [alm]/custom-hooks/script.ps1.'
    }

    $relativePath = $relativePath.TrimEnd('/')
    if ([string]::IsNullOrWhiteSpace($relativePath)) {
        return 'The path is empty.'
    }
    if ($relativePath.StartsWith('/') -or [System.IO.Path]::IsPathRooted($relativePath) -or $relativePath -match '^[A-Za-z]:') {
        return 'The path must be relative to the repository root.'
    }
    $segments = @($relativePath.Split('/'))
    if (@($segments | Where-Object { $_ -eq '..' }).Count -gt 0) {
        return 'The path must not contain ".." segments.'
    }
    if (@($segments | Where-Object { $_ -eq '.' }).Count -gt 0) {
        return 'The path must not contain "." segments.'
    }
    if (@($segments | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
        return 'The path must not contain empty segments.'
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
        $normalizedAsset = ([string]$asset).Trim().Replace('\', '/').TrimEnd('/')
        $normalizedAssets += $normalizedAsset
        if (-not (Test-Path -LiteralPath (Join-Path $RepositoryRoot $normalizedAsset))) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Asset'; Stage = ''; Path = $asset; Message = 'The asset path does not exist in the repository.' })
        }
    }

    foreach ($stage in @($Configuration.Hooks.Keys)) {
        if ($stage -notin $knownStages) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Hook'; Stage = $stage; Path = ''; Message = "Unknown hook stage '$stage'. The runtime does not invoke it; remove the stage or correct its name." })
            continue
        }

        foreach ($hook in @($Configuration.Hooks[$stage])) {
            $isAlmHook = ([string]$hook).Trim().Replace('\', '/').StartsWith('[alm]/', [System.StringComparison]::OrdinalIgnoreCase)
            $pathError = Get-SetupDeploymentRepositoryPathError -Path $hook -AllowAlmPlaceholder
            if ($pathError) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Hook'; Stage = $stage; Path = [string]$hook; Message = $pathError })
                continue
            }
            if ($isAlmHook) {
                continue
            }

            $normalizedHook = ([string]$hook).Trim().Replace('\', '/').TrimEnd('/')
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
        Set-AlmConfigSetupSettingsInFile so unrelated text and comments remain. A missing
        file requires CreateIfMissing and uses TemplatePath when supplied. Setup does not
        validate here; call Get-SetupDeploymentAssetAndHookIssue first. Returns whether
        the file text changed.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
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
    } -CreateIfMissing:$CreateIfMissing -TemplatePath $TemplatePath
}

function Read-SetupDeploymentRepositoryPath {
    <#
    .SYNOPSIS
        Browses the application repository for a deployment asset or hook script.
    .DESCRIPTION
        Uses the shared repository browser so files added on disk while setup is open can
        be selected after a refresh. Returns null when the user goes back. The chosen path
        is validated before it is returned; hook callers pass -RequireFile.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][string]$RepositoryBranch = '',
        [Parameter()][switch]$RequireFile,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    while ($true) {
        $selection = Select-SetupRepositoryPath `
            -RepositoryRoot $RepositoryRoot `
            -Title $Title `
            -AllowFiles `
            -RepositoryBranch $RepositoryBranch `
            -HelpDocRelativePath $HelpDocRelativePath `
            -HelpRef $HelpRef
        if ($null -eq $selection) {
            return $null
        }

        $pathError = Get-SetupDeploymentRepositoryPathError -Path $selection
        if ($pathError) {
            Write-Host $pathError -ForegroundColor Yellow
            continue
        }

        $normalizedPath = $selection.Trim().Replace('\', '/').TrimEnd('/')
        $fullPath = Join-Path $RepositoryRoot $normalizedPath
        if (-not (Test-Path -LiteralPath $fullPath)) {
            Write-Host "Path '$normalizedPath' does not exist in the repository." -ForegroundColor Yellow
            continue
        }
        if ($RequireFile -and -not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
            Write-Host "Select a file, not a folder, for '$normalizedPath'." -ForegroundColor Yellow
            continue
        }
        return $normalizedPath
    }
}

function Read-SetupDeploymentHookScriptPath {
    <#
    .SYNOPSIS
        Chooses a hook script from the application repository or a shared [alm] path.
    .DESCRIPTION
        Repository scripts are browsed and must be files. The [alm] option accepts a
        typed path because the ALM4Dataverse checkout is not available to the repository
        browser; setup validates its syntax and packaging rules but not its existence.
        Returns null when the user goes back.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Stage,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][string]$RepositoryBranch = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $browse = 'Browse repository files'
    $shared = 'Use a shared [alm] script'
    $back = 'Back to hook stage'
    $selection = Select-FromMenu `
        -Title "Choose a $Stage script" `
        -Items @($browse, $shared, $back) `
        -PromptGuidanceLines @(
            'Choose a script already in the application repository, or use a script provided by the ALM4Dataverse checkout.',
            'A hook path does not package its script. Add the script or a folder containing it to assets or data.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection -or $selection -eq 2) {
        return $null
    }
    if ($selection -eq 0) {
        return Read-SetupDeploymentRepositoryPath `
            -RepositoryRoot $RepositoryRoot `
            -Title "Choose a $Stage script" `
            -RepositoryBranch $RepositoryBranch `
            -RequireFile `
            -HelpDocRelativePath $HelpDocRelativePath `
            -HelpRef $HelpRef
    }

    while ($true) {
        $typedPath = Read-TextWithDefault `
            -Prompt 'Shared [alm] script path' `
            -PromptGuidanceLines @(
                'Enter a path such as [alm]/custom-hooks/script.ps1. Use forward slashes; the path must start with [alm]/ and cannot contain .., wildcards or an absolute path.',
                'The ALM4Dataverse checkout provides the file at build and deployment time.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $typedPath) {
            return $null
        }

        $normalizedPath = $typedPath.Trim().Replace('\', '/')
        $pathError = Get-SetupDeploymentRepositoryPathError -Path $normalizedPath -AllowAlmPlaceholder
        if ($pathError) {
            Write-Host $pathError -ForegroundColor Yellow
            continue
        }
        return $normalizedPath
    }
}

function Show-SetupDeploymentAssetAndHookTable {
    <#
    .SYNOPSIS
        Displays the configured assets and hook stages above the editor menu.
    .DESCRIPTION
        The browser prompt receives the same rows as the console table so both interfaces
        show the current assets and every configured stage with its scripts and status.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowEmptyCollection()][object[]]$Issues = @()
    )

    $knownStages = @(Get-SetupDeploymentHookStageName)
    $rows = [System.Collections.Generic.List[object]]::new()
    $assets = @($Configuration.Assets)
    if ($assets.Count -gt 0) {
        $assetStatus = if (@($Issues | Where-Object { $_.Area -eq 'Asset' -and $_.Severity -eq 'Error' }).Count -gt 0) { 'Error' } else { 'Ready' }
        $rows.Add(@('Assets', ($assets -join ', '), $assetStatus))
    }
    foreach ($stage in @($Configuration.Hooks.Keys)) {
        $scripts = @($Configuration.Hooks[$stage])
        if ($scripts.Count -eq 0) {
            continue
        }
        $stageStatus = if ($stage -notin $knownStages) {
            'Unsupported'
        }
        elseif (@($Issues | Where-Object { $_.Area -eq 'Hook' -and $_.Stage -eq $stage -and $_.Severity -eq 'Error' }).Count -gt 0) {
            'Error'
        }
        else {
            'Ready'
        }
        $rows.Add(@("Hook: $stage", ($scripts -join ', '), $stageStatus))
    }

    if ($null -ne (Get-SetupWebHost)) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = 'Deployment assets and hooks'
                columns = @('Item', 'Configured value', 'Status')
                rows    = @($rows)
            })
        return
    }

    Initialize-SpectreConsole
    if ($rows.Count -eq 0) {
        [Spectre.Console.AnsiConsole]::MarkupLine('[grey]No deployment assets or hook stages configured yet.[/]')
        return
    }
    $table = New-SpectreTable -Columns @('Item', 'Configured value', 'Status')
    foreach ($row in $rows) {
        Add-SpectreTableRow -Table $table -Cells $row
    }
    [Spectre.Console.AnsiConsole]::Write($table)
}

function Get-SetupDeploymentAssetAndHookSummary {
    <#
    .SYNOPSIS
        Summarizes configured assets and hook stages for the setup map.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Configuration)

    $assetCount = @($Configuration.Assets).Count
    $stages = @($Configuration.Hooks.Keys | Where-Object { @($Configuration.Hooks[$_]).Count -gt 0 })
    if ($assetCount -eq 0 -and $stages.Count -eq 0) {
        return 'Not configured'
    }

    $parts = [System.Collections.Generic.List[string]]::new()
    if ($assetCount -eq 1) { $parts.Add('1 asset') }
    elseif ($assetCount -gt 1) { $parts.Add("$assetCount assets") }
    if ($stages.Count -eq 1) { $parts.Add("1 hook stage: $($stages[0])") }
    elseif ($stages.Count -gt 1) { $parts.Add("$($stages.Count) hook stages: $($stages -join ', ')") }
    return ($parts -join '; ')
}

function Get-SetupDeploymentAssetAndHookMenuItems {
    <#
    .SYNOPSIS
        Creates selectable setup-map entries for configured assets and hook stages.
    .DESCRIPTION
        Lists the asset collection and each configured hook stage, then appends an add
        action. Selecting an entry opens its focused editor; the add action starts the
        editor at its main menu.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns selectable menu items for the configured assets and hooks collections.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$Configuration)

    $knownStages = @(Get-SetupDeploymentHookStageName)
    $menuItems = @()
    $assets = @($Configuration.Assets)
    if ($assets.Count -gt 0) {
        $menuItems += [pscustomobject]@{
            Label  = "Assets: $($assets -join ', ')"
            Depth  = 1
            Icon   = 'asset'
            Target = [pscustomobject]@{ Kind = 'Assets' }
        }
    }
    foreach ($stage in @($Configuration.Hooks.Keys)) {
        $scripts = @($Configuration.Hooks[$stage])
        if ($scripts.Count -eq 0) {
            continue
        }
        $isKnown = $stage -in $knownStages
        $menuItems += [pscustomobject]@{
            Label  = if ($isKnown) { "Hook ${stage}: $($scripts -join ', ')" } else { "Unsupported hook stage ${stage}: $($scripts -join ', ')" }
            Depth  = 1
            Icon   = if ($isKnown) { 'hook' } else { 'warning' }
            Target = [pscustomobject]@{ Kind = 'Hook'; Stage = [string]$stage }
        }
    }

    $menuItems += [pscustomobject]@{
        Label  = if ($assets.Count -gt 0 -or @($Configuration.Hooks.Keys).Count -gt 0) { 'Configure assets and hooks' } else { 'Add assets or hooks' }
        Depth  = 1
        Icon   = 'plus'
        Target = [pscustomobject]@{ Kind = 'Editor' }
    }
    return @($menuItems)
}

function Get-SetupDeploymentAssetAndHookWarning {
    <#
    .SYNOPSIS
        Returns the setup-map warning for unresolved asset or hook errors.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][string[]]$DataPath = @()
    )

    $errors = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $RepositoryRoot -Configuration $Configuration -DataPath $DataPath | Where-Object { $_.Severity -eq 'Error' })
    if ($errors.Count -eq 0) {
        return ''
    }
    return "Fix $($errors.Count) asset or hook issue(s) before applying: $($errors[0].Message)"
}

function Get-SetupDeploymentAssetAndHookEditResult {
    # Packages the editor result and compares it with the configuration the step opened.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Original,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowEmptyCollection()][object[]]$Issues = @()
    )

    $changes = Get-SetupDeploymentAssetAndHookChange -Current $Original -Proposed $Configuration
    return [pscustomobject]@{
        Configuration = $Configuration
        Changed       = [bool]$changes.HasChanges
        Issues        = @($Issues)
    }
}

function Select-SetupDeploymentScriptIndex {
    <#
    .SYNOPSIS
        Selects one script from a hook stage's ordered script list.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][string]$Stage,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Scripts,
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    if (@($Scripts).Count -eq 0) {
        return $null
    }
    return Select-FromMenu `
        -Title $Title `
        -Items @($Scripts) `
        -PromptGuidanceLines @("Hooks run in the listed order for stage '$Stage'.") `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
}

function Invoke-SetupDeploymentAssetsMenu {
    <#
    .SYNOPSIS
        Adds, removes or clears deployment asset paths.
    .PARAMETER SingleAction
        Returns after one add, remove or clear action so a setup-map subitem is a
        one-click edit instead of a nested menu.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][string]$RepositoryBranch = '',
        [Parameter()][switch]$SingleAction,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    while ($true) {
        $assets = @($Configuration.Assets)
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $items.Add('Add an asset'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        if ($assets.Count -gt 0) {
            $items.Add('Remove an asset'); $actions.Add([pscustomobject]@{ Kind = 'Remove' })
            $items.Add('Clear all assets'); $actions.Add([pscustomobject]@{ Kind = 'Clear' })
        }
        $items.Add('Back to assets and hooks'); $actions.Add([pscustomobject]@{ Kind = 'Back' })

        $selection = Select-FromMenu `
            -Title "Deployment assets ($($assets.Count) configured)" `
            -Items $items.ToArray() `
            -PromptGuidanceLines @(
                'Assets are repository files or folders copied verbatim into the build artifact.',
                'Folders configured in data are packaged automatically and do not need an asset entry.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) {
            return
        }

        switch ($actions[$selection].Kind) {
            'Add' {
                $path = Read-SetupDeploymentRepositoryPath `
                    -RepositoryRoot $RepositoryRoot `
                    -Title 'Choose an asset file or folder' `
                    -RepositoryBranch $RepositoryBranch `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if (-not $path) {
                    continue
                }
                if ($path -in @($Configuration.Assets)) {
                    Write-Host "Asset '$path' is already configured." -ForegroundColor Yellow
                    continue
                }
                $Configuration.Assets = @($Configuration.Assets) + @($path)
            }
            'Remove' {
                $removeSelection = Select-FromMenu `
                    -Title 'Remove an asset' `
                    -Items @($Configuration.Assets) `
                    -PreserveExistingContent `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $removeSelection) {
                    continue
                }
                $assetToRemove = [string]@($Configuration.Assets)[$removeSelection]
                if (-not (Read-YesNo -Prompt "Remove asset '$assetToRemove'?" -DefaultNo)) {
                    continue
                }
                $remaining = [System.Collections.Generic.List[string]]::new()
                for ($assetIndex = 0; $assetIndex -lt @($Configuration.Assets).Count; $assetIndex++) {
                    if ($assetIndex -ne $removeSelection) {
                        $remaining.Add([string]@($Configuration.Assets)[$assetIndex])
                    }
                }
                $Configuration.Assets = @($remaining)
            }
            'Clear' {
                if (Read-YesNo -Prompt 'Remove every configured asset?' -DefaultNo) {
                    $Configuration.Assets = @()
                }
            }
            'Back' { return }
        }
        if ($SingleAction) { return }
    }
}

function Invoke-SetupDeploymentHookStageMenu {
    <#
    .SYNOPSIS
        Adds, removes, reorders or clears the scripts for one hook stage.
    .PARAMETER SingleAction
        Returns after one change so a setup-map subitem is a one-click edit instead
        of a nested menu.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Stage,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][string]$RepositoryBranch = '',
        [Parameter()][switch]$SingleAction,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    while ($true) {
        $scripts = @()
        if ($Configuration.Hooks.Contains($Stage)) {
            $scripts = @($Configuration.Hooks[$Stage])
        }
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $items.Add('Add a script'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        if ($scripts.Count -gt 0) {
            $items.Add('Remove a script'); $actions.Add([pscustomobject]@{ Kind = 'Remove' })
        }
        if ($scripts.Count -gt 1) {
            $items.Add('Move a script up'); $actions.Add([pscustomobject]@{ Kind = 'MoveUp' })
            $items.Add('Move a script down'); $actions.Add([pscustomobject]@{ Kind = 'MoveDown' })
        }
        if ($scripts.Count -gt 0) {
            $items.Add('Clear all scripts'); $actions.Add([pscustomobject]@{ Kind = 'Clear' })
        }
        $items.Add('Back to assets and hooks'); $actions.Add([pscustomobject]@{ Kind = 'Back' })

        $selection = Select-FromMenu `
            -Title "Hook stage: $Stage" `
            -Items $items.ToArray() `
            -PromptGuidanceLines @(
                'Scripts run in the listed order at this lifecycle stage.',
                'A hook path does not package its script. Add the script or a folder containing it to assets or data.',
                'Hooks are trusted code. Review every script before it runs in a pipeline.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) {
            return
        }

        switch ($actions[$selection].Kind) {
            'Add' {
                $path = Read-SetupDeploymentHookScriptPath `
                    -Stage $Stage `
                    -RepositoryRoot $RepositoryRoot `
                    -RepositoryBranch $RepositoryBranch `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if (-not $path) {
                    continue
                }
                if ($path -in $scripts) {
                    Write-Host "Script '$path' is already configured for $Stage." -ForegroundColor Yellow
                    continue
                }
                $Configuration.Hooks[$Stage] = @($scripts) + @($path)
            }
            'Remove' {
                $scriptIndex = Select-SetupDeploymentScriptIndex `
                    -Stage $Stage `
                    -Scripts $scripts `
                    -Title "Remove a script from $Stage" `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if ($null -eq $scriptIndex) {
                    continue
                }
                if (-not (Read-YesNo -Prompt "Remove script '$($scripts[$scriptIndex])' from ${Stage}?" -DefaultNo)) {
                    continue
                }
                $remaining = @($scripts | Where-Object { $_ -ne $scripts[$scriptIndex] })
                if ($remaining.Count -gt 0) {
                    $Configuration.Hooks[$Stage] = $remaining
                }
                else {
                    $Configuration.Hooks.Remove($Stage)
                }
            }
            { $_ -in @('MoveUp', 'MoveDown') } {
                $scriptIndex = Select-SetupDeploymentScriptIndex `
                    -Stage $Stage `
                    -Scripts $scripts `
                    -Title "Move a script $(if ($actions[$selection].Kind -eq 'MoveUp') { 'up' } else { 'down' }) in $Stage" `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if ($null -eq $scriptIndex) {
                    continue
                }
                $targetIndex = if ($actions[$selection].Kind -eq 'MoveUp') { $scriptIndex - 1 } else { $scriptIndex + 1 }
                if ($targetIndex -lt 0 -or $targetIndex -ge $scripts.Count) {
                    $edge = if ($actions[$selection].Kind -eq 'MoveUp') { 'top' } else { 'bottom' }
                    Write-Host "That script is already at the $edge of this stage." -ForegroundColor Yellow
                    continue
                }
                $reordered = @($scripts)
                $movingScript = $reordered[$scriptIndex]
                $reordered[$scriptIndex] = $reordered[$targetIndex]
                $reordered[$targetIndex] = $movingScript
                $Configuration.Hooks[$Stage] = $reordered
            }
            'Clear' {
                if (Read-YesNo -Prompt "Remove every script from ${Stage}?" -DefaultNo) {
                    $Configuration.Hooks.Remove($Stage)
                }
            }
            'Back' { return }
        }
        if ($SingleAction) { return }
    }
}

function Invoke-SetupDeploymentAssetAndHookEditor {
    <#
    .SYNOPSIS
        Edits deployment assets and lifecycle hooks in guided setup.
    .DESCRIPTION
        Shows the configured assets and hook stages in a table, then one menu entry for the
        asset list and one per known hook stage. Hook scripts are selected from repository
        files or a shared [alm] path and are never edited inline. Returns the edited
        configuration with a Changed flag, or null when the user cancels the whole editor.
        Validation is shown on every redraw, and the caller must block apply while Error
        issues remain.
    .PARAMETER Configuration
        Object from Get-SetupDeploymentAssetAndHookConfiguration. Its Assets and Hooks are
        copied, so cancelling leaves the caller's values untouched.
    .PARAMETER DataPath
        Configured data folders. Hooks inside one count as packaged and do not need an
        asset entry.
    .PARAMETER InitialEditTarget
        A setup-map subitem target. Assets opens the asset menu, Hook opens the matching
        stage menu, and Editor starts at the main menu. After the focused action the editor
        returns its result so a step subitem is a one-click edit from the setup map.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowEmptyCollection()][string[]]$DataPath = @(),
        [Parameter()][string]$RepositoryBranch = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef,
        [Parameter()][AllowNull()][object]$InitialEditTarget
    )

    $original = [pscustomobject]@{
        Assets = @($Configuration.Assets)
        Hooks  = [ordered]@{}
    }
    foreach ($stage in $Configuration.Hooks.Keys) {
        $original.Hooks[[string]$stage] = @($Configuration.Hooks[$stage])
    }
    $current = [pscustomobject]@{
        Assets = @($original.Assets)
        Hooks  = [ordered]@{}
    }
    foreach ($stage in $original.Hooks.Keys) {
        $current.Hooks[[string]$stage] = @($original.Hooks[$stage])
    }
    $knownStages = @(Get-SetupDeploymentHookStageName)
    $pendingTarget = $InitialEditTarget

    while ($true) {
        $focusedAction = $null
        $focusedTargetKind = ''
        if ($null -ne $pendingTarget) {
            $focusedTargetKind = [string](Get-OptionalObjectPropertyValue -InputObject $pendingTarget -PropertyName 'Kind')
            $pendingTarget = $null
        }

        $issues = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $RepositoryRoot -Configuration $current -DataPath $DataPath)
        Write-Section `
            -Message 'Configure deployment assets and hooks' `
            -GuidanceLines @(
                'Assets are repository files or folders copied verbatim into the build artifact; keep credentials and environment-specific values out of them.',
                'Hooks run trusted source files at fixed lifecycle stages. Setup does not write their code; edit the files directly.'
            ) `
            -GuidanceDocRelativePath $HelpDocRelativePath `
            -GuidanceRef $HelpRef
        Show-SetupDeploymentAssetAndHookTable -Configuration $current -Issues $issues
        foreach ($issue in $issues) {
            $issueLabel = if ($issue.Stage) { "$($issue.Area) '$($issue.Stage)'" } else { [string]$issue.Area }
            $color = if ($issue.Severity -eq 'Error') { 'Red' } else { 'Yellow' }
            Write-Host "$($issue.Severity) ($issueLabel): $($issue.Message)" -ForegroundColor $color
        }
        if (@($issues | Where-Object { $_.Severity -eq 'Error' }).Count -gt 0) {
            Write-Host 'Fix the errors above before applying; setup will not publish invalid assets or hooks.' -ForegroundColor Yellow
        }
        Write-Host ''

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $items.Add("Edit assets ($(@($current.Assets).Count) configured)"); $actions.Add([pscustomobject]@{ Kind = 'Assets' })
        foreach ($stage in $knownStages) {
            $stageValue = if ($current.Hooks.Contains($stage) -and @($current.Hooks[$stage]).Count -gt 0) { @($current.Hooks[$stage]) -join ', ' } else { 'not set' }
            $items.Add("Edit hook stage: $stage ($stageValue)"); $actions.Add([pscustomobject]@{ Kind = 'Hook'; Stage = $stage })
        }
        $unknownStages = @($current.Hooks.Keys | Where-Object { $_ -notin $knownStages })
        if ($unknownStages.Count -gt 0) {
            $items.Add("Remove unsupported hook stage(s): $($unknownStages -join ', ')"); $actions.Add([pscustomobject]@{ Kind = 'RemoveUnsupported' })
        }
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })

        $action = $null
        if ($focusedTargetKind -in @('Assets', 'Hook')) {
            if ($focusedTargetKind -eq 'Assets') {
                $action = [pscustomobject]@{ Kind = 'Assets' }
            }
            else {
                $targetStage = [string](Get-OptionalObjectPropertyValue -InputObject $InitialEditTarget -PropertyName 'Stage')
                $action = [pscustomobject]@{ Kind = 'Hook'; Stage = $targetStage }
            }
            $focusedAction = $action
        }
        else {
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
        }

        switch ($action.Kind) {
            'Assets' {
                Invoke-SetupDeploymentAssetsMenu `
                    -RepositoryRoot $RepositoryRoot `
                    -Configuration $current `
                    -RepositoryBranch $RepositoryBranch `
                    -SingleAction:($null -ne $focusedAction) `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
            }
            'Hook' {
                Invoke-SetupDeploymentHookStageMenu `
                    -Stage $action.Stage `
                    -RepositoryRoot $RepositoryRoot `
                    -Configuration $current `
                    -RepositoryBranch $RepositoryBranch `
                    -SingleAction:($null -ne $focusedAction) `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
            }
            'RemoveUnsupported' {
                $unknownStages = @($current.Hooks.Keys | Where-Object { $_ -notin $knownStages })
                if ($unknownStages.Count -gt 0) {
                    $removeSelection = Select-FromMenu `
                        -Title 'Remove an unsupported hook stage' `
                        -Items $unknownStages `
                        -PromptGuidanceLines @('Unsupported stages are preserved until you remove them; the runtime never invokes them.') `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -ne $removeSelection) {
                        $stageToRemove = [string]$unknownStages[$removeSelection]
                        if (Read-YesNo -Prompt "Remove unsupported hook stage '$stageToRemove'?" -DefaultNo) {
                            $current.Hooks.Remove($stageToRemove)
                        }
                    }
                }
            }
            'Done' {
                $finalIssues = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $RepositoryRoot -Configuration $current -DataPath $DataPath)
                return Get-SetupDeploymentAssetAndHookEditResult -Original $original -Configuration $current -Issues $finalIssues
            }
        }

        if ($null -ne $focusedAction) {
            $finalIssues = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $RepositoryRoot -Configuration $current -DataPath $DataPath)
            return Get-SetupDeploymentAssetAndHookEditResult -Original $original -Configuration $current -Issues $finalIssues
        }
    }
}
