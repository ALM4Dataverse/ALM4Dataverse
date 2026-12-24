function Get-SetupPlaywrightTestConfiguration {
    <#
    .SYNOPSIS
        Reads the playwright UI test settings into an editable configuration map.
    .DESCRIPTION
        Setup uses the same opt-in environment model as the runtime. Missing keys
        receive defaults; unknown keys are preserved so a setup write does not drop
        a newer supported setting. Account slots are validated as lower-case names
        because they become provider variable names.
    .PARAMETER Config
        Imported alm-config.psd1 data.
    .OUTPUTS
        Ordered hashtable with enabled, path, runOn, failOperation, timeoutMinutes,
        accounts, accountAuthentication, environmentMode, environments,
        excludedEnvironments and devWorkflow.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][System.Collections.IDictionary]$Config = @{}
    )

    $result = [ordered]@{}
    if ($Config.Contains('playwright') -and $Config['playwright'] -is [System.Collections.IDictionary]) {
        foreach ($key in $Config['playwright'].Keys) {
            $result[[string]$key] = $Config['playwright'][$key]
        }
    }

    if (-not $result.Contains('enabled')) { $result.enabled = $false }
    if (-not $result.Contains('path') -or [string]::IsNullOrWhiteSpace([string]$result.path)) { $result.path = 'tests/playwright' }
    if (-not $result.Contains('runOn')) { $result.runOn = @() }
    if (-not $result.Contains('failOperation')) { $result.failOperation = $true }
    if (-not $result.Contains('timeoutMinutes')) { $result.timeoutMinutes = 30 }
    if (-not $result.Contains('accounts')) { $result.accounts = @() }
    if (-not $result.Contains('accountAuthentication')) { $result.accountAuthentication = 'Password' }
    if (-not $result.Contains('environmentMode')) { $result.environmentMode = 'OptIn' }
    if (-not $result.Contains('environments')) { $result.environments = @() }
    if (-not $result.Contains('excludedEnvironments')) { $result.excludedEnvironments = @() }
    if (-not $result.Contains('devWorkflow')) { $result.devWorkflow = $true }

    $result.enabled = [bool]$result.enabled
    $result.path = ([string]$result.path).Trim().Replace('\', '/').TrimEnd('/')
    $result.runOn = @(@($result.runOn) | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    if ($result.runOn.Count -eq 0) { $result.runOn = @('preExport', 'preDeploy') }
    $result.failOperation = [bool]$result.failOperation
    $result.timeoutMinutes = [int]$result.timeoutMinutes
    $result.accounts = @(
        @($result.accounts) |
            ForEach-Object { ([string]$_).Trim().ToLowerInvariant() } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            Select-Object -Unique
    )
    $result.accountAuthentication = if ([string]$result.accountAuthentication -eq 'Certificate') { 'Certificate' } else { 'Password' }
    $result.environmentMode = if ([string]$result.environmentMode -eq 'All') { 'All' } else { 'OptIn' }
    $result.environments = @(@($result.environments) | ForEach-Object { ([string]$_).Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    $result.excludedEnvironments = @(@($result.excludedEnvironments) | ForEach-Object { ([string]$_).Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    $result.devWorkflow = [bool]$result.devWorkflow

    return $result
}

function ConvertTo-SetupPlaywrightConfigurationData {
    <#
    .SYNOPSIS
        Serializes editable UI test settings into alm-config.psd1 data.
    .DESCRIPTION
        Emits only PowerShell data types and sorts the known keys in a stable order.
        Unknown keys on the editable map are preserved after the known keys.
    .PARAMETER Configuration
        Map returned by Get-SetupPlaywrightTestConfiguration.
    .OUTPUTS
        Hashtable suitable for Set-AlmConfigSetupSettingsInFile.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration
    )

    $known = @('enabled', 'path', 'runOn', 'failOperation', 'timeoutMinutes', 'accounts', 'accountAuthentication', 'environmentMode', 'environments', 'excludedEnvironments', 'devWorkflow')
    $result = [ordered]@{}
    foreach ($key in $known) {
        if ($Configuration.Contains($key)) {
            $result[$key] = $Configuration[$key]
        }
    }
    foreach ($key in $Configuration.Keys) {
        if ([string]$key -notin $known) {
            $result[[string]$key] = $Configuration[$key]
        }
    }

    return $result
}

function Get-SetupPlaywrightAuthentication {
    <#
    .SYNOPSIS
        Returns the normalized authentication method for account slots.
    .DESCRIPTION
        Password is the default. Certificate selects Entra ID certificate-based
        authentication for every configured slot.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$Configuration
    )

    $value = $null
    if ($Configuration -is [System.Collections.IDictionary]) {
        if ($Configuration.Contains('accountAuthentication')) {
            $value = $Configuration['accountAuthentication']
        }
    }
    elseif ($null -ne $Configuration -and $Configuration.PSObject.Properties.Name -contains 'accountAuthentication') {
        $value = $Configuration.accountAuthentication
    }

    if ([string]$value -eq 'Certificate') {
        return 'Certificate'
    }
    return 'Password'
}

function Get-SetupPlaywrightTestSummary {
    <#
    .SYNOPSIS
        Formats UI test enablement, stages and account slots for the setup map.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration
    )

    if (-not [bool]$Configuration.enabled) {
        return 'Disabled'
    }

    $stages = @($Configuration.runOn)
    $stageText = if ($stages.Count -eq 0) { 'no stages selected' } else { $stages -join ', ' }
    $methodText = if ((Get-SetupPlaywrightAuthentication -Configuration $Configuration) -eq 'Certificate') { 'certificate' } else { 'password + TOTP' }
    $accountText = if (@($Configuration.accounts).Count -eq 0) { 'no account slots' } else { @($Configuration.accounts) -join ', ' }
    $environmentText = if ([string]$Configuration.environmentMode -eq 'All') {
        if (@($Configuration.excludedEnvironments).Count -eq 0) { 'all environments' } else { "all except $(@($Configuration.excludedEnvironments) -join ', ')" }
    }
    elseif (@($Configuration.environments).Count -eq 0) {
        'no environments selected'
    }
    else {
        @($Configuration.environments) -join ', '
    }
    return "$stageText; $methodText; $accountText; $environmentText"
}

function Get-SetupPlaywrightTestWarning {
    <#
    .SYNOPSIS
        Returns setup warnings for incomplete or risky UI test settings.
    .DESCRIPTION
        Warnings do not block preview. The shared Playwright rules evaluate the
        configuration and checked-in test folder; the live environment account state
        supplies the provider values setup can see. The runtime still fails clearly
        when an enabled environment is missing accounts or provider values.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter()][string]$RepositoryRoot = '',
        [Parameter()][AllowEmptyCollection()][object[]]$BranchStates = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    if (-not [bool]$Configuration.enabled) {
        return @()
    }
    $diagnosticConfiguration = [ordered]@{
        playwright          = $Configuration
        warningSuppressions = @($Suppressions)
    }
    $facts = @{
        ApplicationConfiguration    = $diagnosticConfiguration
        PlaywrightRepositoryRoot    = $RepositoryRoot
    }
    if (@($BranchStates).Count -gt 0) {
        $environmentState = [ordered]@{}
        foreach ($target in @(Get-SetupPlaywrightTargetEnvironments -BranchStates @($BranchStates))) {
            $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $target -PropertyName 'Name')
            if ([string]::IsNullOrWhiteSpace($environmentName)) { continue }
            $environmentConfiguration = Get-OptionalObjectPropertyValue -InputObject $target -PropertyName 'Configuration'
            $runtimeValues = Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'DataverseRuntimeValues'
            $configuredNames = [System.Collections.Generic.List[string]]::new()
            if ($runtimeValues -is [System.Collections.IDictionary]) {
                foreach ($runtimeName in @($runtimeValues.Keys)) {
                    $state = $runtimeValues[$runtimeName]
                    if ($null -ne $state -and [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsConfigured')) {
                        $configuredNames.Add([string]$runtimeName)
                    }
                }
            }
            $environmentState[$environmentName] = @($configuredNames.ToArray())
        }
        $facts['PlaywrightEnvironmentAccountState'] = $environmentState
    }
    $findings = @(Get-AlmConfigurationDiagnostic -Configuration $diagnosticConfiguration -RepositoryRoot $(if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) { '.' } else { $RepositoryRoot }) -Facts $facts |
            Where-Object { $_.Code -in @('ALM-020', 'ALM-021', 'ALM-022', 'ALM-023', 'ALM-024', 'ALM-025', 'ALM-026') })
    return @($findings | ForEach-Object { "[$($_.Code)] $([string]$_.Message)" })
}
function Get-SetupPlaywrightAccountRuntimeName {
    <#
    .SYNOPSIS
        Returns the provider value name for one account slot field.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Account,
        [Parameter(Mandatory)][ValidateSet('username', 'password', 'totpSecret', 'certificate', 'certificatePassword')][string]$Kind
    )

    $suffix = switch ($Kind) {
        'username' { 'USERNAME' }
        'password' { 'PASSWORD' }
        'totpSecret' { 'TOTP_SECRET' }
        'certificate' { 'CERTIFICATE' }
        'certificatePassword' { 'CERTIFICATE_PASSWORD' }
    }
    return "ALM_TEST_$($Account.ToUpperInvariant())_$suffix"
}

