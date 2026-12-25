function Resolve-SetupDataverseBusinessUnit {
    <#
    .SYNOPSIS
        Resolves the root business unit or a named business unit in Dataverse.
    .DESCRIPTION
        An empty or whitespace BusinessUnitName selects the root business unit found
        by a null parent. A named value is matched against businessunit.name; missing
        or duplicate matches throw so provisioning and preview never guess a target.
        Returns Id, Name, IsRoot and DisplayName for messages.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$Connection,
        [Parameter()][AllowEmptyString()][string]$BusinessUnitName = ''
    )

    if ([string]::IsNullOrWhiteSpace($BusinessUnitName)) {
        $rootUnits = @(Get-DataverseRecord `
                -Connection $Connection `
                -TableName 'businessunit' `
                -FilterValues @{ parentbusinessunitid = $null } `
                -Columns 'businessunitid', 'name' |
                Where-Object { $null -ne $_ })
        if ($rootUnits.Count -eq 0) {
            throw 'The root business unit was not found.'
        }

        $rootUnit = $rootUnits[0]
        $rootName = ''
        if ($rootUnit.PSObject.Properties.Name -contains 'name') {
            $rootName = [string]$rootUnit.name
        }
        return [pscustomobject]@{
            Id          = [string]$rootUnit.businessunitid
            Name        = $rootName
            IsRoot      = $true
            DisplayName = 'the root business unit'
        }
    }

    $requestedName = $BusinessUnitName.Trim()
    $matchingUnits = @(Get-DataverseRecord `
            -Connection $Connection `
            -TableName 'businessunit' `
            -FilterValues @{ name = $requestedName } `
            -Columns 'businessunitid', 'name' |
            Where-Object { $null -ne $_ })
    if ($matchingUnits.Count -eq 0) {
        throw "The business unit '$requestedName' was not found."
    }
    if ($matchingUnits.Count -gt 1) {
        throw "Multiple business units named '$requestedName' were found. Use a unique business unit name."
    }

    $businessUnit = $matchingUnits[0]
    $businessUnitName = ''
    if ($businessUnit.PSObject.Properties.Name -contains 'name') {
        $businessUnitName = [string]$businessUnit.name
    }
    $resolvedName = if ([string]::IsNullOrWhiteSpace($businessUnitName)) {
        $requestedName
    }
    else {
        $businessUnitName
    }
    return [pscustomobject]@{
        Id          = [string]$businessUnit.businessunitid
        Name        = $resolvedName
        IsRoot      = $false
        DisplayName = "business unit '$resolvedName'"
    }
}

function Move-SetupDataverseSystemUser {
    <#
    .SYNOPSIS
        Moves an existing Dataverse system user to another business unit.
    .DESCRIPTION
        Invokes the SetBusinessSystemUser action so Dataverse applies the required
        record-reassignment policy. The same user is used as ReassignPrincipal so the
        service account retains records it already owns while moving. Invalid IDs,
        permission failures and request failures propagate.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Connection,
        [Parameter(Mandatory)][string]$UserId,
        [Parameter(Mandatory)][string]$BusinessUnitId
    )

    $userGuid = [guid]$UserId
    $businessUnitGuid = [guid]$BusinessUnitId
    $request = New-DataverseSdkObject Microsoft.Crm.Sdk.Messages.SetBusinessSystemUserRequest
    $request.UserId = $userGuid
    $request.BusinessId = $businessUnitGuid
    $request.ReassignPrincipal = New-DataverseSdkObject Microsoft.Xrm.Sdk.EntityReference -ArgumentList @('systemuser', $userGuid)
    $null = Invoke-DataverseRequest -Connection $Connection -Request $request
}

function Read-ServiceAccountBusinessUnit {
    <#
    .SYNOPSIS
        Selects an optional service-account business unit, where empty means root.
    .DESCRIPTION
        Shows the current named value when present, the root choice, and manual entry.
        An existing named value can be kept, cleared to root, or replaced. Manual entry
        accepts an empty value for root and trims named values. Cancelling the menu
        throws so the caller does not silently keep a different business unit.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$EnvironmentName = '',
        [Parameter()][AllowEmptyString()][string]$ExistingValue = '',
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/authentication-options.md#service-account',
        [Parameter()][string]$HelpRef = ''
    )

    $resolvedRef = Get-Alm4DataverseDocumentationRef -Ref $HelpRef
    $currentValue = if ($null -eq $ExistingValue) { '' } else { $ExistingValue.Trim() }
    $menuItems = @()
    $menuActions = @()
    if (-not [string]::IsNullOrWhiteSpace($currentValue)) {
        $menuItems += "Keep business unit: $currentValue"
        $menuActions += [pscustomobject]@{ Type = 'Existing'; Value = $currentValue }
    }
    $menuItems += 'Use the root business unit (empty)'
    $menuActions += [pscustomobject]@{ Type = 'Root'; Value = '' }
    $menuItems += 'Enter a named business unit'
    $menuActions += [pscustomobject]@{ Type = 'Manual'; Value = '' }

    $environmentLabel = if ([string]::IsNullOrWhiteSpace($EnvironmentName)) { 'this environment' } else { "'$EnvironmentName'" }
    $guidanceLines = @(
        'Leave the business unit empty to place the service account user in the root business unit.',
        'A named business unit must match its Dataverse business unit name. Setup creates or moves the service account user into that business unit and assigns its System Administrator role there.'
    )

    while ($true) {
        $selection = Select-FromMenu `
            -Title "Select the service account business unit for $environmentLabel" `
            -Items $menuItems `
            -PromptGuidanceLines $guidanceLines `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $resolvedRef
        if ($null -eq $selection) {
            throw 'No service account business unit selected.'
        }

        $action = $menuActions[$selection]
        if ($action.Type -ne 'Manual') {
            return [string]$action.Value
        }

        $enteredName = [string](Read-TextWithDefault `
                -Prompt 'Service account business unit name' `
                -PromptGuidanceLines @('Leave empty to use the root business unit.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $resolvedRef `
                -AllowEmpty)
        return $enteredName.Trim()
    }
}
