function Get-SetupDataverseRequirementConfiguration {
    <#
    .SYNOPSIS
        Reads the repository Dataverse requirement for guided setup.
    .DESCRIPTION
        Defaults to requiring Dataverse when requiresDataverse is missing or null.
        Rejects non-Boolean values so setup and validation report the same contract
        as the pipelines.
    .PARAMETER Config
        Merged alm-config.psd1 data used to assemble the setup wizard state.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $requiresDataverse = $true
    if ($null -ne $Config -and $Config.Contains('requiresDataverse') -and $null -ne $Config['requiresDataverse']) {
        if ($Config['requiresDataverse'] -isnot [bool]) {
            throw 'requiresDataverse must be $true or $false.'
        }
        $requiresDataverse = [bool]$Config['requiresDataverse']
    }

    return [pscustomobject]@{
        RequiresDataverse = [bool]$requiresDataverse
    }
}

function Test-SetupDataverseRequirementConfiguration {
    <#
    .SYNOPSIS
        Validates the Dataverse requirement setup values before preview or apply.
    .DESCRIPTION
        Returns error records with Severity and Message properties. The editor and
        configuration validation share this check so an invalid value cannot be
        written or accepted silently.
    .PARAMETER Configuration
        Dataverse requirement configuration from Get-SetupDataverseRequirementConfiguration.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )

    $issues = [System.Collections.Generic.List[object]]::new()
    $requiresDataverseValue = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'RequiresDataverse'
    if ($null -eq $requiresDataverseValue) { $requiresDataverseValue = $true }
    if ($requiresDataverseValue -isnot [bool]) {
        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = 'requiresDataverse must be $true or $false.' })
    }
    return @($issues.ToArray())
}

function Assert-SetupDataverseRequirementConfiguration {
    <#
    .SYNOPSIS
        Stops preview or apply when the Dataverse requirement configuration is invalid.
    .PARAMETER Configuration
        Dataverse requirement configuration from Get-SetupDataverseRequirementConfiguration.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )

    $errors = @(Test-SetupDataverseRequirementConfiguration -Configuration $Configuration | Where-Object { $_.Severity -eq 'Error' })
    if ($errors.Count -gt 0) {
        throw "Dataverse requirement configuration is invalid: $($errors[0].Message)"
    }
}

function Get-SetupDataverseRequirementDisplay {
    <#
    .SYNOPSIS
        Returns Yes or No for the editable Requires Dataverse form value.
    .PARAMETER Configuration
        Dataverse requirement configuration from Get-SetupDataverseRequirementConfiguration.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns one display value for the single Dataverse requirement setting.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )

    $requiresDataverse = [bool](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'RequiresDataverse')
    if ($requiresDataverse) { return 'Yes' }
    return 'No'
}

function Get-SetupDataverseRequirementSummary {
    <#
    .SYNOPSIS
        Summarizes the repository Dataverse requirement on the setup step row.
    .PARAMETER Configuration
        Dataverse requirement configuration from Get-SetupDataverseRequirementConfiguration.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Summarizes the single Dataverse requirement setting.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )

    return "Requires Dataverse: $(Get-SetupDataverseRequirementDisplay -Configuration $Configuration)"
}

function ConvertTo-SetupDataverseRequirementConfigurationData {
    <#
    .SYNOPSIS
        Converts the Dataverse requirement editor state into alm-config.psd1 root values.
    .PARAMETER Configuration
        Dataverse requirement configuration from Get-SetupDataverseRequirementConfiguration.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )

    return [ordered]@{
        requiresDataverse = [bool](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'RequiresDataverse')
    }
}

function Set-SetupDataverseRequirementConfigurationSetting {
    <#
    .SYNOPSIS
        Copies the edited Dataverse requirement into the setup settings map.
    .PARAMETER Settings
        Mutable setup configuration settings map written on preview and apply.
    .PARAMETER Configuration
        Dataverse requirement configuration from the step editor.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates an in-memory setup settings map only; repository writes happen after preview.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter(Mandatory)][pscustomobject]$Configuration
    )

    $data = ConvertTo-SetupDataverseRequirementConfigurationData -Configuration $Configuration
    foreach ($key in @('requiresDataverse')) {
        foreach ($existing in @($Settings.Keys)) {
            if ([string]$existing -ieq $key) {
                $Settings.Remove($existing)
            }
        }
    }
    foreach ($entry in $data.GetEnumerator()) {
        $Settings[[string]$entry.Key] = $entry.Value
    }
}

