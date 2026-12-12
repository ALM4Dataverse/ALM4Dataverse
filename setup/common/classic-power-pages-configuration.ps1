function Get-SetupClassicPowerPagesSiteConfiguration {
    <#
    .SYNOPSIS
        Reads the classicPowerPagesSites entries from an imported alm-config.psd1 hashtable.
    .DESCRIPTION
        Returns independent copies of every entry, including unknown keys, so a later
        write preserves values setup does not edit. A missing or non-array value returns
        an empty array.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    if ($null -eq $Config -or -not $Config.Contains('classicPowerPagesSites') -or $null -eq $Config['classicPowerPagesSites']) {
        return @()
    }
    $sites = [System.Collections.Generic.List[object]]::new()
    foreach ($site in @($Config['classicPowerPagesSites'])) {
        if ($site -is [System.Collections.IDictionary]) {
            $sites.Add((Copy-SetupDataValue -Value $site))
        }
    }
    return @($sites.ToArray())
}

function Get-SetupClassicPowerPagesSiteForPreservation {
    <#
    .SYNOPSIS
        Returns the classic site entries whose folders publication must preserve.
    .DESCRIPTION
        Publication resets the working tree, which would discard uncommitted site and
        deployment profile edits. The folders of the sites already in the repository's
        alm-config.psd1 are always preserved, together with the folders of the edited
        list when Site is supplied, so removing or relocating a site leaves its old
        folder alone. A null Site means the user did not change the sites, and
        publication then writes no classicPowerPagesSites key. An unreadable file
        contributes no existing sites rather than blocking publication.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Site
    )

    $existing = @()
    $configPath = Join-Path $RepositoryRoot 'alm-config.psd1'
    if (Test-Path -LiteralPath $configPath -PathType Leaf) {
        try {
            $existing = @(Get-SetupClassicPowerPagesSiteConfiguration -Config (Get-AlmConfigForSetup -ConfigPath $configPath))
        }
        catch {
            Write-Verbose "Could not read classic Power Pages sites from '$configPath': $($_.Exception.Message)"
        }
    }

    $seenPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $preserved = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in @($Site) + @($existing)) {
        if ($null -eq $entry) { continue }
        $path = ([string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'path')).Trim().Replace('\', '/').Trim('/')
        if ($seenPaths.Add($path)) { $preserved.Add($entry) }
    }
    return @($preserved.ToArray())
}

function Get-SetupClassicPowerPagesSiteDevEnvironmentUrl {
    # Prefers the DEV environment the solution step already used, then the first branch's DEV environment.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$SolutionData,
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$BranchState = @()
    )

    $url = [string](Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'EnvironmentUrl')
    if (-not [string]::IsNullOrWhiteSpace($url)) { return $url }
    foreach ($state in @($BranchState)) {
        $devEnvironment = Get-BranchSetupDevEnvironment -BranchState $state
        if ($null -ne $devEnvironment) {
            $url = [string](Get-OptionalObjectPropertyValue -InputObject $devEnvironment -PropertyName 'Url')
            if (-not [string]::IsNullOrWhiteSpace($url)) { return $url }
        }
    }
    return ''
}

function Get-SetupClassicPowerPagesEnvironmentName {
    <#
    .SYNOPSIS
        Lists the deployment environment names that a profile mapping can target.
    .DESCRIPTION
        Collects the distinct deployment environment short names across the supplied
        branch states, which are the same names DEPLOY uses to look up a mapping.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$BranchState = @())

    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($state in @($BranchState)) {
        foreach ($environment in @(Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'DeploymentEnvironments')) {
            $name = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
            if ([string]::IsNullOrWhiteSpace($name) -and $environment -is [string]) { $name = $environment }
            if (-not [string]::IsNullOrWhiteSpace($name) -and $name -notin $names) { $names.Add($name) }
        }
    }
    return [string[]]@($names.ToArray())
}

