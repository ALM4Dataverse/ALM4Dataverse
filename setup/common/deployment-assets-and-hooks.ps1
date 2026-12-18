function Get-SetupDeploymentHookStageName {
    <#
    .SYNOPSIS
        Returns the hook stages that the runtime invokes from alm-config.psd1 hooks.
    .DESCRIPTION
        Matches the hook names documented in docs/config/alm-config.md. Stages outside
        this list are preserved by setup but reported as unknown because the runtime
        never invokes them. postDeployVerification requires the deployment-assurance
        capability of the selected version profile.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    $stages = [System.Collections.Generic.List[string]]::new()
    foreach ($stage in @(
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
        )) {
        $stages.Add($stage)
    }
    if (Test-SetupVersionCapabilitySupported -Capability 'deployment-assurance') {
        $stages.Add('postDeployVerification')
    }
    return [string[]]$stages.ToArray()
}

function ConvertTo-SetupDeploymentHookEntryDetail {
    <#
    .SYNOPSIS
        Reads one hook entry path and optional skipWhenDataverseDisabled marker for setup.
    .DESCRIPTION
        Hook entries are script path strings or hashtables with a non-empty path and
        optional Boolean skipWhenDataverseDisabled. Setup reports malformed entries instead of
        treating a hashtable as a path string.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowNull()]$Entry
    )

    if ($Entry -is [string]) {
        $path = $Entry.Trim()
        return [pscustomobject]@{
            Path              = $path
            SkipWhenDataverseDisabled = $false
            Error             = if ([string]::IsNullOrWhiteSpace($path)) { 'The hook path is empty.' } else { '' }
        }
    }
    if ($Entry -is [System.Collections.IDictionary]) {
        $unknownProperties = @($Entry.Keys | Where-Object { [string]$_ -notin @('path', 'skipWhenDataverseDisabled') })
        if ($unknownProperties.Count -gt 0) {
            return [pscustomobject]@{
                Path              = if ($Entry.Contains('path')) { [string]$Entry['path'] } else { '' }
                SkipWhenDataverseDisabled = $false
                Error             = "Hook entry has unsupported properties: $($unknownProperties -join ', '). Supported properties: path, skipWhenDataverseDisabled."
            }
        }
        if (-not $Entry.Contains('path') -or $Entry['path'] -isnot [string] -or [string]::IsNullOrWhiteSpace($Entry['path'])) {
            return [pscustomobject]@{
                Path              = ''
                SkipWhenDataverseDisabled = $false
                Error             = 'Hook entry must specify a non-empty path.'
            }
        }
        $skipWhenDataverseDisabled = $false
        if ($Entry.Contains('skipWhenDataverseDisabled') -and $null -ne $Entry['skipWhenDataverseDisabled']) {
            if ($Entry['skipWhenDataverseDisabled'] -isnot [bool]) {
                return [pscustomobject]@{
                    Path              = ([string]$Entry['path']).Trim()
                    SkipWhenDataverseDisabled = $false
                    Error             = 'Hook entry skipWhenDataverseDisabled must be $true or $false.'
                }
            }
            $skipWhenDataverseDisabled = [bool]$Entry['skipWhenDataverseDisabled']
        }
        return [pscustomobject]@{
            Path              = ([string]$Entry['path']).Trim()
            SkipWhenDataverseDisabled = $skipWhenDataverseDisabled
            Error             = ''
        }
    }
    return [pscustomobject]@{
        Path              = ''
        SkipWhenDataverseDisabled = $false
        Error             = 'Hook entries must be a script path string or a hashtable with path and optional skipWhenDataverseDisabled.'
    }
}