function Get-SetupDataverseRequirementDiagnosticConfiguration {
    <#
    .SYNOPSIS
        Builds the draft configuration used to check the Dataverse requirement warning.
    .DESCRIPTION
        Starts from the committed application configuration and overlays the current
        wizard selections, including the edited requirement, settings maps, solutions,
        Dynamics 365 apps, data, classic Power Pages sites, modules and security
        assignments. This lets guided setup report the shared ALM-042 warning before
        the draft is published.
    .PARAMETER BaseConfiguration
        Committed application configuration from Get-OptionalAlmConfigForSetup.
    .PARAMETER WizardState
        Mutable branch-aware setup wizard state.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BaseConfiguration,
        [Parameter(Mandatory)][object]$WizardState
    )

    $configuration = [ordered]@{}
    if ($null -ne $BaseConfiguration) {
        foreach ($key in $BaseConfiguration.Keys) {
            $configuration[[string]$key] = $BaseConfiguration[$key]
        }
    }
    $settings = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'ConfigurationSettings'
    if ($settings -is [System.Collections.IDictionary]) {
        foreach ($key in $settings.Keys) {
            $configuration[[string]$key] = $settings[$key]
        }
    }
    $requirement = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataverseRequirement'
    if ($null -ne $requirement) {
        $requiresDataverse = Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'RequiresDataverse'
        if ($null -ne $requiresDataverse) {
            $configuration['requiresDataverse'] = [bool]$requiresDataverse
        }
    }

    $hasStateProperty = {
        param([string]$Name)
        if ($WizardState -is [System.Collections.IDictionary]) {
            return $WizardState.Contains($Name)
        }
        return $null -ne $WizardState.PSObject.Properties[$Name]
    }
    $solutionData = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SolutionResult'
    if ($null -eq $solutionData) {
        $solutionData = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SolutionData'
    }
    if ($null -ne $solutionData) {
        $configuration['solutions'] = @(Get-OptionalObjectPropertyValue -InputObject $solutionData -PropertyName 'Solutions')
    }
    if (& $hasStateProperty 'D365Apps') {
        $configuration['d365Apps'] = @(Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'D365Apps')
    }
    if (& $hasStateProperty 'DataEntries') {
        $configuration['data'] = @(Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataEntries')
    }
    if (& $hasStateProperty 'ClassicPowerPagesSites') {
        $configuration['classicPowerPagesSites'] = @(Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'ClassicPowerPagesSites')
    }
    if (& $hasStateProperty 'Modules') {
        $modules = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Modules'
        if ($null -ne $modules) {
            $configuration['modules'] = @(Get-OptionalObjectPropertyValue -InputObject $modules -PropertyName 'Modules')
        }
    }
    if (& $hasStateProperty 'SecurityAssignments') {
        $securityAssignments = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SecurityAssignments'
        if ($null -ne $securityAssignments) {
            if ($securityAssignments -isnot [System.Collections.IDictionary]) {
                $configuration['securityAssignments'] = $securityAssignments
            }
            else {
                # Guided setup normalizes missing securityAssignments fields into
                # empty defaults. Keep configured values and preserved extra properties
                # so the draft sees the same dependent-setting check as BUILD.
                $configuredAssignments = [ordered]@{}
                foreach ($key in @($securityAssignments.Keys)) {
                    $name = [string]$key
                    $value = $securityAssignments[$key]
                    if ($name -in @('securityRoles', 'columnSecurityProfiles', 'teamMemberships', 'excludeEnvironments')) {
                        if ($null -ne $value -and @($value).Count -gt 0) {
                            $configuredAssignments[$name] = $value
                        }
                        continue
                    }
                    if ($name -ieq 'maxParallel') {
                        $parallel = 0
                        if ($null -ne $value -and [int]::TryParse([string]$value, [ref]$parallel) -and $parallel -eq 1) {
                            continue
                        }
                        $configuredAssignments[$name] = $value
                        continue
                    }
                    $configuredAssignments[$name] = $value
                }
                $configuration['securityAssignments'] = $configuredAssignments
            }
        }
    }
    return $configuration
}

function Get-SetupDataverseRequirementWarning {
    <#
    .SYNOPSIS
        Returns the shared ALM-042 warning for the current Dataverse requirement draft.
    .DESCRIPTION
        Delegates to the shared diagnostics catalogue so guided setup and BUILD report
        the same warning, setting list and suppression behavior when requiresDataverse
        is false but Dataverse-dependent settings remain configured.
    .PARAMETER Configuration
        Draft configuration built by Get-SetupDataverseRequirementDiagnosticConfiguration.
    .PARAMETER Suppressions
        Current setup warning suppressions.
    .PARAMETER Defaults
        Shared runtime dependency defaults carrying dataverseDependentModules. Loads the
        defaults file when omitted.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @(),
        [Parameter()][AllowNull()][object]$Defaults = $null
    )

    $effectiveConfiguration = [ordered]@{}
    foreach ($key in $Configuration.Keys) {
        if ([string]$key -ieq 'warningSuppressions') { continue }
        $effectiveConfiguration[[string]$key] = $Configuration[$key]
    }
    if (@($Suppressions).Count -gt 0) {
        $effectiveConfiguration['warningSuppressions'] = @($Suppressions)
    }
    if ($null -eq $Defaults) {
        $Defaults = Get-SetupRuntimeDependencyDefaults
    }
    $dependentModules = @()
    if ($null -ne $Defaults -and $Defaults.PSObject.Properties['DataverseDependentModules']) {
        $dependentModules = @($Defaults.DataverseDependentModules)
    }
    $facts = @{
        ApplicationConfiguration = $effectiveConfiguration
        SharedDefaults           = @{ dataverseDependentModules = @($dependentModules) }
    }
    $findings = @(Get-AlmConfigurationDiagnostic -Configuration $effectiveConfiguration -RepositoryRoot '.' -Facts $facts |
            Where-Object { $_.Code -eq 'ALM-042' })
    if ($findings.Count -eq 0) { return '' }
    return (@($findings | ForEach-Object { "[$($_.Code)] $([string]$_.Message)" }) -join ' ')
}

