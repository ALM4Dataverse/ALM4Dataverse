BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $script:buildScript = Join-Path $repoRoot 'pipelines/scripts/build.ps1'
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $PSScriptRoot 'helpers/PipelineBuildFixture.ps1')
    # Capture XML during packing: production removes the generated mapping file before
    # assertions run, so retaining its path alone cannot verify directives or escaping.
    if (-not ('AlmBuildMappingTestCapture' -as [type])) {
        Add-Type -TypeDefinition @'
public static class AlmBuildMappingTestCapture
{
    public static string MappingPath { get; set; }
    public static string MappingXml { get; set; }
}
'@
    }
    if (-not ('AlmBuildForEachObjectShim' -as [type])) {
        Add-Type -TypeDefinition @'
public static class AlmBuildForEachObjectShim
{
    public static object RealCommand { get; set; }
    public static System.Collections.Generic.List<object> Calls { get; set; } = new System.Collections.Generic.List<object>();
}
'@
    }
    function Compress-DataverseSolutionFile {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($Path, $OutputPath, $PackageType, $MappingFile)
    }
    function Invoke-TestDotnet {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($Verb, $Operation)
    }
    function Invoke-TestPac {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($Verb, $Operation, [Parameter(ValueFromRemainingArguments = $true)][string[]]$RemainingArguments)
    }
    function az {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester supplies the arguments.')]
        param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
    }
    function terraform {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester supplies the arguments.')]
        param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
    }
    function Invoke-CodeAppTestNpm {
        $global:LASTEXITCODE = 0
    }
    function Register-AlmSolutionContent {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($RepositoryPath, $SolutionName, $Version, $Fingerprint)
    }
    function Save-Module {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '', Justification = 'Test double provides Save-Module while the build fixture mocks Get-Command so Pester can inspect the calls.')]
        param($Name, $RequiredVersion, $Path, [switch]$Force, [switch]$AllowPrerelease)
    }

    function New-CodeBuildTestProject {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper creates disposable project fixture files under the test drive.')]
        param(
            [Parameter(Mandatory)][string]$Root,
            [Parameter(Mandatory)][string]$RelativePath,
            [Parameter(Mandatory)][ValidateSet('CodeApp', 'CodeSite')][string]$Kind,
            [Parameter(Mandatory)][string]$PackageName,
            [hashtable]$Dependencies = @{},
            [string[]]$Workspaces = @()
        )
        $projectPath = Join-Path $Root $RelativePath
        New-Item -ItemType Directory -Path $projectPath -Force | Out-Null
        $package = [ordered]@{
            name    = $PackageName
            version = '1.0.0'
            scripts = @{ build = 'fake' }
        }
        if ($Dependencies.Count -gt 0) { $package.dependencies = $Dependencies }
        if (@($Workspaces).Count -gt 0) { $package.workspaces = @{ packages = @($Workspaces) } }
        Set-Content -LiteralPath (Join-Path $projectPath 'package.json') -Value ($package | ConvertTo-Json -Depth 8)
        Set-Content -LiteralPath (Join-Path $projectPath 'package-lock.json') -Value '{"lockfileVersion":3,"packages":{}}'
        if ($Kind -eq 'CodeApp') {
            Set-Content -LiteralPath (Join-Path $projectPath 'power.config.json') -Value (@{ appDisplayName = $PackageName; buildPath = 'dist' } | ConvertTo-Json)
        }
        else {
            Set-Content -LiteralPath (Join-Path $projectPath 'powerpages.config.json') -Value (@{ siteName = $PackageName; compiledPath = 'dist' } | ConvertTo-Json)
        }
        return $projectPath
    }

    function New-CodeBuildFakeNpm {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper creates a disposable fake npm executable under the test drive.')]
        param([string]$ToolDirectory)
        New-Item -ItemType Directory -Path $ToolDirectory -Force | Out-Null
        $helperPath = Join-Path $ToolDirectory 'fake-npm.ps1'
        Set-Content -LiteralPath $helperPath -Value @'
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$NpmArguments)
$project = Split-Path -Leaf (Get-Location).Path
$action = $NpmArguments -join ' '
$logRoot = $env:ALM_TEST_NPM_LOG
$startedAt = [DateTime]::UtcNow.ToString('o')
Add-Content -LiteralPath (Join-Path $logRoot 'events.log') -Value "$project|$action|$startedAt|start"
if ($env:ALM_TEST_NPM_FAIL_PROJECT -eq $project) {
    [Console]::Error.WriteLine("forced failure for $project")
    exit 3
}
if ($action -eq 'ci' -and $env:ALM_TEST_NPM_BARRIER -eq 'true') {
    Set-Content -LiteralPath (Join-Path $logRoot "ready-$project") -Value $project
    $expected = @($env:ALM_TEST_NPM_BARRIER_PROJECTS -split ',')
    $allReady = $false
    $deadline = [DateTime]::UtcNow.AddSeconds(15)
    while ([DateTime]::UtcNow -lt $deadline) {
        $allReady = $true
        foreach ($expectedProject in $expected) {
            if (-not (Test-Path -LiteralPath (Join-Path $logRoot "ready-$expectedProject"))) {
                $allReady = $false
                break
            }
        }
        if ($allReady) { break }
        Start-Sleep -Milliseconds 25
    }
    if (-not $allReady) {
        [Console]::Error.WriteLine("barrier timeout for $project")
        exit 2
    }
}
if ($action -eq 'run build') {
    New-Item -ItemType Directory -Path (Join-Path (Get-Location) 'dist') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path (Get-Location) 'dist/index.html') -Value "built-$project"
}
Add-Content -LiteralPath (Join-Path $logRoot 'events.log') -Value "$project|$action|$([DateTime]::UtcNow.ToString('o'))|end"
exit 0
'@
        $pwshPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        if ($IsWindows) {
            Set-Content -LiteralPath (Join-Path $ToolDirectory 'npm.cmd') -Value "@echo off`r`n`"$pwshPath`" -NoProfile -File `"$helperPath`" %*`r`n"
        }
        else {
            $npmPath = Join-Path $ToolDirectory 'npm'
            Set-Content -LiteralPath $npmPath -Value "#!/bin/sh`nexec `"$pwshPath`" -NoProfile -File `"$helperPath`" `"`$@`"`n"
            $mode = [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite -bor [System.IO.UnixFileMode]::UserExecute -bor
                [System.IO.UnixFileMode]::GroupRead -bor [System.IO.UnixFileMode]::GroupExecute -bor [System.IO.UnixFileMode]::OtherRead -bor [System.IO.UnixFileMode]::OtherExecute
            [System.IO.File]::SetUnixFileMode($npmPath, $mode)
        }
    }
}

Describe 'Module configuration validation' {
    BeforeEach {
        $script:savedModuleEnvironment = $env:ALM_TEST_MODULE_PARAMETER
        $script:savedScopeEnvironment = @{
            sub = $env:sub
            rg = $env:rg
        }
        $env:ALM_TEST_MODULE_PARAMETER = $null
        $env:sub = 'test-subscription'
        $env:rg = 'test-resource-group'
    }

    AfterEach {
        $env:ALM_TEST_MODULE_PARAMETER = $script:savedModuleEnvironment
        foreach ($name in $script:savedScopeEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedScopeEnvironment[$name])
        }
    }

    It 'resolves module parameters from present environment variables including empty values' {
        $env:ALM_TEST_MODULE_PARAMETER = ''

        $modules = @(Get-AlmModuleConfiguration -Config @{
                modules = @(
                    @{
                        type = 'bicep'
                        path = 'infrastructure/main.bicep'
                        scope = @{ type = 'resourceGroup'; subscriptionId = 'sub'; resourceGroup = 'rg' }
                        parameters = @{ location = 'ALM_TEST_MODULE_PARAMETER' }
                    }
                )
            })

        $modules.Count | Should -Be 1
        $modules[0].Type | Should -Be 'bicep'
        $modules[0].Source | Should -Be 'infrastructure/main.bicep'
        $modules[0].Parameters.location | Should -Be ''
        $modules[0].Scope.subscriptionId | Should -Be 'test-subscription'
        $modules[0].Scope.resourceGroup | Should -Be 'test-resource-group'
    }

    It 'fails when a deployment scope environment variable is absent' {
        $env:sub = $null

        {
            Get-AlmModuleConfiguration -Config @{
                modules = @(
                    @{
                        type = 'bicep'
                        path = 'infrastructure/main.bicep'
                        scope = @{ type = 'resourceGroup'; subscriptionId = 'sub'; resourceGroup = 'rg' }
                    }
                )
            }
        } | Should -Throw "*scope 'subscriptionId' requires missing environment variable 'sub'*"
    }

    It 'fails when a declared parameter environment variable is absent' {
        {
            Get-AlmModuleConfiguration -Config @{
                modules = @(
                    @{
                        type = 'terraform'
                        path = 'infrastructure/terraform'
                        scope = @{ type = 'subscription'; subscriptionId = 'sub'; location = 'westeurope' }
                        parameters = @{ subscription_id = 'ALM_TEST_MODULE_PARAMETER' }
                    }
                )
            }
        } | Should -Throw "*missing environment variable 'ALM_TEST_MODULE_PARAMETER'*"
    }

    It 'fails invalid module declarations before build work starts' {
        {
            Get-AlmModuleConfiguration -Config @{
                modules = @(@{ type = 'bicep'; source = 'one'; path = 'two' })
            }
        } | Should -Throw '*only one of source or path*'
    }

    It 'rejects Terraform parameters reserved for the declared deployment scope' {
        {
            Get-AlmModuleConfiguration -Config @{
                modules = @(
                    @{
                        type = 'terraform'
                        path = 'infrastructure/terraform'
                        scope = @{ type = 'subscription'; subscriptionId = 'sub'; location = 'westeurope' }
                        parameters = @{ alm_scope_type = 'ALM_SCOPE_TYPE' }
                    }
                )
            }
        } | Should -Throw "*parameter 'alm_scope_type' is reserved*"
    }
}

Describe 'Infrastructure module deployment' {
    It 'passes Bicep scope and parameters through a temporary deployment file' {
        $modulePath = Join-Path $TestDrive 'main.bicep'
        Set-Content -LiteralPath $modulePath -Value 'targetScope = ''resourceGroup'''
        function bicep {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester replaces this command.')]
            param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
        }
        Mock bicep {
            param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
            if ($Arguments[0] -ne 'build' -or $Arguments[-1] -ne '--stdout') { throw 'Unexpected Bicep invocation.' }
            $global:LASTEXITCODE = 0
            '{"parameters":{"location":{"type":"string"}},"resources":[]}'
        }
        $script:azArguments = @()
        $script:bicepParameters = $null
        Mock az {
            param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
            $script:azArguments = @($Arguments)
            $parameterPath = $Arguments[[array]::IndexOf($Arguments, '--parameters') + 1].Substring(1)
            $script:bicepParameters = Get-Content -LiteralPath $parameterPath -Raw | ConvertFrom-Json -AsHashtable
            $global:LASTEXITCODE = 0
        }

        Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @(
            [pscustomobject]@{
                Type = 'bicep'
                IsPath = $true
                Source = 'main.bicep'
                Scope = @{ type = 'resourceGroup'; subscriptionId = 'subscription'; resourceGroup = 'resource-group' }
                Parameters = @{ location = 'westeurope' }
            }
        )

        $script:azArguments | Should -Contain '--subscription'
        $script:azArguments | Should -Contain 'subscription'
        $script:azArguments | Should -Contain '--resource-group'
        $script:azArguments | Should -Contain 'resource-group'
        $script:bicepParameters.parameters.location.value | Should -Be 'westeurope'
        Should -Invoke bicep -Times 1 -Exactly
        $parameterArgument = @($script:azArguments | Where-Object { $_ -like '@*.json' })
        $parameterArgument.Count | Should -Be 1
        Test-Path -LiteralPath $parameterArgument[0].Substring(1) | Should -BeFalse
    }

    It 'passes Terraform scope through reserved variables and restores the process environment' {
        $modulePath = Join-Path $TestDrive 'terraform'
        New-Item -ItemType Directory -Path $modulePath | Out-Null
        $savedTenant = $env:AZURE_TENANT_ID
        $savedScope = $env:TF_VAR_alm_scope_type
        $script:terraformEnvironment = @()
        Mock terraform {
            param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
            $script:terraformEnvironment += [pscustomobject]@{
                Command = [string]$Arguments[0]
                Tenant = $env:ARM_TENANT_ID
                Scope = $env:TF_VAR_alm_scope_type
                Subscription = $env:TF_VAR_alm_subscription_id
            }
            $global:LASTEXITCODE = 0
        }

        try {
            $env:AZURE_TENANT_ID = 'tenant-id'
            $env:TF_VAR_alm_scope_type = 'original'
            Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @(
                [pscustomobject]@{
                    Type = 'terraform'
                    IsPath = $true
                    Source = 'terraform'
                    Scope = @{ type = 'subscription'; subscriptionId = 'subscription'; location = 'westeurope' }
                    Parameters = @{}
                }
            )

            $script:terraformEnvironment | Should -HaveCount 2
            @($script:terraformEnvironment | ForEach-Object Tenant) | Should -Be @('tenant-id', 'tenant-id')
            @($script:terraformEnvironment | ForEach-Object Scope) | Should -Be @('subscription', 'subscription')
            @($script:terraformEnvironment | ForEach-Object Subscription) | Should -Be @('subscription', 'subscription')
            $env:TF_VAR_alm_scope_type | Should -Be 'original'
        }
        finally {
            $env:AZURE_TENANT_ID = $savedTenant
            $env:TF_VAR_alm_scope_type = $savedScope
        }
    }
}

