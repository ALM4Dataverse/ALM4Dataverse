function ConvertTo-NormalizedPowerPlatformEnvironmentId {
    <#
    .SYNOPSIS
        Normalizes a Power Platform environment ID for setup storage and comparison.
    .DESCRIPTION
        Blank input returns null. Standard GUIDs and the Default-<guid> form used by
        the default environment are returned in lowercase standard GUID form (with
        the Default- prefix retained for that environment). Other values are
        trimmed unchanged so callers can report them as invalid.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$EnvironmentId
    )

    if ([string]::IsNullOrWhiteSpace($EnvironmentId)) {
        return $null
    }

    $value = $EnvironmentId.Trim()
    $prefix = ''
    $guidText = $value
    if ($value -match '^(?i)Default-(.+)$') {
        $prefix = 'Default-'
        $guidText = $Matches[1]
    }

    $parsedId = [guid]::Empty
    if (-not [guid]::TryParse($guidText, [ref]$parsedId) -or $parsedId -eq [guid]::Empty) {
        return $value
    }

    return "$prefix$($parsedId.ToString())"
}

function Test-SetupPowerPlatformEnvironmentId {
    <#
    .SYNOPSIS
        Checks whether a value is an accepted Power Platform environment ID.
    .DESCRIPTION
        Accepts a nonempty GUID or the Default-<guid> form. It does not call Power
        Platform, so manually entered IDs do not require environment-list access.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$EnvironmentId
    )

    if ([string]::IsNullOrWhiteSpace($EnvironmentId)) {
        return $false
    }

    $value = $EnvironmentId.Trim()
    if ($value -match '^(?i)Default-(.+)$') {
        $value = $Matches[1]
    }

    $parsedId = [guid]::Empty
    return ([guid]::TryParse($value, [ref]$parsedId) -and $parsedId -ne [guid]::Empty)
}

