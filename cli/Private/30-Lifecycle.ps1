function Save-Alm4dSecretValue {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'The CLI accepts secret input from a file or standard input at runtime and immediately protects it in the local secret store; no secret is hardcoded.')]
    param(
        [Parameter(Mandatory)][string]$StateDir,
        [Parameter(Mandatory)][string]$Value
    )
    $id = 'sec_' + [guid]::NewGuid().ToString('n')
    $path = Get-Alm4dStateFilePath -StateDir $StateDir -Folder 'secrets' -Id $id -Label 'secret'
    $secure = ConvertTo-SecureString -String $Value -AsPlainText -Force
    $protected = ConvertFrom-SecureString -SecureString $secure
    Write-Alm4dJsonFile -Path $path -Value @{ id = $id; value = $protected }
    if (-not $IsWindows) {
        try { & chmod 600 $path 2>$null } catch { Write-Verbose "Could not set secret file permissions: $($_.Exception.Message)" }
    }
    return $id
}

function Get-Alm4dSecretValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StateDir,
        [Parameter(Mandatory)][string]$Id
    )
    $path = Get-Alm4dStateFilePath -StateDir $StateDir -Folder 'secrets' -Id $Id -Label 'secret'
    $record = Read-Alm4dJsonFile -Path $path
    if ($null -eq $record -or -not $record.ContainsKey('value')) {
        Stop-Alm4d -ExitCode 6 -Code 'secret_missing' -Message "Secret input '$Id' is no longer available." -Hint 'Re-run the command and provide the secret value again.'
    }
    $secure = ConvertTo-SecureString -String ([string]$record['value'])
    $credential = [pscredential]::new('secret', $secure)
    return $credential.GetNetworkCredential().Password
}

function Remove-Alm4dSecretValue {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Removes an ephemeral secret slot after its owning plan or change set has completed.')]
    param([string]$StateDir, [string]$Id)
    if (-not $Id) { return }
    $path = Get-Alm4dStateFilePath -StateDir $StateDir -Folder 'secrets' -Id $Id -Label 'secret'
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue }
}

function Compare-Alm4dSelector {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Left, [Parameter(Mandatory)][System.Collections.IDictionary]$Right)
    $fields = @('Mode', 'Path', 'Repository', 'Ref', 'Organization', 'Project', 'RepoName', 'Owner')
    foreach ($field in $fields) {
        $leftValue = [string]$Left[$field]
        $rightValue = [string]$Right[$field]
        if ($field -eq 'Path' -and $leftValue -and $rightValue) {
            if ([System.IO.Path]::GetFullPath($leftValue) -ine [System.IO.Path]::GetFullPath($rightValue)) { return $false }
        }
        elseif ($leftValue -ine $rightValue) { return $false }
    }
    return $true
}

function Assert-Alm4dImportedPlanTarget {
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][hashtable]$Plan)

    if (-not $Plan.Contains('imported') -or -not [bool]$Plan['imported']) { return }
    if ($Plan['target'] -isnot [System.Collections.IDictionary] -or $Plan['selector'] -isnot [System.Collections.IDictionary]) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_plan_bundle' -Message "Imported plan '$($Plan['id'])' is missing its target or selector."
    }
    if ([string]$Plan['target']['mode'] -ne 'Local') { return }
    if (-not ($Context.Global.Local -or $Context.Global.Context)) {
        Stop-Alm4d -ExitCode 2 -Code 'imported_plan_target_required' -Message "Applying imported local plan '$($Plan['id'])' requires an explicit target." -Hint 'Pass --local <path> or --context <name> matching the imported plan target.'
    }
    $descriptor = Get-Alm4dTargetDescriptor -Global $Context.Global -StateDir $Context.StateDir
    $selector = @{
        Mode = $descriptor.Mode; Path = $descriptor.Path; Repository = $descriptor.Repository; Ref = $descriptor.Ref
        Organization = $descriptor.Organization; Project = $descriptor.Project; RepoName = $descriptor.RepoName; Owner = $descriptor.Owner
    }
    if (-not (Compare-Alm4dSelector -Left $Plan['selector'] -Right $selector)) {
        Stop-Alm4d -ExitCode 4 -Code 'plan_target_mismatch' -Message "Imported plan $($Plan['id']) targets a different local repository." -Hint 'Pass the --local path or --context that matches the imported plan target.'
    }
}

function Get-Alm4dChangeSetSelectorFromContext {
    param([Parameter(Mandatory)][hashtable]$Context)
    $descriptor = Get-Alm4dTargetDescriptor -Global $Context.Global -StateDir $Context.StateDir
    return $descriptor
}

function Add-Alm4dChangeSetIntent {
    <#
    .SYNOPSIS
        Adds a command intent to a change set without changing the target.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][ValidateSet('Configuration', 'Action')][string]$Kind,
        [Parameter(Mandatory)][string]$IntentType,
        [string]$CommandName = '',
        [string[]]$Positionals = @(),
        [hashtable]$Options = @{},
        [hashtable]$Payload = @{}
    )

    $descriptor = Get-Alm4dChangeSetSelectorFromContext -Context $Context
    $selector = [ordered]@{
        Mode = $descriptor.Mode; Provider = $descriptor.Provider; Path = $descriptor.Path
        Repository = $descriptor.Repository; Owner = $descriptor.Owner; RepoName = $descriptor.RepoName
        Organization = $descriptor.Organization; Project = $descriptor.Project; Ref = $descriptor.Ref
        ContextName = $descriptor.ContextName
    }
    $requestedChangeSet = [string]$Context.Global.ChangeSet
    if ($requestedChangeSet) {
        if ($requestedChangeSet -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_change_set_name' -Message "Change set name '$requestedChangeSet' is not valid." -Hint 'Use letters, digits, dots, underscores or hyphens, starting with a letter or digit.'
        }
        $changeSetPath = Join-Path (Join-Path $Context.StateDir 'changesets') "$requestedChangeSet.json"
        if (Test-Path -LiteralPath $changeSetPath -PathType Leaf) {
            $changeSet = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind changeset -Id $requestedChangeSet
            if ([string]$changeSet['status'] -eq 'applied') {
                Stop-Alm4d -ExitCode 4 -Code 'changeset_closed' -Message "Change set '$requestedChangeSet' has already been applied." -Hint 'Choose a new change set name for another multi-step change.'
            }
            if ([string]$changeSet['kind'] -ne $Kind) {
                Stop-Alm4d -ExitCode 4 -Code 'changeset_kind_mismatch' -Message "Change set '$($changeSet['id'])' holds $($changeSet['kind']) intents and cannot accept a $Kind intent." -Hint 'Create a new change set for this command.'
            }
            if (-not (Compare-Alm4dSelector -Left $changeSet['selector'] -Right $selector)) {
                Stop-Alm4d -ExitCode 4 -Code 'changeset_target_mismatch' -Message "Change set '$($changeSet['id'])' targets a different repository." -Hint 'Create a new change set for this target or use a different --change-set name.'
            }
        }
        else {
            $changeSet = [ordered]@{
                id         = $requestedChangeSet
                kind       = $Kind
                selector   = $selector
                createdAt  = [DateTime]::UtcNow.ToString('o')
                status     = 'open'
                targetText = ''
                intents    = @()
            }
        }
    }
    else {
        $changeSet = [ordered]@{
            id         = (New-Alm4dId -Prefix 'chs')
            kind       = $Kind
            selector   = $selector
            createdAt  = [DateTime]::UtcNow.ToString('o')
            status     = 'open'
            targetText = ''
            intents    = @()
        }
    }
    $intent = [ordered]@{
        type        = $IntentType
        command     = $CommandName
        positionals = @($Positionals)
        options     = $Options
        payload     = $Payload
        addedAt     = [DateTime]::UtcNow.ToString('o')
    }
    $changeSet['intents'] = @($changeSet['intents']) + @($intent)
    Save-Alm4dStateItem -StateDir $Context.StateDir -Kind changeset -Item $changeSet
    return $changeSet
}

