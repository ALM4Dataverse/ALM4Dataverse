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

function Get-SetupWarningErrorConfiguration {
    <#
    .SYNOPSIS
        Reads valid warning IDs promoted to errors from an imported alm-config.psd1 table.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    return [string[]]@(Get-AlmWarningError -Configuration $Config)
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

function Get-SetupWarningSettingsSummary {
    # One-line menu summary covering suppressions and rules promoted to errors.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$Errors = @()
    )

    $suppressedCount = @($Suppressions | Where-Object { $null -ne $_ }).Count
    $errorCount = @($Errors | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count
    if ($errorCount -eq 0) { return Get-SetupWarningSuppressionSummary -Suppressions $Suppressions }
    $errorText = "$errorCount warning$(if ($errorCount -eq 1) { '' } else { 's' }) treated as error$(if ($errorCount -eq 1) { '' } else { 's' })"
    if ($suppressedCount -eq 0) { return $errorText }
    return "$(Get-SetupWarningSuppressionSummary -Suppressions $Suppressions); $errorText"
}

function Invoke-SetupWarningSuppressionEditor {
    <#
    .SYNOPSIS
        Edits warning suppressions and error-level warning rules with justifications.
    .DESCRIPTION
        Works in console and browser setup through the shared menu, table, form and
        prompt helpers. The main menu shows suppressions and error-level warning rules
        as tables with row Remove actions. Selecting a row opens a two-column form
        editor with an action section; suppressions can edit scope or justification.
        Add and edit suppression actions require a non-empty justification. Global scope
        suppresses one warning everywhere; solutions/<name> limits it to one solution.
        Warning IDs can also be promoted to full errors through warningErrors. Returns
        Changed, the updated suppression list and the updated error ID list. Each action
        returns to the wizard without loops so an automated caller cannot get stuck on a
        repeated menu answer.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$InitialSuppressions = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$InitialErrors = @(),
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
    $currentErrors = [System.Collections.Generic.List[string]]::new()
    foreach ($errorId in @(Get-AlmWarningError -Configuration @{ warningErrors = @($InitialErrors) })) {
        $currentErrors.Add([string]$errorId)
    }
    $changed = $false
    $rules = @(Get-AlmConfigurationDiagnosticRuleDefinition)
    $ruleTitles = @{}
    foreach ($rule in $rules) { $ruleTitles[[string]$rule.Code] = [string]$rule.Title }
    $snapshot = {
        return [pscustomobject]@{
            Changed      = $changed
            Suppressions = @($current.ToArray())
            Errors       = @($currentErrors.ToArray())
        }
    }

    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()

        $suppressionStart = $items.Count
        $suppressionRows = [System.Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt $current.Count; $index++) {
            $entry = $current[$index]
            $items.Add("Suppression $($entry.id) ($($entry.scope)): $($entry.reason)")
            $actions.Add([pscustomobject]@{ Kind = 'Suppression'; Index = $index })
            $suppressionRows.Add([pscustomobject]@{
                    Cells   = @([string]$entry.id, [string]$entry.scope, [string]$entry.reason)
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($suppressionRows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title      = 'Suppressions'
                    StartIndex = $suppressionStart
                    ItemCount  = $suppressionRows.Count
                    Columns    = @('Warning ID', 'Scope', 'Justification')
                    Rows       = $suppressionRows.ToArray()
                })
        }

        $errorStart = $items.Count
        $errorRows = [System.Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt $currentErrors.Count; $index++) {
            $errorId = $currentErrors[$index]
            $errorTitle = if ($ruleTitles.ContainsKey($errorId)) { [string]$ruleTitles[$errorId] } else { '' }
            $errorLabel = if ([string]::IsNullOrWhiteSpace($errorTitle)) { $errorId } else { "$errorId ($errorTitle)" }
            $items.Add("Error-level warning $errorLabel")
            $actions.Add([pscustomobject]@{ Kind = 'Error'; Index = $index })
            $errorRows.Add([pscustomobject]@{
                    Cells   = @([string]$errorId, [string]$errorTitle)
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($errorRows.Count -gt 0) {
            $sections.Add([pscustomobject]@{
                    Title      = 'Error-level warnings'
                    StartIndex = $errorStart
                    ItemCount  = $errorRows.Count
                    Columns    = @('Warning ID', 'Rule')
                    Rows       = $errorRows.ToArray()
                })
        }

        $actionStart = $items.Count
        $items.Add('Add a warning suppression')
        $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Add an error-level warning')
        $actions.Add([pscustomobject]@{ Kind = 'AddError' })
        $items.Add('Done')
        $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{
                Title      = 'Actions'
                StartIndex = $actionStart
                ItemCount  = $items.Count - $actionStart
                IsAction   = $true
            })

        $selection = Select-FromMenu `
            -Title 'Configuration warning suppressions' `
            -Items $items.ToArray() `
            -MenuSections $sections.ToArray() `
            -PromptGuidanceLines @(
                'Suppressions hide matching warnings in setup and BUILD while keeping the justification in alm-config.psd1.'
                'Use global scope for one warning everywhere or solutions/<name> to limit it to one solution.'
                'Select a row to edit it, or use Remove to delete it. Error-level warning rules make matching findings fail BUILD as errors.'
                'Warning IDs and details are documented in the configuration warnings guide.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return (& $snapshot) }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $targetAction = $actions[$rowAction.Index]
            if ($targetAction.Kind -eq 'Suppression') {
                $entry = $current[$targetAction.Index]
                if ($rowAction.Action -eq 'Remove' -and (Read-YesNo -Prompt "Remove the suppression for '$($entry.id)' ($($entry.scope))?" -DefaultNo)) {
                    $current.RemoveAt($targetAction.Index)
                    $changed = $true
                    return (& $snapshot)
                }
            }
            elseif ($targetAction.Kind -eq 'Error') {
                $errorId = $currentErrors[$targetAction.Index]
                if ($rowAction.Action -eq 'Remove' -and (Read-YesNo -Prompt "Stop treating '$errorId' as an error?" -DefaultNo)) {
                    $currentErrors.RemoveAt($targetAction.Index)
                    $changed = $true
                    return (& $snapshot)
                }
            }
            continue
        }

        $action = $actions[$selection]
        switch ($action.Kind) {
            'Done' {
                return (& $snapshot)
            }
            'Error' {
                $errorId = $currentErrors[$action.Index]
                $errorTitle = if ($ruleTitles.ContainsKey($errorId)) { [string]$ruleTitles[$errorId] } else { '' }
                $errorGuidance = if ([string]::IsNullOrWhiteSpace($errorTitle)) { "$errorId currently fails BUILD as an error." } else { "$errorId ($errorTitle) currently fails BUILD as an error." }
                while ($true) {
                    $detailItems = @(
                        "Warning ID: $errorId"
                        'Stop treating as an error'
                        'Done'
                    )
                    $detailSelection = Select-FromMenu `
                        -Title "Error-level warning $errorId" `
                        -Items $detailItems `
                        -MenuSections @(
                            [pscustomobject]@{
                                Title      = 'Error-level warning'
                                StartIndex = 0
                                ItemCount  = 1
                                Layout     = 'Form'
                                Columns    = @('Setting', 'Value')
                                Rows       = @(
                                    [pscustomobject]@{ Cells = @('Warning ID', $errorId) }
                                )
                            }
                            [pscustomobject]@{ Title = 'Actions'; StartIndex = 1; ItemCount = 2; IsAction = $true }
                        ) `
                        -PromptGuidanceLines @($errorGuidance) `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $detailSelection -or $detailSelection -eq 2) { break }
                    if ($detailSelection -eq 0) {
                        $idItems = [System.Collections.Generic.List[string]]::new()
                        $idValues = [System.Collections.Generic.List[string]]::new()
                        $idRows = [System.Collections.Generic.List[object]]::new()
                        foreach ($rule in $rules) {
                            $idItems.Add("$($rule.Code) - $($rule.Title)")
                            $idValues.Add([string]$rule.Code)
                            $idRows.Add([pscustomobject]@{ Cells = @([string]$rule.Code, [string]$rule.Title) })
                        }
                        $idSelection = Select-FromMenu `
                            -Title 'Warning to treat as an error' `
                            -Items $idItems.ToArray() `
                            -MenuSections @(
                                [pscustomobject]@{
                                    Title      = 'Configuration warnings'
                                    StartIndex = 0
                                    ItemCount  = $idRows.Count
                                    Columns    = @('Warning ID', 'Summary')
                                    Rows       = $idRows.ToArray()
                                }
                            ) `
                            -PromptGuidanceLines @('Choose the documented warning ID to promote to an error.') `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ($null -eq $idSelection) { continue }
                        $newId = [string]$idValues[$idSelection]
                        $duplicate = $false
                        for ($index = 0; $index -lt $currentErrors.Count; $index++) {
                            if ($index -ne $action.Index -and [string]$currentErrors[$index] -ieq $newId) {
                                $duplicate = $true
                                break
                            }
                        }
                        if ($duplicate) {
                            Write-Host "Warning '$newId' is already treated as an error." -ForegroundColor Yellow
                            return (& $snapshot)
                        }
                        if ([string]$currentErrors[$action.Index] -cne $newId) {
                            $currentErrors[$action.Index] = $newId
                            $changed = $true
                        }
                        return (& $snapshot)
                    }
                    if ($detailSelection -eq 1) {
                        if (Read-YesNo -Prompt "Stop treating '$errorId' as an error?" -DefaultNo) {
                            $currentErrors.RemoveAt($action.Index)
                            $changed = $true
                            return (& $snapshot)
                        }
                    }
                }
            }
            'Suppression' {
                $entry = $current[$action.Index]
                while ($true) {
                    $detailItems = @(
                        "Warning ID: $($entry.id)"
                        "Scope: $($entry.scope)"
                        "Justification: $($entry.reason)"
                        'Remove suppression'
                        'Done'
                    )
                    $detailSelection = Select-FromMenu `
                        -Title "Suppression $($entry.id) ($($entry.scope))" `
                        -Items $detailItems `
                        -MenuSections @(
                            [pscustomobject]@{
                                Title      = 'Suppression'
                                StartIndex = 0
                                ItemCount  = 3
                                Layout     = 'Form'
                                Columns    = @('Setting', 'Value')
                                Rows       = @(
                                    [pscustomobject]@{ Cells = @('Warning ID', $entry.id) }
                                    [pscustomobject]@{ Cells = @('Scope', $entry.scope) }
                                    [pscustomobject]@{ Cells = @('Justification', $entry.reason) }
                                )
                            }
                            [pscustomobject]@{ Title = 'Actions'; StartIndex = 3; ItemCount = 2; IsAction = $true }
                        ) `
                        -PromptGuidanceLines @('Select a field to edit it, or remove the suppression. Removing it makes matching warnings visible again.') `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -eq $detailSelection -or $detailSelection -eq 4) { break }
                    if ($detailSelection -eq 0) {
                        $idItems = [System.Collections.Generic.List[string]]::new()
                        $idValues = [System.Collections.Generic.List[string]]::new()
                        $idRows = [System.Collections.Generic.List[object]]::new()
                        foreach ($rule in $rules) {
                            $idItems.Add("$($rule.Code) - $($rule.Title)")
                            $idValues.Add([string]$rule.Code)
                            $idRows.Add([pscustomobject]@{ Cells = @([string]$rule.Code, [string]$rule.Title) })
                        }
                        $idItems.Add('All configuration warnings (*)')
                        $idValues.Add('*')
                        $idRows.Add([pscustomobject]@{ Cells = @('*', 'All configuration warnings') })
                        $idSelection = Select-FromMenu `
                            -Title 'Warning to suppress' `
                            -Items $idItems.ToArray() `
                            -MenuSections @(
                                [pscustomobject]@{
                                    Title      = 'Configuration warnings'
                                    StartIndex = 0
                                    ItemCount  = $idRows.Count
                                    Columns    = @('Warning ID', 'Summary')
                                    Rows       = $idRows.ToArray()
                                }
                            ) `
                            -PromptGuidanceLines @('Choose the documented warning ID to suppress.') `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ($null -eq $idSelection) { continue }
                        $newId = [string]$idValues[$idSelection]
                        $duplicate = $false
                        for ($index = 0; $index -lt $current.Count; $index++) {
                            if ($index -ne $action.Index -and [string]$current[$index].id -ieq $newId -and [string]$current[$index].scope -ieq $entry.scope) {
                                $duplicate = $true
                                break
                            }
                        }
                        if ($duplicate) {
                            Write-Host "Warning '$newId' is already suppressed for scope '$($entry.scope)'." -ForegroundColor Yellow
                            return (& $snapshot)
                        }
                        if ([string]$entry.id -cne $newId) {
                            $entry.id = $newId
                            $changed = $true
                        }
                        return (& $snapshot)
                    }
                    if ($detailSelection -eq 1) {
                        $scope = Read-TextWithDefault `
                            -Prompt 'Suppression scope' `
                            -DefaultValue $entry.scope `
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
                            return (& $snapshot)
                        }
                        $duplicate = $false
                        for ($index = 0; $index -lt $current.Count; $index++) {
                            if ($index -ne $action.Index -and [string]$current[$index].id -ieq $entry.id -and [string]$current[$index].scope -ieq $scope) {
                                $duplicate = $true
                                break
                            }
                        }
                        if ($duplicate) {
                            Write-Host "Warning '$($entry.id)' is already suppressed for scope '$scope'." -ForegroundColor Yellow
                            return (& $snapshot)
                        }
                        if ($entry.scope -cne $scope) {
                            $entry.scope = $scope
                            $changed = $true
                        }
                        return (& $snapshot)
                    }
                    if ($detailSelection -eq 2) {
                        $reason = Read-TextWithDefault `
                            -Prompt 'Justification for suppressing this warning' `
                            -DefaultValue $entry.reason `
                            -PromptGuidanceLines @('Explain why this warning is acceptable or tracked elsewhere. The justification is stored with the suppression.') `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                        if ([string]::IsNullOrWhiteSpace([string]$reason)) {
                            Write-Host 'A justification is required; the existing suppression was kept.' -ForegroundColor Yellow
                            return (& $snapshot)
                        }
                        $entry.reason = ([string]$reason).Trim()
                        $changed = $true
                        return (& $snapshot)
                    }
                    if ($detailSelection -eq 3) {
                        if (Read-YesNo -Prompt "Remove the suppression for '$($entry.id)' ($($entry.scope))?" -DefaultNo) {
                            $current.RemoveAt($action.Index)
                            $changed = $true
                            return (& $snapshot)
                        }
                    }
                }
            }
            'Add' {
                $idItems = [System.Collections.Generic.List[string]]::new()
                $idValues = [System.Collections.Generic.List[string]]::new()
                $idRows = [System.Collections.Generic.List[object]]::new()
                foreach ($rule in $rules) {
                    $idItems.Add("$($rule.Code) - $($rule.Title)")
                    $idValues.Add([string]$rule.Code)
                    $idRows.Add([pscustomobject]@{ Cells = @([string]$rule.Code, [string]$rule.Title) })
                }
                $idItems.Add('All configuration warnings (*)')
                $idValues.Add('*')
                $idRows.Add([pscustomobject]@{ Cells = @('*', 'All configuration warnings') })
                $idSelection = Select-FromMenu `
                    -Title 'Warning to suppress' `
                    -Items $idItems.ToArray() `
                    -MenuSections @(
                        [pscustomobject]@{
                            Title      = 'Configuration warnings'
                            StartIndex = 0
                            ItemCount  = $idRows.Count
                            Columns    = @('Warning ID', 'Summary')
                            Rows       = $idRows.ToArray()
                        }
                    ) `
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
                    return (& $snapshot)
                }
                if (@($current | Where-Object { [string]$_.id -ieq $id -and [string]$_.scope -ieq $scope }).Count -gt 0) {
                    Write-Host "Warning '$id' is already suppressed for scope '$scope'." -ForegroundColor Yellow
                    return (& $snapshot)
                }
                $reason = Read-TextWithDefault `
                    -Prompt 'Justification for suppressing this warning' `
                    -DefaultValue '' `
                    -PromptGuidanceLines @('A non-empty justification is required and is stored with the suppression.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace([string]$reason)) {
                    Write-Host 'A justification is required; the suppression was not added.' -ForegroundColor Yellow
                    return (& $snapshot)
                }
                $current.Add([ordered]@{ id = $id; scope = $scope; reason = ([string]$reason).Trim() })
                $changed = $true
                return (& $snapshot)
            }
            'AddError' {
                $idItems = [System.Collections.Generic.List[string]]::new()
                $idValues = [System.Collections.Generic.List[string]]::new()
                $idRows = [System.Collections.Generic.List[object]]::new()
                foreach ($rule in $rules) {
                    $idItems.Add("$($rule.Code) - $($rule.Title)")
                    $idValues.Add([string]$rule.Code)
                    $idRows.Add([pscustomobject]@{ Cells = @([string]$rule.Code, [string]$rule.Title) })
                }
                $idSelection = Select-FromMenu `
                    -Title 'Warning to treat as an error' `
                    -Items $idItems.ToArray() `
                    -MenuSections @(
                        [pscustomobject]@{
                            Title      = 'Configuration warnings'
                            StartIndex = 0
                            ItemCount  = $idRows.Count
                            Columns    = @('Warning ID', 'Summary')
                            Rows       = $idRows.ToArray()
                        }
                    ) `
                    -PromptGuidanceLines @('Matching findings fail BUILD as errors until this rule is removed from warningErrors.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $idSelection) { continue }
                $id = [string]$idValues[$idSelection]
                if ($currentErrors.Contains($id)) {
                    Write-Host "Warning '$id' is already treated as an error." -ForegroundColor Yellow
                    return (& $snapshot)
                }
                $currentErrors.Add($id)
                $changed = $true
                return (& $snapshot)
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

    $summaryCommand = Get-SetupCommandBinding -Name Get-SetupWarningSettingsSummary
    $editorCommand = Get-SetupCommandBinding -Name Invoke-SetupWarningSuppressionEditor
    return [pscustomobject]@{
        Name       = $Name
        IsComplete = $true
        IsOptional = $true
        Summary    = {
            & $summaryCommand `
                -Suppressions @($WizardState.ConfigurationSettings['warningSuppressions']) `
                -Errors @($WizardState.ConfigurationSettings['warningErrors'])
        }.GetNewClosure()
        Action     = {
            $result = & $editorCommand `
                -InitialSuppressions @($WizardState.ConfigurationSettings['warningSuppressions']) `
                -InitialErrors @($WizardState.ConfigurationSettings['warningErrors']) `
                -HelpDocRelativePath 'docs/config/configuration-warnings.md' `
                -HelpRef $HelpRef
            if ($null -eq $result) { return }
            $WizardState.ConfigurationSettings['warningSuppressions'] = @($result.Suppressions)
            $WizardState.ConfigurationSettings['warningErrors'] = @($result.Errors)
        }.GetNewClosure()
    }
}

function ConvertTo-SetupWarningSuppressionScope {
    <#
    .SYNOPSIS
        Normalizes a warning suppression scope entered by the user.
    .DESCRIPTION
        Accepts global, *, or solutions/<solution name>. Returns an empty string for
        anything else so callers can reject the value without writing a partial entry.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Scope)

    $text = if ($null -eq $Scope) { '' } else { $Scope.Trim() }
    if ([string]::IsNullOrWhiteSpace($text) -or $text -ieq 'global' -or $text -eq '*') {
        return 'global'
    }
    if ($text -match '^(?i:solutions/)([^/\\]+)$') {
        $solutionName = [string]$Matches[1]
        if ($solutionName -eq $solutionName.Trim() -and -not [string]::IsNullOrWhiteSpace($solutionName)) {
            return "solutions/$solutionName"
        }
    }
    return ''
}

function Add-SetupWarningSuppression {
    <#
    .SYNOPSIS
        Adds a justified warning suppression to the in-memory setup settings.
    .DESCRIPTION
        Preserves existing suppression entries, updates a matching warning ID and
        scope, and removes the same warning ID from warningErrors because error
        escalation takes precedence over suppression. Returns whether the settings
        changed. Invalid scope or blank justification throws without changing state.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$ConfigurationSettings,
        [Parameter(Mandatory)][string]$RuleId,
        [Parameter(Mandatory)][string]$Scope,
        [Parameter(Mandatory)][string]$Reason
    )

    $rule = $RuleId.Trim()
    if ([string]::IsNullOrWhiteSpace($rule)) { throw 'A warning ID is required to suppress a warning.' }
    $normalizedScope = ConvertTo-SetupWarningSuppressionScope -Scope $Scope
    if ([string]::IsNullOrWhiteSpace($normalizedScope)) { throw 'Scope must be global or solutions/<name>.' }
    $normalizedReason = if ($null -eq $Reason) { '' } else { $Reason.Trim() }
    if ([string]::IsNullOrWhiteSpace($normalizedReason)) { throw 'A justification is required to suppress a warning.' }

    $changed = $false
    $entries = [System.Collections.Generic.List[object]]::new()
    $found = $false
    $existingSuppressions = if ($ConfigurationSettings.Contains('warningSuppressions')) { @($ConfigurationSettings['warningSuppressions']) } else { @() }
    foreach ($entry in $existingSuppressions) {
        if ($null -eq $entry) { continue }
        $entryId = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'id')
        $entryScope = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'scope')
        $entryReason = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'reason')
        if ($entryId -ieq $rule -and $entryScope -ieq $normalizedScope) {
            if ($found) { $changed = $true; continue }
            $found = $true
            if ($entryReason -cne $normalizedReason) {
                $entryReason = $normalizedReason
                $changed = $true
            }
        }
        $entries.Add([ordered]@{ id = $entryId; scope = $entryScope; reason = $entryReason })
    }
    if (-not $found) {
        $entries.Add([ordered]@{ id = $rule; scope = $normalizedScope; reason = $normalizedReason })
        $changed = $true
    }
    if ($changed) {
        $ConfigurationSettings['warningSuppressions'] = @($entries.ToArray())
    }

    $existingErrors = if ($ConfigurationSettings.Contains('warningErrors')) { @($ConfigurationSettings['warningErrors']) } else { @() }
    $remainingErrors = @($existingErrors | Where-Object { $null -ne $_ -and -not [string]::IsNullOrWhiteSpace([string]$_) -and [string]$_ -ine $rule })
    if ($remainingErrors.Count -ne @($existingErrors | Where-Object { $null -ne $_ }).Count) {
        if ($remainingErrors.Count -gt 0) {
            $ConfigurationSettings['warningErrors'] = @($remainingErrors)
        }
        else {
            [void]$ConfigurationSettings.Remove('warningErrors')
        }
        $changed = $true
    }
    return $changed
}

function Test-SetupWarningSuppressionAvailable {
    <#
    .SYNOPSIS
        Returns whether warning suppression actions are available for a version gate.
    .DESCRIPTION
        Setup version gates are always returned as objects, with an empty Reason when
        the capability is supported and a non-empty reason when it is not. Null gates
        also mean no capability restriction is active.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][AllowNull()][object]$Gate)

    if ($null -eq $Gate) { return $true }
    return [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $Gate -PropertyName 'Reason'))
}

