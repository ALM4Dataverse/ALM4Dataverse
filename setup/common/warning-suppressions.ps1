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