function Invoke-Alm4dStageResult {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$ChangeSet, [Parameter(Mandatory)][string]$Kind)
    $data = [ordered]@{ changeSetId = $ChangeSet['id']; kind = $ChangeSet['kind']; intentCount = @($ChangeSet['intents']).Count; status = 'staged' }
    $human = @(
        "Staged $Kind intent in change set $($ChangeSet['id']).",
        "No target was changed. Add more commands with --change-set $($ChangeSet['id']), then review with: alm4d change-set plan $($ChangeSet['id'])"
    )
    return New-Alm4dResult -Status 'staged' -Data $data -Human $human
}

function Get-Alm4dConfigRootChanges {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the complete map of changed root configuration values.')]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Original,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Final
    )
    $settings = @{}
    $removed = [System.Collections.Generic.List[string]]::new()
    $seen = @{}
    foreach ($key in @($Original.Keys)) {
        $name = [string]$key
        $seen[$name.ToLowerInvariant()] = $true
        if (-not $Final.ContainsKey($key)) { $removed.Add($name); continue }
        if (-not (Test-SetupConfigurationDataEqual -Left $Original[$key] -Right $Final[$key])) { $settings[$name] = $Final[$key] }
    }
    foreach ($key in @($Final.Keys)) {
        $name = [string]$key
        if (-not $seen.ContainsKey($name.ToLowerInvariant())) { $settings[$name] = $Final[$key] }
    }
    return [pscustomobject]@{ Settings = $settings; Removed = @($removed) }
}

function Get-Alm4dChangeSetHash {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$ChangeSet)
    $canonical = [ordered]@{
        kind = [string]$ChangeSet['kind']
        selector = ConvertTo-Alm4dJsonCompatible -Value $ChangeSet['selector']
        intents = ConvertTo-Alm4dJsonCompatible -Value @($ChangeSet['intents'])
    } | ConvertTo-Json -Depth 40 -Compress
    return Get-Alm4dConfigFileHash -Text $canonical
}

function Get-Alm4dPlanTargetFingerprint {
    param([Parameter(Mandatory)][hashtable]$Target)
    $localPath = if ([string]$Target.Mode -eq 'Local') { [string]$Target.Path } else { '' }
    $text = (@(
            [string]$Target.Mode, [string]$Target.Provider, [string]$Target.Repository, $localPath,
            [string]$Target.Commit, [string]$Target.Branch, (Get-Alm4dConfigFileHash -Text ([string]$Target.ConfigText))
        ) -join "`n")
    return Get-Alm4dConfigFileHash -Text $text
}

function Resolve-Alm4dTargetFilePath {
    <#
    .SYNOPSIS
        Resolves a planned repository-relative file path under a target root.
    .DESCRIPTION
        Imported plans are user-controlled data. Reject rooted paths, empty or
        parent-directory segments, and any path whose normalized location leaves
        the selected target root before reading or writing planned files.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][AllowEmptyString()][string]$RelativePath
    )

    $relative = [string]$RelativePath
    if ([string]::IsNullOrWhiteSpace($relative) -or [System.IO.Path]::IsPathRooted($relative)) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan_path' -Message "Planned file path '$relative' must be relative to the target repository." -Hint 'Create or import a plan with repository-relative file paths.'
    }
    $segments = @($relative -split '[\\/]')
    if (@($segments | Where-Object { $_ -in @('', '.', '..') }).Count -gt 0) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan_path' -Message "Planned file path '$relative' contains an empty or parent-directory segment." -Hint 'Create or import a plan with repository-relative file paths.'
    }
    $rootFull = [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($Root))
    $fullPath = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($rootFull, $relative))
    $separator = [System.IO.Path]::DirectorySeparatorChar
    $prefix = if ($rootFull.EndsWith([string]$separator)) { $rootFull } else { "$rootFull$separator" }
    $comparison = if ($separator -eq [char]'\') { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
    if (-not $fullPath.StartsWith($prefix, $comparison)) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan_path' -Message "Planned file path '$relative' resolves outside the target repository." -Hint 'Create or import a plan with repository-relative file paths.'
    }
    return $fullPath
}

function Add-Alm4dPlanAction {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Actions,
        [Parameter(Mandatory)][string]$Type,
        [Parameter(Mandatory)][string]$Title,
        [string]$Summary = '',
        [hashtable]$Payload = @{},
        [string]$Risk = 'standard'
    )
    $id = 'act_{0:D3}' -f ($Actions.Count + 1)
    $action = [ordered]@{
        id      = $id
        type    = $Type
        title   = $Title
        summary = if ($Summary) { $Summary } else { $Title }
        risk    = $Risk
        payload = $Payload
    }
    $Actions.Add($action)
    return $action
}