function Merge-SetupWarningConfiguration {
    <#
    .SYNOPSIS
        Applies pending warning settings over configuration read from disk.
    .DESCRIPTION
        Guided setup keeps warningSuppressions and warningErrors edits in the wizard
        settings until Preview or Apply writes alm-config.psd1. The dashboard reads the
        file again for each refresh, so this overlay replaces or removes both keys to
        keep the warning review and dashboard bar aligned with pending edits, including
        when suppressing removes the last warningErrors entry.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ConfigurationSettings
    )

    if ($ConfigurationSettings.Contains('warningSuppressions')) {
        $warningSuppressions = @($ConfigurationSettings['warningSuppressions'] | Where-Object { $null -ne $_ })
        if ($warningSuppressions.Count -gt 0) {
            $Configuration['warningSuppressions'] = $warningSuppressions
        }
        elseif ($Configuration.Contains('warningSuppressions')) {
            [void]$Configuration.Remove('warningSuppressions')
        }
    }
    elseif ($Configuration.Contains('warningSuppressions')) {
        [void]$Configuration.Remove('warningSuppressions')
    }

    if ($ConfigurationSettings.Contains('warningErrors')) {
        $warningErrors = @($ConfigurationSettings['warningErrors'] | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        if ($warningErrors.Count -gt 0) {
            $Configuration['warningErrors'] = $warningErrors
        }
        elseif ($Configuration.Contains('warningErrors')) {
            [void]$Configuration.Remove('warningErrors')
        }
    }
    elseif ($Configuration.Contains('warningErrors')) {
        [void]$Configuration.Remove('warningErrors')
    }

    return $Configuration
}

