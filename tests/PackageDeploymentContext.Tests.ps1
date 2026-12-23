BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/package-deployment-context.ps1')
    $script:wrapperSource = Join-Path $script:repoRoot 'ALM4Dataverse.PackageDeployer/Deploy-Package.ps1'
    $script:templateSource = Join-Path $script:repoRoot 'ALM4Dataverse.PackageDeployer/DEPLOY.md.template'

    function Initialize-TestPackageZip {
        param(
            [Parameter(Mandatory)][string]$Path,
            [Parameter(Mandatory)][string]$CustomizationsXml
        )
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
        if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
        $archive = [System.IO.Compression.ZipFile]::Open($Path, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entry = $archive.CreateEntry('customizations.xml')
            $writer = [System.IO.StreamWriter]::new($entry.Open())
            try { $writer.Write($CustomizationsXml) } finally { $writer.Dispose() }
        }
        finally { $archive.Dispose() }
    }

    function Initialize-TestFakeExecutable {
        param(
            [Parameter(Mandatory)][string]$Root,
            [Parameter(Mandatory)][string]$Name,
            [Parameter(Mandatory)][string]$ScriptPath
        )
        $pwshPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        if ($IsWindows) {
            Set-Content -LiteralPath (Join-Path $Root "$Name.cmd") -Value "@echo off`r`n`"$pwshPath`" -NoProfile -File `"$ScriptPath`" %*`r`n"
        }
        else {
            $executablePath = Join-Path $Root $Name
            Set-Content -LiteralPath $executablePath -Value "#!/bin/sh`nexec `"$pwshPath`" -NoProfile -File `"$ScriptPath`" `"`$@`"`n"
            [System.IO.File]::SetUnixFileMode($executablePath, [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite -bor [System.IO.UnixFileMode]::UserExecute)
        }
    }

    function Initialize-TestFakePacDirectory {
        param(
            [Parameter(Mandatory)][string]$Root,
            [switch]$WithoutAzureCli
        )
        New-Item -ItemType Directory -Path $Root -Force | Out-Null
        $logPath = Join-Path $Root 'pac-call.jsonl'
        $scriptPath = Join-Path $Root 'fake-pac.ps1'
        Set-Content -LiteralPath $scriptPath -Value @'
$arguments = @($args)
$envNames = @(
    'ALM_ENVIRONMENT_NAME', 'ALM4DATAVERSE_OUTER_ARTIFACTS_PATH', 'ALM4DATAVERSE_PACKAGE_OPERATION',
    'DATAVERSE_CONNECTION_REFS', 'DataverseConnRef_Test', 'DataverseEnvVar_Endpoint',
    'DataverseEnvVar_contoso_Endpoint', 'DataverseEnvVar_contoso_Secret',
    'DataverseServiceAccountUpn', 'AltOwner', 'CUSTOM_VARIABLE'
)
$values = @{}
foreach ($name in $envNames) { $values[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
$record = [ordered]@{ Tool = 'pac'; Arguments = $arguments; Environment = $values }
Add-Content -LiteralPath $env:FAKE_PAC_LOG -Value ($record | ConvertTo-Json -Depth 10 -Compress) -Encoding utf8
if ($arguments.Count -ge 2 -and $arguments[0] -eq 'auth') {
    $stateFile = "$env:FAKE_PAC_LOG.profiles"
    $profileName = ''
    $nameIndex = [Array]::IndexOf($arguments, '--name')
    if ($nameIndex -ge 0 -and $arguments.Count -gt ($nameIndex + 1)) { $profileName = [string]$arguments[$nameIndex + 1] }
    switch ($arguments[1]) {
        'who' {
            Write-Output 'Connected as Managed Identity'
            Write-Output 'Type: AzureIdentity'
            Write-Output 'User: user@contoso.example'
            exit 0
        }
        'list' {
            $leftoverProfiles = @()
            if (Test-Path -LiteralPath $stateFile -PathType Leaf) { $leftoverProfiles = @(Get-Content -LiteralPath $stateFile | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) }
            if ($env:FAKE_PAC_NO_PROFILES -ne 'yes') {
                $activeIndex = if ($env:FAKE_PAC_ACTIVE_INDEX) { $env:FAKE_PAC_ACTIVE_INDEX } else { '1' }
                Write-Output 'Index Active Kind      Name                        User             Cloud  Type            Environment Environment Url'
                Write-Output "[$activeIndex]   *      UNIVERSAL Existing Profile          user@contoso.example Public User"
            }
            elseif ($leftoverProfiles.Count -gt 0) {
                Write-Output 'Index Active Kind      Name                        User             Cloud  Type            Environment Environment Url'
            }
            $nextIndex = 2
            foreach ($leftoverProfile in $leftoverProfiles) {
                Write-Output "[$nextIndex]   *      UNIVERSAL $leftoverProfile"
                $nextIndex++
            }
            exit 0
        }
        'create' {
            $isManagedIdentity = $arguments -contains '--managedIdentity'
            if ($isManagedIdentity) {
                $shouldFail = $env:FAKE_PAC_MANAGED_IDENTITY_EXIT -eq 'fail'
                if ($env:FAKE_PAC_MANAGED_IDENTITY_EXIT -eq 'fail-once') {
                    $failureMarker = "$env:FAKE_PAC_LOG.managed-failed-once"
                    if (-not (Test-Path -LiteralPath $failureMarker -PathType Leaf)) {
                        Set-Content -LiteralPath $failureMarker -Value '1' -Encoding utf8
                        $shouldFail = $true
                    }
                }
                if ($shouldFail) {
                    if ($env:FAKE_PAC_LEAVE_PROFILE_ON_CREATE_FAIL -eq 'yes' -and $profileName) { Add-Content -LiteralPath $stateFile -Value $profileName -Encoding utf8 }
                    Write-Output 'fake DefaultAzureCredential failure'
                    exit 9
                }
                if ($env:FAKE_PAC_TOKEN_CACHE_FILE) { Set-Content -LiteralPath $env:FAKE_PAC_TOKEN_CACHE_FILE -Value 'fake interactive token cache' -Encoding utf8 }
                if ($env:FAKE_PAC_AUTH_PROFILES_FILE) {
                    Set-Content -LiteralPath $env:FAKE_PAC_AUTH_PROFILES_FILE -Value 'fake interactive auth profiles' -Encoding utf8
                    $fakeStateDirectory = Split-Path -Parent $env:FAKE_PAC_AUTH_PROFILES_FILE
                    Set-Content -LiteralPath (Join-Path $fakeStateDirectory 'tokencache_spn_msalv3.dat') -Value 'fake spn token cache' -Encoding utf8
                    Set-Content -LiteralPath (Join-Path $fakeStateDirectory 'pac.spn.cache.dat') -Value 'fake spn cache' -Encoding utf8
                }
                Write-Output 'fake default Azure credential sign-in output'
            }
            else {
                Write-Output 'fake Power Platform CLI sign-in prompt'
            }
            exit 0
        }
        'delete' {
            if ($env:FAKE_PAC_DELETE_EXIT -eq 'fail') { Write-Output 'fake pac auth delete failure'; exit 6 }
            if ($profileName -and (Test-Path -LiteralPath $stateFile -PathType Leaf)) {
                $remaining = @(Get-Content -LiteralPath $stateFile | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and $_ -ne $profileName })
                if ($remaining.Count -gt 0) { Set-Content -LiteralPath $stateFile -Value $remaining -Encoding utf8 } else { Remove-Item -LiteralPath $stateFile -Force }
            }
            Write-Output 'fake pac auth delete output'
            exit 0
        }
        'select' {
            if ($env:FAKE_PAC_SELECT_EXIT -eq 'fail') { Write-Output 'fake pac auth select failure'; exit 8 }
            Write-Output 'fake pac auth select output'
            exit 0
        }
    }
}
if ($arguments.Count -ge 2 -and $arguments[0] -eq 'package' -and $arguments[1] -eq 'deploy') {
    Write-Output 'fake pac package deploy output'
    if ($env:FAKE_PAC_EXIT -eq 'fail') { exit 7 }
    exit 0
}
Write-Output 'fake pac command output'
exit 0
'@
        Initialize-TestFakeExecutable -Root $Root -Name 'pac' -ScriptPath $scriptPath
        if (-not $WithoutAzureCli) {
            $azScriptPath = Join-Path $Root 'fake-az.ps1'
            Set-Content -LiteralPath $azScriptPath -Value @'
$arguments = @($args)
$record = [ordered]@{ Tool = 'az'; Arguments = $arguments }
Add-Content -LiteralPath $env:FAKE_PAC_LOG -Value ($record | ConvertTo-Json -Depth 5 -Compress) -Encoding utf8
if ($arguments.Count -ge 1 -and $arguments[0] -eq 'login') {
    if ($env:FAKE_AZ_LOGIN_EXIT -eq 'fail') { Write-Output 'fake Azure CLI login failure'; exit 11 }
    Write-Output 'fake Azure CLI interactive sign-in prompt'
    exit 0
}
Write-Output 'fake az command output'
exit 0
'@
            Initialize-TestFakeExecutable -Root $Root -Name 'az' -ScriptPath $azScriptPath
        }
        return [pscustomobject]@{ Directory = $Root; LogPath = $logPath }
    }

    function Get-FakeCommandRecord {
        param([Parameter(Mandatory)][string]$LogPath)
        if (-not (Test-Path -LiteralPath $LogPath -PathType Leaf)) { return @() }
        return @(Get-Content -LiteralPath $LogPath | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_ | ConvertFrom-Json -AsHashtable })
    }

    function Get-FakePacRecord {
        param(
            [Parameter(Mandatory)][string]$LogPath,
            [Parameter(Mandatory)][string]$Command
        )
        $expected = @($Command.Split(' ', [System.StringSplitOptions]::RemoveEmptyEntries))
        foreach ($record in @(Get-FakeCommandRecord -LogPath $LogPath)) {
            if ([string]$record['Tool'] -ne 'pac') { continue }
            $arguments = @($record['Arguments'])
            if ($arguments.Count -lt $expected.Count) { continue }
            $matchesCommand = $true
            for ($index = 0; $index -lt $expected.Count; $index++) {
                if ([string]$arguments[$index] -ne $expected[$index]) { $matchesCommand = $false; break }
            }
            if ($matchesCommand) { return $record }
        }
        return $null
    }

    function Initialize-TestPackageWrapperRoot {
        param([Parameter(Mandatory)][string]$Root)
        New-Item -ItemType Directory -Path $Root -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $Root 'ALM4Dataverse.PackageDeployer.pdpkg.zip') -Value 'package'
        Set-Content -LiteralPath (Join-Path $Root 'alm-config.psd1') -Value @'
@{
    solutions = @(
        @{ name = 'Core' }
        @{ name = 'Sales'; serviceAccountUpnConfigKey = 'AltOwner' }
    )
}
'@
        return $script:wrapperSource
    }
}