function New-Alm4dPlanForChangeSet {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Computes and stores a dry-run plan; it does not modify the target repository or provider resources.')]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][string]$ChangeSetId
    )

    $changeSet = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind changeset -Id $ChangeSetId
    if ([string]$changeSet['status'] -eq 'applied') {
        Stop-Alm4d -ExitCode 4 -Code 'changeset_closed' -Message "Change set '$ChangeSetId' has already been applied." -Hint 'Choose a new change set name for another multi-step change.'
    }
    $descriptor = @{ ConfigSource = '' }
    foreach ($key in @('Mode', 'Provider', 'Path', 'Repository', 'Owner', 'RepoName', 'Organization', 'Project', 'Ref', 'ContextName')) {
        $descriptor[$key] = if ($changeSet['selector'].ContainsKey($key)) { [string]$changeSet['selector'][$key] } else { '' }
    }
    if ($descriptor.Mode -eq 'Local' -and $Context.Global.ContainsKey('ConfigSource') -and -not [string]::IsNullOrWhiteSpace([string]$Context.Global.ConfigSource)) {
        $descriptor.ConfigSource = [string]$Context.Global.ConfigSource
    }
    $creationIntents = @('repo create', 'provider project create', 'provider extension ensure', 'shared create')
    $intentTypes = @($changeSet['intents'] | ForEach-Object { [string]$_['type'] })
    $creationOnly = $changeSet['kind'] -eq 'Action' -and @($intentTypes | Where-Object { $_ -notin $creationIntents }).Count -eq 0
    if ($creationOnly) {
        # Repository and project creation targets do not exist yet, so there is no
        # snapshot to clone before the plan is applied.
        $target = New-Alm4dCreationTarget -Descriptor $descriptor
    }
    else {
        $target = Resolve-Alm4dTarget -Descriptor $descriptor -StateDir $Context.StateDir
    }
    $actions = [System.Collections.Generic.List[object]]::new()
    $files = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()
    $blockers = [System.Collections.Generic.List[string]]::new()
    $hasExistingConfig = [bool]$target.ConfigPath -and (Test-Path -LiteralPath $target.ConfigPath -PathType Leaf)
    if ($hasExistingConfig) {
        $versionState = Get-Alm4dVersionState -Target $target
        # A version pin can upgrade an unknown or older profile. Validate the combined
        # change set against the destination profile so an upgrade is not blocked by
        # features that were unsupported only at the previous version.
        $pinIntents = @($changeSet['intents'] | Where-Object { [string]$_['type'] -eq 'version pin' })
        if ($pinIntents.Count -gt 0) {
            $pinIntent = $pinIntents[-1]
            $pinRef = [string]@($pinIntent['positionals'])[0]
            $pinProfile = Resolve-AlmVersionProfile -Ref $pinRef
            if ($pinProfile.Supported) {
                $versionState = @{
                    Ref = $pinRef; Floating = [bool]$pinProfile.Floating; TemplateVersion = [string]$pinProfile.TemplateVersion
                    CallerTemplateVersion = ''; Supported = $true; ProfileId = [string]$pinProfile.ProfileId
                    Label = [string]$pinProfile.Label; Capabilities = @($pinProfile.Capabilities)
                    PinOptions = @($pinProfile.PinOptions); Warnings = @()
                }
            }
        }
        if (-not $versionState.Supported) {
            Stop-Alm4d -ExitCode 4 -Code 'version_profile_unsupported' -Message "Change set '$ChangeSetId' targets unsupported ALM4Dataverse version '$($versionState.Ref)'." -Hint 'Upgrade or pin to a supported version first: alm4d version pin <version> or alm4d setup --pin-to <version>.' -Details @{ ref = $versionState.Ref; supportedProfiles = @(Get-AlmSupportedVersionProfiles | ForEach-Object { $_.Label }) }
        }
        foreach ($intent in @($changeSet['intents'])) {
            $intentCapability = Get-AlmCommandCapability -CommandName ([string]$intent['type'])
            if (-not (Test-AlmVersionProfileCapability -ProfileId $versionState.ProfileId -Capability $intentCapability)) {
                Stop-Alm4d -ExitCode 4 -Code 'feature_unsupported' -Message "Change set '$ChangeSetId' uses '$($intent['type'])', which requires '$intentCapability' and is not supported by ALM4Dataverse $($versionState.Label)." -Hint 'Upgrade the ALM4Dataverse version to use this feature or remove the intent from a new change set.' -Details @{ feature = $intentCapability; command = [string]$intent['type']; profile = $versionState.ProfileId; label = $versionState.Label }
            }
        }
    }
    else {
        $versionState = @{ Supported = $true; ProfileId = 'uninitialized'; Label = 'uninitialized'; Ref = ''; Floating = $false; Capabilities = @(); TemplateVersion = '' }
    }

    if ($changeSet['kind'] -eq 'Configuration') {
        $original = if ($target.Config.Count -gt 0) { Copy-Alm4dValue -Value $target.Config } else { @{} }
        $working = Copy-Alm4dValue -Value $original
        $originalText = [string]$target.ConfigText
        foreach ($intent in @($changeSet['intents'])) {
            try {
                $result = @(Invoke-Alm4dConfigIntent -Config $working -Intent $intent)
                if ($result.Count -ne 1 -or $null -eq $result[0] -or -not ($result[0].PSObject.Properties.Name -contains 'Warnings')) {
                    throw 'The configuration intent returned an unexpected result.'
                }
                $intentResult = $result[0]
                foreach ($warning in @($intentResult.Warnings)) { if ($warning) { $warnings.Add([string]$warning) } }
                foreach ($blocker in @($intentResult.Blockers)) { if ($blocker) { $blockers.Add([string]$blocker) } }
                foreach ($action in @($intentResult.Actions)) { $actions.Add($action) }
            }
            catch {
                if ($_.Exception -is [Alm4dCliException]) { throw }
                Stop-Alm4d -ExitCode 1 -Code 'intent_plan_failed' -Message "Could not plan intent '$($intent['type'])': $($_.Exception.Message)"
            }
        }
        $issues = @(Test-Alm4dConfigData -Config $working -VersionProfile $versionState)
        foreach ($issue in $issues) {
            if ($issue.Severity -eq 'error') { $blockers.Add("$($issue.Path): $($issue.Message)") }
            else { $warnings.Add("$($issue.Path): $($issue.Message)") }
        }
        $changes = Get-Alm4dConfigRootChanges -Original $original -Final $working
        $newText = $originalText
        if (@($changes.Settings.Keys).Count -gt 0 -or @($changes.Removed).Count -gt 0) {
            $newText = ConvertTo-Alm4dConfigText -OriginalText $originalText -Settings $changes.Settings -RemoveKeys $changes.Removed
        }
        if ($newText -cne $originalText) {
            $files.Add([ordered]@{
                    path       = 'alm-config.psd1'
                    content    = $newText
                    oldContent = $originalText
                    oldHash    = (Get-Alm4dConfigFileHash -Text $originalText)
                    newHash    = (Get-Alm4dConfigFileHash -Text $newText)
                    existed    = [bool](Test-Path -LiteralPath $target.ConfigPath -PathType Leaf)
                })
            $null = Add-Alm4dPlanAction -Actions $actions -Type 'file.write' -Title 'Update alm-config.psd1' -Summary 'Write the planned configuration changes.' -Payload @{ path = 'alm-config.psd1'; newHash = (Get-Alm4dConfigFileHash -Text $newText) }
        }
        $publication = Get-Alm4dPublicationForPlan -Context $Context -Target $target
        if (($target.Mode -ne 'Local' -or $publication.Mode -ne 'none') -and $files.Count -gt 0) {
            $null = Add-Alm4dPlanAction -Actions $actions -Type 'repository.publish' -Title (Get-Alm4dPublicationTitle -Publication $publication) -Summary "Publish $($files.Count) file change(s) using $($publication.Mode)." -Payload @{ publication = $publication } -Risk 'standard'
        }
    }
    else {
        foreach ($intent in @($changeSet['intents'])) {
            $result = Get-Alm4dActionPlan -Target $target -Intent $intent
            foreach ($warning in @($result.Warnings)) { if ($warning) { $warnings.Add([string]$warning) } }
            foreach ($blocker in @($result.Blockers)) { if ($blocker) { $blockers.Add([string]$blocker) } }
            foreach ($action in @($result.Actions)) { $actions.Add($action) }
            foreach ($file in @($result.Files)) { if ($null -ne $file) { $files.Add($file) } }
        }
        if ($files.Count -gt 0) {
            $publication = Get-Alm4dPublicationForPlan -Context $Context -Target $target
            if ($target.Mode -ne 'Local' -or $publication.Mode -ne 'none') {
                $null = Add-Alm4dPlanAction -Actions $actions -Type 'repository.publish' -Title (Get-Alm4dPublicationTitle -Publication $publication) -Summary "Publish $($files.Count) file change(s) using $($publication.Mode)." -Payload @{ publication = $publication } -Risk 'standard'
            }
        }
    }

    # Each intent plans into its own action list, so assign plan-wide IDs after merging
    # every intent. Duplicate IDs would collide in apply/resume result tracking.
    for ($actionIndex = 0; $actionIndex -lt $actions.Count; $actionIndex++) {
        $actions[$actionIndex]['id'] = 'act_{0:D3}' -f ($actionIndex + 1)
    }
    $plan = [ordered]@{
        schemaVersion = 1
        id            = (New-Alm4dId -Prefix 'pln')
        changeSetId       = $changeSet['id']
        kind          = $changeSet['kind']
        createdAt     = [DateTime]::UtcNow.ToString('o')
        expiresAt     = [DateTime]::UtcNow.AddDays(7).ToString('o')
        cliVersion    = $script:Alm4dVersion
        profileId     = $versionState.ProfileId
        profileLabel  = $versionState.Label
        changeSetHash = (Get-Alm4dChangeSetHash -ChangeSet $changeSet)
        targetFingerprint = (Get-Alm4dPlanTargetFingerprint -Target $target)
        selector      = $descriptor
        target        = [ordered]@{
            mode = $target.Mode; provider = $target.Provider; repository = $target.Repository
            path = $target.Path; branch = $target.Branch; defaultBranch = $target.DefaultBranch
            commit = $target.Commit; ref = $target.Ref; configHash = (Get-Alm4dConfigFileHash -Text $target.ConfigText)
            owner = $target.Owner; repoName = $target.RepoName; organization = $target.Organization; project = $target.Project
        }
        status        = if ($blockers.Count -gt 0) { 'blocked' } else { 'ready' }
        actions       = @($actions)
        files         = @($files)
        warnings      = @($warnings)
        blockers      = @($blockers)
        applyId       = ''
    }
    Save-Alm4dStateItem -StateDir $Context.StateDir -Kind plan -Item $plan
    $changeSet['latestPlanId'] = [string]$plan['id']
    Save-Alm4dStateItem -StateDir $Context.StateDir -Kind changeset -Item $changeSet
    return [pscustomobject]@{ Plan = $plan; Target = $target }
}

function Get-Alm4dPublicationForPlan {
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][hashtable]$Target)
    $requested = if ($Context.Global.Publish) { ([string]$Context.Global.Publish).ToLowerInvariant() } else { '' }
    if ($requested -and $requested -notin @('none', 'commit', 'pull-request')) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_publication' -Message "Unsupported publication mode '$requested'." -Hint 'Use none, commit or pull-request.'
    }
    if ($Target.Mode -eq 'Local') {
        if (-not $requested) { $requested = 'none' }
    }
    else {
        if (-not $requested) { $requested = 'pull-request' }
        if ($requested -eq 'none') {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_publication' -Message 'Remote targets require --publish commit or --publish pull-request; --publish none is supported only for local checkouts.' -Hint 'Choose a publication mode or use --local <path>.'
        }
    }
    $remoteUrl = $Target.RemoteUrl
    $targetBranch = if ($Target.DefaultBranch) { $Target.DefaultBranch } else { $Target.Branch }
    if (-not $targetBranch) { $targetBranch = 'main' }
    return [ordered]@{
        mode         = $requested
        targetBranch = $targetBranch
        branchName   = if ($requested -eq 'pull-request') { "alm4d/$($Target.Branch -replace '[^A-Za-z0-9._/-]', '-')" } else { $targetBranch }
        remoteUrl    = $remoteUrl
        provider     = $Target.Provider
        repository   = $Target.Repository
    }
}

