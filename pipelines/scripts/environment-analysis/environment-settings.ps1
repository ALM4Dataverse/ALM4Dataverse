. (Join-Path $PSScriptRoot '../rest.ps1')

function ConvertTo-AnalysisComparableSettingValue {
    [CmdletBinding()]
    param(
        [AllowNull()]$ConfiguredValue,
        [AllowNull()]$CurrentValue
    )

    if ($null -eq $ConfiguredValue -or $null -eq $CurrentValue) {
        return [pscustomobject]@{
            Supported = ($null -eq $ConfiguredValue -and $null -eq $CurrentValue)
            Value = $null
        }
    }

    $targetType = $CurrentValue.GetType()
    if ($targetType.IsInstanceOfType($ConfiguredValue)) {
        return [pscustomobject]@{ Supported = $true; Value = $ConfiguredValue }
    }
    if (-not [System.IConvertible].IsAssignableFrom($targetType) -or $ConfiguredValue -isnot [System.IConvertible]) {
        return [pscustomobject]@{ Supported = $false; Value = $null }
    }

    try {
        $convertedValue = [System.Convert]::ChangeType(
            $ConfiguredValue,
            $targetType,
            [System.Globalization.CultureInfo]::InvariantCulture
        )
    }
    catch [System.FormatException] {
        return [pscustomobject]@{ Supported = $false; Value = $null }
    }
    catch [System.InvalidCastException] {
        return [pscustomobject]@{ Supported = $false; Value = $null }
    }
    catch [System.OverflowException] {
        return [pscustomobject]@{ Supported = $false; Value = $null }
    }

    return [pscustomobject]@{ Supported = $true; Value = $convertedValue }
}