Describe 'Package deployment context discovery' {
    It 'reads exact connection references and environment-variable definitions from a packed solution' {
        $root = Join-Path $TestDrive 'packed'
        $packagePath = Join-Path $root 'solutions/Core_managed.zip'
        Initialize-TestPackageZip -Path $packagePath -CustomizationsXml @'
<ImportExportXml>
  <connectionreferences>
    <connectionreference>
      <connectionreferencelogicalname>contoso_shared_abc</connectionreferencelogicalname>
      <connectionreferencedisplayname>Contoso SharePoint</connectionreferencedisplayname>
    </connectionreference>
  </connectionreferences>
  <environmentvariabledefinitions>
    <environmentvariabledefinition>
      <schemaname>contoso_Endpoint</schemaname>
      <displayname>Contoso Endpoint</displayname>
      <type>100000000</type>
    </environmentvariabledefinition>
    <environmentvariabledefinition>
      <schemaname>contoso_Secret</schemaname>
      <displayname>Contoso Secret</displayname>
      <type>100000005</type>
    </environmentvariabledefinition>
    <environmentvariabledefinition>
      <schemaname>contoso_Optional</schemaname>
      <displayname>Contoso Optional</displayname>
      <type>100000000</type>
      <defaultvalue>default-value</defaultvalue>
    </environmentvariabledefinition>
  </environmentvariabledefinitions>
</ImportExportXml>
'@

        $requirements = @(Get-AlmPackageDeploymentSolutionResourceRequirement -SolutionName 'Core' -PackagePath $packagePath)

        $requirements.Count | Should -Be 4
        ($requirements | Where-Object Kind -eq 'Connection reference').Name | Should -Be 'contoso_shared_abc'
        ($requirements | Where-Object Kind -eq 'Connection reference').DisplayName | Should -Be 'Contoso SharePoint'
        ($requirements | Where-Object Name -eq 'contoso_Endpoint').IsSensitive | Should -BeFalse
        ($requirements | Where-Object Name -eq 'contoso_Secret').IsSensitive | Should -BeTrue
        ($requirements | Where-Object Name -eq 'contoso_Optional').HasDefaultValue | Should -BeTrue
    }

    It 'reads customizations from an unpacked source and skips malformed XML' {
        $root = Join-Path $TestDrive 'unpacked'
        $solution = Join-Path $root 'solutions/Core'
        New-Item -ItemType Directory -Path (Join-Path $solution 'Other') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solution 'Other/Customizations.xml') -Value @'
<ImportExportXml><connectionreferences><connectionreference><connectionreferencelogicalname>source_ref</connectionreferencelogicalname></connectionreference></connectionreferences></ImportExportXml>
'@

        $requirements = @(Get-AlmPackageDeploymentSolutionResourceRequirement -SolutionName 'Core' -SourceDirectory $root)
        $requirements.Count | Should -Be 1
        $requirements[0].Name | Should -Be 'source_ref'

        $malformedRoot = Join-Path $TestDrive 'malformed'
        $malformedSolution = Join-Path $malformedRoot 'solutions/Core'
        New-Item -ItemType Directory -Path $malformedSolution -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $malformedSolution 'customizations.xml') -Value '<ImportExportXml><connectionreferences>'
        @(Get-AlmPackageDeploymentSolutionResourceRequirement -SolutionName 'Core' -SourceDirectory $malformedRoot).Count | Should -Be 0
    }

    It 'builds exact feature requirements, context example and guide' {
        $root = Join-Path $TestDrive 'artifact'
        New-Item -ItemType Directory -Path (Join-Path $root 'solutions'), (Join-Path $root 'fabric/sales'), (Join-Path $root 'cmr-apps/portal'), (Join-Path $root 'hooks') -Force | Out-Null
        Initialize-TestPackageZip -Path (Join-Path $root 'solutions/Core_managed.zip') -CustomizationsXml @'
<ImportExportXml>
  <connectionreferences>
    <connectionreference><connectionreferencelogicalname>contoso_shared_abc</connectionreferencelogicalname><connectionreferencedisplayname>Contoso SharePoint</connectionreferencedisplayname></connectionreference>
  </connectionreferences>
  <environmentvariabledefinitions>
    <environmentvariabledefinition><schemaname>contoso_Endpoint</schemaname><displayname>Contoso Endpoint</displayname><type>100000000</type></environmentvariabledefinition>
    <environmentvariabledefinition><schemaname>contoso_Secret</schemaname><displayname>Contoso Secret</displayname><type>100000005</type></environmentvariabledefinition>
  </environmentvariabledefinitions>
</ImportExportXml>
'@
        Set-Content -LiteralPath (Join-Path $root 'fabric/sales/parameter.yml') -Value 'environment: TEST: source: $ENV:FABRIC_SOURCE_ID'
        Set-Content -LiteralPath (Join-Path $root 'cmr-apps/portal/cmr-app.json') -Value (@{
                connectionReferences = @(@{ name = 'shared_ref'; usedSharedConnection = $true })
                targetDisplayName = 'Portal - $(ALM_ENVIRONMENT_NAME)'
            } | ConvertTo-Json -Depth 5)
        Set-Content -LiteralPath (Join-Path $root 'hooks/postdeploy.ps1') -Value 'param($Context); $env:CONTOSO_HOOK_VALUE; $Env:CONTOSO_CASE_VALUE; ${env:CONTOSO_BRACED_VALUE}; [Environment]::GetEnvironmentVariable(''CONTOSO_OTHER'')'
        $config = @{
            solutions = @(
                @{ name = 'Core'; managedIdentities = @(@{ name = 'identity'; applicationId = '$(CONTOSO_APP_ID)'; tenantId = '$(AZURE_TENANT_ID)' }) }
                @{ name = 'Sales'; serviceAccountUpnConfigKey = 'AltOwner' }
            )
            modules = @(@{
                    type = 'bicep'
                    path = 'infra/main.bicep'
                    scope = @{ type = 'resourceGroup'; subscriptionId = 'AZURE_SUB_ID'; resourceGroup = @{ env = 'AZURE_RG_NAME' } }
                    parameters = @{ location = @{ env = 'AZURE_LOCATION'; optional = $true }; environmentName = 'TARGET_ENVIRONMENT' }
                })
            fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'; parameterFile = 'parameter.yml' }) }
            sharepointpnp = @{ siteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'; sets = @(@{ name = 'core'; path = 'sharepoint/core'; siteUrlEnvironmentVariable = 'SHAREPOINT_CORE_URL' }) }
            cmrApps = @(@{ key = 'portal'; displayName = 'Portal - $(ALM_ENVIRONMENT_NAME)'; roleAssignments = @(@{ role = 'MicrosoftAppReader'; principals = @('$(CMR_PRINCIPAL)') }) })
            playwright = @{ enabled = $true; accountAuthentication = 'Password'; accounts = @('maker'); environments = @('TEST') }
            hooks = @{ postDeploy = @('hooks/postdeploy.ps1') }
            organizationSettings = @{ contoso_setting = '$(ORG_SETTING)' }
            securityAssignments = @{ excludeEnvironments = @('Build-*') }
            deploymentAssurance = @{ backup = @{ environments = @('PROD') } }
            classicPowerPagesSites = @(@{ name = 'Portal'; deploymentProfiles = @{ TEST = 'test' } })
        }

        $context = Get-AlmPackageDeploymentContext -Config $config -ArtifactRoot $root -SourceDirectory $root

        $context.Solutions | Should -Be @('Core', 'Sales')
        ($context.ServiceAccountRequirements | Where-Object Key -eq 'DataverseServiceAccountUpn').Solutions | Should -Be @('Core')
        ($context.ServiceAccountRequirements | Where-Object Key -eq 'AltOwner').Solutions | Should -Be @('Sales')
        ($context.ConnectionReferences | Where-Object Name -eq 'contoso_shared_abc').Solutions | Should -Be @('Core')
        ($context.EnvironmentVariables | Where-Object Name -eq 'contoso_Secret').IsSensitive | Should -BeTrue
        $variableNames = @($context.Variables.Name)
        $variableNames | Should -Contain 'FABRIC_WORKSPACE_SALES'
        $variableNames | Should -Contain 'FABRIC_SOURCE_ID'
        $variableNames | Should -Contain 'SHAREPOINT_CORE_URL'
        $variableNames | Should -Contain 'CMR_CONNECTION_REF_portal'
        $variableNames | Should -Contain 'CMR_PRINCIPAL'
        $variableNames | Should -Contain 'ALM_TEST_MAKER_USERNAME'
        $variableNames | Should -Contain 'ALM_TEST_MAKER_PASSWORD'
        $variableNames | Should -Contain 'AZURE_SUB_ID'
        $variableNames | Should -Contain 'TARGET_ENVIRONMENT'
        $variableNames | Should -Contain 'CONTOSO_APP_ID'
        $variableNames | Should -Contain 'ORG_SETTING'
        $variableNames | Should -Contain 'CONTOSO_HOOK_VALUE'
        $variableNames | Should -Contain 'CONTOSO_CASE_VALUE'
        $variableNames | Should -Contain 'CONTOSO_BRACED_VALUE'
        $variableNames | Should -Contain 'CONTOSO_OTHER'
        ($context.Variables | Where-Object Name -eq 'ALM_TEST_MAKER_PASSWORD').IsSensitive | Should -BeTrue
        ($context.Variables | Where-Object Name -eq 'AZURE_LOCATION').Optional | Should -BeTrue
        $context.TargetNameUses.Count | Should -BeGreaterThan 0
        $context.AdditionalAccess.Count | Should -BeGreaterThan 0

        $json = New-AlmPackageDeployerContextExampleJson -Context $context | ConvertFrom-Json -AsHashtable
        $json['serviceAccountUpn'] | Should -Be '<service-account-upn>'
        $json['serviceAccounts']['AltOwner'] | Should -Be '<owner-upn-for-AltOwner>'
        $json['connectionReferences']['contoso_shared_abc'] | Should -Be '<connection-id>'
        $json['environmentVariables']['contoso_Endpoint'] | Should -Be '<value>'
        $json['environmentVariables']['contoso_Secret'] | Should -Be '${env:CONTOSO_SECRET}'
        $json['variables']['ALM_TEST_MAKER_PASSWORD'] | Should -Be '${env:ALM_TEST_MAKER_PASSWORD}'
        $json['targetName'] | Should -Be '<target-name-when-instructed>'

        $readme = New-AlmPackageDeployerReadme -Context $context -TemplatePath $script:templateSource
        $readme | Should -Match 'contoso_shared_abc'
        $readme | Should -Match 'contoso_Endpoint'
        $readme | Should -Match 'contoso_Secret'
        $readme | Should -Match 'CMR_CONNECTION_REF_portal'
        $readme | Should -Match 'AltOwner'
        $readme | Should -Not -Match '\{\{'
    }

    It 'writes wrapper, example context and guide beside the package' {
        $root = Join-Path $TestDrive 'write-files'
        $templateRoot = Join-Path $TestDrive 'templates'
        New-Item -ItemType Directory -Path $root, $templateRoot -Force | Out-Null
        Copy-Item -LiteralPath $script:wrapperSource -Destination (Join-Path $templateRoot 'Deploy-Package.ps1')
        Copy-Item -LiteralPath $script:templateSource -Destination (Join-Path $templateRoot 'DEPLOY.md.template')
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Core' }) }"
        New-Item -ItemType Directory -Path (Join-Path $root 'solutions') -Force | Out-Null

        $context = Write-AlmPackageDeployerCustomerFiles -Config @{ solutions = @(@{ name = 'Core' }) } -ArtifactRoot $root -SourceDirectory $root -TemplateDirectory $templateRoot

        $context.Solutions | Should -Be @('Core')
        Test-Path (Join-Path $root 'Deploy-Package.ps1') | Should -BeTrue
        Test-Path (Join-Path $root 'deployment-context.example.json') | Should -BeTrue
        Test-Path (Join-Path $root 'DEPLOY.md') | Should -BeTrue
        { Write-AlmPackageDeployerCustomerFiles -Config @{ solutions = @(@{ name = 'Core' }) } -ArtifactRoot $root -TemplateDirectory (Join-Path $TestDrive 'missing') } |
            Should -Throw '*wrapper template*not found*'
    }
}

