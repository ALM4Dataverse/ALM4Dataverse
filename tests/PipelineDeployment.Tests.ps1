[Diagnostics.CodeAnalysis.SuppressMessageAttribute(
    'PSAvoidGlobalVars',
    '',
    Justification = 'Pester mock scriptblocks need shared fixture state across isolated scopes.'
)]
param()

BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $script:deployScript = Join-Path $repoRoot 'pipelines/scripts/deploy.ps1'
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/cmr-apps.ps1')
    . (Join-Path $PSScriptRoot 'helpers/PesterMockHelpers.ps1')

    function Import-DataverseSolution {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($InFile, $Mode, $TimeoutSeconds, $EnvironmentVariables, $ConnectionReferences,
            [switch]$OverwriteUnmanagedCustomizations, [switch]$SkipIfSameVersion,
            [switch]$UseUpdateIfVersionMajorMinorMatches)
    }
    function Invoke-DataverseSolutionUpgrade {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($SolutionName, [switch]$IfExists)
    }
    function Get-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($TableName, $FilterValues, $Links, $Columns)
    }
    function Set-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($TableName, $Id, [Parameter(ValueFromPipeline = $true)]$InputObject, $MatchOn, $IgnoreProperties, $NoUpdateColumns, $FileDirectory,
            [switch]$NoCreate, [switch]$CreateOnly, [switch]$Upsert, [switch]$NoUpdate)

        process { }
        end { }
    }
    function Get-DataverseRecordsFolder {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($InputPath, [switch]$deletions)
    }
    function Remove-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty mock stub; Pester replaces the body and no Dataverse write occurs.')]
        [CmdletBinding()]
        param($TableName, [Parameter(ValueFromPipeline = $true)]$InputObject, $Id, $MatchOn, [switch]$IfExists)

        process { }
        end { }
    }
    function Set-DataverseOrganizationSettings {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [CmdletBinding(SupportsShouldProcess = $true)]
        param([switch]$OrgDbOrgSettings, $InputObject)

        $target = if ($OrgDbOrgSettings) { 'OrgDbOrgSettings' } else { 'organization' }
        $settingCount = @($InputObject.PSObject.Properties).Count
        $null = $PSCmdlet.ShouldProcess("$target ($settingCount settings)", "Update $target settings")
    }
    function Get-DataverseWhoAmI {}
    function Publish-DataverseCustomizations {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        param()
    }
    function Compress-DataverseSolutionFile {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($Path, $OutputPath, $PackageType)
    }
    function Invoke-DeploymentTestDotnet {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($Verb, $Operation)
    }
    function Invoke-DeploymentTestPac {
        $global:LASTEXITCODE = 0
    }

    function Get-DataverseConnection {
        [CmdletBinding()]
        param([switch]$GetDefault)
        return [pscustomobject]@{ IsReady = $true; GetDefault = $GetDefault }
    }
    function Clear-DataverseMetadataCache { [CmdletBinding()] param() }
    function Get-DataverseEntityMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [CmdletBinding()]
        param([switch]$ExcludeAttributes, [switch]$ExcludeRelationships, [switch]$ExcludePrivileges, [string]$EntityName)
    }
    function Get-DataverseAttributeMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [CmdletBinding()]
        param([string]$EntityName, [string]$AttributeName)
    }
    function Get-DataverseRelationshipMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [CmdletBinding()]
        param([string]$EntityName, [string]$RelationshipName)
    }
    function Get-DataverseOptionSetMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [CmdletBinding()]
        param([string]$EntityName, [string]$Name)
    }
    function Get-DataverseEntityKeyMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [CmdletBinding()]
        param([string]$EntityName, [string]$KeyName)
    }
    function Get-DataverseComponentDependency {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param([guid]$ObjectId, [int]$ComponentType, [switch]$RequiredBy, [switch]$Dependent)
    }
    function Get-DataverseSolutionFileComponent {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param([string]$SolutionFile, [switch]$IncludeSubcomponents)
    }
    function Get-DataverseSolutionComponent {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param([string]$SolutionName, [switch]$IncludeImpliedSubcomponents)
    }
    function Remove-DataverseSolutionComponent {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$SolutionName, [guid]$ComponentId, [int]$ComponentType, [switch]$IfExists)
    }
    function Remove-DataverseEntityMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$EntityName)
    }
    function Remove-DataverseAttributeMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$EntityName, [string]$AttributeName)
    }
    function Remove-DataverseRelationshipMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$SchemaName)
    }
    function Remove-DataverseOptionSetMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$Name, [switch]$IfExists)
    }
    function Remove-DataverseEntityKeyMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'Empty mock stub; no state changes occur.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'External Dataverse cmdlet name required by the mock contract.')]
        [CmdletBinding(SupportsShouldProcess)]
        param([string]$EntityName, [string]$KeyName)
    }
    function Connect-PnPOnline {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param(
            [string]$Url,
            [string]$ClientId,
            [string]$Tenant,
            [switch]$FederatedIdentity,
            [switch]$AzureADWorkloadIdentity
        )
    }
    function Invoke-PnPSiteTemplate {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param([string]$Path, [switch]$ClearSubScopes, [switch]$Handlers)
    }

    # Settings is literal solution-entry syntax, allowing missing/null/false keys to remain distinct.
    # Keep BUILD in-runspace; default fixtures skip claims, with IMPORT testing its skip switch.
    function Write-DeploymentConfig {
        param(
            [string]$Settings = '',
            [bool]$VersionCollisionGuard = $false,
            [bool]$UsePackageDeployer = $false
        )
        $versionCollisionGuardLiteral = if ($VersionCollisionGuard) { '$true' } else { '$false' }
        $packageDeployerLine = if ($UsePackageDeployer) { "    usePackageDeployer = `$true" } else { '' }
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @"
@{
    solutions = @(@{ name = 'Example'; $Settings })
    build = @{ parallel = `$false; versionCollisionGuard = $versionCollisionGuardLiteral }
$packageDeployerLine
    hooks = @{}
}
"@
    }
}

Describe 'Deployment options' {
    BeforeEach {
        # Pester 6 fails an unmatched filtered mock instead of calling the real command, so
        # capture those commands and let catch-alls delegate unlisted calls.
        $null = Get-PesterRealCommand -Name Get-Command
        $null = Get-PesterRealCommand -Name Copy-Item
        Mock Get-Command { Invoke-PesterRealCommand -Name Get-Command -Parameters $PesterBoundParameters }
        Mock Copy-Item { Invoke-PesterRealCommand -Name Copy-Item -Parameters $PesterBoundParameters }
        $script:savedDefaultUpn = $env:DATAVERSESERVICEACCOUNTUPN
        $script:savedCustomUpn = $env:CUSTOMUPN
        $env:DATAVERSESERVICEACCOUNTUPN = 'default@example.com'
        $env:CUSTOMUPN = 'custom@example.com'
        Mock Import-DataverseSolution {}
        Mock Invoke-DataverseSolutionUpgrade {}
        Mock Publish-DataverseCustomizations {}
        Mock Update-SolutionCodeAppPackage {}
        Mock Get-DataverseRecord {
            if ($TableName -eq 'systemuser') {
                return @{ fullname = 'Service Account'; Id = 'user-id' }
            }
            return @()
        }
    }

    AfterEach {
        $env:DATAVERSESERVICEACCOUNTUPN = $script:savedDefaultUpn
        $env:CUSTOMUPN = $script:savedCustomUpn
    }

    It 'rejects SharePoint PnP sets without templates before deployment side effects' {
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'sharepoint/pnp-empty') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    sharepointpnp = @{
        sets = @(@{ name = 'empty'; path = 'sharepoint/pnp-empty' })
    }
}
'@
        Mock Invoke-Hook {}

        { & $script:deployScript -ArtifactsPath $TestDrive } |
            Should -Throw "*SharePoint PnP set 'empty' contains no top-level XML template files*"

        Should -Invoke Import-DataverseSolution -Times 0 -Exactly
        Should -Invoke Invoke-Hook -Times 0 -Exactly
    }

    It 'checks PnP.PowerShell before deployment side effects' {
        $setPath = Join-Path $TestDrive 'sharepoint/pnp'
        New-Item -ItemType Directory -Path $setPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $setPath 'site.xml') -Value '<pnp:ProvisioningTemplate />'
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    sharepointpnp = @{
        sets = @(@{ name = 'site'; path = 'sharepoint/pnp' })
    }
}
'@
        $previousSiteUrl = [Environment]::GetEnvironmentVariable('SHAREPOINT_SITE_URL')
        [Environment]::SetEnvironmentVariable('SHAREPOINT_SITE_URL', 'https://contoso.sharepoint.com/sites/core')
        Mock Get-Module { $null } -ParameterFilter { $Name -eq 'PnP.PowerShell' }
        Mock Invoke-Hook {}

        try {
            { & $script:deployScript -ArtifactsPath $TestDrive } |
                Should -Throw '*PnP.PowerShell 3.4.0 or later is required*'
        }
        finally {
            [Environment]::SetEnvironmentVariable('SHAREPOINT_SITE_URL', $previousSiteUrl)
        }

        Should -Invoke Import-DataverseSolution -Times 0 -Exactly
        Should -Invoke Invoke-Hook -Times 0 -Exactly
    }

    It 'checks PnP federation configuration before deployment side effects' {
        $setPath = Join-Path $TestDrive 'sharepoint/pnp-auth'
        New-Item -ItemType Directory -Path $setPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $setPath 'site.xml') -Value '<pnp:ProvisioningTemplate />'
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    sharepointpnp = @{
        sets = @(@{ name = 'site'; path = 'sharepoint/pnp-auth' })
    }
}
'@
        $tokenPath = Join-Path $TestDrive 'pnp-token'
        Set-Content -LiteralPath $tokenPath -Value 'test-token'
        $pnpEnvironmentNames = @(
            'SHAREPOINT_SITE_URL'
            'AZURE_FEDERATED_TOKEN_FILE'
            'AZURE_CLIENT_ID'
            'AZURE_TENANT_ID'
            'AZURE_AUTHORITY_HOST'
            'ACTIONS_ID_TOKEN_REQUEST_URL'
            'ACTIONS_ID_TOKEN_REQUEST_TOKEN'
            'SYSTEM_OIDCREQUESTURI'
            'SYSTEM_ACCESSTOKEN'
            'AZURESUBSCRIPTION_SERVICE_CONNECTION_ID'
            'AZURESUBSCRIPTION_CLIENT_ID'
            'AZURESUBSCRIPTION_TENANT_ID'
        )
        $previousPnpEnvironment = @{}
        foreach ($name in $pnpEnvironmentNames) {
            $previousPnpEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        [Environment]::SetEnvironmentVariable('SHAREPOINT_SITE_URL', 'https://contoso.sharepoint.com/sites/core')
        [Environment]::SetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE', $tokenPath)
        [Environment]::SetEnvironmentVariable('AZURE_CLIENT_ID', 'client-id')
        [Environment]::SetEnvironmentVariable('AZURE_TENANT_ID', 'tenant-id')
        Mock Get-Module { [pscustomobject]@{ Version = [version]'3.4.0' } } -ParameterFilter {
            $Name -eq 'PnP.PowerShell'
        }
        Mock Get-Command {
            [pscustomobject]@{ Parameters = @{ FederatedIdentity = $null; AzureADWorkloadIdentity = $null } }
        } -ParameterFilter {
            $Name -in @('Connect-PnPOnline', 'Invoke-PnPSiteTemplate')
        }
        Mock Invoke-Hook {}

        try {
            { & $script:deployScript -ArtifactsPath $TestDrive } |
                Should -Throw '*AZURE_AUTHORITY_HOST*'
        }
        finally {
            foreach ($name in $pnpEnvironmentNames) {
                [Environment]::SetEnvironmentVariable($name, $previousPnpEnvironment[$name])
            }
        }

        Should -Invoke Import-DataverseSolution -Times 0 -Exactly
        Should -Invoke Invoke-Hook -Times 0 -Exactly
    }

    It 'deploys Dataverse-independent hooks and SharePoint PnP without Dataverse' {
        $eventLogPath = Join-Path $TestDrive 'deploy-independent-events.txt'
        $hookDirectory = Join-Path $TestDrive 'independent-hooks'
        $setPath = Join-Path $TestDrive 'sharepoint/pnp-independent'
        New-Item -ItemType Directory -Path $hookDirectory, $setPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $setPath 'site.xml') -Value '<pnp:ProvisioningTemplate />'
        $hookScripts = @{
            pre  = "param(`$Context); Add-Content -LiteralPath `$env:ALM4DATAVERSE_TEST_EVENT_LOG -Value 'preDeploy'"
            data = "param(`$Context); Add-Content -LiteralPath `$env:ALM4DATAVERSE_TEST_EVENT_LOG -Value 'dataMigrations'"
            post = "param(`$Context); Add-Content -LiteralPath `$env:ALM4DATAVERSE_TEST_EVENT_LOG -Value 'postDeploy'"
            marked = "param(`$Context); Add-Content -LiteralPath `$env:ALM4DATAVERSE_TEST_EVENT_LOG -Value 'marked'"
        }
        foreach ($scriptName in $hookScripts.Keys) {
            Set-Content -LiteralPath (Join-Path $hookDirectory "$scriptName.ps1") -Value $hookScripts[$scriptName]
        }
        $prePath = (Join-Path $hookDirectory 'pre.ps1').Replace("'", "''")
        $dataPath = (Join-Path $hookDirectory 'data.ps1').Replace("'", "''")
        $postPath = (Join-Path $hookDirectory 'post.ps1').Replace("'", "''")
        $markedPath = (Join-Path $hookDirectory 'marked.ps1').Replace("'", "''")
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @"
@{
    requiresDataverse = `$false
    cmrApps = @()
    sharepointpnp = @{
        sets = @(@{ name = 'independent'; path = 'sharepoint/pnp-independent' })
    }
    hooks = @{
        preDeploy = @('$prePath', @{ path = '$markedPath'; skipWhenDataverseDisabled = `$true })
        dataMigrations = '$dataPath'
        postDeploy = '$postPath'
    }
}
"@
        $pnpTokenPath = Join-Path $TestDrive 'pnp-deploy-token'
        Set-Content -LiteralPath $pnpTokenPath -Value 'test-token'
        $pnpEnvironmentNames = @(
            'SHAREPOINT_SITE_URL'
            'ALM4DATAVERSE_TEST_EVENT_LOG'
            'AZURE_FEDERATED_TOKEN_FILE'
            'AZURE_CLIENT_ID'
            'AZURE_TENANT_ID'
            'AZURE_AUTHORITY_HOST'
            'ACTIONS_ID_TOKEN_REQUEST_URL'
            'ACTIONS_ID_TOKEN_REQUEST_TOKEN'
            'SYSTEM_OIDCREQUESTURI'
            'SYSTEM_ACCESSTOKEN'
            'AZURESUBSCRIPTION_SERVICE_CONNECTION_ID'
            'AZURESUBSCRIPTION_CLIENT_ID'
            'AZURESUBSCRIPTION_TENANT_ID'
        )
        $previousPnpEnvironment = @{}
        foreach ($name in $pnpEnvironmentNames) {
            $previousPnpEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        [Environment]::SetEnvironmentVariable('SHAREPOINT_SITE_URL', 'https://contoso.sharepoint.com/sites/core')
        [Environment]::SetEnvironmentVariable('ALM4DATAVERSE_TEST_EVENT_LOG', $eventLogPath)
        [Environment]::SetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE', $pnpTokenPath)
        [Environment]::SetEnvironmentVariable('AZURE_CLIENT_ID', 'client-id')
        [Environment]::SetEnvironmentVariable('AZURE_TENANT_ID', 'tenant-id')
        [Environment]::SetEnvironmentVariable('AZURE_AUTHORITY_HOST', 'https://login.microsoftonline.com/')
        Mock Get-Module { [pscustomobject]@{ Version = [version]'3.4.0' } } -ParameterFilter { $Name -eq 'PnP.PowerShell' }
        Mock Connect-PnPOnline {}
        Mock Invoke-PnPSiteTemplate {
            Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_EVENT_LOG -Value 'pnpDeploy'
        }
        Mock Get-DataverseConnection { throw 'Dataverse should not be requested.' }
        try {
            & $script:deployScript -ArtifactsPath $TestDrive
        }
        finally {
            foreach ($name in $pnpEnvironmentNames) {
                [Environment]::SetEnvironmentVariable($name, $previousPnpEnvironment[$name])
            }
        }

        @(Get-Content -LiteralPath $eventLogPath) | Should -Be @('preDeploy', 'dataMigrations', 'pnpDeploy', 'postDeploy')
        Should -Invoke Import-DataverseSolution -Times 0 -Exactly
        Should -Invoke Get-DataverseConnection -Times 0 -Exactly
    }

    It 'applies static and dynamic organization settings in pre- and post-deployment order' {
        $eventLogPath = Join-Path $TestDrive 'deployment-events.jsonl'
        $savedEventLogPath = $env:ALM4DATAVERSE_TEST_EVENT_LOG
        $env:ALM4DATAVERSE_TEST_EVENT_LOG = $eventLogPath
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    organizationSettings = @{
        IsCustomControlsInCanvasAppsEnabled = $true
        ComputedStage = { param($Context) $Context.HookType }
    }
    orgDbOrgSettings = @{
        IsLockdownOfUnmanagedCustomizationEnabled = $false
    }
    powerPlatformSettings = @{
        PowerApps_AllowCodeApps = $true
        ComputedEnvironmentId = { param($Context) $Context.EnvironmentId }
    }
    postDeployOrganizationSettings = @{
        ComputedStage = { param($Context) $Context.HookType }
    }
    postDeployOrgDbOrgSettings = @{
        IsLockdownOfUnmanagedCustomizationEnabled = $true
    }
    postDeployPowerPlatformSettings = @{
        PowerApps_AllowCodeApps = $false
    }
    hooks = @{
        preDeploy = @('scripts/preDeploy.ps1')
        dataMigrations = @('scripts/dataMigrations.ps1')
        postDeploy = @('scripts/postDeploy.ps1')
    }
}
'@
        Mock Set-DataverseOrganizationSettings {
            $target = if ($OrgDbOrgSettings) { 'orgdb' } else { 'organization' }
            $loggedEvent = [pscustomobject]@{
                Kind = 'settings'
                Target = $target
                Values = $InputObject
            }
            Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_EVENT_LOG -Value ($loggedEvent | ConvertTo-Json -Compress)
        }
        Mock Invoke-Hook {
            $loggedEvent = [pscustomobject]@{ Kind = 'hook'; Target = $HookType }
            Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_EVENT_LOG -Value ($loggedEvent | ConvertTo-Json -Compress)
        }
        Mock Import-DataverseSolution {
            Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_EVENT_LOG -Value '{"Kind":"import"}'
        }
        Mock Publish-DataverseCustomizations {
            Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_EVENT_LOG -Value '{"Kind":"publish"}'
        }
        Mock Get-DataverseWhoAmI { [pscustomobject]@{ OrganizationId = 'org-id' } }
        Mock Invoke-RestMethod {
            if ($Uri -like 'https://login.microsoftonline.com/*') {
                $loggedEvent = [pscustomobject]@{ Kind = 'auth' }
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_EVENT_LOG -Value ($loggedEvent | ConvertTo-Json -Compress)
                return [pscustomobject]@{ access_token = 'fake-power-platform-token' }
            }
            if ($Method -eq 'Get') {
                $loggedEvent = [pscustomobject]@{ Kind = 'resolve' }
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_EVENT_LOG -Value ($loggedEvent | ConvertTo-Json -Compress)
                return [pscustomobject]@{
                    value = @([pscustomobject]@{ id = 'environment-id'; dataverseId = 'org-id' })
                }
            }

            $loggedEvent = [pscustomobject]@{
                Kind = 'settings'
                Target = 'powerplatform'
                Values = ConvertFrom-Json -InputObject $Body
                Uri = $Uri
                Authorization = $Headers.Authorization
            }
            Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_EVENT_LOG -Value ($loggedEvent | ConvertTo-Json -Compress)
        }

        $savedApiClientId = $env:AZURE_CLIENT_ID
        $savedApiTenantId = $env:AZURE_TENANT_ID
        $savedApiClientSecret = $env:AZURE_CLIENT_SECRET
        $env:AZURE_CLIENT_ID = 'client-id'
        $env:AZURE_TENANT_ID = 'tenant-id'
        $env:AZURE_CLIENT_SECRET = 'client-secret'

        try {
            & $script:deployScript -ArtifactsPath $TestDrive
            $events = @(Get-Content -LiteralPath $eventLogPath | ForEach-Object { ConvertFrom-Json $_ })
        }
        finally {
            $env:ALM4DATAVERSE_TEST_EVENT_LOG = $savedEventLogPath
            $env:AZURE_CLIENT_ID = $savedApiClientId
            $env:AZURE_TENANT_ID = $savedApiTenantId
            $env:AZURE_CLIENT_SECRET = $savedApiClientSecret
        }

        $eventNames = foreach ($loggedEvent in $events) {
            switch ($loggedEvent.Kind) {
                'settings' { "settings:$($loggedEvent.Target)" }
                'hook' { "hook:$($loggedEvent.Target)" }
                default { $loggedEvent.Kind }
            }
        }
        ($eventNames -join ',') | Should -Be 'settings:organization,settings:orgdb,auth,resolve,settings:powerplatform,hook:preDeploy,import,hook:dataMigrations,publish,hook:postDeploy,settings:organization,settings:orgdb,auth,settings:powerplatform'
        $settingEvents = @($events | Where-Object Kind -eq 'settings' | Where-Object Target -ne 'powerplatform')
        $settingEvents.Count | Should -Be 4
        $settingEvents[0].Values.iscustomcontrolsincanvasappsenabled | Should -BeTrue
        $settingEvents[0].Values.computedstage | Should -Be 'preDeploy'
        $settingEvents[1].Target | Should -Be 'orgdb'
        $settingEvents[1].Values.IsLockdownOfUnmanagedCustomizationEnabled | Should -BeFalse
        $settingEvents[2].Values.computedstage | Should -Be 'postDeploy'
        $settingEvents[3].Target | Should -Be 'orgdb'
        $settingEvents[3].Values.IsLockdownOfUnmanagedCustomizationEnabled | Should -BeTrue
        $powerPlatformEvents = @($events | Where-Object { $_.Kind -eq 'settings' -and $_.Target -eq 'powerplatform' })
        $powerPlatformEvents.Count | Should -Be 2
        $powerPlatformEvents[0].Values.PowerApps_AllowCodeApps | Should -BeTrue
        $powerPlatformEvents[0].Values.ComputedEnvironmentId | Should -Be 'environment-id'
        $powerPlatformEvents[0].Uri | Should -Be 'https://api.powerplatform.com/environmentmanagement/environments/environment-id/settings?api-version=2024-10-01'
        $powerPlatformEvents[0].Authorization | Should -Be 'Bearer fake-power-platform-token'
        $powerPlatformEvents[1].Values.PowerApps_AllowCodeApps | Should -BeFalse
        Should -Invoke Get-DataverseWhoAmI -Times 1 -Exactly
        Should -Invoke Invoke-RestMethod -Times 5 -Exactly
    }

    It 'uses managed packages when deployUnmanaged is <Label>' -ForEach @(
        @{ Label = 'missing'; Settings = '' }
        @{ Label = 'false'; Settings = 'deployUnmanaged = $false' }
        @{ Label = 'null'; Settings = 'deployUnmanaged = $null' }
    ) {
        Write-DeploymentConfig -Settings $Settings
        & $script:deployScript -ArtifactsPath $TestDrive
        Should -Invoke Import-DataverseSolution -Times 1 -Exactly -ParameterFilter {
            $InFile -like '*Example_managed.zip' -and $Mode -eq 'Auto'
        }
    }

    It 'honors per-solution unmanaged deployment without upgrade behavior' {
        Write-DeploymentConfig -Settings 'deployUnmanaged = $true'
        & $script:deployScript -ArtifactsPath $TestDrive
        Should -Invoke Import-DataverseSolution -Times 1 -Exactly -ParameterFilter {
            $InFile -like '*Example.zip' -and $Mode -eq 'NoUpgrade' -and
            -not $OverwriteUnmanagedCustomizations -and -not $UseUpdateIfVersionMajorMinorMatches
        }
        Should -Invoke Invoke-DataverseSolutionUpgrade -Times 0 -Exactly
    }

    It 'uses unmanaged packages for the import switch' {
        Write-DeploymentConfig
        & $script:deployScript -ArtifactsPath $TestDrive -UseUnmanagedSolutions
        Should -Invoke Import-DataverseSolution -Times 1 -Exactly -ParameterFilter {
            $InFile -like '*Example.zip' -and $Mode -eq 'NoUpgrade'
        }
        Should -Invoke Invoke-DataverseSolutionUpgrade -Times 0 -Exactly
    }

    It 'repairs legacy agent attachment packages before import unless the workaround is disabled' -ForEach @(
        @{ Enabled = $true }
        @{ Enabled = $false }
    ) {
        $enabledLiteral = if ($Enabled) { '$true' } else { '$false' }
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @"
@{
    solutions = @(@{ name = 'Example' })
    hooks = @{}
    workarounds = @{ agentFileAttachmentPaths = $enabledLiteral }
}
"@
        $solutionsPath = Join-Path $TestDrive 'solutions'
        New-Item -ItemType Directory -Path $solutionsPath -Force | Out-Null
        $packagePath = Join-Path $solutionsPath 'Example_managed.zip'
        if (Test-Path -LiteralPath $packagePath) { Remove-Item -LiteralPath $packagePath -Force }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [System.IO.Compression.ZipFile]::Open($packagePath, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entries = @{
                'botcomponents/comp/botcomponent.xml' = '<botcomponent><filedata>references%2FOrders%2C%20Subscriptions%20%231.md</filedata></botcomponent>'
                'botcomponents/comp/filedata/references/Orders, Subscriptions #1.md' = 'attachment'
            }
            foreach ($entryData in $entries.GetEnumerator()) {
                $entry = $archive.CreateEntry($entryData.Key)
                $writer = [System.IO.StreamWriter]::new($entry.Open())
                try { $writer.Write($entryData.Value) } finally { $writer.Dispose() }
            }
        }
        finally { $archive.Dispose() }

        try {
            & $script:deployScript -ArtifactsPath $TestDrive

            $archive = [System.IO.Compression.ZipFile]::OpenRead($packagePath)
            try { $entryNames = @($archive.Entries | ForEach-Object FullName) } finally { $archive.Dispose() }
            if ($Enabled) {
                $entryNames | Should -Contain 'botcomponents/comp/filedata/references%2FOrders%2C%20Subscriptions%20%231.md'
                $entryNames | Should -Not -Contain 'botcomponents/comp/filedata/references/Orders, Subscriptions #1.md'
            }
            else {
                $entryNames | Should -Contain 'botcomponents/comp/filedata/references/Orders, Subscriptions #1.md'
                $entryNames | Should -Not -Contain 'botcomponents/comp/filedata/references%2FOrders%2C%20Subscriptions%20%231.md'
            }
            Should -Invoke Import-DataverseSolution -Times 1 -Exactly
        }
        finally {
            Remove-Item -LiteralPath $packagePath -Force -ErrorAction SilentlyContinue
        }
    }

    It 'fails ambiguous package repair before deployment hooks or imports' {
        $hookDirectory = Join-Path $TestDrive 'hooks'
        New-Item -ItemType Directory -Path $hookDirectory -Force | Out-Null
        $hookPath = Join-Path $hookDirectory 'pre.ps1'
        Set-Content -LiteralPath $hookPath -Value 'param($Context); Set-Content -LiteralPath (Join-Path $Context.ArtifactsPath "hook-ran.txt") -Value ran'
        $configHookPath = 'hooks/pre.ps1'
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @"
@{
    solutions = @(@{ name = 'Example' })
    hooks = @{ preDeploy = @('$configHookPath') }
    workarounds = @{ agentFileAttachmentPaths = `$true }
}
"@
        $solutionsPath = Join-Path $TestDrive 'solutions'
        New-Item -ItemType Directory -Path $solutionsPath -Force | Out-Null
        $packagePath = Join-Path $solutionsPath 'Example_managed.zip'
        if (Test-Path -LiteralPath $packagePath) { Remove-Item -LiteralPath $packagePath -Force }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [System.IO.Compression.ZipFile]::Open($packagePath, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entries = @{
                'botcomponents/comp/botcomponent.xml' = '<botcomponent><filedata>Report%20%231.md</filedata></botcomponent>'
                'botcomponents/comp/filedata/Report%20%231.md' = 'encoded'
                'botcomponents/comp/filedata/Report #1.md' = 'decoded'
            }
            foreach ($entryData in $entries.GetEnumerator()) {
                $entry = $archive.CreateEntry($entryData.Key)
                $writer = [System.IO.StreamWriter]::new($entry.Open())
                try { $writer.Write($entryData.Value) } finally { $writer.Dispose() }
            }
        }
        finally { $archive.Dispose() }

        try {
            { & $script:deployScript -ArtifactsPath $TestDrive } | Should -Throw '*already exists*'
            Test-Path -LiteralPath (Join-Path $TestDrive 'hook-ran.txt') | Should -BeFalse
            Should -Invoke Import-DataverseSolution -Times 0 -Exactly
        }
        finally {
            Remove-Item -LiteralPath $packagePath -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath (Join-Path $TestDrive 'hook-ran.txt') -Force -ErrorAction SilentlyContinue
        }
    }

    It 'applies JSON-only and conflicting connection-reference values with JSON precedence' {
        $savedEnvironment = @{}
        foreach ($name in @('DataverseConnRef_contoso_jsononly', 'DataverseConnRef_contoso_conflict', 'DATAVERSE_CONNECTION_REFS', 'DATAVERSE_CONN_REFS')) {
            $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
            Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
        }
        try {
            Write-DeploymentConfig
            [Environment]::SetEnvironmentVariable('DataverseConnRef_contoso_conflict', 'prefixed-connection-id', 'Process')
            $env:DATAVERSE_CONNECTION_REFS = '{"contoso_jsononly":"json-only-connection-id","contoso_conflict":"json-winning-connection-id"}'
            Mock Get-DataverseRecord {
                if ($TableName -eq 'connectionreference') {
                    return @(
                        [pscustomobject]@{ connectionreferencelogicalname = 'contoso_jsononly'; connectionid = 'json-only-connection-id' }
                        [pscustomobject]@{ connectionreferencelogicalname = 'contoso_conflict'; connectionid = 'json-winning-connection-id' }
                    )
                }
                if ($TableName -eq 'systemuser') { return @{ fullname = 'Service Account'; Id = 'user-id' } }
                return @()
            }

            & $script:deployScript -ArtifactsPath $TestDrive

            Should -Invoke Import-DataverseSolution -Times 1 -Exactly -ParameterFilter {
                $ConnectionReferences['contoso_jsononly'] -eq 'json-only-connection-id' -and
                $ConnectionReferences['contoso_conflict'] -eq 'json-winning-connection-id'
            }
        }
        finally {
            foreach ($name in $savedEnvironment.Keys) {
                if ($null -eq $savedEnvironment[$name]) {
                    Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
                }
                else {
                    [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
                }
            }
        }
    }

    It 'keeps resolved infrastructure module parameters out of hook context and default logs' {
        $hookPath = Join-Path $TestDrive 'capture-context.ps1'
        $contextPath = Join-Path $TestDrive 'hook-context.json'
        $savedHookContextPath = $env:ALM4DATAVERSE_TEST_HOOK_CONTEXT
        $env:ALM4DATAVERSE_TEST_HOOK_CONTEXT = $contextPath
        $savedModuleEnvironment = @{}
        foreach ($name in @('ALM4DATAVERSE_TEST_MODULE_SUB', 'ALM4DATAVERSE_TEST_MODULE_RG', 'ALM4DATAVERSE_TEST_MODULE_SECRET')) {
            $savedModuleEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }
        [Environment]::SetEnvironmentVariable('ALM4DATAVERSE_TEST_MODULE_SUB', 'resolved-subscription', 'Process')
        [Environment]::SetEnvironmentVariable('ALM4DATAVERSE_TEST_MODULE_RG', 'resolved-resource-group', 'Process')
        [Environment]::SetEnvironmentVariable('ALM4DATAVERSE_TEST_MODULE_SECRET', 'resolved-super-secret', 'Process')
        Set-Content -LiteralPath $hookPath -Value @'
param([hashtable]$Context)
$Context.Config | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $env:ALM4DATAVERSE_TEST_HOOK_CONTEXT
'@
        $escapedHookPath = $hookPath.Replace("'", "''")
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @"
@{
    solutions = @(@{ name = 'Example' })
    build = @{ parallel = `$false; versionCollisionGuard = `$false }
    hooks = @{ preDeploy = @('$escapedHookPath') }
    modules = @(
        @{
            name = 'infrastructure'
            type = 'bicep'
            path = 'infrastructure/main.bicep'
            scope = @{ type = 'resourceGroup'; subscriptionId = 'ALM4DATAVERSE_TEST_MODULE_SUB'; resourceGroup = 'ALM4DATAVERSE_TEST_MODULE_RG' }
            parameters = @{ secretValue = 'ALM4DATAVERSE_TEST_MODULE_SECRET' }
        }
    )
}
"@
        Mock Invoke-AlmInfrastructureModule {}
        try {
            $output = @(& $script:deployScript -ArtifactsPath $TestDrive 6>&1)
            $outputText = $output | Out-String
            $hookContext = Get-Content -LiteralPath $contextPath -Raw
            $hookContext | Should -Match 'ALM4DATAVERSE_TEST_MODULE_SECRET'
            $hookContext | Should -Not -Match 'resolved-super-secret|resolved-subscription|resolved-resource-group'
            $outputText | Should -Not -Match 'resolved-super-secret|resolved-subscription|resolved-resource-group'
            Should -Invoke Invoke-AlmInfrastructureModule -Times 1 -Exactly -ParameterFilter {
                $Modules[0].Parameters.secretValue -eq 'resolved-super-secret' -and
                $Modules[0].Scope.subscriptionId -eq 'resolved-subscription'
            }
        }
        finally {
            if ($null -eq $savedHookContextPath) { Remove-Item Env:ALM4DATAVERSE_TEST_HOOK_CONTEXT -ErrorAction SilentlyContinue }
            else { $env:ALM4DATAVERSE_TEST_HOOK_CONTEXT = $savedHookContextPath }
            foreach ($name in $savedModuleEnvironment.Keys) {
                if ($null -eq $savedModuleEnvironment[$name]) {
                    Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
                }
                else {
                    [Environment]::SetEnvironmentVariable($name, $savedModuleEnvironment[$name], 'Process')
                }
            }
        }
    }

    It 'patches configured code apps into solution packages before importing by default' {
        $codeAppPath = Join-Path $TestDrive 'apps/Portal'
        New-Item -ItemType Directory -Path $codeAppPath -Force | Out-Null
        Write-DeploymentConfig -Settings "codeApps = @('apps/Portal')"
        Mock Update-SolutionCodeAppPackage {}
        Mock Import-DataverseSolution {
            Should -Invoke Update-SolutionCodeAppPackage -Times 1 -Exactly -ParameterFilter {
                $SolutionName -eq 'Example'
            }
        }
        Mock Invoke-DeploymentTestPac {}

        & $script:deployScript -ArtifactsPath $TestDrive

        Should -Invoke Update-SolutionCodeAppPackage -Times 1 -Exactly -ParameterFilter {
            $SolutionName -eq 'Example' -and $SolutionFile -like '*Example_managed.zip'
        }
        Should -Invoke Invoke-DeploymentTestPac -Times 0 -Exactly
    }

    It 'fails before importing when a configured code app is absent from the solution package' {
        $codeAppPath = Join-Path $TestDrive 'apps/Portal'
        New-Item -ItemType Directory -Path $codeAppPath -Force | Out-Null
        Write-DeploymentConfig -Settings "codeApps = @('apps/Portal')"
        Mock Update-SolutionCodeAppPackage { throw "Configured app is not present" }
        $savedTimingFile = $env:ALM_TIMING_FILE
        $timingFile = Join-Path $TestDrive "deployment-timings-$([guid]::NewGuid().ToString('N')).json"
        $env:ALM_TIMING_FILE = $timingFile
        try {
            { & $script:deployScript -ArtifactsPath $TestDrive } |
                Should -Throw '*not present*'
        }
        finally {
            $env:ALM_TIMING_FILE = $savedTimingFile
        }
        Should -Invoke Import-DataverseSolution -Times 0 -Exactly
        $timings = Get-Content -LiteralPath $timingFile -Raw | ConvertFrom-Json
        $entries = @($timings.entries)
        @($entries | Where-Object { $_.name -eq 'Prepare Code App solution packages' -and $_.status -eq 'Failed' }).Count | Should -Be 1
        @($entries | Where-Object { $_.name -eq 'Deployment' -and $_.status -eq 'Failed' }).Count | Should -Be 1
    }

    It 'pushes configured code apps with PAC when explicitly selected' {
        $codeAppPath = Join-Path $TestDrive 'apps/Portal'
        New-Item -ItemType Directory -Path $codeAppPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeAppPath 'power.config.json') -Value '{}'
        Write-DeploymentConfig -Settings "codeApps = @('apps/Portal'); codeAppPublishMethod = 'pac'"
        $savedDataverseUrl = $env:DATAVERSE_URL
        $env:DATAVERSE_URL = 'https://example.crm.dynamics.com'
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-DeploymentTestPac' } } -ParameterFilter { $Name -eq 'pac' }
        Mock Invoke-DeploymentTestPac { $global:LASTEXITCODE = 0 }

        try {
            & $script:deployScript -ArtifactsPath $TestDrive

            Should -Invoke Invoke-DeploymentTestPac -Times 1 -Exactly -ParameterFilter {
                $args -contains 'code' -and
                $args -contains 'push' -and
                $args -contains '--environment' -and
                $args -contains 'https://example.crm.dynamics.com' -and
                $args -contains '--solutionName' -and
                $args -contains 'Example'
            }
            Should -Invoke Update-SolutionCodeAppPackage -Times 0 -Exactly
        }
        finally {
            $env:DATAVERSE_URL = $savedDataverseUrl
        }
    }

    It 'fails PAC code app pushes when the target environment URL is missing' {
        $codeAppPath = Join-Path $TestDrive 'apps/Portal'
        New-Item -ItemType Directory -Path $codeAppPath -Force | Out-Null
        Write-DeploymentConfig -Settings "codeApps = @('apps/Portal'); codeAppPublishMethod = 'pac'"
        $savedDataverseUrl = $env:DATAVERSE_URL
        Remove-Item Env:DATAVERSE_URL -ErrorAction SilentlyContinue

        try {
            { & $script:deployScript -ArtifactsPath $TestDrive } |
                Should -Throw '*DATAVERSE_URL is required*'
        }
        finally {
            $env:DATAVERSE_URL = $savedDataverseUrl
        }
    }

    It 'fails and includes PAC output when its API request fails despite a zero exit code' {
        $codeAppPath = Join-Path $TestDrive 'apps/Portal'
        New-Item -ItemType Directory -Path $codeAppPath -Force | Out-Null
        Write-DeploymentConfig -Settings "codeApps = @('apps/Portal'); codeAppPublishMethod = 'pac'"
        $savedDataverseUrl = $env:DATAVERSE_URL
        $env:DATAVERSE_URL = 'https://example.crm.dynamics.com'
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-DeploymentTestPac' } } -ParameterFilter { $Name -eq 'pac' }
        Mock Invoke-DeploymentTestPac {
            $global:LASTEXITCODE = 0
            'HTTP error status: 403 for POST https://example.environment.api.powerplatform.com/powerapps/apps?api-version=1: Forbidden'
        }

        try {
            { & $script:deployScript -ArtifactsPath $TestDrive } |
                Should -Throw '*HTTP error status: 403*'
        }
        finally {
            $env:DATAVERSE_URL = $savedDataverseUrl
        }
    }

    It 'selects package and service-account defaults for <Label>' -ForEach @(
        @{ Label = 'missing keys'; Settings = ''; Unmanaged = $false; Package = 'Example_managed.zip'; Upn = 'default@example.com' }
        @{ Label = 'per-solution overrides'; Settings = "deployUnmanaged = `$true; serviceAccountUpnConfigKey = 'CustomUpn'"; Unmanaged = $false; Package = 'Example.zip'; Upn = 'custom@example.com' }
        @{ Label = 'false and empty keys'; Settings = "deployUnmanaged = `$false; serviceAccountUpnConfigKey = ''"; Unmanaged = $false; Package = 'Example_managed.zip'; Upn = 'default@example.com' }
        @{ Label = 'null keys'; Settings = 'deployUnmanaged = $null; serviceAccountUpnConfigKey = $null'; Unmanaged = $false; Package = 'Example_managed.zip'; Upn = 'default@example.com' }
        @{ Label = 'IMPORT overriding managed preference'; Settings = "deployUnmanaged = `$false; serviceAccountUpnConfigKey = 'CustomUpn'"; Unmanaged = $true; Package = 'Example.zip'; Upn = 'custom@example.com' }
        @{ Label = 'IMPORT with missing keys'; Settings = ''; Unmanaged = $true; Package = 'Example.zip'; Upn = 'default@example.com' }
    ) {
        Set-StrictMode -Version Latest
        Write-DeploymentConfig -Settings $Settings
        & $script:deployScript -ArtifactsPath $TestDrive -UseUnmanagedSolutions:$Unmanaged
        Should -Invoke Import-DataverseSolution -Times 1 -Exactly -ParameterFilter {
            [IO.Path]::GetFileName($InFile) -eq $Package
        }
        Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter {
            $TableName -eq 'systemuser' -and $FilterValues.domainname -eq $Upn
        }
    }

    It 'imports source by building artifacts and deploying unmanaged packages without upgrades' {
        Write-DeploymentConfig -VersionCollisionGuard $true -UsePackageDeployer $true
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'data'), (Join-Path $TestDrive 'solutions/Example/Other'), (Join-Path $TestDrive 'artifacts/solutions') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'solutions/Example/Other/Solution.xml') -Value '<ImportExportXml />'
        # Pester 6 fails an unmatched filtered mock instead of calling the real command, so
        # capture it and delegate through the capture.
        $null = Get-PesterRealCommand -Name Test-Path
        Mock Test-AlmOperatingSystemWindows { $false }
        Mock Save-Module { throw 'IMPORT must not stage bundled Package Deployer modules.' }
        Mock Compress-DataverseSolutionFile {
            if (Test-Path -LiteralPath $OutputPath) { Remove-Item -LiteralPath $OutputPath -Force }
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $archive = [System.IO.Compression.ZipFile]::Open($OutputPath, [System.IO.Compression.ZipArchiveMode]::Create)
            try { $archive.CreateEntry('Other/Solution.xml') | Out-Null } finally { $archive.Dispose() }
        }
        Mock Register-AlmSolutionContent { throw 'IMPORT must not claim a solution version.' }
        Mock Copy-AlmSharedRuntime { New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null }
        Mock Get-Module {
            if ($Name -eq 'Az.Accounts') {
                return [pscustomobject]@{ Version = [version]'5.5.0'; PrivateData = @{ PSData = @{} } }
            }
            [pscustomobject]@{ Version = [version]'3.0.4'; PrivateData = @{ PSData = @{ Prerelease = 'preview.1' } } }
        } -ParameterFilter { $Name -in @('Az.Accounts', 'Rnwood.Dataverse.Data.PowerShell') }
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-DeploymentTestDotnet' } } -ParameterFilter { $Name -eq 'dotnet' }
        Mock Test-Path { $true } -ParameterFilter { $Path -match '[\\/]\.alm4dataverse[\\/]tools$' }
        Mock Test-Path { Invoke-PesterRealCommand -Name Test-Path -Parameters $PesterBoundParameters }
        Mock Invoke-DeploymentTestDotnet { $global:LASTEXITCODE = 0; 'microsoft.powerapps.cli.tool 2.16.1 pac' }
        $savedExitCode = $global:LASTEXITCODE
        try {
            & (Join-Path $repoRoot 'pipelines/scripts/import.ps1') -SourceDirectory $TestDrive -ArtifactStagingDirectory (Join-Path $TestDrive 'artifacts')
            Should -Invoke Compress-DataverseSolutionFile -Times 1 -Exactly
            Should -Invoke Register-AlmSolutionContent -Times 0 -Exactly
            Should -Invoke Save-Module -Times 0 -Exactly
            Test-Path -LiteralPath (Join-Path $TestDrive 'artifacts/ALM4Dataverse.PackageDeployer.pdpkg.zip') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $TestDrive 'artifacts/Deploy-Package.ps1') | Should -BeFalse
            Should -Invoke Import-DataverseSolution -Times 1 -Exactly -ParameterFilter { $InFile -like '*Example.zip' -and $Mode -eq 'NoUpgrade' }
            Should -Invoke Invoke-DataverseSolutionUpgrade -Times 0 -Exactly
        }
        finally { $global:LASTEXITCODE = $savedExitCode }
    }

    It 'reports a build failure from import with the failing step message' {
        $missingSource = Join-Path $TestDrive ('missing-import-source-' + [guid]::NewGuid().ToString('N'))
        { & (Join-Path $repoRoot 'pipelines/scripts/import.ps1') -SourceDirectory $missingSource -ArtifactStagingDirectory (Join-Path $TestDrive 'missing-import-artifacts') } |
            Should -Throw '*alm-config.psd1 not found*'
    }

    It 'reports a deployment failure after import builds artifacts' {
        Write-DeploymentConfig -VersionCollisionGuard $true
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'data'), (Join-Path $TestDrive 'solutions/Example/Other'), (Join-Path $TestDrive 'artifacts/solutions') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'solutions/Example/Other/Solution.xml') -Value '<ImportExportXml />'
        $null = Get-PesterRealCommand -Name Test-Path
        Mock Compress-DataverseSolutionFile {
            if (Test-Path -LiteralPath $OutputPath) { Remove-Item -LiteralPath $OutputPath -Force }
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $archive = [System.IO.Compression.ZipFile]::Open($OutputPath, [System.IO.Compression.ZipArchiveMode]::Create)
            try { $archive.CreateEntry('Other/Solution.xml') | Out-Null } finally { $archive.Dispose() }
        }
        Mock Copy-AlmSharedRuntime { New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null }
        Mock Get-Module {
            if ($Name -eq 'Az.Accounts') {
                return [pscustomobject]@{ Version = [version]'5.5.0'; PrivateData = @{ PSData = @{} } }
            }
            [pscustomobject]@{ Version = [version]'3.0.4'; PrivateData = @{ PSData = @{ Prerelease = 'preview.1' } } }
        } -ParameterFilter { $Name -in @('Az.Accounts', 'Rnwood.Dataverse.Data.PowerShell') }
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-DeploymentTestDotnet' } } -ParameterFilter { $Name -eq 'dotnet' }
        Mock Test-Path { $true } -ParameterFilter { $Path -match '[\\/]\.alm4dataverse[\\/]tools$' }
        Mock Test-Path { Invoke-PesterRealCommand -Name Test-Path -Parameters $PesterBoundParameters }
        Mock Invoke-DeploymentTestDotnet { $global:LASTEXITCODE = 0; 'microsoft.powerapps.cli.tool 2.16.1 pac' }
        Mock Import-DataverseSolution { throw 'simulated import failure' }
        $savedExitCode = $global:LASTEXITCODE
        try {
            { & (Join-Path $repoRoot 'pipelines/scripts/import.ps1') -SourceDirectory $TestDrive -ArtifactStagingDirectory (Join-Path $TestDrive 'artifacts') } |
                Should -Throw '*simulated import failure*'
        }
        finally { $global:LASTEXITCODE = $savedExitCode }
    }

    It 'runs extra deployment hooks and named hook steps in lifecycle order' {
        $eventLogPath = Join-Path $TestDrive 'deployment-order-events.log'
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'steps'), (Join-Path $TestDrive 'hooks') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'hooks/log.ps1') -Value 'param($Context); $solution = if ($Context.ContainsKey("SolutionName")) { ":$($Context.SolutionName)" } else { "" }; Add-Content -LiteralPath $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG -Value "hook:$($Context.HookType)$solution"'
        Set-Content -LiteralPath (Join-Path $TestDrive 'steps/pre.ps1') -Value 'param($Context); Add-Content -LiteralPath $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG -Value "step:$($Context.StepName):$($Context.HookType)"'
        Set-Content -LiteralPath (Join-Path $TestDrive 'steps/post.ps1') -Value 'param($Context); Add-Content -LiteralPath $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG -Value "step:$($Context.StepName):$($Context.HookType)"'
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'A' }, @{ name = 'B' })
    hooks = @{
        preDeploy = @('hooks/log.ps1')
        preImport = @('hooks/log.ps1', @{ name = 'preStep'; script = 'steps/pre.ps1'; dependsOn = @() })
        preSolutionImport = @('hooks/log.ps1')
        postSolutionImport = @('hooks/log.ps1')
        postImport = @('hooks/log.ps1')
        dataMigrations = @('hooks/log.ps1')
        postSolutionUpgrade = @('hooks/log.ps1')
        afterUpgrade = @('hooks/log.ps1')
        afterActivation = @('hooks/log.ps1')
        afterPublish = @('hooks/log.ps1')
        beforeData = @('hooks/log.ps1')
        afterData = @('hooks/log.ps1')
        afterSharePoint = @('hooks/log.ps1')
        postDeploy = @('hooks/log.ps1', @{ name = 'postStep'; script = 'steps/post.ps1'; dependsOn = @('preStep') })
    }
}
'@
        $savedEventLogPath = $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG
        $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG = $eventLogPath
        try {
            Mock Import-DataverseSolution {
                Add-Content -LiteralPath $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG -Value "import:$([IO.Path]::GetFileNameWithoutExtension($InFile).Replace('_managed',''))"
            }
            Mock Invoke-DataverseSolutionUpgrade {
                Add-Content -LiteralPath $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG -Value "upgrade:$SolutionName"
            }
            Mock Publish-DataverseCustomizations {
                Add-Content -LiteralPath $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG -Value 'publish'
            }
            Push-Location $TestDrive
            try {
                & $script:deployScript -ArtifactsPath $TestDrive
            }
            finally {
                Pop-Location
            }
            $events = @(Get-Content -LiteralPath $eventLogPath)
        }
        finally {
            $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG = $savedEventLogPath
        }
        ($events -join ',') | Should -Be 'hook:preDeploy,hook:preImport,step:preStep:preImport,hook:preSolutionImport:A,import:A,hook:postSolutionImport:A,hook:preSolutionImport:B,import:B,hook:postSolutionImport:B,hook:postImport,hook:dataMigrations,upgrade:B,hook:postSolutionUpgrade:B,upgrade:A,hook:postSolutionUpgrade:A,hook:afterUpgrade,hook:afterActivation,publish,hook:afterPublish,hook:beforeData,hook:afterData,hook:afterSharePoint,hook:postDeploy,step:postStep:postDeploy'
    }

    It 'places declarative data and modules by item dependsOn and phase anchors' {
        $eventLogPath = Join-Path $TestDrive 'deployment-stage-events.log'
        $savedEventLogPath = $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG
        $savedSubscription = $env:AZURE_SUBSCRIPTION_ID
        $savedResourceGroup = $env:AZURE_RESOURCE_GROUP
        $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG = $eventLogPath
        $env:AZURE_SUBSCRIPTION_ID = 'sub'
        $env:AZURE_RESOURCE_GROUP = 'rg'
        try {
            Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    data = @(
        @{ tableName = 'contoso_pre'; dependsOn = @('solution:*') }
        @{ tableName = 'contoso_post'; dependsOn = @('phase:postDeploy') }
    )
    modules = @(
        @{
            type = 'bicep'
            path = 'infrastructure/main.bicep'
            scope = @{ type = 'resourceGroup'; subscriptionId = 'AZURE_SUBSCRIPTION_ID'; resourceGroup = 'AZURE_RESOURCE_GROUP' }
            dependsOn = @('phase:afterData')
        }
    )
    hooks = @{
        preDeploy = @('hooks/preDeploy.ps1')
        afterData = @('hooks/afterData.ps1')
        postDeploy = @('hooks/postDeploy.ps1')
    }
}
'@
            Mock Invoke-Hook {
                Add-Content -LiteralPath $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG -Value "hook:$HookType"
            }
            Mock Invoke-AlmDataDeploy {
                if ($Operation -eq 'Delete') { return }
                Add-Content -LiteralPath $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG -Value "data:$(@($Entries | ForEach-Object { $_.Name } | Where-Object { $_ }) -join '+')"
            }
            Mock Invoke-AlmInfrastructureModule {
                Add-Content -LiteralPath $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG -Value "module:$($Modules.Count)"
            }
            & $script:deployScript -ArtifactsPath $TestDrive
            $events = @(Get-Content -LiteralPath $eventLogPath)
        }
        finally {
            $env:ALM_DEPLOYMENT_ORDER_EVENT_LOG = $savedEventLogPath
            $env:AZURE_SUBSCRIPTION_ID = $savedSubscription
            $env:AZURE_RESOURCE_GROUP = $savedResourceGroup
        }
        ($events -join ',') | Should -Be 'hook:preDeploy,data:contoso_pre,hook:afterData,module:1,hook:postDeploy,data:contoso_post'
    }

    Context 'Full deployment order matrix' {
        BeforeEach {
            $script:matrixLogPath = Join-Path $TestDrive "deployment-matrix-$([guid]::NewGuid().ToString('N')).log"
            $script:matrixTimingPath = Join-Path $TestDrive "deployment-matrix-$([guid]::NewGuid().ToString('N')).json"
            $script:matrixSavedEnvironment = @{
                ALM4DATAVERSE_TEST_MATRIX_LOG = [Environment]::GetEnvironmentVariable('ALM4DATAVERSE_TEST_MATRIX_LOG')
                ALM_TIMING_FILE               = [Environment]::GetEnvironmentVariable('ALM_TIMING_FILE')
                DATAVERSE_URL                 = [Environment]::GetEnvironmentVariable('DATAVERSE_URL')
                SHAREPOINT_SITE_URL           = [Environment]::GetEnvironmentVariable('SHAREPOINT_SITE_URL')
                AZURE_SUBSCRIPTION_ID         = [Environment]::GetEnvironmentVariable('AZURE_SUBSCRIPTION_ID')
                AZURE_RESOURCE_GROUP          = [Environment]::GetEnvironmentVariable('AZURE_RESOURCE_GROUP')
            }
            [Environment]::SetEnvironmentVariable('ALM4DATAVERSE_TEST_MATRIX_LOG', $script:matrixLogPath)
            [Environment]::SetEnvironmentVariable('ALM_TIMING_FILE', $script:matrixTimingPath)
            [Environment]::SetEnvironmentVariable('DATAVERSE_URL', 'https://test.crm11.dynamics.com')
            [Environment]::SetEnvironmentVariable('SHAREPOINT_SITE_URL', 'https://contoso.sharepoint.com/sites/core')
            [Environment]::SetEnvironmentVariable('AZURE_SUBSCRIPTION_ID', 'sub')
            [Environment]::SetEnvironmentVariable('AZURE_RESOURCE_GROUP', 'rg')
            New-Item -ItemType Directory -Path (Join-Path $TestDrive 'sites/portal'), (Join-Path $TestDrive 'pages/portal'), (Join-Path $TestDrive 'sharepoint/core'), (Join-Path $TestDrive 'infrastructure'), (Join-Path $TestDrive 'data/first'), (Join-Path $TestDrive 'data/second'), (Join-Path $TestDrive 'cmr-apps/contacts/dist'), (Join-Path $TestDrive 'hooks') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $TestDrive 'sharepoint/core/site.xml') -Value '<pnp:ProvisioningTemplate />'
            Set-Content -LiteralPath (Join-Path $TestDrive 'infrastructure/main.bicep') -Value '// main'
            Set-Content -LiteralPath (Join-Path $TestDrive 'infrastructure/second.bicep') -Value '// second'
            Set-Content -LiteralPath (Join-Path $TestDrive 'cmr-apps/contacts/dist/index.html') -Value '<html/>'
            [ordered]@{
                schemaVersion        = 4
                targetDisplayName    = 'Contacts (ALM4Dataverse)'
                deploymentMode       = 'artifact'
                buildPath            = 'dist'
                buildEntryPoint      = 'index.html'
                cloud                = 'public'
                version              = '0.0'
                connectionReferences = @()
            } | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $TestDrive 'cmr-apps/contacts/cmr-app.json')
            Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; codeSites = @('sites/portal') })
    modules = @(
        @{
            type = 'bicep'
            path = 'infrastructure/main.bicep'
            scope = @{ type = 'resourceGroup'; subscriptionId = 'AZURE_SUBSCRIPTION_ID'; resourceGroup = 'AZURE_RESOURCE_GROUP' }
        }
    )
    data = @(
        @{ tableName = 'contoso_first'; path = 'data/first' }
        @{ tableName = 'contoso_second'; path = 'data/second' }
    )
    sharepointpnp = @{ sets = @(@{ name = 'core'; path = 'sharepoint/core' }) }
    classicPowerPagesSites = @(@{ name = 'Portal'; path = 'pages/portal'; websiteId = '11111111-1111-1111-1111-111111111111' })
    cmrApps = @('contacts')
    hooks = @{
        preDeploy = @('hooks/preDeploy.ps1')
        preImport = @('hooks/preImport.ps1')
        postImport = @('hooks/postImport.ps1')
        dataMigrations = @('hooks/dataMigrations.ps1')
        afterPublish = @('hooks/afterPublish.ps1')
        beforeData = @('hooks/beforeData.ps1')
        afterData = @('hooks/afterData.ps1')
        afterSharePoint = @('hooks/afterSharePoint.ps1')
        postDeploy = @('hooks/postDeploy.ps1')
    }
}
'@
            Mock Assert-AlmSharePointPnpPrerequisite {}
            Mock Resolve-AlmSharePointPnpAuthenticationContext {}
            Mock Invoke-AlmSharePointPnpDeploy {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_MATRIX_LOG -Value "sharepoint:$(@($Sets | ForEach-Object Name) -join '+')"
            }
            Mock Invoke-AlmInfrastructureModule {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_MATRIX_LOG -Value "module:$($Modules[0].Source)"
            }
            Mock Invoke-AlmDataDeploy {
                if ($Operation -eq 'Delete') { return }
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_MATRIX_LOG -Value "data:$(@($Entries | ForEach-Object Name) -join '+')"
            }
            Mock Publish-CodeSite {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_MATRIX_LOG -Value 'codeSite'
            }
            Mock Publish-ClassicPowerPagesSite {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_MATRIX_LOG -Value "classicSite:$($Site.Name)"
            }
            Mock Deploy-CmrApp {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_MATRIX_LOG -Value "cmrApp:$($AppKeys -join '+')"
            }
            Mock Import-DataverseSolution {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_MATRIX_LOG -Value "import:$([IO.Path]::GetFileNameWithoutExtension($InFile).Replace('_managed',''))"
            }
            Mock Invoke-DataverseSolutionUpgrade {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_MATRIX_LOG -Value "upgrade:$SolutionName"
            }
            Mock Publish-DataverseCustomizations {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_MATRIX_LOG -Value 'publish'
            }
            Mock Invoke-Hook {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_MATRIX_LOG -Value "hook:$HookType"
            }
        }

        AfterEach {
            foreach ($name in $script:matrixSavedEnvironment.Keys) {
                [Environment]::SetEnvironmentVariable($name, $script:matrixSavedEnvironment[$name])
            }
        }

        It 'runs the default order for modules, data, SharePoint, code sites, classic sites, CMR apps and hooks' {
            & $script:deployScript -ArtifactsPath $TestDrive

            $events = @(Get-Content -LiteralPath $script:matrixLogPath)
            ($events -join ',') | Should -Be 'hook:preDeploy,module:infrastructure/main.bicep,hook:preImport,import:Example,hook:postImport,hook:dataMigrations,upgrade:Example,publish,hook:afterPublish,codeSite,classicSite:Portal,hook:beforeData,data:contoso_first+contoso_second,hook:afterData,sharepoint:core,hook:afterSharePoint,cmrApp:contacts,hook:postDeploy'
            $timingEntries = @((Get-Content -LiteralPath $script:matrixTimingPath -Raw | ConvertFrom-Json).entries)
            foreach ($timingName in @('Deploy infrastructure modules', 'Deploy configuration data', 'Deploy SharePoint PnP templates', 'Deploy CMR apps', 'Verify managed identities')) {
                @($timingEntries | Where-Object { $_.name -eq $timingName -and $_.status -eq 'Succeeded' }).Count | Should -BeGreaterThan 0
            }
            @($timingEntries | Where-Object { $_.name -like 'Upload Power Pages code site:*portal*' }).Count | Should -Be 1
            @($timingEntries | Where-Object { $_.name -eq 'Upload classic Power Pages site: Portal' }).Count | Should -Be 1
        }

        It 'executes mixed explicit item dependencies and hook anchors through deploy' {
            Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; codeSites = @(@{ path = 'sites/portal'; dependsOn = @('classicSite:Portal') }) })
    modules = @(
        @{
            type = 'bicep'
            path = 'infrastructure/main.bicep'
            scope = @{ type = 'resourceGroup'; subscriptionId = 'AZURE_SUBSCRIPTION_ID'; resourceGroup = 'AZURE_RESOURCE_GROUP' }
        }
        @{
            type = 'bicep'
            path = 'infrastructure/second.bicep'
            scope = @{ type = 'resourceGroup'; subscriptionId = 'AZURE_SUBSCRIPTION_ID'; resourceGroup = 'AZURE_RESOURCE_GROUP' }
            dependsOn = @('sharepoint:core')
        }
    )
    data = @(
        @{ tableName = 'contoso_first'; path = 'data/first'; dependsOn = @('solution:*') }
        @{ tableName = 'contoso_second'; path = 'data/second' }
    )
    sharepointpnp = @{ sets = @(@{ name = 'core'; path = 'sharepoint/core'; dependsOn = @('data:contoso_second') }) }
    classicPowerPagesSites = @(@{ name = 'Portal'; path = 'pages/portal'; websiteId = '11111111-1111-1111-1111-111111111111' })
    cmrApps = @(@{ key = 'contacts'; dependsOn = @('phase:customizationsPublished') })
    hooks = @{
        preDeploy = @('hooks/preDeploy.ps1')
        preImport = @('hooks/preImport.ps1')
        postImport = @('hooks/postImport.ps1')
        dataMigrations = @('hooks/dataMigrations.ps1')
        afterPublish = @('hooks/afterPublish.ps1')
        beforeData = @('hooks/beforeData.ps1')
        afterData = @('hooks/afterData.ps1')
        afterSharePoint = @('hooks/afterSharePoint.ps1')
        postDeploy = @(@{ name = 'final'; script = 'hooks/postDeploy.ps1'; dependsOn = @('data:contoso_second', 'solution:*') })
    }
}
'@
            & $script:deployScript -ArtifactsPath $TestDrive

            $events = @(Get-Content -LiteralPath $script:matrixLogPath)
            ($events -join ',') | Should -Be 'hook:preDeploy,module:infrastructure/main.bicep,hook:preImport,import:Example,hook:postImport,data:contoso_first,hook:dataMigrations,upgrade:Example,publish,hook:afterPublish,classicSite:Portal,codeSite,cmrApp:contacts,hook:beforeData,data:contoso_second,sharepoint:core,module:infrastructure/second.bicep,hook:afterData,hook:afterSharePoint,hook:postDeploy'
        }
    }
}

