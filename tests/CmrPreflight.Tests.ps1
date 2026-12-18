[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixtures create isolated temporary artifacts under Pester TestDrive.')]
param()

BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/cmr-apps.ps1')

    function New-CmrPreflightArtifact {
        param(
            [Parameter(Mandatory)][string]$ArtifactsPath,
            [Parameter(Mandatory)][string]$Key,
            [string]$DeploymentMode = 'artifact',
            [string]$Cloud = 'public',
            [string]$TargetDisplayName = 'Contacts (ALM4Dataverse)',
            [string]$ConnectionReferenceId = '11111111-2222-3333-4444-555555555555'
        )
        $appPath = Join-Path $ArtifactsPath (Join-Path 'cmr-apps' $Key)
        $dist = Join-Path $appPath 'dist'
        New-Item -ItemType Directory -Path $dist -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $dist 'index.html') -Value '<html></html>'
        $manifest = [ordered]@{
            schemaVersion = 4
            schema = ''
            targetDisplayName = $TargetDisplayName
            deploymentMode = $DeploymentMode
            buildPath = 'dist'
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            cloud = $Cloud
            version = '0.0'
            appSettings = @{}
            appSettingsOverrides = @{}
            connectionReferenceOverrides = @{}
            configurationFiles = @()
            connectionReferences = @(
                @{
                    name = $ConnectionReferenceId
                    connectorId = 'shared_commondataserviceforapps'
                    usedSharedConnection = $true
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                        displayName = 'Microsoft Dataverse'
                        dataSources = @('contact')
                        authenticationType = 'Oauth'
                        allowedActions = @('get', 'post', 'patch', 'delete')
                        sharedConnectionId = 'source-shared-id'
                    }
                }
            )
        }
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath (Join-Path $appPath 'cmr-app.json')
    }
}

Describe 'CMR shared configuration rules' {
    It 'builds connection variable names and parses connection maps safely' {
        Get-AlmCmrConnectionReferenceVariableName -AppKey 'customer-contacts' | Should -Be 'CMR_CONNECTION_REF_customer_contacts'
        $valid = ConvertFrom-AlmCmrConnectionReferenceMap -VariableName 'CMR_CONNECTION_REF_app' -Text '{"ref":"connection-id"}'
        @($valid.Issues).Count | Should -Be 0
        $valid.Map['ref'] | Should -Be 'connection-id'
        $empty = ConvertFrom-AlmCmrConnectionReferenceMap -VariableName 'CMR_CONNECTION_REF_app' -Text ''
        @($empty.Issues).Count | Should -Be 0
        $invalid = ConvertFrom-AlmCmrConnectionReferenceMap -VariableName 'CMR_CONNECTION_REF_app' -Text '{bad'
        $invalid.Issues[0] | Should -Match 'not valid JSON'
        $notObject = ConvertFrom-AlmCmrConnectionReferenceMap -VariableName 'CMR_CONNECTION_REF_app' -Text '[]'
        $notObject.Issues[0] | Should -Match 'JSON object'
        $badEntries = ConvertFrom-AlmCmrConnectionReferenceMap -VariableName 'CMR_CONNECTION_REF_app' -Text '{"":{"x":"1"},"dup":"a","DUP":"b","ref":""}'
        @($badEntries.Issues).Count | Should -BeGreaterThan 1
        Test-AlmCmrRoleNameShape -Role 'MicrosoftAppReader' | Should -BeTrue
        Test-AlmCmrRoleNameShape -Role 'Owner' | Should -BeFalse
        Test-AlmCmrRoleNameShape -Role '' | Should -BeFalse
    }
}