function Get-SetupClassicPowerPagesSiteIssue {
    <#
    .SYNOPSIS
        Validates classic Power Pages site entries against the repository.
    .DESCRIPTION
        Mirrors the runtime contract: names are required and unique, the path is a
        repository-relative folder that exists, websiteId is a GUID, modelVersion is 1 or 2
        and each deployment profile maps a non-empty environment name to a profile name that
        is a plain file stem (letters, digits, '.', '_' or '-'). Returns Error issues that block apply.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the issues found for a collection of sites.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Site = @()
    )

    $issues = [System.Collections.Generic.List[object]]::new()
    $seenNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $seenPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $index = 0
    foreach ($entry in @($Site)) {
        $index++
        $name = ([string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'name')).Trim()
        $label = if ([string]::IsNullOrWhiteSpace($name)) { "#$index" } else { $name }
        $add = { param($message) $issues.Add([pscustomobject]@{ Severity = 'Error'; Site = $label; Message = "Site '$label': $message" }) }

        if ([string]::IsNullOrWhiteSpace($name)) { & $add 'name is required.' }
        elseif (-not $seenNames.Add($name)) { & $add 'name must be unique.' }

        $path = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'path')
        $pathError = Get-SetupDeploymentRepositoryPathError -Path $path
        if ($pathError) { & $add "path is invalid. $pathError" }
        else {
            $normalizedPath = $path.Trim().Replace('\', '/').TrimEnd('/')
            if (-not (Test-Path -LiteralPath (Join-Path $RepositoryRoot $normalizedPath) -PathType Container)) {
                & $add "path '$path' is not a folder in the repository."
            }
            # The runtime rejects two sites that would download into the same folder.
            $resolvedPath = [System.IO.Path]::GetFullPath((Join-Path $RepositoryRoot $normalizedPath)).TrimEnd('\', '/')
            if (-not $seenPaths.Add($resolvedPath)) { & $add "path '$path' is already used by another site." }
        }

        $websiteId = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'websiteId')
        $parsedId = [guid]::Empty
        if (-not [guid]::TryParse($websiteId, [ref]$parsedId) -or $parsedId -eq [guid]::Empty) {
            & $add 'websiteId must be the GUID of the site in the DEV environment.'
        }

        $modelVersion = Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'modelVersion'
        if ($null -ne $modelVersion -and [string]$modelVersion -notin @('1', '2')) {
            & $add 'modelVersion must be 1 (standard data model) or 2 (enhanced data model).'
        }

        $profiles = Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'deploymentProfiles'
        if ($null -ne $profiles) {
            if ($profiles -isnot [System.Collections.IDictionary]) {
                & $add 'deploymentProfiles must map environment names to profile names.'
            }
            else {
                $siteFolder = if ($pathError) { '' } else { Join-Path $RepositoryRoot $path.Trim().Replace('\', '/').TrimEnd('/') }
                foreach ($key in $profiles.Keys) {
                    $profileName = ([string]$profiles[$key]).Trim()
                    # Same file-stem rule as the runtime, because the name becomes <name>.deployment.yml.
                    if ([string]::IsNullOrWhiteSpace([string]$key) -or $profileName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') {
                        & $add "deploymentProfiles entry '$key' needs a profile name made of letters, digits, '.', '_' or '-'."
                    }
                    # BUILD and DEPLOY throw when a mapped profile has no file, so catch it before publishing.
                    elseif ($siteFolder -and (Test-Path -LiteralPath $siteFolder -PathType Container) -and
                        -not (Test-Path -LiteralPath (Join-Path (Join-Path $siteFolder 'deployment-profiles') "$profileName.deployment.yml") -PathType Leaf)) {
                        & $add "deploymentProfiles entry '$key' maps to '$profileName', but deployment-profiles/$profileName.deployment.yml was not found in the site folder."
                    }
                }
            }
        }
    }
    return @($issues.ToArray())
}

function Get-SetupClassicPowerPagesSiteSummary {
    # Summarizes configured sites for the setup map.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Site = @())

    $count = @($Site).Count
    if ($count -eq 0) { return 'Not configured' }
    $names = @($Site | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') })
    return "$count site$(if ($count -ne 1) { 's' }): $($names -join ', ')"
}

function Get-SetupClassicPowerPagesSiteMenuItems {
    <#
    .SYNOPSIS
        Creates selectable setup-map entries for configured classic Power Pages sites.
    .DESCRIPTION
        Lists each site, then appends an add action. A site entry opens that site's
        editor; the add action starts a new-site prompt sequence.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns selectable menu items for the configured sites collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Site = @())

    $menuItems = @()
    foreach ($entry in @($Site)) {
        $name = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'name')
        $path = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'path')
        $menuItems += [pscustomobject]@{
            Label  = "Site: $name ($path)"
            Depth  = 1
            Icon   = 'codesite'
            Target = [pscustomobject]@{ Kind = 'Site'; Name = $name }
        }
    }
    $menuItems += [pscustomobject]@{
        Label  = 'Add a classic Power Pages site'
        Depth  = 1
        Icon   = 'plus'
        Target = [pscustomobject]@{ Kind = 'Add' }
    }
    return @($menuItems)
}

function Get-SetupClassicPowerPagesSiteWarning {
    # Returns the setup-map warning for unresolved site errors, or an empty string.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Site = @()
    )

    $errors = @(Get-SetupClassicPowerPagesSiteIssue -RepositoryRoot $RepositoryRoot -Site $Site | Where-Object { $_.Severity -eq 'Error' })
    if ($errors.Count -eq 0) { return '' }
    return "Fix $($errors.Count) classic Power Pages site issue(s) before applying: $($errors[0].Message)"
}