function ConvertTo-SetupDeploymentHookEntryValue {
    <#
    .SYNOPSIS
        Builds the stored hook entry for a path and Dataverse skip marker.
    .DESCRIPTION
        Unmarked hooks stay plain path strings so existing configuration stays compact.
        Marked hooks use a hashtable with path and skipWhenDataverseDisabled = $true.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary], [string])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter()][switch]$SkipWhenDataverseDisabled
    )

    if ($SkipWhenDataverseDisabled) {
        return [ordered]@{
            path              = $Path
            skipWhenDataverseDisabled = $true
        }
    }
    return $Path
}

function Get-SetupDeploymentHookEntryDisplay {
    <#
    .SYNOPSIS
        Formats one hook entry for setup menus and summaries.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowNull()]$Entry)

    $detail = ConvertTo-SetupDeploymentHookEntryDetail -Entry $Entry
    if ($detail.Error -and [string]::IsNullOrWhiteSpace($detail.Path)) {
        return '[invalid hook entry]'
    }
    if ($detail.SkipWhenDataverseDisabled) {
        return "$($detail.Path) (skip when Dataverse is disabled)"
    }
    return $detail.Path
}

function Copy-SetupDeploymentHookEntry {
    # Copies one raw hook entry so cancelling the editor leaves the source untouched.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary], [object])]
    param([Parameter(Mandatory)][AllowNull()]$Entry)

    if ($Entry -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($key in $Entry.Keys) {
            $copy[[string]$key] = Copy-SetupDataValue -Value $Entry[$key]
        }
        return $copy
    }
    return $Entry
}

function Get-SetupDeploymentHookEntryComparisonKey {
    # Builds a stable key including unknown properties so edits are detected.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowNull()]$Entry)

    if ($Entry -is [System.Collections.IDictionary]) {
        $parts = @($Entry.Keys | Sort-Object | ForEach-Object { "$([string]$_)=$([string]$Entry[$_])" })
        return $parts -join ';'
    }
    return [string]$Entry
}