function Get-SetupConfigurationWarningSetupStep {
    <#
    .SYNOPSIS
        Maps a configuration warning rule to the guided setup step that edits it.
    .DESCRIPTION
        Dashboard warning rows use the same step names as the console and browser
        setup maps so selecting a finding opens the place where its configuration is
        edited. Unrecognized rules fall back to the Advanced step, which owns the
        remaining runtime, security, environment source and static analysis settings.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Code)

    switch -Regex ($Code.Trim()) {
        '^ALM-001$|^ALM-040$|^ALM-041$' { return 'Configure plug-ins, Code Apps and web resources' }
        '^ALM-044$' { return 'Configure Dataverse requirement' }
        '^ALM-00[4-9]$|^ALM-01[0-6]$' { return 'Configure solutions' }
        '^ALM-017$|^ALM-018$|^ALM-019$' { return 'Configure Copilot Managed Runtime apps' }
        '^ALM-02[0-6]$' { return 'Configure UI tests' }
        '^ALM-03[2-8]$' { return 'Choose branches and environments' }
        default { return 'Advanced' }
    }
}

function Get-SetupConfigurationWarningIssue {
    <#
    .SYNOPSIS
        Returns active configuration warning and error findings for a setup target.
    .DESCRIPTION
        Evaluates the shared diagnostics catalogue with repository facts so the
        project dashboard shows the same IDs, messages, suppressions and warningErrors
        severity as BUILD and setup. The dashboard treats an unavailable fact snapshot
        as no actionable findings instead of failing the branch board.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns every configuration warning or error finding as one collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter()][string]$RepositoryRoot = '.'
    )

    if ($null -eq $Configuration) { return @() }
    try {
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $Configuration -RepositoryRoot $RepositoryRoot
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $Configuration -RepositoryRoot $RepositoryRoot -Facts $facts)
    }
    catch {
        Write-Verbose "Could not evaluate configuration warning findings for the dashboard: $($_.Exception.Message)"
        return @()
    }

    $issues = [System.Collections.Generic.List[object]]::new()
    foreach ($finding in $findings) {
        $isError = [string](Get-OptionalObjectPropertyValue -InputObject $finding -PropertyName 'Severity') -eq 'Error'
        $severity = if ($isError) { 'error' } else { 'warning' }
        $severityLabel = if ($isError) { 'Error' } else { 'Warning' }
        $code = [string](Get-OptionalObjectPropertyValue -InputObject $finding -PropertyName 'Code')
        $message = ([string](Get-OptionalObjectPropertyValue -InputObject $finding -PropertyName 'Message') -replace '\s+', ' ').Trim()
        if ([string]::IsNullOrWhiteSpace($message)) { continue }
        $issues.Add([pscustomobject]@{
                Severity         = $severity
                SeverityLabel    = $severityLabel
                RuleId           = $code
                Title            = [string](Get-OptionalObjectPropertyValue -InputObject $finding -PropertyName 'Title')
                Message          = $message
                SetupStep        = Get-SetupConfigurationWarningSetupStep -Code $code
                SolutionName     = ([string](Get-OptionalObjectPropertyValue -InputObject $finding -PropertyName 'SolutionName')).Trim()
                DocumentationUrl = [string](Get-OptionalObjectPropertyValue -InputObject $finding -PropertyName 'DocumentationUrl')
            })
    }
    return @($issues.ToArray())
}

