#Requires -Version 7.2
<#
.SYNOPSIS
    Deploys this package to a Dataverse environment.
.DESCRIPTION
    Runs the Package Deployer package beside this script using Microsoft Power
    Platform CLI (pac). Supply target values in deployment-context.json or by
    overriding them with parameters. Values can reference process environment
    variables as ${env:NAME} so secrets do not need to be stored in the JSON file.
.PARAMETER ContextFile
    Path to the JSON context file. Defaults to deployment-context.json beside this
    script when that file exists.
.PARAMETER EnvironmentUrl
    Target Dataverse URL, overriding environmentUrl in the context file.
.PARAMETER TargetName
    Optional target name used by features that support environment-specific
    settings. Defaults to the host name of EnvironmentUrl when omitted.
.PARAMETER ServiceAccountUpn
    Existing enabled user UPN used to own and activate processes, overriding
    serviceAccountUpn in the context file.
.PARAMETER OutputPath
    Directory that receives deployment-receipts, playwright-report and
    playwright-results. Defaults to deployment-output beside this script.
.PARAMETER PackageRoot
    Folder containing the package archive and alm-config.psd1. Defaults to the
    folder containing this script.
.PARAMETER Operation
    Deployment operation context. DEPLOY is the default. BUILD_VALIDATION records a
    validation run and does not take a backup checkpoint.
.PARAMETER Help
    Shows usage information without deploying.
.EXAMPLE
    pwsh .\Deploy-Package.ps1 -ContextFile .\deployment-context.json
#>
[CmdletBinding()]
param(
    [Parameter()][string]$ContextFile = '',
    [Parameter()][string]$EnvironmentUrl = '',
    [Parameter()][string]$TargetName = '',
    [Parameter()][string]$ServiceAccountUpn = '',
    [Parameter()][string]$OutputPath = '',
    [Parameter()][string]$PackageRoot = '',
    [Parameter()][ValidateSet('DEPLOY', 'BUILD_VALIDATION')][string]$Operation = 'DEPLOY',
    [Parameter()][switch]$Help
)

$ErrorActionPreference = 'Stop'

function Write-PackageUsage {
    @'
Deploy this package to a Dataverse environment.

Usage:
  pwsh .\Deploy-Package.ps1 -ContextFile .\deployment-context.json
  pwsh .\Deploy-Package.ps1 -EnvironmentUrl 'https://example.crm.dynamics.com' -ServiceAccountUpn 'svc@example.com'

Parameters:
  -ContextFile <path>       JSON context file (default: deployment-context.json beside this script)
  -EnvironmentUrl <url>     Target Dataverse URL
  -TargetName <name>        Optional target name for environment-specific features
  -ServiceAccountUpn <upn>  Process owner UPN for the default solution key
  -OutputPath <path>        Output directory (default: deployment-output beside this script)
  -PackageRoot <path>       Folder with the package archive and alm-config.psd1 (default: beside this script)
  -Operation <name>         DEPLOY (default) or BUILD_VALIDATION
  -Help                     Show this help

Before running, install Power Platform CLI with its Windows installer and sign in:
  pac auth create --environment 'https://example.crm.dynamics.com'

Values in the context file may use ${env:NAME} to read a secret from the process environment.
'@ | Write-Host
}

function Resolve-PackageContextValue {
    param(
        [Parameter()][AllowNull()]$Value,
        [Parameter(Mandatory)][string]$FieldName
    )

    if ($Value -is [string]) {
        if ($Value -match '^\$\{env:(?<name>[A-Za-z_][A-Za-z0-9_]*)\}$') {
            $variableName = $Matches['name']
            $resolved = [Environment]::GetEnvironmentVariable($variableName, 'Process')
            if ([string]::IsNullOrEmpty($resolved)) {
                throw "Environment variable '$variableName' referenced by $FieldName is not set."
            }
            return [string]$resolved
        }
        if ($Value -match '^<[^>]+>$') {
            throw "Replace the placeholder value in $FieldName before deploying."
        }
        return $Value
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $result = [ordered]@{}
        foreach ($key in @($Value.Keys)) {
            $result[[string]$key] = Resolve-PackageContextValue -Value $Value[$key] -FieldName "$FieldName.$key"
        }
        return $result
    }
    throw "$FieldName must be text."
}