function Invoke-SetupDataverseRequirementEditor {
    <#
    .SYNOPSIS
        Edits whether every configured Power Platform environment includes Dataverse.
    .DESCRIPTION
        Shows the Requires Dataverse setting as a two-column form with a separate action
        section. Opening the step without changing the value returns Changed false; the
        committed configuration is rewritten only when the step reports a change.
    .PARAMETER Configuration
        Current Dataverse requirement configuration.
    .PARAMETER HelpDocRelativePath
        Documentation page opened from prompt help and guidance links.
    .PARAMETER HelpRef
        Documentation version reference used for help links.
    .OUTPUTS
        PSCustomObject with Configuration, Changed and Issues properties.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $current = [pscustomobject]@{
        RequiresDataverse = [bool](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'RequiresDataverse')
    }
    $originalJson = ConvertTo-Json -InputObject $current -Depth 5 -Compress

    while ($true) {
        $issues = @(Test-SetupDataverseRequirementConfiguration -Configuration $current)
        Write-Section -Message 'Dataverse requirement' -GuidanceLines @(
            'Choose whether every configured Power Platform environment includes Dataverse.',
            'No allows Dataverse-independent features such as CMR apps, SharePoint PnP templates and configurable hooks. Dataverse-dependent features are rejected.',
            'CMR apps and CMR runtime versions are configured separately in Configure Copilot Managed Runtime apps.'
        ) -GuidanceDocRelativePath $HelpDocRelativePath -GuidanceRef $HelpRef
        foreach ($issue in $issues) {
            Write-Host $issue.Message -ForegroundColor Red
        }

        $requiresDisplay = Get-SetupDataverseRequirementDisplay -Configuration $current
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $items.Add("Requires Dataverse: $requiresDisplay")
        $actions.Add([pscustomobject]@{ Kind = 'RequiresDataverse' })
        $sections.Add([pscustomobject]@{
                Title      = 'Requirement'
                StartIndex = 0
                ItemCount  = 1
                Layout     = 'Form'
                Columns    = @('Setting', 'Value')
                Rows       = @(
                    [pscustomobject]@{ Cells = @('Requires Dataverse', $requiresDisplay) }
                )
            })

        $actionStartIndex = $items.Count
        $items.Add('Done')
        $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $actionStartIndex
                ItemCount  = 1
                IsAction   = $true
            })

        $selection = Select-FromMenu `
            -Title 'Dataverse requirement' `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PreserveExistingContent `
            -SkipPromptGuidance `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { break }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            throw 'A Dataverse requirement table action did not target a configured field.'
        }

        $action = $actions[$selection]
        switch ($action.Kind) {
            'RequiresDataverse' {
                $guidance = @('No keeps Dataverse-dependent features off and allows Dataverse-independent features such as CMR apps. Yes requires Dataverse in every configured environment.')
                if ($current.RequiresDataverse) {
                    $current.RequiresDataverse = Read-YesNo -Prompt 'Must every configured Power Platform environment include Dataverse?' -PromptGuidanceLines $guidance -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                }
                else {
                    $current.RequiresDataverse = Read-YesNo -Prompt 'Must every configured Power Platform environment include Dataverse?' -PromptGuidanceLines $guidance -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef -DefaultNo
                }
            }
            'Done' {
                $doneErrors = @(Test-SetupDataverseRequirementConfiguration -Configuration $current | Where-Object { $_.Severity -eq 'Error' })
                if ($doneErrors.Count -gt 0) {
                    Write-Host "Fix the Dataverse requirement error before continuing: $($doneErrors[0].Message)" -ForegroundColor Yellow
                    continue
                }
                return [pscustomobject]@{
                    Configuration = $current
                    Changed       = ([string]$originalJson -ne [string](ConvertTo-Json -InputObject $current -Depth 5 -Compress))
                    Issues        = @(Test-SetupDataverseRequirementConfiguration -Configuration $current)
                }
            }
        }
    }

    return [pscustomobject]@{
        Configuration = $current
        Changed       = ([string]$originalJson -ne [string](ConvertTo-Json -InputObject $current -Depth 5 -Compress))
        Issues        = @(Test-SetupDataverseRequirementConfiguration -Configuration $current)
    }
}