function Set-AlmClassicPowerPagesSitesInFile {
    <#
    .SYNOPSIS
        Writes the classicPowerPagesSites value to alm-config.psd1.
    .DESCRIPTION
        Replaces or inserts the root value through Set-AlmConfigSetupSettingsInFile so
        unrelated text and comments remain. An empty list removes the key. Entries are
        written as supplied, so unknown keys read by Get-SetupClassicPowerPagesSiteConfiguration
        survive. Setup does not validate here; call Get-SetupClassicPowerPagesSiteIssue
        first. Returns whether the file text changed.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Site = @(),
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update classic Power Pages sites')) { return $false }

    $sites = @($Site | Where-Object { $null -ne $_ })
    if ($sites.Count -eq 0) {
        return Set-AlmConfigSetupSettingsInFile -ConfigPath $ConfigPath -Settings @{} -RemoveSetting @('classicPowerPagesSites') -CreateIfMissing:$CreateIfMissing -TemplatePath $TemplatePath
    }
    return Set-AlmConfigSetupSettingsInFile -ConfigPath $ConfigPath -Settings @{ classicPowerPagesSites = $sites } -CreateIfMissing:$CreateIfMissing -TemplatePath $TemplatePath
}

function Get-SetupClassicPowerPagesSiteCandidate {
    <#
    .SYNOPSIS
        Lists the standard and enhanced data model Power Pages sites in a DEV environment.
    .DESCRIPTION
        Standard data model sites are adx_website rows (modelVersion 1). Enhanced data
        model sites are powerpagesite rows (modelVersion 2); rows with powerpagesitetype 2
        are code sites, which are deployed through solution codeSites instead, so they are
        excluded. A table missing from the environment contributes nothing. Connection
        failures propagate so callers can fall back to typing the website id.
    .OUTPUTS
        Objects with Id, Name and ModelVersion, sorted by name.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter()][string]$TenantId
    )

    $normalizedUrl = ConvertTo-NormalizedEnvironmentUrl -Url $EnvironmentUrl
    if ([string]::IsNullOrWhiteSpace($normalizedUrl)) {
        throw 'A Dataverse environment URL is required to list Power Pages sites.'
    }
    $accessTokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $normalizedUrl -TenantId $TenantId
    $connection = Invoke-WithSpectreStatus -Status 'Connecting to the Dataverse environment to list Power Pages sites...' -ScriptBlock {
        Get-DataverseConnection -Url $normalizedUrl -AccessToken $accessTokenCallback
    }
    if (-not $connection) {
        throw "Failed to connect to Dataverse environment '$normalizedUrl'."
    }

    try {
        $candidates = [System.Collections.Generic.List[object]]::new()
        try {
            foreach ($row in @(Get-DataverseRecord -Connection $connection -TableName 'adx_website' -Columns @('adx_websiteid', 'adx_name'))) {
                $candidates.Add([pscustomobject]@{ Id = [string]$row.adx_websiteid; Name = [string]$row.adx_name; ModelVersion = 1 })
            }
        }
        catch { Write-Verbose "No standard data model sites: $($_.Exception.Message)" }
        try {
            foreach ($row in @(Get-DataverseRecord -Connection $connection -TableName 'powerpagesite' -Columns @('powerpagesiteid', 'name', 'powerpagesitetype'))) {
                if ([string]$row.powerpagesitetype -eq '2') { continue }
                $candidates.Add([pscustomobject]@{ Id = [string]$row.powerpagesiteid; Name = [string]$row.name; ModelVersion = 2 })
            }
        }
        catch { Write-Verbose "No enhanced data model sites: $($_.Exception.Message)" }
        return @($candidates.ToArray() | Sort-Object Name)
    }
    finally {
        if ($connection -is [System.IDisposable]) { $connection.Dispose() }
    }
}

function Get-SetupClassicPowerPagesSiteTable {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Site = @(),
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Issue = @()
    )

    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in @($Site)) {
        $name = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'name')
        $profiles = Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'deploymentProfiles'
        $profileText = if ($profiles -is [System.Collections.IDictionary] -and $profiles.Count -gt 0) {
            (@($profiles.Keys | ForEach-Object { "$_=$($profiles[$_])" })) -join ', '
        }
        else { 'PAC default' }
        $modelVersion = Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'modelVersion'
        $model = if ([string]$modelVersion -eq '2') { 'Enhanced (2)' } else { 'Standard (1)' }
        $status = if (@($Issue | Where-Object { $_.Site -eq $name }).Count -gt 0) { 'Error' } else { 'Ready' }
        $rows.Add([pscustomobject]@{
                Cells = @($name, [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'path'), $model, $profileText, $status)
                Actions = @([pscustomobject]@{ Name = 'Remove' })
            })
    }

    return [pscustomobject]@{
        Columns = @('Site', 'Folder', 'Data model', 'Deployment profiles', 'Status')
        Rows    = @($rows.ToArray())
    }
}

