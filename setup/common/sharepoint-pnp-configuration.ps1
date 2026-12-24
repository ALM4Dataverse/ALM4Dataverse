function Get-SetupSharePointPnpConfiguration {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    $value = if ($null -ne $Config -and $Config.Contains('sharepointpnp')) { $Config['sharepointpnp'] } else { @{} }
    if ($value -isnot [System.Collections.IDictionary]) {
        throw 'sharepointpnp must be a hashtable.'
    }

    $defaultVariable = if ($value.Contains('siteUrlEnvironmentVariable') -and -not [string]::IsNullOrWhiteSpace([string]$value.siteUrlEnvironmentVariable)) {
        [string]$value.siteUrlEnvironmentVariable
    } else {
        'SHAREPOINT_SITE_URL'
    }
    $sets = [System.Collections.Generic.List[object]]::new()
    foreach ($set in @($(if ($value.Contains('sets')) { $value.sets } else { @() }))) {
        if ($set -isnot [System.Collections.IDictionary]) {
            throw 'Each sharepointpnp.sets entry must be a hashtable.'
        }
        $normalizedSet = [ordered]@{
                name = ([string](Get-OptionalObjectPropertyValue -InputObject $set -PropertyName 'name')).Trim()
                path = [string](Get-OptionalObjectPropertyValue -InputObject $set -PropertyName 'path')
                siteUrlEnvironmentVariable = [string](Get-OptionalObjectPropertyValue -InputObject $set -PropertyName 'siteUrlEnvironmentVariable')
                export = if ($set.Contains('export')) { $set.export } else { $true }
        }
        foreach ($key in $set.Keys) {
            if ([string]$key -notin @('name', 'path', 'siteUrlEnvironmentVariable', 'export')) {
                $normalizedSet[[string]$key] = $set[$key]
            }
        }
        $sets.Add($normalizedSet)
    }

    $configuration = [pscustomobject]@{
        SiteUrlEnvironmentVariable = $defaultVariable
        Sets = @($sets)
    }
    foreach ($key in $value.Keys) {
        if ([string]$key -notin @('siteUrlEnvironmentVariable', 'sets')) {
            Add-Member -InputObject $configuration -NotePropertyName ([string]$key) -NotePropertyValue $value[$key]
        }
    }
    return $configuration
}

function Test-SetupSharePointPnpConfiguration {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][string]$RepositoryRoot = ''
    )

    $issues = [System.Collections.Generic.List[object]]::new()
    if ([string]::IsNullOrWhiteSpace($Configuration.SiteUrlEnvironmentVariable)) {
        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = 'The default SharePoint site URL environment variable is required.' })
    } elseif ([string]$Configuration.SiteUrlEnvironmentVariable -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = 'The default SharePoint site URL environment variable name is invalid.' })
    }
    $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $exportPaths = @{}
    $comparisonRoot = if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
        [System.IO.Path]::GetFullPath((Get-Location).Path)
    } else {
        [System.IO.Path]::GetFullPath($RepositoryRoot)
    }
    $index = 0
    foreach ($set in @($Configuration.Sets)) {
        $index++
        if ([string]::IsNullOrWhiteSpace($set.name)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "PnP template set $index must have a name." })
        } elseif ($set.name -in @('.', '..') -or $set.name -match '[\\/:*?"<>|]') {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "PnP template set '$($set.name)' must be a safe filename-compatible name." })
        } elseif (-not $names.Add([string]$set.name)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "PnP template set name '$($set.name)' is duplicated." })
        }
        if ([string]::IsNullOrWhiteSpace($set.path)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "PnP template set '$($set.name)' must have a repository path." })
        } elseif ([System.IO.Path]::IsPathRooted([string]$set.path) -or
            [string]$set.path -match '^[\\/]' -or
            [string]$set.path -match '^[A-Za-z]:[\\/]') {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "PnP template set '$($set.name)' must use a repository-relative path." })
        } else {
            $fullPath = [System.IO.Path]::GetFullPath((Join-Path $comparisonRoot ([string]$set.path)))
            if (-not [string]::IsNullOrWhiteSpace($RepositoryRoot)) {
                $relativePath = [System.IO.Path]::GetRelativePath($comparisonRoot, $fullPath)
                if ([System.IO.Path]::IsPathRooted($relativePath) -or $relativePath -eq '..' -or $relativePath.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal)) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "PnP template set '$($set.name)' must use a repository-relative path." })
                }
            }
            if ($set.export -is [bool] -and $set.export) {
                $normalizedPath = [System.IO.Path]::TrimEndingDirectorySeparator($fullPath)
                if ($exportPaths.ContainsKey($normalizedPath)) {
                    $issues.Add([pscustomobject]@{
                            Severity = 'Error'
                            Message = "PnP export-enabled sets '$($exportPaths[$normalizedPath])' and '$($set.name)' share the same normalized path."
                        })
                } else {
                    $exportPaths[$normalizedPath] = [string]$set.name
                }
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($set.siteUrlEnvironmentVariable) -and
            [string]$set.siteUrlEnvironmentVariable -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "PnP template set '$($set.name)' has an invalid site URL environment variable name." })
        }
        if ($set.export -isnot [bool]) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "PnP template set '$($set.name)' export must be `$true or `$false." })
        }
    }
    return @($issues)
}