function Test-SetupPlaywrightEnvironmentSelected {
    <#
    .SYNOPSIS
        Reports whether setup should store and run UI test values for an environment.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter()][AllowEmptyString()][string]$EnvironmentName
    )

    if ($null -eq $Configuration -or -not [bool]$Configuration.enabled -or [string]::IsNullOrWhiteSpace($EnvironmentName)) {
        return $false
    }
    if ([string]$Configuration.environmentMode -eq 'All') {
        return -not (@($Configuration.excludedEnvironments) | Where-Object { $_ -ieq $EnvironmentName })
    }
    return [bool](@($Configuration.environments) | Where-Object { $_ -ieq $EnvironmentName })
}

function Get-SetupPlaywrightSecretVariableNames {
    <#
    .SYNOPSIS
        Returns the credential provider names for configured slots.
    .DESCRIPTION
        Password authentication returns the password and optional TOTP names;
        certificate authentication returns the Base64 PFX and optional PFX password
        names.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the collection of provider secret names consumed by setup generators.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowEmptyCollection()][string[]]$Accounts = @(),
        [Parameter()][ValidateSet('Password', 'Certificate')][string]$Authentication = 'Password'
    )

    return [string[]]@(
        foreach ($account in @($Accounts)) {
            if ($Authentication -eq 'Certificate') {
                Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind certificate
                Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind certificatePassword
            }
            else {
                Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind password
                Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind totpSecret
            }
        }
    )
}

function Get-SetupPlaywrightEnabledSecretVariableNames {
    <#
    .SYNOPSIS
        Returns UI test secret names only when UI tests are enabled.
    .DESCRIPTION
        Disabled UI test settings may retain account slots from earlier runs.
        Their provider secret names must not be exposed to unrelated jobs, so the
        list is empty unless the configuration enables the feature.
    .PARAMETER Configuration
        Editable Playwright configuration map or setup result object.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the collection of provider secret names consumed by setup generators.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowNull()][object]$Configuration
    )

    if ($null -eq $Configuration) { return [string[]]@() }
    $enabled = $false
    $accounts = @()
    if ($Configuration -is [System.Collections.IDictionary]) {
        if ($Configuration.Contains('enabled')) { $enabled = [bool]$Configuration['enabled'] }
        if ($Configuration.Contains('accounts')) { $accounts = @($Configuration['accounts']) }
    }
    else {
        $propertyNames = @($Configuration.PSObject.Properties.Name)
        if ($propertyNames -contains 'enabled') { $enabled = [bool]$Configuration.enabled }
        if ($propertyNames -contains 'accounts') { $accounts = @($Configuration.accounts) }
    }
    if (-not $enabled) { return [string[]]@() }
    return [string[]]@(Get-SetupPlaywrightSecretVariableNames -Accounts $accounts -Authentication (Get-SetupPlaywrightAuthentication -Configuration $Configuration))
}

function Get-SetupPlaywrightTargetEnvironments {
    <#
    .SYNOPSIS
        Returns unique DEV, deployment and validation targets with environment configs.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the collection of setup targets shown in the environment picker.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$BranchStates = @()
    )

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $targets = [System.Collections.Generic.List[object]]::new()
    foreach ($environment in @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($BranchStates))) {
        $shortName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
        if ([string]::IsNullOrWhiteSpace($shortName) -or -not $seen.Add($shortName)) {
            continue
        }
        $targets.Add([pscustomobject]@{
                Name          = $shortName
                Url           = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Url')
                Configuration = $environment
            })
    }
    return @($targets | Sort-Object -Property Name)
}

function Invoke-SetupPlaywrightAccountValuesEditor {
    <#
    .SYNOPSIS
        Fills UI test account values for one provider environment.
    .DESCRIPTION
        Values are stored as provider runtime values on the environment object, not
        in alm-config.psd1. Usernames are non-secret variables; passwords, TOTP
        seeds, certificates and PFX passwords are secrets. Blank input keeps an
        existing value, and existing secrets are never displayed. The selected
        authentication method decides whether password/TOTP or certificate values
        are collected.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$EnvironmentConfiguration,
        [Parameter()][AllowEmptyCollection()][string[]]$Accounts = @(),
        [Parameter()][ValidateSet('Password', 'Certificate')][string]$Authentication = 'Password',
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/playwright-tests.md',
        [Parameter()][string]$HelpRef
    )

    if (@($Accounts).Count -eq 0) {
        Write-Host 'Add at least one account slot before filling account values.' -ForegroundColor Yellow
        return
    }

    foreach ($account in @($Accounts)) {
        $usernameName = Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind username
        $usernameState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName $usernameName
        $currentUsername = [string](Get-OptionalObjectPropertyValue -InputObject $usernameState -PropertyName 'Value')

        $username = Read-TextWithDefault `
            -Prompt "Username for account slot '$account' in '$($EnvironmentConfiguration.ShortName)'" `
            -DefaultValue $currentUsername `
            -AllowEmpty `
            -PromptGuidanceLines @(
                'Enter the UPN of the test account that should sign in for this slot.',
                'The value is stored as a provider variable, not in alm-config.psd1.',
                'Leave blank to keep an existing value or to leave this slot unconfigured.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if (-not [string]::IsNullOrWhiteSpace($username)) {
            Update-SetupDataverseRuntimeValueState `
                -EnvironmentConfiguration $EnvironmentConfiguration `
                -RuntimeName $usernameName `
                -Value $username.Trim() `
                -IsConfigured:$true `
                -IsSensitive:$false
        }

        if ($Authentication -eq 'Certificate') {
            $certificateName = Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind certificate
            $certificatePasswordName = Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind certificatePassword
            $certificateState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName $certificateName
            $certificatePasswordState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName $certificatePasswordName
            $hasCertificate = $null -ne $certificateState -and [bool](Get-OptionalObjectPropertyValue -InputObject $certificateState -PropertyName 'IsConfigured')
            $hasCertificatePassword = $null -ne $certificatePasswordState -and [bool](Get-OptionalObjectPropertyValue -InputObject $certificatePasswordState -PropertyName 'IsConfigured')

            if (-not $hasCertificate -or (Read-YesNo -Prompt "Replace the configured certificate for slot '$account' in '$($EnvironmentConfiguration.ShortName)'?" -DefaultNo -PromptGuidanceLines @('The existing certificate cannot be displayed. Choose No to keep it unchanged.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef)) {
                $certificate = Read-SecretText `
                    -Prompt "Base64 PFX certificate for account slot '$account' in '$($EnvironmentConfiguration.ShortName)' (blank keeps the existing value)" `
                    -AllowEmpty `
                    -PromptGuidanceLines @(
                        'Export the account certificate as a PFX file, then paste its Base64 text.',
                        'The certificate is stored as a provider secret and is never written to alm-config.psd1 or logs.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if (-not [string]::IsNullOrEmpty($certificate)) {
                    Update-SetupDataverseRuntimeValueState `
                        -EnvironmentConfiguration $EnvironmentConfiguration `
                        -RuntimeName $certificateName `
                        -Value ($certificate -replace '\s', '') `
                        -IsConfigured:$true `
                        -IsSensitive:$true
                }
            }

            $configureCertificatePassword = if ($hasCertificatePassword) {
                Read-YesNo `
                    -Prompt "Replace the configured PFX password for slot '$account' in '$($EnvironmentConfiguration.ShortName)'?" `
                    -DefaultNo `
                    -PromptGuidanceLines @('The existing PFX password cannot be displayed. Choose No to keep it unchanged.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
            }
            else {
                Read-YesNo `
                    -Prompt "Does the PFX certificate for slot '$account' in '$($EnvironmentConfiguration.ShortName)' have a password?" `
                    -PromptGuidanceLines @(
                        'Export the PFX with a password when the certificate or export policy requires one.',
                        'Choose No when the PFX has no password.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
            }
            if ($configureCertificatePassword) {
                $certificatePassword = Read-SecretText `
                    -Prompt "PFX password for account slot '$account' in '$($EnvironmentConfiguration.ShortName)' (blank keeps the existing value)" `
                    -AllowEmpty `
                    -PromptGuidanceLines @('The PFX password is stored as a provider secret and is never logged.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if (-not [string]::IsNullOrEmpty($certificatePassword)) {
                    Update-SetupDataverseRuntimeValueState `
                        -EnvironmentConfiguration $EnvironmentConfiguration `
                        -RuntimeName $certificatePasswordName `
                        -Value $certificatePassword `
                        -IsConfigured:$true `
                        -IsSensitive:$true
                }
            }
            continue
        }

        $passwordName = Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind password
        $totpName = Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind totpSecret
        $passwordState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName $passwordName
        $totpState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName $totpName
        $hasPassword = $null -ne $passwordState -and [bool](Get-OptionalObjectPropertyValue -InputObject $passwordState -PropertyName 'IsConfigured')

        if (-not $hasPassword -or (Read-YesNo -Prompt "Replace the configured password for slot '$account' in '$($EnvironmentConfiguration.ShortName)'?" -DefaultNo -PromptGuidanceLines @('The existing secret cannot be displayed. Choose No to keep it unchanged.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef)) {
            $password = Read-SecretText `
                -Prompt "Password for account slot '$account' in '$($EnvironmentConfiguration.ShortName)' (blank keeps the existing value)" `
                -AllowEmpty `
                -PromptGuidanceLines @('The password is stored as a provider secret and is never written to alm-config.psd1 or logs.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            if (-not [string]::IsNullOrEmpty($password)) {
                Update-SetupDataverseRuntimeValueState `
                    -EnvironmentConfiguration $EnvironmentConfiguration `
                    -RuntimeName $passwordName `
                    -Value $password `
                    -IsConfigured:$true `
                    -IsSensitive:$true
            }
        }

        $hasTotp = $null -ne $totpState -and [bool](Get-OptionalObjectPropertyValue -InputObject $totpState -PropertyName 'IsConfigured')
        $configureTotp = if ($hasTotp) {
            Read-YesNo `
                -Prompt "Replace the configured TOTP seed for slot '$account' in '$($EnvironmentConfiguration.ShortName)'?" `
                -DefaultNo `
                -PromptGuidanceLines @('The existing TOTP secret cannot be displayed. Choose No to keep it unchanged.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
        }
        else {
            Read-YesNo `
                -Prompt "Does account slot '$account' in '$($EnvironmentConfiguration.ShortName)' use TOTP MFA?" `
                -PromptGuidanceLines @(
                    'Automated sign-in supports an authenticator app TOTP seed, not push or number-matching prompts.'
                    'Choose No when the account has no MFA or cannot use TOTP in CI.'
                ) `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
        }
        if ($configureTotp) {
            $totp = Read-SecretText `
                -Prompt "TOTP seed (Base32) for account slot '$account' in '$($EnvironmentConfiguration.ShortName)' (blank keeps the existing value)" `
                -AllowEmpty `
                -PromptGuidanceLines @('Paste the authenticator app secret. It is stored as a provider secret and is never logged.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            if (-not [string]::IsNullOrEmpty($totp)) {
                Update-SetupDataverseRuntimeValueState `
                    -EnvironmentConfiguration $EnvironmentConfiguration `
                    -RuntimeName $totpName `
                    -Value $totp.Trim() `
                    -IsConfigured:$true `
                    -IsSensitive:$true
            }
        }
    }
}

