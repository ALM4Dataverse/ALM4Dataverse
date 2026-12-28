function Get-Alm4dMapValue {
    param([AllowNull()][object]$Map, [Parameter(Mandatory)][string]$Key, [object]$Default = $null)
    if ($Map -is [System.Collections.IDictionary]) {
        foreach ($candidate in $Map.Keys) {
            if ([string]$candidate -ieq $Key) { return $Map[$candidate] }
        }
    }
    return $Default
}

function Set-Alm4dMapValue {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates an in-memory configuration map while the public command stages or applies a reviewed plan.')]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Map, [Parameter(Mandatory)][string]$Key, [AllowNull()][object]$Value)
    foreach ($candidate in @($Map.Keys)) {
        if ([string]$candidate -ieq $Key) { $Map.Remove($candidate); break }
    }
    $Map[$Key] = $Value
}

function Find-Alm4dEntryIndex {
    param([AllowNull()][object[]]$Entries, [Parameter(Mandatory)][string]$Property, [Parameter(Mandatory)][string]$Value)
    $list = @($Entries)
    for ($i = 0; $i -lt $list.Count; $i++) {
        $entry = $list[$i]
        if ($entry -is [System.Collections.IDictionary] -and [string](Get-Alm4dMapValue -Map $entry -Key $Property) -ieq $Value) { return $i }
        if ($entry -is [string] -and $entry -ieq $Value) { return $i }
    }
    return -1
}

function Get-Alm4dIntentOption {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Options, [Parameter(Mandatory)][string]$Name, [object]$Default = $null)
    return Get-Alm4dMapValue -Map $Options -Key $Name -Default $Default
}

function Test-Alm4dIntentOption {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Options, [Parameter(Mandatory)][string]$Name)
    foreach ($key in $Options.Keys) { if ([string]$key -ieq $Name) { return $true } }
    return $false
}

function Get-Alm4dIntentArray {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Options, [Parameter(Mandatory)][string]$Name)
    $value = Get-Alm4dIntentOption -Options $Options -Name $Name
    if ($null -eq $value) { return @() }
    return @($value)
}

function Remove-Alm4dMapValue {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates an in-memory configuration map while the public command stages or applies a reviewed plan.')]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Map, [Parameter(Mandatory)][string]$Key)
    foreach ($candidate in @($Map.Keys)) {
        if ([string]$candidate -ieq $Key) { $Map.Remove($candidate); break }
    }
}

function Get-Alm4dHookStageEntry {
    <#
    .SYNOPSIS
        Normalizes one configured hook stage value into its entry list.
    .DESCRIPTION
        A stage may hold one script path string, one hashtable entry or an array of
        either. Returning an array keeps add and update commands from treating a
        single legacy entry as a scalar they cannot append to.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all entries configured for one hook stage.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([AllowNull()][object]$Value)

    if ($null -eq $Value) { return @() }
    if ($Value -is [string] -or $Value -is [System.Collections.IDictionary]) { return @($Value) }
    if ($Value -is [System.Collections.IEnumerable]) { return @($Value) }
    return @($Value)
}

function Test-Alm4dNamedHookEntry {
    <#
    .SYNOPSIS
        Reports whether a hook entry uses the named entry shape.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][object]$Entry)

    return ($Entry -is [System.Collections.IDictionary] -and
        ($Entry.Contains('name') -or $Entry.Contains('script') -or $Entry.Contains('dependsOn')))
}

function Get-Alm4dHookStageCatalog {
    <#
    .SYNOPSIS
        Returns every hook stage the runtime knows, in operation-family order.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    $stages = [System.Collections.Generic.List[string]]::new()
    foreach ($operation in @('Build', 'Export', 'Deployment', 'Verification')) {
        foreach ($stage in @(Get-AlmHookStageOrder -Operation $operation)) {
            if (-not $stages.Contains([string]$stage)) { $stages.Add([string]$stage) }
        }
    }
    return [string[]]$stages.ToArray()
}