Describe 'Customer package deployment wrapper' {
    BeforeEach {
        $script:savedPath = $env:PATH
        $script:savedFakeLog = $env:FAKE_PAC_LOG
        $script:savedFakeExit = $env:FAKE_PAC_EXIT
        $script:savedFakeActiveIndex = $env:FAKE_PAC_ACTIVE_INDEX
        $script:savedFakeNoProfiles = $env:FAKE_PAC_NO_PROFILES
        $script:savedFakeManagedIdentityExit = $env:FAKE_PAC_MANAGED_IDENTITY_EXIT
        $script:savedFakeInteractiveExit = $env:FAKE_PAC_INTERACTIVE_EXIT
        $script:savedFakeLeaveProfile = $env:FAKE_PAC_LEAVE_PROFILE_ON_CREATE_FAIL
        $script:savedFakeAzLoginExit = $env:FAKE_AZ_LOGIN_EXIT
        $script:savedFakeTokenCacheFile = $env:FAKE_PAC_TOKEN_CACHE_FILE
        $script:savedFakeAuthProfilesFile = $env:FAKE_PAC_AUTH_PROFILES_FILE
        $script:savedFakeDeleteExit = $env:FAKE_PAC_DELETE_EXIT
        $script:savedFakeSelectExit = $env:FAKE_PAC_SELECT_EXIT
        $script:savedCi = $env:CI
        $script:savedGitHubActions = $env:GITHUB_ACTIONS
        $script:savedTfBuild = $env:TF_BUILD
        $script:savedSecret = $env:PACKAGE_TEST_SECRET
        $script:savedHook = $env:PACKAGE_TEST_HOOK
        $script:root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:fakePac = Initialize-TestFakePacDirectory -Root (Join-Path $script:root 'tools')
        $env:FAKE_PAC_LOG = $script:fakePac.LogPath
        $env:FAKE_PAC_EXIT = 'ok'
        $env:FAKE_PAC_ACTIVE_INDEX = '1'
        $env:FAKE_PAC_NO_PROFILES = 'no'
        $env:FAKE_PAC_MANAGED_IDENTITY_EXIT = 'ok'
        $env:FAKE_PAC_INTERACTIVE_EXIT = 'ok'
        $env:FAKE_PAC_LEAVE_PROFILE_ON_CREATE_FAIL = 'no'
        $env:FAKE_AZ_LOGIN_EXIT = 'ok'
        Remove-Item -LiteralPath 'Env:FAKE_PAC_TOKEN_CACHE_FILE' -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath 'Env:FAKE_PAC_AUTH_PROFILES_FILE' -ErrorAction SilentlyContinue
        $env:FAKE_PAC_DELETE_EXIT = 'ok'
        $env:FAKE_PAC_SELECT_EXIT = 'ok'
        Remove-Item -LiteralPath 'Env:CI' -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath 'Env:GITHUB_ACTIONS' -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath 'Env:TF_BUILD' -ErrorAction SilentlyContinue
        $env:PATH = "$($script:fakePac.Directory)$([System.IO.Path]::PathSeparator)$($script:savedPath)"
        $script:artifactRoot = Join-Path $script:root 'artifact'
        $script:wrapper = Initialize-TestPackageWrapperRoot -Root $script:artifactRoot
    }

    AfterEach {
        $env:PATH = $script:savedPath
        foreach ($savedEnvironment in @(
                @{ Name = 'FAKE_PAC_LOG'; Value = $script:savedFakeLog },
                @{ Name = 'FAKE_PAC_EXIT'; Value = $script:savedFakeExit },
                @{ Name = 'FAKE_PAC_ACTIVE_INDEX'; Value = $script:savedFakeActiveIndex },
                @{ Name = 'FAKE_PAC_NO_PROFILES'; Value = $script:savedFakeNoProfiles },
                @{ Name = 'FAKE_PAC_MANAGED_IDENTITY_EXIT'; Value = $script:savedFakeManagedIdentityExit },
                @{ Name = 'FAKE_PAC_INTERACTIVE_EXIT'; Value = $script:savedFakeInteractiveExit },
                @{ Name = 'FAKE_PAC_LEAVE_PROFILE_ON_CREATE_FAIL'; Value = $script:savedFakeLeaveProfile },
                @{ Name = 'FAKE_AZ_LOGIN_EXIT'; Value = $script:savedFakeAzLoginExit },
                @{ Name = 'FAKE_PAC_TOKEN_CACHE_FILE'; Value = $script:savedFakeTokenCacheFile },
                @{ Name = 'FAKE_PAC_AUTH_PROFILES_FILE'; Value = $script:savedFakeAuthProfilesFile },
                @{ Name = 'FAKE_PAC_DELETE_EXIT'; Value = $script:savedFakeDeleteExit },
                @{ Name = 'FAKE_PAC_SELECT_EXIT'; Value = $script:savedFakeSelectExit },
                @{ Name = 'CI'; Value = $script:savedCi },
                @{ Name = 'GITHUB_ACTIONS'; Value = $script:savedGitHubActions },
                @{ Name = 'TF_BUILD'; Value = $script:savedTfBuild },
                @{ Name = 'PACKAGE_TEST_SECRET'; Value = $script:savedSecret },
                @{ Name = 'PACKAGE_TEST_HOOK'; Value = $script:savedHook }
            )) {
            if ($null -eq $savedEnvironment.Value) {
                Remove-Item -LiteralPath "Env:$($savedEnvironment.Name)" -ErrorAction SilentlyContinue
            }
            else {
                [Environment]::SetEnvironmentVariable($savedEnvironment.Name, [string]$savedEnvironment.Value, 'Process')
            }
        }
    }

    It 'uses DefaultAzureCredential and removes the temporary PAC profile after deployment' {
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl       = 'https://customer-test.crm.dynamics.com'
            serviceAccountUpn    = 'svc-app@contoso.example'
            serviceAccounts      = @{ AltOwner = 'owner@contoso.example' }
            environmentVariables = @{ contoso_Endpoint = 'https://api.example.com' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        $wrapperOutput = & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath 6>&1 | Out-String

        $wrapperOutput | Should -Match 'Detected an existing Azure login: Managed Identity \(type: AzureIdentity, user: user@contoso\.example\)'
        $createRecord = Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth create'
        $createRecord | Should -Not -BeNullOrEmpty
        $createRecord['Arguments'] | Should -Contain '--managedIdentity'
        $createRecord['Arguments'] | Should -Contain '--environment'
        $createRecord['Arguments'] | Should -Contain 'https://customer-test.crm.dynamics.com'
        $profileNameIndex = [Array]::IndexOf(@($createRecord['Arguments']), '--name') + 1
        $profileName = [string]$createRecord['Arguments'][$profileNameIndex]
        $profileName | Should -Match '^ALM4D-Pkg-[0-9a-f]{8}$'
        $deleteRecord = Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth delete'
        $deleteRecord | Should -Not -BeNullOrEmpty
        $deleteRecord['Arguments'] | Should -Contain $profileName
        $selectRecord = Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth select'
        $selectRecord | Should -Not -BeNullOrEmpty
        $selectRecord['Arguments'] | Should -Contain '--index'
        $selectRecord['Arguments'] | Should -Contain '1'
    }

    It 'restores the PAC profiles and token cache after sign-in' {
        $env:FAKE_PAC_MANAGED_IDENTITY_EXIT = 'fail-once'
        $nestedRoot = Join-Path (Join-Path $script:root 'PowerAppsCLI') 'tools'
        $nestedFakePac = Initialize-TestFakePacDirectory -Root $nestedRoot
        $stateDirectory = Split-Path -Parent $nestedRoot
        $cachePath = Join-Path $stateDirectory 'tokencache_msalv3.dat'
        $authProfilesPath = Join-Path $stateDirectory 'authprofiles_v2.json'
        $spnCachePath = Join-Path $stateDirectory 'tokencache_spn_msalv3.dat'
        $spnSecretCachePath = Join-Path $stateDirectory 'pac.spn.cache.dat'
        Set-Content -LiteralPath $cachePath -Value 'original-cache' -Encoding utf8
        Set-Content -LiteralPath $authProfilesPath -Value '{"Profiles":[{"Name":"Existing Profile"}]}' -Encoding utf8
        Set-Content -LiteralPath $spnCachePath -Value 'original-spn-cache' -Encoding utf8
        Set-Content -LiteralPath $spnSecretCachePath -Value 'original-spn-secret-cache' -Encoding utf8
        $originalBytes = [System.IO.File]::ReadAllBytes($cachePath)
        $originalAuthProfilesBytes = [System.IO.File]::ReadAllBytes($authProfilesPath)
        $originalSpnBytes = [System.IO.File]::ReadAllBytes($spnCachePath)
        $originalSpnSecretBytes = [System.IO.File]::ReadAllBytes($spnSecretCachePath)
        $env:PATH = "$($nestedFakePac.Directory)$([System.IO.Path]::PathSeparator)$($script:savedPath)"
        $env:FAKE_PAC_LOG = $nestedFakePac.LogPath
        $env:FAKE_PAC_TOKEN_CACHE_FILE = $cachePath
        $env:FAKE_PAC_AUTH_PROFILES_FILE = $authProfilesPath
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl    = 'https://customer-test.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath

        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($cachePath)) | Should -Be ([Convert]::ToBase64String($originalBytes))
        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($authProfilesPath)) | Should -Be ([Convert]::ToBase64String($originalAuthProfilesBytes))
        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($spnCachePath)) | Should -Be ([Convert]::ToBase64String($originalSpnBytes))
        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($spnSecretCachePath)) | Should -Be ([Convert]::ToBase64String($originalSpnSecretBytes))
        Get-FakePacRecord -LogPath $nestedFakePac.LogPath -Command 'package deploy' | Should -Not -BeNullOrEmpty
    }

    It 'falls back to the Azure CLI sign-in prompt when DefaultAzureCredential is unavailable' {
        $env:FAKE_PAC_MANAGED_IDENTITY_EXIT = 'fail-once'
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl       = 'https://customer-test.crm.dynamics.com'
            serviceAccountUpn    = 'svc-app@contoso.example'
            serviceAccounts      = @{ AltOwner = 'owner@contoso.example' }
            environmentVariables = @{ contoso_Endpoint = 'https://api.example.com' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        $wrapperOutput = & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath 6>&1 | Out-String

        $wrapperOutput | Should -Match 'No existing non-interactive Azure login was detected\. Starting Azure CLI sign-in'
        $wrapperOutput | Should -Match 'fake Azure CLI interactive sign-in prompt'
        $azRecords = @(Get-FakeCommandRecord -LogPath $script:fakePac.LogPath | Where-Object {
                $_.Tool -eq 'az' -and @($_.Arguments).Count -ge 1 -and $_.Arguments[0] -eq 'login'
            })
        $azRecords.Count | Should -Be 1
        $azRecords[0]['Arguments'] | Should -Contain '--allow-no-subscriptions'
        $createRecords = @(Get-FakeCommandRecord -LogPath $script:fakePac.LogPath | Where-Object {
                $_.Tool -eq 'pac' -and @($_.Arguments).Count -ge 2 -and $_.Arguments[0] -eq 'auth' -and $_.Arguments[1] -eq 'create'
            })
        $createRecords.Count | Should -Be 2
        $createRecords[0]['Arguments'] | Should -Contain '--managedIdentity'
        $createRecords[1]['Arguments'] | Should -Contain '--managedIdentity'
        $createRecords[1]['Arguments'] | Should -Contain '--name'
        $createRecords[1]['Arguments'] | Should -Contain 'https://customer-test.crm.dynamics.com'
        Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'package deploy' | Should -Not -BeNullOrEmpty
        Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth delete' | Should -Not -BeNullOrEmpty
        Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth select' | Should -Not -BeNullOrEmpty
    }

    It 'does not select a previous PAC profile when none existed before deployment' {
        $env:FAKE_PAC_NO_PROFILES = 'yes'
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl    = 'https://customer-test.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath

        Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth create' | Should -Not -BeNullOrEmpty
        Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth delete' | Should -Not -BeNullOrEmpty
        Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth select' | Should -BeNullOrEmpty
    }

    It 'cleans up the temporary PAC profile when deployment fails' {
        $env:FAKE_PAC_EXIT = 'fail'
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*failed with exit code 7*'
        [Environment]::GetEnvironmentVariable('ALM_ENVIRONMENT_NAME', 'Process') | Should -BeNullOrEmpty
        $createRecord = Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth create'
        $createRecord | Should -Not -BeNullOrEmpty
        Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth delete' | Should -Not -BeNullOrEmpty
        Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth select' | Should -Not -BeNullOrEmpty
    }

    It 'reports temporary PAC profile cleanup failures' {
        $env:FAKE_PAC_DELETE_EXIT = 'fail'
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*temporary PAC authentication cleanup failed*Could not remove temporary PAC authentication profile*'
    }

    It 'cleans up a profile left behind by failed PAC sign-in attempts' {
        $env:FAKE_PAC_MANAGED_IDENTITY_EXIT = 'fail'
        $env:FAKE_PAC_LEAVE_PROFILE_ON_CREATE_FAIL = 'yes'
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*Azure CLI sign-in completed, but DefaultAzureCredential still could not authenticate Power Platform CLI*'
        $createRecords = @(Get-FakeCommandRecord -LogPath $script:fakePac.LogPath | Where-Object {
                $_.Tool -eq 'pac' -and @($_.Arguments).Count -ge 2 -and $_.Arguments[0] -eq 'auth' -and $_.Arguments[1] -eq 'create'
            })
        $createRecords.Count | Should -Be 2
        $profileNameIndex = [Array]::IndexOf(@($createRecords[0]['Arguments']), '--name') + 1
        $profileName = [string]$createRecords[0]['Arguments'][$profileNameIndex]
        $deleteRecord = Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth delete'
        $deleteRecord | Should -Not -BeNullOrEmpty
        $deleteRecord['Arguments'] | Should -Contain $profileName
        $selectRecord = Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth select'
        $selectRecord | Should -Not -BeNullOrEmpty
        $stateFile = "$($script:fakePac.LogPath).profiles"
        if (Test-Path -LiteralPath $stateFile -PathType Leaf) {
            (Get-Content -LiteralPath $stateFile -Raw) | Should -Not -Match 'ALM4D-Pkg-'
        }
    }

    It 'skips interactive sign-in when non-interactive is requested or CI is detected' {
        $env:FAKE_PAC_MANAGED_IDENTITY_EXIT = 'fail'
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath -NonInteractive } | Should -Throw '*Could not authenticate to Power Platform CLI using non-interactive Azure credentials*'
        $firstCreateRecords = @(Get-FakeCommandRecord -LogPath $script:fakePac.LogPath | Where-Object {
                $_.Tool -eq 'pac' -and @($_.Arguments).Count -ge 2 -and $_.Arguments[0] -eq 'auth' -and $_.Arguments[1] -eq 'create'
            })
        $firstCreateRecords.Count | Should -Be 1
        @(Get-FakeCommandRecord -LogPath $script:fakePac.LogPath | Where-Object { $_.Tool -eq 'az' }).Count | Should -Be 0
        Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'package deploy' | Should -BeNullOrEmpty

        Remove-Item -LiteralPath $script:fakePac.LogPath -Force -ErrorAction SilentlyContinue
        $env:CI = 'true'
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*Could not authenticate to Power Platform CLI using non-interactive Azure credentials*'
        $ciCreateRecords = @(Get-FakeCommandRecord -LogPath $script:fakePac.LogPath | Where-Object {
                $_.Tool -eq 'pac' -and @($_.Arguments).Count -ge 2 -and $_.Arguments[0] -eq 'auth' -and $_.Arguments[1] -eq 'create'
            })
        $ciCreateRecords.Count | Should -Be 1
        @(Get-FakeCommandRecord -LogPath $script:fakePac.LogPath | Where-Object { $_.Tool -eq 'az' }).Count | Should -Be 0
    }

    It 'reports authentication failures without running deployment' {
        $env:FAKE_PAC_MANAGED_IDENTITY_EXIT = 'fail'
        $env:FAKE_AZ_LOGIN_EXIT = 'fail'
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*Azure CLI interactive sign-in did not complete (exit code 11)*'
        Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'package deploy' | Should -BeNullOrEmpty
        Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'auth delete' | Should -BeNullOrEmpty
    }

    It 'reports missing Azure CLI when interactive sign-in is needed' {
        $env:FAKE_PAC_MANAGED_IDENTITY_EXIT = 'fail'
        $toolsWithoutAz = Initialize-TestFakePacDirectory -Root (Join-Path $script:root 'tools-without-az') -WithoutAzureCli
        $env:PATH = $toolsWithoutAz.Directory
        $env:FAKE_PAC_LOG = $toolsWithoutAz.LogPath
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*Azure CLI (az) was not found on PATH*az login prompt*'
        Get-FakePacRecord -LogPath $toolsWithoutAz.LogPath -Command 'package deploy' | Should -BeNullOrEmpty
    }

    It 'maps a friendly context file to package deployment environment and preserves secrets from environment' {
        $env:PACKAGE_TEST_SECRET = 'secret-value'
        $env:PACKAGE_TEST_HOOK = 'hook-value'
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl        = 'https://customer-test.crm.dynamics.com/'
            targetName            = 'Customer TEST'
            serviceAccountUpn     = 'svc-app@contoso.example'
            serviceAccounts       = @{ AltOwner = 'owner@contoso.example' }
            connectionReferences  = @{ contoso_shared_abc = '00000000-0000-0000-0000-000000000001' }
            environmentVariables  = @{ contoso_Endpoint = 'https://api.example.com'; contoso_Secret = '${env:PACKAGE_TEST_SECRET}' }
            variables             = @{ CUSTOM_VARIABLE = '${env:PACKAGE_TEST_HOOK}' }
            operation             = 'BUILD_VALIDATION'
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath

        $record = Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'package deploy'
        $record | Should -Not -BeNullOrEmpty
        $record['Arguments'] | Should -Contain 'package'
        $record['Arguments'] | Should -Contain 'deploy'
        $record['Arguments'] | Should -Contain 'https://customer-test.crm.dynamics.com'
        $record['Arguments'] | Should -Contain '--logConsole'
        $record['Arguments'] | Should -Contain '--settings'
        $record['Arguments'] | Should -Contain 'ALM4DATAVERSE_PACKAGE_OPERATION=BUILD_VALIDATION'
        $record['Environment']['ALM_ENVIRONMENT_NAME'] | Should -Be 'Customer TEST'
        $record['Environment']['ALM4DATAVERSE_OUTER_ARTIFACTS_PATH'] | Should -Be (Join-Path $script:artifactRoot 'deployment-output')
        $record['Environment']['DataverseServiceAccountUpn'] | Should -Be 'svc-app@contoso.example'
        $record['Environment']['AltOwner'] | Should -Be 'owner@contoso.example'
        $record['Environment']['DataverseEnvVar_contoso_Endpoint'] | Should -Be 'https://api.example.com'
        $record['Environment']['DataverseEnvVar_contoso_Secret'] | Should -Be 'secret-value'
        $record['Environment']['CUSTOM_VARIABLE'] | Should -Be 'hook-value'
        $connectionRefs = $record['Environment']['DATAVERSE_CONNECTION_REFS'] | ConvertFrom-Json -AsHashtable
        $connectionRefs['contoso_shared_abc'] | Should -Be '00000000-0000-0000-0000-000000000001'
        Test-Path -LiteralPath (Join-Path $script:artifactRoot 'deployment-output') | Should -BeTrue
        [Environment]::GetEnvironmentVariable('DataverseEnvVar_contoso_Endpoint', 'Process') | Should -BeNullOrEmpty
        Test-Path -LiteralPath 'Env:DataverseEnvVar_contoso_Endpoint' | Should -BeFalse
    }

    It 'uses the URL host as the default target name for basic deployment' {
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl       = 'https://customer.crm.dynamics.com'
            serviceAccountUpn    = 'svc-app@contoso.example'
            serviceAccounts      = @{ AltOwner = 'owner@contoso.example' }
            environmentVariables = @{ contoso_Endpoint = 'https://api.example.com' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8

        & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath

        $record = Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'package deploy'
        $record['Environment']['ALM_ENVIRONMENT_NAME'] | Should -Be 'customer.crm.dynamics.com'
        $record['Arguments'] | Should -Not -Contain '--settings'
    }

    It 'rejects missing or unresolved context values with actionable messages' {
        {
            & $script:wrapper -PackageRoot $script:artifactRoot -EnvironmentUrl 'https://customer.crm.dynamics.com'
        } | Should -Throw '*serviceAccountUpn*'

        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl       = 'https://<your-environment>.crm.dynamics.com'
            serviceAccountUpn    = 'svc-app@contoso.example'
            serviceAccounts      = @{ AltOwner = 'owner@contoso.example' }
            environmentVariables = @{ contoso_Endpoint = 'https://api.example.com' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*placeholder*environmentUrl*'

        @{
            environmentUrl       = 'https://customer.crm.dynamics.com'
            serviceAccountUpn    = 'svc-app@contoso.example'
            serviceAccounts      = @{ AltOwner = 'owner@contoso.example' }
            environmentVariables = @{ contoso_Endpoint = '${env:MISSING_PACKAGE_TEST_VALUE}' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw "*MISSING_PACKAGE_TEST_VALUE*not set*"

        @{
            environmentUrl       = 'https://customer.crm.dynamics.com'
            serviceAccountUpn    = 'svc-app@contoso.example'
            environmentVariables = @{ contoso_Endpoint = 'https://api.example.com' }
            unexpected           = 'value'
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*unexpected*not supported*'

        @{
            environmentUrl       = 'https://customer.crm.dynamics.com'
            serviceAccountUpn    = 'svc-app@contoso.example'
            serviceAccounts      = @{ AltOwner = 'owner@contoso.example' }
            environmentVariables = 'not-an-object'
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*environmentVariables*must be a JSON object*'
    }

    It 'supports help and parameter overrides with a missing context file' {
        $helpOutput = & $script:wrapper -Help 6>&1 | Out-String
        $helpOutput | Should -Match 'Deploy this package'
        $helpOutput | Should -Match 'PackageRoot'
        $helpOutput | Should -Match 'az login'
        $helpOutput | Should -Match 'DefaultAzureCredential'
        $helpOutput | Should -Match 'Azure CLI interactive sign-in prompt'
        $helpOutput | Should -Match 'non-interactive Azure credential'
        $helpOutput | Should -Match 'NonInteractive'
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile (Join-Path $script:artifactRoot 'missing.json') } | Should -Throw '*was not found*'
        { & $script:wrapper -PackageRoot $script:artifactRoot } | Should -Throw '*environment URL is required*'
    }

    It 'reads the default context file and applies parameter overrides' {
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath -Encoding utf8
        $outputPath = Join-Path $script:root 'custom-output'

        & $script:wrapper -PackageRoot $script:artifactRoot -TargetName 'Override Target' -OutputPath $outputPath -Operation 'BUILD_VALIDATION'

        $record = Get-FakePacRecord -LogPath $script:fakePac.LogPath -Command 'package deploy'
        $record['Environment']['ALM_ENVIRONMENT_NAME'] | Should -Be 'Override Target'
        $record['Environment']['ALM4DATAVERSE_OUTER_ARTIFACTS_PATH'] | Should -Be $outputPath
        $record['Arguments'] | Should -Contain 'ALM4DATAVERSE_PACKAGE_OPERATION=BUILD_VALIDATION'
    }

    It 'rejects invalid context structures and values' {
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        Set-Content -LiteralPath $contextPath -Value '{invalid'
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*not valid JSON*'

        Set-Content -LiteralPath $contextPath -Value '[]'
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*must contain a JSON object*'

        Set-Content -LiteralPath $contextPath -Value '{}'
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*environment URL is required*'

        @{ environmentUrl = 'http://customer.crm.dynamics.com' } | ConvertTo-Json | Set-Content -LiteralPath $contextPath
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*absolute https URL*'

        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = '<replace-me>'
        } | ConvertTo-Json | Set-Content -LiteralPath $contextPath
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*placeholder*serviceAccountUpn*'

        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
            operation         = 'UNKNOWN'
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*operation*invalid*'

        @{
            environmentUrl        = 'https://customer.crm.dynamics.com'
            serviceAccountUpn     = 'svc-app@contoso.example'
            serviceAccounts       = @{ AltOwner = 'owner@contoso.example' }
            connectionReferences  = @{ contoso_ref = '' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*contoso_ref*must have a connection ID*'

        @{
            environmentUrl       = 'https://customer.crm.dynamics.com'
            serviceAccountUpn    = 'svc-app@contoso.example'
            serviceAccounts      = @{ AltOwner = 'owner@contoso.example' }
            environmentVariables = @{ '' = 'value' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*environmentVariables*empty schema name*'

        @{
            environmentUrl       = 'https://customer.crm.dynamics.com'
            serviceAccountUpn    = 'svc-app@contoso.example'
            serviceAccounts      = @{ AltOwner = 'owner@contoso.example' }
            environmentVariables = @{ contoso_Endpoint = '' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*contoso_Endpoint*must have a value*'

        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
            variables         = @{ CUSTOM_VARIABLE = '' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*CUSTOM_VARIABLE*must not be empty*'

        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*serviceAccounts.AltOwner*'
    }

    It 'rejects a missing package archive or PAC CLI' {
        $contextPath = Join-Path $script:artifactRoot 'deployment-context.json'
        @{
            environmentUrl    = 'https://customer.crm.dynamics.com'
            serviceAccountUpn = 'svc-app@contoso.example'
            serviceAccounts   = @{ AltOwner = 'owner@contoso.example' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $contextPath

        $packagePath = Join-Path $script:artifactRoot 'ALM4Dataverse.PackageDeployer.pdpkg.zip'
        Move-Item -LiteralPath $packagePath -Destination (Join-Path $script:artifactRoot 'moved.zip')
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*was not found in the package folder*'
        Move-Item -LiteralPath (Join-Path $script:artifactRoot 'moved.zip') -Destination $packagePath

        $emptyPath = Join-Path $script:root 'empty-path'
        New-Item -ItemType Directory -Path $emptyPath -Force | Out-Null
        $env:PATH = $emptyPath
        { & $script:wrapper -PackageRoot $script:artifactRoot -ContextFile $contextPath } | Should -Throw '*pac*was not found on PATH*'
    }
}
