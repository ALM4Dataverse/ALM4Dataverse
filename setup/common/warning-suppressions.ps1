function Get-SetupWarningSuppressionConfiguration {
    <#
    .SYNOPSIS
        Reads valid warning suppression entries from an imported alm-config.psd1 table.
    .DESCRIPTION
        Uses the shared suppression parser used by BUILD so setup and BUILD accept
        the same documented warning IDs, scopes and non-blank justifications.
        Invalid entries are ignored and reported by configuration validation.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    $suppressions = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in @(Get-AlmWarningSuppression -Configuration $Config)) {
        $suppressions.Add([ordered]@{
                id     = [string]$entry.Id
                scope  = [string]$entry.Scope
                reason = [string]$entry.Reason
            })
    }
    return @($suppressions.ToArray())
}

function Get-SetupWarningSuppressionSummary {
    # One-line menu summary for the configured warning suppressions.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @())

    $count = @($Suppressions | Where-Object { $null -ne $_ }).Count
    if ($count -eq 0) { return 'No suppressed warnings' }
    return "$count suppressed warning$(if ($count -eq 1) { '' } else { 's' })"
}

function Invoke-SetupWarningSuppressionEditor {
    <#
    .SYNOPSIS
        Edits configuration warning suppressions with justifications.
    .DESCRIPTION
        Works in console and browser setup through the shared menu and prompt
        helpers. Add and edit actions require a non-empty justification. Global
        scope suppresses one warning everywhere; solutions/<name> limits it to one
        solution. Returns Changed and the updated suppression list. Each add, edit,
        remove or validation result returns to the wizard without loops so an
        automated caller cannot get stuck on a repeated menu answer.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$InitialSuppressions = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )

    $current = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in @($InitialSuppressions)) {
        if ($null -eq $entry) { continue }
        $current.Add([ordered]@{
                id     = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'id')
                scope  = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'scope')
                reason = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'reason')
            })
    }
    $changed = $false
    $rules = @(Get-AlmConfigurationDiagnosticRuleDefinition)

    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt $current.Count; $index++) {
            $entry = $current[$index]
            $items.Add("Suppression: $($entry.id) | $($entry.scope) | $($entry.reason)")
            $actions.Add([pscustomobject]@{ Kind = 'Existing'; Index = $index })
        }
        $items.Add('Add a warning suppression')
        $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Done')
        $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $selection = Select-FromMenu `
            -Title 'Configuration warning suppressions' `
            -Items $items.ToArray() `
            -PromptGuidanceLines @(
                'Suppressions hide matching warnings in setup and BUILD while keeping the justification in alm-config.psd1.'
                'Use global scope for one warning everywhere or solutions/<name> to limit it to one solution.'
                "Warning IDs and details are documented at docs/config/configuration-warnings.md."
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return [pscustomobject]@{ Changed = $changed; Suppressions = @($current.ToArray()) } }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'Done' {
                return [pscustomobject]@{ Changed = $changed; Suppressions = @($current.ToArray()) }
            }
            'Existing' {
                $entry = $current[$action.Index]
                $subItems = @('Edit justification', 'Remove suppression', 'Back')
                $subSelection = Select-FromMenu `
                    -Title "Suppression $($entry.id) ($($entry.scope))" `
                    -Items $subItems `
                    -PromptGuidanceLines @("Current justification: $($entry.reason)") `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $subSelection -or $subSelection -eq 2) { continue }
                if ($subSelection -eq 1) {
                    $current.RemoveAt($action.Index)
                    $changed = $true
                    return [pscustomobject]@{ Changed = $changed; Suppressions = @($current.ToArray()) }
                }
                $reason = Read-TextWithDefault `
                    -Prompt 'Justification for suppressing this warning' `
                    -DefaultValue $entry.reason `
                    -PromptGuidanceLines @('Explain why this warning is acceptable or tracked elsewhere. The justification is stored with the suppression.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace([string]$reason)) {
                    Write-Host 'A justification is required; the existing suppression was kept.' -ForegroundColor Yellow
                    return [pscustomobject]@{ Changed = $changed; Suppressions = @($current.ToArray()) }
                }
                $entry.reason = ([string]$reason).Trim()
                $changed = $true
                return [pscustomobject]@{ Changed = $changed; Suppressions = @($current.ToArray()) }
            }
            'Add' {
                $idItems = [System.Collections.Generic.List[string]]::new()
                $idValues = [System.Collections.Generic.List[string]]::new()
                foreach ($rule in $rules) {
                    $idItems.Add("$($rule.Code) - $($rule.Title)")
                    $idValues.Add([string]$rule.Code)
                }
                $idItems.Add('All configuration warnings (*)')
                $idValues.Add('*')
                $idSelection = Select-FromMenu `
                    -Title 'Warning to suppress' `
                    -Items $idItems.ToArray() `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $idSelection) { continue }
                $id = [string]$idValues[$idSelection]
                $scope = Read-TextWithDefault `
                    -Prompt 'Suppression scope' `
                    -DefaultValue 'global' `
                    -PromptGuidanceLines @('Enter global, or solutions/<name> to limit the suppression to one solution.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                $scope = ([string]$scope).Trim()
                if ([string]::IsNullOrWhiteSpace($scope) -or $scope -ieq 'global' -or $scope -eq '*') { $scope = 'global' }
                elseif ($scope -match '^(?i:solutions/)([^/\\]+)$') {
                    $solutionName = [string]$Matches[1]
                    if ($solutionName -eq $solutionName.Trim() -and -not [string]::IsNullOrWhiteSpace($solutionName)) { $scope = "solutions/$solutionName" } else { $scope = '' }
                }
                else { $scope = '' }
                if ([string]::IsNullOrWhiteSpace($scope)) {
                    Write-Host 'Scope must be global or solutions/<name>.' -ForegroundColor Yellow
                    return [pscustomobject]@{ Changed = $changed; Suppressions = @($current.ToArray()) }
                }
                if (@($current | Where-Object { [string]$_.id -ieq $id -and [string]$_.scope -ieq $scope }).Count -gt 0) {
                    Write-Host "Warning '$id' is already suppressed for scope '$scope'." -ForegroundColor Yellow
                    return [pscustomobject]@{ Changed = $changed; Suppressions = @($current.ToArray()) }
                }
                $reason = Read-TextWithDefault `
                    -Prompt 'Justification for suppressing this warning' `
                    -DefaultValue '' `
                    -PromptGuidanceLines @('A non-empty justification is required and is stored with the suppression.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace([string]$reason)) {
                    Write-Host 'A justification is required; the suppression was not added.' -ForegroundColor Yellow
                    return [pscustomobject]@{ Changed = $changed; Suppressions = @($current.ToArray()) }
                }
                $current.Add([ordered]@{ id = $id; scope = $scope; reason = ([string]$reason).Trim() })
                $changed = $true
                return [pscustomobject]@{ Changed = $changed; Suppressions = @($current.ToArray()) }
            }
        }
    }
}

function Get-SetupWarningSuppressionWizardStep {
    <#
    .SYNOPSIS
        Builds the Advanced sub-step that edits warning suppressions.
    .DESCRIPTION
        The step reads and writes wizardState.ConfigurationSettings at invocation
        time because the environment settings editor can replace that dictionary
        later in the same run. The existing provider writers persist the root value
        without extra parameters.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'WizardState', Justification = 'Captured by the returned Summary and Action closures.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'HelpRef', Justification = 'Captured by the returned Action closure.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter(Mandatory)][string]$HelpRef,
        [Parameter()][string]$Name = 'Warning suppressions'
    )

    $summaryCommand = Get-SetupCommandBinding -Name Get-SetupWarningSuppressionSummary
    $editorCommand = Get-SetupCommandBinding -Name Invoke-SetupWarningSuppressionEditor
    return [pscustomobject]@{
        Name       = $Name
        IsComplete = $true
        IsOptional = $true
        Summary    = {
            & $summaryCommand -Suppressions @($WizardState.ConfigurationSettings['warningSuppressions'])
        }.GetNewClosure()
        Action     = {
            $result = & $editorCommand `
                -InitialSuppressions @($WizardState.ConfigurationSettings['warningSuppressions']) `
                -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
                -HelpRef $HelpRef
            if ($null -eq $result) { return }
            $WizardState.ConfigurationSettings['warningSuppressions'] = @($result.Suppressions)
        }.GetNewClosure()
    }
}

function Set-AlmConfigWarningSuppressionsInFile {
    <#
    .SYNOPSIS
        Writes or removes the warningSuppressions root setting in alm-config.psd1.
    .DESCRIPTION
        Delegates to the setup settings writer so comments and unrelated keys stay
        intact. An empty list removes the root setting. Returns whether the file changed.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @(),
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update warning suppressions')) { return $false }
    $entries = @(
        foreach ($entry in @($Suppressions)) {
            if ($null -eq $entry) { continue }
            @{
                id     = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'id')
                scope  = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'scope')
                reason = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'reason')
            }
        }
    )
    if ($entries.Count -eq 0) {
        return Set-AlmConfigSetupSettingsInFile -ConfigPath $ConfigPath -Settings @{} -RemoveSetting @('warningSuppressions') -CreateIfMissing:$CreateIfMissing -TemplatePath $TemplatePath
    }
    return Set-AlmConfigSetupSettingsInFile -ConfigPath $ConfigPath -Settings @{ warningSuppressions = $entries } -CreateIfMissing:$CreateIfMissing -TemplatePath $TemplatePath
}