function Get-Alm4dPublicationTitle {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Publication)
    switch ($Publication['mode']) {
        'pull-request' { return 'Open pull request with changed files' }
        'commit' { return "Commit files to $($Publication['targetBranch'])" }
        default { return 'Publish files' }
    }
}

function New-Alm4dPlanSummaryResult {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory command result from an existing plan.')]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Plan)
    $summary = [ordered]@{
        changeSetId = [string]$Plan['changeSetId']; planId = [string]$Plan['id']; status = [string]$Plan['status']
        actions = @($Plan['actions'])
        files = @($Plan['files'] | ForEach-Object { @{ path = $_['path']; oldHash = $_['oldHash']; newHash = $_['newHash'] } })
        blockers = @($Plan['blockers']); warnings = @($Plan['warnings'])
    }
    return New-Alm4dResult -Status ([string]$Plan['status']) -Data $summary -Human @(Show-Alm4dPlan -Plan $Plan) -Warnings @($Plan['warnings']) -ExitCode 0
}

function New-Alm4dBlockedApplyResult {
    <#
    .SYNOPSIS
        Reports a requested change that was not made because its plan has blockers.
    .DESCRIPTION
        Keeps the plan details in the result so the caller can read the blockers, but
        returns the same exit code and error as applying a blocked plan. Planning alone
        still succeeds; only a command that was asked to make the change fails.
    .PARAMETER Hint
        Next action to suggest. A stored plan can't be applied later, so applying one by
        its ID needs a new plan rather than the same command again.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory command result from an existing plan.')]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Plan,
        [Parameter()][string]$Hint = 'Fix the blockers, then run the command again.'
    )

    $result = New-Alm4dPlanSummaryResult -Plan $Plan
    $message = "Nothing was changed because the plan has blockers: $(@($Plan['blockers']) -join '; ')"
    $result.ExitCode = 4
    $result.Errors = @([ordered]@{ code = 'plan_blocked'; message = $message; hint = $Hint; retryable = $false; details = @{ planId = [string]$Plan['id']; blockers = @($Plan['blockers']) } })
    $result.Human = @($result.Human) + @('', "Error: $message", "Hint: $Hint")
    return $result
}

function New-Alm4dAppliedPlanResult {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory command result from an existing apply result.')]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Plan,
        [Parameter(Mandatory)][object]$ApplyResult
    )
    $applyData = $ApplyResult.Data
    $Plan['status'] = if ([string]$ApplyResult.Status -eq 'succeeded') { 'applied' } else { 'partial' }
    $summary = [ordered]@{
        changeSetId = [string]$Plan['changeSetId']; planId = [string]$Plan['id']; applyId = [string]$applyData['applyId']; status = [string]$ApplyResult.Status
        actions = @($ApplyResult.Data['actions'])
        files = @($Plan['files'] | ForEach-Object { @{ path = $_['path']; oldHash = $_['oldHash']; newHash = $_['newHash'] } })
        blockers = @($Plan['blockers']); warnings = @($Plan['warnings'])
    }
    $human = @(Show-Alm4dPlan -Plan $Plan) + @('') + @($ApplyResult.Human)
    return New-Alm4dResult -Status ([string]$ApplyResult.Status) -Data $summary -Human $human -Warnings @($ApplyResult.Warnings) -ExitCode ([int]$ApplyResult.ExitCode)
}

function Get-Alm4dChangeSetPlan {
    <#
    .SYNOPSIS
        Returns the latest still-valid plan for a change set, or computes a new one.
    .DESCRIPTION
        Reuses the stored plan only when the change set content and target snapshot still
        match, the plan has not expired, and the CLI version is unchanged. Otherwise a
        fresh immutable plan is created and recorded on the change set. A blocked plan is
        never reused, because its blocker can be outside the repository and already fixed.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][string]$ChangeSetId
    )

    $changeSet = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind changeset -Id $ChangeSetId
    if ([string]$changeSet['status'] -eq 'applied') {
        Stop-Alm4d -ExitCode 4 -Code 'changeset_closed' -Message "Change set '$ChangeSetId' has already been applied." -Hint 'Choose a new change set name for another multi-step change.'
    }
    $latestPlanId = [string]$changeSet['latestPlanId']
    if ($latestPlanId) {
        $latestPlan = $null
        try { $latestPlan = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind plan -Id $latestPlanId } catch { Write-Verbose "Latest plan '$latestPlanId' is not available: $($_.Exception.Message)" }
        if ($null -ne $latestPlan -and [string]$latestPlan['status'] -in @('ready', 'partial') -and
            [string]$latestPlan['cliVersion'] -eq $script:Alm4dVersion -and [string]$latestPlan['changeSetId'] -eq $ChangeSetId -and
            $latestPlan.Contains('changeSetHash') -and $latestPlan.Contains('targetFingerprint')) {
            $notExpired = $true
            if ($latestPlan.Contains('expiresAt') -and $latestPlan['expiresAt']) {
                $expires = [DateTime]::MinValue
                if ([DateTime]::TryParse([string]$latestPlan['expiresAt'], [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$expires)) {
                    $notExpired = $expires.ToUniversalTime() -gt [DateTime]::UtcNow
                }
            }
            if ($notExpired -and (Get-Alm4dChangeSetHash -ChangeSet $changeSet) -eq [string]$latestPlan['changeSetHash']) {
                $currentTarget = Get-Alm4dTargetForPlan -Plan $latestPlan -StateDir $Context.StateDir -ConfigSource ([string]$Context.Global.ConfigSource)
                if ((Get-Alm4dPlanTargetFingerprint -Target $currentTarget) -eq [string]$latestPlan['targetFingerprint']) {
                    return $latestPlan
                }
            }
        }
    }
    return (New-Alm4dPlanForChangeSet -Context $Context -ChangeSetId $ChangeSetId).Plan
}

function Complete-Alm4dChangeSetPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][string]$ChangeSetId,
        [switch]$Apply
    )
    $created = New-Alm4dPlanForChangeSet -Context $Context -ChangeSetId $ChangeSetId
    $plan = $created.Plan
    if (-not $Apply) { return New-Alm4dPlanSummaryResult -Plan $plan }
    if ([string]$plan['status'] -eq 'blocked') { return New-Alm4dBlockedApplyResult -Plan $plan }
    $applyResult = Invoke-Alm4dApplyPlan -Context $Context -PlanId ([string]$plan['id'])
    return New-Alm4dAppliedPlanResult -Plan $plan -ApplyResult $applyResult
}

function Show-Alm4dPlan {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Plan, [switch]$IncludeDiff)
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Plan $($Plan['id'])  [$($Plan['status'])]")
    $target = $Plan['target']
    $lines.Add("Target: $($target['mode']) $($target['provider']) $($target['repository']) $($target['path'])")
    if ($target['commit']) { $lines.Add("Source commit: $($target['commit'])") }
    $lines.Add('')
    if (@($Plan['blockers']).Count -gt 0) {
        $lines.Add('Blockers:')
        foreach ($blocker in @($Plan['blockers'])) { $lines.Add("  - $blocker") }
        $lines.Add('')
    }
    if (@($Plan['warnings']).Count -gt 0) {
        $lines.Add('Warnings:')
        foreach ($warning in @($Plan['warnings'])) { $lines.Add("  - $warning") }
        $lines.Add('')
    }
    $lines.Add('Actions:')
    if (@($Plan['actions']).Count -eq 0) { $lines.Add('  (none)') }
    foreach ($action in @($Plan['actions'])) {
        $lines.Add("  [$($action['id'])] $($action['title']): $($action['summary'])")
    }
    if (-not $IncludeDiff) { return @($lines) }
    foreach ($file in @($Plan['files'])) {
        $diff = Get-Alm4dTextDiff -Old ([string]$file['oldContent']) -New ([string]$file['content']) -Path ([string]$file['path'])
        if ($diff) { $lines.Add(''); $lines.AddRange([string[]]($diff -split "`n")) }
    }
    return @($lines)
}

