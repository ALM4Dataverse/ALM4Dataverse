#Requires -Version 7.2
<#
.SYNOPSIS
    Deploys this package to a Dataverse environment.
.DESCRIPTION
    Runs the Package Deployer package beside this script using Microsoft Power
    Platform CLI (pac). The script creates a temporary PAC authentication profile
    using DefaultAzureCredential, which supports an Azure CLI sign-in, environment
    credentials, managed identity and other ambient Azure credentials. When
    DefaultAzureCredential cannot sign in during an interactive session, the script
    opens Azure CLI's interactive sign-in prompt and retries; non-interactive runs
    use only non-interactive credential types and fail when none are available. The
    temporary profile is removed and the PAC auth and token state is restored before
    exiting. Supply target values in deployment-context.json or by overriding them
    with parameters. Values can reference process environment variables as
    ${env:NAME} so secrets do not need to be stored in the JSON file.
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
.PARAMETER NonInteractive
    Fails instead of starting the Azure CLI interactive sign-in prompt when
    non-interactive Azure credentials are unavailable.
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
    [Parameter()][switch]$NonInteractive,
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
  -NonInteractive           Fail instead of starting the interactive Azure CLI sign-in prompt when no non-interactive Azure credential is available
  -Help                     Show this help

Before running, install Power Platform CLI with its Windows installer. Make an Azure
identity available to DefaultAzureCredential, for example with an Azure CLI sign-in:
  az login

If no non-interactive credential is available in an interactive session, the script
shows the credential error and opens the Azure CLI interactive sign-in prompt
(az login), then retries. In non-interactive sessions it uses only non-interactive
credential types and fails when none are available. It creates a temporary PAC
authentication profile, uses it for the deployment, and restores the original PAC
auth and token state afterwards.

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
    throw "Power Platform CLI (pac) was not found on PATH. Install it with the Windows Power Platform CLI installer before running this script."
}

function Invoke-PackageCapturedCommand {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string[]]$Arguments
    )

    $previousNativePreference = $PSNativeCommandUseErrorActionPreference
    try {
        $PSNativeCommandUseErrorActionPreference = $false
        $output = @(& $FilePath @Arguments 2>&1)
        $exitCode = $LASTEXITCODE
    }
    finally {
        $PSNativeCommandUseErrorActionPreference = $previousNativePreference
    }
    $lines = @($output | ForEach-Object { [string]$_ })
    return [pscustomobject]@{
        ExitCode = $exitCode
        Lines    = $lines
        Text     = (($lines -join "`n").Trim())
    }
}

function Get-PackagePacActiveProfileIndex {
    # Record the active profile by index so it can be restored even when its name is empty.
    $result = Invoke-PackageCapturedCommand -FilePath $pacExecutable -Arguments @('auth', 'list')
    if ($result.ExitCode -ne 0) {
        $detail = if ([string]::IsNullOrWhiteSpace($result.Text)) { '' } else { "`n$($result.Text)" }
        throw "Could not list Power Platform CLI authentication profiles.$detail"
    }
    foreach ($line in @($result.Lines)) {
        if ([string]$line -match '^\s*\[(?<index>\d+)\]\s+\*\s+') {
            return [int]$Matches['index']
        }
    }
    return $null
}

function Get-PackagePacStateDirectory {
    $candidate = Split-Path -Parent $pacExecutable
    for ($level = 0; $level -lt 4; $level++) {
        if ([string]::IsNullOrWhiteSpace($candidate)) {
            break
        }
        if ((Split-Path -Leaf $candidate) -ieq 'PowerAppsCli') {
            return $candidate
        }
        $parent = Split-Path -Parent $candidate
        if ([string]::IsNullOrWhiteSpace($parent) -or $parent -eq $candidate) {
            break
        }
        $candidate = $parent
    }
    return $null
}