function New-SetupPlaywrightScaffold {
    <#
    .SYNOPSIS
        Writes a starter Playwright project with TOTP sign-in and account fixtures.
    .DESCRIPTION
        Creates missing files under the configured test path and never overwrites an
        existing file. The starter uses ALM_TEST_ variables and writes reports to the
        runner-provided folders. Returned lists report created and skipped paths.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration
    )

    $configuredPath = ([string]$Configuration.path).Replace('\', '/').Trim()
    if ([string]::IsNullOrWhiteSpace($configuredPath) -or
        [System.IO.Path]::IsPathRooted($configuredPath) -or
        $configuredPath -match '^[A-Za-z]:' -or
        @($configuredPath.Split('/') | Where-Object { $_ -in @('.', '..') }).Count -gt 0) {
        throw "The Playwright test path '$($Configuration.path)' must be repository-relative without '.' or '..' segments."
    }
    $repositoryRootFull = [System.IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $testRoot = Join-Path $RepositoryRoot $configuredPath
    $testRootFull = [System.IO.Path]::GetFullPath($testRoot)
    $pathComparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
    if (-not $testRootFull.StartsWith($repositoryRootFull + [System.IO.Path]::DirectorySeparatorChar, $pathComparison)) {
        throw "The Playwright test path '$($Configuration.path)' must remain inside the repository."
    }
    if (-not $PSCmdlet.ShouldProcess($testRoot, 'Create Playwright starter project')) {
        return [pscustomobject]@{ TestRoot = $testRoot; Created = @(); Skipped = @() }
    }
    $almRoot = Join-Path $testRoot 'alm'
    $testsRoot = Join-Path $testRoot 'tests'
    New-Item -ItemType Directory -Path $almRoot -Force | Out-Null
    New-Item -ItemType Directory -Path $testsRoot -Force | Out-Null

    $files = [ordered]@{
        'package.json'          = @'
{
  "name": "alm4dataverse-ui-tests",
  "private": true,
  "scripts": {
    "lint": "eslint .",
    "test:ui": "playwright test",
    "test:ui:report": "playwright show-report",
    "test": "playwright test"
  },
  "devDependencies": {
    "@alm4dataverse/dataverse-analyzers": "^0.2.1",
    "@playwright/test": "^1.64.0",
    "@types/node": "^24.0.0",
    "eslint": "^10.0.0",
    "otpauth": "^9.3.4",
    "typescript": "^5.9.3"
  }
}
'@
        'eslint.config.mjs'     = @'
import dataverse from '@alm4dataverse/dataverse-analyzers'

export default [
    ...dataverse,
    {
        rules: {
            // Optional project-specific overrides go after the recommended preset.
        },
    },
]
'@
        '.gitignore'            = @'
node_modules/
.auth/
playwright-report/
playwright-results/
test-results/
'@
        'playwright.config.ts'  = @'
import { defineConfig, devices } from '@playwright/test';

const globalTimeoutMinutes = Number(process.env.ALM_TEST_TIMEOUT_MINUTES ?? '30');

export default defineConfig({
  // The auth setup lives in alm/, outside the tests folder, so the project root
  // is the test directory and each project selects its own files.
  testDir: '.',
  fullyParallel: false,
  workers: 1,
  globalTimeout: globalTimeoutMinutes * 60_000,
  use: {
    baseURL: process.env.ALM_TEST_BASE_URL,
    trace: 'retain-on-failure',
  },
  reporter: [
    ['html', { outputFolder: process.env.ALM_TEST_REPORT_DIR ?? 'playwright-report', open: 'never' }],
    ['junit', { outputFile: process.env.ALM_TEST_JUNIT_FILE ?? 'playwright-results/results.xml' }],
  ],
  projects: [
    { name: 'auth', testMatch: /alm\/auth\.setup\.ts/ },
    {
      name: 'chromium',
      testMatch: /tests\/.*\.(spec|test)\.ts/,
      dependencies: ['auth'],
      use: { ...devices['Desktop Chrome'] },
    },
  ],
});
'@
        'alm/auth.setup.ts'     = @'
import { test as setup, expect, Browser, Page } from '@playwright/test';
import * as OTPAuth from 'otpauth';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';

type Account = {
  Id: string;
  Username: string;
  Authentication?: 'Password' | 'Certificate';
  PasswordEnvironmentVariable?: string;
  TotpEnvironmentVariable?: string;
  CertificateEnvironmentVariable?: string;
  CertificatePasswordEnvironmentVariable?: string;
  StorageState: string;
};

const accounts: Account[] = JSON.parse(process.env.ALM_TEST_ACCOUNTS ?? '[]');
const loginHost = 'login.microsoftonline.com';
const loginOrigin = `https://${loginHost}`;
// Certificate authentication redirects to certauth.login.microsoftonline.com.
// Chromium only presents a client certificate for matching origins.
const certificateOrigin = 'https://certauth.login.microsoftonline.com';

// Entra ID renders a hidden, off-screen password input on the username page.
// Excluding moveOffScreen keeps the helper on the real password step instead of
// filling that phantom field and timing out later.
const usernameSelectors = [
  'input[type=email]:visible',
  'input[name=loginfmt]:visible',
  'input[placeholder*="Email" i]:visible',
  'input[placeholder*="phone" i]:visible',
];
const passwordSelectors = [
  'input#i0118:not(.moveOffScreen):visible',
  'input[type=password]:not(.moveOffScreen):visible',
  'input[name=passwd]:not(.moveOffScreen):visible',
];
const certificateLinkSelectors = [
  '#idA_PWD_SwitchToCertificate:visible',
  'a:has-text("Use a certificate or smart card"):visible',
  'button:has-text("Use a certificate or smart card"):visible',
  'a:has-text("Sign in with a certificate"):visible',
  'button:has-text("Sign in with a certificate"):visible',
];
const otpSelectors = [
  'input#idTxtBx_SAOTCC_OTC:visible',
  'input[name=otc]:visible',
  'input[placeholder*="code" i]:visible',
];
const signInErrorSelectors = [
  '#usernameError',
  '#passwordError',
  '#errorText',
  '#loginMessage',
  '#idDiv_SAOTCAS_Description',
  'div[role=alert]',
];

function requireValue(name: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Required environment value ${name} is missing.`);
  }
  return value;
}

function isLoginPage(page: Page): boolean {
  return page.url().toLowerCase().includes(loginHost);
}

async function readSignInError(page: Page): Promise<string> {
  for (const selector of signInErrorSelectors) {
    const element = page.locator(selector).first();
    if (await element.isVisible().catch(() => false)) {
      const text = ((await element.innerText().catch(() => '')) || (await element.textContent().catch(() => '')) || '').trim();
      if (text) {
        return text.replace(/\s+/g, ' ');
      }
    }
  }
  return '';
}

async function failWithSignInError(page: Page, account: Account): Promise<never> {
  const detail = await readSignInError(page);
  const suffix = detail ? `: ${detail}` : `; the page stayed at ${page.url()}`;
  throw new Error(`Entra ID could not sign in account slot '${account.Id}'${suffix}`);
}

async function waitForVisible(page: Page, selectors: string[], timeout = 30000, account?: Account): Promise<{ locator: ReturnType<Page['locator']>; selector: string } | null> {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    if (!isLoginPage(page)) {
      return null;
    }
    const error = await readSignInError(page);
    if (error) {
      const slot = account ? ` for account slot '${account.Id}'` : '';
      throw new Error(`Entra ID rejected the sign-in${slot}: ${error}`);
    }
    for (const selector of selectors) {
      const locator = page.locator(selector).first();
      if (await locator.isVisible().catch(() => false)) {
        return { locator, selector };
      }
    }
    await page.waitForTimeout(250);
  }
  throw new Error(`None of the expected Entra ID fields appeared: ${selectors.join(', ')}`);
}

async function waitForOtpOrCompletion(page: Page, timeout = 30000, account?: Account): Promise<{ locator: ReturnType<Page['locator']>; selector: string } | null> {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    if (!isLoginPage(page)) {
      return null;
    }
    const error = await readSignInError(page);
    if (error) {
      const slot = account ? ` for account slot '${account.Id}'` : '';
      throw new Error(`Entra ID rejected the sign-in${slot}: ${error}`);
    }
    for (const selector of otpSelectors) {
      const locator = page.locator(selector).first();
      if (await locator.isVisible().catch(() => false)) {
        return { locator, selector };
      }
    }
    // A configured TOTP seed can be unused when a tenant does not require MFA.
    // Stop waiting for an OTP field once the authenticated KMSI prompt appears.
    if (await isStaySignedInVisible(page)) {
      return null;
    }
    await page.waitForTimeout(250);
  }
  throw new Error(`None of the expected Entra ID fields appeared: ${otpSelectors.join(', ')}`);
}

async function submitVisible(page: Page): Promise<void> {
  await page.locator('input[type=submit]:visible, button[type=submit]:visible').first().click();
}

async function isStaySignedInVisible(page: Page): Promise<boolean> {
  const staySignedIn = page.locator('#kmsiTitle:visible, div:has-text("Stay signed in?"):visible').first();
  return await staySignedIn.isVisible().catch(() => false);
}

async function waitForCertificateStep(page: Page, selectors: string[], timeout = 30000, account?: Account): Promise<{ locator: ReturnType<Page['locator']>; selector: string } | null> {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    if (!isLoginPage(page)) {
      return null;
    }
    const error = await readSignInError(page);
    if (error) {
      const slot = account ? ` for account slot '${account.Id}'` : '';
      throw new Error(`Entra ID rejected the sign-in${slot}: ${error}`);
    }
    for (const selector of selectors) {
      const locator = page.locator(selector).first();
      if (await locator.isVisible().catch(() => false)) {
        return { locator, selector };
      }
    }
    if (await isStaySignedInVisible(page)) {
      return null;
    }
    await page.waitForTimeout(250);
  }
  throw new Error(`None of the expected Entra ID fields appeared: ${selectors.join(', ')}`);
}

async function completeSignIn(page: Page, account: Account): Promise<void> {
  const deadline = Date.now() + 90000;
  while (Date.now() < deadline) {
    if (!isLoginPage(page)) {
      return;
    }
    const error = await readSignInError(page);
    if (error) {
      throw new Error(`Entra ID could not sign in account slot '${account.Id}': ${error}`);
    }

    const staySignedIn = page.locator('input[type=submit][value="Yes"]:visible, button:has-text("Yes"):visible').first();
    if (await staySignedIn.isVisible().catch(() => false)) {
      await staySignedIn.click().catch(() => undefined);
    }
    await page.waitForTimeout(250);
  }
  await failWithSignInError(page, account);
}

async function signInWithPassword(page: Page, account: Account): Promise<void> {
  if (!isLoginPage(page)) {
    return;
  }
  const password = requireValue(account.PasswordEnvironmentVariable ?? '');
  const totpSecret = account.TotpEnvironmentVariable
    ? requireValue(account.TotpEnvironmentVariable)
    : '';

  const usernameStep = await waitForVisible(page, usernameSelectors, 30000, account);
  if (usernameStep) {
    await usernameStep.locator.fill(account.Username);
    await submitVisible(page);
  }

  const passwordStep = await waitForVisible(page, passwordSelectors, 30000, account);
  if (!passwordStep) {
    return;
  }
  await passwordStep.locator.fill(password);
  await submitVisible(page);

  if (!totpSecret) {
    return;
  }

  // An Authenticator push prompt offers "Sign in another way"; switch to the
  // software TOTP option before entering the generated code.
  const otherWay = page.locator('#signInAnotherWay:visible, a:has-text("Sign in another way"):visible').first();
  if (await otherWay.isVisible({ timeout: 5000 }).catch(() => false)) {
    await otherWay.click().catch(() => undefined);
    const otpOption = page.locator('div[data-value="PhoneAppOTP"]:visible').first();
    if (await otpOption.isVisible({ timeout: 5000 }).catch(() => false)) {
      await otpOption.click().catch(() => undefined);
    }
  }

  const otpStep = await waitForOtpOrCompletion(page, 30000, account);
  if (!otpStep) {
    return;
  }
  const totp = new OTPAuth.TOTP({
    issuer: 'Microsoft',
    label: account.Username,
    algorithm: 'SHA1',
    digits: 6,
    period: 30,
    secret: totpSecret,
  });
  await otpStep.locator.fill(totp.generate());
  await submitVisible(page);
}

async function signInWithCertificate(page: Page, account: Account): Promise<void> {
  if (!isLoginPage(page)) {
    return;
  }

  const firstStep = await waitForCertificateStep(page, [...certificateLinkSelectors, ...usernameSelectors], 60000, account);
  if (!firstStep) {
    return;
  }

  if (certificateLinkSelectors.includes(firstStep.selector)) {
    await firstStep.locator.click();
    return;
  }

  await firstStep.locator.fill(account.Username);
  await submitVisible(page);

  // A certificate link can live on the password page after the username is
  // accepted. Some tenants skip the link and navigate straight to certificate
  // authentication, completing at the KMSI prompt or the application.
  const certificateStep = await waitForCertificateStep(page, certificateLinkSelectors, 30000, account);
  if (certificateStep) {
    await certificateStep.locator.click();
  }
}

async function createContext(browser: Browser, account: Account, temporaryDirectory: string) {
  if ((account.Authentication ?? 'Password') !== 'Certificate') {
    return browser.newContext();
  }

  const certificate = requireValue(account.CertificateEnvironmentVariable ?? '').replace(/\s+/g, '');
  const pfxPath = path.join(temporaryDirectory, `${account.Id}.pfx`);
  fs.writeFileSync(pfxPath, Buffer.from(certificate, 'base64'));
  const passphrase = account.CertificatePasswordEnvironmentVariable
    ? requireValue(account.CertificatePasswordEnvironmentVariable)
    : undefined;

  return browser.newContext({
    clientCertificates: [
      { origin: loginOrigin, pfxPath, passphrase },
      { origin: certificateOrigin, pfxPath, passphrase },
    ],
  });
}

async function signIn(browser: Browser, account: Account): Promise<void> {
  const baseUrl = process.env.ALM_TEST_BASE_URL ?? '';
  if (!baseUrl) {
    throw new Error('ALM_TEST_BASE_URL is missing.');
  }

  const temporaryDirectory = fs.mkdtempSync(path.join(os.tmpdir(), 'alm-playwright-auth-'));
  let context: Awaited<ReturnType<typeof createContext>> | undefined;
  try {
    context = await createContext(browser, account, temporaryDirectory);
    const page = await context.newPage();
    await page.goto(baseUrl);

    if ((account.Authentication ?? 'Password') === 'Certificate') {
      await signInWithCertificate(page, account);
    }
    else {
      await signInWithPassword(page, account);
    }

    await completeSignIn(page, account);

    const storagePath = path.resolve(__dirname, '..', account.StorageState);
    fs.mkdirSync(path.dirname(storagePath), { recursive: true });
    await context.storageState({ path: storagePath });
  }
  finally {
    await context?.close().catch(() => undefined);
    fs.rmSync(temporaryDirectory, { recursive: true, force: true });
  }
}

setup.describe.configure({ mode: 'serial' });
setup.setTimeout(180000);

for (const account of accounts) {
  setup(`sign in account slot ${account.Id}`, async ({ browser }) => {
    expect(account.Username).toBeTruthy();
    await signIn(browser, account);
  });
}
'@
        'alm/accounts.ts'       = @'
import { test as base, expect, BrowserContext, Page } from '@playwright/test';
import * as fs from 'fs';
import * as path from 'path';

type Account = {
  Id: string;
  Username: string;
  Authentication?: 'Password' | 'Certificate';
  PasswordEnvironmentVariable?: string;
  TotpEnvironmentVariable?: string;
  CertificateEnvironmentVariable?: string;
  CertificatePasswordEnvironmentVariable?: string;
  StorageState: string;
};

const accounts: Account[] = JSON.parse(process.env.ALM_TEST_ACCOUNTS ?? '[]');

type AccountFixtures = {
  accounts: {
    ids: string[];
    defaultAccountId: string;
    context: (id: string) => Promise<BrowserContext>;
    page: (id: string) => Promise<Page>;
  };
};

export const test = base.extend<AccountFixtures>({
  accounts: async ({ browser }, use) => {
    const contexts: BrowserContext[] = [];
    const find = (id: string) => {
      const account = accounts.find((candidate) => candidate.Id.toLowerCase() === id.toLowerCase());
      if (!account) {
        throw new Error(`Unknown UI test account slot '${id}'. Known slots: ${accounts.map((candidate) => candidate.Id).join(', ')}`);
      }
      return account;
    };
    const openContext = async (id: string) => {
      const account = find(id);
      const storagePath = path.resolve(__dirname, '..', account.StorageState);
      const storageState = fs.existsSync(storagePath) ? storagePath : undefined;
      const context = await browser.newContext({ storageState });
      contexts.push(context);
      return context;
    };

    await use({
      ids: accounts.map((account) => account.Id),
      defaultAccountId: accounts[0]?.Id ?? '',
      context: openContext,
      page: async (id: string) => {
        const context = await openContext(id);
        return context.pages()[0] ?? context.newPage();
      },
    });

    for (const context of contexts) {
      await context.close().catch(() => undefined);
    }
  },
});

export { expect };
'@
        'tests/example.spec.ts' = @'
import { test, expect } from '../alm/accounts';

test('each configured account can open the application', async ({ accounts }) => {
  expect(accounts.ids.length).toBeGreaterThan(0);
  for (const id of accounts.ids) {
    const page = await accounts.page(id);
    await page.goto('/');
    await expect(page).not.toHaveURL(/login\.microsoftonline\.com/);
  }
});
'@
        'README.md'             = @'
# UI tests

These Playwright tests run against a deployed Dataverse application. ALM4Dataverse
starts them from the configured `playwright` settings, or run them locally:

```powershell
npm ci
npx playwright install chromium
$env:ALM_TEST_BASE_URL = 'https://contoso-dev.crm.dynamics.com'
$env:ALM_TEST_ACCOUNTS = '[{"Id":"maker","Username":"maker@contoso.com","Authentication":"Password","PasswordEnvironmentVariable":"ALM_TEST_MAKER_PASSWORD","TotpEnvironmentVariable":"ALM_TEST_MAKER_TOTP_SECRET","StorageState":".auth/maker.json"}]'
$env:ALM_TEST_MAKER_PASSWORD = '<password>'
$env:ALM_TEST_MAKER_TOTP_SECRET = '<base32 seed>'
npm run test:ui
```

For certificate authentication, set `Authentication` to `Certificate` and provide the
Base64 PFX instead of a password:

```powershell
$env:ALM_TEST_ACCOUNTS = '[{"Id":"maker","Username":"maker@contoso.com","Authentication":"Certificate","CertificateEnvironmentVariable":"ALM_TEST_MAKER_CERTIFICATE","CertificatePasswordEnvironmentVariable":"ALM_TEST_MAKER_CERTIFICATE_PASSWORD","StorageState":".auth/maker.json"}]'
$env:ALM_TEST_MAKER_CERTIFICATE = '<base64 PFX>'
$env:ALM_TEST_MAKER_CERTIFICATE_PASSWORD = '<PFX password>'
```

See `docs/usage/adding-ui-tests.md` in the ALM4Dataverse repository for account setup,
Microsoft Entra ID certificate-based authentication and troubleshooting.

Do not commit `.auth`, `node_modules`, reports or secrets.
'@
    }

    $created = [System.Collections.Generic.List[string]]::new()
    $skipped = [System.Collections.Generic.List[string]]::new()
    foreach ($relativePath in $files.Keys) {
        $fullPath = Join-Path $testRoot $relativePath
        if (Test-Path -LiteralPath $fullPath) {
            $skipped.Add($relativePath)
            continue
        }
        $parent = Split-Path -Parent $fullPath
        if (-not [string]::IsNullOrWhiteSpace($parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        Set-Content -LiteralPath $fullPath -Value $files[$relativePath] -Encoding utf8 -NoNewline
        $created.Add($relativePath)
    }
    $null = Add-SetupScaffoldDependencyUpdateConfig -RepositoryRoot $RepositoryRoot

    return [pscustomobject]@{
        TestRoot  = $testRoot
        Created   = @($created)
        Skipped   = @($skipped)
    }
}

function Show-SetupPlaywrightAccountMatrix {
    <#
    .SYNOPSIS
        Renders per-environment account value status as a table.
    .DESCRIPTION
        Passwords, TOTP seeds, certificates and PFX passwords never appear; the
        table shows configured, missing, or existing-but-not-reentered state.
        Usernames are shown because they are provider variables, not secrets.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Targets = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$Accounts = @(),
        [Parameter()][ValidateSet('Password', 'Certificate')][string]$Authentication = 'Password',
        [Parameter()][string]$Heading = 'UI test accounts'
    )

    $isCertificate = $Authentication -eq 'Certificate'
    $credentialKind = if ($isCertificate) { 'certificate' } else { 'password' }
    $secondaryKind = if ($isCertificate) { 'certificatePassword' } else { 'totpSecret' }
    $credentialLabel = if ($isCertificate) { 'Certificate' } else { 'Password' }
    $secondaryLabel = if ($isCertificate) { 'PFX password' } else { 'TOTP' }
    $columns = @('Environment', 'Account slot', 'Username', $credentialLabel, $secondaryLabel)
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($target in @($Targets)) {
        foreach ($account in @($Accounts)) {
            $usernameState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $target.Configuration -RuntimeName (Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind username)
            $credentialState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $target.Configuration -RuntimeName (Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind $credentialKind)
            $secondaryState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $target.Configuration -RuntimeName (Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind $secondaryKind)
            $username = [string](Get-OptionalObjectPropertyValue -InputObject $usernameState -PropertyName 'Value')
            $credentialValue = [string](Get-OptionalObjectPropertyValue -InputObject $credentialState -PropertyName 'Value')
            $secondaryValue = [string](Get-OptionalObjectPropertyValue -InputObject $secondaryState -PropertyName 'Value')
            $credentialStateText = if ($null -eq $credentialState -or -not [bool](Get-OptionalObjectPropertyValue -InputObject $credentialState -PropertyName 'IsConfigured')) {
                'Missing'
            }
            elseif ([string]::IsNullOrWhiteSpace($credentialValue)) { 'Existing (not re-entered)' } else { 'Configured' }
            $secondaryStateText = if ($null -eq $secondaryState -or -not [bool](Get-OptionalObjectPropertyValue -InputObject $secondaryState -PropertyName 'IsConfigured')) {
                'Not configured'
            }
            elseif ([string]::IsNullOrWhiteSpace($secondaryValue)) { 'Existing (not re-entered)' } else { 'Configured' }
            $rows.Add(@(
                    [string]$target.Name
                    [string]$account
                    $(if ([string]::IsNullOrWhiteSpace($username)) { 'Missing' } else { $username })
                    $credentialStateText
                    $secondaryStateText
                ))
        }
    }

    if ($null -ne (Get-SetupWebHost)) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = $Heading
                columns = $columns
                rows    = @($rows)
            })
        return
    }

    Initialize-SpectreConsole
    $table = New-SpectreTable -Columns $columns
    foreach ($row in $rows) { Add-SpectreTableRow -Table $table -Cells $row }
    [Spectre.Console.AnsiConsole]::Write($table)
}

function Select-SetupPlaywrightAccountValuesTargetEnvironment {
    <#
    .SYNOPSIS
        Selects an environment whose UI test account values should be filled.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Targets = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$Accounts = @(),
        [Parameter()][ValidateSet('Password', 'Certificate')][string]$Authentication = 'Password',
        [Parameter()][string]$HelpRef
    )

    if (@($Targets).Count -eq 0) {
        Write-Warning 'No DEV or deployment environments are configured yet, so there are no UI test account values to fill.'
        return $null
    }

    Show-SetupPlaywrightAccountMatrix -Targets $Targets -Accounts $Accounts -Authentication $Authentication -Heading 'UI test accounts to fill'
    $items = @($Targets | ForEach-Object { [string]$_.Name }) + 'Back'
    $selection = Select-FromMenu `
        -Title 'Fill UI test account values' `
        -Items $items `
        -ActionItems @('Back') `
        -ActionSectionTitle '---' `
        -PromptGuidanceLines @(
            'Select a provider environment, then fill each account slot for that environment.',
            'Usernames are variables; passwords and TOTP seeds are provider secrets.'
        ) `
        -PromptGuidanceDocRelativePath 'docs/setup/playwright-tests.md' `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection -or $selection -eq $items.Count - 1) {
        return $null
    }
    return $Targets[$selection]
}

function Select-SetupPlaywrightTestTargetEnvironment {
    <#
    .SYNOPSIS
        Selects an environment whose test-account sign-in should be tested.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Targets = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$Accounts = @(),
        [Parameter()][ValidateSet('Password', 'Certificate')][string]$Authentication = 'Password',
        [Parameter()][string]$HelpRef
    )

    if (@($Targets).Count -eq 0) {
        Write-Warning 'No DEV or deployment environments are configured yet, so there is no account sign-in to test.'
        return $null
    }

    Show-SetupPlaywrightAccountMatrix -Targets $Targets -Accounts $Accounts -Authentication $Authentication -Heading 'Accounts available for sign-in testing'
    $items = @($Targets | ForEach-Object { [string]$_.Name }) + 'Back'
    $selection = Select-FromMenu `
        -Title 'Test UI test account sign-in' `
        -Items $items `
        -ActionItems @('Back') `
        -ActionSectionTitle '---' `
        -PromptGuidanceLines @(
            'Choose the environment whose account values should be tested.',
            'The test uses the local Playwright project and warns instead of blocking setup when it cannot run or fails.'
        ) `
        -PromptGuidanceDocRelativePath 'docs/setup/playwright-tests.md' `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection -or $selection -eq $items.Count - 1) {
        return $null
    }
    return $Targets[$selection]
}

function Select-SetupPlaywrightTestAccountSlot {
    <#
    .SYNOPSIS
        Selects one account slot or all slots for a sign-in test.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyCollection()][string[]]$Accounts = @(),
        [Parameter()][string]$HelpRef
    )

    if (@($Accounts).Count -eq 0) {
        Write-Warning 'No account slots are configured, so there is no account sign-in to test.'
        return $null
    }

    $items = @($Accounts | ForEach-Object { "Test account slot: $_" }) + 'Test all configured slots' + 'Back'
    $selection = Select-FromMenu `
        -Title 'Select account slot to test' `
        -Items $items `
        -ActionItems @('Back') `
        -ActionSectionTitle '---' `
        -PromptGuidanceLines @(
            'Choose one slot for a focused test or test all configured slots one after another.',
            'A failed or unavailable test only warns; it never blocks setup or apply.'
        ) `
        -PromptGuidanceDocRelativePath 'docs/setup/playwright-tests.md' `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection -or $selection -eq $items.Count - 1) {
        return $null
    }
    if ($selection -eq $Accounts.Count) {
        return 'all'
    }
    return [string]$Accounts[$selection]
}