function Get-Alm4dTargetForPlan {
    param(
        [Parameter(Mandatory)][hashtable]$Plan,
        [Parameter(Mandatory)][string]$StateDir,
        [Parameter()][AllowEmptyString()][string]$ConfigSource = ''
    )
    $descriptor = @{}
    foreach ($key in @('Mode', 'Provider', 'Path', 'Repository', 'Owner', 'RepoName', 'Organization', 'Project', 'Ref', 'ContextName')) {
        $descriptor[$key] = if ($Plan['selector'].ContainsKey($key)) { [string]$Plan['selector'][$key] } else { '' }
    }
    $descriptor.ConfigSource = if ($descriptor.Mode -eq 'Local') { $ConfigSource } else { '' }
    $creationActions = @('provider.repo.create', 'provider.project.create', 'provider.extension.ensure', 'shared.repository.create', 'shared.repository.seed')
    $planActions = @($Plan['actions'] | ForEach-Object { [string]$_['type'] })
    if ($Plan['kind'] -eq 'Action' -and @($planActions | Where-Object { $_ -notin $creationActions }).Count -eq 0) {
        return New-Alm4dCreationTarget -Descriptor $descriptor
    }
    return Resolve-Alm4dTarget -Descriptor $descriptor -StateDir $StateDir
}

function Write-Alm4dPublishedFiles {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Applies the complete set of planned file changes.')]
    param(
        [Parameter(Mandatory)][hashtable]$Plan,
        [Parameter(Mandatory)][string]$StateDir
    )

    $publication = $null
    foreach ($action in @($Plan['actions'])) {
        if ($action['type'] -eq 'repository.publish') { $publication = $action['payload']['publication']; break }
    }
    $files = @($Plan['files'])
    if ($Plan['target']['mode'] -eq 'Local') {
        $root = [string]$Plan['target']['path']
        $resolvedFiles = @(foreach ($file in $files) {
                [pscustomobject]@{ File = $file; FullPath = (Resolve-Alm4dTargetFilePath -Root $root -RelativePath ([string]$file['path'])) }
            })
        foreach ($entry in $resolvedFiles) {
            $fullPath = $entry.FullPath
            $parent = Split-Path -Parent $fullPath
            if ($parent -and -not (Test-Path -LiteralPath $parent)) { $null = New-Item -ItemType Directory -Path $parent -Force }
            [System.IO.File]::WriteAllText($fullPath, [string]$entry.File['content'], [System.Text.UTF8Encoding]::new($false))
        }
        if ($null -ne $publication -and $publication['mode'] -ne 'none') {
            return Publish-Alm4dLocalFiles -Plan $Plan -Publication $publication
        }
        return [pscustomobject]@{ Published = $false; Mode = 'none'; Message = 'Files written to the local checkout.' }
    }
    if ($null -eq $publication -or $publication['mode'] -eq 'none') {
        return [pscustomobject]@{ Published = $false; Mode = 'none'; Message = 'No remote publication requested.' }
    }
    return Publish-Alm4dRemoteFiles -Plan $Plan -Publication $publication -StateDir $StateDir
}

function Write-Alm4dGitAuthenticationConfig {
    <#
    .SYNOPSIS
        Writes a host-scoped Git authorization header into an ephemeral repository config.
    .DESCRIPTION
        Preserves headers for other hosts so a shared update can authenticate to a
        GitHub upstream and an Azure DevOps origin in the same temporary repository.
        Removing authorization lines for the same host replaces any previous token.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes a temporary credential header only into an ephemeral repository that is cleared before deletion.')]
    param(
        [Parameter(Mandatory)][string]$RepositoryPath,
        [Parameter(Mandatory)][AllowEmptyString()][string]$UrlPrefix,
        [Parameter()][AllowEmptyString()][string]$Basic = ''
    )

    $gitConfigPath = Join-Path (Join-Path $RepositoryPath '.git') 'config'
    $parent = Split-Path -Parent $gitConfigPath
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) { $null = New-Item -ItemType Directory -Path $parent -Force }
    $existing = if (Test-Path -LiteralPath $gitConfigPath -PathType Leaf) { [System.IO.File]::ReadAllText($gitConfigPath) } else { '' }
    $targetHeader = if ($UrlPrefix) { "[http `"$UrlPrefix`"]" } else { '' }
    $blocks = [System.Collections.Generic.List[object]]::new()
    $leading = [System.Collections.Generic.List[string]]::new()
    $current = $null
    foreach ($line in @($existing -split "`r?`n")) {
        if ($line -match '^\s*\[.+\]\s*$') {
            if ($null -ne $current) { $blocks.Add($current) }
            $current = @{ Header = $line.Trim(); Lines = [System.Collections.Generic.List[string]]::new() }
        }
        elseif ($null -ne $current) { $current.Lines.Add($line) }
        else { $leading.Add($line) }
    }
    if ($null -ne $current) { $blocks.Add($current) }

    $matched = $null
    if (-not $targetHeader) {
        foreach ($block in $blocks) {
            $remaining = @($block.Lines | Where-Object { $_ -notmatch '^\s*extraheader\s*=\s*AUTHORIZATION:\s*basic\s' })
            $block.Lines = [System.Collections.Generic.List[string]]::new()
            foreach ($line in $remaining) { $block.Lines.Add($line) }
        }
    }
    else {
        foreach ($block in $blocks) {
            if ($block.Header -ieq $targetHeader) { $matched = $block; break }
        }
    }
    if ($null -eq $matched -and $targetHeader -and $Basic) {
        $matched = @{ Header = $targetHeader; Lines = [System.Collections.Generic.List[string]]::new() }
        $blocks.Add($matched)
    }
    if ($null -ne $matched) {
        $remaining = @($matched.Lines | Where-Object { $_ -notmatch '^\s*extraheader\s*=\s*AUTHORIZATION:\s*basic\s' })
        $matched.Lines = [System.Collections.Generic.List[string]]::new()
        foreach ($line in $remaining) { $matched.Lines.Add($line) }
        if ($Basic) { $matched.Lines.Add("`textraheader = AUTHORIZATION: basic $Basic") }
    }

    $output = [System.Collections.Generic.List[string]]::new()
    $leadingText = ($leading -join "`n").TrimEnd()
    if ($leadingText) { $output.Add($leadingText) }
    foreach ($block in $blocks) {
        $lines = @($block.Lines)
        $meaningful = @($lines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($matched -eq $block -and -not $Basic -and $meaningful.Count -eq 0) { continue }
        if (-not $targetHeader -and $meaningful.Count -eq 0 -and $block.Header -match '^\[http "https://(?:github\.com|dev\.azure\.com|gitlab\.com)/"\]$') { continue }
        $output.Add($block.Header)
        foreach ($line in $lines) { $output.Add($line) }
    }
    [System.IO.File]::WriteAllText($gitConfigPath, (($output -join "`n").TrimEnd() + "`n"), [System.Text.UTF8Encoding]::new($false))
    if ($Basic -and -not $script:Alm4dGitAuthPaths.Contains($RepositoryPath)) { $script:Alm4dGitAuthPaths.Add($RepositoryPath) }
}