function Assert-SetupSharePointPnpConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $errors = @(Test-SetupSharePointPnpConfiguration -Configuration $Configuration -RepositoryRoot $RepositoryRoot | Where-Object Severity -eq 'Error')
    if ($errors.Count -gt 0) {
        throw "SharePoint PnP configuration is invalid: $($errors[0].Message)"
    }
}

function Get-SetupSharePointPnpSummary {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Configuration)

    $count = @($Configuration.Sets).Count
    if ($count -eq 0) { return 'Not configured' }
    return "$count template set(s); default URL variable $($Configuration.SiteUrlEnvironmentVariable)"
}

function ConvertTo-SetupSharePointPnpData {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)][pscustomobject]$Configuration)

    $data = [ordered]@{
        siteUrlEnvironmentVariable = [string]$Configuration.SiteUrlEnvironmentVariable
        sets = @(
            foreach ($set in @($Configuration.Sets)) {
                $item = [ordered]@{
                    name = [string]$set.name
                    path = [string]$set.path
                }
                if (-not [string]::IsNullOrWhiteSpace([string]$set.siteUrlEnvironmentVariable)) {
                    $item.siteUrlEnvironmentVariable = [string]$set.siteUrlEnvironmentVariable
                }
                if ($set.export -eq $false) {
                    $item.export = $false
                }
                foreach ($key in $set.Keys) {
                    if ([string]$key -notin @('name', 'path', 'siteUrlEnvironmentVariable', 'export')) {
                        $item[[string]$key] = $set[$key]
                    }
                }
                $item
            }
        )
    }
    foreach ($property in $Configuration.PSObject.Properties) {
        if ($property.Name -notin @('SiteUrlEnvironmentVariable', 'Sets')) {
            $data[$property.Name] = $property.Value
        }
    }
    return $data
}

function Get-SetupSharePointPnpMenuItems {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the selectable menu items for the template sets.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$Configuration)

    $items = @(
        [pscustomobject]@{
            Label = "Default site URL variable: $($Configuration.SiteUrlEnvironmentVariable)"
            Depth = 1
            Icon = 'settings'
            Target = [pscustomobject]@{ Kind = 'DefaultVariable' }
        }
    )
    $setIndex = 0
    foreach ($set in @($Configuration.Sets)) {
        $setIndex++
        $variable = if ([string]::IsNullOrWhiteSpace($set.siteUrlEnvironmentVariable)) { $Configuration.SiteUrlEnvironmentVariable } else { $set.siteUrlEnvironmentVariable }
        $items += [pscustomobject]@{
            Label = "Set $setIndex - $($set.name): $($set.path) [$variable; export $($set.export)]"
            Depth = 1
            Icon = 'package'
            Target = [pscustomobject]@{ Kind = 'Set'; Name = [string]$set.name; Index = $setIndex - 1 }
        }
    }
    $items += [pscustomobject]@{
        Label = 'Add template set'
        Depth = 1
        Icon = 'plus'
        Target = [pscustomobject]@{ Kind = 'Add' }
    }
    return @($items)
}