Describe 'CMR readiness lookup helpers' {
    It 'reads governance settings, role definitions and connection readiness with safe errors' {
        Mock Invoke-CmrApi {
            if ($Path -like '*/copilotgovernance/*') {
                return @{ settings = @{ ManagedApps_AllowExternalArtifactDeploy = @{ value = $true }; Missing = 'x' } }
            }
            if ($Path -like '*/roleDefinitions?*') {
                return @{ value = @(@{ roleName = 'MicrosoftAppReader' }, @{ name = 'MicrosoftAppContributor' }, 'RepositoryContributor', @{ other = 'x' }) }
            }
            if ($Path -like '/connections/*') { return @{ connectorId = 'shared_commondataserviceforapps'; status = 'Connected' } }
            throw 'unexpected'
        }
        $envId = '12345678-1234-1234-1234-1234567890ab'
        (Get-CmrPreflightGovernanceSetting -EnvironmentId $envId -SettingName 'ManagedApps_AllowExternalArtifactDeploy').Status | Should -Be 'Known'
        (Get-CmrPreflightGovernanceSetting -EnvironmentId $envId -SettingName 'ManagedApps_AllowExternalArtifactDeploy').Value | Should -BeTrue
        (Get-CmrPreflightGovernanceSetting -EnvironmentId $envId -SettingName 'Unknown').Status | Should -Be 'Unassessable'
        $roles = Get-CmrPreflightRoleDefinition -EnvironmentId $envId -Scope 'app'
        $roles.Status | Should -Be 'Known'
        $roles.Names | Should -Contain 'MicrosoftAppReader'
        $roles.Names | Should -Contain 'RepositoryContributor'
        (Get-CmrPreflightTargetConnection -EnvironmentId $envId -ConnectionId 'conn-id').Status | Should -Be 'Known'

        Mock Invoke-CmrApi { return 'not-a-map' }
        (Get-CmrPreflightGovernanceSetting -EnvironmentId $envId -SettingName 'X').Status | Should -Be 'Unassessable'
        (Get-CmrPreflightRoleDefinition -EnvironmentId $envId -Scope 'app').Status | Should -Be 'Unassessable'
        (Get-CmrPreflightTargetConnection -EnvironmentId $envId -ConnectionId 'conn-id').Status | Should -Be 'Unassessable'

        Mock Invoke-CmrApi { return @{ settings = @{ Bool = 'yes' } } }
        (Get-CmrPreflightGovernanceSetting -EnvironmentId $envId -SettingName 'Bool').Status | Should -Be 'Unassessable'
        Mock Invoke-CmrApi { return @{} }
        (Get-CmrPreflightGovernanceSetting -EnvironmentId $envId -SettingName 'Bool').Status | Should -Be 'Unassessable'
        Mock Invoke-CmrApi { return @{ value = @() } }
        (Get-CmrPreflightRoleDefinition -EnvironmentId $envId -Scope 'app').Status | Should -Be 'Unassessable'
        Mock Invoke-CmrApi { return @{} }
        $emptyConnection = Get-CmrPreflightTargetConnection -EnvironmentId $envId -ConnectionId 'conn-id'
        $emptyConnection.Status | Should -Be 'Unassessable'
        $emptyConnection.Reason | Should -Match 'readiness'
        Mock Invoke-CmrApi { return @{ unrelated = 'x' } }
        (Get-CmrPreflightTargetConnection -EnvironmentId $envId -ConnectionId 'conn-id').Status | Should -Be 'Unassessable'
        Mock Invoke-CmrApi { throw 'Forbidden 12345678-1234-1234-1234-1234567890ab user@example.com' }
        (Get-CmrPreflightTargetConnection -EnvironmentId $envId -ConnectionId 'conn-id').Reason | Should -Not -Match '12345678|user@example.com'
    }
}