function Set-Alm4dGitAuthentication {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes a temporary credential header only into an ephemeral repository that is cleared before deletion.')]
    param([Parameter(Mandatory)][string]$RepositoryPath, [Parameter(Mandatory)][string]$Provider)
    $token = ''
    $urlPrefix = ''
    $userName = ''
    if ($Provider -eq 'GitHub') {
        $token = Get-Alm4dGitHubToken -Optional
        $urlPrefix = 'https://github.com/'
        $userName = 'x-access-token'
    }
    elseif ($Provider -eq 'azDO') {
        $token = Get-Alm4dAzDoToken -Optional
        $urlPrefix = 'https://dev.azure.com/'
    }
    elseif ($Provider -eq 'GitLab') {
        $token = Get-Alm4dGitLabToken -Optional
        $urlPrefix = "$(Get-Alm4dGitLabBaseUrl)/"
        $userName = if ([string]::IsNullOrWhiteSpace($env:GITLAB_TOKEN) -and [string]::IsNullOrWhiteSpace($env:GL_TOKEN) -and [string]::IsNullOrWhiteSpace($env:GITLAB_PAT) -and -not [string]::IsNullOrWhiteSpace($env:CI_JOB_TOKEN)) { 'gitlab-ci-token' } else { 'oauth2' }
    }
    if (-not $token) { return }
    $basic = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes("${userName}:$token"))
    Write-Alm4dGitAuthenticationConfig -RepositoryPath $RepositoryPath -UrlPrefix $urlPrefix -Basic $basic
}

function Clear-Alm4dGitAuthentication {
    <#
    .SYNOPSIS
        Removes temporary provider extraheader credentials from an ephemeral repository.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Clears temporary credentials from an ephemeral repository before it is deleted.')]
    param([Parameter(Mandatory)][string]$RepositoryPath)
    Write-Alm4dGitAuthenticationConfig -RepositoryPath $RepositoryPath -UrlPrefix '' -Basic ''
    $gitConfigPath = Join-Path (Join-Path $RepositoryPath '.git') 'config'
    if (Test-Path -LiteralPath $gitConfigPath -PathType Leaf) {
        $content = [System.IO.File]::ReadAllText($gitConfigPath)
        # Remove the empty host sections left after dropping our temporary headers.
        $content = [regex]::Replace($content, '(?ms)^\[http "https://(?:github\.com|dev\.azure\.com|gitlab\.com)/[^"]*"\]\r?\n(?=^\[|\z)', '')
        [System.IO.File]::WriteAllText($gitConfigPath, $content.TrimEnd() + "`n", [System.Text.UTF8Encoding]::new($false))
    }
    while ($script:Alm4dGitAuthPaths.Contains($RepositoryPath)) { $null = $script:Alm4dGitAuthPaths.Remove($RepositoryPath) }
}

function Publish-Alm4dLocalFiles {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Publishes the complete set of planned files as one commit.')]
    param([Parameter(Mandatory)][hashtable]$Plan, [Parameter(Mandatory)][System.Collections.IDictionary]$Publication)
    $root = [string]$Plan['target']['path']
    $plannedPaths = @($Plan['files'] | ForEach-Object { [string]$_['path'] })
    if ($plannedPaths.Count -eq 0) {
        return [pscustomobject]@{ Published = $false; Mode = [string]$Publication['mode']; Message = 'No planned files to publish.' }
    }
    $branch = [string]$Publication['branchName']
    $currentBranch = (Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $root, 'rev-parse', '--abbrev-ref', 'HEAD')).StdOut.Trim()
    if ($Publication['mode'] -eq 'pull-request' -and $branch -ne $currentBranch) {
        $created = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $root, 'checkout', '--quiet', '-b', $branch)
        if ($created.ExitCode -ne 0) {
            $switched = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $root, 'checkout', '--quiet', $branch)
            if ($switched.ExitCode -ne 0) { Stop-Alm4d -ExitCode 4 -Code 'publish_failed' -Message "Could not switch to publication branch '$branch'." }
        }
    }
    $null = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $root, 'add', '--', $plannedPaths)
    $message = "Apply ALM4Dataverse plan $($Plan['id'])"
    # Pass the planned paths as a pathspec so unrelated changes already in the index
    # stay out of the publication commit.
    $commitArguments = @('-C', $root, 'commit', '--quiet', '-m', $message, '--') + $plannedPaths
    $commit = Invoke-Alm4dProcess -FilePath 'git' -Arguments $commitArguments
    if ($commit.ExitCode -ne 0 -and (($commit.StdOut + $commit.StdErr) -notmatch '(?i)nothing to commit')) {
        Stop-Alm4d -ExitCode 4 -Code 'publish_failed' -Message "Could not commit planned files: $(($commit.StdErr + $commit.StdOut).Trim())"
    }
    $head = (Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $root, 'rev-parse', 'HEAD')).StdOut.Trim()
    $push = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $root, 'push', '--quiet', 'origin', "HEAD:refs/heads/$branch")
    if ($push.ExitCode -ne 0) {
        Stop-Alm4d -ExitCode 4 -Code 'publish_failed' -Message "Could not push publication branch '$branch': $(($push.StdErr + $push.StdOut).Trim())"
    }
    if ($Publication['mode'] -eq 'pull-request') {
        $null = New-Alm4dPullRequest -Plan $Plan -Publication $Publication -BranchName $branch
    }
    return [pscustomobject]@{ Published = $true; Mode = [string]$Publication['mode']; Branch = $branch; Commit = $head; Message = "Published to $branch." }
}