function Get-PackagePacStateSnapshot {
    # PAC profile creation and interactive sign-in can modify authprofiles_v2.json
    # (including replacing profiles that compare equal) and the shared MSAL token
    # cache. Snapshot the existing PAC state so cleanup restores it exactly.
    $stateDirectory = Get-PackagePacStateDirectory
    if ([string]::IsNullOrWhiteSpace($stateDirectory)) {
        return $null
    }
    $files = @()
    foreach ($fileName in @('authprofiles_v2.json', 'tokencache_msalv3.dat', 'tokencache_spn_msalv3.dat', 'tokencache.dat', 'pac.spn.cache.dat', 'tokencache_msalv3_keychain.dat', 'tokencache_spn_msalv3_keychain.dat')) {
        $path = Join-Path $stateDirectory $fileName
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $files += [pscustomobject]@{
                Path   = $path
                Exists = $true
                Bytes  = [System.IO.File]::ReadAllBytes($path)
            }
        }
        else {
            $files += [pscustomobject]@{
                Path   = $path
                Exists = $false
                Bytes  = $null
            }
        }
    }
    return [pscustomobject]@{ Files = @($files) }
}

function Restore-PackagePacStateSnapshot {
    param([Parameter()][AllowNull()]$Snapshot)

    if ($null -eq $Snapshot) {
        return @()
    }
    $issues = [System.Collections.Generic.List[string]]::new()
    foreach ($file in @($Snapshot.Files)) {
        try {
            if ($file.Exists) {
                $currentBytes = if (Test-Path -LiteralPath $file.Path -PathType Leaf) { [System.IO.File]::ReadAllBytes($file.Path) } else { $null }
                $same = $null -ne $currentBytes -and $currentBytes.Length -eq $file.Bytes.Length
                if ($same) {
                    for ($index = 0; $index -lt $currentBytes.Length; $index++) {
                        if ($currentBytes[$index] -ne $file.Bytes[$index]) {
                            $same = $false
                            break
                        }
                    }
                }
                if (-not $same) {
                    [System.IO.File]::WriteAllBytes($file.Path, $file.Bytes)
                }
            }
            elseif (Test-Path -LiteralPath $file.Path -PathType Leaf) {
                Remove-Item -LiteralPath $file.Path -Force -ErrorAction Stop
            }
        }
        catch {
            $issues.Add("Could not restore PAC state file '$($file.Path)': $($_.Exception.Message)")
        }
    }
    return @($issues.ToArray())
}