function Read-SetupPowerPlatformEnvironmentId {
    <#
    .SYNOPSIS
        Prompts for a Power Platform environment ID without requiring discovery access.
    .DESCRIPTION
        Accepts only a standard GUID or the Default-<guid> form, trimmed and
        normalized. Invalid input re-prompts so callers can configure an environment
        that the environment list does not include. Escape returns to the previous
        setup menu or step.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$Prompt = 'Power Platform environment ID (GUID, for example: 00000000-0000-0000-0000-000000000000)',
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef
    )

    $validationMessage = ''
    while ($true) {
        $effectiveGuidanceLines = @($PromptGuidanceLines | Where-Object { $null -ne $_ })
        if (-not [string]::IsNullOrWhiteSpace($validationMessage)) {
            $effectiveGuidanceLines = @($validationMessage) + $effectiveGuidanceLines
        }
        $value = Read-TextWithDefault `
            -Prompt $Prompt `
            -PromptGuidanceLines $effectiveGuidanceLines `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef
        if (Test-SetupPowerPlatformEnvironmentId -EnvironmentId $value) {
            return ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId $value
        }

        $validationMessage = 'Enter a Power Platform environment ID as a GUID, such as 00000000-0000-0000-0000-000000000000.'
    }
}

function Get-SetupPowerPlatformEnvironmentCatalog {
    <#
    .SYNOPSIS
        Lists Power Platform environments, including environments without Dataverse.
    .DESCRIPTION
        Uses the Power Platform admin API with the signed-in setup identity and the
        configured cloud. Results are cached for the setup run unless ForceRefresh is
        specified. Each record exposes PowerPlatformEnvironmentId, FriendlyName,
        HasDataverse and DataverseUrl. ShowStatus affects presentation only.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param(
        [Parameter()][switch]$ForceRefresh,
        [Parameter()][switch]$ShowStatus
    )

    $hasCachedCatalog = ($null -ne (Get-Variable -Name 'powerPlatformEnvironmentCatalog' -Scope Script -ErrorAction SilentlyContinue)) -and $null -ne $script:powerPlatformEnvironmentCatalog
    if (-not $ForceRefresh -and $hasCachedCatalog) {
        return @($script:powerPlatformEnvironmentCatalog)
    }

    $cloud = Get-SetupCloudConfiguration
    if ($ShowStatus) {
        Write-Host 'Authenticating to retrieve Power Platform environments...' -ForegroundColor DarkGray
    }
    $accessToken = Get-SetupAccessToken -ResourceUrl $cloud.BapApiUrl
    $fetchCatalog = {
        $response = Invoke-RestMethod `
            -Uri "$($cloud.BapApiUrl)/providers/Microsoft.BusinessAppPlatform/scopes/admin/environments?api-version=2020-10-01" `
            -Method Get `
            -Headers @{ Authorization = "Bearer $accessToken" } `
            -ErrorAction Stop
        $environments = @(Get-OptionalObjectPropertyValue -InputObject $response -PropertyName 'value')
        $records = [System.Collections.Generic.List[object]]::new()
        foreach ($environment in $environments) {
            $properties = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'properties'
            $environmentId = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'name')
            if ([string]::IsNullOrWhiteSpace($environmentId)) {
                continue
            }
            $displayName = [string](Get-OptionalObjectPropertyValue -InputObject $properties -PropertyName 'displayName')
            if ([string]::IsNullOrWhiteSpace($displayName)) {
                $displayName = $environmentId
            }
            $linkedEnvironment = Get-OptionalObjectPropertyValue -InputObject $properties -PropertyName 'linkedEnvironmentMetadata'
            $dataverseUrl = [string](Get-OptionalObjectPropertyValue -InputObject $linkedEnvironment -PropertyName 'instanceUrl')
            $hasDataverse = -not [string]::IsNullOrWhiteSpace($dataverseUrl) -or $null -ne $linkedEnvironment
            $records.Add([pscustomobject]@{
                    PowerPlatformEnvironmentId = (ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId $environmentId)
                    FriendlyName               = $displayName
                    HasDataverse               = [bool]$hasDataverse
                    DataverseUrl               = $dataverseUrl.TrimEnd('/')
                })
        }
        return @($records.ToArray())
    }

    if ($ShowStatus) {
        $script:powerPlatformEnvironmentCatalog = @(Invoke-WithSpectreStatus -Status 'Retrieving Power Platform environments...' -ScriptBlock $fetchCatalog)
    }
    else {
        $script:powerPlatformEnvironmentCatalog = @(& $fetchCatalog)
    }

    if (-not $script:powerPlatformEnvironmentCatalog -or $script:powerPlatformEnvironmentCatalog.Count -eq 0) {
        throw 'No Power Platform environments were returned for this user.'
    }

    return @($script:powerPlatformEnvironmentCatalog)
}

function Select-SetupPowerPlatformEnvironment {
    <#
    .SYNOPSIS
        Selects a Power Platform environment ID from the environment list or manual entry.
    .DESCRIPTION
        Lists environments from the Power Platform admin API, including those without
        Dataverse, and offers manual GUID entry when discovery fails or omits the
        target. ExcludeEnvironmentId removes a target before the preferred ID or
        manual selection. PreferredEnvironmentId promotes a saved target when found.
        Returns an object with FriendlyName, PowerPlatformEnvironmentId and
        HasDataverse, or null when the menu is cancelled.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter()][AllowEmptyString()][string]$ExcludeEnvironmentId = '',
        [Parameter()][AllowEmptyString()][string]$PreferredEnvironmentId = '',
        [Parameter()][AllowEmptyString()][string]$PreferredSelectionSummary = '',
        [Parameter()][switch]$KeepPreferredInList,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef
    )

    Write-Host ""

    $environments = @()
    try {
        $environments = @(Get-SetupPowerPlatformEnvironmentCatalog -ShowStatus)
    }
    catch {
        if ((Test-IsSetupWizardBackException -Exception $_.Exception) -or (Test-IsUserInterruptException -Exception $_.Exception)) {
            throw
        }
        Write-Host "Could not retrieve Power Platform environments: $($_.Exception.Message)" -ForegroundColor Yellow
        Write-Host 'You can still enter an environment ID manually.' -ForegroundColor Yellow
    }

    $normalizedExcludeId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId $ExcludeEnvironmentId
    $normalizedPreferredId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId $PreferredEnvironmentId

    if (-not [string]::IsNullOrWhiteSpace($normalizedExcludeId)) {
        $environments = @($environments | Where-Object {
                (ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId $_.PowerPlatformEnvironmentId) -ine $normalizedExcludeId
            })
    }

    $menuItems = @()
    $menuActions = @()
    if (
        -not [string]::IsNullOrWhiteSpace($normalizedPreferredId) -and
        (
            [string]::IsNullOrWhiteSpace($normalizedExcludeId) -or
            $normalizedPreferredId -ine $normalizedExcludeId
        )
    ) {
        $preferredEnvironment = $environments | Where-Object {
            (ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId $_.PowerPlatformEnvironmentId) -ieq $normalizedPreferredId
        } | Select-Object -First 1

        if ($preferredEnvironment) {
            $preferredMenuItem = "Use existing environment: $($preferredEnvironment.FriendlyName) ($($preferredEnvironment.PowerPlatformEnvironmentId))"
            if (-not [string]::IsNullOrWhiteSpace($PreferredSelectionSummary)) {
                $preferredMenuItem += " | $PreferredSelectionSummary"
            }
            $menuItems += $preferredMenuItem
            $menuActions += [pscustomobject]@{ Environment = $preferredEnvironment }
            if (-not $KeepPreferredInList) {
                $environments = @($environments | Where-Object {
                        (ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId $_.PowerPlatformEnvironmentId) -ine $normalizedPreferredId
                    })
            }
        }
        else {
            $preferredMenuItem = "Use existing environment: $normalizedPreferredId"
            if (-not [string]::IsNullOrWhiteSpace($PreferredSelectionSummary)) {
                $preferredMenuItem += " | $PreferredSelectionSummary"
            }
            $menuItems += $preferredMenuItem
            $menuActions += [pscustomobject]@{
                Environment = [pscustomobject]@{
                    FriendlyName               = $normalizedPreferredId
                    PowerPlatformEnvironmentId = $normalizedPreferredId
                    HasDataverse               = $false
                    DataverseUrl               = ''
                }
            }
        }
    }

    foreach ($environment in $environments) {
        $label = "$($environment.FriendlyName) ($($environment.PowerPlatformEnvironmentId))"
        if ($environment.HasDataverse) {
            if (-not [string]::IsNullOrWhiteSpace($environment.DataverseUrl)) {
                $label += " - Dataverse: $($environment.DataverseUrl)"
            }
        }
        else {
            $label += ' - no Dataverse'
        }
        $menuItems += $label
        $menuActions += [pscustomobject]@{ Environment = $environment }
    }

    $manualEntryIndex = $menuItems.Count
    $menuItems += 'Enter a Power Platform environment ID'
    $index = Select-FromMenu `
        -Title $Prompt `
        -Items $menuItems `
        -PromptGuidanceLines $PromptGuidanceLines `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef
    if ($null -eq $index -or $index -isnot [System.ValueType]) {
        return $null
    }
    if ($index -eq $manualEntryIndex) {
        $manualGuidanceLines = @(
            'Enter the Power Platform environment ID even when it is not listed or your account cannot access it.'
            'Use the environment ID GUID from the Power Platform admin center, or Default-<guid> for the default environment.'
        )
        while ($true) {
            $manualId = Read-SetupPowerPlatformEnvironmentId `
                -PromptGuidanceLines $manualGuidanceLines `
                -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
                -PromptGuidanceRef $PromptGuidanceRef
            if (
                [string]::IsNullOrWhiteSpace($normalizedExcludeId) -or
                -not [string]::Equals($manualId, $normalizedExcludeId, [System.StringComparison]::OrdinalIgnoreCase)
            ) {
                break
            }
            $manualGuidanceLines = @(
                "The environment ID '$manualId' is excluded for this target. Enter a different environment ID."
                'Use the environment ID GUID from the Power Platform admin center, or Default-<guid> for the default environment.'
            )
        }
        $knownEnvironment = @((Get-Variable -Name 'powerPlatformEnvironmentCatalog' -Scope Script -ValueOnly -ErrorAction SilentlyContinue) | Where-Object {
                (ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId $_.PowerPlatformEnvironmentId) -ieq $manualId
            } | Select-Object -First 1)
        if ($knownEnvironment.Count -gt 0) {
            return $knownEnvironment[0]
        }
        return [pscustomobject]@{
            FriendlyName               = $manualId
            PowerPlatformEnvironmentId = $manualId
            HasDataverse               = $false
            DataverseUrl               = ''
        }
    }

    return $menuActions[[int]$index].Environment
}