function Get-SetupDeploymentAssetAndHookConfiguration {
    <#
    .SYNOPSIS
        Reads the assets and hooks values from an imported alm-config.psd1 hashtable.
    .DESCRIPTION
        Returns every configured stage, including unknown ones, so that a later write
        can preserve values setup does not edit. Hook entries may be path strings or
        hashtables with a path and skipWhenDataverseDisabled marker. Missing keys return empty
        collections.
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
            $rawValue = $stage.Value
            $entries = if ($rawValue -is [string] -or $rawValue -is [System.Collections.IDictionary]) { @($rawValue) } else { @($rawValue) }
            $hooks[[string]$stage.Key] = @($entries | Where-Object { $null -ne $_ } | ForEach-Object { Copy-SetupDeploymentHookEntry -Entry $_ })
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
            $hookDetail = ConvertTo-SetupDeploymentHookEntryDetail -Entry $hook
            if ($hookDetail.Error) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Hook'; Stage = $stage; Path = [string]$hookDetail.Path; Message = $hookDetail.Error })
                continue
            }
            $hookPath = $hookDetail.Path
            $isAlmHook = $hookPath.Trim().Replace('\', '/').StartsWith('[alm]/', [System.StringComparison]::OrdinalIgnoreCase)
            $pathError = Get-SetupDeploymentRepositoryPathError -Path $hookPath -AllowAlmPlaceholder
            if ($pathError) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Hook'; Stage = $stage; Path = $hookPath; Message = $pathError })
                continue
            }
            if ($isAlmHook) {
                continue
            }

            $normalizedHook = $hookPath.Trim().Replace('\', '/').TrimEnd('/')
            $hookFile = Join-Path $RepositoryRoot $normalizedHook
            if (-not (Test-Path -LiteralPath $hookFile -PathType Leaf)) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Hook'; Stage = $stage; Path = $hookPath; Message = 'The hook script does not exist as a file in the repository.' })
            }

            $packagedBy = @(@($normalizedAssets) + $normalizedDataPaths | Where-Object {
                    $normalizedHook -eq $_ -or $normalizedHook.StartsWith("$_/", [System.StringComparison]::OrdinalIgnoreCase)
                })
            if ($packagedBy.Count -eq 0) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Hook'; Stage = $stage; Path = $hookPath; Message = 'The hook script is not packaged. Add it, or a folder containing it, to assets or data.' })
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
        $currentKey = @($currentHooks | ForEach-Object { Get-SetupDeploymentHookEntryComparisonKey -Entry $_ }) -join "`n"
        $proposedKey = @($proposedHooks | ForEach-Object { Get-SetupDeploymentHookEntryComparisonKey -Entry $_ }) -join "`n"
        $currentKey -cne $proposedKey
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
        [Parameter()][string[]]$UploadExtensions = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    while ($true) {
        $selection = Select-SetupRepositoryPath `
            -RepositoryRoot $RepositoryRoot `
            -Title $Title `
            -AllowFiles `
            -UploadExtensions $UploadExtensions `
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
        $displayScripts = @($scripts | ForEach-Object { Get-SetupDeploymentHookEntryDisplay -Entry $_ })
        $isKnown = $stage -in $knownStages
        $menuItems += [pscustomobject]@{
            Label  = if ($isKnown) { "Hook ${stage}: $($displayScripts -join ', ')" } else { "Unsupported hook stage ${stage}: $($displayScripts -join ', ')" }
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
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $assetRows = [System.Collections.Generic.List[object]]::new()
        $items.Add('Add an asset'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $menuSections.Add([pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true })
        $assetStartIndex = $items.Count
        foreach ($asset in $assets) {
            $items.Add([string]$asset)
            $actions.Add([pscustomobject]@{ Kind = 'Asset'; Index = $assetRows.Count })
            $assetRows.Add([pscustomobject]@{
                    Cells   = @([string]$asset)
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($assetRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Configured assets'
                    StartIndex = $assetStartIndex
                    ItemCount  = $assetRows.Count
                    Columns    = @('Repository path')
                    Rows       = $assetRows.ToArray()
                })
        }
        $moreOptionsStartIndex = $items.Count
        if ($assets.Count -gt 0) {
            $items.Add('Clear all assets'); $actions.Add([pscustomobject]@{ Kind = 'Clear' })
        }
        $items.Add('Back to assets and hooks'); $actions.Add([pscustomobject]@{ Kind = 'Back' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount  = $items.Count - $moreOptionsStartIndex
                IsAction   = $true
            })

        $selection = Select-FromMenu `
            -Title "Deployment assets ($($assets.Count) configured)" `
            -Items $items.ToArray() `
            -MenuSections $menuSections.ToArray() `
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

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        $assetIndex = -1
        $selectedAction = $null
        if ($null -ne $rowAction) {
            $selectedAction = $actions[$rowAction.Index]
            if ($selectedAction.Kind -ne 'Asset' -or $rowAction.Action -ne 'Remove') {
                throw 'An asset table action did not target a configured asset.'
            }
            $assetIndex = [int]$selectedAction.Index
            $selectedAction = [pscustomobject]@{ Kind = 'Remove' }
        }
        else {
            $selectedAction = $actions[$selection]
            if ($selectedAction.Kind -eq 'Asset') {
                $assetIndex = [int]$selectedAction.Index
                $assetToManage = [string]$assets[$assetIndex]
                $assetMenuItems = @('Edit asset path', 'Remove asset', 'Done')
                $assetMenuAction = Select-FromMenu `
                    -Title "Manage asset '$assetToManage'" `
                    -Items $assetMenuItems `
                    -ActionItems @('Done') `
                    -PromptGuidanceLines @('Update this repository path or remove it from the build assets.')
                if ($null -eq $assetMenuAction) { continue }
                $selectedAction = [pscustomobject]@{
                    Kind = switch ($assetMenuItems[$assetMenuAction]) {
                        'Edit asset path' { 'Edit' }
                        'Remove asset' { 'Remove' }
                        default { 'Done' }
                    }
                }
            }
        }

        switch ($selectedAction.Kind) {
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
            'Edit' {
                $oldPath = [string]$assets[$assetIndex]
                $path = Read-SetupDeploymentRepositoryPath `
                    -RepositoryRoot $RepositoryRoot `
                    -Title 'Choose the replacement asset file or folder' `
                    -RepositoryBranch $RepositoryBranch `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if (-not $path) { continue }
                if ($path -in @($assets | Where-Object { $_ -ne $oldPath })) {
                    Write-Host "Asset '$path' is already configured." -ForegroundColor Yellow
                    continue
                }
                $updatedAssets = @($assets)
                $updatedAssets[$assetIndex] = $path
                $Configuration.Assets = $updatedAssets
            }
            'Remove' {
                $assetToRemove = [string]$assets[$assetIndex]
                if (-not (Read-YesNo -Prompt "Remove asset '$assetToRemove'?" -DefaultNo)) {
                    continue
                }
                $remaining = [System.Collections.Generic.List[string]]::new()
                for ($index = 0; $index -lt $assets.Count; $index++) {
                    if ($index -ne $assetIndex) {
                        $remaining.Add([string]$assets[$index])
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
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $scriptRows = [System.Collections.Generic.List[object]]::new()
        $items.Add('Add a script'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $menuSections.Add([pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true })
        $scriptStartIndex = $items.Count
        for ($scriptIndex = 0; $scriptIndex -lt $scripts.Count; $scriptIndex++) {
            $scriptDetail = ConvertTo-SetupDeploymentHookEntryDetail -Entry $scripts[$scriptIndex]
            $scriptDisplay = Get-SetupDeploymentHookEntryDisplay -Entry $scripts[$scriptIndex]
            $items.Add($scriptDisplay)
            $actions.Add([pscustomobject]@{ Kind = 'Script'; Index = $scriptIndex })
            $scriptRows.Add([pscustomobject]@{
                    Cells   = @($scriptDetail.Path, $(if ($scriptDetail.SkipWhenDataverseDisabled) { 'Yes' } else { 'No' }))
                    Actions = @(
                        [pscustomobject]@{ Name = 'Remove' }
                        [pscustomobject]@{ Name = 'MoveUp'; Disabled = ($scriptIndex -eq 0) }
                        [pscustomobject]@{ Name = 'MoveDown'; Disabled = ($scriptIndex -eq ($scripts.Count - 1)) }
                    )
                })
        }
        if ($scriptRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Scripts in run order'
                    StartIndex = $scriptStartIndex
                    ItemCount  = $scriptRows.Count
                    Columns    = @('Repository path', 'Skipped without Dataverse')
                    Rows       = $scriptRows.ToArray()
                })
        }
        $moreOptionsStartIndex = $items.Count
        if ($scripts.Count -gt 0) {
            $items.Add('Clear all scripts'); $actions.Add([pscustomobject]@{ Kind = 'Clear' })
        }
        $items.Add('Back to assets and hooks'); $actions.Add([pscustomobject]@{ Kind = 'Back' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount  = $items.Count - $moreOptionsStartIndex
                IsAction   = $true
            })

        $selection = Select-FromMenu `
            -Title "Hook stage: $Stage" `
            -Items $items.ToArray() `
            -MenuSections $menuSections.ToArray() `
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

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        $scriptIndex = -1
        $selectedAction = $null
        if ($null -ne $rowAction) {
            $selectedAction = $actions[$rowAction.Index]
            if ($selectedAction.Kind -ne 'Script') {
                throw 'A hook table action did not target a configured script.'
            }
            $scriptIndex = [int]$selectedAction.Index
            $selectedAction = [pscustomobject]@{ Kind = $rowAction.Action }
        }
        else {
            $selectedAction = $actions[$selection]
            if ($selectedAction.Kind -eq 'Script') {
                $scriptIndex = [int]$selectedAction.Index
                $scriptDetail = ConvertTo-SetupDeploymentHookEntryDetail -Entry $scripts[$scriptIndex]
                $scriptMenuItems = @('Edit script path')
                if ($scriptIndex -gt 0) { $scriptMenuItems += 'Move script up' }
                if ($scriptIndex -lt ($scripts.Count - 1)) { $scriptMenuItems += 'Move script down' }
                $toggleLabel = if ($scriptDetail.SkipWhenDataverseDisabled) { 'Run when Dataverse is disabled' } else { 'Skip when Dataverse is disabled' }
                $scriptMenuItems += $toggleLabel
                $scriptMenuItems += @('Remove script', 'Done')
                $scriptMenuAction = Select-FromMenu `
                    -Title "Manage script '$($scriptDetail.Path)'" `
                    -Items $scriptMenuItems `
                    -ActionItems @('Done') `
                    -PromptGuidanceLines @("Scripts run in the listed order for stage '$Stage'.", 'Mark a script that depends on a Dataverse connection to skip it when requiresDataverse is $false.')
                if ($null -eq $scriptMenuAction) { continue }
                $selectedAction = [pscustomobject]@{
                    Kind = switch ($scriptMenuItems[$scriptMenuAction]) {
                        'Edit script path' { 'Edit' }
                        'Move script up' { 'MoveUp' }
                        'Move script down' { 'MoveDown' }
                        'Skip when Dataverse is disabled' { 'SetSkipWhenDataverseDisabled' }
                        'Run when Dataverse is disabled' { 'ClearSkipWhenDataverseDisabled' }
                        'Remove script' { 'Remove' }
                        default { 'Done' }
                    }
                }
            }
        }

        switch ($selectedAction.Kind) {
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
                $existingPaths = @($scripts | ForEach-Object { (ConvertTo-SetupDeploymentHookEntryDetail -Entry $_).Path })
                if ($path -in $existingPaths) {
                    Write-Host "Script '$path' is already configured for $Stage." -ForegroundColor Yellow
                    continue
                }
                $Configuration.Hooks[$Stage] = @($scripts) + @((ConvertTo-SetupDeploymentHookEntryValue -Path $path))
            }
            'Edit' {
                $oldDetail = ConvertTo-SetupDeploymentHookEntryDetail -Entry $scripts[$scriptIndex]
                $oldPath = $oldDetail.Path
                $path = Read-SetupDeploymentHookScriptPath `
                    -Stage $Stage `
                    -RepositoryRoot $RepositoryRoot `
                    -RepositoryBranch $RepositoryBranch `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                if (-not $path) { continue }
                $otherPaths = @(
                    for ($candidateIndex = 0; $candidateIndex -lt $scripts.Count; $candidateIndex++) {
                        if ($candidateIndex -ne $scriptIndex) { (ConvertTo-SetupDeploymentHookEntryDetail -Entry $scripts[$candidateIndex]).Path }
                    }
                )
                if ($path -in $otherPaths -and $path -ne $oldPath) {
                    Write-Host "Script '$path' is already configured for $Stage." -ForegroundColor Yellow
                    continue
                }
                $updatedScripts = @($scripts)
                $updatedScripts[$scriptIndex] = ConvertTo-SetupDeploymentHookEntryValue -Path $path -SkipWhenDataverseDisabled:$oldDetail.SkipWhenDataverseDisabled
                $Configuration.Hooks[$Stage] = $updatedScripts
            }
            'SetSkipWhenDataverseDisabled' {
                $scriptDetail = ConvertTo-SetupDeploymentHookEntryDetail -Entry $scripts[$scriptIndex]
                $updatedScripts = @($scripts)
                $updatedScripts[$scriptIndex] = ConvertTo-SetupDeploymentHookEntryValue -Path $scriptDetail.Path -SkipWhenDataverseDisabled
                $Configuration.Hooks[$Stage] = $updatedScripts
            }
            'ClearSkipWhenDataverseDisabled' {
                $scriptDetail = ConvertTo-SetupDeploymentHookEntryDetail -Entry $scripts[$scriptIndex]
                $updatedScripts = @($scripts)
                $updatedScripts[$scriptIndex] = ConvertTo-SetupDeploymentHookEntryValue -Path $scriptDetail.Path
                $Configuration.Hooks[$Stage] = $updatedScripts
            }
            'Remove' {
                $scriptDetail = ConvertTo-SetupDeploymentHookEntryDetail -Entry $scripts[$scriptIndex]
                if (-not (Read-YesNo -Prompt "Remove script '$($scriptDetail.Path)' from ${Stage}?" -DefaultNo)) {
                    continue
                }
                $remaining = @(
                    for ($index = 0; $index -lt $scripts.Count; $index++) {
                        if ($index -ne $scriptIndex) { $scripts[$index] }
                    }
                )
                if ($remaining.Count -gt 0) {
                    $Configuration.Hooks[$Stage] = $remaining
                }
                else {
                    $Configuration.Hooks.Remove($Stage)
                }
            }
            { $_ -in @('MoveUp', 'MoveDown') } {
                $targetIndex = if ($selectedAction.Kind -eq 'MoveUp') { $scriptIndex - 1 } else { $scriptIndex + 1 }
                if ($targetIndex -lt 0 -or $targetIndex -ge $scripts.Count) {
                    $edge = if ($selectedAction.Kind -eq 'MoveUp') { 'top' } else { 'bottom' }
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
        Shows configured assets and hook stages in a selectable table with direct removal
        for unsupported stages. Selecting an asset or supported hook-stage row opens its
        focused editor. Hook scripts are selected from repository files or a shared [alm]
        path and are never edited inline. Returns the edited configuration with a Changed
        flag, or null when the user cancels the whole editor. Validation is shown on every
        redraw, and the caller must block apply while Error issues remain.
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
        $original.Hooks[[string]$stage] = @($Configuration.Hooks[$stage] | ForEach-Object { Copy-SetupDeploymentHookEntry -Entry $_ })
    }
    $current = [pscustomobject]@{
        Assets = @($original.Assets)
        Hooks  = [ordered]@{}
    }
    foreach ($stage in $original.Hooks.Keys) {
        $current.Hooks[[string]$stage] = @($original.Hooks[$stage] | ForEach-Object { Copy-SetupDeploymentHookEntry -Entry $_ })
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
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $configurationRows = [System.Collections.Generic.List[object]]::new()
        $assetCount = @($current.Assets).Count
        $assetStatus = if ($assetCount -eq 0) {
            'Not configured'
        }
        elseif (@($issues | Where-Object { $_.Area -eq 'Asset' -and $_.Severity -eq 'Error' }).Count -gt 0) {
            'Error'
        }
        else {
            'Ready'
        }
        $assetValue = if ($assetCount -gt 0) { @($current.Assets) -join ', ' } else { 'No assets configured' }
        $items.Add('Deployment assets'); $actions.Add([pscustomobject]@{ Kind = 'Assets' })
        $configurationRows.Add([pscustomobject]@{
                Cells = @('Assets', $assetValue, $assetStatus)
            })
        foreach ($stage in $knownStages) {
            $stageScripts = if ($current.Hooks.Contains($stage)) { @($current.Hooks[$stage]) } else { @() }
            $stageIssues = @($issues | Where-Object { $_.Area -eq 'Hook' -and $_.Stage -eq $stage -and $_.Severity -eq 'Error' })
            $stageStatus = if (@($stageIssues).Count -gt 0) { 'Error' } elseif (@($stageScripts).Count -gt 0) { 'Ready' } else { 'Not configured' }
            $stageValue = if (@($stageScripts).Count -gt 0) {
                @($stageScripts | ForEach-Object { Get-SetupDeploymentHookEntryDisplay -Entry $_ }) -join ', '
            }
            else { 'No scripts configured' }
            $items.Add("Hook stage: $stage"); $actions.Add([pscustomobject]@{ Kind = 'Hook'; Stage = $stage })
            $configurationRows.Add([pscustomobject]@{
                    Cells = @("Hook: $stage", $stageValue, $stageStatus)
                })
        }
        $menuSections.Add([pscustomobject]@{
                Title      = 'Configured assets and supported hook stages'
                StartIndex = 0
                ItemCount  = $items.Count
                Columns    = @('Item', 'Configured value', 'Status')
                Rows       = $configurationRows.ToArray()
        })
        $unknownStages = @($current.Hooks.Keys | Where-Object { $_ -notin $knownStages } | Sort-Object)
        foreach ($stage in $unknownStages) {
            $stageScripts = @($current.Hooks[$stage] | ForEach-Object { Get-SetupDeploymentHookEntryDisplay -Entry $_ }) -join ', '
            $items.Add([string]$stage)
            $actions.Add([pscustomobject]@{ Kind = 'UnsupportedStage'; Stage = [string]$stage })
            $configurationRows.Add([pscustomobject]@{
                    Cells   = @("Hook: $stage", $(if ($stageScripts) { $stageScripts } else { 'No scripts configured' }), 'Unsupported')
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($unknownStages.Count -gt 0) {
            $knownStageCount = $menuSections[0].ItemCount
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Unsupported hook stages'
                    StartIndex = $knownStageCount
                    ItemCount  = $unknownStages.Count
                    Columns    = @('Item', 'Configured value', 'Status')
                    Rows       = @($configurationRows | Select-Object -Skip $knownStageCount)
                })
        }
        $moreOptionsStartIndex = $items.Count
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount  = 1
                IsAction   = $true
            })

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
                -MenuSections $menuSections.ToArray() `
                -PreserveExistingContent `
                -SkipPromptGuidance
            if ($null -eq $selection) {
                return $null
            }
            $rowAction = Get-SetupMenuRowAction -Selection $selection
            if ($null -ne $rowAction) {
                $selectedAction = $actions[$rowAction.Index]
                if ($selectedAction.Kind -ne 'UnsupportedStage' -or $rowAction.Action -ne 'Remove') {
                    throw 'A hook-stage table action did not target an unsupported stage.'
                }
                $action = [pscustomobject]@{ Kind = 'RemoveUnsupported'; Stage = $selectedAction.Stage }
            }
            else {
                $action = $actions[$selection]
                if ($action.Kind -eq 'UnsupportedStage') {
                    $stageMenuItems = @('Remove unsupported hook stage', 'Done')
                    $stageMenuSelection = Select-FromMenu `
                        -Title "Manage unsupported hook stage '$($action.Stage)'" `
                        -Items $stageMenuItems `
                        -ActionItems @('Done') `
                        -PromptGuidanceLines @('The runtime never invokes unsupported hook stages.')
                    if ($null -eq $stageMenuSelection) { continue }
                    if ($stageMenuSelection -eq 0) {
                        $action = [pscustomobject]@{ Kind = 'RemoveUnsupported'; Stage = $action.Stage }
                    }
                    else {
                        $action = [pscustomobject]@{ Kind = 'NoOp' }
                    }
                }
            }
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
                $stageToRemove = [string]$action.Stage
                if (-not $current.Hooks.Contains($stageToRemove)) {
                    Write-Host "Unsupported hook stage '$stageToRemove' is no longer configured." -ForegroundColor Yellow
                    continue
                }
                if (Read-YesNo -Prompt "Remove unsupported hook stage '$stageToRemove'?" -DefaultNo) {
                    $current.Hooks.Remove($stageToRemove)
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