function Get-PackageContextMap {
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Context,
        [Parameter(Mandatory)][string]$Name
    )

    if ($null -eq $Context -or -not $Context.Contains($Name)) {
        return [ordered]@{}
    }
    if ($Context[$Name] -isnot [System.Collections.IDictionary]) {
        throw "Context field '$Name' must be a JSON object."
    }
    return Resolve-PackageContextValue -Value $Context[$Name] -FieldName $Name
}

if ($Help) {
    Write-PackageUsage
    return
}

$packageRootPath = if ([string]::IsNullOrWhiteSpace($PackageRoot)) { $PSScriptRoot } else { [System.IO.Path]::GetFullPath($PackageRoot) }
$contextPath = $ContextFile
if ([string]::IsNullOrWhiteSpace($contextPath)) {
    $defaultContextPath = Join-Path $packageRootPath 'deployment-context.json'
    if (Test-Path -LiteralPath $defaultContextPath -PathType Leaf) {
        $contextPath = $defaultContextPath
    }
}

$context = [ordered]@{}
if (-not [string]::IsNullOrWhiteSpace($contextPath)) {
    if (-not (Test-Path -LiteralPath $contextPath -PathType Leaf)) {
        throw "Context file '$contextPath' was not found."
    }
    try {
        $parsedContext = Get-Content -LiteralPath $contextPath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    }
    catch {
        throw "Context file '$contextPath' is not valid JSON: $($_.Exception.Message)"
    }
    if ($parsedContext -isnot [System.Collections.IDictionary]) {
        throw "Context file '$contextPath' must contain a JSON object."
    }
    $allowedContextFields = @('environmentUrl', 'targetName', 'serviceAccountUpn', 'serviceAccounts', 'connectionReferences', 'environmentVariables', 'variables', 'operation', 'outputPath')
    foreach ($fieldName in @($parsedContext.Keys)) {
        if ([string]$fieldName -notin $allowedContextFields) {
            throw "Context field '$fieldName' is not supported. Supported fields: $($allowedContextFields -join ', ')."
        }
    }
    foreach ($key in $parsedContext.Keys) { $context[$key] = $parsedContext[$key] }
}

if (-not [string]::IsNullOrWhiteSpace($EnvironmentUrl)) { $context['environmentUrl'] = $EnvironmentUrl }
if (-not [string]::IsNullOrWhiteSpace($TargetName)) { $context['targetName'] = $TargetName }
if (-not [string]::IsNullOrWhiteSpace($ServiceAccountUpn)) { $context['serviceAccountUpn'] = $ServiceAccountUpn }
if (-not [string]::IsNullOrWhiteSpace($OutputPath)) { $context['outputPath'] = $OutputPath }
if ($PSBoundParameters.ContainsKey('Operation')) { $context['operation'] = $Operation }

$resolvedEnvironmentUrl = ''
if ($context.Contains('environmentUrl')) {
    $resolvedEnvironmentUrl = [string](Resolve-PackageContextValue -Value $context['environmentUrl'] -FieldName 'environmentUrl')
}
if ([string]::IsNullOrWhiteSpace($resolvedEnvironmentUrl)) {
    throw 'An environment URL is required. Set environmentUrl in deployment-context.json or pass -EnvironmentUrl.'
}
if ($resolvedEnvironmentUrl.Contains('<')) {
    throw 'Replace the placeholder in environmentUrl before deploying.'
}
$parsedEnvironmentUri = $null
if (-not [Uri]::TryCreate($resolvedEnvironmentUrl, [UriKind]::Absolute, [ref]$parsedEnvironmentUri) -or $parsedEnvironmentUri.Scheme -ne 'https') {
    throw "environmentUrl '$resolvedEnvironmentUrl' must be an absolute https URL."
}
$resolvedEnvironmentUrl = $resolvedEnvironmentUrl.TrimEnd('/')

$resolvedTargetName = ''
if ($context.Contains('targetName') -and $null -ne $context['targetName']) {
    $resolvedTargetName = [string](Resolve-PackageContextValue -Value $context['targetName'] -FieldName 'targetName')
    $resolvedTargetName = $resolvedTargetName.Trim()
}
if ([string]::IsNullOrWhiteSpace($resolvedTargetName)) { $resolvedTargetName = $parsedEnvironmentUri.Host }

$resolvedOperation = 'DEPLOY'
if ($context.Contains('operation') -and -not [string]::IsNullOrWhiteSpace([string]$context['operation'])) {
    $resolvedOperation = ([string](Resolve-PackageContextValue -Value $context['operation'] -FieldName 'operation')).Trim().ToUpperInvariant()
}
if ($resolvedOperation -notin @('DEPLOY', 'BUILD_VALIDATION')) {
    throw "operation '$resolvedOperation' is invalid. Use DEPLOY or BUILD_VALIDATION."
}