function Invoke-SetupPlaywrightAccountSignInTest {
    <#
    .SYNOPSIS
        Tries a real Playwright sign-in for one or all configured account slots.
    .DESCRIPTION
        Uses the scaffolded project's auth project and the values already entered
        for this setup run. Missing Node.js, dependencies, browser, project files,
        or secret values are reported as warnings. A non-zero test result prints a
        short diagnostic tail and warns; it never throws, so setup can continue.
        Temporary storage state and reports are written under the user's temp
        folder and removed afterward.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseUsingScopeModifierInNewRunspaces', '', Justification = 'The background job receives both values through -ArgumentList and its own param block.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$EnvironmentConfiguration,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][string]$Account = 'all'
    )

    $result = [pscustomobject]@{
        Tested  = 0
        Passed  = 0
        Failed  = 0
        Skipped = 0
    }

    if (-not [bool]$Configuration.enabled) {
        Write-Warning 'UI tests are disabled, so the account sign-in test was skipped.'
        $result.Skipped++
        return $result
    }
    if (@($Configuration.accounts).Count -eq 0) {
        Write-Warning 'No account slots are configured, so the account sign-in test was skipped.'
        $result.Skipped++
        return $result
    }

    $environmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'Url')
    if ([string]::IsNullOrWhiteSpace($environmentUrl)) {
        Write-Warning "Account sign-in test skipped because '$($EnvironmentConfiguration.ShortName)' has no Dataverse URL."
        $result.Skipped++
        return $result
    }

    $projectRoot = Join-Path $RepositoryRoot ([string]$Configuration.path)
    if (-not (Test-Path -LiteralPath (Join-Path $projectRoot 'package.json') -PathType Leaf)) {
        Write-Warning "Account sign-in test skipped because '$projectRoot' has no package.json. Scaffold the Playwright project first."
        $result.Skipped++
        return $result
    }
    $isWindowsHost = [System.IO.Path]::DirectorySeparatorChar -eq '\'
    $playwrightCommand = if ($isWindowsHost) {
        Join-Path $projectRoot 'node_modules/.bin/playwright.cmd'
    }
    else {
        Join-Path $projectRoot 'node_modules/.bin/playwright'
    }
    if (-not (Test-Path -LiteralPath $playwrightCommand -PathType Leaf)) {
        Write-Warning "Account sign-in test skipped because Playwright is not installed under '$projectRoot'. Run npm ci in that folder first."
        $result.Skipped++
        return $result
    }
    if (-not (Test-Path -LiteralPath (Join-Path $projectRoot 'alm/auth.setup.ts') -PathType Leaf)) {
        Write-Warning "Account sign-in test skipped because '$projectRoot/alm/auth.setup.ts' does not exist. Scaffold the Playwright project or add an auth project with the name 'auth'."
        $result.Skipped++
        return $result
    }

    $accounts = if ($Account -eq 'all') { @($Configuration.accounts) } else { @($Account) }
    $temporaryRoot = Join-Path ([System.IO.Path]::GetTempPath()) "alm-playwright-signin-$([guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory -Path $temporaryRoot -Force | Out-Null
    $environmentNames = @(
        'ALM_TEST_BASE_URL'
        'ALM_TEST_ACCOUNTS'
        'ALM_TEST_PASSWORD'
        'ALM_TEST_TOTP_SECRET'
        'ALM_TEST_CERTIFICATE'
        'ALM_TEST_CERTIFICATE_PASSWORD'
        'ALM_TEST_REPORT_DIR'
        'ALM_TEST_JUNIT_FILE'
        'PLAYWRIGHT_HTML_OUTPUT_DIR'
        'PLAYWRIGHT_JUNIT_OUTPUT_FILE'
    )
    $previousEnvironment = @{}
    foreach ($name in $environmentNames) {
        $previousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
    }

    $authentication = Get-SetupPlaywrightAuthentication -Configuration $Configuration
    try {
        foreach ($slot in $accounts) {
            $usernameState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName (Get-SetupPlaywrightAccountRuntimeName -Account $slot -Kind username)
            $username = [string](Get-OptionalObjectPropertyValue -InputObject $usernameState -PropertyName 'Value')

            if ($authentication -eq 'Certificate') {
                $certificateState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName (Get-SetupPlaywrightAccountRuntimeName -Account $slot -Kind certificate)
                $certificatePasswordState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName (Get-SetupPlaywrightAccountRuntimeName -Account $slot -Kind certificatePassword)
                $certificate = [string](Get-OptionalObjectPropertyValue -InputObject $certificateState -PropertyName 'Value')
                $certificatePassword = [string](Get-OptionalObjectPropertyValue -InputObject $certificatePasswordState -PropertyName 'Value')
                $certificateConfigured = $null -ne $certificateState -and [bool](Get-OptionalObjectPropertyValue -InputObject $certificateState -PropertyName 'IsConfigured')
                $certificatePasswordConfigured = $null -ne $certificatePasswordState -and [bool](Get-OptionalObjectPropertyValue -InputObject $certificatePasswordState -PropertyName 'IsConfigured')

                if ([string]::IsNullOrWhiteSpace($username) -or -not $certificateConfigured) {
                    Write-Warning "Account sign-in test for slot '$slot' in '$($EnvironmentConfiguration.ShortName)' was skipped because setup does not have both the username and certificate values in this run. Re-enter those values to test them."
                    $result.Skipped++
                    continue
                }
                if ($certificatePasswordConfigured -and [string]::IsNullOrWhiteSpace($certificatePassword)) {
                    Write-Warning "Account sign-in test for slot '$slot' in '$($EnvironmentConfiguration.ShortName)' will run without a PFX password because the existing secret value is not available in this run. If the certificate needs a password, the test will fail."
                }

                $manifest = @(
                    [pscustomobject]@{
                        Id                                     = $slot
                        Username                               = $username
                        Authentication                         = 'Certificate'
                        CertificateEnvironmentVariable         = 'ALM_TEST_CERTIFICATE'
                        CertificatePasswordEnvironmentVariable = if ($certificatePasswordConfigured -and -not [string]::IsNullOrWhiteSpace($certificatePassword)) { 'ALM_TEST_CERTIFICATE_PASSWORD' } else { '' }
                        StorageState                           = Join-Path $temporaryRoot "state-$slot.json"
                    }
                )
                $env:ALM_TEST_CERTIFICATE = $certificate
                $env:ALM_TEST_CERTIFICATE_PASSWORD = $certificatePassword
            }
            else {
                $passwordState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName (Get-SetupPlaywrightAccountRuntimeName -Account $slot -Kind password)
                $totpState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName (Get-SetupPlaywrightAccountRuntimeName -Account $slot -Kind totpSecret)
                $password = [string](Get-OptionalObjectPropertyValue -InputObject $passwordState -PropertyName 'Value')
                $totp = [string](Get-OptionalObjectPropertyValue -InputObject $totpState -PropertyName 'Value')
                $passwordConfigured = $null -ne $passwordState -and [bool](Get-OptionalObjectPropertyValue -InputObject $passwordState -PropertyName 'IsConfigured')
                $totpConfigured = $null -ne $totpState -and [bool](Get-OptionalObjectPropertyValue -InputObject $totpState -PropertyName 'IsConfigured')

                if ([string]::IsNullOrWhiteSpace($username) -or -not $passwordConfigured) {
                    Write-Warning "Account sign-in test for slot '$slot' in '$($EnvironmentConfiguration.ShortName)' was skipped because setup does not have both the username and password values in this run. Re-enter those values to test them."
                    $result.Skipped++
                    continue
                }
                if ($totpConfigured -and [string]::IsNullOrWhiteSpace($totp)) {
                    Write-Warning "Account sign-in test for slot '$slot' in '$($EnvironmentConfiguration.ShortName)' will run without a TOTP seed because the existing secret value is not available in this run. If the tenant prompts for a code, the test will fail."
                }

                $manifest = @(
                    [pscustomobject]@{
                        Id                          = $slot
                        Username                    = $username
                        Authentication              = 'Password'
                        PasswordEnvironmentVariable = 'ALM_TEST_PASSWORD'
                        TotpEnvironmentVariable     = if ($totpConfigured -and -not [string]::IsNullOrWhiteSpace($totp)) { 'ALM_TEST_TOTP_SECRET' } else { '' }
                        StorageState                = Join-Path $temporaryRoot "state-$slot.json"
                    }
                )
                $env:ALM_TEST_PASSWORD = $password
                $env:ALM_TEST_TOTP_SECRET = $totp
            }

            $storageState = Join-Path $temporaryRoot "state-$slot.json"
            $env:ALM_TEST_BASE_URL = $environmentUrl
            $env:ALM_TEST_ACCOUNTS = ConvertTo-Json -InputObject @($manifest) -Depth 5 -Compress
            $env:ALM_TEST_REPORT_DIR = Join-Path $temporaryRoot "report-$slot"
            $env:ALM_TEST_JUNIT_FILE = Join-Path $temporaryRoot "results-$slot.xml"
            $env:PLAYWRIGHT_HTML_OUTPUT_DIR = $env:ALM_TEST_REPORT_DIR
            $env:PLAYWRIGHT_JUNIT_OUTPUT_FILE = $env:ALM_TEST_JUNIT_FILE

            Write-Host "Testing account slot '$slot' sign-in for '$($EnvironmentConfiguration.ShortName)'..." -ForegroundColor DarkGray
            $job = $null
            try {
                $job = Start-Job -ScriptBlock {
                    param($ProjectRoot, $PlaywrightCommand)
                    Set-Location -LiteralPath $ProjectRoot
                    & $PlaywrightCommand test --project=auth 2>&1
                    Write-Output "ALM_EXIT_CODE=$LASTEXITCODE"
                } -ArgumentList $projectRoot, $playwrightCommand
                $finished = Wait-Job -Job $job -Timeout 180
                if ($null -eq $finished) {
                    Stop-Job -Job $job -ErrorAction SilentlyContinue
                    Write-Warning "Account sign-in test for slot '$slot' timed out after 180 seconds. Setup will continue."
                    $result.Failed++
                    continue
                }

                $jobOutput = @(Receive-Job -Job $job -ErrorAction SilentlyContinue)
                $exitLine = @($jobOutput | Where-Object { [string]$_ -match '^ALM_EXIT_CODE=' } | Select-Object -Last 1)
                $exitCode = if ($exitLine.Count -gt 0) { [int](([string]$exitLine[0]) -replace '^ALM_EXIT_CODE=', '') } else { 1 }
                if ($exitCode -eq 0) {
                    Write-Host "Account slot '$slot' signed in successfully for '$($EnvironmentConfiguration.ShortName)'." -ForegroundColor Green
                    $result.Passed++
                }
                else {
                    $tail = @($jobOutput | Where-Object { [string]$_ -notmatch '^ALM_EXIT_CODE=' } | Select-Object -Last 15)
                    foreach ($line in $tail) { Write-Host ([string]$line) -ForegroundColor DarkGray }
                    Write-Warning "Account sign-in test for slot '$slot' in '$($EnvironmentConfiguration.ShortName)' failed with exit code $exitCode. Check the account values, authentication method, Conditional Access policy and local Playwright browser installation. Setup will continue."
                    $result.Failed++
                }
            }
            catch {
                Write-Warning "Account sign-in test for slot '$slot' could not run: $($_.Exception.Message) Setup will continue."
                $result.Failed++
            }
            finally {
                if ($null -ne $job) {
                    Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
                }
                Remove-Item -LiteralPath $storageState -Force -ErrorAction SilentlyContinue
                $result.Tested++
            }
        }
    }
    finally {
        foreach ($name in $environmentNames) {
            [Environment]::SetEnvironmentVariable($name, $previousEnvironment[$name])
        }
        Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    return $result
}