Describe 'Build artifacts and solution-check helpers' {
    BeforeEach {
        Initialize-BuildArtifactsFixture
        # Most cases keep work in Pester's runspace so mocks remain visible. Both overlap cases
        # opt out and supply an importable pack module to exercise actual worker isolation.
        # Pester 6.3 resolves a mocked command to the real command inside its own mock body,
        # so shadow ForEach-Object with a local function instead of a Pester Mock.
        [AlmBuildForEachObjectShim]::RealCommand = Get-PesterRealCommand -Name 'ForEach-Object'
        [AlmBuildForEachObjectShim]::Calls.Clear()
        function ForEach-Object {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseApprovedVerbs', '', Justification = 'Test double shadows the built-in cmdlet so Pester 6.3 can emulate parallel pipeline execution.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '', Justification = 'Test double shadows the built-in cmdlet so Pester 6.3 can emulate parallel pipeline execution.')]
            [CmdletBinding()]
            param(
                [Parameter(ValueFromPipeline = $true)]$InputObject,
                [Parameter(Position = 0)][scriptblock]$Process,
                [scriptblock]$Begin,
                [scriptblock]$End,
                [string]$MemberName,
                [object[]]$ArgumentList,
                [scriptblock]$Parallel,
                [int]$ThrottleLimit = 5,
                [switch]$AsJob,
                [int]$TimeoutSeconds
            )
            begin {
                $null = @($AsJob, $TimeoutSeconds)
                $items = [System.Collections.Generic.List[object]]::new()
            }
            process {
                $items.Add($InputObject) | Out-Null
            }
            end {
                [AlmBuildForEachObjectShim]::Calls.Add([pscustomobject]@{
                        Parallel      = $Parallel
                        ThrottleLimit = $ThrottleLimit
                        Process       = $Process
                        MemberName    = $MemberName
                        InputCount    = $items.Count
                    })
                $realForEachObject = [AlmBuildForEachObjectShim]::RealCommand
                if ($PSBoundParameters.ContainsKey('Parallel')) {
                    if ($env:ALM_BUILD_TEST_REAL_PARALLEL -eq 'true') {
                        $items | & $realForEachObject -ThrottleLimit $ThrottleLimit -Parallel $Parallel
                        return
                    }
                    foreach ($item in $items) {
                        if ($null -ne $item -and $item.PSObject.Properties['CommandName']) {
                            $env:ALM_BUILD_TEST_PARALLEL_COMMAND_STAGE = 'true'
                        }
                    }
                    $items | & $realForEachObject -Process $Parallel
                    return
                }
                if ($PSBoundParameters.ContainsKey('MemberName')) {
                    $items | & $realForEachObject -MemberName $MemberName -ArgumentList $ArgumentList
                    return
                }
                $forward = @{ Process = $Process }
                if ($PSBoundParameters.ContainsKey('Begin')) { $forward.Begin = $Begin }
                if ($PSBoundParameters.ContainsKey('End')) { $forward.End = $End }
                $items | & $realForEachObject @forward
            }
        }
    }

    AfterEach {
        Restore-BuildArtifactsFixture
    }

    It 'packs solutions, copies assets/configuration, and locks actual installed versions' {
        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        Should -Invoke Compress-DataverseSolutionFile -Times 1 -Exactly -ParameterFilter { $PackageType -eq 'Both' }
        Should -Invoke Register-AlmSolutionContent -Times 1 -Exactly -ParameterFilter { $SolutionName -eq 'Example' -and $Version.ToString() -eq '1.0.0.0' -and $Fingerprint -match '^[0-9a-f]{64}$' }
        @([AlmBuildForEachObjectShim]::Calls | Where-Object { $null -ne $_.Parallel -and $_.ThrottleLimit -eq 2 }).Count | Should -Be 1
        Should -Invoke Copy-AlmSharedRuntime -Times 1 -Exactly
        Test-Path (Join-Path $script:artifactDirectory 'data/example.txt') | Should -BeTrue
        Test-Path (Join-Path $script:artifactDirectory 'alm-config.psd1') | Should -BeTrue
        $lock = Get-Content (Join-Path $script:artifactDirectory 'scriptDependencies.lock.json') -Raw | ConvertFrom-Json -AsHashtable
        $lock.scriptDependencies['Rnwood.Dataverse.Data.PowerShell'] | Should -Be '3.0.4-preview.1'
        $lock.scriptDependencies['Az.Accounts'] | Should -Be '5.5.0'
        $lock.nugetDependencies['DotLiquid'] | Should -Be '2.3.260'
        $lock.pacCliVersion | Should -Be '2.16.1'
    }

    It 'builds uses the Package Deployer package overlay and preserves bundled module assemblies' {
        Mock Test-AlmOperatingSystemWindows { $true }
        $hookDirectory = Join-Path $script:sourceDirectory 'hooks'
        New-Item -ItemType Directory -Path $hookDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $hookDirectory 'predeploy.ps1') -Value 'param($Context); Write-Output "pre-deploy"'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    assets = @('data', 'hooks')
    usePackageDeployer = $true
    hooks = @{ preDeploy = @('hooks/predeploy.ps1') }
}
'@
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $packageArchivePath = Join-Path $script:artifactDirectory 'ALM4Dataverse.PackageDeployer.pdpkg.zip'
        $packageArchive = [System.IO.Compression.ZipFile]::Open($packageArchivePath, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $contentTypesEntry = $packageArchive.CreateEntry('[Content_Types].xml')
            $contentTypesWriter = [System.IO.StreamWriter]::new($contentTypesEntry.Open())
            try { $contentTypesWriter.Write('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="xml" ContentType="application/xml" /></Types>') }
            finally { $contentTypesWriter.Dispose() }
            $moduleEntry = $packageArchive.CreateEntry('PkgAssets/modules/Example/1.0/Example.dll')
            $moduleWriter = [System.IO.StreamWriter]::new($moduleEntry.Open())
            try { $moduleWriter.Write('module assembly') }
            finally { $moduleWriter.Dispose() }
            $importConfigEntry = $packageArchive.CreateEntry('PkgAssets/ImportConfig.xml')
            $importConfigWriter = [System.IO.StreamWriter]::new($importConfigEntry.Open())
            try { $importConfigWriter.Write('<configdatastorage><solutions><configsolutionfile solutionpackagefilename="Example_managed.zip" /></solutions></configdatastorage>') }
            finally { $importConfigWriter.Dispose() }
            $null = $packageArchive.CreateEntry('PkgAssets/manifest.ppkg.json')
        }
        finally { $packageArchive.Dispose() }
        Mock Save-Module {
            param($Name, $RequiredVersion, $Path, [switch]$Force, [switch]$AllowPrerelease)
            $null = $Force
            $null = $AllowPrerelease
            $moduleDirectory = Join-Path $Path "$Name/$RequiredVersion"
            New-Item -ItemType Directory -Path $moduleDirectory -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $moduleDirectory "$Name.dll") -Value 'module assembly'
        }
        Mock Compress-DataverseSolutionFile {
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            foreach ($packagePath in @($OutputPath, ($OutputPath -replace '\.zip$', '_managed.zip'))) {
                if (Test-Path -LiteralPath $packagePath) { Remove-Item -LiteralPath $packagePath -Force }
            }
            $archive = [System.IO.Compression.ZipFile]::Open($OutputPath, [System.IO.Compression.ZipArchiveMode]::Create)
            try {
                $customizationsEntry = $archive.CreateEntry('customizations.xml')
                $customizationsWriter = [System.IO.StreamWriter]::new($customizationsEntry.Open())
                try {
                    $customizationsWriter.Write(@'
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
'@)
                }
                finally { $customizationsWriter.Dispose() }
            }
            finally { $archive.Dispose() }
            Copy-Item -LiteralPath $OutputPath -Destination ($OutputPath -replace '\.zip$', '_managed.zip') -Force
        }

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        $assertPackage = {
            $archive = [System.IO.Compression.ZipFile]::OpenRead($packageArchivePath)
            try {
                $entryNames = @($archive.Entries | ForEach-Object { $_.FullName })
                $entryNames | Should -Contain 'PkgAssets/manifest.ppkg.json'
                $entryNames | Should -Contain 'PkgAssets/alm-config.psd1'
                $entryNames | Should -Contain 'PkgAssets/scriptDependencies.lock.json'
                $entryNames | Should -Contain 'PkgAssets/data/example.txt'
                $entryNames | Should -Contain 'PkgAssets/solutions/Example.zip'
                $entryNames | Should -Contain 'PkgAssets/solutions/Example_managed.zip'
                $entryNames | Should -Contain 'PkgAssets/Example_managed.zip'
                $entryNames | Should -Contain 'PkgAssets/hooks/predeploy.ps1'
                $entryNames | Should -Contain 'ImportConfig.xml'
                foreach ($importConfigName in @('ImportConfig.xml', 'PkgAssets/ImportConfig.xml')) {
                    $importConfigReader = [System.IO.StreamReader]::new($archive.GetEntry($importConfigName).Open())
                    try { [xml]$importConfigText = $importConfigReader.ReadToEnd() } finally { $importConfigReader.Dispose() }
                    $solutionElements = @($importConfigText.configdatastorage.solutions.configsolutionfile)
                    $solutionElements.Count | Should -Be 1
                    $solutionElements[0].GetAttribute('solutionpackagefilename') | Should -Be 'Example_managed.zip'
                }
                $entryNames | Should -Not -Contain 'PkgAssets/modules/Example/1.0/Example.dll'
                $entryNames | Should -Not -Contain 'PkgAssets/modules/Example/1.0/Example.dll.bin'
                $entryNames | Should -Contain 'PkgAssets/modules/alm4dataverse-bundled.json'
                $entryNames | Should -Contain 'PkgAssets/modules/Az.Accounts/5.5.0/Az.Accounts.dll.bin'
                $entryNames | Should -Contain 'PkgAssets/modules/Rnwood.Dataverse.Data.PowerShell/3.0.4-preview.1/Rnwood.Dataverse.Data.PowerShell.dll.bin'
                @($entryNames | Where-Object { $_ -like 'PkgAssets/modules/*.dll' }).Count | Should -Be 0
                $contentTypesReader = [System.IO.StreamReader]::new($archive.GetEntry('[Content_Types].xml').Open())
                try { $contentTypesText = $contentTypesReader.ReadToEnd() } finally { $contentTypesReader.Dispose() }
                $contentTypesText | Should -Match 'Extension="bin"'
            }
            finally { $archive.Dispose() }
        }
        & $assertPackage
        Should -Invoke Save-Module -Times 2 -Exactly
        Test-Path (Join-Path $script:artifactDirectory 'solutions/Example.zip') | Should -BeTrue
        Test-Path (Join-Path $script:artifactDirectory 'data/example.txt') | Should -BeTrue
        Test-Path (Join-Path $script:artifactDirectory 'hooks/predeploy.ps1') | Should -BeTrue

        Test-Path (Join-Path $script:artifactDirectory 'Deploy-Package.ps1') | Should -BeTrue
        $contextExample = Get-Content -LiteralPath (Join-Path $script:artifactDirectory 'deployment-context.example.json') -Raw | ConvertFrom-Json -AsHashtable
        $contextExample['serviceAccountUpn'] | Should -Be '<service-account-upn>'
        $contextExample['connectionReferences'].Keys | Should -Be @('contoso_shared_abc')
        $contextExample['environmentVariables'].Keys | Should -Contain 'contoso_Endpoint'
        $contextExample['environmentVariables']['contoso_Endpoint'] | Should -Be '<value>'
        $contextExample['environmentVariables']['contoso_Secret'] | Should -Be '${env:CONTOSO_SECRET}'
        $contextExample['environmentVariables'].ContainsKey('contoso_Optional') | Should -BeFalse
        $deploymentGuide = Get-Content -LiteralPath (Join-Path $script:artifactDirectory 'DEPLOY.md') -Raw
        $deploymentGuide | Should -Match 'contoso_shared_abc'
        $deploymentGuide | Should -Match 'contoso_Endpoint'
        $deploymentGuide | Should -Match 'contoso_Secret'
        $deploymentGuide | Should -Match 'contoso_Optional'
        $deploymentGuide | Should -Match 'Deploy-Package\.ps1'
        $deploymentGuide | Should -Not -Match '\{\{'

        # Reusing the package in the same artifact directory replaces stale content and
        # preserves module assemblies again without colliding with the earlier .dll.bin.
        $staleArchive = [System.IO.Compression.ZipFile]::Open($packageArchivePath, [System.IO.Compression.ZipArchiveMode]::Update)
        try {
            $staleEntry = $staleArchive.CreateEntry('PkgAssets/stale-file.txt')
            $staleWriter = [System.IO.StreamWriter]::new($staleEntry.Open())
            try { $staleWriter.Write('stale') } finally { $staleWriter.Dispose() }
        }
        finally { $staleArchive.Dispose() }
        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        & $assertPackage
        $packageArchive = [System.IO.Compression.ZipFile]::OpenRead($packageArchivePath)
        try {
            $entryNames = @($packageArchive.Entries | ForEach-Object { $_.FullName })
            $entryNames | Should -Not -Contain 'PkgAssets/stale-file.txt'
            $entryNames | Should -Not -Contain 'PkgAssets/Deploy-Package.ps1'
            $entryNames | Should -Not -Contain 'PkgAssets/DEPLOY.md'
            $entryNames | Should -Not -Contain 'PkgAssets/deployment-context.example.json'
        }
        finally { $packageArchive.Dispose() }
    }

    It 'rejects Package Deployer builds on non-Windows hosts before packing' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{} })
    assets = @('data')
    usePackageDeployer = $true
    hooks = @{}
}
'@
        Mock Test-AlmOperatingSystemWindows { $false }

        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*Package Deployer*requires Windows*set usePackageDeployer to `$false*'

        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'ALM4Dataverse.PackageDeployer.pdpkg.zip') | Should -BeFalse
    }

    It 'skips Package Deployer generation for IMPORT even on non-Windows hosts' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{} })
    assets = @('data')
    usePackageDeployer = $true
    hooks = @{}
}
'@
        Mock Test-AlmOperatingSystemWindows { $false }
        Mock Save-Module { throw 'IMPORT must not stage bundled Package Deployer modules.' }

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory -SkipPackageDeployer

        Should -Invoke Save-Module -Times 0 -Exactly
        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'ALM4Dataverse.PackageDeployer.pdpkg.zip') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'modules') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'Deploy-Package.ps1') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'solutions/Example.zip') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'scriptDependencies.lock.json') | Should -BeTrue
    }

    It 'rejects a non-Boolean usePackageDeployer setting' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    usePackageDeployer = 'true'
    hooks = @{}
}
'@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*usePackageDeployer must be*'
    }

    It 'tells users to run EXPORT or remove every solution that has no exported files' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
solutions = @(@{ name = 'Example' }, @{ name = 'NeverExported' }, @{ name = 'EmptyFolder' })
assets = @()
hooks = @{}
}
'@
        New-Item -ItemType Directory -Path (Join-Path $script:sourceDirectory 'solutions/EmptyFolder/Other') -Force | Out-Null

        $failure = { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw -PassThru

        $failure.Exception.Message | Should -Match 'configured solutions: NeverExported, EmptyFolder\.'
        $failure.Exception.Message | Should -Match 'Run EXPORT on this branch'
        $failure.Exception.Message | Should -Match "remove it from 'solutions' in alm-config\.psd1"
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'accepts solution files that a preBuild hook generates' {
        New-Item -ItemType Directory -Path (Join-Path $script:sourceDirectory 'hooks') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'hooks/generate.ps1') -Value @'
param($Context)
$target = Join-Path $Context.SourceDirectory 'solutions/Generated/Other'
New-Item -ItemType Directory -Path $target -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $Context.SourceDirectory 'solutions/Example/Other/Solution.xml') -Destination $target
'@
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
solutions = @(@{ name = 'Generated' })
assets = @()
hooks = @{ preBuild = @('hooks/generate.ps1') }
}
'@

        # Relative hook paths resolve from the working directory, as in a pipeline job.
        Push-Location -LiteralPath $script:sourceDirectory
        try { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory }
        finally { Pop-Location }

        Join-Path $script:artifactDirectory 'solutions/Generated.zip' | Should -Exist
    }

    It 'builds with an empty solutions array' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
solutions = @()
assets = @('data')
hooks = @{}
}
'@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } | Should -Not -Throw
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
        Test-Path (Join-Path $script:artifactDirectory 'data/example.txt') | Should -BeTrue
        Test-Path (Join-Path $script:artifactDirectory 'alm-config.psd1') | Should -BeTrue
    }

    It 'repairs legacy agent attachment source and packages unless the workaround is disabled' -ForEach @(
        @{ Enabled = $true }
        @{ Enabled = $false }
    ) {
        $enabledLiteral = if ($Enabled) { '$true' } else { '$false' }
        $expectedName = 'references%2FOrders%2C%20Subscriptions%20%231.md'
        $decodedRelative = 'references/Orders, Subscriptions #1.md'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @"
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{} })
    build = @{ parallel = `$false }
    workarounds = @{ agentFileAttachmentPaths = $enabledLiteral }
    hooks = @{}
}
"@
        $componentPath = Join-Path $script:sourceDirectory 'solutions/Example/botcomponents/comp'
        $filedataPath = Join-Path $componentPath 'filedata'
        $legacyFile = Join-Path $filedataPath $decodedRelative
        $encodedFile = Join-Path $filedataPath $expectedName
        New-Item -ItemType Directory -Path (Split-Path -Parent $legacyFile) -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $componentPath 'botcomponent.xml') -Value '<botcomponent><filedata>references%2FOrders%2C%20Subscriptions%20%231.md</filedata></botcomponent>' -NoNewline
        Set-Content -LiteralPath $legacyFile -Value 'attachment' -NoNewline
        Mock Compress-DataverseSolutionFile {
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            if (Test-Path -LiteralPath $OutputPath) { Remove-Item -LiteralPath $OutputPath -Force }
            $archive = [System.IO.Compression.ZipFile]::Open($OutputPath, [System.IO.Compression.ZipArchiveMode]::Create)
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
            Copy-Item -LiteralPath $OutputPath -Destination ($OutputPath -replace '\.zip$', '_managed.zip') -Force
        }

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        Test-Path -LiteralPath $encodedFile | Should -Be $Enabled
        Test-Path -LiteralPath $legacyFile | Should -Be (-not $Enabled)
        foreach ($packageName in @('Example.zip', 'Example_managed.zip')) {
            $packagePath = Join-Path $script:artifactDirectory "solutions/$packageName"
            $archive = [System.IO.Compression.ZipFile]::OpenRead($packagePath)
            try { $entryNames = @($archive.Entries.FullName) } finally { $archive.Dispose() }
            if ($Enabled) {
                $entryNames | Should -Contain 'botcomponents/comp/filedata/references%2FOrders%2C%20Subscriptions%20%231.md'
                $entryNames | Should -Not -Contain 'botcomponents/comp/filedata/references/Orders, Subscriptions #1.md'
            }
            else {
                $entryNames | Should -Contain 'botcomponents/comp/filedata/references/Orders, Subscriptions #1.md'
                $entryNames | Should -Not -Contain 'botcomponents/comp/filedata/references%2FOrders%2C%20Subscriptions%20%231.md'
            }
        }
    }

    It 'locks the resolved Fabric CLI version in Dataverse builds' {
        $fabricItem = Join-Path $script:sourceDirectory 'fabric/sales/Sales.Notebook'
        New-Item -ItemType Directory -Path $fabricItem -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $fabricItem 'notebook-content.py') -Value '# Fabric notebook source'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{} })
    fabricCliVersion = 'prerelease'
    fabric = @{
        workspaces = @(
            @{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES' }
        )
    }
    assets = @('data')
    hooks = @{}
}
'@
        . (Join-Path $repoRoot 'pipelines/scripts/fabric.ps1')
        Mock Get-AlmFabricCliInstalledVersion { '1.10.0-rc.1' } -ParameterFilter { $Selector -eq 'prerelease' }
        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        $lock = Get-Content -LiteralPath (Join-Path $script:artifactDirectory 'scriptDependencies.lock.json') -Raw | ConvertFrom-Json -AsHashtable
        $lock.fabricCliVersion | Should -Be '1.10.0-rc.1'
    }

    It 'emits ALM-100 series warnings for static analysis configuration gaps' {
        $warnings = [System.Collections.Generic.List[string]]::new()
        Mock Write-AlmCiWarning {
            param($Message)
            if ($Message -match 'ALM-1\d{2}') { $warnings.Add($Message) }
        }
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{} })
    assets = @('data')
    hooks = @{}
}
'@
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'package.json') -Value '{"name":"fixture","private":true}'

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        @($warnings | Where-Object { $_ -match '^\[ALM-100\]' }).Count | Should -BeGreaterThan 0
        @($warnings | Where-Object { $_ -match '^\[ALM-101\]' }).Count | Should -BeGreaterThan 0
        $warnings[0] | Should -Match 'warnings/alm-1\d{2}-[a-z0-9-]+\.md'
        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'static-analysis') | Should -BeFalse
    }

    It 'packages declarative data folders without listing them in assets' {
        New-Item -ItemType Directory -Path (Join-Path $script:sourceDirectory 'config/records/deletions') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'config/records/one.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'config/records/deletions/old.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{} })
    data = @(@{ tableName = 'contoso_record'; path = 'config/records' })
    assets = @()
    hooks = @{}
}
'@

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'config/records/one.json') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'config/records/deletions/old.json') | Should -BeTrue
    }

    It 'reports ALM-044 before rejecting Dataverse-dependent settings in a Dataverse-independent build' {
        $warnings = [System.Collections.Generic.List[string]]::new()
        Mock Write-AlmCiWarning {
            param($Message)
            if ($Message -match 'ALM-044') { $warnings.Add($Message) }
        }
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    requiresDataverse = $false
    solutions = @(@{ name = 'Example' })
    d365Apps = @(@{ uniqueName = 'msdyn_SalesApp' })
    hooks = @{}
}
'@

        {
            & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        } | Should -Throw '*requiresDataverse is `$false, so BUILD supports only Dataverse-independent features*Remove or move these Dataverse-dependent settings*: solutions, d365Apps*'

        $warnings.Count | Should -Be 1
        $warnings[0] | Should -Match '^\[ALM-044\]'
        $warnings[0] | Should -Match 'solutions, d365Apps'
        $warnings[0] | Should -Match 'warnings/alm-044-dataverse-dependent-settings-with-dataverse-disabled\.md'
    }

    It 'accepts normalized empty securityAssignments defaults in a Dataverse-independent build' {
        $warnings = [System.Collections.Generic.List[string]]::new()
        Mock Write-AlmCiWarning {
            param($Message)
            if ($Message -match 'ALM-044') { $warnings.Add($Message) }
        }
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    requiresDataverse = $false
    securityAssignments = @{
        securityRoles = @()
        columnSecurityProfiles = @()
        teamMemberships = @()
        excludeEnvironments = @()
        maxParallel = 1
    }
    hooks = @{}
}
'@

        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } | Should -Not -Throw
        $warnings.Count | Should -Be 0
    }

    It 'rejects a configured securityAssignments value in a Dataverse-independent build' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    requiresDataverse = $false
    securityAssignments = @{
        excludeEnvironments = @('DEV')
    }
    hooks = @{}
}
'@

        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*securityAssignments*'
    }

    It 'builds Dataverse-independent hooks, assets and SharePoint PnP templates without Dataverse' {
        $eventLog = Join-Path $TestDrive 'non-dataverse-build-events.txt'
        New-Item -ItemType Directory -Path (Join-Path $script:sourceDirectory 'sharepoint/core'), (Join-Path $script:sourceDirectory 'hooks') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'sharepoint/core/site.xml') -Value '<pnp:ProvisioningTemplate />'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'hooks/record.ps1') -Value "param(`$Context); Add-Content -LiteralPath `$env:ALM4DATAVERSE_TEST_EVENT_LOG -Value `$Context.HookType"
        $savedEventLog = $env:ALM4DATAVERSE_TEST_EVENT_LOG
        $env:ALM4DATAVERSE_TEST_EVENT_LOG = $eventLog
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    requiresDataverse = $false
    cmrApps = @()
    assets = @('hooks')
    sharepointpnp = @{
        sets = @(@{ name = 'core'; path = 'sharepoint/core' })
    }
    hooks = @{
        preBuild = @('hooks/record.ps1', @{ path = 'hooks/record.ps1'; skipWhenDataverseDisabled = $true })
        postBuild = @('hooks/record.ps1')
    }
}
'@
        try {
            Push-Location $script:sourceDirectory
            try {
                & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
            }
            finally {
                Pop-Location
            }

            @(Get-Content -LiteralPath $eventLog) | Should -Be @('preBuild', 'postBuild')
            Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'hooks/record.ps1') | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'sharepoint/core/site.xml') | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'alm-config.psd1') | Should -BeTrue
            Should -Invoke Copy-AlmSharedRuntime -Times 1 -Exactly
            Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
        }
        finally {
            $env:ALM4DATAVERSE_TEST_EVENT_LOG = $savedEventLog
        }
    }

    It 'packages Fabric workspaces and locks the resolved Fabric CLI version in independent builds' {
        $fabricItem = Join-Path $script:sourceDirectory 'fabric/sales/Sales.Notebook'
        New-Item -ItemType Directory -Path $fabricItem -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $fabricItem 'notebook-content.py') -Value '# Fabric notebook source'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    requiresDataverse = $false
    cmrApps = @()
    fabricCliVersion = ''
    fabric = @{
        workspaces = @(
            @{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES' }
        )
    }
    hooks = @{}
}
'@
        . (Join-Path $repoRoot 'pipelines/scripts/fabric.ps1')
        Mock Get-AlmFabricCliInstalledVersion { '1.9.0' } -ParameterFilter { $Selector -eq '' }
        Push-Location $script:sourceDirectory
        try {
            & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        }
        finally {
            Pop-Location
        }
        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'fabric/sales/Sales.Notebook/notebook-content.py') | Should -BeTrue
        $lock = Get-Content -LiteralPath (Join-Path $script:artifactDirectory 'scriptDependencies.lock.json') -Raw | ConvertFrom-Json -AsHashtable
        $lock.fabricCliVersion | Should -Be '1.9.0'
    }

    It 'rejects SharePoint PnP set folders without XML templates before packing' {
        $pnpPath = Join-Path $script:sourceDirectory 'sharepoint/core'
        New-Item -ItemType Directory -Path $pnpPath -Force | Out-Null
        Mock Test-Path { $true } -ParameterFilter {
            $candidatePath = if ($null -ne $LiteralPath) { [string]$LiteralPath } else { [string]$Path }
            $candidatePath -eq $pnpPath
        }
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{} })
    sharepointpnp = @{
        sets = @(@{ name = 'core'; path = 'sharepoint/core' })
    }
    hooks = @{}
}
'@

        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw "*SharePoint PnP set 'core' contains no top-level XML template files*"
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'skips data folders that an asset covers or that were never exported' {
        New-Item -ItemType Directory -Path (Join-Path $script:sourceDirectory 'data/records') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'data/records/one.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{} })
    data = @(
        @{ tableName = 'contoso_record'; path = 'data/records' }
        @{ tableName = 'contoso_pending'; path = 'data/pending' }
    )
    assets = @('data')
    hooks = @{}
}
'@

        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } | Should -Not -Throw

        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'data/records/one.json') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:artifactDirectory 'data/pending') | Should -BeFalse
    }

    It 'rejects an invalid declarative data entry before packing' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{} })
    data = @(@{ tableName = 'contact'; column = @('name') })
    assets = @()
    hooks = @{}
}
'@

        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*unknown properties: column*'
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'rejects a missing extra asset' {
        Remove-Item (Join-Path $script:sourceDirectory 'data') -Recurse -Force
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } | Should -Throw '*Asset path not found*'
    }

    It 'copies configured code apps into clean build artifacts' {
        $codeAppPath = Join-Path $script:sourceDirectory 'apps/Portal'
        New-Item -ItemType Directory -Path (Join-Path $codeAppPath 'dist'), (Join-Path $codeAppPath 'node_modules/example') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeAppPath 'power.config.json') -Value '{"appDisplayName":"Portal","buildPath":"dist"}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'package.json') -Value '{"scripts":{"build":"vite build"}}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'package-lock.json') -Value '{"lockfileVersion":3,"packages":{}}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'dist/index.html') -Value 'built'
        New-Item -ItemType Directory -Path (Join-Path $codeAppPath 'dist/assets') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeAppPath 'dist/assets/app.js') -Value 'runtime'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'node_modules/example/index.js') -Value 'dependency'
        Set-Content -LiteralPath (Join-Path $codeAppPath '.env') -Value 'SECRET=do-not-copy'
        Set-Content -LiteralPath (Join-Path $codeAppPath '.npmrc') -Value '//registry.npmjs.org/:_authToken=do-not-copy'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'client-private.key') -Value 'do-not-copy'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'certificate.pfx') -Value 'do-not-copy'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'credentials.json') -Value 'do-not-copy'
        $staleArtifactPath = Join-Path $script:artifactDirectory 'apps/Portal'
        New-Item -ItemType Directory -Path (Join-Path $staleArtifactPath 'dist') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $staleArtifactPath 'package.json') -Value 'stale project metadata'
        Set-Content -LiteralPath (Join-Path $staleArtifactPath 'dist/removed-by-next-build.js') -Value 'stale runtime'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; codeApps = @('apps/Portal'); codeAppPublishMethod = 'pac' })
    assets = @('data')
    hooks = @{}
}
'@
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-CodeAppTestNpm' } } -ParameterFilter { $Name -eq 'npm' }
        Mock Invoke-CodeAppTestNpm { $global:LASTEXITCODE = 0 }
        Mock Update-SolutionCodeAppPackage {}

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/power.config.json') | Should -BeTrue
        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/dist/index.html') | Should -BeTrue
        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/package.json') | Should -BeFalse
        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/package-lock.json') | Should -BeFalse
        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/dist/removed-by-next-build.js') | Should -BeFalse
        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/.env') | Should -BeFalse
        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/.npmrc') | Should -BeFalse
        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/client-private.key') | Should -BeFalse
        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/certificate.pfx') | Should -BeFalse
        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/credentials.json') | Should -BeFalse
        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/node_modules') | Should -BeFalse
        Should -Invoke Update-SolutionCodeAppPackage -Times 0 -Exactly
        Should -Invoke Invoke-CodeAppTestNpm -Times 1 -Exactly -ParameterFilter { $args -contains 'ci' }
        Should -Invoke Invoke-CodeAppTestNpm -Times 1 -Exactly -ParameterFilter {
            $args -contains 'run' -and $args -contains 'build'
        }
    }

    It 'allows the build command to create a missing Code App output directory' {
        $codeAppPath = Join-Path $script:sourceDirectory 'apps/Portal'
        New-Item -ItemType Directory -Path $codeAppPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeAppPath 'power.config.json') -Value '{"appDisplayName":"Portal","buildPath":"dist"}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'package.json') -Value '{"scripts":{"build":"vite build"}}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'package-lock.json') -Value '{"lockfileVersion":3,"packages":{}}'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; codeApps = @('apps/Portal'); codeAppPublishMethod = 'pac' })
    assets = @('data')
    hooks = @{}
}
'@
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-CodeAppTestNpm' } } -ParameterFilter { $Name -eq 'npm' }
        Mock Invoke-CodeAppTestNpm {
            if ($args -contains 'run' -and $args -contains 'build') {
                New-Item -ItemType Directory -Path (Join-Path (Get-Location) 'dist') -Force | Out-Null
                Set-Content -LiteralPath (Join-Path (Get-Location) 'dist/index.html') -Value 'built'
            }
            $global:LASTEXITCODE = 0
        }
        Mock Update-SolutionCodeAppPackage {}

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        Test-Path (Join-Path $script:artifactDirectory 'apps/Portal/dist/index.html') | Should -BeTrue
        Should -Invoke Invoke-CodeAppTestNpm -Times 1 -Exactly -ParameterFilter {
            $args -contains 'run' -and $args -contains 'build'
        }
    }

    It 'patches solution-published code apps before claiming package content' {
        $codeAppPath = Join-Path $script:sourceDirectory 'apps/Portal'
        New-Item -ItemType Directory -Path (Join-Path $codeAppPath 'dist/assets') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeAppPath 'power.config.json') -Value '{"appDisplayName":"Portal","buildPath":"dist"}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'package.json') -Value '{"scripts":{"build":"vite build"}}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'package-lock.json') -Value '{"lockfileVersion":3,"packages":{}}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'dist/index.html') -Value 'built'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'dist/assets/app.js') -Value 'runtime'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; codeApps = @('apps/Portal'); codeAppPublishMethod = 'solution' })
    build = @{ parallel = $false }
    hooks = @{}
}
'@
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-CodeAppTestNpm' } } -ParameterFilter { $Name -eq 'npm' }
        Mock Invoke-CodeAppTestNpm { $global:LASTEXITCODE = 0 }
        Mock Compress-DataverseSolutionFile {
            $archive = [System.IO.Compression.ZipFile]::Open($OutputPath, [System.IO.Compression.ZipArchiveMode]::Create)
            try {
                $entries = @{
                    'customizations.xml' = '<ImportExportXml><CanvasApps><CanvasApp><Name>contoso_portal</Name><DisplayName>Portal</DisplayName><CanvasAppType>4</CanvasAppType><CodeAppPackageUris><CodeAppPackageUri>/CanvasApps/contoso_portal_CodeAppPackages/old.js_ContentType_application/javascript</CodeAppPackageUri></CodeAppPackageUris></CanvasApp></CanvasApps></ImportExportXml>'
                    'solution.xml' = '<ImportExportXml><SolutionManifest><RootComponents><RootComponent type="300" schemaName="contoso_portal" /></RootComponents></SolutionManifest></ImportExportXml>'
                    'CanvasApps/contoso_portal_CodeAppPackages/old.js' = 'old app'
                }
                foreach ($entryData in $entries.GetEnumerator()) {
                    $entry = $archive.CreateEntry($entryData.Key)
                    $writer = [System.IO.StreamWriter]::new($entry.Open())
                    try { $writer.Write($entryData.Value) }
                    finally { $writer.Dispose() }
                }
            }
            finally { $archive.Dispose() }
            Copy-Item -LiteralPath $OutputPath -Destination ($OutputPath -replace '\.zip$', '_managed.zip') -Force
        }
        Mock Register-AlmSolutionContent {
            foreach ($packageName in @('Example.zip', 'Example_managed.zip')) {
                $packagePath = Join-Path $env:ALM_BUILD_TEST_PACKAGE_DIRECTORY $packageName
                $archive = [System.IO.Compression.ZipFile]::OpenRead($packagePath)
                try {
                    if ($null -eq $archive.GetEntry('CanvasApps/contoso_portal_CodeAppPackages/index.html') -or
                        $null -eq $archive.GetEntry('CanvasApps/contoso_portal_CodeAppPackages/assets/app.js')) {
                        $entries = ($archive.Entries | ForEach-Object FullName) -join ', '
                        throw "Solution content claim observed an unpatched $($packageName): $entries"
                    }
                }
                finally { $archive.Dispose() }
            }
        }
        $env:ALM_BUILD_TEST_PACKAGE_DIRECTORY = Join-Path $script:artifactDirectory 'solutions'

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        Should -Invoke Register-AlmSolutionContent -Times 1 -Exactly
    }

    It 'rejects unsafe files in Code App build output' {
        $codeAppPath = Join-Path $script:sourceDirectory 'apps/Portal'
        New-Item -ItemType Directory -Path (Join-Path $codeAppPath 'dist') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeAppPath 'power.config.json') -Value '{"appDisplayName":"Portal","buildPath":"dist"}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'dist/index.html') -Value 'built'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'dist/client-private.key') -Value 'do-not-copy'

        { Get-CodeAppRuntimeManifest -CodeAppPath $codeAppPath } | Should -Throw '*unsafe runtime file*'
    }

    It 'rejects reparse paths in Code App build output' {
        $codeAppPath = Join-Path $script:sourceDirectory 'apps/Portal'
        $buildPath = Join-Path $codeAppPath 'dist'
        New-Item -ItemType Directory -Path $buildPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeAppPath 'power.config.json') -Value '{"appDisplayName":"Portal","buildPath":"dist"}'
        $normalItem = [pscustomobject]@{
            Attributes = [System.IO.FileAttributes]::Normal
            FullName = Join-Path $buildPath 'index.html'
            PSIsContainer = $false
        }
        $reparseItem = [pscustomobject]@{
            Attributes = [System.IO.FileAttributes]::ReparsePoint
            FullName = Join-Path $buildPath 'linked.js'
            PSIsContainer = $false
        }
        # Model the filesystem metadata so the regression does not require symlink privileges.
        Mock Get-ChildItem { @($normalItem, $reparseItem) }

        { Get-CodeAppRuntimeManifest -CodeAppPath $codeAppPath } | Should -Throw '*linked or reparse path*'
    }

    It 'patches Code App packages before claiming solution content' {
        $codeAppPath = Join-Path $script:sourceDirectory 'apps/Portal'
        New-Item -ItemType Directory -Path (Join-Path $codeAppPath 'dist') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeAppPath 'power.config.json') -Value '{"appDisplayName":"Portal","buildPath":"dist"}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'package.json') -Value '{"scripts":{"build":"vite build"}}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'package-lock.json') -Value '{"lockfileVersion":3,"packages":{}}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'dist/index.html') -Value 'built'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; codeApps = @('apps/Portal'); codeAppPublishMethod = 'solution' })
    build = @{ parallel = $false }
    hooks = @{}
}
'@
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-CodeAppTestNpm' } } -ParameterFilter { $Name -eq 'npm' }
        Mock Invoke-CodeAppTestNpm { $global:LASTEXITCODE = 0 }
        Mock Compress-DataverseSolutionFile {
            $archive = [System.IO.Compression.ZipFile]::Open($OutputPath, [System.IO.Compression.ZipArchiveMode]::Create)
            try { $archive.CreateEntry('solution.xml') | Out-Null }
            finally { $archive.Dispose() }
            Copy-Item -LiteralPath $OutputPath -Destination ($OutputPath -replace '\.zip$', '_managed.zip') -Force
        }
        $codeAppBuildOrder = [System.Collections.Generic.List[string]]::new()
        Mock Update-SolutionCodeAppPackage -MockWith ({ $codeAppBuildOrder.Add('patch') }.GetNewClosure())
        Mock Register-AlmSolutionContent -MockWith ({ $codeAppBuildOrder.Add('claim') }.GetNewClosure())

        try {
            & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

            $codeAppBuildOrder | Should -Be @('patch', 'patch', 'claim')
        }
        finally {
            Remove-Variable codeAppBuildOrder -ErrorAction SilentlyContinue
        }
    }

    It 'rejects code app paths outside the repository' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; codeApps = @('../outside') })
    assets = @('data')
    hooks = @{}
}
'@

        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*must stay within the repository*'
    }

    It 'fails when a required module is not loaded' {
        Mock Get-Module { $null } -ParameterFilter { $Name -eq 'Rnwood.Dataverse.Data.PowerShell' }
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } | Should -Throw '*not found in loaded modules*'
    }

    It 'resolves the pack command before checking loaded modules' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    build = @{ parallel = $false }
    assets = @('data')
    hooks = @{}
}
'@
        $env:ALM_BUILD_TEST_REQUIRE_PACK_COMMAND = 'true'
        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        $env:ALM_BUILD_TEST_PACK_COMMAND_RESOLVED | Should -Be 'true'
        Should -Invoke Get-Command -Times 1 -Exactly -ParameterFilter { $Name -eq 'Compress-DataverseSolutionFile' }
    }

    It 'fails when PAC package version cannot be resolved' {
        Mock Invoke-TestDotnet { $global:LASTEXITCODE = 0; 'No tools installed' }
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } | Should -Throw '*Unable to resolve installed PAC CLI package version*'
    }

    It 'parses severities, selects the highest, and rejects unsupported thresholds' {
        . $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        $counts = ConvertFrom-SolutionCheckSeverityText -ConsoleText "Critical: 1`nHigh issues: 2`nLow=3"
        $counts.Critical | Should -Be 1
        $counts.High | Should -Be 2
        $counts.Low | Should -Be 3
        Get-SolutionCheckHighestSeverity -SeverityCounts $counts | Should -Be Critical
        Get-SolutionCheckHighestSeverity -SeverityCounts @{ Critical = 0; High = 0; Medium = 0; Low = 0; Informational = 0 } | Should -Be None
        foreach ($severity in @('Critical', 'High', 'Medium', 'Low', 'Informational')) {
            $rank = Convert-SolutionCheckSeverityToRank -Severity $severity
            Convert-SolutionCheckRankToSeverity -Rank $rank | Should -Be $severity
        }
        Convert-SolutionCheckRankToSeverity -Rank 0 | Should -Be None
        { Convert-SolutionCheckSeverityToRank -Severity Unknown } | Should -Throw '*Unknown solution check severity*'
    }

    It 'uses defaults for build settings and validates the collision guard' {
        . $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        $settings = Get-AlmBuildSetting -Config @{}
        $settings.parallel | Should -BeTrue
        $settings.maxParallel | Should -Be 2
        $settings.versionCollisionGuard | Should -BeTrue
        $settings = Get-AlmBuildSetting -Config @{ build = @{ parallel = $false; maxParallel = 4 } }
        $settings.parallel | Should -BeFalse
        $settings.maxParallel | Should -Be 4
        $settings = Get-AlmBuildSetting -Config @{ build = @{ versionCollisionGuard = $false } }
        $settings.versionCollisionGuard | Should -BeFalse
        { Get-AlmBuildSetting -Config @{ build = 'invalid' } } | Should -Throw '*build must be a hashtable*'
        { Get-AlmBuildSetting -Config @{ build = @{ parallel = 'false' } } } | Should -Throw '*build.parallel*'
        { Get-AlmBuildSetting -Config @{ build = @{ maxParallel = 9 } } } | Should -Throw '*build.maxParallel*'
        { Get-AlmBuildSetting -Config @{ build = @{ versionCollisionGuard = 'false' } } } | Should -Throw '*build.versionCollisionGuard*'
    }

    It 'skips package content claims when the version collision guard is disabled' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    build = @{ parallel = $false; versionCollisionGuard = $false }
    assets = @()
    hooks = @{}
}
'@

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        Should -Invoke Register-AlmSolutionContent -Times 0 -Exactly
    }

    It 'runs build commands in parallel by default before packing' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Example.dll'
                destination = 'PluginAssemblies/Example.dll'
                buildCommand = @{ executable = 'pwsh'; arguments = @('-NoProfile', '-Command', 'Write-Output first') }
            }
            @{
                type = 'FileToFile'
                source = 'plugins/Second.dll'
                destination = 'PluginAssemblies/Second.dll'
                buildCommand = @{ executable = 'pwsh'; arguments = @('-NoProfile', '-Command', 'Write-Output second') }
            }
        )
    })
    assets = @('data')
    hooks = @{}
}
'@
        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        $env:ALM_BUILD_TEST_PARALLEL_COMMAND_STAGE | Should -Be 'true'
        Should -Invoke Compress-DataverseSolutionFile -Times 1 -Exactly
    }

    It 'runs an individually sequential build command without a nested parallel stage' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Example.dll'
                destination = 'PluginAssemblies/Example.dll'
                buildCommand = @{ executable = 'pwsh'; arguments = @('-NoProfile', '-Command', 'Write-Output first'); parallel = $false }
            }
        )
    })
    assets = @('data')
    hooks = @{}
}
'@
        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        @([AlmBuildForEachObjectShim]::Calls | Where-Object { $null -ne $_.Parallel -and $_.ThrottleLimit -eq 2 }).Count | Should -Be 1
        Should -Invoke Compress-DataverseSolutionFile -Times 1 -Exactly
    }

    It 'runs a mapping buildCommand before validating its generated source file' {
        $generatedSource = Join-Path $script:sourceDirectory 'plugins/generated/Generated.dll'
        $buildScript = Join-Path $TestDrive 'create-mapped-plugin.ps1'
        Set-Content -LiteralPath $buildScript -Value @'
param([string]$OutputPath)
New-Item -ItemType Directory -Path (Split-Path $OutputPath -Parent) -Force | Out-Null
Set-Content -LiteralPath $OutputPath -Value built
'@
        $commandExecutable = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @"
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/generated/Generated.dll'
                destination = 'PluginAssemblies/Generated.dll'
                buildCommand = @{
                    executable = '$commandExecutable'
                    arguments = @('-NoProfile', '-File', '$buildScript', '$generatedSource')
                    parallel = `$false
                }
            }
        )
    })
    build = @{ parallel = `$false }
    assets = @('data')
    hooks = @{}
}
"@

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        Get-Content -LiteralPath $generatedSource -Raw | Should -Match 'built'
        [AlmBuildMappingTestCapture]::MappingXml | Should -Match 'Generated.dll'
    }

    It 'fails the build when a configured build command exits unsuccessfully' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Example.dll'
                destination = 'PluginAssemblies/Example.dll'
                buildCommand = @{ name = 'command 1'; executable = 'pwsh'; arguments = @('-NoProfile', '-Command', 'exit 7'); parallel = $false }
            }
        )
    })
    assets = @('data')
    hooks = @{}
}
'@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw "*Build command 'command 1' failed for solution 'Example'*"
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'fails when a sequential PowerShell script build command reports an error without a native exit code' {
        $failingBuildScript = Join-Path $TestDrive 'failing-sequential-build-command.ps1'
        Set-Content -LiteralPath $failingBuildScript -Value @'
$ErrorActionPreference = 'Continue'
Write-Output 'script output'
Write-Error 'simulated sequential script failure'
'@
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @"
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Example.dll'
                destination = 'PluginAssemblies/Example.dll'
                buildCommand = @{ name = 'script command'; executable = '$failingBuildScript'; arguments = @(); parallel = `$false }
            }
        )
    })
    build = @{ parallel = `$false }
    assets = @('data')
    hooks = @{}
}
"@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw "*Build command 'script command' failed for solution 'Example'*simulated sequential script failure*"
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'fails when a parallel PowerShell script build command reports an error without a native exit code' {
        $failingBuildScript = Join-Path $TestDrive 'failing-parallel-build-command.ps1'
        Set-Content -LiteralPath $failingBuildScript -Value @'
$ErrorActionPreference = 'Continue'
Write-Output 'parallel script output'
Write-Error 'simulated parallel script failure'
'@
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @"
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Example.dll'
                destination = 'PluginAssemblies/Example.dll'
                buildCommand = @{ name = 'first script'; executable = '$failingBuildScript'; arguments = @() }
            }
            @{
                type = 'FileToFile'
                source = 'plugins/Second.dll'
                destination = 'PluginAssemblies/Second.dll'
                buildCommand = @{ name = 'second script'; executable = '$failingBuildScript'; arguments = @() }
            }
        )
    })
    assets = @('data')
    hooks = @{}
}
"@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw "*Build command 'first script' failed for solution 'Example'*simulated parallel script failure*"
        $env:ALM_BUILD_TEST_PARALLEL_COMMAND_STAGE | Should -Be 'true'
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'fails a build command when a PowerShell cmdlet fails without an exit code' {
        $missingPath = Join-Path $TestDrive "missing-build-command-item-$([guid]::NewGuid().ToString('N'))"
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @"
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Example.dll'
                destination = 'PluginAssemblies/Example.dll'
                buildCommand = @{ name = 'cmdlet command'; executable = 'Get-Item'; arguments = @('$missingPath'); parallel = `$false }
            }
        )
    })
    build = @{ parallel = `$false }
    assets = @('data')
    hooks = @{}
}
"@
        $savedDefaultParameterValues = if (Test-Path variable:PSDefaultParameterValues) { $PSDefaultParameterValues.Clone() } else { $null }
        try {
            $PSDefaultParameterValues = @{ 'Get-Item:ErrorAction' = 'SilentlyContinue' }
            { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
                Should -Throw "*Build command 'cmdlet command' failed for solution 'Example'*Command 'Get-Item' failed.*"
        }
        finally {
            if ($null -ne $savedDefaultParameterValues) { $PSDefaultParameterValues = $savedDefaultParameterValues }
            else { Remove-Variable -Name PSDefaultParameterValues -ErrorAction SilentlyContinue }
        }
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'fails when a native build command does not report an exit code' {
        function Invoke-MissingExitCodeBuildCommand { 'native-like output' }
        Mock Get-Command { [pscustomobject]@{ Name = $Name; CommandType = 'Application' } } -ParameterFilter { $Name -eq 'Invoke-MissingExitCodeBuildCommand' }
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Example.dll'
                destination = 'PluginAssemblies/Example.dll'
                buildCommand = @{ name = 'native command'; executable = 'Invoke-MissingExitCodeBuildCommand'; arguments = @(); parallel = $false }
            }
        )
    })
    build = @{ parallel = $false }
    assets = @('data')
    hooks = @{}
}
'@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw "*Build command 'native command' failed for solution 'Example'*'Invoke-MissingExitCodeBuildCommand' did not report a native exit code.*"
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'rejects malformed build command arguments before running commands' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Example.dll'
                destination = 'PluginAssemblies/Example.dll'
                buildCommand = @{ executable = 'pwsh'; arguments = 'build' }
            }
        )
    })
    assets = @('data')
    hooks = @{}
}
'@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*buildCommand arguments for mapping 1 in solution ''Example'' must be an array of strings*'
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'fails before packing when the installed module lacks mapping support' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{ type = 'FileToFile'; source = 'plugins/Example.dll'; destination = 'PluginAssemblies\Example.dll' }
        )
    })
    build = @{ parallel = $false }
    assets = @('data')
    hooks = @{}
}
'@
        Mock Get-Command {
            [pscustomobject]@{ Name = 'Compress-DataverseSolutionFile' }
        } -ParameterFilter { $Name -eq 'Compress-DataverseSolutionFile' }

        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*Solution mappings require a version of Rnwood.Dataverse.Data.PowerShell that supports -MappingFile*'
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
        Should -Invoke Invoke-TestPac -Times 0 -Exactly
    }

    It 'generates mapping XML in entry order with all supported directive types' {
        # Ampersands force XML attribute escaping as well as ordered directive generation.
        $pluginDirectory = Join-Path $script:sourceDirectory 'plugins/Source&Metadata'
        $pluginFile = Join-Path $script:sourceDirectory 'plugins/bin&build/Example.dll'
        $webResourceDirectory = Join-Path $script:sourceDirectory 'webresources'
        New-Item -ItemType Directory -Path $pluginDirectory, (Split-Path $pluginFile -Parent), $webResourceDirectory -Force | Out-Null
        Set-Content -LiteralPath $pluginFile -Value 'plugin'
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{ type = 'FileToFile'; source = 'plugins/bin&build/Example.dll'; destination = 'PluginAssemblies\Example.dll' }
            @{ type = 'Folder'; source = 'plugins/Source&Metadata'; destination = 'PluginAssemblies\Metadata' }
            @{ type = 'FileToPath'; source = 'webresources'; destination = 'WebResources\**\*.*' }
        )
    })
    build = @{ parallel = $false }
    assets = @('data')
    hooks = @{}
}
'@
        Mock Get-Command {
            [pscustomobject]@{
                Name = 'Compress-DataverseSolutionFile'
                Parameters = @{ MappingFile = [pscustomobject]@{ Name = 'MappingFile' } }
            }
        } -ParameterFilter { $Name -eq 'Compress-DataverseSolutionFile' }

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        Should -Invoke Compress-DataverseSolutionFile -Times 1 -Exactly -ParameterFilter { -not [string]::IsNullOrWhiteSpace($MappingFile) }
        Should -Invoke Invoke-TestPac -Times 0 -Exactly
        [AlmBuildMappingTestCapture]::MappingXml | Should -Match '<Mapping>'
        [AlmBuildMappingTestCapture]::MappingXml | Should -Match 'bin&amp;build'
        $mappingXml = [xml][AlmBuildMappingTestCapture]::MappingXml
        $mappingTypes = @($mappingXml.Mapping.ChildNodes | ForEach-Object { $_.LocalName }) -join ','
        $mappingTypes | Should -Be 'FileToFile,Folder,FileToPath'
        $mappingXml.Mapping.FileToFile.GetAttribute('to') | Should -Be ([System.IO.Path]::GetFullPath($pluginFile))
        $expectedPluginDestination = [System.IO.Path]::GetFullPath((Join-Path $script:sourceDirectory 'solutions/Example/PluginAssemblies/Example.dll'))
        $mappingXml.Mapping.FileToFile.GetAttribute('map') | Should -Be $expectedPluginDestination
        Test-Path -LiteralPath ([AlmBuildMappingTestCapture]::MappingPath) | Should -BeFalse
    }

    It 'rejects the removed mappingFile setting before packing' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; mappingFile = 'solutions/Example/Missing.xml' })
    build = @{ parallel = $false }
    assets = @('data')
    hooks = @{}
}
'@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*mappingFile for solution ''Example'' is no longer supported*'
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'rejects separate solution-level build commands' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; buildCommands = @() })
    build = @{ parallel = $false }
    assets = @('data')
    hooks = @{}
}
'@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*buildCommands for solution ''Example'' are no longer supported as a separate setting*'
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'rejects unsupported mapping directive types before packing' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{ type = 'File'; source = 'plugins/Example.dll'; destination = 'PluginAssemblies/Example.dll' }
        )
    })
    build = @{ parallel = $false }
    assets = @('data')
    hooks = @{}
}
'@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*Unsupported mappings type ''File'' for solution ''Example''*'
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'rejects mapping sources that do not exist before packing' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{ type = 'FileToFile'; source = 'plugins/Missing.dll'; destination = 'PluginAssemblies\Missing.dll' }
        )
    })
    build = @{ parallel = $false }
    assets = @('data')
    hooks = @{}
}
'@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*Mapping source file not found for solution ''Example''*'
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }

    It 'packs sequentially when build parallelization is disabled' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' })
    build = @{ parallel = $false; maxParallel = 4 }
    assets = @('data')
    hooks = @{}
}
'@
        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        @([AlmBuildForEachObjectShim]::Calls | Where-Object { $null -ne $_.Parallel }).Count | Should -Be 0
        Should -Invoke Compress-DataverseSolutionFile -Times 1 -Exactly
    }

    It 'rejects duplicate solution names without starting pack work' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example' }, @{ name = 'example' })
    assets = @('data')
    hooks = @{}
}
'@
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*Duplicate solution in build configuration: example*'
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
        @([AlmBuildForEachObjectShim]::Calls | Where-Object { $null -ne $_.Parallel }).Count | Should -Be 0
    }

    It 'rejects intermediate and buildPath reparse points before code app work' {
        $linkType = if ($IsWindows) { 'Junction' } else { 'SymbolicLink' }
        $linkedParent = Join-Path $script:sourceDirectory 'linked-apps'
        $realParent = Join-Path $TestDrive 'real-apps'
        $realProject = Join-Path $realParent 'Portal'
        New-Item -ItemType Directory -Path $realProject -Force | Out-Null
        $linkCreated = $true
        try {
            New-Item -ItemType $linkType -Path $linkedParent -Target $realParent -Force | Out-Null
        }
        catch {
            $linkCreated = $false
            Set-ItResult -Skipped -Because "The test host refused $linkType fixture creation."
        }
        if (-not $linkCreated) {
            return
        }

        {
            Get-SolutionCodeAppPath -Solution @{ name = 'Example'; codeApps = @('linked-apps/Portal') } -BaseDirectory $script:sourceDirectory
        } | Should -Throw '*reparse*'

        $codeAppPath = Join-Path $script:sourceDirectory 'apps/Portal'
        $buildTarget = Join-Path $TestDrive 'real-build'
        New-Item -ItemType Directory -Path $codeAppPath, $buildTarget -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeAppPath 'power.config.json') -Value '{"appDisplayName":"Portal","buildPath":"linked-build"}'
        try {
            New-Item -ItemType $linkType -Path (Join-Path $codeAppPath 'linked-build') -Target $buildTarget -Force | Out-Null
        }
        catch {
            Set-ItResult -Skipped -Because "The test host refused $linkType buildPath fixture creation."
            return
        }
        { Get-CodeAppRuntimeManifest -CodeAppPath $codeAppPath } | Should -Throw '*reparse*'
    }

    It 'resolves unique exclusions and skips null, empty, and unmatched patterns' {
        . $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        $filePath = Join-Path $script:sourceDirectory 'solutions/Example/script.js'
        Set-Content -LiteralPath $filePath -Value 'content'
        $files = @(Resolve-SolutionCheckExcludedFile -SourceDirectory $script:sourceDirectory -SolutionName Example -Patterns @($null, '', '*.js', $filePath, 'missing/*.js'))
        $files | Should -Be @($filePath)
    }

    It 'writes rule overrides while preserving path overrides and rejecting invalid values' {
        . $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        ConvertTo-SolutionCheckRuleOverrideFile -ReportRoot $script:artifactDirectory -SolutionName Example -RuleLevelOverride $null | Should -Be ''
        ConvertTo-SolutionCheckRuleOverrideFile -ReportRoot $script:artifactDirectory -SolutionName Example -RuleLevelOverride '' | Should -Be ''
        ConvertTo-SolutionCheckRuleOverrideFile -ReportRoot $script:artifactDirectory -SolutionName Example -RuleLevelOverride 'existing.json' | Should -Be 'existing.json'
        $overridePath = ConvertTo-SolutionCheckRuleOverrideFile -ReportRoot $script:artifactDirectory -SolutionName Example -RuleLevelOverride @{ Id = 'rule'; OverrideLevel = 'High' }
        (Get-Content $overridePath -Raw | ConvertFrom-Json).Id | Should -Be rule
        $overridePath = ConvertTo-SolutionCheckRuleOverrideFile -ReportRoot $script:artifactDirectory -SolutionName Example -RuleLevelOverride @(@{ Id = 'first' }, @{ Id = 'second' })
        @(Get-Content $overridePath -Raw | ConvertFrom-Json).Count | Should -Be 2
        { ConvertTo-SolutionCheckRuleOverrideFile -ReportRoot $script:artifactDirectory -SolutionName Example -RuleLevelOverride 42 } | Should -Throw '*must be a JSON file path*'
    }

    It 'writes readable and machine-readable checker summaries for success, findings, and errors' {
        . $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        $results = @(
            foreach ($status in @('passed', 'failed', 'error')) {
                @{ SolutionName = $status; Error = $status -eq 'error'; ThresholdBreached = $status -eq 'failed'; FailThreshold = 'High'; HighestSeverity = 'None'; SeverityCounts = @{ Critical = 0; High = 0; Medium = 0; Low = 0; Informational = 0 } }
            }
        )
        $summaryPath = Join-Path $script:artifactDirectory 'summary.md'
        $jsonPath = Join-Path $script:artifactDirectory 'summary.json'
        Write-SolutionCheckSummary -Results $results -SummaryPath $summaryPath -SummaryJsonPath $jsonPath
        $summary = Get-Content $summaryPath -Raw
        $summary | Should -Match 'Passed'
        $summary | Should -Match 'Failed'
        $summary | Should -Match 'Error'
        (Get-Content $jsonPath -Raw | ConvertFrom-Json).results.Count | Should -Be 3
        Get-Content $env:GITHUB_STEP_SUMMARY -Raw | Should -Be $summary
    }

    It 'checks enabled solutions with configured exclusions, overrides, and threshold' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'solutions/Example/script.js') -Value 'script'
        Copy-Item -LiteralPath (Join-Path $script:sourceDirectory 'solutions/Example') -Destination (Join-Path $script:sourceDirectory 'solutions/Disabled') -Recurse
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{} }, @{ name = 'Disabled'; solutionCheck = @{ enabled = $false } })
    solutionCheck = @{ enabled = $true; maxParallel = 0; geo = 'UnitedStates'; ruleSet = 'rule-set'; excludedFiles = '*.js'; ruleLevelOverride = @{ Id = 'rule'; OverrideLevel = 'Low' }; failThreshold = 'Critical' }
    build = @{ versionCollisionGuard = $false }
    assets = @('data')
    hooks = @{}
}
'@
        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        Should -Invoke Initialize-PacAuthentication -Times 1 -Exactly
        @([AlmBuildForEachObjectShim]::Calls | Where-Object { $null -ne $_.Parallel -and $_.ThrottleLimit -eq 1 }).Count | Should -Be 1
        Should -Invoke Invoke-TestPac -Times 1 -Exactly
        $report = Get-Content (Join-Path $script:artifactDirectory 'solution-check/solution-check-summary.json') -Raw | ConvertFrom-Json
        $report.results.Count | Should -Be 1
        $report.results[0].HighestSeverity | Should -Be High
        $report.results[0].ThresholdBreached | Should -BeFalse
        Test-Path (Join-Path $script:artifactDirectory 'solution-check/Example/pac-solution-check.log') | Should -BeTrue
    }

    It 'fails checker findings at or above the configured severity' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; solutionCheck = @{} }); solutionCheck = @{ enabled = `$true; failThreshold = 'High'; ruleSet = 'none'; excludedFiles = @('*.js') }; hooks = @{} }"
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } | Should -Throw '*Solution check*'
        $report = Get-Content (Join-Path $script:artifactDirectory 'solution-check/solution-check-summary.json') -Raw | ConvertFrom-Json
        $report.results[0].ThresholdBreached | Should -BeTrue
    }

    It 'emits repository-only warnings for an unmapped Code App from solution files' {
        $warnings = [System.Collections.Generic.List[string]]::new()
        Mock Write-AlmCiWarning {
            param($Message)
            if ($Message -match 'ALM-001') { $warnings.Add($Message) }
        }
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'solutions/Example/customizations.xml') -Value @'
<ImportExportXml>
  <CanvasApps>
    <CanvasApp>
      <Name>contoso_portal</Name>
      <DisplayName>Customer Portal</DisplayName>
      <CanvasAppType>4</CanvasAppType>
    </CanvasApp>
  </CanvasApps>
</ImportExportXml>
'@

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        $warnings.Count | Should -Be 1
        $warnings[0] | Should -Match '^\[ALM-001\]'
        $warnings[0] | Should -Match "Code App 'Customer Portal'"
        $warnings[0] | Should -Match 'warnings/alm-001-unmapped-solution-component\.md'
    }

    It 'suppresses a configured warning and writes its justification as a plain informational line' {
        $info = [System.Collections.Generic.List[string]]::new()
        $warnings = [System.Collections.Generic.List[string]]::new()
        Mock Write-AlmCiInfo {
            param($Message)
            if ($Message -match 'ALM-001') { $info.Add($Message) }
        }
        Mock Write-AlmCiWarning {
            param($Message)
            if ($Message -match 'ALM-001') { $warnings.Add($Message) }
        }
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'solutions/Example/customizations.xml') -Value @'
<ImportExportXml>
  <CanvasApps>
    <CanvasApp>
      <Name>contoso_portal</Name>
      <DisplayName>Customer Portal</DisplayName>
      <CanvasAppType>4</CanvasAppType>
    </CanvasApp>
  </CanvasApps>
</ImportExportXml>
'@
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{} })
    assets = @('data')
    hooks = @{}
    warningSuppressions = @(
        @{ id = 'ALM-001'; scope = 'solutions/Example'; reason = 'Source is managed elsewhere.' }
    )
}
'@

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        $warnings.Count | Should -Be 0
        @($info | Where-Object { $_ -match '^Suppressed configuration warning \[ALM-001\].*Scope: solutions/Example\. Reason: Source is managed elsewhere\.$' }).Count | Should -Be 1
    }

    It 'emits provider-specific warning syntax through the shared CI output helpers' {
        $output = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host {
            $text = @($Object | ForEach-Object { [string]$_ }) -join ' '
            if ($text -match 'ALM-001') { $output.Add($text) }
        }
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'solutions/Example/customizations.xml') -Value @'
<ImportExportXml>
  <CanvasApps>
    <CanvasApp>
      <Name>contoso_portal</Name>
      <DisplayName>Customer Portal</DisplayName>
      <CanvasAppType>4</CanvasAppType>
    </CanvasApp>
  </CanvasApps>
</ImportExportXml>
'@
        $previousGitHub = $env:GITHUB_ACTIONS
        $previousAzure = $env:TF_BUILD
        try {
            $env:GITHUB_ACTIONS = 'true'
            $env:TF_BUILD = ''
            & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
            @($output | Where-Object { $_ -match '^::warning::\[ALM-001\]' }).Count | Should -Be 1

            $output.Clear()
            $env:GITHUB_ACTIONS = ''
            $env:TF_BUILD = 'True'
            Remove-Item -LiteralPath $script:artifactDirectory -Recurse -Force
            New-Item -ItemType Directory -Path (Join-Path $script:artifactDirectory 'solutions') -Force | Out-Null
            & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
            @($output | Where-Object { $_ -match '^##vso\[task\.logissue type=warning\]\[ALM-001%5D' }).Count | Should -Be 1
        }
        finally {
            $env:GITHUB_ACTIONS = $previousGitHub
            $env:TF_BUILD = $previousAzure
        }
    }

    It 'does not warn for a Code App matched by power.config.json' {
        $warnings = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host {
            $text = @($Object | ForEach-Object { [string]$_ }) -join ' '
            if ($text -match 'ALM-001') { $warnings.Add($text) }
        }
        $appPath = Join-Path $script:sourceDirectory 'code-apps/portal'
        New-Item -ItemType Directory -Path (Join-Path $appPath 'dist') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $appPath 'power.config.json') -Value '{"appDisplayName":"Customer Portal","buildPath":"dist"}'
        Set-Content -LiteralPath (Join-Path $appPath 'package.json') -Value '{"scripts":{"build":"vite build"}}'
        Set-Content -LiteralPath (Join-Path $appPath 'package-lock.json') -Value '{"lockfileVersion":3,"packages":{}}'
        Set-Content -LiteralPath (Join-Path $appPath 'dist/index.html') -Value 'built'
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-CodeAppTestNpm' } } -ParameterFilter { $Name -eq 'npm' }
        Mock Invoke-CodeAppTestNpm { $global:LASTEXITCODE = 0 }
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'solutions/Example/customizations.xml') -Value @'
<ImportExportXml>
  <CanvasApps>
    <CanvasApp>
      <Name>contoso_portal</Name>
      <DisplayName>Customer Portal</DisplayName>
      <CanvasAppType>4</CanvasAppType>
    </CanvasApp>
  </CanvasApps>
</ImportExportXml>
'@
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{}; codeApps = @('code-apps/portal'); codeAppPublishMethod = 'pac' })
    assets = @('data')
    hooks = @{}
}
'@

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        $warnings.Count | Should -Be 0
    }

    It 'fails when a warning rule is promoted to an error' {
        $errors = [System.Collections.Generic.List[string]]::new()
        Mock Write-AlmCiError {
            param($Message)
            $errors.Add($Message)
        }
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'solutions/Example/customizations.xml') -Value @'
<ImportExportXml>
  <CanvasApps>
    <CanvasApp>
      <Name>contoso_portal</Name>
      <DisplayName>Customer Portal</DisplayName>
      <CanvasAppType>4</CanvasAppType>
    </CanvasApp>
  </CanvasApps>
</ImportExportXml>
'@
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{}; mappings = @(); codeApps = @() })
    assets = @('data')
    hooks = @{}
    warningErrors = @('ALM-001')
}
'@

        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*warningErrors*ALM-001*'
        @($errors | Where-Object { $_ -match 'ALM-001' }).Count | Should -Be 1
    }

    It 'fails and records checker errors instead of passing them as clean checks' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; solutionCheck = @{} }); solutionCheck = @{ enabled = `$true }; hooks = @{} }"
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'pac' }
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } | Should -Throw '*Solution check*'
        $report = Get-Content (Join-Path $script:artifactDirectory 'solution-check/solution-check-summary.json') -Raw | ConvertFrom-Json
        $report.results[0].Error | Should -BeTrue
        $report.results[0].ErrorMessage | Should -Match 'not found on PATH'
    }

    It 'rejects unsupported exclusion configuration before calling PAC' {
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; solutionCheck = @{} }); solutionCheck = @{ enabled = `$true; excludedFiles = 42 }; hooks = @{} }"
        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } | Should -Throw '*excludedFiles*must be a string or array*'
        Should -Invoke Invoke-TestPac -Times 0 -Exactly
    }
}

Describe 'Build parallelism' {
    BeforeEach {
        Initialize-BuildArtifactsFixture
    }

    AfterEach {
        Restore-BuildArtifactsFixture
    }

    It 'runs configured parallel build commands concurrently within the build limit' {
        $barrierDirectory = Join-Path $TestDrive 'build-command-barrier'
        New-Item -ItemType Directory -Path $barrierDirectory -Force | Out-Null
        $commandWorkerScript = Join-Path $TestDrive 'build-command-worker.ps1'
        # Child build commands must both reach their markers before either exits; this proves
        # overlap independently of pack-worker concurrency and fails with bounded waiting.
        Set-Content -LiteralPath $commandWorkerScript -Value @'
param([string]$BarrierDirectory, [string]$Name)
$marker = Join-Path $BarrierDirectory "$Name.started"
Set-Content -LiteralPath $marker -Value started
$deadline = [datetime]::UtcNow.AddSeconds(10)
while ([datetime]::UtcNow -lt $deadline) {
    if ((Test-Path (Join-Path $BarrierDirectory 'First.started')) -and (Test-Path (Join-Path $BarrierDirectory 'Second.started'))) {
        exit 0
    }
    Start-Sleep -Milliseconds 25
}
throw "Build command '$Name' did not overlap with the other command."
'@
        $packModulePath = Join-Path $TestDrive 'Rnwood.Dataverse.Data.PowerShell.psm1'
        # This pack stub only completes the pipeline; the separate worker script above is
        # the concurrency probe, unlike the pack-overlap fixture later in this suite.
        Set-Content -LiteralPath $packModulePath -Value @'
function Compress-DataverseSolutionFile {
    param($Path, $OutputPath, $PackageType, $MappingFile)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::Open($OutputPath, [System.IO.Compression.ZipArchiveMode]::Create)
    try { $archive.CreateEntry('Other/Solution.xml') | Out-Null } finally { $archive.Dispose() }
}
Export-ModuleMember -Function Compress-DataverseSolutionFile
'@
        $commandExecutable = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @"
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Example.dll'
                destination = 'PluginAssemblies/Example.dll'
                buildCommand = @{ executable = '$commandExecutable'; arguments = @('-NoProfile', '-File', '$commandWorkerScript', '$barrierDirectory', 'First') }
            }
            @{
                type = 'FileToFile'
                source = 'plugins/Second.dll'
                destination = 'PluginAssemblies/Second.dll'
                buildCommand = @{ executable = '$commandExecutable'; arguments = @('-NoProfile', '-File', '$commandWorkerScript', '$barrierDirectory', 'Second') }
            }
        )
    })
    build = @{ versionCollisionGuard = `$false }
    assets = @('data')
    hooks = @{}
}
"@
        $previousRealParallelSetting = $env:ALM_BUILD_TEST_REAL_PARALLEL
        $previousModulePath = $env:ALM_BUILD_TEST_MODULE_PATH
        try {
            $env:ALM_BUILD_TEST_MODULE_PATH = $packModulePath
            $env:ALM_BUILD_TEST_REAL_PARALLEL = 'true'
            & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        }
        finally {
            $env:ALM_BUILD_TEST_REAL_PARALLEL = $previousRealParallelSetting
            $env:ALM_BUILD_TEST_MODULE_PATH = $previousModulePath
        }

        Test-Path (Join-Path $script:artifactDirectory 'solutions/Example.zip') | Should -BeTrue
    }

    It 'propagates a failing PowerShell script build command through real parallel runspaces' {
        $failingBuildScript = Join-Path $TestDrive 'failing-real-parallel-build-command.ps1'
        Set-Content -LiteralPath $failingBuildScript -Value @'
$ErrorActionPreference = 'Continue'
Write-Output 'real parallel output'
Write-Error 'simulated real parallel failure'
'@
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @"
@{
    solutions = @(@{
        name = 'Example'
        mappings = @(
            @{
                type = 'FileToFile'
                source = 'plugins/Example.dll'
                destination = 'PluginAssemblies/Example.dll'
                buildCommand = @{ name = 'first script'; executable = '$failingBuildScript'; arguments = @() }
            }
            @{
                type = 'FileToFile'
                source = 'plugins/Second.dll'
                destination = 'PluginAssemblies/Second.dll'
                buildCommand = @{ name = 'second script'; executable = '$failingBuildScript'; arguments = @() }
            }
        )
    })
    build = @{ maxParallel = 2; versionCollisionGuard = `$false }
    assets = @('data')
    hooks = @{}
}
"@
        $previousRealParallelSetting = $env:ALM_BUILD_TEST_REAL_PARALLEL
        try {
            $env:ALM_BUILD_TEST_REAL_PARALLEL = 'true'
            { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
                Should -Throw "*Build command 'first script' failed for solution 'Example'*simulated real parallel failure*"
        }
        finally {
            $env:ALM_BUILD_TEST_REAL_PARALLEL = $previousRealParallelSetting
        }
        Should -Invoke Compress-DataverseSolutionFile -Times 0 -Exactly
    }


    It 'packs multiple solutions concurrently through real parallel runspaces' {
        $solutionRoot = Join-Path $script:sourceDirectory 'solutions'
        New-Item -ItemType Directory -Path (Join-Path $solutionRoot 'First'), (Join-Path $solutionRoot 'Second') -Force | Out-Null
        $barrierDirectory = Join-Path $TestDrive 'pack-worker-barrier'
        New-Item -ItemType Directory -Path $barrierDirectory -Force | Out-Null
        $script:packWorkerModulePath = Join-Path $TestDrive 'Rnwood.Dataverse.Data.PowerShell.psm1'
        # Each embedded pack invocation must observe its peer's marker before returning;
        # sequential execution therefore fails instead of passing a timing-only assertion.
        Set-Content -LiteralPath $script:packWorkerModulePath -Value @"
function Compress-DataverseSolutionFile {
    param([string]`$Path, [string]`$OutputPath, [string]`$PackageType)
    `$solutionName = Split-Path -Path `$Path -Leaf
    Set-Content -LiteralPath (Join-Path '$barrierDirectory' "`$solutionName.started") -Value started
    `$deadline = [datetime]::UtcNow.AddSeconds(15)
    while ([datetime]::UtcNow -lt `$deadline) {
        if ((Test-Path (Join-Path '$barrierDirectory' 'First.started')) -and (Test-Path (Join-Path '$barrierDirectory' 'Second.started'))) {
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            `$archive = [System.IO.Compression.ZipFile]::Open(`$OutputPath, [System.IO.Compression.ZipArchiveMode]::Create)
            try {
                `$entry = `$archive.CreateEntry('packed.txt')
                `$writer = [System.IO.StreamWriter]::new(`$entry.Open())
                try { `$writer.Write("packed `$solutionName") } finally { `$writer.Dispose() }
            }
            finally { `$archive.Dispose() }
            return
        }
        Start-Sleep -Milliseconds 25
    }
    throw "Pack worker for '`$solutionName' did not overlap with the other solution."
}
Export-ModuleMember -Function Compress-DataverseSolutionFile
"@
        foreach ($name in 'First', 'Second') {
            Copy-Item -LiteralPath (Join-Path $script:sourceDirectory 'solutions/Example') -Destination (Join-Path $script:sourceDirectory "solutions/$name") -Recurse
        }
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'First' }, @{ name = 'Second' })
    build = @{ versionCollisionGuard = $false }
    assets = @('data')
    hooks = @{}
}
'@

        $previousRealParallelSetting = $env:ALM_BUILD_TEST_REAL_PARALLEL
        $previousModulePath = $env:ALM_BUILD_TEST_MODULE_PATH
        try {
            $env:ALM_BUILD_TEST_MODULE_PATH = $script:packWorkerModulePath
            $env:ALM_BUILD_TEST_REAL_PARALLEL = 'true'
            & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory
        }
        finally {
            $env:ALM_BUILD_TEST_REAL_PARALLEL = $previousRealParallelSetting
            $env:ALM_BUILD_TEST_MODULE_PATH = $previousModulePath
        }

        foreach ($expected in @(
                @{ Package = 'First.zip'; Content = 'packed First' }
                @{ Package = 'Second.zip'; Content = 'packed Second' }
            )) {
            $archive = [System.IO.Compression.ZipFile]::OpenRead((Join-Path $script:artifactDirectory "solutions/$($expected.Package)"))
            try {
                $reader = [System.IO.StreamReader]::new($archive.GetEntry('packed.txt').Open())
                try { $reader.ReadToEnd() | Should -Be $expected.Content } finally { $reader.Dispose() }
            }
            finally { $archive.Dispose() }
        }
    }

}