function Assert-Alm4dDeploymentOrderEdit {
    <#
    .SYNOPSIS
        Rejects a configuration edit whose dependsOn values cannot be resolved.
    .DESCRIPTION
        Runs the runtime planner over the already-updated in-memory configuration so
        an edit cannot write unknown references, self-dependencies or cycles. The
        caller has not written the configuration yet, so throwing here discards the
        intent.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    $issues = @(Get-Alm4dDeploymentOrderIssue -Config $Config)
    if ($issues.Count -eq 0) { return }
    Stop-Alm4d -ExitCode 2 -Code 'invalid_dependency' -Message ([string]$issues[0].Message) `
        -Hint "Use data:<name>, module:<path>, sharepoint:<name>, codeSite:<path>, classicSite:<name>, cmrApp:<key>, hook:<name>, solution:<name>, solution:*, phase:<name>, or a collection wildcard such as data:*."
}

function ConvertFrom-Alm4dJsonOption {
    param([AllowNull()][object]$Value, [Parameter(Mandatory)][string]$Name, [switch]$Array)
    if ($null -eq $Value) { return $null }
    $text = [string]$Value
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    $trimmed = $text.Trim()
    try {
        $parsed = ConvertFrom-Json -InputObject $trimmed -AsHashtable -Depth 20 -ErrorAction Stop
    }
    catch {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_json' -Message "--$Name is not valid JSON: $($_.Exception.Message)"
    }
    if ($Array) {
        if (-not $trimmed.StartsWith('[')) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "--$Name must be a JSON array." }
        if ($null -eq $parsed) { return @() }
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($item in @($parsed)) { $items.Add($item) }
        return , @($items.ToArray())
    }
    if ($parsed -isnot [System.Collections.IDictionary]) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "--$Name must be a JSON object." }
    return $parsed
}

function Get-Alm4dConfigMap {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config, [Parameter(Mandatory)][string]$Key)
    $value = Get-Alm4dMapValue -Map $Config -Key $Key
    if ($value -is [System.Collections.IDictionary]) { return $value }
    return $null
}

function Get-Alm4dWorkaroundSetting {
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)
    $settings = [ordered]@{ agentFileAttachmentPaths = $true }
    if ($null -eq $Config -or -not $Config.Contains('workarounds') -or $null -eq $Config['workarounds']) { return $settings }
    $workarounds = $Config['workarounds']
    if ($workarounds -isnot [System.Collections.IDictionary]) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'workarounds must be a hashtable.'
    }
    if ($workarounds.Contains('agentFileAttachmentPaths')) {
        $value = $workarounds['agentFileAttachmentPaths']
        if ($null -ne $value -and -not ($value -is [string] -and $value -eq '')) {
            if ($value -isnot [bool]) {
                Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'workarounds.agentFileAttachmentPaths must be $true or $false.'
            }
            $settings['agentFileAttachmentPaths'] = [bool]$value
        }
    }
    return $settings
}

function Initialize-Alm4dConfigMap {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config, [Parameter(Mandatory)][string]$Key)
    $value = Get-Alm4dMapValue -Map $Config -Key $Key
    if ($value -isnot [System.Collections.IDictionary]) {
        $value = @{}
        Set-Alm4dMapValue -Map $Config -Key $Key -Value $value
    }
    return $value
}

function Get-Alm4dConfigArray {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config, [Parameter(Mandatory)][string]$Key)
    $value = Get-Alm4dMapValue -Map $Config -Key $Key
    if ($null -eq $value) { return @() }
    return @($value)
}

function Set-Alm4dConfigArray {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates an in-memory configuration array while the public command stages or applies a reviewed plan.')]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config, [Parameter(Mandatory)][string]$Key, [AllowEmptyCollection()][object[]]$Value = @())
    Set-Alm4dMapValue -Map $Config -Key $Key -Value @($Value)
}

function Add-Alm4dConfigIntentAction {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Actions,
        [parameter(Mandatory)][string]$Type,
        [Parameter(Mandatory)][string]$Title,
        [string]$Summary = '',
        [hashtable]$Payload = @{},
        [string]$Risk = 'standard'
    )
    $null = Add-Alm4dPlanAction -Actions $Actions -Type $Type -Title $Title -Summary $Summary -Payload $Payload -Risk $Risk
}

function Resolve-Alm4dWarningSuppressionId {
    <#
    .SYNOPSIS
        Validates and canonicalizes a warning ID used by warning suppression commands.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Id)

    $trimmed = $Id.Trim()
    if ($trimmed -eq '*') { return '*' }
    $knownIds = @(Get-AlmConfigurationDiagnosticRuleDefinition | ForEach-Object { [string]$_.Code })
    $normalized = $trimmed.ToUpperInvariant()
    if ($normalized -notin $knownIds) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Unknown configuration warning ID '$Id'." -Hint "Use one of: $((@($knownIds) + @('*')) -join ', ')."
    }
    return $normalized
}

function Resolve-Alm4dWarningSuppressionScope {
    <#
    .SYNOPSIS
        Validates and canonicalizes a warning suppression scope as global or solutions/<name>.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Scope = '')

    $trimmed = if ($null -eq $Scope) { '' } else { $Scope.Trim() }
    if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed -ieq '*' -or $trimmed -ieq 'global') { return 'global' }
    if ($trimmed -match '^(?i:solutions/)([^/\\]+)$') {
        $solutionName = [string]$Matches[1]
        if ($solutionName -eq $solutionName.Trim() -and -not [string]::IsNullOrWhiteSpace($solutionName)) {
            return "solutions/$solutionName"
        }
    }
    Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Warning suppression scope '$Scope' is invalid." -Hint 'Use global or solutions/<name>.'
}

function Resolve-Alm4dWarningErrorId {
    <#
    .SYNOPSIS
        Validates and canonicalizes a warning ID promoted to an error.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Id)

    $trimmed = $Id.Trim()
    $knownIds = @(Get-AlmConfigurationDiagnosticRuleDefinition | ForEach-Object { [string]$_.Code })
    $normalized = $trimmed.ToUpperInvariant()
    if ($normalized -notin $knownIds) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Unknown configuration warning ID '$Id'." -Hint "Use one of: $($knownIds -join ', ')."
    }
    return $normalized
}

function Get-Alm4dWarningErrorList {
    <#
    .SYNOPSIS
        Returns configured configuration warning IDs promoted to errors.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    return [string[]]@(Get-AlmWarningError -Configuration $Config)
}

function Get-Alm4dWarningSuppressionList {
    <#
    .SYNOPSIS
        Returns valid configured warning suppressions in CLI row order.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in @(Get-AlmWarningSuppression -Configuration $Config)) {
        $entries.Add([ordered]@{ id = [string]$entry.Id; scope = [string]$entry.Scope; reason = [string]$entry.Reason })
    }
    return @($entries.ToArray())
}

function Assert-Alm4dPinnableRef {
    <#
    .SYNOPSIS
        Stops unless a ref is a supported release tag or a full commit SHA.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Ref)

    $isCommitSha = $Ref -match '^[a-fA-F0-9]{40}$'
    $resolvedProfile = Resolve-AlmVersionProfile -Ref $Ref
    if (-not $resolvedProfile.Supported -and -not $isCommitSha) {
        Stop-Alm4d -ExitCode 2 -Code 'version_profile_unsupported' -Message "ALM4Dataverse version '$Ref' is not supported." -Hint "Use a supported version tag ($(Get-AlmSupportedVersionSummary)) or a 40-character commit SHA."
    }
    if ($resolvedProfile.Floating -and -not $isCommitSha) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "ALM4Dataverse version '$Ref' is a moving branch, not a fixed version." -Hint "Use a supported release tag ($(Get-AlmSupportedVersionSummary)) or a 40-character commit SHA. Leave the ref unchanged to keep following the moving branch."
    }
}

function Invoke-Alm4dConfigIntent {
    <#
    .SYNOPSIS
        Applies one staged configuration or resource intent to an in-memory configuration.
    .DESCRIPTION
        Returns warnings, blockers and non-file actions. The caller serializes the
        changed configuration as one file action, so an intent never writes a file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Intent
    )

    $actions = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()
    $blockers = [System.Collections.Generic.List[string]]::new()
    $type = [string]$Intent['type']
    $p = @($Intent['positionals'])
    $o = if ($Intent['options'] -is [System.Collections.IDictionary]) { $Intent['options'] } else { @{} }
    $payload = if ($Intent['payload'] -is [System.Collections.IDictionary]) { $Intent['payload'] } else { @{} }

    switch -Regex ($type) {
        '^version pin$' {
            $pinRef = [string]$p[0]
            if ([string]::IsNullOrWhiteSpace($pinRef)) { Stop-Alm4d -ExitCode 2 -Code 'missing_argument' -Message 'version pin requires a version tag or 40-character commit SHA.' }
            Assert-Alm4dPinnableRef -Ref $pinRef
            $pinRef = ConvertTo-AlmSharedVersionRef -Provider ([string](Get-Alm4dMapValue -Map $Config -Key 'provider')) -Ref $pinRef
            $isCommitSha = $pinRef -match '^[a-fA-F0-9]{40}$'
            $resolvedProfile = Resolve-AlmVersionProfile -Ref $pinRef
            if (-not $isCommitSha) {
                $warnings.Add("The CLI doesn't check that '$pinRef' was released. Confirm that the tag exists in the shared repository '$([string](Get-Alm4dMapValue -Map $Config -Key 'repository'))'.")
            }
            Set-Alm4dMapValue -Map $Config -Key 'ref' -Value $pinRef
            if ($resolvedProfile.Supported -and [string]$resolvedProfile.TemplateVersion -ne [string](Get-AlmSharedTemplateVersion)) {
                $warnings.Add("$(Get-AlmSetupTemplateVersionMismatchMessage -VersionState $resolvedProfile) This CLI can't regenerate workflows and pipelines for '$pinRef'.")
            }
            else {
                $warnings.Add("Pinning changes only the configured ALM4Dataverse version. Commit it to the default branch, then run 'alm4d setup --apply-config' to regenerate workflows and pipelines for '$pinRef'.")
            }
        }
        '^shared source set$' {
            $provider = ''; $repository = ''; $ref = [string](Get-Alm4dIntentOption -Options $o -Name 'source-ref' -Default ([string](Get-Alm4dMapValue -Map $Config -Key 'ref')))
            $local = [string](Get-Alm4dIntentOption -Options $o -Name 'source-local')
            $github = [string](Get-Alm4dIntentOption -Options $o -Name 'source-github')
            $azdo = [string](Get-Alm4dIntentOption -Options $o -Name 'source-azdo')
            $gitlab = [string](Get-Alm4dIntentOption -Options $o -Name 'source-gitlab')
            if ($local) {
                Stop-Alm4d -ExitCode 2 -Code 'unsupported_source' -Message 'A local shared source cannot be recorded in provider caller configuration.' -Hint 'Use --source-github, --source-azdo or --source-gitlab.'
            }
            elseif ($github) {
                if ($github -notmatch '^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$') { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'Shared GitHub source must use owner/repository.' }
                $provider = 'GitHub'; $repository = $github
            }
            elseif ($azdo) {
                $parts = @($azdo.Split('/'))
                if ($parts.Count -ne 3) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'Shared Azure DevOps source must use organization/project/repository.' }
                $provider = 'azDO'; $repository = $parts[2]
            }
            elseif ($gitlab) {
                $gitlabPath = $gitlab.Trim().Trim('/')
                if ($gitlabPath -notmatch '^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+$') { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'Shared GitLab source must use group/project, including nested groups.' }
                $provider = 'GitLab'; $repository = $gitlabPath
            }
            else { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'shared source set requires --source-github owner/repo, --source-azdo org/project/repo or --source-gitlab group/project.' }
            if (-not $ref) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'shared source set requires --source-ref or an existing configured ref.' }
            Set-Alm4dMapValue -Map $Config -Key 'provider' -Value $provider
            Set-Alm4dMapValue -Map $Config -Key 'repository' -Value $repository
            Set-Alm4dMapValue -Map $Config -Key 'ref' -Value (ConvertTo-AlmSharedVersionRef -Provider $provider -Ref $ref)
        }
        '^cloud set$' {
            $cloud = [string]$p[0]
            if ($cloud -notin @('public', 'test', 'preprod', 'usgov', 'usgovhigh', 'usgovdod', 'china')) {
                Stop-Alm4d -ExitCode 2 -Code 'invalid_cloud' -Message "Unsupported cloud '$cloud'."
            }
            Set-Alm4dMapValue -Map $Config -Key 'cloud' -Value $cloud
        }
        '^dataverse-requirement set$' {
            $value = [string]$p[0]
            if ([string]::IsNullOrWhiteSpace($value)) {
                Stop-Alm4d -ExitCode 2 -Code 'missing_argument' -Message 'dataverse-requirement set requires yes or no.'
            }
            Set-Alm4dMapValue -Map $Config -Key 'requiresDataverse' -Value (ConvertTo-Alm4dBool -Value $value)
        }
        '^publication set$' {
            if (Test-Alm4dIntentOption -Options $o -Name 'mode') {
                $mode = [string](Get-Alm4dIntentOption -Options $o -Name 'mode')
                if ($mode -notin @('commit', 'pull-request')) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'Publication mode must be commit or pull-request.' }
                # Publication is a per-plan choice. Recording it here would change a
                # repository setting the configuration does not own.
                $warnings.Add("Publication mode '$mode' is selected at plan time; pass --publish when planning.")
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'target-branch') {
                $warnings.Add('Target branch is resolved from the repository default branch at plan time.')
            }
        }
        '^branch add$|^branch set$' {
            $branches = Initialize-Alm4dConfigMap -Config $Config -Key 'branches'
            $name = [string]$p[0]
            if ([string]::IsNullOrWhiteSpace($name)) { Stop-Alm4d -ExitCode 2 -Code 'missing_argument' -Message 'A branch name is required.' }
            $existingKey = @($branches.Keys | Where-Object { [string]$_ -ieq $name } | Select-Object -First 1)
            if ($type -eq 'branch add' -and $existingKey.Count -gt 0) {
                Stop-Alm4d -ExitCode 4 -Code 'branch_exists' -Message "Branch '$name' is already configured." -Hint 'Use branch set to change it.'
            }
            if ($type -eq 'branch set' -and $existingKey.Count -eq 0) {
                Stop-Alm4d -ExitCode 4 -Code 'branch_not_found' -Message "Branch '$name' is not configured."
            }
            $branchName = if ($existingKey.Count -gt 0) { [string]$existingKey[0] } else { $name }
            $branch = if ($existingKey.Count -gt 0 -and $branches[$branchName] -is [System.Collections.IDictionary]) { $branches[$branchName] } else { [ordered]@{} }
            if (Test-Alm4dIntentOption -Options $o -Name 'dev') { $branch['developmentEnvironment'] = [string](Get-Alm4dIntentOption -Options $o -Name 'dev') }
            if (Test-Alm4dIntentOption -Options $o -Name 'environment') { $branch['deploymentEnvironments'] = @(Get-Alm4dIntentArray -Options $o -Name 'environment' | ForEach-Object { [string]$_ }) }
            if (Test-Alm4dIntentOption -Options $o -Name 'scheduled-analysis') { $branch['scheduledAnalysisEnvironments'] = @(Get-Alm4dIntentArray -Options $o -Name 'scheduled-analysis' | ForEach-Object { [string]$_ }) }
            if (Test-Alm4dIntentOption -Options $o -Name 'build-validation') {
                $enabled = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'build-validation')
                $build = if ($branch.Contains('buildValidation') -and $branch['buildValidation'] -is [System.Collections.IDictionary]) { $branch['buildValidation'] } else { [ordered]@{} }
                $build['environmentName'] = if ($enabled) {
                    $buildName = [string](Get-Alm4dIntentOption -Options $o -Name 'build-environment' -Default "Build-$name")
                    $buildName
                }
                else { '' }
                if (-not $build.Contains('baselineRelease')) { $build['baselineRelease'] = '' }
                $branch['buildValidation'] = $build
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'baseline') {
                $build = if ($branch.Contains('buildValidation') -and $branch['buildValidation'] -is [System.Collections.IDictionary]) { $branch['buildValidation'] } else { [ordered]@{} }
                $build['baselineRelease'] = [string](Get-Alm4dIntentOption -Options $o -Name 'baseline')
                $branch['buildValidation'] = $build
            }
            $branches[$branchName] = $branch
        }
        '^branch remove$' {
            $branches = Get-Alm4dConfigMap -Config $Config -Key 'branches'
            $name = [string]$p[0]
            $key = @($branches.Keys | Where-Object { [string]$_ -ieq $name } | Select-Object -First 1)
            if (-not $key) { Stop-Alm4d -ExitCode 4 -Code 'branch_not_found' -Message "Branch '$name' is not configured." }
            $branches.Remove($key[0])
        }
        '^environment add$|^environment set$' {
            $branches = Initialize-Alm4dConfigMap -Config $Config -Key 'branches'
            $name = [string]$p[0]
            $branchName = [string](Get-Alm4dIntentOption -Options $o -Name 'branch')
            if ([string]::IsNullOrWhiteSpace($branchName)) {
                $found = @($branches.Keys | Where-Object {
                        $candidate = $branches[$_]
                        $candidate -is [System.Collections.IDictionary] -and @(Get-Alm4dMapValue -Map $candidate -Key 'deploymentEnvironments' -Default @()) -contains $name
                    } | Select-Object -First 1)
                if ($found.Count -eq 0) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'Option --branch is required when the environment is not already assigned.' }
                $branchName = [string]$found[0]
            }
            $branchKey = @($branches.Keys | Where-Object { [string]$_ -ieq $branchName } | Select-Object -First 1)
            if (-not $branchKey) { Stop-Alm4d -ExitCode 4 -Code 'branch_not_found' -Message "Branch '$branchName' is not configured." }
            $branch = $branches[$branchKey[0]]
            $deployments = @(Get-Alm4dMapValue -Map $branch -Key 'deploymentEnvironments' -Default @() | ForEach-Object { [string]$_ })
            if ($type -eq 'environment add') {
                if ($deployments -contains $name) { Stop-Alm4d -ExitCode 4 -Code 'environment_exists' -Message "Environment '$name' is already assigned to branch '$branchName'." }
                $order = Get-Alm4dIntentOption -Options $o -Name 'order'
                if ($null -ne $order) {
                    $index = [Math]::Max(0, [Math]::Min($deployments.Count, [int]$order - 1))
                    $new = @()
                    if ($index -gt 0) { $new += $deployments[0..($index - 1)] }
                    $new += $name
                    if ($index -lt $deployments.Count) { $new += $deployments[$index..($deployments.Count - 1)] }
                    $deployments = $new
                }
                else { $deployments += $name }
                $branch['deploymentEnvironments'] = @($deployments)
                $actionPayload = @{ environment = $name; kind = 'deployment'; branch = $branchName; dataverseUrl = [string](Get-Alm4dIntentOption -Options $o -Name 'dataverse') }
                Add-Alm4dConfigIntentAction -Actions $actions -Type 'provider.environment.ensure' -Title "Ensure provider environment '$name'" -Summary 'Create or update the provider environment and its target variables.' -Payload $actionPayload
            }
            else {
                if (Test-Alm4dIntentOption -Options $o -Name 'compare-schedule') {
                    $enabled = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'compare-schedule')
                    $scheduled = @(Get-Alm4dMapValue -Map $branch -Key 'scheduledAnalysisEnvironments' -Default @() | ForEach-Object { [string]$_ } | Where-Object { $_ -ine $name })
                    if ($enabled) { $scheduled += $name }
                    $branch['scheduledAnalysisEnvironments'] = @($scheduled)
                }
                if ((Test-Alm4dIntentOption -Options $o -Name 'approval-mode') -or (Test-Alm4dIntentOption -Options $o -Name 'reviewer')) {
                    Add-Alm4dConfigIntentAction -Actions $actions -Type 'provider.environment.ensure' -Title "Update provider environment '$name'" -Summary 'Apply environment protection settings.' -Payload @{ environment = $name; kind = 'deployment'; branch = $branchName; approvalMode = [string](Get-Alm4dIntentOption -Options $o -Name 'approval-mode'); reviewer = @(Get-Alm4dIntentArray -Options $o -Name 'reviewer') }
                }
            }
        }
        '^environment remove$' {
            $branches = Get-Alm4dConfigMap -Config $Config -Key 'branches'
            $name = [string]$p[0]
            $branchName = [string](Get-Alm4dIntentOption -Options $o -Name 'branch')
            $removed = $false
            foreach ($key in @($branches.Keys)) {
                if ($branchName -and ([string]$key -ine $branchName)) { continue }
                $branch = $branches[$key]
                if ($branch -isnot [System.Collections.IDictionary]) { continue }
                $deployments = @(Get-Alm4dMapValue -Map $branch -Key 'deploymentEnvironments' -Default @() | ForEach-Object { [string]$_ } | Where-Object { $_ -ine $name })
                if (@(Get-Alm4dMapValue -Map $branch -Key 'deploymentEnvironments' -Default @()).Count -ne $deployments.Count) {
                    $branch['deploymentEnvironments'] = @($deployments)
                    $removed = $true
                }
                $scheduled = @(Get-Alm4dMapValue -Map $branch -Key 'scheduledAnalysisEnvironments' -Default @() | ForEach-Object { [string]$_ } | Where-Object { $_ -ine $name })
                if ($branch.Contains('scheduledAnalysisEnvironments')) { $branch['scheduledAnalysisEnvironments'] = @($scheduled) }
            }
            if (-not $removed) { Stop-Alm4d -ExitCode 4 -Code 'environment_not_found' -Message "Environment '$name' is not assigned to the selected branch." }
            Add-Alm4dConfigIntentAction -Actions $actions -Type 'provider.environment.remove' -Title "Remove provider environment '$name'" -Summary 'Remove the environment mapping from the provider.' -Payload @{ environment = $name; branch = $branchName } -Risk 'destructive'
        }
        '^identity add$' {
            $name = [string]$p[0]
            Add-Alm4dConfigIntentAction -Actions $actions -Type 'provider.identity.ensure' -Title "Ensure identity '$name'" -Summary 'Create or update the Entra application, federated credential and provider credentials.' -Payload @{ name = $name; auth = [string](Get-Alm4dIntentOption -Options $o -Name 'auth' -Default 'workload-identity'); appId = [string](Get-Alm4dIntentOption -Options $o -Name 'app-id'); tenantId = [string](Get-Alm4dIntentOption -Options $o -Name 'tenant') }
        }
        '^identity set$' {
            $name = [string]$p[0]
            Add-Alm4dConfigIntentAction -Actions $actions -Type 'provider.identity.ensure' -Title "Update identity '$name'" -Summary 'Update the identity authentication settings.' -Payload @{ name = $name; auth = [string](Get-Alm4dIntentOption -Options $o -Name 'auth'); appId = [string](Get-Alm4dIntentOption -Options $o -Name 'app-id'); tenantId = [string](Get-Alm4dIntentOption -Options $o -Name 'tenant') }
        }
        '^identity remove$' {
            $name = [string]$p[0]
            Add-Alm4dConfigIntentAction -Actions $actions -Type 'provider.identity.remove' -Title "Remove identity '$name'" -Summary 'Remove the identity and its provider credentials.' -Payload @{ name = $name } -Risk 'destructive'
        }
        '^identity bind$' {
            $name = [string]$p[0]
            $environment = [string](Get-Alm4dIntentOption -Options $o -Name 'environment')
            Add-Alm4dConfigIntentAction -Actions $actions -Type 'provider.identity.bind' -Title "Bind identity '$name' to environment '$environment'" -Summary 'Assign the identity and service account to the environment and verify Dataverse roles.' -Payload @{ name = $name; environment = $environment; serviceAccount = [string](Get-Alm4dIntentOption -Options $o -Name 'service-account'); serviceAccountBusinessUnit = [string](Get-Alm4dIntentOption -Options $o -Name 'service-account-business-unit'); setServiceAccountBusinessUnit = [bool](Test-Alm4dIntentOption -Options $o -Name 'service-account-business-unit') }
        }
        '^identity secret rotate$' {
            $name = [string]$p[0]
            $environment = [string](Get-Alm4dIntentOption -Options $o -Name 'environment')
            if (-not $environment) { $blockers.Add("Rotating the secret for '$name' requires --environment so the new value can be stored in the provider secret store.") }
            Add-Alm4dConfigIntentAction -Actions $actions -Type 'provider.identity.secret.rotate' -Title "Rotate client secret for '$name'" -Summary 'Create a new client secret and store it in the provider secret store.' -Payload @{ name = $name; environment = $environment } -Risk 'destructive'
        }
        '^value set$' {
            $environment = [string](Get-Alm4dIntentOption -Options $o -Name 'environment')
            $name = [string]$p[0]
            $secret = [bool](Get-Alm4dIntentOption -Options $o -Name 'secret' -Default $false)
            $value = [string](Get-Alm4dIntentOption -Options $o -Name 'value')
            $secretId = [string](Get-Alm4dIntentOption -Options $o -Name 'secret-id')
            if (-not $secretId -and $payload -is [System.Collections.IDictionary] -and $payload.Contains('secretId')) { $secretId = [string]$payload['secretId'] }
            if ($secret -and -not $secretId) { $blockers.Add("Secret input for '$name' is missing.") }
            Add-Alm4dConfigIntentAction -Actions $actions -Type 'provider.value.set' -Title "Set $(if ($secret) { 'secret' } else { 'value' }) '$name' in '$environment'" -Summary "Write the target-specific value to $environment." -Payload @{ environment = $environment; name = $name; secret = $secret; value = if ($secret) { '' } else { $value }; secretId = $secretId }
        }
        '^value unset$' {
            $environment = [string](Get-Alm4dIntentOption -Options $o -Name 'environment')
            $name = [string]$p[0]
            Add-Alm4dConfigIntentAction -Actions $actions -Type 'provider.value.remove' -Title "Remove value '$name' from '$environment'" -Summary 'Remove the provider variable or secret.' -Payload @{ environment = $environment; name = $name } -Risk 'destructive'
        }
        '^cmr add$|^cmr set$|^cmr remove$' {
            $list = @(Get-Alm4dConfigArray -Config $Config -Key 'cmrApps')
            $key = [string]$p[0]
            $index = Find-Alm4dEntryIndex -Entries $list -Property 'key' -Value $key
            if ($type -eq 'cmr add' -and $index -ge 0) { Stop-Alm4d -ExitCode 4 -Code 'cmr_app_exists' -Message "CMR app '$key' is already configured." -Hint 'Use cmr set to update it.' }
            if ($type -ne 'cmr add' -and $index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'cmr_app_not_found' -Message "CMR app '$key' is not configured." }
            if ($type -eq 'cmr remove') {
                Set-Alm4dConfigArray -Config $Config -Key 'cmrApps' -Value @(
                    for ($candidate = 0; $candidate -lt $list.Count; $candidate++) {
                        if ($candidate -ne $index) { $list[$candidate] }
                    }
                )
                break
            }
            if ($key -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "CMR app key '$key' must use letters, digits, '.', '_' or '-' and start with a letter or digit." }
            $entry = if ($index -ge 0) {
                if ($list[$index] -is [System.Collections.IDictionary]) { $list[$index] } else { [ordered]@{ key = [string]$list[$index] } }
            }
            else { [ordered]@{ key = $key; sourceNamePattern = '^' + [regex]::Escape($key) + '$'; deploymentMode = 'artifact'; roleAssignments = @() } }
            Set-Alm4dMapValue -Map $entry -Key 'key' -Value $key
            foreach ($pair in @(@('source-name-pattern', 'sourceNamePattern'), @('display-name', 'displayName'))) {
                if (Test-Alm4dIntentOption -Options $o -Name $pair[0]) {
                    $value = [string](Get-Alm4dIntentOption -Options $o -Name $pair[0])
                    if ([string]::IsNullOrWhiteSpace($value)) { Remove-Alm4dMapValue -Map $entry -Key $pair[1] }
                    else { Set-Alm4dMapValue -Map $entry -Key $pair[1] -Value $value.Trim() }
                }
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'deployment-mode') {
                $mode = ([string](Get-Alm4dIntentOption -Options $o -Name 'deployment-mode')).Trim().ToLowerInvariant()
                if ($mode -notin @('artifact', 'source')) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "CMR deployment mode '$mode' must be artifact or source." }
                Set-Alm4dMapValue -Map $entry -Key 'deploymentMode' -Value $mode
            }
            foreach ($jsonOption in @(
                    @('connection-reference-overrides-json', 'connectionReferenceOverrides', $false),
                    @('app-settings-json', 'appSettings', $false),
                    @('role-assignments-json', 'roleAssignments', $true)
                )) {
                if (Test-Alm4dIntentOption -Options $o -Name $jsonOption[0]) {
                    $parsed = ConvertFrom-Alm4dJsonOption -Value (Get-Alm4dIntentOption -Options $o -Name $jsonOption[0]) -Name $jsonOption[0] -Array:([bool]$jsonOption[2])
                    $isEmptyOption = if ($null -eq $parsed) {
                        $true
                    }
                    elseif ($parsed -is [System.Collections.IDictionary]) {
                        $parsed.Count -eq 0
                    }
                    elseif ($parsed -is [System.Array]) {
                        $parsed.Count -eq 0
                    }
                    else { $false }
                    if ($isEmptyOption) { Remove-Alm4dMapValue -Map $entry -Key $jsonOption[1] }
                    else { Set-Alm4dMapValue -Map $entry -Key $jsonOption[1] -Value $parsed }
                }
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'configuration-file') {
                $files = [System.Collections.Generic.List[object]]::new()
                foreach ($fileOption in @(Get-Alm4dIntentArray -Options $o -Name 'configuration-file')) {
                    $text = ([string]$fileOption).Trim()
                    if ([string]::IsNullOrWhiteSpace($text)) { continue }
                    $parts = @($text.Split('=', 2))
                    if ($parts.Count -eq 2) { $files.Add([ordered]@{ path = $parts[0].Trim().Replace('\', '/'); buildPath = $parts[1].Trim().Replace('\', '/') }) }
                    else { $files.Add($text.Replace('\', '/')) }
                }
                if ($files.Count -eq 0) { Remove-Alm4dMapValue -Map $entry -Key 'configurationFiles' }
                else { Set-Alm4dMapValue -Map $entry -Key 'configurationFiles' -Value @($files.ToArray()) }
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') {
                Set-Alm4dMapValue -Map $entry -Key 'dependsOn' -Value @(Get-Alm4dIntentArray -Options $o -Name 'depends-on')
            }
            if ($index -ge 0) { $list[$index] = $entry } else { $list += $entry }
            Set-Alm4dConfigArray -Config $Config -Key 'cmrApps' -Value $list
            if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') { Assert-Alm4dDeploymentOrderEdit -Config $Config }
        }
        '^solution add$|^solution set$' {
            $list = @(Get-Alm4dConfigArray -Config $Config -Key 'solutions')
            $name = [string]$p[0]
            $index = Find-Alm4dEntryIndex -Entries $list -Property 'name' -Value $name
            if ($type -eq 'solution add' -and $index -ge 0) { Stop-Alm4d -ExitCode 4 -Code 'solution_exists' -Message "Solution '$name' is already configured." }
            if ($type -eq 'solution set' -and $index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'solution_not_found' -Message "Solution '$name' is not configured." }
            $entry = if ($index -ge 0) { $list[$index] } else { [ordered]@{ name = $name } }
            if ($type -eq 'solution add' -and $entry -isnot [System.Collections.IDictionary]) { $entry = [ordered]@{ name = $name } }
            if (Test-Alm4dIntentOption -Options $o -Name 'unmanaged') { $entry['deployUnmanaged'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'unmanaged') }
            if (Test-Alm4dIntentOption -Options $o -Name 'unmanaged-cleanup') {
                $cleanupMode = [string](Get-Alm4dIntentOption -Options $o -Name 'unmanaged-cleanup')
                if ($cleanupMode -inotmatch '^(Remove|Delete)$') {
                    Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "unmanaged-cleanup must be 'Remove' or 'Delete'."
                }
                $entry['unmanagedCleanup'] = if ($cleanupMode -ieq 'Delete') { 'Delete' } else { 'Remove' }
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'service-account-key') { $entry['serviceAccountUpnConfigKey'] = [string](Get-Alm4dIntentOption -Options $o -Name 'service-account-key') }
            if (Test-Alm4dIntentOption -Options $o -Name 'publish-method') { $entry['codeAppPublishMethod'] = [string](Get-Alm4dIntentOption -Options $o -Name 'publish-method') }
            if (Test-Alm4dIntentOption -Options $o -Name 'check') {
                $check = if ($entry.Contains('solutionCheck') -and $entry['solutionCheck'] -is [System.Collections.IDictionary]) { $entry['solutionCheck'] } else { @{} }
                $check['enabled'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'check')
                $entry['solutionCheck'] = $check
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'code-app') { $entry['codeApps'] = @(Get-Alm4dIntentArray -Options $o -Name 'code-app') }
            if (Test-Alm4dIntentOption -Options $o -Name 'code-site') { $entry['codeSites'] = @(Get-Alm4dIntentArray -Options $o -Name 'code-site') }
            if ($index -ge 0) { $list[$index] = $entry } else { $list += $entry }
            Set-Alm4dConfigArray -Config $Config -Key 'solutions' -Value $list
        }
        '^solution code-site add$|^solution code-site set$|^solution code-site remove$' {
            $list = @(Get-Alm4dConfigArray -Config $Config -Key 'solutions')
            $solutionName = [string]$p[0]
            $solutionIndex = Find-Alm4dEntryIndex -Entries $list -Property 'name' -Value $solutionName
            if ($solutionIndex -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'solution_not_found' -Message "Solution '$solutionName' is not configured." }
            $solution = $list[$solutionIndex]
            $codeSites = @(Get-Alm4dMapValue -Map $solution -Key 'codeSites' -Default @())
            $path = ([string]$p[1]).Trim().Replace('\', '/').TrimEnd('/')
            if ([string]::IsNullOrWhiteSpace($path)) { Stop-Alm4d -ExitCode 2 -Code 'missing_argument' -Message 'A code site path is required.' }
            $index = -1
            for ($candidate = 0; $candidate -lt $codeSites.Count; $candidate++) {
                $candidatePath = if ($codeSites[$candidate] -is [System.Collections.IDictionary]) { [string]$codeSites[$candidate]['path'] } else { [string]$codeSites[$candidate] }
                if ($candidatePath.Trim().Replace('\', '/').TrimEnd('/') -ieq $path) { $index = $candidate; break }
            }
            if ($type -eq 'solution code-site add' -and $index -ge 0) { Stop-Alm4d -ExitCode 4 -Code 'code_site_exists' -Message "Code site '$path' is already configured for solution '$solutionName'." }
            if ($type -ne 'solution code-site add' -and $index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'code_site_not_found' -Message "Code site '$path' is not configured for solution '$solutionName'." }
            if ($type -eq 'solution code-site remove') {
                $solution['codeSites'] = @($codeSites | Where-Object { $_ -ne $codeSites[$index] })
            }
            else {
                $entry = if ($index -ge 0 -and $codeSites[$index] -is [System.Collections.IDictionary]) {
                    $codeSites[$index]
                }
                else {
                    [ordered]@{ path = $path }
                }
                $entry['path'] = $path
                if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') { $entry['dependsOn'] = @(Get-Alm4dIntentArray -Options $o -Name 'depends-on') }
                if ($index -ge 0) { $codeSites[$index] = $entry } else { $codeSites += $entry }
                $solution['codeSites'] = @($codeSites)
                if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') { Assert-Alm4dDeploymentOrderEdit -Config $Config }
            }
        }
        '^solution remove$' {
            $list = @(Get-Alm4dConfigArray -Config $Config -Key 'solutions')
            $index = Find-Alm4dEntryIndex -Entries $list -Property 'name' -Value ([string]$p[0])
            if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'solution_not_found' -Message "Solution '$($p[0])' is not configured." }
            $new = @($list | Where-Object { $_ -ne $list[$index] })
            Set-Alm4dConfigArray -Config $Config -Key 'solutions' -Value $new
        }
        '^solution move$' {
            $list = [System.Collections.Generic.List[object]]::new()
            foreach ($entry in @(Get-Alm4dConfigArray -Config $Config -Key 'solutions')) { $list.Add($entry) }
            $name = [string]$p[0]
            $index = Find-Alm4dEntryIndex -Entries $list.ToArray() -Property 'name' -Value $name
            if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'solution_not_found' -Message "Solution '$name' is not configured." }
            $entry = $list[$index]
            $list.RemoveAt($index)
            $targetIndex = $list.Count
            if (Test-Alm4dIntentOption -Options $o -Name 'before') {
                $targetIndex = Find-Alm4dEntryIndex -Entries $list.ToArray() -Property 'name' -Value ([string](Get-Alm4dIntentOption -Options $o -Name 'before'))
                if ($targetIndex -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'solution_not_found' -Message "Solution '$($o['before'])' is not configured." }
            }
            elseif (Test-Alm4dIntentOption -Options $o -Name 'after') {
                $after = Find-Alm4dEntryIndex -Entries $list.ToArray() -Property 'name' -Value ([string](Get-Alm4dIntentOption -Options $o -Name 'after'))
                if ($after -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'solution_not_found' -Message "Solution '$($o['after'])' is not configured." }
                $targetIndex = $after + 1
            }
            elseif (Test-Alm4dIntentOption -Options $o -Name 'index') {
                $targetIndex = [Math]::Max(0, [Math]::Min($list.Count, [int](Get-Alm4dIntentOption -Options $o -Name 'index') - 1))
            }
            $list.Insert($targetIndex, $entry)
            Set-Alm4dConfigArray -Config $Config -Key 'solutions' -Value $list.ToArray()
        }
        '^solution mapping add$|^solution mapping set$|^solution mapping remove$|^solution mapping show$|^solution mapping list$' {
            $list = @(Get-Alm4dConfigArray -Config $Config -Key 'solutions')
            $solutionName = [string]$p[0]
            $solutionIndex = Find-Alm4dEntryIndex -Entries $list -Property 'name' -Value $solutionName
            if ($solutionIndex -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'solution_not_found' -Message "Solution '$solutionName' is not configured." }
            $solution = $list[$solutionIndex]
            $mappings = @(Get-Alm4dMapValue -Map $solution -Key 'mappings' -Default @())
            if ($type -eq 'solution mapping remove') {
                $source = [string](Get-Alm4dIntentOption -Options $o -Name 'source')
                $index = -1
                for ($i = 0; $i -lt $mappings.Count; $i++) { if ([string](Get-Alm4dMapValue -Map $mappings[$i] -Key 'source') -ieq $source) { $index = $i; break } }
                if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'mapping_not_found' -Message "Mapping with source '$source' was not found in '$solutionName'." }
                $solution['mappings'] = @($mappings | Where-Object { $_ -ne $mappings[$index] })
            }
            else {
                if ($type -eq 'solution mapping add') {
                    $mappingType = [string](Get-Alm4dIntentOption -Options $o -Name 'type')
                    if ($mappingType -notin @('Folder', 'FileToFile', 'FileToPath')) { Stop-Alm4d -ExitCode 2 -Code 'invalid_mapping_type' -Message 'Mapping type must be Folder, FileToFile or FileToPath.' }
                    if (-not (Test-Alm4dIntentOption -Options $o -Name 'source') -or -not (Test-Alm4dIntentOption -Options $o -Name 'destination')) {
                        Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'Mapping add requires --source and --destination.'
                    }
                    $mapping = [ordered]@{ type = $mappingType; source = [string](Get-Alm4dIntentOption -Options $o -Name 'source'); destination = [string](Get-Alm4dIntentOption -Options $o -Name 'destination') }
                    $mappings += $mapping
                }
                else {
                    $source = [string](Get-Alm4dIntentOption -Options $o -Name 'source')
                    $index = -1
                    for ($i = 0; $i -lt $mappings.Count; $i++) { if ([string](Get-Alm4dMapValue -Map $mappings[$i] -Key 'source') -ieq $source) { $index = $i; break } }
                    if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'mapping_not_found' -Message "Mapping with source '$source' was not found in '$solutionName'." }
                    $mapping = $mappings[$index]
                    if (Test-Alm4dIntentOption -Options $o -Name 'destination') { $mapping['destination'] = [string](Get-Alm4dIntentOption -Options $o -Name 'destination') }
                    if (Test-Alm4dIntentOption -Options $o -Name 'type') { $mapping['type'] = [string](Get-Alm4dIntentOption -Options $o -Name 'type') }
                }
                $currentIndex = if ($type -eq 'solution mapping set') { $index } else { -1 }
                if (Test-Alm4dIntentOption -Options $o -Name 'build-executable') {
                    $build = if ($currentIndex -ge 0 -and $mapping.Contains('buildCommand') -and $mapping['buildCommand'] -is [System.Collections.IDictionary]) { $mapping['buildCommand'] } else { [ordered]@{} }
                    $build['executable'] = [string](Get-Alm4dIntentOption -Options $o -Name 'build-executable')
                    if (Test-Alm4dIntentOption -Options $o -Name 'build-name') { $build['name'] = [string](Get-Alm4dIntentOption -Options $o -Name 'build-name') }
                    if (Test-Alm4dIntentOption -Options $o -Name 'build-arguments') { $build['arguments'] = @(Get-Alm4dIntentArray -Options $o -Name 'build-arguments') }
                    if (Test-Alm4dIntentOption -Options $o -Name 'build-working-directory') { $build['workingDirectory'] = [string](Get-Alm4dIntentOption -Options $o -Name 'build-working-directory') }
                    if (Test-Alm4dIntentOption -Options $o -Name 'build-parallel') { $build['parallel'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'build-parallel') }
                    $mapping['buildCommand'] = $build
                }
                if ($type -eq 'solution mapping add') {
                    $solution['mappings'] = @($mappings)
                }
                elseif ($currentIndex -ge 0) {
                    $mappings[$currentIndex] = $mapping
                    $solution['mappings'] = @($mappings)
                }
            }
        }
        '^solution-check set$' {
            $map = if ((Get-Alm4dMapValue -Map $Config -Key 'solutionCheck') -is [System.Collections.IDictionary]) { Get-Alm4dMapValue -Map $Config -Key 'solutionCheck' } else { [ordered]@{} }
            if (Test-Alm4dIntentOption -Options $o -Name 'enabled') { $map['enabled'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'enabled') }
            if (Test-Alm4dIntentOption -Options $o -Name 'geo') { $map['geo'] = [string](Get-Alm4dIntentOption -Options $o -Name 'geo') }
            if (Test-Alm4dIntentOption -Options $o -Name 'fail-threshold') { $map['failThreshold'] = [string](Get-Alm4dIntentOption -Options $o -Name 'fail-threshold') }
            if (Test-Alm4dIntentOption -Options $o -Name 'rule-set') { $map['ruleSet'] = [string](Get-Alm4dIntentOption -Options $o -Name 'rule-set') }
            if (Test-Alm4dIntentOption -Options $o -Name 'max-parallel') { $map['maxParallel'] = [int](Get-Alm4dIntentOption -Options $o -Name 'max-parallel') }
            if (Test-Alm4dIntentOption -Options $o -Name 'excluded-file') { $map['excludedFiles'] = @(Get-Alm4dIntentArray -Options $o -Name 'excluded-file') }
            Set-Alm4dMapValue -Map $Config -Key 'solutionCheck' -Value $map
        }
        '^d365-app add$|^d365-app set$|^d365-app remove$' {
            $list = @(Get-Alm4dConfigArray -Config $Config -Key 'd365Apps')
            $name = [string]$p[0]
            $index = Find-Alm4dEntryIndex -Entries $list -Property 'uniqueName' -Value $name
            if ($type -eq 'd365-app add' -and $index -ge 0) { Stop-Alm4d -ExitCode 4 -Code 'app_exists' -Message "Dynamics 365 app '$name' is already configured." }
            if ($type -ne 'd365-app add' -and $index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'app_not_found' -Message "Dynamics 365 app '$name' is not configured." }
            if ($type -eq 'd365-app remove') { Set-Alm4dConfigArray -Config $Config -Key 'd365Apps' -Value @($list | Where-Object { $_ -ne $list[$index] }) }
            else {
                $entry = if ($index -ge 0) { $list[$index] } else { [ordered]@{ uniqueName = $name; minimumVersion = '' } }
                if (Test-Alm4dIntentOption -Options $o -Name 'minimum-version') { $entry['minimumVersion'] = [string](Get-Alm4dIntentOption -Options $o -Name 'minimum-version') }
                if ($index -ge 0) { $list[$index] = $entry } else { $list += $entry }
                Set-Alm4dConfigArray -Config $Config -Key 'd365Apps' -Value $list
            }
        }
        '^classic-pages add$|^classic-pages set$|^classic-pages remove$' {
            $list = @(Get-Alm4dConfigArray -Config $Config -Key 'classicPowerPagesSites')
            $name = [string]$p[0]
            $index = Find-Alm4dEntryIndex -Entries $list -Property 'name' -Value $name
            if ($type -eq 'classic-pages add' -and $index -ge 0) { Stop-Alm4d -ExitCode 4 -Code 'site_exists' -Message "Classic Power Pages site '$name' is already configured." }
            if ($type -ne 'classic-pages add' -and $index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'site_not_found' -Message "Classic Power Pages site '$name' is not configured." }
            if ($type -eq 'classic-pages remove') { Set-Alm4dConfigArray -Config $Config -Key 'classicPowerPagesSites' -Value @($list | Where-Object { $_ -ne $list[$index] }) }
            else {
                if ($type -eq 'classic-pages add' -and -not (Test-Alm4dIntentOption -Options $o -Name 'path')) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'Classic Power Pages site add requires --path.' }
                $entry = if ($index -ge 0) { $list[$index] } else { [ordered]@{ name = $name } }
                foreach ($pair in @(@('path', 'path'), @('website-id', 'websiteId'), @('model-version', 'modelVersion'))) {
                    if (Test-Alm4dIntentOption -Options $o -Name $pair[0]) { $entry[$pair[1]] = [string](Get-Alm4dIntentOption -Options $o -Name $pair[0]) }
                }
                if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') {
                    $entry['dependsOn'] = @(Get-Alm4dIntentArray -Options $o -Name 'depends-on')
                }
                if ($index -ge 0) { $list[$index] = $entry } else { $list += $entry }
                Set-Alm4dConfigArray -Config $Config -Key 'classicPowerPagesSites' -Value $list
                if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') { Assert-Alm4dDeploymentOrderEdit -Config $Config }
            }
        }
        '^data convert-cmt$' {
            $list = [System.Collections.Generic.List[object]]::new()
            foreach ($item in @(Get-Alm4dConfigArray -Config $Config -Key 'data')) { $list.Add($item) }
            $existingTables = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($item in $list) {
                if ($item -is [string]) {
                    $null = $existingTables.Add($item.Trim())
                }
                elseif ($item -is [System.Collections.IDictionary]) {
                    $null = $existingTables.Add((Get-SetupDataTableName -Entry $item))
                }
            }
            $skippedTables = [System.Collections.Generic.List[string]]::new()
            $addedCount = 0
            foreach ($converted in @($payload['convertedEntries'])) {
                if ($converted -isnot [System.Collections.IDictionary]) {
                    Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'The CMT schema conversion produced an invalid data entry.'
                }
                $tableName = [string](Get-OptionalObjectPropertyValue -InputObject $converted -PropertyName 'tableName')
                if (-not $existingTables.Add($tableName)) {
                    $skippedTables.Add($tableName)
                    continue
                }
                $entry = [ordered]@{}
                foreach ($key in @($converted.Keys)) { $entry[[string]$key] = $converted[$key] }
                $list.Add($entry)
                $addedCount++
            }
            if ($addedCount -eq 0) {
                Stop-Alm4d -ExitCode 4 -Code 'data_exists' -Message 'Every table in the CMT schema is already configured.' -Hint 'Use data set to edit an existing entry or remove it before converting the schema again.'
            }
            Set-Alm4dConfigArray -Config $Config -Key 'data' -Value $list.ToArray()
            $schemaDisplay = [string]$payload['schemaPath']
            foreach ($warning in @($payload['schemaWarnings'])) {
                if (-not [string]::IsNullOrWhiteSpace([string]$warning)) { $warnings.Add("CMT schema '$schemaDisplay': $warning") }
            }
            if ($skippedTables.Count -gt 0) {
                $warnings.Add("Skipped CMT schema tables already configured: $((@($skippedTables) | Sort-Object -Unique) -join ', ').")
            }
        }
        '^data parallel set$' {
            if (-not (Test-Alm4dIntentOption -Options $o -Name 'max-parallel')) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'data parallel set requires --max-parallel 1-8.' }
            $maxParallel = [int](Get-Alm4dIntentOption -Options $o -Name 'max-parallel')
            if ($maxParallel -lt 1 -or $maxParallel -gt 8) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'dataJobs.maxParallel must be an integer between 1 and 8.' }
            $dataJobs = Initialize-Alm4dConfigMap -Config $Config -Key 'dataJobs'
            $dataJobs['maxParallel'] = $maxParallel
        }
        '^data add$|^data set$|^data remove$' {
            $list = @(Get-Alm4dConfigArray -Config $Config -Key 'data')
            $name = [string]$p[0]
            $index = Find-Alm4dEntryIndex -Entries $list -Property 'name' -Value $name
            if ($type -eq 'data set' -and $index -lt 0) { $index = Find-Alm4dEntryIndex -Entries $list -Property 'tableName' -Value $name }
            if ($type -eq 'data add' -and $index -ge 0) { Stop-Alm4d -ExitCode 4 -Code 'data_exists' -Message "Data entry '$name' is already configured." }
            if ($type -eq 'data remove') {
                if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'data_not_found' -Message "Data entry '$name' is not configured." }
                Set-Alm4dConfigArray -Config $Config -Key 'data' -Value @($list | Where-Object { $_ -ne $list[$index] })
            }
            else {
                $table = [string](Get-Alm4dIntentOption -Options $o -Name 'table' -Default $(if ($name -match '^[a-z0-9]+_') { $name } else { '' }))
                if ($type -eq 'data add' -and -not $table) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'Data add requires --table <logical table name>.' }
                $entry = if ($index -ge 0) {
                    # A legacy entry may be a bare table name string; promote it to a
                    # hashtable before adding or replacing properties.
                    if ($list[$index] -is [System.Collections.IDictionary]) { $list[$index] }
                    else { [ordered]@{ tableName = [string]$list[$index] } }
                }
                else { [ordered]@{ tableName = $table; name = $name } }
                if ($table) { $entry['tableName'] = $table }
                $fieldMap = @{
                    'path' = 'path'; 'fetch-xml' = 'fetchXml'; 'depends-on' = 'dependsOn'; 'columns' = 'columns'; 'exclude-columns' = 'excludeColumns';
                    'upsert' = 'upsert'; 'create-only' = 'createOnly'; 'no-update' = 'noUpdate'; 'no-create' = 'noCreate'; 'active-only' = 'activeOnly'; 'top' = 'top'; 'order-by' = 'orderBy'
                }
                foreach ($key in $fieldMap.Keys) {
                    if (Test-Alm4dIntentOption -Options $o -Name $key) {
                        $value = Get-Alm4dIntentOption -Options $o -Name $key
                        if ($key -in @('depends-on', 'columns', 'exclude-columns')) { $entry[$fieldMap[$key]] = @(Get-Alm4dIntentArray -Options $o -Name $key) }
                        elseif ($key -in @('upsert', 'create-only', 'no-update', 'no-create', 'active-only')) { $entry[$fieldMap[$key]] = ConvertTo-Alm4dBool -Value $value }
                        elseif ($key -eq 'top') { $entry[$fieldMap[$key]] = [int]$value }
                        else { $entry[$fieldMap[$key]] = [string]$value }
                    }
                }
                if ($index -ge 0) { $list[$index] = $entry } else { $list += $entry }
                Set-Alm4dConfigArray -Config $Config -Key 'data' -Value $list
                if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') { Assert-Alm4dDeploymentOrderEdit -Config $Config }
            }
        }
        '^asset add$|^asset remove$' {
            $list = [System.Collections.Generic.List[string]]::new()
            foreach ($item in @(Get-Alm4dConfigArray -Config $Config -Key 'assets')) { $list.Add([string]$item) }
            $value = [string]$p[0]
            if ($type -eq 'asset add') {
                if (-not $list.Contains($value)) { $list.Add($value) }
            }
            else {
                if (-not $list.Contains($value)) { Stop-Alm4d -ExitCode 4 -Code 'asset_not_found' -Message "Asset '$value' is not configured." }
                $null = $list.Remove($value)
            }
            Set-Alm4dConfigArray -Config $Config -Key 'assets' -Value $list.ToArray()
        }
        '^hook set$|^hook remove$' {
            $stage = [string]$p[0]
            $validStages = @(Get-Alm4dHookStageCatalog)
            if (-not (Get-AlmHookStageOperation -Stage $stage)) { Stop-Alm4d -ExitCode 2 -Code 'invalid_hook_stage' -Message "Unknown hook stage '$stage'." -Hint "Use one of: $($validStages -join ', ')." }
            $hooks = Initialize-Alm4dConfigMap -Config $Config -Key 'hooks'
            $stageKey = @($hooks.Keys | Where-Object { [string]$_ -ieq $stage } | Select-Object -First 1)
            if ($stageKey.Count -gt 0) { $stage = [string]$stageKey[0] }
            $nameSpecified = Test-Alm4dIntentOption -Options $o -Name 'name'
            $entryName = ([string](Get-Alm4dIntentOption -Options $o -Name 'name')).Trim()
            if ($type -eq 'hook remove') {
                if ($nameSpecified) {
                    if ([string]::IsNullOrWhiteSpace($entryName)) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'hook remove --name requires a non-empty entry name.' }
                    $entries = @(Get-Alm4dHookStageEntry -Value (Get-Alm4dMapValue -Map $hooks -Key $stage -Default @()))
                    $removed = @($entries | Where-Object { (Test-Alm4dNamedHookEntry -Entry $_) -and [string]$_['name'] -ieq $entryName })
                    if ($removed.Count -eq 0) { Stop-Alm4d -ExitCode 4 -Code 'hook_entry_not_found' -Message "Hook entry '$entryName' is not configured for stage '$stage'." }
                    Set-Alm4dMapValue -Map $hooks -Key $stage -Value @($entries | Where-Object { -not ((Test-Alm4dNamedHookEntry -Entry $_) -and [string]$_['name'] -ieq $entryName) })
                }
                else {
                    Set-Alm4dMapValue -Map $hooks -Key $stage -Value @()
                }
            }
            else {
                $scripts = @(Get-Alm4dIntentArray -Options $o -Name 'path' | ForEach-Object { ([string]$_).Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                if ($nameSpecified) {
                    if ($entryName -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]*$') {
                        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Hook entry name '$entryName' must start with a letter or digit and contain only letters, digits, '_', '.' and '-'."
                    }
                    if ($scripts.Count -ne 1) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'hook set --name requires exactly one --path for the named entry.' }
                    $entries = @(Get-Alm4dHookStageEntry -Value (Get-Alm4dMapValue -Map $hooks -Key $stage -Default @()))
                    $entryIndex = -1
                    for ($candidate = 0; $candidate -lt $entries.Count; $candidate++) {
                        if ((Test-Alm4dNamedHookEntry -Entry $entries[$candidate]) -and [string]$entries[$candidate]['name'] -ieq $entryName) { $entryIndex = $candidate; break }
                    }
                    $entry = if ($entryIndex -ge 0) { $entries[$entryIndex] } else { [ordered]@{ name = $entryName } }
                    $entry['name'] = $entryName
                    $entry['script'] = $scripts[0]
                    if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') {
                        $entry['dependsOn'] = @(Get-Alm4dIntentArray -Options $o -Name 'depends-on')
                    }
                    if ($entryIndex -ge 0) { $entries[$entryIndex] = $entry } else { $entries += $entry }
                    Set-Alm4dMapValue -Map $hooks -Key $stage -Value @($entries)
                    # Adding a named entry changes the deployment plan, so resolve it
                    # before the intent is staged or written.
                    Assert-Alm4dDeploymentOrderEdit -Config $Config
                }
                else {
                    if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') {
                        Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'hook set --depends-on requires --name so the dependency belongs to one named step.'
                    }
                    if ($scripts.Count -eq 0) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'hook set requires at least one --path.' }
                    $existing = @(Get-Alm4dHookStageEntry -Value (Get-Alm4dMapValue -Map $hooks -Key $stage -Default @()))
                    if (@($existing | Where-Object { Test-Alm4dNamedHookEntry -Entry $_ }).Count -gt 0) {
                        Stop-Alm4d -ExitCode 4 -Code 'named_hooks_present' -Message "Hook stage '$stage' contains named entries, so setting plain script paths would discard them." -Hint 'Add or update one named step with --name and --path, or remove the stage with hook remove before replacing every entry.'
                    }
                    Set-Alm4dMapValue -Map $hooks -Key $stage -Value $(if ($scripts.Count -eq 1) { $scripts[0] } else { @($scripts) })
                }
            }
        }
        '^sharepoint add$|^sharepoint set$|^sharepoint remove$' {
            $root = Initialize-Alm4dConfigMap -Config $Config -Key 'sharepointpnp'
            $sets = @(Get-Alm4dMapValue -Map $root -Key 'sets' -Default @())
            $name = [string]$p[0]
            $index = Find-Alm4dEntryIndex -Entries $sets -Property 'name' -Value $name
            if ($type -eq 'sharepoint remove') {
                if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'sharepoint_set_not_found' -Message "SharePoint PnP set '$name' is not configured." }
                $root['sets'] = @($sets | Where-Object { $_ -ne $sets[$index] })
            }
            else {
                if ($type -eq 'sharepoint add' -and $index -ge 0) { Stop-Alm4d -ExitCode 4 -Code 'sharepoint_set_exists' -Message "SharePoint PnP set '$name' is already configured." }
                if ($type -eq 'sharepoint set' -and $index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'sharepoint_set_not_found' -Message "SharePoint PnP set '$name' is not configured." }
                $entry = if ($index -ge 0) { $sets[$index] } else { [ordered]@{ name = $name } }
                if ($type -eq 'sharepoint add' -and -not (Test-Alm4dIntentOption -Options $o -Name 'path')) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'sharepoint add requires --path.' }
                if (Test-Alm4dIntentOption -Options $o -Name 'path') { $entry['path'] = [string](Get-Alm4dIntentOption -Options $o -Name 'path') }
                if (Test-Alm4dIntentOption -Options $o -Name 'site-url-env') { $entry['siteUrlEnvironmentVariable'] = [string](Get-Alm4dIntentOption -Options $o -Name 'site-url-env') }
                if (Test-Alm4dIntentOption -Options $o -Name 'export') { $entry['export'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'export') }
                if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') { $entry['dependsOn'] = @(Get-Alm4dIntentArray -Options $o -Name 'depends-on') }
                if ($index -ge 0) { $sets[$index] = $entry } else { $sets += $entry }
                $root['sets'] = @($sets)
                if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') { Assert-Alm4dDeploymentOrderEdit -Config $Config }
            }
        }
        '^fabric add$|^fabric set$|^fabric remove$' {
            $root = Initialize-Alm4dConfigMap -Config $Config -Key 'fabric'
            $items = @(Get-Alm4dMapValue -Map $root -Key 'workspaces' -Default @())
            $name = [string]$p[0]
            $index = Find-Alm4dEntryIndex -Entries $items -Property 'name' -Value $name
            if ($type -eq 'fabric remove') {
                if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'fabric_workspace_not_found' -Message "Fabric workspace '$name' is not configured." }
                $root['workspaces'] = @($items | Where-Object { $_ -ne $items[$index] })
            }
            else {
                if ($type -eq 'fabric add' -and $index -ge 0) { Stop-Alm4d -ExitCode 4 -Code 'fabric_workspace_exists' -Message "Fabric workspace '$name' is already configured." }
                if ($type -eq 'fabric set' -and $index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'fabric_workspace_not_found' -Message "Fabric workspace '$name' is not configured." }
                $entry = if ($index -ge 0) { $items[$index] } else { [ordered]@{ name = $name } }
                if ($type -eq 'fabric add' -and -not (Test-Alm4dIntentOption -Options $o -Name 'path')) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'fabric add requires --path.' }
                if ($type -eq 'fabric add' -and -not (Test-Alm4dIntentOption -Options $o -Name 'workspace-id-env')) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'fabric add requires --workspace-id-env.' }
                if (Test-Alm4dIntentOption -Options $o -Name 'path') { $entry['path'] = [string](Get-Alm4dIntentOption -Options $o -Name 'path') }
                if (Test-Alm4dIntentOption -Options $o -Name 'workspace-id-env') { $entry['workspaceIdEnvironmentVariable'] = [string](Get-Alm4dIntentOption -Options $o -Name 'workspace-id-env') }
                if (Test-Alm4dIntentOption -Options $o -Name 'item-types') {
                    $itemTypes = @(Get-Alm4dIntentArray -Options $o -Name 'item-types' | ForEach-Object { [string]$_ })
                    if ($itemTypes.Count -gt 0) { $entry['itemTypes'] = @($itemTypes) }
                    elseif ($entry.Contains('itemTypes')) { $entry.Remove('itemTypes') }
                }
                if (Test-Alm4dIntentOption -Options $o -Name 'parameter-file') { $entry['parameterFile'] = [string](Get-Alm4dIntentOption -Options $o -Name 'parameter-file') }
                if (Test-Alm4dIntentOption -Options $o -Name 'unpublish') { $entry['unpublish'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'unpublish') }
                if (-not $entry.Contains('parameterFile')) { $entry['parameterFile'] = '' }
                if (-not $entry.Contains('unpublish')) { $entry['unpublish'] = $false }
                if ($index -ge 0) { $items[$index] = $entry } else { $items += $entry }
                $root['workspaces'] = @($items)
            }
            $fabricConfiguration = Get-SetupFabricConfiguration -Config $Config
            $issues = @(Test-SetupFabricConfiguration -Configuration $fabricConfiguration | Where-Object Severity -eq 'Error')
            if ($issues.Count -gt 0) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message ([string]$issues[0].Message) }
        }
        '^assurance set$' {
            $root = Initialize-Alm4dConfigMap -Config $Config -Key 'deploymentAssurance'
            if (Test-Alm4dIntentOption -Options $o -Name 'preflight') { $root['preflight'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'preflight') }
            if (Test-Alm4dIntentOption -Options $o -Name 'verification') { $root['verification'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'verification') }
            $backup = if ($root.Contains('backup') -and $root['backup'] -is [System.Collections.IDictionary]) { $root['backup'] } else { [ordered]@{} }
            if (Test-Alm4dIntentOption -Options $o -Name 'clear-backup-environments') { $backup['environments'] = @() }
            if (Test-Alm4dIntentOption -Options $o -Name 'backup-environment') {
                $backup['environments'] = @(Get-Alm4dIntentArray -Options $o -Name 'backup-environment' | ForEach-Object { [string]$_ })
            }
            $root['backup'] = $backup
            if (-not $root.Contains('preflight')) { $root['preflight'] = $false }
            if (-not $root.Contains('verification')) { $root['verification'] = $false }
            $assuranceConfiguration = Get-SetupDeploymentAssuranceConfiguration -Config $Config
            $knownAssuranceEnvironments = @(Get-SetupDeploymentAssuranceKnownEnvironmentNameFromConfig -Config $Config)
            $issues = @(Test-SetupDeploymentAssuranceConfiguration -Configuration $assuranceConfiguration -KnownEnvironments $knownAssuranceEnvironments | Where-Object Severity -eq 'Error')
            if ($issues.Count -gt 0) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message ([string]$issues[0].Message) }
        }
        '^infrastructure-module add$|^infrastructure-module set$|^infrastructure-module remove$' {
            $list = @(Get-Alm4dConfigArray -Config $Config -Key 'modules')
            $path = [string]$p[0]
            $index = Find-Alm4dEntryIndex -Entries $list -Property 'path' -Value $path
            if ($type -eq 'infrastructure-module add' -and $index -ge 0) { Stop-Alm4d -ExitCode 4 -Code 'module_exists' -Message "Infrastructure module '$path' is already configured." }
            if ($type -ne 'infrastructure-module add' -and $index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'module_not_found' -Message "Infrastructure module '$path' is not configured." }
            if ($type -eq 'infrastructure-module remove') { Set-Alm4dConfigArray -Config $Config -Key 'modules' -Value @($list | Where-Object { $_ -ne $list[$index] }) }
            else {
                if ($type -eq 'infrastructure-module add' -and -not (Test-Alm4dIntentOption -Options $o -Name 'type')) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'infrastructure-module add requires --type bicep|terraform.' }
                $entry = if ($index -ge 0) { $list[$index] } else { [ordered]@{ type = 'bicep'; path = $path } }
                if (Test-Alm4dIntentOption -Options $o -Name 'type') { $entry['type'] = [string](Get-Alm4dIntentOption -Options $o -Name 'type') }
                if (Test-Alm4dIntentOption -Options $o -Name 'scope-type') {
                    $scope = if ($entry.Contains('scope') -and $entry['scope'] -is [System.Collections.IDictionary]) { $entry['scope'] } else { [ordered]@{} }
                    $scope['type'] = [string](Get-Alm4dIntentOption -Options $o -Name 'scope-type')
                    if (Test-Alm4dIntentOption -Options $o -Name 'subscription-id') { $scope['subscriptionId'] = [string](Get-Alm4dIntentOption -Options $o -Name 'subscription-id') }
                    if (Test-Alm4dIntentOption -Options $o -Name 'resource-group') { $scope['resourceGroup'] = [string](Get-Alm4dIntentOption -Options $o -Name 'resource-group') }
                    $entry['scope'] = $scope
                }
                if (Test-Alm4dIntentOption -Options $o -Name 'parameters-json') {
                    try { $entry['parameters'] = (Get-Alm4dIntentOption -Options $o -Name 'parameters-json') | ConvertFrom-Json -AsHashtable -Depth 20 -ErrorAction Stop }
                    catch { Stop-Alm4d -ExitCode 2 -Code 'invalid_json' -Message "--parameters-json is not valid JSON: $($_.Exception.Message)" }
                }
                if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') { $entry['dependsOn'] = @(Get-Alm4dIntentArray -Options $o -Name 'depends-on') }
                if ($index -ge 0) { $list[$index] = $entry } else { $list += $entry }
                Set-Alm4dConfigArray -Config $Config -Key 'modules' -Value $list
                if (Test-Alm4dIntentOption -Options $o -Name 'depends-on') { Assert-Alm4dDeploymentOrderEdit -Config $Config }
            }
        }
        '^setting set$|^setting unset$' {
            $phaseMap = @{
                'organization' = 'organizationSettings'; 'post-deploy-organization' = 'postDeployOrganizationSettings';
                'orgdb' = 'orgDbOrgSettings'; 'post-deploy-orgdb' = 'postDeployOrgDbOrgSettings';
                'power-platform' = 'powerPlatformSettings'; 'post-deploy-power-platform' = 'postDeployPowerPlatformSettings'
            }
            $phase = [string](Get-Alm4dIntentOption -Options $o -Name 'phase' -Default 'organization')
            if (-not $phaseMap.ContainsKey($phase)) { Stop-Alm4d -ExitCode 2 -Code 'invalid_phase' -Message "Unknown settings phase '$phase'." -Hint "Use one of: $(@($phaseMap.Keys) -join ', ')." }
            $rootKey = $phaseMap[$phase]
            $map = Initialize-Alm4dConfigMap -Config $Config -Key $rootKey
            $key = [string]$p[0]
            if (Test-Alm4dIntentOption -Options $o -Name 'value') {
                $text = [string](Get-Alm4dIntentOption -Options $o -Name 'value')
                $parsed = ConvertFrom-AlmSetupPowerShellDataValue -Text $text
                Set-Alm4dMapValue -Map $map -Key $key -Value $parsed
            }
            elseif ($type -eq 'setting unset') {
                foreach ($candidate in @($map.Keys | Where-Object { [string]$_ -ieq $key })) { $map.Remove($candidate) }
            }
            else { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'setting set requires --value.' }
        }
        '^runner set$' {
            $providerName = [string](Get-Alm4dIntentOption -Options $o -Name 'provider' -Default '')
            if ($providerName -notin @('GitHub', 'azDO', 'GitLab')) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'runner set requires --provider GitHub|azDO|GitLab.' }
            $scope = [string](Get-Alm4dIntentOption -Options $o -Name 'scope' -Default 'default')
            $runner = Initialize-Alm4dConfigMap -Config $Config -Key 'runner'
            $providerMap = if ($runner.Contains($providerName) -and $runner[$providerName] -is [System.Collections.IDictionary]) { $runner[$providerName] } else { [ordered]@{ default = [ordered]@{}; jobs = [ordered]@{} } }
            $entry = [ordered]@{}
            if ($providerName -eq 'GitHub') {
                if (Test-Alm4dIntentOption -Options $o -Name 'runs-on') { $entry['runsOn'] = @(Get-Alm4dIntentArray -Options $o -Name 'runs-on') }
                if (Test-Alm4dIntentOption -Options $o -Name 'container-image') { $entry['container'] = @{ image = [string](Get-Alm4dIntentOption -Options $o -Name 'container-image') } }
            }
            elseif ($providerName -eq 'GitLab') {
                if (Test-Alm4dIntentOption -Options $o -Name 'tags') { $entry['tags'] = @(Get-Alm4dIntentArray -Options $o -Name 'tags') }
                if (Test-Alm4dIntentOption -Options $o -Name 'image') { $entry['image'] = [string](Get-Alm4dIntentOption -Options $o -Name 'image') }
            }
            else {
                $pool = [ordered]@{}
                if (Test-Alm4dIntentOption -Options $o -Name 'vm-image') { $pool['vmImage'] = [string](Get-Alm4dIntentOption -Options $o -Name 'vm-image') }
                if (Test-Alm4dIntentOption -Options $o -Name 'pool') { $pool['name'] = [string](Get-Alm4dIntentOption -Options $o -Name 'pool') }
                if (Test-Alm4dIntentOption -Options $o -Name 'demands') { $pool['demands'] = @(Get-Alm4dIntentArray -Options $o -Name 'demands') }
                if ($pool.Count -gt 0) { $entry['pool'] = $pool }
                if (Test-Alm4dIntentOption -Options $o -Name 'container-image') { $entry['container'] = @{ image = [string](Get-Alm4dIntentOption -Options $o -Name 'container-image') } }
            }
            if ($scope -eq 'default') { $providerMap['default'] = $entry }
            else {
                if (-not $providerMap.Contains('jobs') -or $providerMap['jobs'] -isnot [System.Collections.IDictionary]) { $providerMap['jobs'] = [ordered]@{} }
                $providerMap['jobs'][$scope] = $entry
            }
            $runner[$providerName] = $providerMap
        }
        '^tuning set$' {
            if (Test-Alm4dIntentOption -Options $o -Name 'version-default') {
                $map = Initialize-Alm4dConfigMap -Config $Config -Key 'buildVersion'
                $map['default'] = [string](Get-Alm4dIntentOption -Options $o -Name 'version-default')
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'branch-version') {
                $map = Initialize-Alm4dConfigMap -Config $Config -Key 'buildVersion'
                $branches = Initialize-Alm4dConfigMap -Config $map -Key 'branches'
                foreach ($entry in @(Get-Alm4dIntentArray -Options $o -Name 'branch-version')) {
                    $parts = ([string]$entry).Split('=', 2)
                    if ($parts.Count -ne 2) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Branch version '$entry' must use branch=version." }
                    $branches[$parts[0]] = $parts[1]
                }
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'export-parallel') {
                $map = Initialize-Alm4dConfigMap -Config $Config -Key 'export'
                $map['parallel'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'export-parallel')
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'export-max-parallel') {
                $exportMaxParallel = [int](Get-Alm4dIntentOption -Options $o -Name 'export-max-parallel')
                if ($exportMaxParallel -lt 1 -or $exportMaxParallel -gt 8) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'export.maxParallel must be an integer between 1 and 8.' }
                (Initialize-Alm4dConfigMap -Config $Config -Key 'export')['maxParallel'] = $exportMaxParallel
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'build-parallel') {
                $map = Initialize-Alm4dConfigMap -Config $Config -Key 'build'
                $map['parallel'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'build-parallel')
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'build-max-parallel') {
                $buildMaxParallel = [int](Get-Alm4dIntentOption -Options $o -Name 'build-max-parallel')
                if ($buildMaxParallel -lt 1 -or $buildMaxParallel -gt 8) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'build.maxParallel must be an integer between 1 and 8.' }
                (Initialize-Alm4dConfigMap -Config $Config -Key 'build')['maxParallel'] = $buildMaxParallel
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'version-collision-guard') { (Initialize-Alm4dConfigMap -Config $Config -Key 'build')['versionCollisionGuard'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'version-collision-guard') }
            if (Test-Alm4dIntentOption -Options $o -Name 'use-package-deployer') {
                Set-Alm4dMapValue -Map $Config -Key 'usePackageDeployer' -Value (ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'use-package-deployer'))
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'import-timeout') { Set-Alm4dMapValue -Map $Config -Key 'importTimeoutSeconds' -Value ([int](Get-Alm4dIntentOption -Options $o -Name 'import-timeout')) }
            if (Test-Alm4dIntentOption -Options $o -Name 'baseline') { (Initialize-Alm4dConfigMap -Config $Config -Key 'buildValidation')['baselineRelease'] = [string](Get-Alm4dIntentOption -Options $o -Name 'baseline') }
        }
        '^workaround set$' {
            if (-not (Test-Alm4dIntentOption -Options $o -Name 'agent-file-attachment-paths')) {
                Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'workaround set requires --agent-file-attachment-paths on|off.'
            }
            $map = Initialize-Alm4dConfigMap -Config $Config -Key 'workarounds'
            $map['agentFileAttachmentPaths'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'agent-file-attachment-paths')
        }
        '^static-analysis set$' {
            $hasOption = @('npm', 'dotnet', 'exclude', 'clear-exclude', 'reset') | Where-Object { Test-Alm4dIntentOption -Options $o -Name $_ }
            if (@($hasOption).Count -eq 0) {
                Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'static-analysis set requires --npm, --dotnet, --exclude, --clear-exclude or --reset.'
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'reset') {
                Remove-Alm4dMapValue -Map $Config -Key 'staticAnalysis'
            }
            else {
                $root = if ((Get-Alm4dMapValue -Map $Config -Key 'staticAnalysis') -is [System.Collections.IDictionary]) {
                    Get-Alm4dMapValue -Map $Config -Key 'staticAnalysis'
                }
                else {
                    [ordered]@{}
                }
                if (Test-Alm4dIntentOption -Options $o -Name 'npm') {
                    Set-SetupStaticAnalysisPathValue -Configuration $root -Path 'ecosystems.npm.enabled' -Value (ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'npm'))
                }
                if (Test-Alm4dIntentOption -Options $o -Name 'dotnet') {
                    Set-SetupStaticAnalysisPathValue -Configuration $root -Path 'ecosystems.dotnet.enabled' -Value (ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'dotnet'))
                }
                if (Test-Alm4dIntentOption -Options $o -Name 'clear-exclude') {
                    Remove-SetupStaticAnalysisPathValue -Configuration $root -Path 'exclude'
                }
                if (Test-Alm4dIntentOption -Options $o -Name 'exclude') {
                    $patterns = @(Get-Alm4dIntentArray -Options $o -Name 'exclude' | ForEach-Object { ([string]$_).Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
                    if ($patterns.Count -eq 0) { Remove-SetupStaticAnalysisPathValue -Configuration $root -Path 'exclude' }
                    else { Set-SetupStaticAnalysisPathValue -Configuration $root -Path 'exclude' -Value @($patterns) }
                }
                try {
                    [void](Test-SetupStaticAnalysisConfiguration -Configuration $root)
                }
                catch {
                    Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message $_.Exception.Message
                }
                Set-Alm4dMapValue -Map $Config -Key 'staticAnalysis' -Value $root
            }
        }
        '^runtime set$|^runtime remove$' {
            $kind = [string](Get-Alm4dIntentOption -Options $o -Name 'kind')
            $name = [string](Get-Alm4dIntentOption -Options $o -Name 'name')
            $version = [string](Get-Alm4dIntentOption -Options $o -Name 'version')
            $rootByKind = @{ 'pac' = 'pacCliVersion'; 'node' = 'nodeVersion'; 'azure-cli' = 'azureCliVersion'; 'bicep' = 'bicepCliVersion'; 'terraform' = 'terraformCliVersion'; 'fabric' = 'fabricCliVersion'; 'script' = 'scriptDependencies'; 'nuget' = 'nugetDependencies' }
            if (-not $rootByKind.ContainsKey($kind)) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Runtime kind '$kind' must be pac, node, azure-cli, bicep, terraform, fabric, script or nuget." }
            $rootKey = $rootByKind[$kind]
            if ($kind -eq 'fabric' -and $type -eq 'runtime set' -and $version -ne '' -and $version -ne 'prerelease' -and $version -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z.-]*)?$') {
                Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Fabric CLI version '$version' is invalid." -Hint "Use an exact version such as 1.9.0, 'prerelease', or an empty value for the latest stable release."
            }
            if ($kind -in @('script', 'nuget')) {
                if (-not $name) { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message "runtime $type for '$kind' requires --name." }
                $map = Initialize-Alm4dConfigMap -Config $Config -Key $rootKey
                if ($type -eq 'runtime remove') { foreach ($candidate in @($map.Keys | Where-Object { [string]$_ -ieq $name })) { $map.Remove($candidate) } }
                else { Set-Alm4dMapValue -Map $map -Key $name -Value $version }
            }
            else {
                if ($type -eq 'runtime remove') { foreach ($candidate in @($Config.Keys | Where-Object { [string]$_ -ieq $rootKey })) { $Config.Remove($candidate) } }
                else { Set-Alm4dMapValue -Map $Config -Key $rootKey -Value $version }
            }
        }
        '^deployment set$' {
            if (Test-Alm4dIntentOption -Options $o -Name 'promotion') {
                $value = [string](Get-Alm4dIntentOption -Options $o -Name 'promotion')
                if ($value -notin @('manual-gate-tag', 'environment-approval')) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'Promotion must be manual-gate-tag or environment-approval.' }
                Set-Alm4dMapValue -Map $Config -Key 'GitHubDeploymentPromotionMode' -Value $value
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'use-environments') { Set-Alm4dMapValue -Map $Config -Key 'GitHubUseEnvironments' -Value (ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'use-environments')) }
            if (Test-Alm4dIntentOption -Options $o -Name 'use-repository-variable-prefix') { Set-Alm4dMapValue -Map $Config -Key 'GitHubUseRepositoryVariablePrefix' -Value (ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'use-repository-variable-prefix')) }
            if (Test-Alm4dIntentOption -Options $o -Name 'immutable-subject') { Set-Alm4dMapValue -Map $Config -Key 'GitHubUseImmutableWifSubject' -Value (ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'immutable-subject')) }
            if (Test-Alm4dIntentOption -Options $o -Name 'use-extension') { Set-Alm4dMapValue -Map $Config -Key 'azDOUseAlm4DataverseExtension' -Value (ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'use-extension')) }
            if (Test-Alm4dIntentOption -Options $o -Name 'gitlab-promotion') {
                $value = [string](Get-Alm4dIntentOption -Options $o -Name 'gitlab-promotion')
                if ($value -notin @('manual', 'environment-approval')) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'GitLab promotion must be manual or environment-approval.' }
                Set-Alm4dMapValue -Map $Config -Key 'GitLabDeploymentPromotionMode' -Value $value
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'gitlab-protected-environments') { Set-Alm4dMapValue -Map $Config -Key 'GitLabUseProtectedEnvironments' -Value (ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'gitlab-protected-environments')) }
        }
        '^value-source set$' {
            $environment = [string](Get-Alm4dIntentOption -Options $o -Name 'environment')
            $root = Initialize-Alm4dConfigMap -Config $Config -Key 'environmentValueSources'
            $target = $root
            $environmentKey = ''
            $environments = $null
            if (-not [string]::IsNullOrWhiteSpace($environment)) {
                $environments = Initialize-Alm4dConfigMap -Config $root -Key 'environments'
                $existingEnvironment = @($environments.Keys | Where-Object { [string]$_ -ieq $environment } | Select-Object -First 1)
                $environmentKey = if ($existingEnvironment.Count -gt 0) { [string]$existingEnvironment[0] } else { $environment }
                $target = if ($environments.Contains($environmentKey) -and $environments[$environmentKey] -is [System.Collections.IDictionary]) { $environments[$environmentKey] } else { [ordered]@{} }
            }
            $variablesOptions = @('variables-mode', 'variables-path', 'variables-branch')
            if (@($variablesOptions | Where-Object { Test-Alm4dIntentOption -Options $o -Name $_ }).Count -gt 0) {
                $variables = if ($target.Contains('variables') -and $target['variables'] -is [System.Collections.IDictionary]) { $target['variables'] } else { [ordered]@{} }
                if (Test-Alm4dIntentOption -Options $o -Name 'variables-mode') {
                    $mode = [string](Get-Alm4dIntentOption -Options $o -Name 'variables-mode')
                    if ($mode -notin @('provider', 'repository')) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'Variables mode must be provider or repository.' }
                    $variables['mode'] = $mode
                }
                if ((Test-Alm4dIntentOption -Options $o -Name 'variables-path') -or (Test-Alm4dIntentOption -Options $o -Name 'variables-branch')) {
                    $file = if ($variables.Contains('file') -and $variables['file'] -is [System.Collections.IDictionary]) { $variables['file'] } else { [ordered]@{} }
                    if (Test-Alm4dIntentOption -Options $o -Name 'variables-path') { $file['path'] = [string](Get-Alm4dIntentOption -Options $o -Name 'variables-path') }
                    if (Test-Alm4dIntentOption -Options $o -Name 'variables-branch') {
                        $file['branch'] = ([string](Get-Alm4dIntentOption -Options $o -Name 'variables-branch')).Trim()
                    }
                    $variables['file'] = $file
                    if (-not $variables.Contains('mode')) { $variables['mode'] = 'repository' }
                }
                $target['variables'] = $variables
            }
            $secretsOptions = @('secrets-mode', 'key-vault', 'convention-enabled', 'convention-template', 'unprefixed-fallback', 'secret-mapping')
            if (@($secretsOptions | Where-Object { Test-Alm4dIntentOption -Options $o -Name $_ }).Count -gt 0) {
                $secrets = if ($target.Contains('secrets') -and $target['secrets'] -is [System.Collections.IDictionary]) { $target['secrets'] } else { [ordered]@{} }
                if (Test-Alm4dIntentOption -Options $o -Name 'secrets-mode') {
                    $mode = [string](Get-Alm4dIntentOption -Options $o -Name 'secrets-mode')
                    if ($mode -notin @('provider', 'keyVault')) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'Secrets mode must be provider or keyVault.' }
                    $secrets['mode'] = $mode
                }
                if ((Test-Alm4dIntentOption -Options $o -Name 'key-vault') -or (Test-Alm4dIntentOption -Options $o -Name 'convention-enabled') -or (Test-Alm4dIntentOption -Options $o -Name 'convention-template') -or (Test-Alm4dIntentOption -Options $o -Name 'unprefixed-fallback') -or (Test-Alm4dIntentOption -Options $o -Name 'secret-mapping')) {
                    $keyVault = if ($secrets.Contains('keyVault') -and $secrets['keyVault'] -is [System.Collections.IDictionary]) { $secrets['keyVault'] } else { [ordered]@{} }
                    if (Test-Alm4dIntentOption -Options $o -Name 'key-vault') {
                        $keyVault['name'] = [string](Get-Alm4dIntentOption -Options $o -Name 'key-vault')
                        if (-not $secrets.Contains('mode')) { $secrets['mode'] = 'keyVault' }
                    }
                    if ((Test-Alm4dIntentOption -Options $o -Name 'convention-enabled') -or (Test-Alm4dIntentOption -Options $o -Name 'convention-template') -or (Test-Alm4dIntentOption -Options $o -Name 'unprefixed-fallback')) {
                        $convention = if ($keyVault.Contains('convention') -and $keyVault['convention'] -is [System.Collections.IDictionary]) { $keyVault['convention'] } else { [ordered]@{} }
                        if (Test-Alm4dIntentOption -Options $o -Name 'convention-enabled') { $convention['enabled'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'convention-enabled') }
                        if (Test-Alm4dIntentOption -Options $o -Name 'convention-template') { $convention['template'] = [string](Get-Alm4dIntentOption -Options $o -Name 'convention-template') }
                        if (Test-Alm4dIntentOption -Options $o -Name 'unprefixed-fallback') { $convention['unprefixedFallback'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'unprefixed-fallback') }
                        $keyVault['convention'] = $convention
                    }
                    if (Test-Alm4dIntentOption -Options $o -Name 'secret-mapping') {
                        $mappings = if ($keyVault.Contains('secrets') -and $keyVault['secrets'] -is [System.Collections.IDictionary]) { $keyVault['secrets'] } else { [ordered]@{} }
                        foreach ($entry in @(Get-Alm4dIntentArray -Options $o -Name 'secret-mapping')) {
                            $parts = ([string]$entry).Split('=', 2)
                            if ($parts.Count -ne 2 -or [string]::IsNullOrWhiteSpace($parts[0])) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Secret mapping '$entry' must use runtimeName=secretName or runtimeName=false." }
                            $runtimeName = $parts[0].Trim()
                            $mapping = $parts[1].Trim()
                            if ($mapping -ieq '$false' -or $mapping -ieq 'false') { $mappings[$runtimeName] = $false }
                            else { $mappings[$runtimeName] = $mapping }
                        }
                        $keyVault['secrets'] = $mappings
                    }
                    $secrets['keyVault'] = $keyVault
                }
                $target['secrets'] = $secrets
            }
            if ($environmentKey) { $environments[$environmentKey] = $target }
            $sourceIssues = @(Get-SetupEnvironmentValueSourceIssue -Sources $root)
            $sourceErrors = @($sourceIssues | Where-Object { $_.Severity -eq 'Error' })
            if ($sourceErrors.Count -gt 0) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message ([string]$sourceErrors[0].Message) }
            foreach ($issue in @($sourceIssues | Where-Object { $_.Severity -eq 'Warning' })) { $warnings.Add([string]$issue.Message) }
            Set-Alm4dMapValue -Map $Config -Key 'environmentValueSources' -Value $root
        }
        '^value-source remove$' {
            $environment = [string](Get-Alm4dIntentOption -Options $o -Name 'environment')
            $root = Get-Alm4dConfigMap -Config $Config -Key 'environmentValueSources'
            if ($null -eq $root) { Stop-Alm4d -ExitCode 4 -Code 'value_source_not_found' -Message 'No environmentValueSources configuration is present.' }
            if (-not [string]::IsNullOrWhiteSpace($environment)) {
                $environments = Get-Alm4dMapValue -Map $root -Key 'environments'
                if ($environments -isnot [System.Collections.IDictionary]) { Stop-Alm4d -ExitCode 4 -Code 'environment_not_found' -Message "No environment value source override exists for '$environment'." }
                $environmentKey = @($environments.Keys | Where-Object { [string]$_ -ieq $environment } | Select-Object -First 1)
                if ($environmentKey.Count -eq 0) { Stop-Alm4d -ExitCode 4 -Code 'environment_not_found' -Message "No environment value source override exists for '$environment'." }
                $environments.Remove([string]$environmentKey[0])
                if ($environments.Count -eq 0) {
                    foreach ($key in @($root.Keys | Where-Object { [string]$_ -ieq 'environments' })) { $root.Remove($key) }
                }
                if ($root.Count -eq 0) {
                    foreach ($key in @($Config.Keys | Where-Object { [string]$_ -ieq 'environmentValueSources' })) { $Config.Remove($key) }
                }
            }
            else {
                foreach ($key in @($Config.Keys | Where-Object { [string]$_ -ieq 'environmentValueSources' })) { $Config.Remove($key) }
            }
        }
        '^warning add$|^warning set$|^warning remove$' {
            $id = Resolve-Alm4dWarningSuppressionId -Id ([string]$p[0])
            $scope = Resolve-Alm4dWarningSuppressionScope -Scope ([string](Get-Alm4dIntentOption -Options $o -Name 'scope' -Default ''))
            $entries = @(Get-Alm4dWarningSuppressionList -Config $Config)
            $existingIndex = -1
            for ($entryIndex = 0; $entryIndex -lt $entries.Count; $entryIndex++) {
                if ([string]$entries[$entryIndex]['id'] -ieq $id -and [string]$entries[$entryIndex]['scope'] -ieq $scope) { $existingIndex = $entryIndex; break }
            }
            $reason = ''
            if ($type -ne 'warning remove') {
                if (-not (Test-Alm4dIntentOption -Options $o -Name 'reason')) {
                    Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message "$type requires --reason with a non-empty justification."
                }
                $reason = ([string](Get-Alm4dIntentOption -Options $o -Name 'reason')).Trim()
                if ([string]::IsNullOrWhiteSpace($reason)) {
                    Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message '--reason must not be blank.'
                }
            }
            if ($type -eq 'warning add') {
                if ($existingIndex -ge 0) {
                    Stop-Alm4d -ExitCode 4 -Code 'warning_suppression_exists' -Message "Warning suppression '$id' for scope '$scope' is already configured." -Hint 'Use warning set to update its justification.'
                }
                $entries = @($entries) + @([ordered]@{ id = $id; scope = $scope; reason = $reason })
                Set-Alm4dConfigArray -Config $Config -Key 'warningSuppressions' -Value $entries
            }
            elseif ($type -eq 'warning set') {
                if ($existingIndex -lt 0) {
                    Stop-Alm4d -ExitCode 4 -Code 'warning_suppression_not_found' -Message "No warning suppression is configured for '$id' with scope '$scope'."
                }
                $entries[$existingIndex] = [ordered]@{ id = $id; scope = $scope; reason = $reason }
                Set-Alm4dConfigArray -Config $Config -Key 'warningSuppressions' -Value $entries
            }
            else {
                if ($existingIndex -lt 0) {
                    Stop-Alm4d -ExitCode 4 -Code 'warning_suppression_not_found' -Message "No warning suppression is configured for '$id' with scope '$scope'."
                }
                $remaining = [System.Collections.Generic.List[object]]::new()
                for ($entryIndex = 0; $entryIndex -lt $entries.Count; $entryIndex++) {
                    if ($entryIndex -ne $existingIndex) { $remaining.Add($entries[$entryIndex]) }
                }
                if ($remaining.Count -eq 0) { Remove-Alm4dMapValue -Map $Config -Key 'warningSuppressions' }
                else { Set-Alm4dConfigArray -Config $Config -Key 'warningSuppressions' -Value @($remaining.ToArray()) }
            }
        }
        '^warning error add$|^warning error remove$' {
            $id = Resolve-Alm4dWarningErrorId -Id ([string]$p[0])
            $ids = @(Get-Alm4dWarningErrorList -Config $Config)
            $exists = @($ids | Where-Object { $_ -ieq $id }).Count -gt 0
            if ($type -eq 'warning error add' -and $exists) {
                Stop-Alm4d -ExitCode 4 -Code 'warning_error_exists' -Message "Warning '$id' is already configured as an error."
            }
            if ($type -eq 'warning error remove' -and -not $exists) {
                Stop-Alm4d -ExitCode 4 -Code 'warning_error_not_found' -Message "Warning '$id' is not configured as an error."
            }
            if ($type -eq 'warning error add') {
                Set-Alm4dConfigArray -Config $Config -Key 'warningErrors' -Value @($ids + $id)
            }
            else {
                $remaining = @($ids | Where-Object { $_ -ine $id })
                if ($remaining.Count -eq 0) { Remove-Alm4dMapValue -Map $Config -Key 'warningErrors' }
                else { Set-Alm4dConfigArray -Config $Config -Key 'warningErrors' -Value $remaining }
            }
        }
        '^playwright set$' {
            $root = Initialize-Alm4dConfigMap -Config $Config -Key 'playwright'
            if (Test-Alm4dIntentOption -Options $o -Name 'enabled') {
                $root['enabled'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'enabled')
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'path') {
                $root['path'] = [string](Get-Alm4dIntentOption -Options $o -Name 'path')
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'run-on') {
                $stages = [System.Collections.Generic.List[string]]::new()
                foreach ($stageValue in @(Get-Alm4dIntentArray -Options $o -Name 'run-on')) {
                    $stage = [string]$stageValue
                    $canonical = @('preExport', 'preDeploy', 'postDeploy') | Where-Object { $_ -ieq $stage } | Select-Object -First 1
                    if (-not $canonical) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Unknown Playwright stage '$stage'." -Hint 'Use preExport, preDeploy or postDeploy.' }
                    if (-not ($stages -contains $canonical)) { $stages.Add([string]$canonical) }
                }
                $root['runOn'] = @($stages.ToArray())
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'fail-operation') {
                $root['failOperation'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'fail-operation')
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'timeout-minutes') {
                $timeoutValue = [string](Get-Alm4dIntentOption -Options $o -Name 'timeout-minutes')
                $timeoutMinutes = 0
                if (-not [int]::TryParse($timeoutValue, [ref]$timeoutMinutes) -or $timeoutMinutes -lt 1 -or $timeoutMinutes -gt 240) {
                    Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Playwright timeout '$timeoutValue' must be a whole number from 1 through 240."
                }
                $root['timeoutMinutes'] = $timeoutMinutes
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'account-authentication') {
                $authenticationValue = [string](Get-Alm4dIntentOption -Options $o -Name 'account-authentication')
                $authentication = @('Password', 'Certificate') | Where-Object { $_ -ieq $authenticationValue } | Select-Object -First 1
                if (-not $authentication) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Playwright account authentication '$authenticationValue' must be Password or Certificate." }
                $root['accountAuthentication'] = [string]$authentication
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'environment-mode') {
                $modeValue = [string](Get-Alm4dIntentOption -Options $o -Name 'environment-mode')
                $mode = @('OptIn', 'All') | Where-Object { $_ -ieq $modeValue } | Select-Object -First 1
                if (-not $mode) { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Playwright environment mode '$modeValue' must be OptIn or All." }
                $root['environmentMode'] = [string]$mode
            }
            foreach ($listOption in @(
                    @{ Option = 'environments'; Key = 'environments' },
                    @{ Option = 'excluded-environments'; Key = 'excludedEnvironments' }
                )) {
                if (Test-Alm4dIntentOption -Options $o -Name $listOption.Option) {
                    $values = @(Get-Alm4dIntentArray -Options $o -Name $listOption.Option | ForEach-Object { ([string]$_).Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
                    $root[$listOption.Key] = @($values)
                }
            }
            if (Test-Alm4dIntentOption -Options $o -Name 'dev-workflow') {
                $root['devWorkflow'] = ConvertTo-Alm4dBool -Value (Get-Alm4dIntentOption -Options $o -Name 'dev-workflow')
            }
            try { $null = Get-AlmPlaywrightTestConfiguration -Config $Config }
            catch { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message $_.Exception.Message }
        }
        '^playwright account add$|^playwright account remove$' {
            $slot = ([string]$p[0]).Trim().ToLowerInvariant()
            if ($slot -notmatch '^[a-z][a-z0-9_]{0,31}$') {
                Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Playwright account slot '$($p[0])' is invalid." -Hint 'Use a lower-case letter followed by up to 31 lower-case letters, digits or underscores.'
            }
            $root = Initialize-Alm4dConfigMap -Config $Config -Key 'playwright'
            $accounts = @(Get-Alm4dMapValue -Map $root -Key 'accounts' -Default @() | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
            $exists = @($accounts | Where-Object { $_ -eq $slot }).Count -gt 0
            if ($type -eq 'playwright account add' -and $exists) {
                Stop-Alm4d -ExitCode 4 -Code 'playwright_account_exists' -Message "Playwright account slot '$slot' is already configured."
            }
            if ($type -eq 'playwright account remove' -and -not $exists) {
                Stop-Alm4d -ExitCode 4 -Code 'playwright_account_not_found' -Message "Playwright account slot '$slot' is not configured."
            }
            $root['accounts'] = if ($type -eq 'playwright account add') { @($accounts + $slot) } else { @($accounts | Where-Object { $_ -ne $slot }) }
            try { $null = Get-AlmPlaywrightTestConfiguration -Config $Config }
            catch { Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message $_.Exception.Message }
        }
        default {
            Stop-Alm4d -ExitCode 1 -Code 'unsupported_intent' -Message "No configuration handler exists for intent '$type'."
        }
    }
    return [pscustomobject]@{ Warnings = @($warnings); Blockers = @($blockers); Actions = @($actions) }
}

function Invoke-Alm4dStageConfigCommand {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)

    $intentPayload = @{}
    $options = @{}
    foreach ($key in $Context.Options.Keys) { $options[$key] = $Context.Options[$key] }
    if ($Context.Command -eq 'shared source set') {
        foreach ($pair in @(@('source-local', 'SourceLocal'), @('source-github', 'SourceGitHub'), @('source-azdo', 'SourceAzDo'), @('source-gitlab', 'SourceGitLab'), @('source-ref', 'SourceRef'))) {
            if ($Context.Global[$pair[1]]) { $options[$pair[0]] = $Context.Global[$pair[1]] }
        }
    }
    if ($Context.Command -eq 'data convert-cmt') {
        $schemaDisplay = [string]$Context.Positionals[0]
        if ([string]::IsNullOrWhiteSpace($schemaDisplay)) {
            Stop-Alm4d -ExitCode 2 -Code 'missing_argument' -Message 'data convert-cmt requires a CMT schema XML file path.' -Hint 'Pass the path to a Configuration Migration Tool schema XML file.'
        }
        $schemaPath = if ([System.IO.Path]::IsPathRooted($schemaDisplay)) {
            [System.IO.Path]::GetFullPath($schemaDisplay)
        }
        else {
            [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $schemaDisplay))
        }
        if (-not (Test-Path -LiteralPath $schemaPath -PathType Leaf)) {
            Stop-Alm4d -ExitCode 2 -Code 'file_not_found' -Message "CMT schema file '$schemaDisplay' does not exist." -Hint 'Pass the path to a Configuration Migration Tool schema XML file.'
        }
        try {
            $conversion = ConvertFrom-SetupDataCmtSchema -Path $schemaPath
        }
        catch {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_schema' -Message $_.Exception.Message -Hint 'Choose a Configuration Migration Tool schema XML file with <entities> and <entity> elements.'
        }
        $intentPayload['convertedEntries'] = @($conversion.Entries)
        $intentPayload['schemaWarnings'] = @($conversion.Warnings)
        $intentPayload['schemaPath'] = $schemaDisplay
    }
    if ($Context.Command -eq 'value set') {
        $secret = [bool](Get-Alm4dOption -Context $Context -Name 'secret' -Default $false)
        if ($secret) {
            $secretText = ''
            if (Test-Alm4dOption -Context $Context -Name 'secret-file') {
                $secretPath = [string](Get-Alm4dOption -Context $Context -Name 'secret-file')
                if (-not (Test-Path -LiteralPath $secretPath -PathType Leaf)) { Stop-Alm4d -ExitCode 2 -Code 'file_not_found' -Message "Secret file '$secretPath' does not exist." }
                $secretText = (Get-Content -LiteralPath $secretPath -Raw).TrimEnd("`r", "`n")
            }
            elseif (Test-Alm4dOption -Context $Context -Name 'secret-stdin') {
                $secretText = [Console]::In.ReadToEnd().TrimEnd("`r", "`n")
            }
            else { Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message 'value set --secret requires --secret-file or --secret-stdin.' }
            if (-not $secretText) { Stop-Alm4d -ExitCode 2 -Code 'empty_secret' -Message 'The provided secret value is empty.' }
            $secretId = Save-Alm4dSecretValue -StateDir $Context.StateDir -Value $secretText
            $intentPayload['secretId'] = $secretId
            $options.Remove('secret-file')
            $options.Remove('secret-stdin')
        }
    }
    $changeSet = Add-Alm4dChangeSetIntent -Context $Context -Kind Configuration -IntentType $Context.Command -CommandName $Context.Command -Positionals $Context.Positionals -Options $options -Payload $intentPayload
    if ($Context.Global.ChangeSet) {
        return Invoke-Alm4dStageResult -ChangeSet $changeSet -Kind 'configuration'
    }
    return Complete-Alm4dChangeSetPlan -Context $Context -ChangeSetId ([string]$changeSet['id']) -Apply
}

function Invoke-Alm4dConfigRead {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)

    $command = [string]$Context.Command
    $words = @($command.Split(' '))
    $group = $words[0]
    $verb = if ($words.Count -gt 1) { $words[1] } else { 'list' }

    if ($command -eq 'repo show') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $data = [ordered]@{
            mode = $target.Mode; provider = $target.Provider; repository = $target.Repository; path = $target.Path
            branch = $target.Branch; defaultBranch = $target.DefaultBranch; commit = $target.Commit; ref = $target.Ref
            exists = [bool](Test-Path -LiteralPath $target.ConfigPath -PathType Leaf); configPath = $target.ConfigPath
        }
        return New-Alm4dResult -Data $data -Human @("Repository: $(Get-Alm4dTargetDisplay -Target $target)", "Config: $($data.configPath) (exists: $($data.exists))")
    }
    if ($command -eq 'shared show') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $data = [ordered]@{ provider = [string](Get-Alm4dMapValue -Map $target.Config -Key 'provider'); repository = [string](Get-Alm4dMapValue -Map $target.Config -Key 'repository'); ref = [string](Get-Alm4dMapValue -Map $target.Config -Key 'ref') }
        return New-Alm4dResult -Data $data -Human @("Shared source: $($data.provider) $($data.repository) @ $($data.ref)")
    }
    if ($command -eq 'publication show') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $data = [ordered]@{
            provider = $target.Provider
            promotionMode = [string](Get-Alm4dMapValue -Map $target.Config -Key 'GitHubDeploymentPromotionMode' -Default 'manual-gate-tag')
            useEnvironments = [bool](Get-Alm4dMapValue -Map $target.Config -Key 'GitHubUseEnvironments' -Default $true)
            useRepositoryVariablePrefix = [bool](Get-Alm4dMapValue -Map $target.Config -Key 'GitHubUseRepositoryVariablePrefix' -Default $true)
            immutableSubject = [bool](Get-Alm4dMapValue -Map $target.Config -Key 'GitHubUseImmutableWifSubject' -Default $false)
            useAzDoExtension = [bool](Get-Alm4dMapValue -Map $target.Config -Key 'azDOUseAlm4DataverseExtension' -Default $true)
            gitLabPromotionMode = [string](Get-Alm4dMapValue -Map $target.Config -Key 'GitLabDeploymentPromotionMode' -Default 'manual')
            gitLabUseProtectedEnvironments = [bool](Get-Alm4dMapValue -Map $target.Config -Key 'GitLabUseProtectedEnvironments' -Default $true)
        }
        return New-Alm4dResult -Data $data -Human @("Promotion: $($data.promotionMode)", "Use environments: $($data.useEnvironments)")
    }
    if ($command -eq 'dataverse-requirement show') {
        $target = Get-Alm4dTargetForContext -Context $Context
        try {
            $requirement = Get-SetupDataverseRequirementConfiguration -Config $target.Config
        }
        catch {
            Stop-Alm4d -ExitCode 2 -Code 'config_invalid' -Message $_.Exception.Message -Hint "Fix requiresDataverse in alm-config.psd1, then run 'alm4d config validate'."
        }
        $requiresDataverse = [bool]$requirement.RequiresDataverse
        $display = if ($requiresDataverse) { 'Yes' } else { 'No' }
        return New-Alm4dResult -Data ([ordered]@{ requiresDataverse = $requiresDataverse; display = $display }) -Human @("Requires Dataverse: $display")
    }
    if ($command -eq 'playwright account list') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $effectiveConfig = Get-Alm4dEffectiveConfig -Config $target.Config
        $settings = Get-AlmPlaywrightTestConfiguration -Config $effectiveConfig
        $authentication = [string]$settings.AccountAuthentication
        $accounts = @(foreach ($slot in @($settings.Accounts)) {
                $entry = [ordered]@{
                    slot                  = [string]$slot
                    authentication        = $authentication
                    usernameVariable      = Get-AlmPlaywrightAccountVariableName -Account $slot -Kind username
                }
                if ($authentication -eq 'Certificate') {
                    $entry['certificateVariable'] = Get-AlmPlaywrightAccountVariableName -Account $slot -Kind certificate
                    $entry['certificatePasswordVariable'] = Get-AlmPlaywrightAccountVariableName -Account $slot -Kind certificatePassword
                }
                else {
                    $entry['passwordVariable'] = Get-AlmPlaywrightAccountVariableName -Account $slot -Kind password
                    $entry['totpVariable'] = Get-AlmPlaywrightAccountVariableName -Account $slot -Kind totpSecret
                }
                $entry
            })
        $human = @(Format-Alm4dTable -Rows $accounts -Properties 'slot', 'authentication', 'usernameVariable' -EmptyText 'No Playwright account slots are configured.')
        return New-Alm4dResult -Data ([ordered]@{ accountAuthentication = $authentication; accounts = @($accounts) }) -Human $human
    }
    if ($command -eq 'playwright show') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $effectiveConfig = Get-Alm4dEffectiveConfig -Config $target.Config
        $settings = Get-AlmPlaywrightTestConfiguration -Config $effectiveConfig
        $data = [ordered]@{
            enabled               = [bool]$settings.Enabled
            path                  = [string]$settings.Path
            runOn                 = @($settings.RunOn)
            failOperation         = [bool]$settings.FailOperation
            timeoutMinutes        = [int]$settings.TimeoutMinutes
            accounts              = @($settings.Accounts)
            accountAuthentication = [string]$settings.AccountAuthentication
            environmentMode       = [string]$settings.EnvironmentMode
            environments          = @($settings.Environments)
            excludedEnvironments  = @($settings.ExcludedEnvironments)
            devWorkflow           = [bool]$settings.DevWorkflow
        }
        return New-Alm4dResult -Data $data -Human @((ConvertTo-Alm4dJsonCompatible -Value $data | ConvertTo-Json -Depth 20) -split "`n")
    }
    if ($command -eq 'cloud show') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $data = [ordered]@{ cloud = [string](Get-Alm4dMapValue -Map $target.Config -Key 'cloud' -Default 'public') }
        return New-Alm4dResult -Data $data -Human @("Cloud: $($data.cloud)")
    }
    if ($command -eq 'static-analysis show') {
        $target = Get-Alm4dTargetForContext -Context $Context
        try {
            $configuration = Get-SetupStaticAnalysisConfiguration -Config $target.Config
            $issues = @(Get-SetupStaticAnalysisIssue -Configuration $configuration | Where-Object { $_.Severity -eq 'Error' })
            if ($issues.Count -gt 0) {
                throw $issues[0].Message
            }
            $effective = Get-SetupStaticAnalysisEffectiveConfiguration -Configuration $configuration
            $summary = Get-SetupStaticAnalysisSummary -Configuration $configuration
        }
        catch {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message $_.Exception.Message
        }
        $npm = $effective['ecosystems']['npm']
        $dotnet = $effective['ecosystems']['dotnet']
        $data = [ordered]@{
            summary    = $summary
            exclude    = @($effective['exclude'])
            ecosystems = [ordered]@{
                npm    = [ordered]@{
                    enabled           = [bool]$npm['enabled']
                    requiredPackages  = @($npm['requiredPackages'])
                    presetImport      = [string]$npm['presetImport']
                    eslintConfigFiles = @($npm['eslintConfigFiles'])
                    lintScriptName    = [string]$npm['lintScriptName']
                    lintScriptPattern = [string]$npm['lintScriptPattern']
                }
                dotnet = [ordered]@{
                    enabled                     = [bool]$dotnet['enabled']
                    projectFilePattern          = [string]$dotnet['projectFilePattern']
                    buildPropsFile              = [string]$dotnet['buildPropsFile']
                    enableAnalyzersProperty     = [string]$dotnet['enableAnalyzersProperty']
                    analysisModeProperty        = [string]$dotnet['analysisModeProperty']
                    analysisLevelProperty       = [string]$dotnet['analysisLevelProperty']
                    legacyAnalysisLevelProperty = [string]$dotnet['legacyAnalysisLevelProperty']
                    acceptedAnalysisModes       = @($dotnet['acceptedAnalysisModes'])
                    legacyAnalyzerPackage       = [string]$dotnet['legacyAnalyzerPackage']
                    legacyPackageConfigFile     = [string]$dotnet['legacyPackageConfigFile']
                    requiredAnalyzerPackages    = @($dotnet['requiredAnalyzerPackages'])
                }
            }
        }
        $human = @($summary) + @((ConvertTo-Alm4dJsonCompatible -Value $data | ConvertTo-Json -Depth 20) -split "`n")
        return New-Alm4dResult -Data $data -Human $human
    }
    if ($command -eq 'deployment-order show') {
        $phases = @(Get-AlmDeploymentPhaseOrder | ForEach-Object {
                [ordered]@{
                    name    = [string]$_.Name
                    aliases = @($_.Aliases)
                    runHook = [bool]$_.RunHook
                    label   = [string]$_.Label
                }
            })
        $rows = @($phases | ForEach-Object {
                [ordered]@{ Phase = $_.name; Aliases = (@($_.aliases) -join ', '); RunsHook = $_.runHook; RunsAfter = $_.label }
            })
        return New-Alm4dResult -Data ([ordered]@{ phases = @($phases) }) -Human @(Format-Alm4dTable -Rows $rows -Properties 'Phase', 'Aliases', 'RunsHook', 'RunsAfter' -EmptyText 'No deployment phases are defined.')
    }
    if ($command -eq 'deployment-order plan') {
        $target = Get-Alm4dTargetForContext -Context $Context
        try {
            $plan = Get-AlmDeploymentPlan -Config $target.Config
        }
        catch {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_deployment_order' -Message $_.Exception.Message -Hint "Fix the dependsOn references, then run 'alm4d config validate' to confirm the configuration is valid."
        }
        $rows = [System.Collections.Generic.List[object]]::new()
        foreach ($phase in @($plan.Phases)) {
            foreach ($item in @($plan.ItemsByPhase[$phase.Name])) {
                $rows.Add([ordered]@{
                        Phase    = [string]$phase.Name
                        Step     = [string]$item.Label
                        Type     = [string]$item.Kind
                        RunsAt   = [string]$phase.Label
                        WaitsFor = (@($item.DependsOn) -join ', ')
                    })
            }
            foreach ($hook in @($plan.Hooks | Where-Object { $_.Slot -eq $phase.Name } | Sort-Object OrderIndex)) {
                $rows.Add([ordered]@{
                        Phase    = [string]$phase.Name
                        Step     = [string]$hook.Label
                        Type     = 'hook'
                        RunsAt   = [string]$phase.Label
                        WaitsFor = (@($hook.DependsOn) -join ', ')
                    })
            }
        }
        $data = [ordered]@{
            phases = @($plan.Phases | ForEach-Object { [ordered]@{ name = [string]$_.Name; aliases = @($_.Aliases); label = [string]$_.Label } })
            items  = @($plan.Items | ForEach-Object {
                    [ordered]@{
                        id = [string]$_.Id; kind = [string]$_.Kind; label = [string]$_.Label; phase = [string]$_.Slot
                        dependsOn = @($_.DependsOn); default = (-not [bool]$_.HasExplicitDependencies)
                    }
                })
            hooks  = @($plan.Hooks | ForEach-Object {
                    [ordered]@{
                        id = [string]$_.Id; name = [string]$_.Name; script = [string]$_.Script; stage = [string]$_.Stage
                        phase = [string]$_.Slot; dependsOn = @($_.DependsOn)
                    }
                })
        }
        return New-Alm4dResult -Data $data -Human (@("Phases: $((@($plan.Phases | ForEach-Object { $_.Name })) -join ' -> ')") + @(Format-Alm4dTable -Rows $rows -Properties 'Phase', 'Step', 'Type', 'RunsAt', 'WaitsFor' -EmptyText 'The plan has no deployment steps.'))
    }
    if ($command -eq 'config show') {
        $target = Get-Alm4dTargetForContext -Context $Context
        if (Test-Alm4dOption -Context $Context -Name 'effective') {
            $display = Get-Alm4dEffectiveConfig -Config $target.Config
            return New-Alm4dResult -Data (ConvertTo-Alm4dJsonCompatible -Value $display) -Human @(($display | ConvertTo-Json -Depth 30 -WarningAction SilentlyContinue) -split "`n")
        }
        return New-Alm4dResult -Data (ConvertTo-Alm4dJsonCompatible -Value $target.Config) -Human @((ConvertTo-Alm4dJsonCompatible -Value $target.Config | ConvertTo-Json -Depth 30 -WarningAction SilentlyContinue) -split "`n")
    }
    if ($command -eq 'config validate') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $versionState = Get-Alm4dVersionState -Target $target
        $issues = @(Test-Alm4dConfigData -Config $target.Config -VersionProfile $versionState)
        $errors = @($issues | Where-Object { $_.Severity -eq 'error' })
        $data = [ordered]@{ valid = ($errors.Count -eq 0); issues = @($issues); configPath = $target.ConfigPath }
        $human = if ($issues.Count -eq 0) { @('Configuration is valid.') } else { @(Format-Alm4dTable -Rows $issues -Properties 'Severity', 'Path', 'Message') }
        return New-Alm4dResult -Status $(if ($data.valid) { 'valid' } else { 'invalid' }) -Data $data -Human $human
    }
    if ($command -eq 'config diff') {
        $target = Get-Alm4dTargetForContext -Context $Context
        # --change-set is a global selector, so it never lands in command options;
        # reject it here instead of silently running a normal diff.
        if ($Context.Global.ChangeSet -or (Test-Alm4dOption -Context $Context -Name 'change-set')) {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_option' -Message 'Use alm4d change-set plan <name> and alm4d plan diff instead.'
        }
        $newText = $target.ConfigText
        $oldText = ''
        if ($target.Commit) {
            $original = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $target.Path, 'show', "HEAD:alm-config.psd1")
            if ($original.ExitCode -eq 0) { $oldText = $original.StdOut }
        }
        $diff = Get-Alm4dTextDiff -Old $oldText -New $newText -Path 'alm-config.psd1'
        return New-Alm4dResult -Data @{ diff = $diff; changed = [bool]($diff.Length -gt 0) } -Human @(if ($diff) { $diff -split "`n" } else { 'No uncommitted configuration changes.' })
    }
    if ($command -eq 'config explain') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $path = [string]$Context.Positionals[0]
        $root = ($path -split '[.\[]')[0]
        $ownership = @(Get-SetupConfigurationOwnership -Configuration $target.Config | Where-Object { $_.Path -ieq $root -or $_.Path -ieq $path })
        $status = if ($ownership.Count -gt 0) { $ownership[0] } else { $null }
        $value = Get-Alm4dMapValue -Map $target.Config -Key $root
        $data = [ordered]@{
            path = $path; present = ($null -ne $value); value = ConvertTo-Alm4dJsonCompatible -Value $value
            ownership = if ($status) { $status.Status } else { 'Unknown' }
            description = if ($status) { $status.Description } else { 'No ownership classification was found; the key is preserved when setup writes other values.' }
            documentation = 'docs/config/alm-config.md'
        }
        return New-Alm4dResult -Data $data -Human @("${path}: $($data.ownership)", $data.description, "Reference: $($data.documentation)")
    }
    if ($command -eq 'config ownership') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $records = @(Get-SetupConfigurationOwnership -Configuration $target.Config)
        if ($Context.Positionals.Count -gt 0) { $records = @($records | Where-Object { $_.Path -like "*$($Context.Positionals[0])*" }) }
        return New-Alm4dResult -Data @{ records = @($records) } -Human @(Format-Alm4dTable -Rows $records -Properties 'Path', 'Status', 'Description' -EmptyText 'No ownership records.')
    }
    if ($command -eq 'warning error list') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $ids = @(Get-Alm4dWarningErrorList -Config $target.Config)
        $rows = @($ids | ForEach-Object { [ordered]@{ id = $_; severity = 'error' } })
        return New-Alm4dResult -Data ([ordered]@{ errors = @($ids) }) -Human @(Format-Alm4dTable -Rows $rows -Properties 'id', 'severity' -EmptyText 'No configuration warnings are promoted to errors.')
    }
    if ($group -eq 'warning') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $entries = @(Get-Alm4dWarningSuppressionList -Config $target.Config)
        $showId = ''
        if ($verb -eq 'show') {
            $showId = Resolve-Alm4dWarningSuppressionId -Id ([string]$Context.Positionals[0])
            $entries = @($entries | Where-Object { [string]$_['id'] -ieq $showId })
        }
        elseif (Test-Alm4dOption -Context $Context -Name 'id') {
            $idFilter = ([string](Get-Alm4dOption -Context $Context -Name 'id')).Trim()
            $entries = @($entries | Where-Object { [string]$_['id'] -ieq $idFilter })
        }
        if (Test-Alm4dOption -Context $Context -Name 'scope') {
            $scopeFilter = Resolve-Alm4dWarningSuppressionScope -Scope ([string](Get-Alm4dOption -Context $Context -Name 'scope'))
            $entries = @($entries | Where-Object { [string]$_['scope'] -ieq $scopeFilter })
        }
        if ($verb -eq 'show' -and $entries.Count -eq 0) {
            Stop-Alm4d -ExitCode 4 -Code 'warning_suppression_not_found' -Message "No warning suppression is configured for '$showId'."
        }
        $human = @(Format-Alm4dTable -Rows $entries -Properties 'id', 'scope', 'reason' -EmptyText 'No warning suppressions configured.')
        $data = if ($verb -eq 'show') { [ordered]@{ id = $showId; suppressions = @($entries) } } else { [ordered]@{ suppressions = @($entries) } }
        return New-Alm4dResult -Data $data -Human $human
    }
    if ($group -eq 'solution' -and $words.Count -gt 2 -and $words[1] -eq 'mapping') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $solutionName = if ($Context.Positionals.Count -gt 0) { [string]$Context.Positionals[0] } else { '' }
        $solutions = @(Get-Alm4dConfigArray -Config $target.Config -Key 'solutions')
        $index = Find-Alm4dEntryIndex -Entries $solutions -Property 'name' -Value $solutionName
        if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'solution_not_found' -Message "Solution '$solutionName' is not configured." }
        $mappings = @(Get-Alm4dMapValue -Map $solutions[$index] -Key 'mappings' -Default @())
        if ($verb -eq 'show') {
            if ($Context.Positionals.Count -gt 1) {
                $source = [string]$Context.Positionals[1]
                $mappings = @($mappings | Where-Object { [string](Get-Alm4dMapValue -Map $_ -Key 'source') -ieq $source })
            }
        }
        $rows = @($mappings | ForEach-Object { [ordered]@{ solution = $solutionName; type = [string](Get-Alm4dMapValue -Map $_ -Key 'type'); source = [string](Get-Alm4dMapValue -Map $_ -Key 'source'); destination = [string](Get-Alm4dMapValue -Map $_ -Key 'destination') } })
        return New-Alm4dResult -Data @{ solution = $solutionName; mappings = @($mappings) } -Human @(Format-Alm4dTable -Rows $rows -Properties 'solution', 'type', 'source', 'destination' -EmptyText 'No mappings configured.')
    }
    if ($group -eq 'solution' -and $words.Count -gt 2 -and $words[1] -eq 'code-site') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $solutionName = if ($Context.Positionals.Count -gt 0) { [string]$Context.Positionals[0] } else { '' }
        $solutions = @(Get-Alm4dConfigArray -Config $target.Config -Key 'solutions')
        $index = Find-Alm4dEntryIndex -Entries $solutions -Property 'name' -Value $solutionName
        if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'solution_not_found' -Message "Solution '$solutionName' is not configured." }
        $codeSites = @(Get-Alm4dMapValue -Map $solutions[$index] -Key 'codeSites' -Default @())
        if ($verb -eq 'show' -and $Context.Positionals.Count -gt 1) {
            $wantedPath = ([string]$Context.Positionals[1]).Trim().Replace('\', '/').TrimEnd('/')
            $codeSites = @($codeSites | Where-Object {
                    $candidatePath = if ($_ -is [System.Collections.IDictionary]) { [string]$_['path'] } else { [string]$_ }
                    $candidatePath.Trim().Replace('\', '/').TrimEnd('/') -ieq $wantedPath
                })
            if ($codeSites.Count -eq 0) { Stop-Alm4d -ExitCode 4 -Code 'code_site_not_found' -Message "Code site '$wantedPath' is not configured for solution '$solutionName'." }
        }
        $rows = @($codeSites | ForEach-Object {
                if ($_ -is [System.Collections.IDictionary]) {
                    [ordered]@{ Solution = $solutionName; Path = [string]$_['path']; DependsOn = (@(Get-Alm4dMapValue -Map $_ -Key 'dependsOn' -Default @()) -join ', ') }
                }
                else {
                    [ordered]@{ Solution = $solutionName; Path = [string]$_; DependsOn = '' }
                }
            })
        return New-Alm4dResult -Data @{ solution = $solutionName; codeSites = @($codeSites | ForEach-Object { ConvertTo-Alm4dJsonCompatible -Value $_ }) } -Human @(Format-Alm4dTable -Rows $rows -Properties 'Solution', 'Path', 'DependsOn' -EmptyText 'No code sites configured.')
    }

    if ($command -eq 'data parallel show') {
        $target = Get-Alm4dTargetForContext -Context $Context
        $settings = Get-Alm4dMapValue -Map $target.Config -Key 'dataJobs'
        $maxParallel = if ($settings -is [System.Collections.IDictionary]) { Get-Alm4dMapValue -Map $settings -Key 'maxParallel' -Default 2 } else { 2 }
        return New-Alm4dResult -Data ([ordered]@{ dataJobs = ConvertTo-Alm4dJsonCompatible -Value $settings; maxParallel = $maxParallel }) -Human @("Data jobs maxParallel: $maxParallel")
    }

    $target = Get-Alm4dTargetForContext -Context $Context
    $data = $null; $rows = @(); $properties = @('Name', 'Value'); $human = @()
    switch ($group) {
        'branch' {
            $branches = Get-Alm4dMapValue -Map $target.Config -Key 'branches' -Default @{}
            if ($verb -eq 'show') {
                $name = [string]$Context.Positionals[0]
                $key = @($branches.Keys | Where-Object { [string]$_ -ieq $name } | Select-Object -First 1)
                if (-not $key) { Stop-Alm4d -ExitCode 4 -Code 'branch_not_found' -Message "Branch '$name' is not configured." }
                $data = @{ branch = [string]$key[0]; configuration = ConvertTo-Alm4dJsonCompatible -Value $branches[$key[0]] }
                $human = @("Branch $($key[0]): $($data.configuration | ConvertTo-Json -Depth 10 -Compress)")
            }
            else {
                $rows = @(foreach ($key in @($branches.Keys)) { $b = $branches[$key]; [ordered]@{ Name = [string]$key; Dev = [string](Get-Alm4dMapValue -Map $b -Key 'developmentEnvironment'); Environments = @(Get-Alm4dMapValue -Map $b -Key 'deploymentEnvironments' -Default @()) -join ', '; ScheduledAnalysis = @(Get-Alm4dMapValue -Map $b -Key 'scheduledAnalysisEnvironments' -Default @()) -join ', ' } })
                $data = [ordered]@{ branches = @(foreach ($key in @($branches.Keys)) { ConvertTo-Alm4dJsonCompatible -Value $branches[$key] }) }
                $properties = @('Name', 'Dev', 'Environments', 'ScheduledAnalysis')
            }
        }
        'environment' {
            $branches = Get-Alm4dMapValue -Map $target.Config -Key 'branches' -Default @{}
            $environments = [System.Collections.Generic.List[object]]::new()
            foreach ($branchKey in @($branches.Keys)) {
                $b = $branches[$branchKey]
                if ($b -isnot [System.Collections.IDictionary]) { continue }
                $scheduled = @(Get-Alm4dMapValue -Map $b -Key 'scheduledAnalysisEnvironments' -Default @())
                $dev = [string](Get-Alm4dMapValue -Map $b -Key 'developmentEnvironment')
                if ($dev) { $environments.Add([ordered]@{ Name = $dev; Branch = [string]$branchKey; Role = 'development'; ScheduledAnalysis = $false }) }
                $deployments = @(Get-Alm4dMapValue -Map $b -Key 'deploymentEnvironments' -Default @())
                foreach ($env in $deployments) { $environments.Add([ordered]@{ Name = [string]$env; Branch = [string]$branchKey; Role = 'deployment'; ScheduledAnalysis = ($scheduled -contains [string]$env) }) }
            }
            if ($verb -eq 'show') {
                $name = [string]$Context.Positionals[0]
                $found = @($environments | Where-Object { $_.Name -ieq $name })
                if ($found.Count -eq 0) { Stop-Alm4d -ExitCode 4 -Code 'environment_not_found' -Message "Environment '$name' is not configured." }
                $data = @{ environments = @($found) }; $human = @(Format-Alm4dTable -Rows $found -Properties 'Name', 'Branch', 'Role', 'ScheduledAnalysis')
            }
            else { $data = @{ environments = @($environments.ToArray()) }; $rows = @($environments.ToArray()); $properties = @('Name', 'Branch', 'Role', 'ScheduledAnalysis') }
        }
        'solution' {
            $items = @(Get-Alm4dConfigArray -Config $target.Config -Key 'solutions')
            if ($verb -eq 'show') {
                $index = Find-Alm4dEntryIndex -Entries $items -Property 'name' -Value ([string]$Context.Positionals[0])
                if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'solution_not_found' -Message "Solution '$($Context.Positionals[0])' is not configured." }
                $data = @{ solution = ConvertTo-Alm4dJsonCompatible -Value $items[$index] }; $human = @((ConvertTo-Alm4dJsonCompatible -Value $items[$index] | ConvertTo-Json -Depth 20) -split "`n")
            }
            else {
                $rows = @(for ($i = 0; $i -lt $items.Count; $i++) { [ordered]@{ Order = $i + 1; Name = [string](Get-Alm4dMapValue -Map $items[$i] -Key 'name'); Unmanaged = [bool](Get-Alm4dMapValue -Map $items[$i] -Key 'deployUnmanaged' -Default $false) } })
                $data = @{ solutions = @(ConvertTo-Alm4dJsonCompatible -Value $items) }; $properties = @('Order', 'Name', 'Unmanaged')
            }
        }
        'cmr' {
            $items = @(Get-Alm4dConfigArray -Config $target.Config -Key 'cmrApps')
            if ($verb -eq 'show') {
                $index = Find-Alm4dEntryIndex -Entries $items -Property 'key' -Value ([string]$Context.Positionals[0])
                if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'cmr_app_not_found' -Message "CMR app '$($Context.Positionals[0])' is not configured." }
                $data = @{ app = ConvertTo-Alm4dJsonCompatible -Value $items[$index] }
                $human = @((ConvertTo-Alm4dJsonCompatible -Value $data.app | ConvertTo-Json -Depth 20) -split "`n")
            }
            else {
                $rows = @($items | ForEach-Object {
                        if ($_ -is [string]) { [ordered]@{ Key = $_; Mode = 'artifact'; DisplayName = ''; SourcePattern = '' } }
                        else { [ordered]@{ Key = [string](Get-Alm4dMapValue -Map $_ -Key 'key'); Mode = [string](Get-Alm4dMapValue -Map $_ -Key 'deploymentMode'); DisplayName = [string](Get-Alm4dMapValue -Map $_ -Key 'displayName'); SourcePattern = [string](Get-Alm4dMapValue -Map $_ -Key 'sourceNamePattern') } }
                    })
                $data = @{ apps = @(ConvertTo-Alm4dJsonCompatible -Value $items) }
                $properties = @('Key', 'Mode', 'DisplayName', 'SourcePattern')
            }
        }
        'd365-app' {
            $items = @(Get-Alm4dConfigArray -Config $target.Config -Key 'd365Apps')
            if ($verb -eq 'show') { $index = Find-Alm4dEntryIndex -Entries $items -Property 'uniqueName' -Value ([string]$Context.Positionals[0]); if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'app_not_found' -Message "Dynamics 365 app '$($Context.Positionals[0])' is not configured." }; $data = @{ app = ConvertTo-Alm4dJsonCompatible -Value $items[$index] } }
            else { $rows = @($items | ForEach-Object { [ordered]@{ Name = [string](Get-Alm4dMapValue -Map $_ -Key 'uniqueName'); MinimumVersion = [string](Get-Alm4dMapValue -Map $_ -Key 'minimumVersion') } }); $data = @{ apps = @(ConvertTo-Alm4dJsonCompatible -Value $items) }; $properties = @('Name', 'MinimumVersion') }
        }
        'classic-pages' {
            $items = @(Get-Alm4dConfigArray -Config $target.Config -Key 'classicPowerPagesSites')
            if ($verb -eq 'show') { $index = Find-Alm4dEntryIndex -Entries $items -Property 'name' -Value ([string]$Context.Positionals[0]); if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'site_not_found' -Message "Classic Power Pages site '$($Context.Positionals[0])' is not configured." }; $data = @{ site = ConvertTo-Alm4dJsonCompatible -Value $items[$index] } }
            else { $rows = @($items | ForEach-Object { [ordered]@{ Name = [string](Get-Alm4dMapValue -Map $_ -Key 'name'); Path = [string](Get-Alm4dMapValue -Map $_ -Key 'path'); WebsiteId = [string](Get-Alm4dMapValue -Map $_ -Key 'websiteId') } }); $data = @{ sites = @(ConvertTo-Alm4dJsonCompatible -Value $items) }; $properties = @('Name', 'Path', 'WebsiteId') }
        }
        'data' {
            $items = @(Get-Alm4dConfigArray -Config $target.Config -Key 'data')
            if ($verb -eq 'show') { $index = Find-Alm4dEntryIndex -Entries $items -Property 'name' -Value ([string]$Context.Positionals[0]); if ($index -lt 0) { $index = Find-Alm4dEntryIndex -Entries $items -Property 'tableName' -Value ([string]$Context.Positionals[0]) }; if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'data_not_found' -Message "Data entry '$($Context.Positionals[0])' is not configured." }; $data = @{ entry = ConvertTo-Alm4dJsonCompatible -Value $items[$index] } }
            else { $rows = @($items | ForEach-Object { if ($_ -is [string]) { [ordered]@{ Name = $_; Table = $_; Path = '' } } else { [ordered]@{ Name = [string](Get-Alm4dMapValue -Map $_ -Key 'name'); Table = [string](Get-Alm4dMapValue -Map $_ -Key 'tableName'); Path = [string](Get-Alm4dMapValue -Map $_ -Key 'path') } } }); $data = @{ entries = @(ConvertTo-Alm4dJsonCompatible -Value $items) }; $properties = @('Name', 'Table', 'Path') }
        }
        'asset' {
            $items = @(Get-Alm4dConfigArray -Config $target.Config -Key 'assets')
            if ($verb -eq 'show') { if ($items -notcontains [string]$Context.Positionals[0]) { Stop-Alm4d -ExitCode 4 -Code 'asset_not_found' -Message "Asset '$($Context.Positionals[0])' is not configured." }; $data = @{ asset = [string]$Context.Positionals[0] } }
            else { $rows = @($items | ForEach-Object { [ordered]@{ Path = [string]$_ } }); $data = @{ assets = @($items) }; $properties = @('Path') }
        }
        'hook' {
            $hooks = Get-Alm4dMapValue -Map $target.Config -Key 'hooks' -Default @{}
            $getHookScript = { param($entry) if ($entry -is [System.Collections.IDictionary]) { if ($entry.Contains('script')) { [string]$entry['script'] } else { [string]$entry['path'] } } else { [string]$entry } }
            $getHookDetails = {
                param($entry)
                if ($entry -is [System.Collections.IDictionary]) {
                    [ordered]@{
                        name                      = [string](Get-Alm4dMapValue -Map $entry -Key 'name' -Default '')
                        script                    = & $getHookScript $entry
                        path                      = & $getHookScript $entry
                        dependsOn                 = @(Get-Alm4dMapValue -Map $entry -Key 'dependsOn' -Default @())
                        skipWhenDataverseDisabled = [bool](Get-Alm4dMapValue -Map $entry -Key 'skipWhenDataverseDisabled' -Default $false)
                    }
                }
                else {
                    [ordered]@{
                        name = ''; script = [string]$entry; path = [string]$entry; dependsOn = @(); skipWhenDataverseDisabled = $false
                    }
                }
            }
            if ($verb -eq 'show') {
                $key = @($hooks.Keys | Where-Object { [string]$_ -ieq [string]$Context.Positionals[0] } | Select-Object -First 1)
                if (-not $key) { Stop-Alm4d -ExitCode 4 -Code 'hook_not_found' -Message "Hook stage '$($Context.Positionals[0])' is not configured." }
                $entries = @(Get-Alm4dHookStageEntry -Value $hooks[$key[0]] | ForEach-Object { & $getHookDetails $_ })
                $data = @{
                    stage   = [string]$key[0]
                    entries = @($entries)
                    scripts = @($entries | ForEach-Object { $_.script })
                }
                $rows = @($entries | ForEach-Object { [ordered]@{ Name = $_.name; Script = $_.script; DependsOn = (@($_.dependsOn) -join ', ') } })
                $human = @(Format-Alm4dTable -Rows $rows -Properties 'Name', 'Script', 'DependsOn' -EmptyText 'The hook stage has no entries.')
            }
            else {
                $rows = @(foreach ($key in @($hooks.Keys | Sort-Object)) {
                        $entries = @(Get-Alm4dHookStageEntry -Value $hooks[$key] | ForEach-Object { & $getHookDetails $_ })
                        if ($entries.Count -eq 0) { [ordered]@{ Stage = [string]$key; Name = ''; Script = ''; DependsOn = '' } }
                        foreach ($entry in $entries) {
                            [ordered]@{ Stage = [string]$key; Name = $entry.name; Script = $entry.script; DependsOn = (@($entry.dependsOn) -join ', ') }
                        }
                    })
                $data = @{ hooks = ConvertTo-Alm4dJsonCompatible -Value $hooks }
                $properties = @('Stage', 'Name', 'Script', 'DependsOn')
            }
        }
        'sharepoint' {
            $root = Get-Alm4dMapValue -Map $target.Config -Key 'sharepointpnp' -Default @{}
            $items = @(Get-Alm4dMapValue -Map $root -Key 'sets' -Default @())
            if ($verb -eq 'show') { $index = Find-Alm4dEntryIndex -Entries $items -Property 'name' -Value ([string]$Context.Positionals[0]); if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'sharepoint_set_not_found' -Message "SharePoint PnP set '$($Context.Positionals[0])' is not configured." }; $data = @{ set = ConvertTo-Alm4dJsonCompatible -Value $items[$index] } }
            else { $rows = @($items | ForEach-Object { [ordered]@{ Name = [string](Get-Alm4dMapValue -Map $_ -Key 'name'); Path = [string](Get-Alm4dMapValue -Map $_ -Key 'path') } }); $data = @{ sets = @(ConvertTo-Alm4dJsonCompatible -Value $items) }; $properties = @('Name', 'Path') }
        }
        'fabric' {
            $root = Get-Alm4dMapValue -Map $target.Config -Key 'fabric' -Default @{}
            $items = @(Get-Alm4dMapValue -Map $root -Key 'workspaces' -Default @())
            $cliVersion = [string](Get-Alm4dMapValue -Map $target.Config -Key 'fabricCliVersion')
            if ($verb -eq 'show') {
                $index = Find-Alm4dEntryIndex -Entries $items -Property 'name' -Value ([string]$Context.Positionals[0])
                if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'fabric_workspace_not_found' -Message "Fabric workspace '$($Context.Positionals[0])' is not configured." }
                $data = [ordered]@{ workspace = ConvertTo-Alm4dJsonCompatible -Value $items[$index]; fabricCliVersion = $cliVersion }
                $human = @((ConvertTo-Alm4dJsonCompatible -Value $data | ConvertTo-Json -Depth 20) -split "`n")
            }
            else {
                $rows = @($items | ForEach-Object { [ordered]@{ Name = [string](Get-Alm4dMapValue -Map $_ -Key 'name'); Path = [string](Get-Alm4dMapValue -Map $_ -Key 'path'); WorkspaceIdVariable = [string](Get-Alm4dMapValue -Map $_ -Key 'workspaceIdEnvironmentVariable'); Unpublish = [bool](Get-Alm4dMapValue -Map $_ -Key 'unpublish' -Default $false) } })
                $data = [ordered]@{ workspaces = @(ConvertTo-Alm4dJsonCompatible -Value $items); fabricCliVersion = $cliVersion }
                $properties = @('Name', 'Path', 'WorkspaceIdVariable', 'Unpublish')
            }
        }
        'infrastructure-module' {
            $items = @(Get-Alm4dConfigArray -Config $target.Config -Key 'modules')
            if ($verb -eq 'show') { $index = Find-Alm4dEntryIndex -Entries $items -Property 'path' -Value ([string]$Context.Positionals[0]); if ($index -lt 0) { Stop-Alm4d -ExitCode 4 -Code 'module_not_found' -Message "Infrastructure module '$($Context.Positionals[0])' is not configured." }; $data = @{ module = ConvertTo-Alm4dJsonCompatible -Value $items[$index] } }
            else { $rows = @($items | ForEach-Object { [ordered]@{ Path = [string](Get-Alm4dMapValue -Map $_ -Key 'path'); Type = [string](Get-Alm4dMapValue -Map $_ -Key 'type') } }); $data = @{ modules = @(ConvertTo-Alm4dJsonCompatible -Value $items) }; $properties = @('Path', 'Type') }
        }
        'solution-check' {
            $data = @{ settings = ConvertTo-Alm4dJsonCompatible -Value (Get-Alm4dMapValue -Map $target.Config -Key 'solutionCheck' -Default @{}) }
            $human = @((ConvertTo-Alm4dJsonCompatible -Value $data.settings | ConvertTo-Json -Depth 20) -split "`n")
        }
        'runner' {
            $data = @{ runner = ConvertTo-Alm4dJsonCompatible -Value (Get-Alm4dMapValue -Map $target.Config -Key 'runner' -Default @{}) }
            $human = @((ConvertTo-Alm4dJsonCompatible -Value $data.runner | ConvertTo-Json -Depth 20) -split "`n")
        }
        'workaround' {
            $data = [ordered]@{
                workarounds = (Get-Alm4dWorkaroundSetting -Config $target.Config)
            }
            $human = @((ConvertTo-Alm4dJsonCompatible -Value $data | ConvertTo-Json -Depth 10) -split "`n")
        }
        'tuning' {
            $data = [ordered]@{
                buildVersion = ConvertTo-Alm4dJsonCompatible -Value (Get-Alm4dMapValue -Map $target.Config -Key 'buildVersion' -Default @{})
                export = ConvertTo-Alm4dJsonCompatible -Value (Get-Alm4dMapValue -Map $target.Config -Key 'export' -Default @{})
                build = ConvertTo-Alm4dJsonCompatible -Value (Get-Alm4dMapValue -Map $target.Config -Key 'build' -Default @{})
                usePackageDeployer = Get-Alm4dMapValue -Map $target.Config -Key 'usePackageDeployer'
                importTimeoutSeconds = Get-Alm4dMapValue -Map $target.Config -Key 'importTimeoutSeconds'
                baselineRelease = [string](Get-Alm4dMapValue -Map (Get-Alm4dMapValue -Map $target.Config -Key 'buildValidation' -Default @{}) -Key 'baselineRelease')
            }
            $human = @((ConvertTo-Alm4dJsonCompatible -Value $data | ConvertTo-Json -Depth 20) -split "`n")
        }
        'value-source' {
            $environmentValueSources = ConvertTo-Alm4dJsonCompatible -Value (Get-Alm4dMapValue -Map $target.Config -Key 'environmentValueSources' -Default @{})
            $data = [ordered]@{ environmentValueSources = $environmentValueSources }
            $human = @(($environmentValueSources | ConvertTo-Json -Depth 20) -split "`n")
        }
        'deployment' {
            $data = [ordered]@{
                provider = $target.Provider
                promotionMode = [string](Get-Alm4dMapValue -Map $target.Config -Key 'GitHubDeploymentPromotionMode' -Default 'manual-gate-tag')
                useEnvironments = [bool](Get-Alm4dMapValue -Map $target.Config -Key 'GitHubUseEnvironments' -Default $true)
                useRepositoryVariablePrefix = [bool](Get-Alm4dMapValue -Map $target.Config -Key 'GitHubUseRepositoryVariablePrefix' -Default $true)
                immutableSubject = [bool](Get-Alm4dMapValue -Map $target.Config -Key 'GitHubUseImmutableWifSubject' -Default $false)
                useAzDoExtension = [bool](Get-Alm4dMapValue -Map $target.Config -Key 'azDOUseAlm4DataverseExtension' -Default $true)
                gitLabPromotionMode = [string](Get-Alm4dMapValue -Map $target.Config -Key 'GitLabDeploymentPromotionMode' -Default 'manual')
                gitLabUseProtectedEnvironments = [bool](Get-Alm4dMapValue -Map $target.Config -Key 'GitLabUseProtectedEnvironments' -Default $true)
            }
            $human = @((ConvertTo-Alm4dJsonCompatible -Value $data | ConvertTo-Json -Depth 10) -split "`n")
        }
        'assurance' {
            $settings = Get-SetupDeploymentAssuranceConfiguration -Config $target.Config
            $data = [ordered]@{
                deploymentAssurance = ConvertTo-Alm4dJsonCompatible -Value ([ordered]@{
                        preflight = [bool]$settings.Preflight
                        verification = [bool]$settings.Verification
                        backup = [ordered]@{ environments = @($settings.BackupEnvironments) }
                    })
            }
            $human = @((ConvertTo-Alm4dJsonCompatible -Value $data.deploymentAssurance | ConvertTo-Json -Depth 10) -split "`n")
        }
        'runtime' {
            $data = [ordered]@{
                pacCliVersion = Get-Alm4dMapValue -Map $target.Config -Key 'pacCliVersion'; nodeVersion = Get-Alm4dMapValue -Map $target.Config -Key 'nodeVersion'
                azureCliVersion = Get-Alm4dMapValue -Map $target.Config -Key 'azureCliVersion'; bicepCliVersion = Get-Alm4dMapValue -Map $target.Config -Key 'bicepCliVersion'
                terraformCliVersion = Get-Alm4dMapValue -Map $target.Config -Key 'terraformCliVersion'
                fabricCliVersion = Get-Alm4dMapValue -Map $target.Config -Key 'fabricCliVersion'
                scriptDependencies = ConvertTo-Alm4dJsonCompatible -Value (Get-Alm4dMapValue -Map $target.Config -Key 'scriptDependencies' -Default @{})
                nugetDependencies = ConvertTo-Alm4dJsonCompatible -Value (Get-Alm4dMapValue -Map $target.Config -Key 'nugetDependencies' -Default @{})
            }
            $human = @((ConvertTo-Alm4dJsonCompatible -Value $data | ConvertTo-Json -Depth 20) -split "`n")
        }
        'identity' {
            if ($verb -eq 'list' -or $verb -eq 'show') {
                $data = Invoke-Alm4dProviderQuery -Target $target -Query @{ Kind = 'identity'; Name = if ($verb -eq 'show') { [string]$Context.Positionals[0] } else { '' } }
                $rows = @(Get-Alm4dMapValue -Map $data -Key 'identities' -Default @())
                if ($verb -eq 'show') { $human = @((ConvertTo-Alm4dJsonCompatible -Value $data | ConvertTo-Json -Depth 20) -split "`n") }
                else { $human = @(Format-Alm4dTable -Rows $rows -Properties 'Name', 'Auth', 'AppId', 'Tenant' -EmptyText 'No identities found.') }
            }
        }
        'value' {
            if ($verb -eq 'list') {
                $environment = [string](Get-Alm4dOption -Context $Context -Name 'environment')
                $data = Invoke-Alm4dProviderQuery -Target $target -Query @{ Kind = 'value'; Environment = $environment }
                $rows = @(Get-Alm4dMapValue -Map $data -Key 'values' -Default @())
                $human = @(Format-Alm4dTable -Rows $rows -Properties 'Name', 'Kind', 'Value' -EmptyText 'No runtime values found.')
            }
        }
        default {
            Stop-Alm4d -ExitCode 1 -Code 'unsupported_command' -Message "No read handler exists for '$command'."
        }
    }
    if ($human.Count -eq 0) { $human = @(Format-Alm4dTable -Rows $rows -Properties $properties) }
    return New-Alm4dResult -Data $data -Human $human
}