function Invoke-SetupPlaywrightTestEditor {
    <#
    .SYNOPSIS
        Edits Playwright UI test settings and per-environment account values.
    .DESCRIPTION
        Returns the updated configuration and Changed flag. Account values are kept
        on each environment configuration under DataverseRuntimeValues and are
        written to provider storage during Apply.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][object[]]$BranchStates = @(),
        [Parameter()][string]$HelpRef
    )

    $changed = $false
    $helpDoc = 'docs/setup/playwright-tests.md'
    while ($true) {
        $stages = @($Configuration.runOn)
        $environmentText = if ([string]$Configuration.environmentMode -eq 'All') {
            if (@($Configuration.excludedEnvironments).Count -eq 0) { 'All environments' } else { "All except $(@($Configuration.excludedEnvironments) -join ', ')" }
        }
        elseif (@($Configuration.environments).Count -eq 0) { 'None' }
        else { @($Configuration.environments) -join ', ' }

        $menuItems = [System.Collections.Generic.List[string]]::new()
        $menuActions = [System.Collections.Generic.List[object]]::new()
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $settingRows = [System.Collections.Generic.List[object]]::new()
        $settings = @(
            [pscustomobject]@{ Name = 'Enabled'; Label = 'Enabled'; Value = $(if ([bool]$Configuration.enabled) { 'Yes' } else { 'No' }) }
            [pscustomobject]@{ Name = 'Authentication'; Label = 'Authentication'; Value = $(if ((Get-SetupPlaywrightAuthentication -Configuration $Configuration) -eq 'Certificate') { 'Certificate' } else { 'Password + TOTP' }) }
            [pscustomobject]@{ Name = 'Path'; Label = 'Test folder'; Value = [string]$Configuration.path }
            [pscustomobject]@{ Name = 'PreExport'; Label = 'Run before EXPORT'; Value = $(if ($stages -contains 'preExport') { 'Yes' } else { 'No' }) }
            [pscustomobject]@{ Name = 'PreDeploy'; Label = 'Run before DEPLOY'; Value = $(if ($stages -contains 'preDeploy') { 'Yes' } else { 'No' }) }
            [pscustomobject]@{ Name = 'PostDeploy'; Label = 'Run after DEPLOY'; Value = $(if ($stages -contains 'postDeploy') { 'Yes' } else { 'No' }) }
            [pscustomobject]@{ Name = 'FailOperation'; Label = 'Failure policy'; Value = $(if ([bool]$Configuration.failOperation) { 'Block operation' } else { 'Report only' }) }
            [pscustomobject]@{ Name = 'DevWorkflow'; Label = 'DEV test workflow'; Value = $(if ([bool]$Configuration.devWorkflow) { 'Generate' } else { 'Do not generate' }) }
            [pscustomobject]@{ Name = 'Environments'; Label = 'Environment selection'; Value = $environmentText }
        )
        $settingStartIndex = $menuItems.Count
        foreach ($setting in $settings) {
            $menuItems.Add("$($setting.Label): $($setting.Value)")
            $menuActions.Add([pscustomobject]@{ Kind = 'Setting'; Name = $setting.Name })
            $settingRows.Add(@($setting.Label, $setting.Value))
        }
        $menuSections.Add([pscustomobject]@{
                Title      = 'UI test configuration'
                StartIndex = $settingStartIndex
                ItemCount  = $settingRows.Count
                Columns    = @('Setting', 'Value')
                Rows       = @($settingRows | ForEach-Object { [pscustomobject]@{ Cells = $_ } })
            })

        $accountStartIndex = $menuItems.Count
        $accountRows = [System.Collections.Generic.List[object]]::new()
        $authentication = Get-SetupPlaywrightAuthentication -Configuration $Configuration
        $credentialKind = if ($authentication -eq 'Certificate') { 'certificate' } else { 'password' }
        $secondaryKind = if ($authentication -eq 'Certificate') { 'certificatePassword' } else { 'totpSecret' }
        $credentialColumn = if ($authentication -eq 'Certificate') { 'Certificate variable' } else { 'Password variable' }
        $secondaryColumn = if ($authentication -eq 'Certificate') { 'PFX password variable' } else { 'TOTP variable' }
        foreach ($slot in @($Configuration.accounts)) {
            $menuItems.Add("Account slot: $slot")
            $menuActions.Add([pscustomobject]@{ Kind = 'AccountSlot'; Slot = $slot })
            $accountRows.Add([pscustomobject]@{
                    Cells = @(
                        [string]$slot
                        (Get-SetupPlaywrightAccountRuntimeName -Account $slot -Kind username)
                        (Get-SetupPlaywrightAccountRuntimeName -Account $slot -Kind $credentialKind)
                        (Get-SetupPlaywrightAccountRuntimeName -Account $slot -Kind $secondaryKind)
                    )
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($accountRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Account slots'
                    StartIndex = $accountStartIndex
                    ItemCount  = $accountRows.Count
                    Columns    = @('Slot', 'Username variable', $credentialColumn, $secondaryColumn)
                    Rows       = $accountRows.ToArray()
                })
        }

        $moreOptionsStartIndex = $menuItems.Count
        $menuItems.Add('Add account slot')
        $menuActions.Add([pscustomobject]@{ Kind = 'AddAccount' })
        $menuItems.Add('Fill account values per environment')
        $menuActions.Add([pscustomobject]@{ Kind = 'FillValues' })
        $menuItems.Add('Test account sign-in')
        $menuActions.Add([pscustomobject]@{ Kind = 'TestSignIn' })
        $menuItems.Add('Scaffold Playwright project')
        $menuActions.Add([pscustomobject]@{ Kind = 'Scaffold' })
        $menuItems.Add('Done')
        $menuActions.Add([pscustomobject]@{ Kind = 'Done' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount  = $menuItems.Count - $moreOptionsStartIndex
                IsAction   = $true
            })

        $selection = Select-FromMenu `
            -Title 'Playwright UI tests' `
            -Items $menuItems.ToArray() `
            -MenuSections $menuSections.ToArray() `
            -PromptGuidanceLines @(
                'UI tests run against the deployed application with the account slots configured here.',
                'Choose a configuration row to change it, or use the account table actions to remove or fill slots.',
                'Usernames are provider variables; passwords, TOTP seeds, certificates and PFX passwords are provider secrets and never enter alm-config.psd1.'
            ) `
            -PromptGuidanceDocRelativePath $helpDoc `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) {
            return [pscustomobject]@{ Configuration = $Configuration; Changed = $changed }
        }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $rowTarget = $menuActions[$rowAction.Index]
            if ($rowAction.Action -eq 'Remove' -and $rowTarget.Kind -eq 'AccountSlot') {
                if (Read-YesNo -Prompt "Remove account slot '$($rowTarget.Slot)'?" -DefaultNo -PromptGuidanceLines @('Provider values for this slot remain until you remove them separately.') -PromptGuidanceDocRelativePath $helpDoc -PromptGuidanceRef $HelpRef) {
                    $Configuration.accounts = @($Configuration.accounts | Where-Object { $_ -ne $rowTarget.Slot })
                    $changed = $true
                }
            }
            continue
        }

        $action = $menuActions[$selection]
        switch ($action.Kind) {
            'Setting' {
                switch ($action.Name) {
                    'Enabled' {
                        $Configuration.enabled = -not [bool]$Configuration.enabled
                        if ([bool]$Configuration.enabled -and @($Configuration.runOn).Count -eq 0) {
                            $Configuration.runOn = @('preExport', 'preDeploy')
                        }
                        $changed = $true
                    }
                    'Authentication' {
                        $Configuration.accountAuthentication = if ((Get-SetupPlaywrightAuthentication -Configuration $Configuration) -eq 'Certificate') { 'Password' } else { 'Certificate' }
                        Write-Host 'Account authentication changed. Fill the matching account values for each environment; unused credentials for the other method are removed on apply.' -ForegroundColor DarkGray
                        $changed = $true
                    }
                    'Path' {
                        $path = Read-TextWithDefault -Prompt 'Playwright test folder (repository-relative)' -DefaultValue ([string]$Configuration.path) -PromptGuidanceLines @('The folder must contain package.json and the Playwright project.') -PromptGuidanceDocRelativePath $helpDoc -PromptGuidanceRef $HelpRef
                        if ($null -eq $path) { Request-SetupWizardBack; return [pscustomobject]@{ Configuration = $Configuration; Changed = $changed } }
                        if (-not [string]::IsNullOrWhiteSpace($path)) {
                            $Configuration.path = $path.Trim().Replace('\', '/').TrimEnd('/')
                            $changed = $true
                        }
                    }
                    'PreExport' {
                        $stages = @($Configuration.runOn)
                        if ($stages -contains 'preExport') { $stages = @($stages | Where-Object { $_ -ne 'preExport' }) } else { $stages += 'preExport' }
                        $Configuration.runOn = @($stages)
                        $changed = $true
                    }
                    'PreDeploy' {
                        $stages = @($Configuration.runOn)
                        if ($stages -contains 'preDeploy') { $stages = @($stages | Where-Object { $_ -ne 'preDeploy' }) } else { $stages += 'preDeploy' }
                        $Configuration.runOn = @($stages)
                        $changed = $true
                    }
                    'PostDeploy' {
                        $stages = @($Configuration.runOn)
                        if ($stages -contains 'postDeploy') { $stages = @($stages | Where-Object { $_ -ne 'postDeploy' }) } else { $stages += 'postDeploy' }
                        $Configuration.runOn = @($stages)
                        $changed = $true
                    }
                    'FailOperation' {
                        $Configuration.failOperation = -not [bool]$Configuration.failOperation
                        $changed = $true
                    }
                    'DevWorkflow' {
                        $Configuration.devWorkflow = -not [bool]$Configuration.devWorkflow
                        $changed = $true
                    }
                    'Environments' {
                        $modeItems = @('Opt-in selected environments', 'All environments except excluded')
                        $modeSelection = Select-FromMenu -Title 'UI test environment selection' -Items $modeItems -PromptGuidanceLines @('Opt-in is the default. Only selected environments run UI tests.') -PromptGuidanceDocRelativePath $helpDoc -PromptGuidanceRef $HelpRef
                        if ($null -ne $modeSelection) {
                            $Configuration.environmentMode = if ($modeSelection -eq 1) { 'All' } else { 'OptIn' }
                            $targetNames = @(Get-SetupPlaywrightTargetEnvironments -BranchStates $BranchStates | ForEach-Object { $_.Name })
                            $defaultList = if ($Configuration.environmentMode -eq 'All') { @($Configuration.excludedEnvironments) } else { @($Configuration.environments) }
                            $prompt = if ($Configuration.environmentMode -eq 'All') { 'Excluded environment names (comma-separated)' } else { 'Environment names to include (comma-separated)' }
                            $value = Read-TextWithDefault -Prompt $prompt -DefaultValue ($defaultList -join ', ') -AllowEmpty -PromptGuidanceLines @("Configured targets: $($targetNames -join ', ')") -PromptGuidanceDocRelativePath $helpDoc -PromptGuidanceRef $HelpRef
                            if ($null -eq $value) { Request-SetupWizardBack; return [pscustomobject]@{ Configuration = $Configuration; Changed = $changed } }
                            $names = @($value.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
                            if ($Configuration.environmentMode -eq 'All') { $Configuration.excludedEnvironments = $names } else { $Configuration.environments = $names }
                            $changed = $true
                        }
                    }
                }
            }
            'AccountSlot' {
                $targets = @(Get-SetupPlaywrightTargetEnvironments -BranchStates $BranchStates)
                $target = Select-SetupPlaywrightAccountValuesTargetEnvironment -Targets $targets -Accounts @($action.Slot) -Authentication (Get-SetupPlaywrightAuthentication -Configuration $Configuration) -HelpRef $HelpRef
                if ($null -ne $target) {
                    Invoke-SetupPlaywrightAccountValuesEditor -EnvironmentConfiguration $target.Configuration -Accounts @($action.Slot) -Authentication (Get-SetupPlaywrightAuthentication -Configuration $Configuration) -HelpDocRelativePath $helpDoc -HelpRef $HelpRef
                    $changed = $true
                }
            }
            'AddAccount' {
                $slot = Read-TextWithDefault -Prompt 'New account slot name (lower-case)' -AllowEmpty -PromptGuidanceLines @('Use a lower-case letter followed by up to 31 lower-case letters, digits or underscores.') -PromptGuidanceDocRelativePath $helpDoc -PromptGuidanceRef $HelpRef
                if ($null -eq $slot) { Request-SetupWizardBack; return [pscustomobject]@{ Configuration = $Configuration; Changed = $changed } }
                $slot = $slot.Trim().ToLowerInvariant()
                if (-not [string]::IsNullOrWhiteSpace($slot)) {
                    if ($slot -notmatch '^[a-z][a-z0-9_]{0,31}$') {
                        Write-Warning "Account slot '$slot' is invalid. Use a lower-case letter followed by up to 31 lower-case letters, digits or underscores."
                    }
                    elseif (@($Configuration.accounts) -contains $slot) {
                        Write-Warning "Account slot '$slot' already exists."
                    }
                    else {
                        $Configuration.accounts = @(@($Configuration.accounts) + $slot | Select-Object -Unique)
                        $changed = $true
                    }
                }
            }
            'FillValues' {
                $targets = @(Get-SetupPlaywrightTargetEnvironments -BranchStates $BranchStates)
                $target = Select-SetupPlaywrightAccountValuesTargetEnvironment -Targets $targets -Accounts @($Configuration.accounts) -Authentication (Get-SetupPlaywrightAuthentication -Configuration $Configuration) -HelpRef $HelpRef
                if ($null -ne $target) {
                    Invoke-SetupPlaywrightAccountValuesEditor -EnvironmentConfiguration $target.Configuration -Accounts @($Configuration.accounts) -Authentication (Get-SetupPlaywrightAuthentication -Configuration $Configuration) -HelpDocRelativePath $helpDoc -HelpRef $HelpRef
                    $changed = $true
                }
            }
            'TestSignIn' {
                $targets = @(Get-SetupPlaywrightTargetEnvironments -BranchStates $BranchStates)
                $target = Select-SetupPlaywrightTestTargetEnvironment -Targets $targets -Accounts @($Configuration.accounts) -Authentication (Get-SetupPlaywrightAuthentication -Configuration $Configuration) -HelpRef $HelpRef
                if ($null -ne $target) {
                    $slot = Select-SetupPlaywrightTestAccountSlot -Accounts @($Configuration.accounts) -HelpRef $HelpRef
                    if ($null -ne $slot) {
                        $null = Invoke-SetupPlaywrightAccountSignInTest -EnvironmentConfiguration $target.Configuration -Configuration $Configuration -RepositoryRoot $RepositoryRoot -Account $slot
                    }
                }
            }
            'Scaffold' {
                $result = New-SetupPlaywrightScaffold -RepositoryRoot $RepositoryRoot -Configuration $Configuration
                if ($result.Created.Count -gt 0) {
                    Write-Host "Created $($result.Created.Count) starter file(s) under '$($result.TestRoot)'." -ForegroundColor Green
                }
                if ($result.Skipped.Count -gt 0) {
                    Write-Host "Kept existing file(s): $($result.Skipped -join ', ')." -ForegroundColor Yellow
                }
                $changed = $true
            }
            'Done' {
                return [pscustomobject]@{ Configuration = $Configuration; Changed = $changed }
            }
        }
    }
}