function Get-AnalysisConfiguredSettingImpact {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)]$Connection
    )

    $operations = [System.Collections.Generic.List[object]]::new()
    $totalConfigured = 0
    $groups = @(
        [pscustomobject]@{
            Type = 'OrganizationSetting'
            Keys = @('organizationSettings', 'postDeployOrganizationSettings')
            Reader = 'Organization'
        }
        [pscustomobject]@{
            Type = 'OrgDbOrgSetting'
            Keys = @('orgDbOrgSettings', 'postDeployOrgDbOrgSettings')
            Reader = 'OrgDb'
        }
        [pscustomobject]@{
            Type = 'PowerPlatformSetting'
            Keys = @('powerPlatformSettings', 'postDeployPowerPlatformSettings')
            Reader = 'PowerPlatform'
        }
    )

    foreach ($group in $groups) {
        $configured = [ordered]@{}
        foreach ($mapName in $group.Keys) {
            if (-not $Config.Contains($mapName)) { continue }
            $map = $Config[$mapName]
            if ($map -isnot [System.Collections.IDictionary]) {
                throw "Setting map '$mapName' must be a hashtable during environment analysis."
            }
            foreach ($name in $map.Keys) {
                $configured[[string]$name] = [pscustomobject]@{
                    Value = $map[$name]
                    Source = $mapName
                }
            }
        }
        if ($configured.Count -eq 0) { continue }
        $totalConfigured += $configured.Count

        $currentSettings = $null
        $readFailure = $null
        try {
            switch ($group.Reader) {
                'Organization' {
                    $currentSettings = Get-DataverseOrganizationSettings -Connection $Connection
                }
                'OrgDb' {
                    $currentSettings = Get-DataverseOrganizationSettings -Connection $Connection -OrgDbOrgSettings
                }
                'PowerPlatform' {
                    $whoAmI = Get-DataverseWhoAmI
                    $organizationId = [string]$whoAmI.OrganizationId
                    if ([string]::IsNullOrWhiteSpace($organizationId)) {
                        throw 'Dataverse WhoAmI returned no organization ID; Power Platform settings cannot be read.'
                    }
                    $accessToken = Get-PowerPlatformApiAccessToken
                    $environmentId = Resolve-PowerPlatformEnvironmentId `
                        -OrganizationId $organizationId `
                        -AccessToken $accessToken `
                        -DataverseUrl $env:DATAVERSE_URL
                    $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
                    $uri = "$($cloud.PowerPlatformApiUrl)/environmentmanagement/environments/$environmentId/settings?api-version=2024-10-01"
                    $response = Invoke-AlmRestMethod -Uri $uri -Method Get -Headers @{
                        Authorization = "Bearer $accessToken"
                    } -TimeoutSec 30
                    $settingsProperty = Get-AnalysisObjectValue -InputObject $response -Name 'settings'
                    $currentSettings = if ($settingsProperty.Found) { $settingsProperty.Value } else { $response }
                }
            }
        }
        catch {
            $statusCode = 0
            $responseValue = Get-AnalysisObjectValue -InputObject $_.Exception -Name 'Response'
            if ($responseValue.Found -and $null -ne $responseValue.Value) {
                $statusValue = Get-AnalysisObjectValue -InputObject $responseValue.Value -Name 'StatusCode'
                if ($statusValue.Found) {
                    if ($statusValue.Value -is [System.Enum]) {
                        $statusCode = [int]$statusValue.Value
                    }
                    else {
                        $parsedStatusCode = 0
                        if ([int]::TryParse([string]$statusValue.Value, [ref]$parsedStatusCode)) {
                            $statusCode = $parsedStatusCode
                        }
                    }
                }
            }
            if ($group.Reader -eq 'PowerPlatform' -and $statusCode -eq 403) {
                $readFailure = 'The Power Platform settings API denied read access (HTTP 403). Grant the analysis identity the required EnvironmentManagement.Settings.Read permission.'
            }
            else {
                throw
            }
        }

        foreach ($name in $configured.Keys) {
            $configuredValue = $configured[$name]
            $value = $configuredValue.Value
            $operation = ''
            $reason = ''
            if (Test-AnalysisContainsScriptBlock -Value $value) {
                $operation = 'Unassessed'
                $reason = 'This setting is calculated by a script, which the report does not run.'
            }
            elseif ($value -is [string] -and $value -match '\{\{|\{%|\$\(') {
                $operation = 'Unassessed'
                $reason = 'This setting is calculated dynamically, which the report does not evaluate.'
            }
            elseif (-not [string]::IsNullOrWhiteSpace($readFailure)) {
                $operation = 'Unassessed'
                $reason = $readFailure
            }
            else {
                $current = Get-AnalysisObjectValue -InputObject $currentSettings -Name ([string]$name)
                if (-not $current.Found) {
                    $operation = 'Unassessed'
                    $reason = 'The target settings response did not contain this setting.'
                }
                elseif ($group.Reader -eq 'Organization') {
                    $comparableValue = ConvertTo-AnalysisComparableSettingValue -ConfiguredValue $value -CurrentValue $current.Value
                    if (-not $comparableValue.Supported) {
                        $operation = 'Unassessed'
                        $reason = 'The configured value could not be converted to the current Dataverse setting type.'
                    }
                    elseif ((ConvertTo-AnalysisComparableValue -Value $current.Value) -cne
                        (ConvertTo-AnalysisComparableValue -Value $comparableValue.Value)) {
                        $operation = 'Update'
                        $reason = 'The configured value differs from the current target value.'
                    }
                }
                elseif ((ConvertTo-AnalysisComparableValue -Value $current.Value) -cne
                    (ConvertTo-AnalysisComparableValue -Value $value)) {
                    $operation = 'Update'
                    $reason = 'The configured value differs from the current target value.'
                }
            }

            if ([string]::IsNullOrWhiteSpace($operation)) { continue }
            $operations.Add([pscustomobject]@{
                    Type = [string]$group.Type
                    Name = [string]$name
                    Operation = $operation
                    Source = [string]$configuredValue.Source
                    ValuesOmitted = $true
                    Reason = $reason
                })
        }
    }

    $unassessed = @($operations | Where-Object Operation -eq 'Unassessed').Count
    [pscustomobject]@{
        Status = if ($totalConfigured -eq 0) { 'NotConfigured' } elseif ($unassessed -gt 0) { 'PartiallyAssessed' } else { 'Assessed' }
        Operations = @($operations.ToArray())
        UnsupportedItems = @(
            foreach ($operation in $operations | Where-Object Operation -eq 'Unassessed') {
                [pscustomobject]@{
                    Type = [string]$operation.Type
                    ConfigPath = "$($operation.Source).$($operation.Name)"
                    Name = [string]$operation.Name
                    Reason = [string]$operation.Reason
                }
            }
        )
    }
}