function Get-SetupConfigurationWarningSummary {
    <#
    .SYNOPSIS
        Formats the error and warning counts shown by the dashboard warning bar.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyCollection()][object[]]$Issues = @())

    $errors = @($Issues | Where-Object { $null -ne $_ -and [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Severity') -ieq 'error' }).Count
    $warnings = @($Issues | Where-Object { $null -ne $_ } | Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Severity') -ine 'error' }).Count
    $parts = [System.Collections.Generic.List[string]]::new()
    if ($errors -gt 0) {
        $parts.Add("$errors error$(if ($errors -eq 1) { '' } else { 's' })")
    }
    if ($warnings -gt 0) {
        $parts.Add("$warnings warning$(if ($warnings -eq 1) { '' } else { 's' })")
    }
    return ($parts -join ' and ')
}

function Invoke-SetupConfigurationWarningReview {
    <#
    .SYNOPSIS
        Lists active configuration warnings and errors with actions that open their setup steps.
    .DESCRIPTION
        Uses the shared table menu in browser and console setup. Each row shows the
        severity, warning ID, finding and responsible setup step. Selecting a row calls
        OpenStep with that step name; the caller can refresh the findings after the
        editor returns. Done returns to the caller, such as the project dashboard.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Issues = @(),
        [Parameter()][scriptblock]$Refresh,
        [Parameter()][scriptblock]$OpenStep,
        [Parameter()][scriptblock]$Suppress,
        [Parameter()][string]$HelpDocRelativePath = 'docs/config/configuration-warnings.md',
        [Parameter()][string]$HelpRef
    )

    $suppressIssue = {
        param([object]$SelectedIssue)
        $ruleId = [string](Get-OptionalObjectPropertyValue -InputObject $SelectedIssue -PropertyName 'RuleId')
        if ([string](Get-OptionalObjectPropertyValue -InputObject $SelectedIssue -PropertyName 'Severity') -ieq 'error') {
            $confirmed = Read-YesNo `
                -Prompt "Warning '$ruleId' is currently treated as an error by warningErrors. Stop treating it as an error and suppress it?" `
                -PromptGuidanceLines @('Suppressing an error-level warning requires removing its warningErrors rule; otherwise the error still fails BUILD.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef `
                -DefaultNo
            if (-not $confirmed) { return $false }
        }
        $solutionName = ([string](Get-OptionalObjectPropertyValue -InputObject $SelectedIssue -PropertyName 'SolutionName')).Trim()
        $specificScope = if ([string]::IsNullOrWhiteSpace($solutionName)) {
            ''
        }
        else {
            ConvertTo-SetupWarningSuppressionScope -Scope "solutions/$solutionName"
        }
        $normalizedScope = 'global'
        if (-not [string]::IsNullOrWhiteSpace($specificScope)) {
            $scopeSelection = Select-FromMenu `
                -Title 'Suppression scope' `
                -Items @(
                    "Only solution '$solutionName' ($specificScope)"
                    'All solutions (global)'
                ) `
                -PromptGuidanceLines @("Choose whether to suppress this warning only for solution '$solutionName' (the default) or across all solutions.") `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            if ($null -eq $scopeSelection) { return $false }
            $normalizedScope = if ([int]$scopeSelection -eq 0) { $specificScope } else { 'global' }
        }
        $reason = Read-TextWithDefault `
            -Prompt 'Justification for suppressing this warning' `
            -DefaultValue '' `
            -PromptGuidanceLines @('A non-empty justification is required and is supplied with the suppression.') `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ([string]::IsNullOrWhiteSpace([string]$reason)) {
            Write-Host 'A justification is required; the suppression was not added.' -ForegroundColor Yellow
            return $false
        }
        $changedResult = & $Suppress $SelectedIssue $normalizedScope ([string]$reason).Trim()
        if (-not [bool]$changedResult) {
            Write-Host "Warning '$ruleId' is already suppressed for scope '$normalizedScope'." -ForegroundColor Yellow
            return $false
        }
        Write-Host "Warning '$ruleId' is now suppressed for scope '$normalizedScope'." -ForegroundColor Green
        return $true
    }

    while ($true) {
        $currentIssues = @(if ($null -ne $Refresh) { & $Refresh } else { $Issues })
        if ($currentIssues.Count -eq 0) {
            Write-Host 'No configuration warnings or errors.' -ForegroundColor Green
            return
        }

        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $rows = [System.Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt $currentIssues.Count; $index++) {
            $issue = $currentIssues[$index]
            $severityLabel = [string](Get-OptionalObjectPropertyValue -InputObject $issue -PropertyName 'SeverityLabel')
            if ([string]::IsNullOrWhiteSpace($severityLabel)) {
                $severityLabel = if ([string](Get-OptionalObjectPropertyValue -InputObject $issue -PropertyName 'Severity') -ieq 'error') { 'Error' } else { 'Warning' }
            }
            $ruleId = [string](Get-OptionalObjectPropertyValue -InputObject $issue -PropertyName 'RuleId')
            $message = ([string](Get-OptionalObjectPropertyValue -InputObject $issue -PropertyName 'Message') -replace '\s+', ' ').Trim()
            $setupStep = [string](Get-OptionalObjectPropertyValue -InputObject $issue -PropertyName 'SetupStep')
            if ([string]::IsNullOrWhiteSpace($setupStep)) {
                $setupStep = Get-SetupConfigurationWarningSetupStep -Code $ruleId
            }
            $items.Add("$severityLabel $ruleId - $message")
            $actions.Add([pscustomobject]@{ Kind = 'Issue'; Index = $index })
            $rowActions = @()
            if ($null -ne $Suppress) {
                $rowActions = @([pscustomobject]@{ Name = 'Suppress'; Disabled = $false })
            }
            $rows.Add([pscustomobject]@{
                    Cells   = @($severityLabel, $ruleId, $message, $setupStep)
                    Actions = $rowActions
                })
        }
        $actionStart = $items.Count
        $items.Add('Done')
        $actions.Add([pscustomobject]@{ Kind = 'Done' })

        $guidance = [System.Collections.Generic.List[string]]::new()
        if ($null -ne $Suppress) {
            [void]$guidance.Add('Select a warning or error to open its actions, or use Suppress to hide an accepted warning with a justification.')
        }
        else {
            [void]$guidance.Add('Select a warning or error to open its actions.')
            [void]$guidance.Add('Warning suppression is unavailable for the selected ALM4Dataverse version.')
        }
        [void]$guidance.Add('Configured warningSuppressions and warningErrors rules are also edited under Advanced > Warning suppressions.')
        [void]$guidance.Add('Warning details and fixes are documented in the configuration warnings guide.')
        $selection = Select-FromMenu `
            -Title 'Configuration warnings and errors' `
            -Items $items.ToArray() `
            -MenuSections @(
                [pscustomobject]@{
                    Title      = 'Warnings and errors'
                    StartIndex = 0
                    ItemCount  = $rows.Count
                    Columns    = @('Severity', 'Rule', 'Finding', 'Setup step')
                    Rows       = $rows.ToArray()
                }
                [pscustomobject]@{
                    Title      = 'Actions'
                    StartIndex = $actionStart
                    ItemCount  = 1
                    IsAction   = $true
                }
            ) `
            -PromptGuidanceLines $guidance.ToArray() `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $rowIssue = $currentIssues[[int]$rowAction.Index]
            $rowChanged = & $suppressIssue $rowIssue
            if ($rowChanged -and $null -eq $Refresh) {
                $remaining = [System.Collections.Generic.List[object]]::new()
                for ($index = 0; $index -lt $currentIssues.Count; $index++) {
                    if ($index -ne [int]$rowAction.Index) { $remaining.Add($currentIssues[$index]) }
                }
                $Issues = @($remaining.ToArray())
            }
            continue
        }

        $action = $actions[[int]$selection]
        if ($action.Kind -eq 'Done') { return }

        $selectedIssue = $currentIssues[$action.Index]
        $severityLabel = [string](Get-OptionalObjectPropertyValue -InputObject $selectedIssue -PropertyName 'SeverityLabel')
        if ([string]::IsNullOrWhiteSpace($severityLabel)) {
            $severityLabel = if ([string](Get-OptionalObjectPropertyValue -InputObject $selectedIssue -PropertyName 'Severity') -ieq 'error') { 'Error' } else { 'Warning' }
        }
        $ruleId = [string](Get-OptionalObjectPropertyValue -InputObject $selectedIssue -PropertyName 'RuleId')
        $message = ([string](Get-OptionalObjectPropertyValue -InputObject $selectedIssue -PropertyName 'Message') -replace '\s+', ' ').Trim()
        $stepName = [string](Get-OptionalObjectPropertyValue -InputObject $selectedIssue -PropertyName 'SetupStep')
        if ([string]::IsNullOrWhiteSpace($stepName)) {
            $stepName = Get-SetupConfigurationWarningSetupStep -Code $ruleId
        }
        $detailItems = [System.Collections.Generic.List[string]]::new()
        $detailActions = [System.Collections.Generic.List[string]]::new()
        if ($null -ne $OpenStep) {
            $detailItems.Add('Open setup step')
            $detailActions.Add('OpenStep')
        }
        if ($null -ne $Suppress) {
            $detailItems.Add('Suppress warning')
            $detailActions.Add('Suppress')
        }
        $detailItems.Add('Done')
        $detailActions.Add('Done')
        $detailHelpParts = [System.Collections.Generic.List[string]]::new()
        if ($null -ne $OpenStep) { [void]$detailHelpParts.Add('Choose Open setup step to fix the configuration.') }
        if ($null -ne $Suppress) { [void]$detailHelpParts.Add('Choose Suppress warning to hide an accepted warning.') }
        [void]$detailHelpParts.Add('Choose Done to return to the table.')
        $refreshAfterDetail = $false
        $removeAfterDetail = $false
        while ($true) {
            $detailSelection = Select-FromMenu `
                -Title "Warning $ruleId ($severityLabel)" `
                -Items $detailItems.ToArray() `
                -MenuSections @(
                    [pscustomobject]@{
                        Title      = 'Actions'
                        StartIndex = 0
                        ItemCount  = $detailItems.Count
                        IsAction   = $true
                    }
                ) `
                -PromptGuidanceLines @(
                    "Finding: $message"
                    "Setup step: $stepName"
                    ($detailHelpParts -join ' ')
                ) `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            if ($null -eq $detailSelection) { break }
            $detailAction = $detailActions[[int]$detailSelection]
            if ($detailAction -eq 'Done') { break }
            if ($detailAction -eq 'OpenStep') {
                & $OpenStep $stepName
                $refreshAfterDetail = $true
                break
            }
            if ($detailAction -eq 'Suppress') {
                if (& $suppressIssue $selectedIssue) {
                    $refreshAfterDetail = $true
                    $removeAfterDetail = $true
                    break
                }
            }
        }
        if ($refreshAfterDetail -and $removeAfterDetail -and $null -eq $Refresh) {
            $remaining = [System.Collections.Generic.List[object]]::new()
            for ($index = 0; $index -lt $currentIssues.Count; $index++) {
                if ($index -ne [int]$action.Index) { $remaining.Add($currentIssues[$index]) }
            }
            $Issues = @($remaining.ToArray())
        }
    }
}

function Set-AlmConfigWarningErrorsInFile {
    <#
    .SYNOPSIS
        Writes or removes the warningErrors root setting in alm-config.psd1.
    .DESCRIPTION
        Delegates to the setup settings writer so comments and unrelated keys stay
        intact. Valid documented IDs are written in order; an empty list removes the
        root setting. Returns whether the file changed.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter()][AllowEmptyCollection()][string[]]$Errors = @(),
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update error-level warning rules')) { return $false }
    $entries = @(Get-AlmWarningError -Configuration @{ warningErrors = @($Errors) })
    if ($entries.Count -eq 0) {
        return Set-AlmConfigSetupSettingsInFile -ConfigPath $ConfigPath -Settings @{} -RemoveSetting @('warningErrors') -CreateIfMissing:$CreateIfMissing -TemplatePath $TemplatePath
    }
    return Set-AlmConfigSetupSettingsInFile -ConfigPath $ConfigPath -Settings @{ warningErrors = @($entries) } -CreateIfMissing:$CreateIfMissing -TemplatePath $TemplatePath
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