$packagePath = Join-Path $packageRootPath 'ALM4Dataverse.PackageDeployer.pdpkg.zip'
if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) {
    throw "Package file '$packagePath' was not found in the package folder."
}

function Resolve-PackagePacExecutable {
    # The Windows MSI launcher exits with code 0 even when the inner CLI fails and
    # rejoins arguments without quoting, so prefer its installed tools\pac.exe
    # directly when the command resolves to the launcher folder.
    $pacCommand = Get-Command -Name 'pac' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $pacCommand -or [string]::IsNullOrWhiteSpace([string]$pacCommand.Source)) {
        return $null
    }
    $sourcePath = [string]$pacCommand.Source
    $launcherDirectory = Split-Path -Parent $sourcePath
    $installedDirectories = @(Get-ChildItem -LiteralPath $launcherDirectory -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^Microsoft\.PowerApps\.CLI\.(?<version>\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z\.-]*)?)$' })
    if ($installedDirectories.Count -eq 0) {
        return $sourcePath
    }

    $preferredVersion = ''
    $settingsPath = Join-Path $launcherDirectory 'usersettings.json'
    if (Test-Path -LiteralPath $settingsPath -PathType Leaf) {
        try {
            $settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json -ErrorAction Stop
            $versionProperty = $settings.PSObject.Properties['CliVersion']
            if ($null -ne $versionProperty -and -not [string]::IsNullOrWhiteSpace([string]$versionProperty.Value)) {
                $preferredVersion = [string]$versionProperty.Value
            }
        }
        catch {
            Write-Verbose "Could not read Power Platform CLI launcher settings: $($_.Exception.Message)"
        }
    }
    $selected = $installedDirectories |
        Where-Object { $_.Name.Substring('Microsoft.PowerApps.CLI.'.Length) -eq $preferredVersion } |
        Select-Object -First 1
    if ($null -eq $selected) {
        $selected = $installedDirectories |
            Sort-Object { [version]($_.Name.Substring('Microsoft.PowerApps.CLI.'.Length).Split('-')[0]) } -Descending |
            Select-Object -First 1
    }
    $innerExecutable = Join-Path (Join-Path $selected.FullName 'tools') 'pac.exe'
    if (Test-Path -LiteralPath $innerExecutable -PathType Leaf) {
        return $innerExecutable
    }
    return $sourcePath
}

$pacExecutable = Resolve-PackagePacExecutable
if ([string]::IsNullOrWhiteSpace($pacExecutable)) {
    throw "Power Platform CLI (pac) was not found on PATH. Install it with the Windows Power Platform CLI installer and sign in before running this script."
}

$environmentVariables = [ordered]@{}
foreach ($variableName in @('variables')) {
    $variableMap = Get-PackageContextMap -Context $context -Name $variableName
    foreach ($key in @($variableMap.Keys)) {
        if ([string]::IsNullOrWhiteSpace([string]$key)) { throw "Context field '$variableName' contains an empty variable name." }
        $resolvedValue = [string]$variableMap[$key]
        if ([string]::IsNullOrEmpty($resolvedValue)) { throw "Context field '$variableName.$key' must not be empty." }
        $environmentVariables[[string]$key] = $resolvedValue
    }
}

$connectionReferenceMap = Get-PackageContextMap -Context $context -Name 'connectionReferences'
if ($connectionReferenceMap.Count -gt 0) {
    foreach ($key in @($connectionReferenceMap.Keys)) {
        if ([string]::IsNullOrWhiteSpace([string]$connectionReferenceMap[$key])) {
            throw "Connection reference '$key' must have a connection ID."
        }
    }
    $environmentVariables['DATAVERSE_CONNECTION_REFS'] = ($connectionReferenceMap | ConvertTo-Json -Compress -Depth 5)
}

$environmentVariableMap = Get-PackageContextMap -Context $context -Name 'environmentVariables'
foreach ($key in @($environmentVariableMap.Keys)) {
    if ([string]::IsNullOrWhiteSpace([string]$key)) { throw 'Context field environmentVariables contains an empty schema name.' }
    $resolvedValue = [string]$environmentVariableMap[$key]
    if ([string]::IsNullOrEmpty($resolvedValue)) { throw "Environment variable '$key' must have a value." }
    $environmentVariables["DataverseEnvVar_$key"] = $resolvedValue
}