Describe 'Code project build parallelism' {
    BeforeEach {
        Initialize-BuildArtifactsFixture
        $script:savedCodeBuildEnvironment = @{}
        foreach ($name in @('PATH', 'ALM_TEST_NPM_LOG', 'ALM_TEST_NPM_BARRIER', 'ALM_TEST_NPM_BARRIER_PROJECTS', 'ALM_TEST_NPM_FAIL_PROJECT', 'ALM_TIMING_FILE', 'ALM_TIMING_SCOPE')) {
            $script:savedCodeBuildEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
        }
        $script:codeBuildToolDirectory = Join-Path $TestDrive "npm-tools-$([guid]::NewGuid().ToString('N'))"
        New-CodeBuildFakeNpm -ToolDirectory $script:codeBuildToolDirectory
        $env:PATH = "$($script:codeBuildToolDirectory)$([System.IO.Path]::PathSeparator)$env:PATH"
        $script:codeBuildPackModulePath = Join-Path $TestDrive "pack-module-$([guid]::NewGuid().ToString('N')).psm1"
        Set-Content -LiteralPath $script:codeBuildPackModulePath -Value @'
function Compress-DataverseSolutionFile {
    param($Path, $OutputPath, $PackageType, $MappingFile)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::Open($OutputPath, [System.IO.Compression.ZipArchiveMode]::Create)
    try { $archive.CreateEntry('Other/Solution.xml') | Out-Null } finally { $archive.Dispose() }
}
Export-ModuleMember -Function Compress-DataverseSolutionFile
'@
        $env:ALM_BUILD_TEST_MODULE_PATH = $script:codeBuildPackModulePath
        $script:codeBuildLogDirectory = Join-Path $TestDrive "npm-log-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory -Path $script:codeBuildLogDirectory -Force | Out-Null
        $env:ALM_TEST_NPM_LOG = $script:codeBuildLogDirectory
        $env:ALM_TEST_NPM_BARRIER = $null
        $env:ALM_TEST_NPM_BARRIER_PROJECTS = $null
        $env:ALM_TEST_NPM_FAIL_PROJECT = $null
        $env:ALM_TIMING_FILE = $null
        $env:ALM_TIMING_SCOPE = $null
    }

    AfterEach {
        foreach ($name in $script:savedCodeBuildEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedCodeBuildEnvironment[$name])
        }
        Restore-BuildArtifactsFixture
    }

    It 'builds independent code apps and code sites concurrently and records artifacts and timings' {
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'apps/First' -Kind CodeApp -PackageName 'first-app' | Out-Null
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'sites/Third' -Kind CodeSite -PackageName 'third-site' | Out-Null
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        codeApps = @('apps/First')
        codeAppPublishMethod = 'pac'
        codeSites = @('sites/Third')
        solutionCheck = @{}
    })
    build = @{ parallel = $true; maxParallel = 2; versionCollisionGuard = $false }
    assets = @('data')
    hooks = @{}
}
'@
        $env:ALM_TEST_NPM_BARRIER = 'true'
        $env:ALM_TEST_NPM_BARRIER_PROJECTS = 'First,Third'

        & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        (Get-Content -LiteralPath (Join-Path $script:artifactDirectory 'apps/First/dist/index.html') -Raw).Trim() | Should -Be 'built-First'
        (Get-Content -LiteralPath (Join-Path $script:artifactDirectory 'sites/Third/dist/index.html') -Raw).Trim() | Should -Be 'built-Third'
        $timings = Get-Content -LiteralPath (Join-Path $script:artifactDirectory 'build-timings.json') -Raw | ConvertFrom-Json
        $entries = @($timings.entries)
        @($entries | Where-Object { $_.name -match '^Code app build:.*First$' -and $_.status -eq 'Succeeded' }).Count | Should -Be 1
        @($entries | Where-Object { $_.name -match '^Code site build:.*Third$' -and $_.status -eq 'Succeeded' }).Count | Should -Be 1
        @($entries | Where-Object { $_.name -eq 'Code app and code site builds' -and $_.status -eq 'Succeeded' }).Count | Should -Be 1
        @($entries | Where-Object { $_.name -eq 'Packing solution packages' -and $_.status -eq 'Succeeded' }).Count | Should -Be 1
    }

    It 'stops queued code project builds after the first failure' {
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'apps/First' -Kind CodeApp -PackageName 'first-app' | Out-Null
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'apps/Second' -Kind CodeApp -PackageName 'second-app' | Out-Null
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        codeApps = @('apps/First', 'apps/Second')
        codeAppPublishMethod = 'pac'
        solutionCheck = @{}
    })
    build = @{ parallel = $true; maxParallel = 1; versionCollisionGuard = $false }
    assets = @('data')
    hooks = @{}
}
'@
        $env:ALM_TEST_NPM_FAIL_PROJECT = 'First'

        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*Failed to build code app*First*'

        $eventLog = Get-Content -LiteralPath (Join-Path $script:codeBuildLogDirectory 'events.log') -Raw
        $eventLog | Should -Match 'First\|ci\|'
        $eventLog | Should -Not -Match 'Second\|'
        $timings = Get-Content -LiteralPath (Join-Path $script:artifactDirectory 'build-timings.json') -Raw | ConvertFrom-Json
        $entries = @($timings.entries)
        @($entries | Where-Object { $_.name -match '^Code app build:.*First$' -and $_.status -eq 'Failed' }).Count | Should -Be 1
        @($entries | Where-Object { $_.name -eq 'Build' -and $_.status -eq 'Failed' }).Count | Should -Be 1
    }

    It 'marks projects with declared dependencies, workspaces or shared paths as sequential' {
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'apps/Base' -Kind CodeApp -PackageName 'base-app' | Out-Null
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'apps/Dependent' -Kind CodeApp -PackageName 'dependent-app' -Dependencies @{ 'base-app' = '1.0.0' } | Out-Null
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'apps/WorkspaceChild' -Kind CodeApp -PackageName 'workspace-child-app' | Out-Null
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'sites/Independent' -Kind CodeSite -PackageName 'independent-site' | Out-Null
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'apps/Root' -Kind CodeApp -PackageName 'root-app' | Out-Null
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'apps/Root/Child' -Kind CodeApp -PackageName 'root-child-app' | Out-Null

        . $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory

        $basePackagePath = Join-Path $script:sourceDirectory 'apps/Base/package.json'
        $basePackage = Get-Content -LiteralPath $basePackagePath -Raw | ConvertFrom-Json -AsHashtable
        $basePackage['workspaces'] = @{ packages = @('../Workspace*') }
        $basePackage | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $basePackagePath

        $plans = @(Get-AlmCodeProjectBuildPlan -Config @{
                solutions = @(@{
                        name = 'Example'
                        codeApps = @('apps/Base', 'apps/Dependent', 'apps/WorkspaceChild')
                        codeSites = @('sites/Independent')
                    })
            } -SourceDirectory $script:sourceDirectory)
        $plans.Count | Should -Be 4
        $basePlan = @($plans | Where-Object { $_.RelativePath -like '*apps*Base' })[0]
        $dependentPlan = @($plans | Where-Object { $_.RelativePath -like '*apps*Dependent' })[0]
        $workspacePlan = @($plans | Where-Object { $_.RelativePath -like '*apps*WorkspaceChild' })[0]
        $independentPlan = @($plans | Where-Object { $_.RelativePath -like '*sites*Independent' })[0]
        $basePlan.Parallel | Should -BeFalse
        $basePlan.SequentialReason | Should -Match 'dependency'
        $dependentPlan.Parallel | Should -BeFalse
        $dependentPlan.SequentialReason | Should -Match 'dependency'
        $workspacePlan.Parallel | Should -BeFalse
        $workspacePlan.SequentialReason | Should -Match 'dependency'
        $independentPlan.Parallel | Should -BeTrue

        $sharedPlans = @(Get-AlmCodeProjectBuildPlan -Config @{
                solutions = @(@{ name = 'Example'; codeApps = @('apps/Root', 'apps/Root/Child') })
            } -SourceDirectory $script:sourceDirectory)
        $sharedPlans.Count | Should -Be 2
        @($sharedPlans | Where-Object { $_.Parallel }).Count | Should -Be 0
        @($sharedPlans | Where-Object { $_.SequentialReason -match 'shared project or output path' }).Count | Should -Be 2
    }

    It 'stops sequential code project builds after the first failure when build parallelization is disabled' {
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'apps/First' -Kind CodeApp -PackageName 'first-app' | Out-Null
        New-CodeBuildTestProject -Root $script:sourceDirectory -RelativePath 'apps/Second' -Kind CodeApp -PackageName 'second-app' | Out-Null
        Set-Content -LiteralPath (Join-Path $script:sourceDirectory 'alm-config.psd1') -Value @'
@{
    solutions = @(@{
        name = 'Example'
        codeApps = @('apps/First', 'apps/Second')
        codeAppPublishMethod = 'pac'
        solutionCheck = @{}
    })
    build = @{ parallel = $false; maxParallel = 2; versionCollisionGuard = $false }
    assets = @('data')
    hooks = @{}
}
'@
        $env:ALM_TEST_NPM_FAIL_PROJECT = 'First'

        { & $script:buildScript -SourceDirectory $script:sourceDirectory -ArtifactStagingDirectory $script:artifactDirectory } |
            Should -Throw '*Failed to build code app*First*'

        $eventLog = Get-Content -LiteralPath (Join-Path $script:codeBuildLogDirectory 'events.log') -Raw
        $eventLog | Should -Match 'First\|ci\|'
        $eventLog | Should -Not -Match 'Second\|'
        $timings = Get-Content -LiteralPath (Join-Path $script:artifactDirectory 'build-timings.json') -Raw | ConvertFrom-Json
        $entries = @($timings.entries)
        @($entries | Where-Object { $_.name -match '^Code app build:.*First$' -and $_.status -eq 'Failed' }).Count | Should -Be 1
        @($entries | Where-Object { $_.name -match '^Code app build:.*Second$' }).Count | Should -Be 0
        @($entries | Where-Object { $_.name -eq 'Build' -and $_.status -eq 'Failed' }).Count | Should -Be 1
    }
}