Describe 'CMR deployment preflight' {
    It 'returns blockers for invalid or unconfigured input and missing environment identity' {
        $invalid = Invoke-CmrDeploymentPreflight -Config @{ cmrApps = @('bad key!') } -ArtifactsPath $TestDrive
        @($invalid.Findings | Where-Object Status -eq 'Blocked').Count | Should -Be 1

        $empty = Invoke-CmrDeploymentPreflight -Config @{ cmrApps = @() } -ArtifactsPath $TestDrive
        @($empty.Findings).Count | Should -Be 0

        $saved = $env:POWER_PLATFORM_ENVIRONMENT_ID
        try {
            $env:POWER_PLATFORM_ENVIRONMENT_ID = ''
            $noEnv = Invoke-CmrDeploymentPreflight -Config @{ requiresDataverse = $false; cmrApps = @(@{ key = 'app' }) } -ArtifactsPath $TestDrive -EnvironmentContext @{}
            @($noEnv.Findings | Where-Object Status -eq 'Blocked').Count | Should -Be 1
        }
        finally { $env:POWER_PLATFORM_ENVIRONMENT_ID = $saved }
    }

    It 'validates artifacts offline and reports passed live readiness' {
        $artifacts = Join-Path $TestDrive 'preflight-valid'
        New-CmrPreflightArtifact -ArtifactsPath $artifacts -Key 'app' -TargetDisplayName 'Contacts (ALM4Dataverse) - $(PREFLIGHT_SUFFIX)'
        $savedConn = [Environment]::GetEnvironmentVariable('CMR_CONNECTION_REF_app')
        $savedName = $env:PREFLIGHT_SUFFIX
        $saved = $env:POWER_PLATFORM_ENVIRONMENT_ID
        try {
            $env:PREFLIGHT_SUFFIX = 'TEST'
            [Environment]::SetEnvironmentVariable('CMR_CONNECTION_REF_app', '{"11111111-2222-3333-4444-555555555555":"connection-id"}')
            $env:POWER_PLATFORM_ENVIRONMENT_ID = '12345678-1234-1234-1234-1234567890ab'
            Mock Get-CmrApiAppList { return @(@{ id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; displayName = 'Contacts (ALM4Dataverse) - TEST' }) }
            Mock Get-CmrTargetApp { return [pscustomobject]@{ AppId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' } }
            Mock Get-CmrPreflightGovernanceSetting { return [pscustomobject]@{ Status = 'Known'; Value = $true; Reason = '' } }
            Mock Get-CmrPreflightTargetConnection { return [pscustomobject]@{ Status = 'Known'; Reason = ''; Connection = @{ connectorId = 'shared_commondataserviceforapps'; status = 'Connected' } } }
            Mock Get-CmrPreflightRoleDefinition { return [pscustomobject]@{ Status = 'Known'; Names = @('MicrosoftAppReader'); Reason = '' } }

            $config = @{
                requiresDataverse = $false
                cmrApps = @(@{ key = 'app'; deploymentMode = 'artifact'; displayName = 'Contacts (ALM4Dataverse) - $(PREFLIGHT_SUFFIX)'; roleAssignments = @(@{ role = 'MicrosoftAppReader'; principals = @('reader@example.com') }) })
            }
            $result = Invoke-CmrDeploymentPreflight -Config $config -ArtifactsPath $artifacts -EnvironmentContext @{ EnvironmentId = '12345678-1234-1234-1234-1234567890ab' }
            @($result.Findings | Where-Object Status -eq 'Blocked').Count | Should -Be 0 -Because (($result.Findings | Where-Object Status -eq 'Blocked' | ForEach-Object { "$($_.Id): $($_.Message)" }) -join '; ')
            @($result.Findings | Where-Object Status -eq 'Passed').Count | Should -BeGreaterThan 2
            ($result.Findings | Where-Object Id -eq 'cmr.targetApp.app').Status | Should -Be 'Passed'
            ($result.Findings | Where-Object Id -eq 'cmr.connection.11111111-2222-3333-4444-555555555555.app').Status | Should -Be 'Passed'
        }
        finally {
            [Environment]::SetEnvironmentVariable('CMR_CONNECTION_REF_app', $savedConn)
            $env:PREFLIGHT_SUFFIX = $savedName
            $env:POWER_PLATFORM_ENVIRONMENT_ID = $saved
        }
    }

    It 'continues CMR checks when listing target apps fails' {
        $artifacts = Join-Path $TestDrive 'preflight-app-list-failure'
        New-CmrPreflightArtifact -ArtifactsPath $artifacts -Key 'app'
        $savedConn = [Environment]::GetEnvironmentVariable('CMR_CONNECTION_REF_app')
        try {
            $env:CMR_CONNECTION_REF_app = '{"11111111-2222-3333-4444-555555555555":"connection-id"}'
            Mock Get-CmrApiAppList { throw 'list failed' }
            Mock Get-CmrPreflightGovernanceSetting { return [pscustomobject]@{ Status = 'Known'; Value = $true; Reason = '' } }
            Mock Get-CmrPreflightTargetConnection { return [pscustomobject]@{ Status = 'Known'; Reason = ''; Connection = @{ connectorId = 'shared_commondataserviceforapps'; status = 'Connected' } } }
            $config = @{ requiresDataverse = $false; cmrApps = @(@{ key = 'app'; deploymentMode = 'artifact' }) }
            $result = Invoke-CmrDeploymentPreflight -Config $config -ArtifactsPath $artifacts -EnvironmentContext @{ EnvironmentId = '12345678-1234-1234-1234-1234567890ab' }
            ($result.Findings | Where-Object Id -eq 'cmr.appList.app').Status | Should -Be 'Blocked'
            @($result.Findings | Where-Object Id -eq 'cmr.governance.appCreation.app').Count | Should -Be 1
        }
        finally {
            if ($null -eq $savedConn) { Remove-Item -LiteralPath 'Env:\CMR_CONNECTION_REF_app' -ErrorAction SilentlyContinue } else { $env:CMR_CONNECTION_REF_app = $savedConn }
        }
    }

    It 'blocks disabled governance settings, missing targets and wrong connections and reports unassessable checks' {
        $artifacts = Join-Path $TestDrive 'preflight-blocked'
        New-CmrPreflightArtifact -ArtifactsPath $artifacts -Key 'app'
        $saved = [Environment]::GetEnvironmentVariable('CMR_CONNECTION_REF_app')
        try {
            [Environment]::SetEnvironmentVariable('CMR_CONNECTION_REF_app', '{"11111111-2222-3333-4444-555555555555":"connection-id"}')
            $environmentId = '12345678-1234-1234-1234-1234567890ab'
            Mock Get-CmrApiAppList { return @() }
            Mock Get-CmrPreflightGovernanceSetting { return [pscustomobject]@{ Status = 'Known'; Value = $false; Reason = '' } }
            Mock Get-CmrPreflightTargetConnection { return [pscustomobject]@{ Status = 'Known'; Reason = ''; Connection = @{ connectorId = 'other_connector'; status = 'Connected' } } }
            Mock Get-CmrPreflightRoleDefinition { return [pscustomobject]@{ Status = 'Known'; Names = @(); Reason = '' } }
            $config = @{
                requiresDataverse = $false
                cmrApps = @(@{ key = 'app'; deploymentMode = 'artifact'; roleAssignments = @(@{ role = 'MicrosoftAppReader'; principals = 'reader@example.com' }) })
            }
            $result = Invoke-CmrDeploymentPreflight -Config $config -ArtifactsPath $artifacts -EnvironmentContext @{ EnvironmentId = $environmentId }
            @($result.Findings | Where-Object Status -eq 'Blocked').Count | Should -BeGreaterThan 1
            ($result.Findings | Where-Object Id -like '*governance.externalArtifact*').Status | Should -Be 'Blocked'
            ($result.Findings | Where-Object Id -like '*role.MicrosoftAppReader*').Status | Should -Be 'Blocked'
            ($result.Findings | Where-Object Id -like '*connection.*').Status | Should -Be 'Blocked'
            ($result.Findings | Where-Object Id -like '*principals*').Status | Should -Be 'Unassessable'

            Mock Get-CmrPreflightGovernanceSetting { return [pscustomobject]@{ Status = 'Unassessable'; Value = $null; Reason = 'preview not available' } }
            Mock Get-CmrPreflightRoleDefinition { return [pscustomobject]@{ Status = 'Unassessable'; Names = @(); Reason = 'route unavailable' } }
            Mock Get-CmrPreflightTargetConnection { return [pscustomobject]@{ Status = 'Unassessable'; Reason = 'route unavailable'; Connection = $null } }
            Mock Get-CmrApiAppList { return @(@{ id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; displayName = 'Contacts (ALM4Dataverse)' }) }
            Mock Get-CmrTargetApp { return [pscustomobject]@{ AppId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' } }
            $unassessable = Invoke-CmrDeploymentPreflight -Config $config -ArtifactsPath $artifacts -EnvironmentContext @{ EnvironmentId = $environmentId }
            @($unassessable.Findings | Where-Object Status -eq 'Unassessable').Count | Should -BeGreaterThan 1
            @($unassessable.Findings | Where-Object Status -eq 'Blocked').Count | Should -Be 0
        }
        finally { [Environment]::SetEnvironmentVariable('CMR_CONNECTION_REF_app', $saved) }
    }

    It 'blocks cloud and deployment mode mismatches before API calls' {
        $artifacts = Join-Path $TestDrive 'preflight-offline-errors'
        New-CmrPreflightArtifact -ArtifactsPath $artifacts -Key 'app' -Cloud 'test' -DeploymentMode 'artifact'
        Mock Invoke-CmrApi { throw 'API should not be called.' }
        $result = Invoke-CmrDeploymentPreflight -Config @{ cmrApps = @(@{ key = 'app'; cloud = 'public' }) } -ArtifactsPath $artifacts -EnvironmentContext @{ EnvironmentId = '12345678-1234-1234-1234-1234567890ab' }
        @($result.Findings | Where-Object Status -eq 'Blocked').Count | Should -Be 1
    }

    It 'redacts emails and GUIDs in safe messages' {
        (ConvertTo-CmrSafeMessage -Message 'failed for alice@example.com and 11111111-2222-3333-4444-555555555555 at https://example.com bearer abc') |
            Should -Be 'failed for <EMAIL> and <GUID> at <URL> bearer <redacted>'
    }
}