function Show-SetupClassicPowerPagesSiteTable {
    <#
    .SYNOPSIS
        Displays classic Power Pages site details in a table.
    .DESCRIPTION
        The browser prompt receives the same rows as the console table.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Site = @(),
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Issue = @()
    )

    $siteTable = Get-SetupClassicPowerPagesSiteTable -Site $Site -Issue $Issue
    if ($null -ne (Get-SetupWebHost)) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = 'Classic Power Pages sites'
                columns = @($siteTable.Columns)
                rows    = @($siteTable.Rows | ForEach-Object { ,@($_.Cells) })
            })
        return
    }

    Initialize-SpectreConsole
    if (@($siteTable.Rows).Count -eq 0) {
        [Spectre.Console.AnsiConsole]::MarkupLine('[grey]No classic Power Pages sites configured yet.[/]')
        return
    }
    $table = New-SpectreTable -Columns $siteTable.Columns
    foreach ($row in $siteTable.Rows) { Add-SpectreTableRow -Table $table -Cells $row.Cells }
    [Spectre.Console.AnsiConsole]::Write($table)
}

function Get-SetupClassicPowerPagesSiteMenuLabel {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Site,
        [Parameter()][AllowEmptyCollection()][object[]]$Issue = @()
    )

    $name = [string]$Site['name']
    $profiles = $Site['deploymentProfiles']
    $profileText = if ($profiles -is [System.Collections.IDictionary] -and $profiles.Count -gt 0) {
        (@($profiles.Keys | ForEach-Object { "$_=$($profiles[$_])" })) -join ', '
    }
    else { 'PAC default' }
    $model = if ([string]$Site['modelVersion'] -eq '2') { 'Enhanced (2)' } else { 'Standard (1)' }
    $status = if (@($Issue | Where-Object { $_.Site -eq $name }).Count -gt 0) { 'Error' } else { 'Ready' }
    return "$name | Folder: $($Site['path']) | Data model: $model | Profiles: $profileText | Status: $status"
}

function Read-SetupClassicPowerPagesDeploymentProfile {
    <#
    .SYNOPSIS
        Prompts for the per-environment PAC deployment profile names of one site.
    .DESCRIPTION
        Asks for one profile name per known deployment environment and a "*" default.
        Blank answers omit that row. A row that already has a profile keeps it on a
        blank answer (Read-TextWithDefault's contract), so typing a dash removes it.
        Returns null when nothing is mapped, so the key is
        not written and DEPLOY falls back to its documented default.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)][string]$SiteName,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Current,
        [Parameter()][AllowEmptyCollection()][string[]]$EnvironmentName = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $rowNames = [System.Collections.Generic.List[string]]::new()
    foreach ($name in @($EnvironmentName) + @('*')) { if ($name -notin $rowNames) { $rowNames.Add($name) } }
    if ($null -ne $Current) {
        foreach ($key in $Current.Keys) { if ([string]$key -notin $rowNames) { $rowNames.Insert($rowNames.Count - 1, [string]$key) } }
    }

    $result = [ordered]@{}
    foreach ($rowName in $rowNames) {
        $default = if ($null -ne $Current -and $Current.Contains($rowName)) { [string]$Current[$rowName] } else { '' }
        $label = if ($rowName -eq '*') { "Default deployment profile for other environments of '$SiteName'" } else { "Deployment profile for $rowName ('$SiteName')" }
        # Read-TextWithDefault returns the default for blank input, so a typed dash is the only way to clear a mapping.
        $blankGuidance = if ($default) { 'Press Enter to keep the current profile, or type - to remove it.' } else { 'Leave blank to skip.' }
        $value = Read-TextWithDefault `
            -Prompt $label `
            -DefaultValue $default `
            -AllowEmpty `
            -PromptGuidanceLines @(
                "Enter the PAC profile name, for example test for deployment-profiles/test.deployment.yml. $blankGuidance",
                'Profile files hold ${OS.VARIABLE} placeholders that DEPLOY resolves from runner environment variables.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $value) { return $Current }
        if ($value.Trim() -ne '-' -and -not [string]::IsNullOrWhiteSpace($value)) { $result[$rowName] = $value.Trim() }
    }
    if ($result.Count -eq 0) { return $null }
    return $result
}