function Show-PackagePacProfileDetection {
    $whoResult = Invoke-PackageCapturedCommand -FilePath $pacExecutable -Arguments @('auth', 'who')
    if ($whoResult.ExitCode -ne 0) {
        Write-Host 'Detected an existing Azure login through DefaultAzureCredential.'
        return
    }
    $connectionType = ''
    $details = [System.Collections.Generic.List[string]]::new()
    foreach ($line in @($whoResult.Lines)) {
        $trimmed = ([string]$line).Trim()
        if ([string]::IsNullOrWhiteSpace($connectionType) -and $trimmed -match '^Connected as (?<type>.+)$') {
            $connectionType = $Matches['type'].Trim()
            continue
        }
        if ($trimmed -match '^(?<key>User|Type):\s*(?<value>.+)$') {
            $details.Add("$($Matches['key'].ToLowerInvariant()): $($Matches['value'].Trim())")
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($connectionType) -and $details.Count -gt 0) {
        Write-Host "Detected an existing Azure login: $connectionType ($($details -join ', '))."
    }
    elseif ($details.Count -gt 0) {
        Write-Host "Detected an existing Azure login ($($details -join ', '))."
    }
    elseif (-not [string]::IsNullOrWhiteSpace($connectionType)) {
        Write-Host "Detected an existing Azure login: $connectionType."
    }
    else {
        Write-Host 'Detected an existing Azure login through DefaultAzureCredential.'
    }
}

function Test-PackageInteractiveSignInAvailable {
    if ($NonInteractive) {
        return $false
    }
    if ([string]::Equals([string]$env:CI, 'true', [System.StringComparison]::OrdinalIgnoreCase)) {
        return $false
    }
    if ([string]::Equals([string]$env:GITHUB_ACTIONS, 'true', [System.StringComparison]::OrdinalIgnoreCase)) {
        return $false
    }
    if ([string]::Equals([string]$env:TF_BUILD, 'True', [System.StringComparison]::OrdinalIgnoreCase)) {
        return $false
    }
    return $true
}

function Invoke-PackageTemporaryPacProfileCleanup {
    param(
        [Parameter(Mandatory)][string]$ProfileName,
        [Parameter()][AllowNull()]$PreviousActiveIndex,
        [switch]$ProfileCreated
    )

    $issues = [System.Collections.Generic.List[string]]::new()
    $profileExists = $true
    if (-not $ProfileCreated) {
        # A failed pac auth create can still persist a profile before reporting an
        # error, so check for the unique name before deciding whether cleanup is needed.
        $listResult = Invoke-PackageCapturedCommand -FilePath $pacExecutable -Arguments @('auth', 'list')
        if ($listResult.ExitCode -ne 0) {
            $detail = if ([string]::IsNullOrWhiteSpace($listResult.Text)) { '' } else { "`n$($listResult.Text)" }
            $issues.Add("Could not inspect PAC authentication profiles while cleaning up '$ProfileName'.$detail")
            return @($issues.ToArray())
        }
        $profileExists = $false
        $profileNamePattern = '(^|\s)' + [regex]::Escape($ProfileName) + '(\s|$)'
        foreach ($line in @($listResult.Lines)) {
            if ([string]$line -match $profileNamePattern) {
                $profileExists = $true
                break
            }
        }
    }
    if ($profileExists) {
        $deleteResult = Invoke-PackageCapturedCommand -FilePath $pacExecutable -Arguments @('auth', 'delete', '--name', $ProfileName)
        if ($deleteResult.ExitCode -ne 0) {
            $detail = if ([string]::IsNullOrWhiteSpace($deleteResult.Text)) { '' } else { "`n$($deleteResult.Text)" }
            $issues.Add("Could not remove temporary PAC authentication profile '$ProfileName'.$detail")
        }
        if ($null -ne $PreviousActiveIndex) {
            $selectResult = Invoke-PackageCapturedCommand -FilePath $pacExecutable -Arguments @('auth', 'select', '--index', [string]$PreviousActiveIndex)
            if ($selectResult.ExitCode -ne 0) {
                $detail = if ([string]::IsNullOrWhiteSpace($selectResult.Text)) { '' } else { "`n$($selectResult.Text)" }
                $issues.Add("Could not restore previous PAC authentication profile index $PreviousActiveIndex.$detail")
            }
        }
    }
    return @($issues.ToArray())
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

$previousPacProfileIndex = Get-PackagePacActiveProfileIndex
$pacStateSnapshot = Get-PackagePacStateSnapshot
$temporaryPacProfileName = 'ALM4D-Pkg-' + ([Guid]::NewGuid().ToString('N').Substring(0, 8))
$temporaryPacProfileAttempted = $false
$temporaryPacProfileCreated = $false
$deploymentError = $null
$cleanupIssues = @()
try {
    $temporaryPacProfileAttempted = $true
    Write-Host 'Authenticating Power Platform CLI with the default Azure credential...'
    $createResult = Invoke-PackageCapturedCommand -FilePath $pacExecutable -Arguments @('auth', 'create', '--managedIdentity', '--name', $temporaryPacProfileName, '--environment', $resolvedEnvironmentUrl)
    if ($createResult.ExitCode -ne 0) {
        $defaultCredentialDetail = if ([string]::IsNullOrWhiteSpace($createResult.Text)) { '' } else { "`n$($createResult.Text)" }
        $partialCleanupIssues = @(if ($null -ne $pacStateSnapshot) {
                Restore-PackagePacStateSnapshot -Snapshot $pacStateSnapshot
            }
            else {
                Invoke-PackageTemporaryPacProfileCleanup -ProfileName $temporaryPacProfileName -PreviousActiveIndex $previousPacProfileIndex
            })
        if ($partialCleanupIssues.Count -gt 0) {
            throw "DefaultAzureCredential sign-in failed and the temporary PAC state cleanup failed:$defaultCredentialDetail`n$($partialCleanupIssues -join "`n")"
        }
        if (-not (Test-PackageInteractiveSignInAvailable)) {
            throw "Could not authenticate to Power Platform CLI using non-interactive Azure credentials from DefaultAzureCredential. Configure environment credentials, workload identity, managed identity or an Azure CLI sign-in, or run interactively for the Azure CLI sign-in prompt.$defaultCredentialDetail"
        }
        Write-Host "DefaultAzureCredential sign-in did not succeed.$defaultCredentialDetail"
        $azCommand = Get-Command -Name 'az' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -eq $azCommand -or [string]::IsNullOrWhiteSpace([string]$azCommand.Source)) {
            throw "No existing Azure login was detected and Azure CLI (az) was not found on PATH. Install Azure CLI and retry so the wrapper can open the az login prompt."
        }
        Write-Host 'No existing non-interactive Azure login was detected. Starting Azure CLI sign-in...'
        $azPreviousNativePreference = $PSNativeCommandUseErrorActionPreference
        try {
            $PSNativeCommandUseErrorActionPreference = $false
            & ([string]$azCommand.Source) login --allow-no-subscriptions
            $azLoginExitCode = $LASTEXITCODE
        }
        finally {
            $PSNativeCommandUseErrorActionPreference = $azPreviousNativePreference
        }
        if ($azLoginExitCode -ne 0) {
            throw "Azure CLI interactive sign-in did not complete (exit code $azLoginExitCode)."
        }
        Write-Host 'Azure CLI sign-in completed. Retrying Power Platform CLI authentication with the detected Azure login...'
        $retryResult = Invoke-PackageCapturedCommand -FilePath $pacExecutable -Arguments @('auth', 'create', '--managedIdentity', '--name', $temporaryPacProfileName, '--environment', $resolvedEnvironmentUrl)
        if ($retryResult.ExitCode -ne 0) {
            $retryDetail = if ([string]::IsNullOrWhiteSpace($retryResult.Text)) { '' } else { "`n$($retryResult.Text)" }
            throw "Azure CLI sign-in completed, but DefaultAzureCredential still could not authenticate Power Platform CLI for '$resolvedEnvironmentUrl'.$retryDetail"
        }
    }
    $temporaryPacProfileCreated = $true
    Show-PackagePacProfileDetection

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
            if ($null -eq $savedEnvironment[$name]) {
                Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
            }
            else {
                [Environment]::SetEnvironmentVariable($name, [string]$savedEnvironment[$name], 'Process')
            }
        }
    }
}
catch {
    $deploymentError = $_
}
finally {
    if ($null -ne $pacStateSnapshot) {
        $cleanupIssues += @(Restore-PackagePacStateSnapshot -Snapshot $pacStateSnapshot)
        if ($cleanupIssues.Count -gt 0 -and $temporaryPacProfileAttempted) {
            $cleanupIssues += @(Invoke-PackageTemporaryPacProfileCleanup -ProfileName $temporaryPacProfileName -PreviousActiveIndex $previousPacProfileIndex -ProfileCreated:$temporaryPacProfileCreated)
        }
    }
    elseif ($temporaryPacProfileAttempted) {
        $cleanupIssues += @(Invoke-PackageTemporaryPacProfileCleanup -ProfileName $temporaryPacProfileName -PreviousActiveIndex $previousPacProfileIndex -ProfileCreated:$temporaryPacProfileCreated)
    }
}

if ($cleanupIssues.Count -gt 0) {
    $cleanupMessage = ($cleanupIssues -join "`n")
    if ($null -ne $deploymentError) {
        throw "$($deploymentError.Exception.Message)`nTemporary PAC authentication cleanup also failed:`n$cleanupMessage"
    }
    throw "The deployment ran, but temporary PAC authentication cleanup failed:`n$cleanupMessage"
}
if ($null -ne $deploymentError) {
    throw $deploymentError
}

Write-Host "Deployment completed. Outputs are in '$resolvedOutputPath'."