$serviceAccountMap = Get-PackageContextMap -Context $context -Name 'serviceAccounts'
$resolvedDefaultServiceAccount = ''
if ($context.Contains('serviceAccountUpn') -and $null -ne $context['serviceAccountUpn']) {
    $resolvedDefaultServiceAccount = [string](Resolve-PackageContextValue -Value $context['serviceAccountUpn'] -FieldName 'serviceAccountUpn')
}
$requiredServiceAccountKeys = [System.Collections.Generic.List[string]]::new()
$configPath = Join-Path $packageRootPath 'alm-config.psd1'
if (Test-Path -LiteralPath $configPath -PathType Leaf) {
    try {
        $config = Import-PowerShellDataFile -LiteralPath $configPath
        if ($config.ContainsKey('solutions')) {
            foreach ($solutionConfig in @($config['solutions'])) {
                if ($solutionConfig -isnot [System.Collections.IDictionary]) { continue }
                $key = 'DataverseServiceAccountUpn'
                if ($solutionConfig.ContainsKey('serviceAccountUpnConfigKey') -and -not [string]::IsNullOrWhiteSpace([string]$solutionConfig['serviceAccountUpnConfigKey'])) {
                    $key = [string]$solutionConfig['serviceAccountUpnConfigKey']
                }
                if (-not ($requiredServiceAccountKeys | Where-Object { $_ -ieq $key })) { $requiredServiceAccountKeys.Add($key) }
            }
        }
    }
    catch {
        $requiredServiceAccountKeys.Clear()
    }
}
if ($requiredServiceAccountKeys.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($resolvedDefaultServiceAccount)) {
    $requiredServiceAccountKeys.Add('DataverseServiceAccountUpn')
}
foreach ($key in @($requiredServiceAccountKeys)) {
    if ($key -ieq 'DataverseServiceAccountUpn') {
        if ([string]::IsNullOrWhiteSpace($resolvedDefaultServiceAccount)) {
            throw 'Set serviceAccountUpn in deployment-context.json or pass -ServiceAccountUpn.'
        }
        $environmentVariables['DataverseServiceAccountUpn'] = $resolvedDefaultServiceAccount
    }
    else {
        if (-not $serviceAccountMap.Contains($key) -or [string]::IsNullOrWhiteSpace([string]$serviceAccountMap[$key])) {
            throw "Set serviceAccounts.$key in deployment-context.json."
        }
        $environmentVariables[$key] = [string]$serviceAccountMap[$key]
    }
}

$resolvedOutputPath = Join-Path $packageRootPath 'deployment-output'
if ($context.Contains('outputPath') -and -not [string]::IsNullOrWhiteSpace([string]$context['outputPath'])) {
    $resolvedOutputPath = [string](Resolve-PackageContextValue -Value ([string]$context['outputPath']) -FieldName 'outputPath')
}
$resolvedOutputPath = [System.IO.Path]::GetFullPath($resolvedOutputPath)
$null = New-Item -ItemType Directory -Path $resolvedOutputPath -Force
$environmentVariables['ALM4DATAVERSE_OUTER_ARTIFACTS_PATH'] = $resolvedOutputPath
$environmentVariables['ALM_ENVIRONMENT_NAME'] = $resolvedTargetName

$savedEnvironment = @{}
foreach ($name in @($environmentVariables.Keys)) {
    $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    [Environment]::SetEnvironmentVariable($name, [string]$environmentVariables[$name], 'Process')
}
$previousNativePreference = $PSNativeCommandUseErrorActionPreference
try {
    $pacArguments = @('package', 'deploy', '--package', $packagePath, '--environment', $resolvedEnvironmentUrl, '--logConsole')
    if ($resolvedOperation -ne 'DEPLOY') {
        $pacArguments += @('--settings', "ALM4DATAVERSE_PACKAGE_OPERATION=$resolvedOperation")
    }
    Write-Host "Deploying $packagePath to $resolvedEnvironmentUrl..."
    $PSNativeCommandUseErrorActionPreference = $false
    & $pacExecutable @pacArguments
    $deploymentExitCode = $LASTEXITCODE
    if ($deploymentExitCode -ne 0) {
        throw "Package deployment failed with exit code $deploymentExitCode. Check the output above and the target environment."
    }
}
finally {
    $PSNativeCommandUseErrorActionPreference = $previousNativePreference
    foreach ($name in @($savedEnvironment.Keys)) {
        [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
    }
}

Write-Host "Deployment completed. Outputs are in '$resolvedOutputPath'."