function Publish-Alm4dRemoteFiles {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Publishes the complete set of planned files as one commit.')]
    param(
        [Parameter(Mandatory)][hashtable]$Plan,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Publication,
        [Parameter(Mandatory)][string]$StateDir
    )
    $url = if ($Publication['remoteUrl']) { [string]$Publication['remoteUrl'] } else { Get-Alm4dRepositoryUrl -Descriptor @{ Mode = $Plan['target']['mode']; Repository = $Plan['target']['repository']; Owner = $Plan['target']['owner']; RepoName = $Plan['target']['repoName']; Organization = $Plan['target']['organization']; Project = $Plan['target']['project'] } }
    $cloneRoot = Join-Path (Join-Path $StateDir 'snapshots') ("apply-" + [guid]::NewGuid().ToString('n'))
    try {
        $null = New-Item -ItemType Directory -Path $cloneRoot -Force
        $init = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('init', '--quiet', $cloneRoot)
        $remote = if ($init.ExitCode -eq 0) { Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $cloneRoot, 'remote', 'add', 'origin', $url) } else { $init }
        if ($init.ExitCode -ne 0 -or $remote.ExitCode -ne 0) {
            Stop-Alm4d -ExitCode 3 -Code 'publish_failed' -Message "Could not prepare publication clone for $($Plan['target']['repository'])."
        }
        # Configure the provider credential before fetching so private remote targets
        # can publish without a local Git credential helper.
        Set-Alm4dGitAuthentication -RepositoryPath $cloneRoot -Provider ([string]$Plan['target']['provider'])
        $plannedCommit = [string]$Plan['target']['commit']
        $fetch = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $cloneRoot, 'fetch', '--quiet', '--depth', '1', 'origin', $plannedCommit)
        if ($fetch.ExitCode -ne 0) {
            $fetch = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $cloneRoot, 'fetch', '--quiet', 'origin')
        }
        if ($fetch.ExitCode -ne 0) {
            $message = ($fetch.StdErr + "`n" + $fetch.StdOut).Trim()
            Stop-Alm4d -ExitCode 3 -Code 'publish_failed' -Message "Could not fetch $($Plan['target']['repository']) for publication: $message"
        }
        $checkout = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $cloneRoot, 'checkout', '--quiet', '--detach', $plannedCommit)
        if ($checkout.ExitCode -ne 0) {
            Stop-Alm4d -ExitCode 4 -Code 'plan_stale' -Message "The planned base commit '$($Plan['target']['commit'])' is no longer available in $($Plan['target']['repository'])." -Hint 'Create a new plan.'
        }
        $headRef = "refs/heads/$($Publication['targetBranch'])"
        $remoteHead = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $cloneRoot, 'ls-remote', 'origin', $headRef)
        $remoteSha = if ($remoteHead.ExitCode -eq 0 -and $remoteHead.StdOut.Trim()) { ($remoteHead.StdOut.Trim() -split '\s+')[0] } else { '' }
        if ($remoteSha -and $Plan['target']['commit'] -and $remoteSha -ne [string]$Plan['target']['commit'] -and $Plan['target']['branch'] -eq $Publication['targetBranch']) {
            Stop-Alm4d -ExitCode 4 -Code 'plan_stale' -Message "Branch '$($Publication['targetBranch'])' moved from $($Plan['target']['commit']) to $remoteSha after planning." -Hint 'Create a new plan against the current branch.'
        }
        $resolvedFiles = @(foreach ($file in @($Plan['files'])) {
                [pscustomobject]@{ File = $file; FullPath = (Resolve-Alm4dTargetFilePath -Root $cloneRoot -RelativePath ([string]$file['path'])) }
            })
        foreach ($entry in $resolvedFiles) {
            $fullPath = $entry.FullPath
            $parent = Split-Path -Parent $fullPath
            if ($parent -and -not (Test-Path -LiteralPath $parent)) { $null = New-Item -ItemType Directory -Path $parent -Force }
            [System.IO.File]::WriteAllText($fullPath, [string]$entry.File['content'], [System.Text.UTF8Encoding]::new($false))
        }
        $null = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $cloneRoot, 'add', '--', @($Plan['files'] | ForEach-Object { [string]$_['path'] }))
        $message = "Apply ALM4Dataverse plan $($Plan['id'])"
        $commit = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $cloneRoot, 'commit', '--quiet', '-m', $message)
        if ($commit.ExitCode -ne 0) {
            Stop-Alm4d -ExitCode 4 -Code 'publish_failed' -Message "Could not create publication commit: $(($commit.StdErr + $commit.StdOut).Trim())"
        }
        $head = (Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $cloneRoot, 'rev-parse', 'HEAD')).StdOut.Trim()
        if ($Publication['mode'] -eq 'pull-request') {
            $localBranch = [string]$Publication['branchName']
            $null = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $cloneRoot, 'checkout', '--quiet', '-b', $localBranch)
        }
        else { $localBranch = [string]$Publication['targetBranch'] }
        $push = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $cloneRoot, 'push', '--quiet', 'origin', "HEAD:refs/heads/$localBranch")
        if ($push.ExitCode -ne 0) {
            Stop-Alm4d -ExitCode 4 -Code 'publish_failed' -Message "Could not push publication branch '$localBranch': $(($push.StdErr + $push.StdOut).Trim())"
        }
        $pullRequest = $null
        if ($Publication['mode'] -eq 'pull-request') {
            $pullRequest = New-Alm4dPullRequest -Plan $Plan -Publication $Publication -BranchName $localBranch
        }
        return [pscustomobject]@{ Published = $true; Mode = [string]$Publication['mode']; Branch = $localBranch; Commit = $head; PullRequest = $pullRequest; Message = "Published to $localBranch." }
    }
    finally {
        if (Test-Path -LiteralPath $cloneRoot) {
            Clear-Alm4dGitAuthentication -RepositoryPath $cloneRoot
            Remove-Item -LiteralPath $cloneRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-Alm4dApplyPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][string]$PlanId,
        [switch]$Resume
    )

    $plan = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind plan -Id $PlanId
    if ([string]$plan['cliVersion'] -ne $script:Alm4dVersion) {
        Stop-Alm4d -ExitCode 4 -Code 'plan_version_mismatch' -Message "Plan $PlanId was created by CLI version $($plan['cliVersion']), but this is $($script:Alm4dVersion)." -Hint 'Create a new plan with the installed CLI version.'
    }
    if ([string]$plan['status'] -eq 'blocked') {
        return New-Alm4dBlockedApplyResult -Plan $plan -Hint 'Fix the blockers, then create a new plan.'
    }
    if ($plan.Contains('expiresAt') -and $plan['expiresAt']) {
        $expires = [DateTime]::MinValue
        if ([DateTime]::TryParse([string]$plan['expiresAt'], [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$expires) -and $expires.ToUniversalTime() -lt [DateTime]::UtcNow) {
            Stop-Alm4d -ExitCode 4 -Code 'plan_expired' -Message "Plan $PlanId expired at $($plan['expiresAt'])." -Hint 'Create a new plan from the change set.'
        }
    }
    if ([string]$plan['status'] -eq 'applied') {
        $previous = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind result -Id ([string]$plan['applyId'])
        return New-Alm4dResult -Status 'already_applied' -Data @{ planId = $PlanId; applyId = $previous['id']; actions = $previous['actions'] } -Human @("Plan $PlanId was already applied as $($previous['applyId']).")
    }
    if ([string]$plan['status'] -eq 'partial' -and -not $Resume) {
        Stop-Alm4d -ExitCode 5 -Code 'resume_required' -Message "Plan $PlanId has a partial result." -Hint 'Use --resume to continue only actions whose outcomes are known, or create a new plan.'
    }
    Assert-Alm4dImportedPlanTarget -Context $Context -Plan $plan
    if (-not $Context.Global.Yes -and $Context.Global.NoInput) {
        Stop-Alm4d -ExitCode 6 -Code 'confirmation_required' -Message "Applying plan $PlanId requires --yes in non-interactive mode." -Hint 'Review the plan, then run the apply command with --yes.'
    }
    if (-not $Context.Global.Yes) {
        $answer = Read-Host "Apply plan $PlanId to $($plan['target']['repository'])$($plan['target']['path'])? Type yes to continue"
        if ([string]$answer -notmatch '^(?i:yes|y)$') {
            Stop-Alm4d -ExitCode 6 -Code 'confirmation_declined' -Message 'Apply was not confirmed.'
        }
    }

    $target = Get-Alm4dTargetForPlan -Plan $plan -StateDir $Context.StateDir -ConfigSource ([string]$Context.Global.ConfigSource)
    if ($plan.Contains('targetFingerprint') -and -not [string]::IsNullOrWhiteSpace([string]$plan['targetFingerprint'])) {
        $currentFingerprint = Get-Alm4dPlanTargetFingerprint -Target $target
        if ($currentFingerprint -ne [string]$plan['targetFingerprint']) {
            Stop-Alm4d -ExitCode 4 -Code 'plan_stale' -Message "The target changed after plan $PlanId was created." -Hint 'Create a new plan from the current target state.'
        }
    }
    foreach ($file in @($plan['files'])) {
        $null = Resolve-Alm4dTargetFilePath -Root ([string]$target.Path) -RelativePath ([string]$file['path'])
    }
    # Verify local file preconditions before making any change.
    if ($plan['target']['mode'] -eq 'Local') {
        foreach ($file in @($plan['files'])) {
            $fullPath = Resolve-Alm4dTargetFilePath -Root ([string]$plan['target']['path']) -RelativePath ([string]$file['path'])
            $current = if (Test-Path -LiteralPath $fullPath -PathType Leaf) { Get-Content -LiteralPath $fullPath -Raw } else { '' }
            if ((Get-Alm4dConfigFileHash -Text $current) -ne [string]$file['oldHash']) {
                Stop-Alm4d -ExitCode 4 -Code 'plan_stale' -Message "File '$($file['path'])' changed after plan $PlanId was created." -Hint 'Create a new plan from the current files.'
            }
        }
    }

    $previousResult = $null
    if ($Resume -and $plan['applyId']) {
        try { $previousResult = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind result -Id ([string]$plan['applyId']) } catch { $previousResult = $null }
    }
    $actionResults = @()
    if ($previousResult) { $actionResults = @($previousResult['actions']) }
    $byId = @{}
    foreach ($entry in $actionResults) { $byId[[string]$entry['id']] = $entry }

    foreach ($action in @($plan['actions'])) {
        $actionType = [string]$action['type']
        if ($actionType -notin @('shared.repository.update', 'shared.repository.seed')) { continue }
        $prior = if ($byId.ContainsKey([string]$action['id'])) { $byId[[string]$action['id']] } else { $null }
        if ($null -ne $prior -and [string]$prior['status'] -in @('applied', 'skipped', 'unconfirmed')) { continue }
        if ($actionType -eq 'shared.repository.update') {
            Assert-Alm4dSharedUpdatePlanCurrent -Action $action
        }
        else {
            Assert-Alm4dSharedCreatePlanCurrent -Action $action
        }
    }

    $fileWriteDone = $false
    $publicationResult = $null

    foreach ($action in @($plan['actions'])) {
        $id = [string]$action['id']
        $existing = if ($byId.ContainsKey($id)) { $byId[$id] } else { $null }
        if ($existing -and [string]$existing['status'] -in @('applied', 'skipped')) { continue }
        if ($existing -and [string]$existing['status'] -eq 'unconfirmed') {
            $byId[$id] = [ordered]@{ id = $id; type = [string]$action['type']; status = 'unconfirmed'; summary = 'Not retried because the previous outcome was not confirmed.'; finishedAt = [DateTime]::UtcNow.ToString('o') }
            break
        }

        $started = [DateTime]::UtcNow.ToString('o')
        try {
            if ($action['type'] -eq 'file.write') {
                if (-not $fileWriteDone) {
                    $publicationResult = Write-Alm4dPublishedFiles -Plan $plan -StateDir $Context.StateDir
                    $fileWriteDone = $true
                }
                $byId[$id] = [ordered]@{ id = $id; type = 'file.write'; status = 'applied'; summary = "Wrote $($action['payload']['path'])."; startedAt = $started; finishedAt = [DateTime]::UtcNow.ToString('o') }
            }
            elseif ($action['type'] -eq 'repository.publish') {
                if (-not $fileWriteDone) {
                    $publicationResult = Write-Alm4dPublishedFiles -Plan $plan -StateDir $Context.StateDir
                    $fileWriteDone = $true
                }
                if ($null -eq $publicationResult -or -not $publicationResult.Published) {
                    $byId[$id] = [ordered]@{ id = $id; type = 'repository.publish'; status = 'skipped'; summary = 'No publication was needed.'; startedAt = $started; finishedAt = [DateTime]::UtcNow.ToString('o') }
                }
                else {
                    $byId[$id] = [ordered]@{ id = $id; type = 'repository.publish'; status = 'applied'; summary = $publicationResult.Message; details = $publicationResult; startedAt = $started; finishedAt = [DateTime]::UtcNow.ToString('o') }
                }
            }
            else {
                $detail = Invoke-Alm4dPlanAction -Action $action -Plan $plan -Target $target -StateDir $Context.StateDir
                $byId[$id] = [ordered]@{ id = $id; type = [string]$action['type']; status = 'applied'; summary = if ($detail -and $detail.Summary) { [string]$detail.Summary } else { [string]$action['summary'] }; details = $detail; startedAt = $started; finishedAt = [DateTime]::UtcNow.ToString('o') }
            }
        }
        catch {
            $exception = $_.Exception
            $isUnconfirmed = $false
            $details = $null
            if ($exception -is [Alm4dCliException]) {
                $details = $exception.Details
                if ($details -is [System.Collections.IDictionary] -and $details.Contains('unconfirmed') -and [bool]$details['unconfirmed']) { $isUnconfirmed = $true }
            }
            $status = if ($isUnconfirmed) { 'unconfirmed' } else { 'failed' }
            $byId[$id] = [ordered]@{ id = $id; type = [string]$action['type']; status = $status; summary = [string]$exception.Message; retryable = (-not $isUnconfirmed); startedAt = $started; finishedAt = [DateTime]::UtcNow.ToString('o') }
            # Later actions may depend on this one. Stop and mark them not_run so a
            # failed or unconfirmed prerequisite is never followed by an unsafe write.
            break
        }
    }
    foreach ($action in @($plan['actions'])) {
        if (-not $byId.ContainsKey([string]$action['id'])) {
            $byId[[string]$action['id']] = [ordered]@{ id = [string]$action['id']; type = [string]$action['type']; status = 'not_run'; summary = 'Not run.' }
        }
    }
    $orderedResults = @(foreach ($action in @($plan['actions'])) { $byId[[string]$action['id']] })
    $failed = @($orderedResults | Where-Object { $_['status'] -in @('failed', 'unconfirmed', 'not_run') })
    $status = if ($failed.Count -eq 0) { 'succeeded' } else { 'partial' }
    $resultId = if ($previousResult) { [string]$previousResult['id'] } else { New-Alm4dId -Prefix 'res' }
    $result = [ordered]@{
        schemaVersion = 1
        id            = $resultId
        planId        = $PlanId
        status        = $status
        createdAt     = if ($previousResult) { [string]$previousResult['createdAt'] } else { [DateTime]::UtcNow.ToString('o') }
        finishedAt    = [DateTime]::UtcNow.ToString('o')
        target        = $plan['target']
        actions       = @($orderedResults)
    }
    Save-Alm4dStateItem -StateDir $Context.StateDir -Kind result -Item $result
    $plan['status'] = if ($status -eq 'succeeded') { 'applied' } else { 'partial' }
    $plan['applyId'] = $resultId
    Save-Alm4dStateItem -StateDir $Context.StateDir -Kind plan -Item $plan
    if ($status -eq 'succeeded') {
        try {
            $appliedChangeSet = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind changeset -Id ([string]$plan['changeSetId'])
            $appliedChangeSet['status'] = 'applied'
            $appliedChangeSet['appliedBy'] = $PlanId
            $appliedChangeSet['appliedAt'] = [DateTime]::UtcNow.ToString('o')
            Save-Alm4dStateItem -StateDir $Context.StateDir -Kind changeset -Item $appliedChangeSet
        }
        catch {
            Write-Verbose "Could not mark change set '$($plan['changeSetId'])' as applied: $($_.Exception.Message)"
        }
    }
    $sourceChangeSet = $null
    try { $sourceChangeSet = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind changeset -Id ([string]$plan['changeSetId']) } catch { Write-Verbose "Source change set for plan '$PlanId' is not available: $($_.Exception.Message)" }
    if ($null -ne $sourceChangeSet) {
        foreach ($intent in @($sourceChangeSet['intents'])) {
            # Secret slots are released only after the plan has run. A partial result keeps
            # them until the user discards the change set or resolves the plan.
            if ($status -eq 'succeeded' -and $intent['payload'] -is [System.Collections.IDictionary] -and $intent['payload'].Contains('secretId')) {
                Remove-Alm4dSecretValue -StateDir $Context.StateDir -Id ([string]$intent['payload']['secretId'])
            }
        }
    }
    $human = Show-Alm4dApplyResult -Result $result
    return New-Alm4dResult -Status $status -Data @{ planId = $PlanId; applyId = $resultId; actions = $orderedResults } -Human $human -ExitCode $(if ($status -eq 'succeeded') { 0 } else { 5 })
}