Describe 'Declarative configuration data deployment' {
    BeforeEach {
        $script:savedDataUpn = $env:DATAVERSESERVICEACCOUNTUPN
        $env:DATAVERSESERVICEACCOUNTUPN = 'default@example.com'
        $script:dataEventLogPath = Join-Path $TestDrive "data-events-$([guid]::NewGuid().ToString('N')).jsonl"
        $script:savedDataEventLog = $env:ALM4DATAVERSE_TEST_DATA_EVENT_LOG
        $env:ALM4DATAVERSE_TEST_DATA_EVENT_LOG = $script:dataEventLogPath
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'data/categories/deletions'), (Join-Path $TestDrive 'data/settings/deletions'), (Join-Path $TestDrive 'data/teams/files'), (Join-Path $TestDrive 'data/products/deletions') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/categories/deletions/removed.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/settings/deletions/ignored.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/teams/one.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/products/deletions/removed.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    build = @{ parallel = $false; versionCollisionGuard = $false }
    data = @(
        @{ tableName = 'contoso_category'; path = 'data/categories'; matchOn = @('contoso_name') }
        @{ tableName = 'contoso_setting'; path = 'data/settings'; onDelete = 'none' }
        @{ tableName = 'team'; path = 'data/teams'; idProperties = @('name'); ignoreProperties = @('administratorid') }
        @{ tableName = 'contoso_product'; path = 'data/products' }
    )
    hooks = @{}
}
'@
        Mock Import-DataverseSolution {}
        Mock Invoke-DataverseSolutionUpgrade {}
        Mock Publish-DataverseCustomizations {}
        Mock Update-SolutionCodeAppPackage {}
        Mock Get-DataverseRecord {
            if ($TableName -eq 'systemuser') { return @{ fullname = 'Service Account'; Id = 'user-id' } }
            return @()
        }
        Mock Get-DataverseRecordsFolder {
            if ($deletions) { return [pscustomobject]@{ Id = [guid]::NewGuid(); contoso_name = 'Removed'; name = 'Removed' } }
            return [pscustomobject]@{ Id = [guid]::NewGuid(); contoso_name = 'Kept'; name = 'Kept' }
        }
        Mock Set-DataverseRecord {
            $stateProperty = if ($null -ne $InputObject) { $InputObject.PSObject.Properties['statuscode'] } else { $null }
            if ($null -ne $stateProperty) {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_DATA_EVENT_LOG -Value "deactivate:$($InputObject.statecode):$($InputObject.statuscode):$NoCreate"
            }
            else {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_DATA_EVENT_LOG -Value "set:$TableName"
            }
        }
        Mock Remove-DataverseRecord {
            Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_DATA_EVENT_LOG -Value "remove:$TableName"
        }
    }

    AfterEach {
        $env:DATAVERSESERVICEACCOUNTUPN = $script:savedDataUpn
        $env:ALM4DATAVERSE_TEST_DATA_EVENT_LOG = $script:savedDataEventLog
    }

    It 'upserts entries in order and processes deletion markers in reverse order' {
        & $script:deployScript -ArtifactsPath $TestDrive

        $events = @(Get-Content -LiteralPath $script:dataEventLogPath)
        ($events -join ',') | Should -Be 'set:contoso_category,set:contoso_setting,set:team,set:contoso_product,remove:contoso_product,remove:contoso_category'
        Should -Invoke Set-DataverseRecord -Times 1 -Exactly -ParameterFilter {
            $TableName -eq 'contoso_category' -and $MatchOn[0][0] -eq 'contoso_name'
        }
        Should -Invoke Set-DataverseRecord -Times 1 -Exactly -ParameterFilter {
            $TableName -eq 'team' -and $MatchOn[0][0] -eq 'name' -and
            $IgnoreProperties -contains 'administratorid' -and ($FileDirectory -replace '\\', '/') -like '*data/teams/files'
        }
        Should -Invoke Remove-DataverseRecord -Times 1 -Exactly -ParameterFilter {
            $TableName -eq 'contoso_category' -and $IfExists -and $MatchOn[0][0] -eq 'contoso_name'
        }
    }

    It 'upserts all data before deleting in reverse dependency order across phases' {
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'data/parent/deletions'), (Join-Path $TestDrive 'data/child/deletions') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/parent/deletions/removed.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/child/deletions/removed.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    build = @{ parallel = $false; versionCollisionGuard = $false }
    dataJobs = @{ maxParallel = 1 }
    data = @(
        @{ tableName = 'contoso_parent'; path = 'data/parent' }
        @{ tableName = 'contoso_child'; path = 'data/child'; dependsOn = @('data:contoso_parent', 'phase:afterData') }
    )
    hooks = @{}
}
'@

        & $script:deployScript -ArtifactsPath $TestDrive

        $events = @(Get-Content -LiteralPath $script:dataEventLogPath)
        ($events -join ',') | Should -Be 'set:contoso_parent,set:contoso_child,remove:contoso_child,remove:contoso_parent'
        Should -Invoke Remove-DataverseRecord -Times 1 -Exactly -ParameterFilter { $TableName -eq 'contoso_parent' }
        Should -Invoke Remove-DataverseRecord -Times 1 -Exactly -ParameterFilter { $TableName -eq 'contoso_child' }
    }

    It 'keeps every data upsert before deletions when a non-data item splits them in one phase' {
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'data/first/deletions'), (Join-Path $TestDrive 'data/second/deletions'), (Join-Path $TestDrive 'infrastructure') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/first/deletions/removed.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/second/deletions/removed.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $TestDrive 'infrastructure/between.bicep') -Value '// between'
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    build = @{ parallel = $false; versionCollisionGuard = $false }
    dataJobs = @{ maxParallel = 1 }
    modules = @(
        @{
            type = 'bicep'
            path = 'infrastructure/between.bicep'
            scope = @{ type = 'resourceGroup'; subscriptionId = 'AZURE_SUBSCRIPTION_ID'; resourceGroup = 'AZURE_RESOURCE_GROUP' }
            dependsOn = @('data:contoso_first')
        }
    )
    data = @(
        @{ tableName = 'contoso_first'; path = 'data/first' }
        @{ tableName = 'contoso_second'; path = 'data/second'; dependsOn = @('data:contoso_first') }
    )
    hooks = @{}
}
'@
        $savedSubscription = $env:AZURE_SUBSCRIPTION_ID
        $savedResourceGroup = $env:AZURE_RESOURCE_GROUP
        $env:AZURE_SUBSCRIPTION_ID = 'sub'
        $env:AZURE_RESOURCE_GROUP = 'rg'
        try {
            Mock Invoke-AlmInfrastructureModule {
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_DATA_EVENT_LOG -Value 'module'
            }
            & $script:deployScript -ArtifactsPath $TestDrive
        }
        finally {
            $env:AZURE_SUBSCRIPTION_ID = $savedSubscription
            $env:AZURE_RESOURCE_GROUP = $savedResourceGroup
        }

        $events = @(Get-Content -LiteralPath $script:dataEventLogPath)
        ($events -join ',') | Should -Be 'set:contoso_first,module,set:contoso_second,remove:contoso_second,remove:contoso_first'
        Should -Invoke Invoke-AlmInfrastructureModule -Times 1 -Exactly
    }

    It 'keeps the combined upsert and delete passes for direct callers' {
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'data/direct/deletions') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/direct/deletions/removed.json') -Value '{}'
        $config = @{
            dataJobs = @{ maxParallel = 1 }
            data     = @(@{ tableName = 'contoso_direct'; path = 'data/direct' })
        }

        Invoke-AlmDataDeploy -Config $config -BaseDirectory $TestDrive | Out-Null

        $events = @(Get-Content -LiteralPath $script:dataEventLogPath)
        ($events -join ',') | Should -Be 'set:contoso_direct,remove:contoso_direct'
    }

    It 'deactivates removed records with the configured state instead of deleting them' {
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    build = @{ parallel = $false; versionCollisionGuard = $false }
    data = @(
        @{
            tableName   = 'contoso_sla_tier'
            path        = 'data/sla-tier'
            onDelete    = 'deactivate'
            deleteState = @{ statecode = 1; statuscode = 'Inactive' }
        }
    )
    hooks = @{}
}
'@
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'data/sla-tier/deletions') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/sla-tier/deletions/removed.json') -Value '{}'

        & $script:deployScript -ArtifactsPath $TestDrive

        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
        @(Get-Content -LiteralPath $script:dataEventLogPath) | Should -Contain 'deactivate:1:Inactive:True'
    }

    It 'passes deletion records to a configured onDelete scriptblock' {
        $deleteLogPath = Join-Path $TestDrive 'delete-scriptblock.log'
        $savedDeleteLogPath = $env:ALM4DATAVERSE_TEST_DELETE_LOG
        $env:ALM4DATAVERSE_TEST_DELETE_LOG = $deleteLogPath
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    build = @{ parallel = $false; versionCollisionGuard = $false }
    data = @(
        @{
            tableName = 'contact'
            path      = 'data/contacts'
            onDelete  = {
                param($Records, $Entry, $Context)
                Add-Content -LiteralPath $env:ALM4DATAVERSE_TEST_DELETE_LOG -Value "$($Records.Count)|$($Entry.TableName)|$($Context.HookType)|$($Context.UseUnmanagedSolutions)"
            }
        }
    )
    hooks = @{}
}
'@
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'data/contacts/deletions') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/contacts/deletions/removed.json') -Value '{}'
        try {
            & $script:deployScript -ArtifactsPath $TestDrive
            Get-Content -LiteralPath $deleteLogPath | Should -Be '1|contact|postDeploy|False'
        }
        finally {
            $env:ALM4DATAVERSE_TEST_DELETE_LOG = $savedDeleteLogPath
        }
        Should -Invoke Remove-DataverseRecord -Times 0 -Exactly
    }

    It 'honors explicit dependsOn order when parallel execution is disabled' {
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'data/a/deletions'), (Join-Path $TestDrive 'data/b/deletions'), (Join-Path $TestDrive 'data/c/deletions') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/a/deletions/removed.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/b/deletions/removed.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $TestDrive 'data/c/deletions/removed.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    build = @{ parallel = $false; versionCollisionGuard = $false }
    dataJobs = @{ maxParallel = 1 }
    data = @(
        @{ tableName = 'contoso_a'; path = 'data/a'; dependsOn = @() }
        @{ tableName = 'contoso_c'; path = 'data/c'; dependsOn = @() }
        @{ tableName = 'contoso_b'; path = 'data/b'; dependsOn = @('contoso_a', 'contoso_c') }
    )
    hooks = @{}
}
'@

        & $script:deployScript -ArtifactsPath $TestDrive

        $events = @(Get-Content -LiteralPath $script:dataEventLogPath)
        ($events -join ',') | Should -Be 'set:contoso_a,set:contoso_c,set:contoso_b,remove:contoso_b,remove:contoso_a,remove:contoso_c'
    }

    It 'skips entries whose folder is not packaged yet' {
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    build = @{ parallel = $false; versionCollisionGuard = $false }
    data = @(@{ tableName = 'contoso_pending'; path = 'data/pending' })
    hooks = @{}
}
'@

        { & $script:deployScript -ArtifactsPath $TestDrive } | Should -Not -Throw
        Should -Invoke Set-DataverseRecord -Times 0 -Exactly -ParameterFilter { $TableName -eq 'contoso_pending' }
    }

    It 'writes the unmanaged cleanup report and continues remaining solutions when one fails' {
        $artifactPath = Join-Path $TestDrive 'cleanup-deploy'
        $solutionsPath = Join-Path $artifactPath 'solutions'
        New-Item -ItemType Directory -Path $solutionsPath -Force | Out-Null
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        foreach ($solutionName in @('Example', 'Second')) {
            $packagePath = Join-Path $solutionsPath "$solutionName.zip"
            $stream = [System.IO.File]::Open($packagePath, [System.IO.FileMode]::CreateNew)
            try {
                $zip = [System.IO.Compression.ZipArchive]::new($stream, [System.IO.Compression.ZipArchiveMode]::Create)
                try {
                    $entry = $zip.CreateEntry('solution.xml')
                    $writer = [System.IO.StreamWriter]::new($entry.Open())
                    try {
                        $writer.Write("<ImportExportXml><SolutionManifest><UniqueName>$solutionName</UniqueName><RootComponents /></SolutionManifest></ImportExportXml>")
                    }
                    finally { $writer.Dispose() }
                }
                finally { $zip.Dispose() }
            }
            finally { $stream.Dispose() }
        }
        Set-Content -LiteralPath (Join-Path $artifactPath 'alm-config.psd1') -Value @'
@{
    solutions = @(
        @{ name = 'Example'; deployUnmanaged = $true; unmanagedCleanup = 'Remove' }
        @{ name = 'Second'; deployUnmanaged = $true; unmanagedCleanup = 'Remove' }
    )
    hooks = @{}
}
'@
        $global:AlmCleanupTestSolutionIds = @{
            [guid]::NewGuid().ToString('D') = 'Example'
            [guid]::NewGuid().ToString('D') = 'Second'
        }
        $global:AlmCleanupTestRows = @{}
        $global:AlmCleanupTestComponentIds = @{}
        foreach ($id in $global:AlmCleanupTestSolutionIds.Keys) {
            $solutionName = $global:AlmCleanupTestSolutionIds[$id]
            $componentId = [guid]::NewGuid()
            $global:AlmCleanupTestComponentIds[$solutionName] = $componentId
            $global:AlmCleanupTestRows[$id] = [System.Collections.Generic.List[object]]::new()
            $global:AlmCleanupTestRows[$id].Add([pscustomobject]@{
                    solutioncomponentid = [guid]::NewGuid(); solutionid = [guid]$id
                    componenttype = 29; objectid = $componentId
                    rootsolutioncomponentid = $null; rootcomponentbehavior = 0; ismetadata = $false
                })
        }
        $secondComponentId = $global:AlmCleanupTestComponentIds['Second']
        Mock Get-DataverseRecord {
            if ($TableName -eq 'systemuser') {
                return @([pscustomobject]@{ fullname = 'Service Account'; systemuserid = 'user-id' })
            }
            if ($TableName -eq 'solution') {
                $requestedName = [string]$FilterValues.uniquename
                foreach ($id in $global:AlmCleanupTestSolutionIds.Keys) {
                    if ($global:AlmCleanupTestSolutionIds[$id] -eq $requestedName) {
                        return @([pscustomobject]@{ solutionid = [guid]$id; uniquename = $requestedName; ismanaged = $false; version = '1.0.0.0' })
                    }
                }
                return @()
            }
            if ($TableName -eq 'solutioncomponent') {
                if ($FilterValues.ContainsKey('solutionid')) {
                    $id = ([guid]$FilterValues.solutionid).ToString('D')
                    return @($global:AlmCleanupTestRows[$id])
                }
                return @()
            }
            return @()
        }
        Mock Import-DataverseSolution {}
        Mock Invoke-DataverseSolutionUpgrade {}
        Mock Publish-DataverseCustomizations {}
        Mock Remove-DataverseSolutionComponent {
            if ($SolutionName -eq 'Example') { throw 'remove denied' }
            if ($SolutionName -eq 'Second') {
                foreach ($id in $global:AlmCleanupTestSolutionIds.Keys) {
                    if ($global:AlmCleanupTestSolutionIds[$id] -eq 'Second') { $global:AlmCleanupTestRows[$id].Clear() }
                }
            }
        }

        try {
            { & $script:deployScript -ArtifactsPath $artifactPath } | Should -Throw '*Unmanaged cleanup failed*'

            $reportPath = Join-Path $artifactPath 'unmanaged-cleanup-report.json'
            (Test-Path -LiteralPath $reportPath -PathType Leaf) | Should -BeTrue
            $report = Get-Content -LiteralPath $reportPath -Raw | ConvertFrom-Json
            @($report.Solutions).Count | Should -Be 2
            $failedSolution = @($report.Solutions | Where-Object SolutionName -eq 'Example')[0]
            $failedSolution.Summary.Failed | Should -Be 1
            $succeededSolution = @($report.Solutions | Where-Object SolutionName -eq 'Second')[0]
            $succeededSolution.Summary.Removed | Should -Be 1
            $succeededSolution.Verification.Status | Should -Be 'Passed'
            Should -Invoke Remove-DataverseSolutionComponent -Times 1 -Exactly -ParameterFilter {
                $SolutionName -eq 'Second' -and $ComponentId -eq $secondComponentId
            }
        }
        finally {
            Remove-Variable -Name AlmCleanupTestSolutionIds, AlmCleanupTestRows, AlmCleanupTestComponentIds -Scope Global -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Deployment assurance verification context' {
    BeforeEach {
        $script:savedUpn = $env:DATAVERSESERVICEACCOUNTUPN
        $env:DATAVERSESERVICEACCOUNTUPN = 'svc@example.com'
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'solutions'), (Join-Path $TestDrive 'hooks') -Force | Out-Null
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        foreach ($packageName in @('Example_managed.zip', 'Example.zip')) {
            $packagePath = Join-Path $TestDrive "solutions/$packageName"
            if (Test-Path -LiteralPath $packagePath -PathType Leaf) { Remove-Item -LiteralPath $packagePath -Force }
            $zip = [System.IO.Compression.ZipFile]::Open($packagePath, [System.IO.Compression.ZipArchiveMode]::Create)
            try {
                $entry = $zip.CreateEntry('solution.xml')
                $writer = [System.IO.StreamWriter]::new($entry.Open())
                try { $writer.Write('<ImportExportXml><SolutionManifest><Version>1.0.0.0</Version></SolutionManifest></ImportExportXml>') }
                finally { $writer.Dispose() }
            }
            finally { $zip.Dispose() }
        }
        $hookPath = (Join-Path $TestDrive 'hooks/verify.ps1')
        Set-Content -LiteralPath $hookPath -Value 'param($Context); Set-Content -LiteralPath (Join-Path $Context.ArtifactsPath "hook-context.txt") -Value "$($Context.Operation)|$($Context.UseUnmanagedSolutions)"'
        $hookConfigPath = $hookPath.Replace('\', '/').Replace("'", "''")
        $script:verificationHookPath = $hookConfigPath
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @"
@{
    solutions = @(@{ name = 'Example' })
    deploymentAssurance = @{ preflight = `$false; verification = `$true }
    hooks = @{ postDeployVerification = @('$hookConfigPath') }
}
"@
        Mock Import-DataverseSolution {}
        Mock Invoke-DataverseSolutionUpgrade {}
        Mock Publish-DataverseCustomizations {}
        Mock Update-SolutionCodeAppPackage {}
        Mock Get-DataverseRecord {
            if ($TableName -eq 'systemuser') { return @(@{ fullname = 'Service Account'; Id = 'user-id' }) }
            if ($TableName -eq 'solution') { return @(@{ uniquename = 'Example'; version = '1.0.0.0' }) }
            if ($TableName -eq 'workflow' -and @($Columns) -contains 'ownerid') {
                return @(@{ name = 'Flow'; workflowid = 'flow-1'; statecode = 1; ownerid = [pscustomobject]@{ Id = 'user-id' } })
            }
            return @()
        }
    }

    AfterEach {
        $env:DATAVERSESERVICEACCOUNTUPN = $script:savedUpn
    }

    It 'resolves the service account for verification without preflight and passes IMPORT context to verification hooks' {
        & $script:deployScript -ArtifactsPath $TestDrive -UseUnmanagedSolutions -Operation IMPORT

        Get-Content -LiteralPath (Join-Path $TestDrive 'hook-context.txt') | Should -Be 'IMPORT|True'
        $receiptFile = Get-ChildItem -LiteralPath (Join-Path $TestDrive 'deployment-receipts') -Filter '*.json' | Sort-Object LastWriteTimeUtc | Select-Object -Last 1
        $receipt = Get-Content -LiteralPath $receiptFile.FullName -Raw | ConvertFrom-Json
        ($receipt.verification.findings | Where-Object id -eq 'verification.processes.Example').status | Should -Be 'Passed'
        ($receipt.verification.findings | Where-Object id -eq "verification.hook.$($script:verificationHookPath)").status | Should -Be 'Passed'
    }

    It 'rejects a missing or whitespace-padded service account UPN before staging solutions or applying upgrades with preflight disabled' {
        $env:DATAVERSESERVICEACCOUNTUPN = $null

        { & $script:deployScript -ArtifactsPath $TestDrive -UseUnmanagedSolutions -Operation IMPORT } |
            Should -Throw '*DATAVERSESERVICEACCOUNTUPN*'

        $env:DATAVERSESERVICEACCOUNTUPN = ' svc@example.com '
        { & $script:deployScript -ArtifactsPath $TestDrive -UseUnmanagedSolutions -Operation IMPORT } |
            Should -Throw '*not a valid UPN*'

        Should -Invoke Import-DataverseSolution -Times 0 -Exactly
        Should -Invoke Invoke-DataverseSolutionUpgrade -Times 0 -Exactly
        Should -Invoke Publish-DataverseCustomizations -Times 0 -Exactly
    }
}

Describe 'Package Deployer deployment path' {
    BeforeEach {
        Mock Test-AlmOperatingSystemWindows { $true }
        $null = Get-PesterRealCommand -Name Get-Command
        Mock Get-Command { Invoke-PesterRealCommand -Name Get-Command -Parameters $PesterBoundParameters }
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-DeploymentTestPac' } } -ParameterFilter { $Name -eq 'pac' }
        $script:savedPackageEnv = @{
            DATAVERSE_URL = $env:DATAVERSE_URL
            DATAVERSE_CONNECTION_REFS = $env:DATAVERSE_CONNECTION_REFS
            DataverseConnRef_Test = $env:DataverseConnRef_Test
            DataverseEnvVar_Test = $env:DataverseEnvVar_Test
            DATAVERSESERVICEACCOUNTUPN = $env:DATAVERSESERVICEACCOUNTUPN
            ALM4DATAVERSE_PACKAGE_TEST_ARGS = $env:ALM4DATAVERSE_PACKAGE_TEST_ARGS
            ALM4DATAVERSE_OUTER_ARTIFACTS_PATH = $env:ALM4DATAVERSE_OUTER_ARTIFACTS_PATH
        }
        $env:DATAVERSE_URL = 'https://example.crm.dynamics.com'
        $env:DATAVERSE_CONNECTION_REFS = ''
        $env:DataverseConnRef_Test = 'connection-id'
        $env:DataverseEnvVar_Test = 'environment-value'
        $env:DATAVERSESERVICEACCOUNTUPN = 'service@example.com'
        $env:ALM4DATAVERSE_OUTER_ARTIFACTS_PATH = $null

        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    usePackageDeployer = $true
    hooks = @{}
}
'@
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $packagePath = Join-Path $TestDrive 'ALM4Dataverse.PackageDeployer.pdpkg.zip'
        if (Test-Path -LiteralPath $packagePath) { Remove-Item -LiteralPath $packagePath -Force }
        $packageArchive = [System.IO.Compression.ZipFile]::Open($packagePath, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entry = $packageArchive.CreateEntry('PkgAssets/ImportConfig.xml')
            $writer = [System.IO.StreamWriter]::new($entry.Open())
            try { $writer.Write('<configdatastorage><solutions><configsolutionfile solutionpackagefilename="Example_managed.zip" /></solutions></configdatastorage>') }
            finally { $writer.Dispose() }
        }
        finally { $packageArchive.Dispose() }

        Mock Invoke-DeploymentTestPac {
            $global:LASTEXITCODE = 0
            $env:ALM4DATAVERSE_PACKAGE_TEST_ARGS = ConvertTo-Json -InputObject @($args) -Compress
        }
        Mock Import-DataverseSolution {}
        Mock Invoke-DataverseSolutionUpgrade {}
        Mock Publish-DataverseCustomizations {}
        Mock Update-SolutionCodeAppPackage {}
        Mock Get-DataverseRecord {
            if ($TableName -eq 'systemuser') {
                return @(@{ fullname = 'Service Account'; Id = 'user-id' })
            }
            return @()
        }
        Mock Get-DataverseWhoAmI { [pscustomobject]@{ UserId = 'user-id'; BusinessUnitId = 'bu-id'; OrganizationId = 'org-id' } }
        Mock Invoke-Hook {}
    }

    AfterEach {
        foreach ($name in $script:savedPackageEnv.Keys) {
            if ($null -eq $script:savedPackageEnv[$name]) {
                Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
            }
            else {
                [Environment]::SetEnvironmentVariable($name, [string]$script:savedPackageEnv[$name], 'Process')
            }
        }
        Remove-Item Env:ALM4DATAVERSE_PACKAGE_TEST_ARGS -ErrorAction SilentlyContinue
    }

    It 'deploys the generated package with explicit environment and runtime settings' {
        & $script:deployScript -ArtifactsPath $TestDrive

        $packageDeployArguments = @(ConvertFrom-Json -InputObject $env:ALM4DATAVERSE_PACKAGE_TEST_ARGS)
        $packageDeployArguments | Should -Contain 'package'
        $packageDeployArguments | Should -Contain 'deploy'
        $packageDeployArguments | Should -Contain '--logConsole'
        $packageDeployArguments | Should -Contain '--environment'
        $packageDeployArguments | Should -Contain 'https://example.crm.dynamics.com'
        $packageArgumentIndex = [Array]::IndexOf($packageDeployArguments, '--package') + 1
        $packageDeployArguments[$packageArgumentIndex] | Should -Be (Join-Path $TestDrive 'ALM4Dataverse.PackageDeployer.pdpkg.zip')
        $settingsArgumentIndex = [Array]::IndexOf($packageDeployArguments, '--settings') + 1
        $settingsArgumentIndex | Should -BeGreaterThan 0
        $packageDeployArguments[$settingsArgumentIndex] | Should -Be 'ALM4DATAVERSE_PACKAGE_OPERATION=DEPLOY'
        $packageDeployArguments[$settingsArgumentIndex] | Should -Not -Match 'DataverseConnRef_Test'
        $packageDeployArguments[$settingsArgumentIndex] | Should -Not -Match 'DataverseEnvVar_Test'
        $packageDeployArguments[$settingsArgumentIndex] | Should -Not -Match 'DataverseServiceAccountUpn'
        $env:DataverseConnRef_Test | Should -Be 'connection-id'
        $env:DataverseEnvVar_Test | Should -Be 'environment-value'
        Should -Invoke Import-DataverseSolution -Times 0 -Exactly
    }

    It 'keeps runtime values with pipe characters in the inherited environment instead of settings' {
        $env:DataverseEnvVar_Test = 'value|with|pipes'
        $env:DataverseConnRef_Test = 'connection|id'
        $env:DATAVERSESERVICEACCOUNTUPN = 'service@example.com'

        & $script:deployScript -ArtifactsPath $TestDrive

        $packageDeployArguments = @(ConvertFrom-Json -InputObject $env:ALM4DATAVERSE_PACKAGE_TEST_ARGS)
        $settingsArgumentIndex = [Array]::IndexOf($packageDeployArguments, '--settings') + 1
        $packageDeployArguments[$settingsArgumentIndex] | Should -Be 'ALM4DATAVERSE_PACKAGE_OPERATION=DEPLOY'
        $env:DataverseEnvVar_Test | Should -Be 'value|with|pipes'
        $env:DataverseConnRef_Test | Should -Be 'connection|id'
        $env:DATAVERSESERVICEACCOUNTUPN | Should -Be 'service@example.com'
    }

    It 'falls back to script deployment when a solution requests unmanaged deployment' {
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; deployUnmanaged = $true })
    usePackageDeployer = $true
    hooks = @{}
}
'@
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'solutions') -Force | Out-Null
        $solutionPackage = Join-Path $TestDrive 'solutions/Example.zip'
        $solutionArchive = [System.IO.Compression.ZipFile]::Open($solutionPackage, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entry = $solutionArchive.CreateEntry('solution.xml')
            $writer = [System.IO.StreamWriter]::new($entry.Open())
            try { $writer.Write('<ImportExportXml><SolutionManifest><Version>1.0.0.0</Version></SolutionManifest></ImportExportXml>') }
            finally { $writer.Dispose() }
        }
        finally { $solutionArchive.Dispose() }

        & $script:deployScript -ArtifactsPath $TestDrive

        Should -Invoke Invoke-DeploymentTestPac -Times 0 -Exactly
        Should -Invoke Import-DataverseSolution -Times 1 -Exactly -ParameterFilter {
            $InFile -like '*Example.zip' -and $Mode -eq 'NoUpgrade'
        }
    }

    It 'rejects Package Deployer deployment on non-Windows hosts before invoking PAC' {
        Mock Test-AlmOperatingSystemWindows { $false }

        { & $script:deployScript -ArtifactsPath $TestDrive } |
            Should -Throw '*Package Deployer*requires Windows*set usePackageDeployer to `$false*'
        Should -Invoke Invoke-DeploymentTestPac -Times 0 -Exactly
    }

    It 'uses script deployment for IMPORT even when Package Deployer is enabled' {
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'solutions') -Force | Out-Null
        $solutionPackage = Join-Path $TestDrive 'solutions/Example_managed.zip'
        if (Test-Path -LiteralPath $solutionPackage) { Remove-Item -LiteralPath $solutionPackage -Force }
        $solutionArchive = [System.IO.Compression.ZipFile]::Open($solutionPackage, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entry = $solutionArchive.CreateEntry('solution.xml')
            $writer = [System.IO.StreamWriter]::new($entry.Open())
            try { $writer.Write('<ImportExportXml><SolutionManifest><Version>1.0.0.0</Version></SolutionManifest></ImportExportXml>') }
            finally { $writer.Dispose() }
        }
        finally { $solutionArchive.Dispose() }

        & $script:deployScript -ArtifactsPath $TestDrive -Operation IMPORT

        Should -Invoke Invoke-DeploymentTestPac -Times 0 -Exactly
        Should -Invoke Import-DataverseSolution -Times 1 -Exactly -ParameterFilter {
            $InFile -like '*Example_managed.zip'
        }
    }

    It 'uses Package Deployer for BUILD_VALIDATION when enabled' {
        & $script:deployScript -ArtifactsPath $TestDrive -Operation BUILD_VALIDATION

        Should -Invoke Invoke-DeploymentTestPac -Times 1 -Exactly
        $packageDeployArguments = @(ConvertFrom-Json -InputObject $env:ALM4DATAVERSE_PACKAGE_TEST_ARGS)
        $settingsArgumentIndex = [Array]::IndexOf($packageDeployArguments, '--settings') + 1
        $packageDeployArguments[$settingsArgumentIndex] | Should -Be 'ALM4DATAVERSE_PACKAGE_OPERATION=BUILD_VALIDATION'
        Should -Invoke Import-DataverseSolution -Times 0 -Exactly
    }

    It 'fails before invoking PAC when the generated package is missing' {
        Remove-Item -LiteralPath (Join-Path $TestDrive 'ALM4Dataverse.PackageDeployer.pdpkg.zip')

        { & $script:deployScript -ArtifactsPath $TestDrive } |
            Should -Throw '*usePackageDeployer = `$true*package*was not found*'
        Should -Invoke Invoke-DeploymentTestPac -Times 0 -Exactly
    }

    It 'rejects a non-Boolean usePackageDeployer setting' {
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    usePackageDeployer = 'true'
    hooks = @{}
}
'@
        { & $script:deployScript -ArtifactsPath $TestDrive } | Should -Throw '*usePackageDeployer must be*'
        Should -Invoke Invoke-DeploymentTestPac -Times 0 -Exactly
    }

    It 'requires an explicit target environment for package deployment' {
        Remove-Item Env:DATAVERSE_URL

        { & $script:deployScript -ArtifactsPath $TestDrive } |
            Should -Throw '*DATAVERSE_URL is required for package deployment*'
        Should -Invoke Invoke-DeploymentTestPac -Times 0 -Exactly
    }

    It 'reports PAC package deployment failures and output' {
        Mock Invoke-DeploymentTestPac {
            $global:LASTEXITCODE = 42
            'Package deployment failed'
        }

        { & $script:deployScript -ArtifactsPath $TestDrive } |
            Should -Throw '*pac package deploy failed with exit code 42*Package deployment failed*'
    }
}