function Invoke-SetupSharePointPnpEditor {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][AllowNull()][object]$InitialEditTarget,
        [Parameter()][string]$RepositoryRoot = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
        $RepositoryRoot = if ($script:SetupRepositoryRoot) { [string]$script:SetupRepositoryRoot } else { (Get-Location).Path }
    }
    $current = [pscustomobject]@{
        SiteUrlEnvironmentVariable = [string]$Configuration.SiteUrlEnvironmentVariable
        Sets = @(
            foreach ($set in @($Configuration.Sets)) {
                $copy = [ordered]@{}
                foreach ($key in $set.Keys) { $copy[[string]$key] = $set[$key] }
                $copy
            }
        )
    }
    foreach ($property in $Configuration.PSObject.Properties) {
        if ($property.Name -notin @('SiteUrlEnvironmentVariable', 'Sets')) {
            Add-Member -InputObject $current -NotePropertyName $property.Name -NotePropertyValue $property.Value
        }
    }
    $original = ConvertTo-Json $current -Depth 20 -Compress
    $target = $InitialEditTarget

    while ($true) {
        $issues = @(Test-SetupSharePointPnpConfiguration -Configuration $current)
        Write-Section -Message 'Configure SharePoint PnP templates' -GuidanceLines @(
            'Each template set is packaged by BUILD and applied by DEPLOY.',
            'Site URLs are never stored here; each set names the process environment variable that supplies its target URL.'
        ) -GuidanceDocRelativePath $HelpDocRelativePath -GuidanceRef $HelpRef
        foreach ($issue in $issues) { Write-Host $issue.Message -ForegroundColor Red }

        if ($null -ne $target) {
            $kind = [string](Get-OptionalObjectPropertyValue -InputObject $target -PropertyName 'Kind')
            $name = [string](Get-OptionalObjectPropertyValue -InputObject $target -PropertyName 'Name')
            $setIndex = Get-OptionalObjectPropertyValue -InputObject $target -PropertyName 'Index'
            $target = $null
            if ($kind -eq 'DefaultVariable') {
                $defaultVariable = Read-TextWithDefault -Prompt 'Default SharePoint site URL environment variable' -DefaultValue $current.SiteUrlEnvironmentVariable -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -ne $defaultVariable) {
                    $current.SiteUrlEnvironmentVariable = $defaultVariable
                }
                continue
            }
            if ($kind -eq 'Add') {
                $name = Read-TextWithDefault -Prompt 'Template set name' -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $path = Read-TextWithDefault -Prompt 'Repository-relative template set path' -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $variable = Read-TextWithDefault -Prompt 'Site URL environment variable override (leave empty for default)' -DefaultValue '' -AllowEmpty -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $export = Read-YesNo -Prompt 'Export this set during EXPORT?'
                if ([string]::IsNullOrWhiteSpace($name) -or $name -in @('.', '..') -or $name -match '[\\/:*?"<>|]' -or @($current.Sets | Where-Object { [string]$_.name -ieq $name }).Count -gt 0) {
                    Write-Host "Template set name '$name' is invalid or already used." -ForegroundColor Red
                    continue
                }
                $current.Sets += [ordered]@{ name = $name; path = $path; siteUrlEnvironmentVariable = $variable; export = $export }
                continue
            }
            if ($kind -eq 'Scaffold') {
                $name = Read-TextWithDefault -Prompt 'Template set name' -DefaultValue 'site' -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $path = Read-TextWithDefault -Prompt 'Repository-relative template set folder to create' -DefaultValue "sharepoint/$name" -PromptGuidanceLines @('Use a new folder. Existing files are never overwritten.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($name) -or [string]::IsNullOrWhiteSpace($path) -or @($current.Sets | Where-Object { [string]$_.name -ieq $name }).Count -gt 0) {
                    Write-Host "Template set name '$name' is invalid or already used." -ForegroundColor Red
                    continue
                }
                try {
                    $scaffold = New-SetupSharePointTemplateScaffold -RepositoryRoot $RepositoryRoot -ProjectPath $path -Name $name
                    $current.Sets += $scaffold.SharePointSet
                    Write-Host "Created $($scaffold.Created.Count) SharePoint template starter file(s) under '$($scaffold.ProjectPath)'." -ForegroundColor Green
                }
                catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
                continue
            }
            if ($kind -eq 'Set') {
                $set = if ($null -ne $setIndex -and [int]$setIndex -ge 0 -and [int]$setIndex -lt $current.Sets.Count) {
                    $current.Sets[[int]$setIndex]
                } else {
                    $null
                }
                if ($null -ne $set) {
                    while ($true) {
                        $fieldLabels = @('Name', 'Repository path', 'Site URL variable override', 'Export during EXPORT')
                        $effectiveVariable = if ([string]::IsNullOrWhiteSpace([string]$set.siteUrlEnvironmentVariable)) {
                            "Use default ($($current.SiteUrlEnvironmentVariable))"
                        } else {
                            [string]$set.siteUrlEnvironmentVariable
                        }
                        $fieldValues = @(
                            [string]$set.name
                            [string]$set.path
                            $effectiveVariable
                            [string]$(if ($set.export) { 'Yes' } else { 'No' })
                        )
                        $fieldItems = @(
                            for ($fieldIndex = 0; $fieldIndex -lt $fieldLabels.Count; $fieldIndex++) {
                                "$($fieldLabels[$fieldIndex]): $($fieldValues[$fieldIndex])"
                            }
                        ) + @('Remove template set', 'Done')
                        $fieldSelection = Select-FromMenu `
                            -Title "Edit template set '$($set.name)'" `
                            -Items $fieldItems `
                            -MenuSections @(
                                [pscustomobject]@{
                                    Title = 'Template set fields'
                                    StartIndex = 0
                                    ItemCount = $fieldLabels.Count
                                    Layout = 'Form'
                                    Columns = @('Field', 'Value')
                                    Rows = @(
                                        for ($fieldIndex = 0; $fieldIndex -lt $fieldLabels.Count; $fieldIndex++) {
                                            [pscustomobject]@{ Cells = @($fieldLabels[$fieldIndex], $fieldValues[$fieldIndex]) }
                                        }
                                    )
                                }
                                [pscustomobject]@{
                                    Title = 'More options'
                                    StartIndex = $fieldLabels.Count
                                    ItemCount = 2
                                    IsAction = $true
                                }
                            ) `
                            -PromptGuidanceLines @(
                                'The site URL itself is supplied by the named environment variable and is never stored here.'
                                'Clear the set-specific variable override to use the default variable.'
                            ) `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ($null -eq $fieldSelection -or $fieldSelection -eq 5) { break }
                        if ($fieldSelection -eq 4) {
                            if (Read-YesNo -Prompt "Remove template set '$($set.name)'?" -DefaultNo) {
                                $current.Sets = @(
                                    for ($candidateIndex = 0; $candidateIndex -lt $current.Sets.Count; $candidateIndex++) {
                                        if ($candidateIndex -ne [int]$setIndex) { $current.Sets[$candidateIndex] }
                                    }
                                )
                                break
                            }
                            continue
                        }
                        switch ($fieldSelection) {
                            0 {
                                $requestedName = Read-TextWithDefault -Prompt 'Template set name' -DefaultValue ([string]$set.name) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                                if ($null -eq $requestedName) { continue }
                                $invalidName = [string]::IsNullOrWhiteSpace($requestedName) -or
                                    $requestedName -in @('.', '..') -or
                                    $requestedName -match '[\\/:*?"<>|]'
                                if (-not $invalidName) {
                                    for ($candidateIndex = 0; $candidateIndex -lt $current.Sets.Count; $candidateIndex++) {
                                        if ($candidateIndex -ne [int]$setIndex -and [string]$current.Sets[$candidateIndex].name -ieq $requestedName) {
                                            $invalidName = $true
                                            break
                                        }
                                    }
                                }
                                if ($invalidName) {
                                    Write-Host "Template set name '$requestedName' is invalid or already used." -ForegroundColor Red
                                } else {
                                    $set.name = $requestedName
                                }
                            }
                            1 {
                                $path = Read-TextWithDefault -Prompt "Repository path for '$($set.name)'" -DefaultValue ([string]$set.path) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                                if ($null -ne $path) { $set.path = $path }
                            }
                            2 {
                                $variable = Read-TextWithDefault -Prompt "Site URL variable override for '$($set.name)' (Enter keeps current; type --clear-- to use default)" -DefaultValue ([string]$set.siteUrlEnvironmentVariable) -AllowEmpty -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                                if ($null -ne $variable) {
                                    $set.siteUrlEnvironmentVariable = if ($variable -eq '--clear--') { '' } else { $variable }
                                }
                            }
                            3 {
                                $set.export = if ($set.export) {
                                    Read-YesNo -Prompt "Export '$($set.name)' during EXPORT?"
                                } else {
                                    Read-YesNo -Prompt "Export '$($set.name)' during EXPORT?" -DefaultNo
                                }
                            }
                        }
                    }
                }
                continue
            }
        }

        $editorItems = [System.Collections.Generic.List[string]]::new()
        $editorActions = [System.Collections.Generic.List[object]]::new()
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $setRows = [System.Collections.Generic.List[object]]::new()
        $editorItems.Add("Default site URL variable: $($current.SiteUrlEnvironmentVariable)")
        $editorActions.Add([pscustomobject]@{ Kind = 'DefaultVariable' })
        $menuSections.Add([pscustomobject]@{
                Title = 'Default site setting'
                StartIndex = 0
                ItemCount = 1
                Layout = 'Form'
                Columns = @('Setting', 'Value')
                Rows = @([pscustomobject]@{
                        Cells = @('Default SharePoint site URL variable', $current.SiteUrlEnvironmentVariable)
                    })
            })
        $setStartIndex = $editorItems.Count
        for ($index = 0; $index -lt $current.Sets.Count; $index++) {
            $set = $current.Sets[$index]
            $effectiveVariable = if ([string]::IsNullOrWhiteSpace([string]$set.siteUrlEnvironmentVariable)) {
                [string]$current.SiteUrlEnvironmentVariable
            } else {
                [string]$set.siteUrlEnvironmentVariable
            }
            $editorItems.Add("Template set: $($set.name)")
            $editorActions.Add([pscustomobject]@{ Kind = 'Set'; Index = $index })
            $setRows.Add([pscustomobject]@{
                    Cells = @(
                        [string]($index + 1)
                        [string]$set.name
                        [string]$set.path
                        $effectiveVariable
                        [string]$(if ($set.export) { 'Yes' } else { 'No' })
                    )
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($setRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title = 'Configured template sets'
                    StartIndex = $setStartIndex
                    ItemCount = $setRows.Count
                    Columns = @('#', 'Set', 'Repository path', 'Site URL variable', 'Export')
                    Rows = $setRows.ToArray()
                })
        }
        $moreOptionsStartIndex = $editorItems.Count
        $editorItems.Add('Add template set')
        $editorActions.Add([pscustomobject]@{ Kind = 'Add' })
        $editorItems.Add('Scaffold template set')
        $editorActions.Add([pscustomobject]@{ Kind = 'Scaffold' })
        $editorItems.Add('Done')
        $editorActions.Add([pscustomobject]@{ Kind = 'Done' })
        $menuSections.Add([pscustomobject]@{
                Title = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount = 3
                IsAction = $true
            })

        $selection = Select-FromMenu `
            -Title 'SharePoint PnP templates' `
            -Items $editorItems.ToArray() `
            -MenuSections $menuSections.ToArray() `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) { break }
        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $selectedAction = $editorActions[$rowAction.Index]
            if ($selectedAction.Kind -ne 'Set' -or $rowAction.Action -ne 'Remove') {
                throw 'A SharePoint PnP table action did not target a configured template set.'
            }
            $setName = [string]$current.Sets[$selectedAction.Index].name
            if (Read-YesNo -Prompt "Remove template set '$setName'?" -DefaultNo) {
                $current.Sets = @(
                    for ($candidateIndex = 0; $candidateIndex -lt $current.Sets.Count; $candidateIndex++) {
                        if ($candidateIndex -ne [int]$selectedAction.Index) { $current.Sets[$candidateIndex] }
                    }
                )
            }
            continue
        }

        $menu = $editorActions[$selection]
        if ($menu.Kind -eq 'Done') { break }
        if ($menu.Kind -eq 'DefaultVariable') { $target = [pscustomobject]@{ Kind = 'DefaultVariable' }; continue }
        if ($menu.Kind -eq 'Add') { $target = [pscustomobject]@{ Kind = 'Add' }; continue }
        if ($menu.Kind -eq 'Scaffold') { $target = [pscustomobject]@{ Kind = 'Scaffold' }; continue }
        if ($menu.Kind -eq 'Set') { $target = [pscustomobject]@{ Kind = 'Set'; Index = $menu.Index }; continue }
    }

    return [pscustomobject]@{
        Configuration = $current
        Changed = ([string]$original -ne [string](ConvertTo-Json $current -Depth 20 -Compress))
        Issues = @(Test-SetupSharePointPnpConfiguration -Configuration $current)
    }
}