function Show-Alm4dApplyResult {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Result)
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Apply $($Result['id']) for plan $($Result['planId']): $($Result['status'])")
    foreach ($action in @($Result['actions'])) {
        $lines.Add("  [$($action['id'])] $($action['status']): $($action['summary'])")
    }
    return @($lines)
}

function Send-Alm4dPlanBundle {
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][string]$PlanId, [Parameter(Mandatory)][string]$FilePath)
    $plan = Get-Alm4dStateItem -StateDir $Context.StateDir -Kind plan -Id $PlanId
    $bundle = [ordered]@{ kind = 'alm4d.plan.bundle'; schemaVersion = 1; exportedAt = [DateTime]::UtcNow.ToString('o'); plan = $plan }
    $fullPath = [System.IO.Path]::GetFullPath($FilePath)
    Write-Alm4dJsonFile -Path $fullPath -Value $bundle
    return New-Alm4dResult -Data @{ planId = $PlanId; file = $fullPath } -Human @("Exported plan $PlanId to $fullPath.")
}

function Receive-Alm4dPlanBundle {
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][string]$FilePath)
    $path = [System.IO.Path]::GetFullPath($FilePath)
    $bundle = Read-Alm4dJsonFile -Path $path
    if ($null -eq $bundle -or [string]$bundle['kind'] -ne 'alm4d.plan.bundle' -or $null -eq $bundle['plan']) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_plan_bundle' -Message "'$path' is not an alm4d plan bundle."
    }
    $plan = $bundle['plan']
    if ($plan -isnot [System.Collections.IDictionary]) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_plan_bundle' -Message "'$path' does not contain a plan object."
    }
    if ([int]$plan['schemaVersion'] -ne 1) {
        Stop-Alm4d -ExitCode 2 -Code 'unsupported_plan_bundle' -Message "Plan bundle schema version $($plan['schemaVersion']) is not supported."
    }
    $plan['imported'] = $true
    Save-Alm4dStateItem -StateDir $Context.StateDir -Kind plan -Item $plan
    return New-Alm4dResult -Data @{ planId = [string]$plan['id']; file = $path } -Human @("Imported plan $($plan['id']) from $path.")
}