Describe 'BUILD branch resolution for pull-request validation' {
    BeforeAll {
        $script:pullRequestVersionConfig = @{
            buildVersion = @{
                default = '1.0'
                branches = @{
                    main = '2.5'
                }
            }
        }
    }

    It 'resolves a pull-request merge ref through its target branch' {
        $branchName = Resolve-AlmBuildBranch -SourceBranch 'refs/pull/42/merge' -TargetBranch 'refs/heads/main'
        $branchName | Should -Be 'refs/heads/main'

        # Version, tag and branch identity come from the target branch line.
        $version = Resolve-AlmBuildVersion -Config $script:pullRequestVersionConfig -BranchName $branchName -RunNumber 42 -Provider azdo
        $version.Version | Should -Be '2.5.42-main'
        $version.TagName | Should -Be 'v2.5.42-main'
        $version.BranchName | Should -Be 'main'
    }

    It 'normalizes a bare GitHub target branch name' {
        Resolve-AlmBuildBranch -SourceBranch 'refs/pull/7/merge' -TargetBranch 'release/1.0' |
            Should -Be 'refs/heads/release/1.0'
        Resolve-AlmBuildBranch -SourceBranch 'refs/pull/7/merge' -TargetBranch 'main' |
            Should -Be 'refs/heads/main'
    }

    It 'leaves branch and tag source refs unchanged' {
        Resolve-AlmBuildBranch -SourceBranch 'refs/heads/develop' -TargetBranch 'refs/heads/main' |
            Should -Be 'refs/heads/develop'
        Resolve-AlmBuildBranch -SourceBranch 'refs/tags/v1.2.3' |
            Should -Be 'refs/tags/v1.2.3'

        # Tag runs keep their existing, action-specific versioning diagnostic.
        $tagBranch = Resolve-AlmBuildBranch -SourceBranch 'refs/tags/v1.2.3'
        { Resolve-AlmBuildVersion -Config $script:pullRequestVersionConfig -BranchName $tagBranch -RunNumber 3 -Provider azdo } |
            Should -Throw '*requires a branch ref*'
    }

    It 'explains a pull-request run without a usable target branch' {
        { Resolve-AlmBuildBranch -SourceBranch 'refs/pull/42/merge' } |
            Should -Throw "*'refs/pull/42/merge' has no target branch*System.PullRequest.TargetBranch*"
        { Resolve-AlmBuildBranch -SourceBranch 'refs/pull/42/merge' -TargetBranch '$(System.PullRequest.TargetBranch)' } |
            Should -Throw '*System.PullRequest.TargetBranch*'
        { Resolve-AlmBuildBranch -SourceBranch 'refs/pull/42/merge' -TargetBranch 'refs/tags/v1.2.3' } |
            Should -Throw "*not a refs/heads branch*"
    }
}