function Read-SetupClassicPowerPagesSiteField {
    <#
    .SYNOPSIS
        Prompts for one field of a classic Power Pages site and applies it to the entry.
    .DESCRIPTION
        Field is Name, Path, WebsiteId, ModelVersion or Profiles. Invalid input shows
        the reason and leaves the entry unchanged. Returns false when the user backs out.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [Parameter(Mandatory)][ValidateSet('Name', 'Path', 'WebsiteId', 'ModelVersion', 'Profiles')][string]$Field,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][string]$RepositoryBranch = '',
        [Parameter()][AllowEmptyCollection()][string[]]$EnvironmentName = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$OtherSite = @(),
        [Parameter()][string]$EnvironmentUrl = '',
        [Parameter()][string]$TenantId = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    switch ($Field) {
        'Name' {
            $value = Read-TextWithDefault -Prompt 'Name for this Power Pages site' -DefaultValue ([string]$Entry['name']) `
                -PromptGuidanceLines @('A short label that is unique in this repository. It names the site in logs and the build artifact.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
            if ([string]::IsNullOrWhiteSpace($value)) { return $false }
            if (@($OtherSite | Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -ieq $value }).Count -gt 0) {
                Write-Host "A site named '$value' is already configured." -ForegroundColor Yellow
                return $true
            }
            $Entry['name'] = $value
        }
        'Path' {
            $path = Select-SetupRepositoryPath -RepositoryRoot $RepositoryRoot -InitialRelativePath ([string]$Entry['path']) `
                -Title 'Choose the folder that holds the downloaded site' -RepositoryBranch $RepositoryBranch `
                -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
            if ([string]::IsNullOrWhiteSpace($path)) { return $false }
            $normalizedPath = $path.Trim().Replace('\', '/').TrimEnd('/')
            $pathError = Get-SetupDeploymentRepositoryPathError -Path $normalizedPath
            if ($pathError) {
                Write-Host $pathError -ForegroundColor Yellow
                return $true
            }
            $Entry['path'] = $normalizedPath
        }
        'WebsiteId' {
            $candidates = @()
            if (-not [string]::IsNullOrWhiteSpace($EnvironmentUrl)) {
                if (Read-YesNo -Prompt 'List the Power Pages sites in the DEV environment?') {
                    try { $candidates = @(Get-SetupClassicPowerPagesSiteCandidate -EnvironmentUrl $EnvironmentUrl -TenantId $TenantId) }
                    catch { Write-Host "Could not list sites from '$EnvironmentUrl': $($_.Exception.Message) Type the website id instead." -ForegroundColor Yellow }
                }
            }
            if ($candidates.Count -gt 0) {
                $items = @($candidates | ForEach-Object { "$($_.Name) ($($_.Id)) - $(if ($_.ModelVersion -eq 2) { 'enhanced' } else { 'standard' }) data model" }) + @('Type a website id')
                $selection = Select-FromMenu -Title 'Choose the site to export' -Items $items `
                    -PromptGuidanceLines @('Sites are read from the DEV environment. Code sites are excluded because they are configured per solution.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -eq $selection) { return $false }
                if ($selection -lt $candidates.Count) {
                    $Entry['websiteId'] = $candidates[$selection].Id
                    $Entry['modelVersion'] = $candidates[$selection].ModelVersion
                    return $true
                }
            }
            $value = Read-TextWithDefault -Prompt 'Website id (GUID) of the site in the DEV environment' -DefaultValue ([string]$Entry['websiteId']) `
                -PromptGuidanceLines @('Find it in the Power Pages management app, or run pac pages list against DEV.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
            if ([string]::IsNullOrWhiteSpace($value)) { return $false }
            $parsedId = [guid]::Empty
            if (-not [guid]::TryParse($value.Trim('{}'), [ref]$parsedId) -or $parsedId -eq [guid]::Empty) {
                Write-Host "'$value' is not a valid GUID." -ForegroundColor Yellow
                return $true
            }
            $Entry['websiteId'] = $parsedId.ToString()
        }
        'ModelVersion' {
            $selection = Select-FromMenu -Title 'Data model of this site' -Items @('Standard data model (1) - the classic model', 'Enhanced data model (2)') `
                -PromptGuidanceLines @('This is passed to pac pages download as --modelVersion. Most classic sites use the standard data model.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
            if ($null -eq $selection) { return $false }
            $Entry['modelVersion'] = $selection + 1
        }
        'Profiles' {
            $profiles = Read-SetupClassicPowerPagesDeploymentProfile -SiteName ([string]$Entry['name']) `
                -Current (Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'deploymentProfiles') `
                -EnvironmentName $EnvironmentName -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
            if ($null -eq $profiles) { [void]$Entry.Remove('deploymentProfiles') } else { $Entry['deploymentProfiles'] = $profiles }
        }
    }
    return $true
}

function ConvertTo-SetupClassicPowerPagesSiteComparable {
    # Rebuilds dictionaries with sorted keys so change detection ignores the enumeration
    # order of unordered hashtables, which differs between a value and its deep copy.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary], [object[]], [object])]
    param([Parameter()][AllowNull()][object]$Value)

    if ($Value -is [System.Collections.IDictionary]) {
        $sorted = [ordered]@{}
        foreach ($key in @($Value.Keys | Sort-Object { [string]$_ })) {
            $sorted[[string]$key] = ConvertTo-SetupClassicPowerPagesSiteComparable -Value $Value[$key]
        }
        return $sorted
    }
    if ($Value -is [System.Array] -or $Value -is [System.Collections.IList]) {
        return , @(foreach ($item in $Value) { ConvertTo-SetupClassicPowerPagesSiteComparable -Value $item })
    }
    return $Value
}

function Invoke-SetupClassicPowerPagesSiteEditor {
    <#
    .SYNOPSIS
        Edits the classicPowerPagesSites list in guided setup.
    .DESCRIPTION
        Shows the configured sites in a table with validation status, then offers add,
        edit and remove actions. Editing a site shows its current fields in a read-only
        form with a direct edit action for each value. A new site is prompted for name,
        folder, website id (optionally chosen from the DEV environment), data model and
        per-environment deployment profiles. Returns the edited list with a Changed flag,
        or null when the user cancels. The caller blocks apply while Error issues remain.
    .PARAMETER Site
        Current entries from Get-SetupClassicPowerPagesSiteConfiguration. They are copied,
        so cancelling leaves the caller's values untouched.
    .PARAMETER InitialEditTarget
        A setup-map subitem target. Add starts the new-site prompts, Site opens that
        site's field menu, and Editor starts at the main menu. After the focused action the
        editor returns so a step subitem is a one-click edit from the setup map.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Site = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$EnvironmentName = @(),
        [Parameter()][string]$EnvironmentUrl = '',
        [Parameter()][string]$TenantId = '',
        [Parameter()][string]$RepositoryBranch = '',
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef,
        [Parameter()][AllowNull()][object]$InitialEditTarget
    )

    $originalText = ConvertTo-SetupPowerShellDataLiteral -Value (ConvertTo-SetupClassicPowerPagesSiteComparable -Value @($Site))
    $current = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in @($Site)) { $current.Add((Copy-SetupDataValue -Value $entry)) }
    $pendingTarget = $InitialEditTarget
    $focusedKind = ''
    $focusedName = ''
    if ($null -ne $pendingTarget) {
        $focusedKind = [string](Get-OptionalObjectPropertyValue -InputObject $pendingTarget -PropertyName 'Kind')
        $focusedName = [string](Get-OptionalObjectPropertyValue -InputObject $pendingTarget -PropertyName 'Name')
    }
    $fieldContext = @{
        RepositoryRoot = $RepositoryRoot; RepositoryBranch = $RepositoryBranch
        EnvironmentName = $EnvironmentName; EnvironmentUrl = $EnvironmentUrl; TenantId = $TenantId
        HelpDocRelativePath = $HelpDocRelativePath; HelpRef = $HelpRef
    }
    $fieldArguments = {
        param($entry)
        $arguments = $fieldContext.Clone()
        $arguments.Entry = $entry
        $arguments.OtherSite = @($current | Where-Object { $_ -ne $entry })
        $arguments
    }
    $result = {
        $issues = @(Get-SetupClassicPowerPagesSiteIssue -RepositoryRoot $RepositoryRoot -Site @($current))
        [pscustomobject]@{
            Site    = @($current)
            Changed = ((ConvertTo-SetupPowerShellDataLiteral -Value (ConvertTo-SetupClassicPowerPagesSiteComparable -Value @($current))) -ne $originalText)
            Issues  = $issues
        }
    }

    while ($true) {
        $issues = @(Get-SetupClassicPowerPagesSiteIssue -RepositoryRoot $RepositoryRoot -Site @($current))
        Write-Section `
            -Message 'Configure classic Power Pages sites' `
            -GuidanceLines @(
                'Classic sites are exported with pac pages download and deployed with pac pages upload.',
                'Select a site to edit its fields or remove it.',
                'Setup does not manage the delete-tracking manifest files; see the guide for how deletions are applied.'
            ) `
            -GuidanceDocRelativePath $HelpDocRelativePath `
            -GuidanceRef $HelpRef
        foreach ($issue in $issues) { Write-Host "$($issue.Severity): $($issue.Message)" -ForegroundColor Red }
        if ($issues.Count -gt 0) {
            Write-Host 'Fix the errors above before applying; setup will not publish invalid sites.' -ForegroundColor Yellow
        }

        $action = $null
        if ($focusedKind -in @('Add', 'Site')) {
            $action = [pscustomobject]@{ Kind = $focusedKind; Name = $focusedName }
        }
        else {
            $items = [System.Collections.Generic.List[string]]::new()
            $actions = [System.Collections.Generic.List[object]]::new()
            $menuSections = [System.Collections.Generic.List[object]]::new()
            $siteTable = Get-SetupClassicPowerPagesSiteTable -Site @($current) -Issue $issues
            $items.Add('Add a classic Power Pages site')
            $actions.Add([pscustomobject]@{ Kind = 'Add' })
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Add'
                    StartIndex = 0
                    ItemCount  = 1
                    IsAction   = $true
                })
            $siteStartIndex = $items.Count
            for ($siteIndex = 0; $siteIndex -lt $current.Count; $siteIndex++) {
                $entry = $current[$siteIndex]
                $siteLabel = Get-SetupClassicPowerPagesSiteMenuLabel -Site $entry -Issue $issues
                $items.Add($siteLabel)
                $actions.Add([pscustomobject]@{ Kind = 'SiteChoice'; Name = [string]$entry['name']; Index = $siteIndex; Label = $siteLabel })
            }
            if ($current.Count -gt 0) {
                $menuSections.Add([pscustomobject]@{
                        Title      = 'Configured sites'
                        StartIndex = $siteStartIndex
                        ItemCount  = $current.Count
                        IsAction   = $false
                        Columns    = @($siteTable.Columns)
                        Rows       = @($siteTable.Rows)
                    })
            }
            $doneStartIndex = $items.Count
            $items.Add('Done')
            $actions.Add([pscustomobject]@{ Kind = 'Done' })
            $menuSections.Add([pscustomobject]@{
                    Title      = 'More options'
                    StartIndex = $doneStartIndex
                    ItemCount  = 1
                    IsAction   = $true
                })
            $selection = Select-FromMenu -Title 'Configure classic Power Pages sites' -Items $items.ToArray() `
                -MenuSections $menuSections.ToArray() -PreserveExistingContent -SkipPromptGuidance
            if ($null -eq $selection) { return $null }
            $rowAction = Get-SetupMenuRowAction -Selection $selection
            if ($null -ne $rowAction) {
                $selectedAction = $actions[$rowAction.Index]
                if ($selectedAction.Kind -ne 'SiteChoice' -or $rowAction.Action -ne 'Remove') {
                    throw 'A classic Power Pages table action did not target a configured site.'
                }
                $action = [pscustomobject]@{ Kind = 'Remove'; Name = $selectedAction.Name; Index = $selectedAction.Index }
            }
            else {
                $action = $actions[$selection]
            }
        }

        if ($action.Kind -eq 'SiteChoice') {
            $siteAction = Select-FromMenu `
                -Title "Manage site: $($action.Label)" `
                -Items @('Edit site', 'Remove site') `
                -PromptGuidanceLines @(
                    'Removing a site stops exporting and deploying it. Its folder is left in the repository.'
                ) `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            if ($null -eq $siteAction) { continue }
            if ($siteAction -eq 0) {
                $action = [pscustomobject]@{ Kind = 'Site'; Name = $action.Name; Index = $action.Index }
            }
            else {
                $action = [pscustomobject]@{ Kind = 'Remove'; Name = $action.Name; Index = $action.Index }
            }
        }

        switch ($action.Kind) {
            'Add' {
                $entry = [ordered]@{}
                $completed = $true
                foreach ($field in @('Name', 'Path', 'WebsiteId')) {
                    # A rejected value repeats the prompt; only backing out abandons the new site.
                    do {
                        $arguments = & $fieldArguments $entry
                        $ok = Read-SetupClassicPowerPagesSiteField -Field $field @arguments
                        $filled = -not [string]::IsNullOrWhiteSpace([string]$entry[$field.Substring(0, 1).ToLowerInvariant() + $field.Substring(1)])
                    } while ($ok -and -not $filled)
                    if (-not $ok) { $completed = $false; break }
                }
                if ($completed -and -not $entry.Contains('modelVersion')) {
                    $arguments = & $fieldArguments $entry
                    # Backing out of the data-model prompt abandons the new site like the required fields do.
                    if (-not (Read-SetupClassicPowerPagesSiteField -Field ModelVersion @arguments)) { $completed = $false }
                }
                if ($completed) {
                    if (Read-YesNo -Prompt "Set per-environment deployment profiles for '$($entry['name'])'?" -DefaultNo) {
                        $arguments = & $fieldArguments $entry
                        [void](Read-SetupClassicPowerPagesSiteField -Field Profiles @arguments)
                    }
                    $current.Add($entry)
                }
            }
            'Site' {
                $entryIndex = Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'Index'
                if ($null -ne $entryIndex -and $entryIndex -ge 0 -and $entryIndex -lt $current.Count) {
                    $entry = $current[[int]$entryIndex]
                }
                else {
                    $entry = @($current | Where-Object { [string]$_['name'] -ieq $action.Name } | Select-Object -First 1)
                    if ($entry.Count -gt 0) { $entry = $entry[0] }
                }
                if ($null -eq $entry -or $entry -is [array]) {
                    Write-Host "Site '$($action.Name)' is no longer configured." -ForegroundColor Yellow
                }
                else {
                    if ($null -eq $entryIndex -or $entryIndex -lt 0 -or $entryIndex -ge $current.Count) {
                        for ($candidateIndex = 0; $candidateIndex -lt $current.Count; $candidateIndex++) {
                            if ([object]::ReferenceEquals($current[$candidateIndex], $entry)) {
                                $entryIndex = $candidateIndex
                                break
                            }
                        }
                    }
                    $siteRow = (Get-SetupClassicPowerPagesSiteTable -Site @($entry)).Rows[0]
                    $websiteId = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'websiteId')
                    if ([string]::IsNullOrWhiteSpace($websiteId)) { $websiteId = 'not set' }
                    $fieldLabels = @('Name', 'Folder', 'Website id', 'Data model', 'Deployment profiles')
                    $fieldValues = @($siteRow.Cells[0], $siteRow.Cells[1], $websiteId, $siteRow.Cells[2], $siteRow.Cells[3])
                    $fieldItems = @(
                        for ($fieldIndex = 0; $fieldIndex -lt $fieldLabels.Count; $fieldIndex++) {
                            "$($fieldLabels[$fieldIndex]): $($fieldValues[$fieldIndex])"
                        }
                    ) + @('Remove site', 'Done')
                    $fieldMap = @('Name', 'Path', 'WebsiteId', 'ModelVersion', 'Profiles', 'Remove', 'Done')
                    while ($true) {
                        $fieldSelection = Select-FromMenu -Title "Edit site: $($entry['name'])" -Items $fieldItems `
                            -MenuSections @(
                                [pscustomobject]@{
                                    Title = 'Site fields'
                                    StartIndex = 0
                                    ItemCount = $fieldLabels.Count
                                    IsAction = $false
                                    Layout = 'Form'
                                    Columns = @('Field', 'Value')
                                    Rows = @(
                                        for ($fieldIndex = 0; $fieldIndex -lt $fieldLabels.Count; $fieldIndex++) {
                                            [pscustomobject]@{ Cells = @($fieldLabels[$fieldIndex], $fieldValues[$fieldIndex]) }
                                        }
                                    )
                                }
                                [pscustomobject]@{ Title = 'More options'; StartIndex = $fieldLabels.Count; ItemCount = 2; IsAction = $true }
                            ) -PreserveExistingContent -SkipPromptGuidance
                        if ($null -eq $fieldSelection -or $fieldMap[$fieldSelection] -eq 'Done') { break }
                        if ($fieldMap[$fieldSelection] -eq 'Remove') {
                            if (Read-YesNo -Prompt "Remove '$($entry['name'])' from classic Power Pages deployments?" -DefaultNo) {
                                if ($null -eq $entryIndex -or $entryIndex -lt 0 -or $entryIndex -ge $current.Count) {
                                    throw "Could not locate classic Power Pages site '$($entry['name'])' to remove it."
                                }
                                $current.RemoveAt([int]$entryIndex)
                            }
                            break
                        }
                        $arguments = & $fieldArguments $entry
                        [void](Read-SetupClassicPowerPagesSiteField -Field $fieldMap[$fieldSelection] @arguments)
                        $siteRow = (Get-SetupClassicPowerPagesSiteTable -Site @($entry)).Rows[0]
                        $websiteId = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'websiteId')
                        if ([string]::IsNullOrWhiteSpace($websiteId)) { $websiteId = 'not set' }
                        $fieldValues = @($siteRow.Cells[0], $siteRow.Cells[1], $websiteId, $siteRow.Cells[2], $siteRow.Cells[3])
                        $fieldItems = @(
                            for ($fieldIndex = 0; $fieldIndex -lt $fieldLabels.Count; $fieldIndex++) {
                                "$($fieldLabels[$fieldIndex]): $($fieldValues[$fieldIndex])"
                            }
                        ) + @('Remove site', 'Done')
                        if ($focusedKind -eq 'Site') { break }
                    }
                }
            }
            'Remove' {
                $removeIndex = Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'Index'
                if ($null -eq $removeIndex) {
                    $siteName = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'Name')
                    for ($siteIndex = 0; $siteIndex -lt $current.Count; $siteIndex++) {
                        if ([string]$current[$siteIndex]['name'] -ieq $siteName) {
                            $removeIndex = $siteIndex
                            break
                        }
                    }
                }
                if ($null -ne $removeIndex -and $removeIndex -ge 0 -and $removeIndex -lt $current.Count -and
                    (Read-YesNo -Prompt "Remove site '$($current[$removeIndex]['name'])'?" -DefaultNo)) {
                    $current.RemoveAt([int]$removeIndex)
                }
            }
            'Done' { return (& $result) }
        }

        if ($focusedKind -in @('Add', 'Site')) { return (& $result) }
    }
}
