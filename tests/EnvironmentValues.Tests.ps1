BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/configuration-diagnostics.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/environment-values.ps1')
    . (Join-Path $script:repoRoot 'setup/common/cloud-configuration.ps1')
    . (Join-Path $script:repoRoot 'setup/common/environment-value-sources.ps1')
    . (Join-Path $script:repoRoot 'setup/common/config-data-configuration.ps1')
    . (Join-Path $script:repoRoot 'setup/common/alm-config-reading-and-settings.ps1')

    function Restore-TestEnvironmentVariable {
        param(
            [Parameter(Mandatory)][string]$Name,
            [Parameter()][AllowNull()][object]$Value
        )
        # SetEnvironmentVariable leaves an empty process variable when passed null
        # on Windows, so explicitly remove variables that were originally absent.
        if ($null -eq $Value) {
            Remove-Item -LiteralPath "Env:$Name" -ErrorAction SilentlyContinue
        }
        else {
            [Environment]::SetEnvironmentVariable($Name, [string]$Value)
        }
    }

    function Get-TestObjectPropertyValue {
        param($InputObject, [string]$PropertyName)
        if ($null -eq $InputObject) { return $null }
        if ($InputObject -is [System.Collections.IDictionary]) {
            if ($InputObject.Contains($PropertyName)) { return $InputObject[$PropertyName] }
            return $null
        }
        $property = $InputObject.PSObject.Properties[$PropertyName]
        if ($property) { return $property.Value }
        return $null
    }
    function Get-OptionalObjectPropertyValue {
        param($InputObject, [string]$PropertyName)
        Get-TestObjectPropertyValue -InputObject $InputObject -PropertyName $PropertyName
    }
    function Get-BranchSetupDevEnvironment {
        param($BranchState)
        Get-TestObjectPropertyValue -InputObject $BranchState -PropertyName 'DevEnvironmentConfiguration'
    }
    function Get-SetupBranchStateEnvironmentConfiguration {
        param($BranchStates)
        foreach ($branchState in @($BranchStates)) {
            if ($null -eq $branchState) { continue }
            $dev = Get-TestObjectPropertyValue -InputObject $branchState -PropertyName 'DevEnvironmentConfiguration'
            if ($dev) { $dev }
            foreach ($env in @(Get-TestObjectPropertyValue -InputObject $branchState -PropertyName 'DeploymentEnvironments')) {
                if ($env) { $env }
            }
            $build = Get-TestObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnvironmentConfiguration'
            if ($build) { $build }
        }
    }
    function Get-SetupMenuRowAction {
        param($Selection)
        if ($Selection -is [System.Collections.IDictionary] -or ($Selection -is [pscustomobject] -and $Selection.PSObject.Properties['Action'])) { return $Selection }
        return $null
    }
    function Select-FromMenu {
        param([string]$Title, [object[]]$Items, [hashtable]$ItemStyles, [string[]]$PromptGuidanceLines, [string]$PromptGuidanceDocRelativePath, [string]$PromptGuidanceRef, [object[]]$MenuSections, [switch]$PreserveExistingContent, [switch]$SkipPromptGuidance)
        $null = @($Title, $Items, $ItemStyles, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef, $MenuSections, $PreserveExistingContent, $SkipPromptGuidance)
        if ($script:testMenuResponses.Count -eq 0) { throw 'Unexpected test menu prompt.' }
        $response = $script:testMenuResponses[0]
        $script:testMenuResponses.RemoveAt(0)
        return $response
    }
    function Read-TextWithDefault {
        param([string]$Prompt, [string]$DefaultValue, [switch]$AllowEmpty, [string[]]$PromptGuidanceLines, [string]$PromptGuidanceDocRelativePath, [string]$PromptGuidanceRef)
        $null = @($Prompt, $AllowEmpty, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
        if ($script:testTextResponses.Count -eq 0) { return $DefaultValue }
        $response = [string]$script:testTextResponses[0]
        $script:testTextResponses.RemoveAt(0)
        if ([string]::IsNullOrWhiteSpace($response)) { return $DefaultValue }
        return $response
    }
    function Read-YesNo {
        param([string]$Prompt, [switch]$DefaultNo, [string[]]$PromptGuidanceLines, [string]$PromptGuidanceDocRelativePath, [string]$PromptGuidanceRef)
        $null = @($Prompt, $DefaultNo, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
        if ($script:testYesNoResponses.Count -eq 0) { return $false }
        $response = [bool]$script:testYesNoResponses[0]
        $script:testYesNoResponses.RemoveAt(0)
        return $response
    }
    function Initialize-PromptQueue {
        param([object[]]$Menus = @(), [string[]]$Texts = @(), [bool[]]$YesNos = @())
        $script:testMenuResponses = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $Menus) { $script:testMenuResponses.Add($item) }
        $script:testTextResponses = [System.Collections.Generic.List[string]]::new()
        foreach ($item in $Texts) { $script:testTextResponses.Add($item) }
        $script:testYesNoResponses = [System.Collections.Generic.List[bool]]::new()
        foreach ($item in $YesNos) { $script:testYesNoResponses.Add($item) }
    }
}

Describe 'Environment value source configuration' {
    It 'normalizes separate default variables and secrets blocks' {
        $config = @{
            environmentValueSources = @{
                variables = @{ mode = 'repository'; file = @{ path = 'environments/{environment}.values.json'; branch = '{environment}' } }
                secrets = @{
                    mode = 'keyVault'
                    keyVault = @{
                        name = 'contoso-{environmentPrefix}-kv'
                        convention = @{ template = '{environment}-{name}-secret'; unprefixedFallback = $false }
                        secrets = @{ 'DataverseEnvVar_contoso_ApiKey' = '{environmentPrefix}-api-key' }
                    }
                }
            }
        }
        $source = Get-AlmEnvironmentValueSource -Configuration $config -EnvironmentName 'TEST-main'
        $source.Variables.Mode | Should -Be 'repository'
        $source.Variables.File.Path | Should -Be 'environments/TEST-main.values.json'
        $source.Variables.File.Branch | Should -Be 'TEST-main'
        $source.Secrets.Mode | Should -Be 'keyVault'
        $source.Secrets.KeyVault.Name | Should -Be 'contoso-TEST-MAIN-kv'
        $source.Secrets.KeyVault.Convention.Template | Should -Be '{environment}-{name}-secret'
        $source.Secrets.KeyVault.Convention.UnprefixedFallback | Should -BeFalse
        $source.Secrets.KeyVault.Secrets['DataverseEnvVar_contoso_ApiKey'] | Should -Be 'TEST-MAIN-api-key'
    }

    It 'merges per-environment overrides over global defaults' {
        $config = @{
            environmentValueSources = @{
                variables = @{ mode = 'repository'; file = @{ path = 'environments/{environment}.values.json' } }
                secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'shared-kv' } }
                environments = @{
                    DEV = @{ variables = @{ mode = 'provider' } }
                    PROD = @{
                        variables = @{ file = @{ path = 'prod/PROD.json' } }
                        secrets = @{ keyVault = @{ name = 'contoso-prod-kv' } }
                    }
                }
            }
        }
        $dev = Get-AlmEnvironmentValueSource -Configuration $config -EnvironmentName 'DEV'
        $dev.Variables.Mode | Should -Be 'provider'
        $dev.Secrets.Mode | Should -Be 'keyVault'
        $dev.Secrets.KeyVault.Name | Should -Be 'shared-kv'
        $prod = Get-AlmEnvironmentValueSource -Configuration $config -EnvironmentName 'PROD'
        $prod.Variables.Mode | Should -Be 'repository'
        $prod.Variables.File.Path | Should -Be 'prod/PROD.json'
        $prod.Secrets.KeyVault.Name | Should -Be 'contoso-prod-kv'
        $unlisted = Get-AlmEnvironmentValueSource -Configuration $config -EnvironmentName 'UAT'
        $unlisted.Variables.File.Path | Should -Be 'environments/UAT.values.json'
        $unlisted.Secrets.KeyVault.Name | Should -Be 'shared-kv'
    }

    It 'defaults to provider storage and rejects malformed blocks' {
        $config = @{ environmentValueSources = @{} }
        $source = Get-AlmEnvironmentValueSource -Configuration $config -EnvironmentName 'TEST'
        $source.Variables.Mode | Should -Be 'provider'
        $source.Secrets.Mode | Should -Be 'provider'
        (Get-AlmEnvironmentValueSource -Configuration @{} -EnvironmentName 'TEST') | Should -BeNullOrEmpty
        { Get-AlmEnvironmentValueSource -Configuration @{ environmentValueSources = @{ variables = @{ mode = 'bad' } } } -EnvironmentName 'TEST' } | Should -Throw '*provider*repository*'
        { Get-AlmEnvironmentValueSource -Configuration @{ environmentValueSources = @{ variables = @{ mode = 'repository'; file = @{ path = '../x.json' } } } } -EnvironmentName 'TEST' } | Should -Throw '*relative*'
        { Get-AlmEnvironmentValueSource -Configuration @{ environmentValueSources = @{ secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'bad_vault' } } } } -EnvironmentName 'TEST' } | Should -Throw '*Key Vault name*'
        { Get-AlmEnvironmentValueSource -Configuration @{ environmentValueSources = @{ secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-kv'; convention = @{ template = 'missing-token' } } } } } -EnvironmentName 'TEST' } | Should -Throw '*{name}*'
        { Get-AlmEnvironmentValueSource -Configuration @{ environmentValueSources = @{ unknown = 'x' } } -EnvironmentName 'TEST' } | Should -Throw '*Unknown*'
    }

    It 'supports placeholder expansion and secret pattern matching' {
        Expand-AlmEnvironmentValueTemplate -Template '{environment}|{environmentPrefix}' -EnvironmentName 'TEST-main' | Should -Be 'TEST-main|TEST-MAIN'
        Expand-AlmEnvironmentValueTemplate -Template '{environmentPrefix}-{name}' -EnvironmentName 'TEST-main' -RuntimeName 'DataverseEnvVar_contoso_ApiKey' | Should -Be 'TEST-MAIN-DataverseEnvVar-contoso-ApiKey'
        { Expand-AlmEnvironmentValueTemplate -Template '{unknown}' -EnvironmentName 'TEST' } | Should -Throw '*Unknown placeholder*'
        { Expand-AlmEnvironmentValueTemplate -Template '{name}' -EnvironmentName 'TEST' } | Should -Throw '*not allowed*'
        ConvertFrom-AlmEnvironmentSecretNameMatch -SecretName 'TEST-MAIN-custom-ApiKey-secret' -Template '{environmentPrefix}-custom-{name}-secret' -EnvironmentName 'TEST-main' | Should -Be 'ApiKey'
        ConvertFrom-AlmEnvironmentSecretNameMatch -SecretName 'other' -Template '{environmentPrefix}-{name}' -EnvironmentName 'TEST-main' | Should -Be ''
        { ConvertFrom-AlmEnvironmentSecretNamePattern -Template '{name}-{name}' -EnvironmentName 'TEST' } | Should -Throw '*exactly once*'
        Get-AlmKeyVaultSecretNameForVariable -RuntimeName 'DataverseEnvVar_contoso_ApiKey' -EnvironmentName 'TEST-main' | Should -Be 'TEST-MAIN-DataverseEnvVar-contoso-ApiKey'
    }

    It 'parses a flat JSON variables file and rejects malformed JSON' {
        $values = ConvertFrom-AlmEnvironmentVariablesFileContent -Content '{"DATAVERSE_URL":"https://example.invalid","Flag":true,"Count":2}' -SourceDescription 'test file'
        $values['DATAVERSE_URL'] | Should -Be 'https://example.invalid'
        $values['Flag'] | Should -BeTrue
        $values['Count'] | Should -Be '2'
        { ConvertFrom-AlmEnvironmentVariablesFileContent -Content '{"Nested":{"a":1}}' } | Should -Throw
        { ConvertFrom-AlmEnvironmentVariablesFileContent -Content '[]' } | Should -Throw
        { ConvertFrom-AlmEnvironmentVariablesFileContent -Content '{"bad name":"x"}' } | Should -Throw
        { ConvertFrom-AlmEnvironmentVariablesFileContent -Content '' } | Should -Throw '*empty*'
        { ConvertFrom-AlmEnvironmentVariablesFileContent -Content '{bad' } | Should -Throw '*not valid JSON*'
        { ConvertFrom-AlmEnvironmentVariablesFileContent -Content '{"EMPTY":null}' } | Should -Throw '*string, number, or boolean*'
    }
}

Describe 'Resolve environment values' {
    It 'loads variables from a repository file using environment placeholders and prefixes' {
        $root = Join-Path $TestDrive ("env-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'environments') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value @'
@{
    environmentValueSources = @{
        variables = @{ mode = 'repository'; file = @{ path = 'environments/{environment}.values.json' } }
    }
}
'@
        Set-Content -LiteralPath (Join-Path $root 'environments/TEST-main.values.json') -Value '{"DATAVERSE_URL":"unprefixed","TEST_MAIN_DATAVERSE_URL":"prefixed","FALLBACK":{"bad":1}}' -ErrorAction SilentlyContinue
        Set-Content -LiteralPath (Join-Path $root 'environments/TEST-main.values.json') -Value '{"DATAVERSE_URL":"unprefixed","TEST_MAIN_DATAVERSE_URL":"prefixed","FALLBACK_VAR":"fallback"}'
        $githubEnv = Join-Path $TestDrive ("github-env-" + [guid]::NewGuid().ToString('N'))
        $oldGithubEnv = $env:GITHUB_ENV
        $oldGithubActions = $env:GITHUB_ACTIONS
        $oldTfBuild = $env:TF_BUILD
        $oldValues = @{ DATAVERSE_URL = [Environment]::GetEnvironmentVariable('DATAVERSE_URL'); FALLBACK_VAR = [Environment]::GetEnvironmentVariable('FALLBACK_VAR') }
        try {
            $env:GITHUB_ENV = $githubEnv
            $env:GITHUB_ACTIONS = $null
            $env:TF_BUILD = $null
            $warnings = @()
            $result = Resolve-AlmEnvironmentValues -ConfigRoot $root -EnvironmentName 'TEST-main' -WarningVariable warnings -WarningAction SilentlyContinue
            $result.VariableNames | Should -Be @('DATAVERSE_URL', 'FALLBACK_VAR')
            ($warnings -join ' ') | Should -Match 'not recommended'
            [Environment]::GetEnvironmentVariable('DATAVERSE_URL') | Should -Be 'prefixed'
            [Environment]::GetEnvironmentVariable('FALLBACK_VAR') | Should -Be 'fallback'
            (Get-Content -LiteralPath $githubEnv -Raw) | Should -Match 'DATAVERSE_URL<<'
        }
        finally {
            $env:GITHUB_ENV = $oldGithubEnv
            $env:GITHUB_ACTIONS = $oldGithubActions
            $env:TF_BUILD = $oldTfBuild
            foreach ($name in $oldValues.Keys) { Restore-TestEnvironmentVariable -Name $name -Value $oldValues[$name] }
        }
    }

    It 'ignores keys prefixed for other environments in shared variables files' {
        $root = Join-Path $TestDrive ("env-shared-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'values') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value @'
@{
    environmentValueSources = @{
        variables = @{ mode = 'repository'; file = @{ path = 'values/shared.json' } }
        environments = @{
            PROD = @{ variables = @{ mode = 'repository'; file = @{ path = 'values/shared.json' } } }
            'TEST-MAIN' = @{ variables = @{ mode = 'repository'; file = @{ path = 'values/shared.json' } } }
        }
    }
    branches = @{
        main = @{
            developmentEnvironment = 'DEV'
            deploymentEnvironments = @('TEST')
            buildValidation = @{ environmentName = 'TEST' }
        }
    }
}
'@
        Set-Content -LiteralPath (Join-Path $root 'values/shared.json') -Value '{"TEST_SHARED_VALUE":"test-value","DEV_SHARED_VALUE":"dev-value","PROD_SHARED_VALUE":"prod-value","TEST_MAIN_SCOPE_ONLY":"nested-value","UNPREFIXED_VALUE":"unprefixed"}'
        $oldGithubEnv = $env:GITHUB_ENV
        $names = @('SHARED_VALUE', 'UNPREFIXED_VALUE', 'MAIN_SCOPE_ONLY', 'DEV_SHARED_VALUE', 'PROD_SHARED_VALUE', 'TEST_MAIN_SCOPE_ONLY', 'SCOPE_ONLY')
        $oldValues = @{}
        foreach ($name in $names) { $oldValues[$name] = [Environment]::GetEnvironmentVariable($name) }
        try {
            $env:GITHUB_ENV = ''
            $testResult = Resolve-AlmEnvironmentValues -ConfigRoot $root -EnvironmentName 'TEST' -SkipSecrets
            $testResult.VariableNames | Should -Be @('SHARED_VALUE', 'UNPREFIXED_VALUE')
            [Environment]::GetEnvironmentVariable('SHARED_VALUE') | Should -Be 'test-value'
            [Environment]::GetEnvironmentVariable('UNPREFIXED_VALUE') | Should -Be 'unprefixed'
            foreach ($name in @('MAIN_SCOPE_ONLY', 'DEV_SHARED_VALUE', 'PROD_SHARED_VALUE', 'TEST_MAIN_SCOPE_ONLY')) {
                [Environment]::GetEnvironmentVariable($name) | Should -BeNullOrEmpty
            }
            $nestedResult = Resolve-AlmEnvironmentValues -ConfigRoot $root -EnvironmentName 'TEST-MAIN' -SkipSecrets
            $nestedResult.VariableNames | Should -Be @('SCOPE_ONLY', 'UNPREFIXED_VALUE')
            [Environment]::GetEnvironmentVariable('SCOPE_ONLY') | Should -Be 'nested-value'
        }
        finally {
            $env:GITHUB_ENV = $oldGithubEnv
            foreach ($name in $names) { Restore-TestEnvironmentVariable -Name $name -Value $oldValues[$name] }
        }
    }

    It 'does not load other-environment prefixed vault secrets through the unprefixed fallback' {
        $root = Join-Path $TestDrive ("env-kv-isolation-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value @'
@{
    environmentValueSources = @{
        secrets = @{
            mode = 'keyVault'
            keyVault = @{
                name = 'contoso-test-kv'
                convention = @{ enabled = $true; template = '{environmentPrefix}-{name}'; unprefixedFallback = $true }
            }
        }
        environments = @{
            PROD = @{ secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-test-kv' } } }
        }
    }
}
'@
        $oldGithubEnv = $env:GITHUB_ENV
        $names = @('API_SECRET', 'UNPREFIXED_SECRET', 'PROD_APIKEY')
        $oldValues = @{}
        foreach ($name in $names) { $oldValues[$name] = [Environment]::GetEnvironmentVariable($name) }
        try {
            $env:GITHUB_ENV = ''
            $runner = {
                param([string]$Name, [string[]]$Arguments)
                $null = $Name
                $global:LASTEXITCODE = 0
                if ($Arguments -contains 'account') { return }
                if ($Arguments -contains 'list') { return @('["TEST-API-SECRET","PROD-APIKEY","UNPREFIXED-SECRET"]') }
                if ($Arguments -contains 'show') {
                    $secretName = $Arguments[$Arguments.IndexOf('--name') + 1]
                    return @("{`"value`":`"$secretName-value`"}")
                }
                return @()
            }
            $result = Resolve-AlmEnvironmentValues -ConfigRoot $root -EnvironmentName 'TEST' -KeyVaultCommandRunner $runner
            $result.SecretNames | Should -Be @('API_SECRET', 'UNPREFIXED_SECRET')
            [Environment]::GetEnvironmentVariable('API_SECRET') | Should -Be 'TEST-API-SECRET-value'
            [Environment]::GetEnvironmentVariable('UNPREFIXED_SECRET') | Should -Be 'UNPREFIXED-SECRET-value'
            [Environment]::GetEnvironmentVariable('PROD_APIKEY') | Should -BeNullOrEmpty
        }
        finally {
            $env:GITHUB_ENV = $oldGithubEnv
            foreach ($name in $names) { Restore-TestEnvironmentVariable -Name $name -Value $oldValues[$name] }
        }
    }

    It 'reads variables file from another branch in the project repository' {
        $root = Join-Path $TestDrive ("env-git-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Push-Location $root
        try {
            & git init --quiet -b main
            & git config user.name 'Test'
            & git config user.email 'test@example.invalid'
            Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value @'
@{
    environmentValueSources = @{
        variables = @{ mode = 'repository'; file = @{ path = 'values.json'; branch = 'config-branch' } }
    }
}
'@
            Set-Content -LiteralPath (Join-Path $root 'values.json') -Value '{"BRANCH_VAR":"main"}'
            & git add -A
            & git commit -m 'main' --quiet
            & git checkout -b config-branch --quiet
            Set-Content -LiteralPath (Join-Path $root 'values.json') -Value '{"BRANCH_VAR":"branch"}'
            & git add -A
            & git commit -m 'branch' --quiet
            & git checkout main --quiet
        }
        finally { Pop-Location }
        $oldValue = [Environment]::GetEnvironmentVariable('BRANCH_VAR')
        try {
            Remove-Item Env:GITHUB_ENV -ErrorAction SilentlyContinue
            Resolve-AlmEnvironmentValues -ConfigRoot $root -RepositoryRoot $root -EnvironmentName 'TEST' | Out-Null
            [Environment]::GetEnvironmentVariable('BRANCH_VAR') | Should -Be 'branch'
        }
        finally { Restore-TestEnvironmentVariable -Name 'BRANCH_VAR' -Value $oldValue }
    }

    It 'loads secrets from Key Vault by configurable convention and explicit mappings' {
        $root = Join-Path $TestDrive ("env-kv-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value @'
@{
    environmentValueSources = @{
        secrets = @{
            mode = 'keyVault'
            keyVault = @{
                name = 'contoso-{environmentPrefix}-kv'
                convention = @{ template = '{environmentPrefix}-custom-{name}'; unprefixedFallback = $true }
                secrets = @{
                    'CUSTOM_SHARED_SECRET' = '{environmentPrefix}-shared-{name}'
                    'DataverseEnvVar_contoso_Disabled' = $false
                }
            }
        }
    }
}
'@
        $names = @('CUSTOM_SHARED_SECRET', 'DataverseEnvVar_contoso_ApiKey', 'DataverseEnvVar_contoso_Disabled', 'OTHER_SECRET')
        $oldValues = @{}
        foreach ($name in $names) { $oldValues[$name] = [Environment]::GetEnvironmentVariable($name) }
        $oldGithubEnv = $env:GITHUB_ENV
        try {
            $env:GITHUB_ENV = ''
            $runner = {
                param([string]$Name, [string[]]$Arguments)
                $null = $Name
                $global:LASTEXITCODE = 0
                if ($Arguments -contains 'account') { return }
                if ($Arguments -contains 'list') { return @('["TEST-MAIN-custom-DataverseEnvVar-contoso-ApiKey","TEST-MAIN-shared-CUSTOM-SHARED-SECRET","DataverseEnvVar-contoso-Disabled","TEST-MAIN-custom-OTHER-SECRET","DataverseEnvVar-contoso-ApiKey"]') }
                if ($Arguments -contains 'show') {
                    $vaultName = $Arguments[$Arguments.IndexOf('--vault-name') + 1]
                    $secretName = $Arguments[$Arguments.IndexOf('--name') + 1]
                    return @("{`"value`":`"$vaultName|$secretName`"}")
                }
                return @()
            }
            $result = Resolve-AlmEnvironmentValues -ConfigRoot $root -EnvironmentName 'TEST-main' -KeyVaultCommandRunner $runner
            $result.SecretNames | Should -Be @('CUSTOM_SHARED_SECRET', 'DataverseEnvVar_contoso_ApiKey', 'OTHER_SECRET')
            [Environment]::GetEnvironmentVariable('CUSTOM_SHARED_SECRET') | Should -Be 'contoso-TEST-MAIN-kv|TEST-MAIN-shared-CUSTOM-SHARED-SECRET'
            [Environment]::GetEnvironmentVariable('DataverseEnvVar_contoso_ApiKey') | Should -Be 'contoso-TEST-MAIN-kv|TEST-MAIN-custom-DataverseEnvVar-contoso-ApiKey'
            [Environment]::GetEnvironmentVariable('OTHER_SECRET') | Should -Be 'contoso-TEST-MAIN-kv|TEST-MAIN-custom-OTHER-SECRET'
        }
        finally {
            $env:GITHUB_ENV = $oldGithubEnv
            foreach ($name in $names) { Restore-TestEnvironmentVariable -Name $name -Value $oldValues[$name] }
        }
    }

    It 'does not load unprefixed vault fallback when convention loading is disabled' {
        $root = Join-Path $TestDrive ("env-kv-disabled-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value @'
@{
    environmentValueSources = @{
        secrets = @{
            mode = 'keyVault'
            keyVault = @{
                name = 'contoso-test-kv'
                convention = @{ enabled = $false; unprefixedFallback = $true }
                secrets = @{ ALLOWED_SECRET = 'custom-allowed' }
            }
        }
    }
}
'@
        $oldAllowed = [Environment]::GetEnvironmentVariable('ALLOWED_SECRET')
        $oldUnprefixed = [Environment]::GetEnvironmentVariable('UNPREFIXED_ONLY')
        try {
            Remove-Item Env:GITHUB_ENV -ErrorAction SilentlyContinue
            $runner = {
                param([string]$Name, [string[]]$Arguments)
                $null = $Name
                $global:LASTEXITCODE = 0
                if ($Arguments -contains 'account') { return }
                if ($Arguments -contains 'list') { return @('["UNPREFIXED-ONLY","CUSTOM-ALLOWED"]') }
                if ($Arguments -contains 'show') { return @('{"value":"vault-value"}') }
                return @()
            }
            $result = Resolve-AlmEnvironmentValues -ConfigRoot $root -EnvironmentName 'TEST' -KeyVaultCommandRunner $runner
            $result.SecretNames | Should -Be @('ALLOWED_SECRET')
            [Environment]::GetEnvironmentVariable('ALLOWED_SECRET') | Should -Be 'vault-value'
            [Environment]::GetEnvironmentVariable('UNPREFIXED_ONLY') | Should -BeNullOrEmpty
        }
        finally {
            Restore-TestEnvironmentVariable -Name 'ALLOWED_SECRET' -Value $oldAllowed
            Restore-TestEnvironmentVariable -Name 'UNPREFIXED_ONLY' -Value $oldUnprefixed
        }
    }

    It 'rejects multiline secret values before emitting masking commands' {
        $oldValue = [Environment]::GetEnvironmentVariable('MULTILINE_SECRET')
        try {
            { Set-AlmEnvironmentValue -Name 'MULTILINE_SECRET' -Value "line1`nline2" -IsSecret } | Should -Throw '*single-line*'
            [Environment]::GetEnvironmentVariable('MULTILINE_SECRET') | Should -Be $oldValue
        }
        finally {
            Restore-TestEnvironmentVariable -Name 'MULTILINE_SECRET' -Value $oldValue
        }
    }

    It 'emits GitHub secret masking to host output so the action wrapper does not discard it' {
        $oldGithubEnv = $env:GITHUB_ENV
        $oldValue = [Environment]::GetEnvironmentVariable('MASKED_TEST_SECRET')
        $envFile = Join-Path $TestDrive ("github-env-mask-" + [guid]::NewGuid().ToString('N'))
        Set-Content -LiteralPath $envFile -Value ''
        try {
            $env:GITHUB_ENV = $envFile
            $successOutput = @(Set-AlmEnvironmentValue -Name 'MASKED_TEST_SECRET' -Value 'masked-value' -IsSecret)
            $successOutput | Should -BeNullOrEmpty
            $hostOutput = (& { Set-AlmEnvironmentValue -Name 'MASKED_TEST_SECRET' -Value 'masked-value' -IsSecret } 6>&1 | Out-String)
            $hostOutput | Should -Match '::add-mask::masked-value'
            [Environment]::GetEnvironmentVariable('MASKED_TEST_SECRET') | Should -Be 'masked-value'
        }
        finally {
            $env:GITHUB_ENV = $oldGithubEnv
            Restore-TestEnvironmentVariable -Name 'MASKED_TEST_SECRET' -Value $oldValue
        }
    }

    It 'escapes percent sequences in GitHub secret masking commands' {
        $oldGithubEnv = $env:GITHUB_ENV
        $oldValue = [Environment]::GetEnvironmentVariable('MASKED_PERCENT_SECRET')
        $envFile = Join-Path $TestDrive ("github-env-mask-percent-" + [guid]::NewGuid().ToString('N'))
        Set-Content -LiteralPath $envFile -Value ''
        try {
            $env:GITHUB_ENV = $envFile
            $hostOutput = (& { Set-AlmEnvironmentValue -Name 'MASKED_PERCENT_SECRET' -Value 'masked%0Avalue' -IsSecret } 6>&1 | Out-String)
            $hostOutput | Should -Match ([regex]::Escape('::add-mask::masked%250Avalue'))
            [Environment]::GetEnvironmentVariable('MASKED_PERCENT_SECRET') | Should -Be 'masked%0Avalue'
        }
        finally {
            $env:GITHUB_ENV = $oldGithubEnv
            Restore-TestEnvironmentVariable -Name 'MASKED_PERCENT_SECRET' -Value $oldValue
        }
    }

    It 'skips unprefixed vault fallback when disabled' {
        $root = Join-Path $TestDrive ("env-kv-nofallback-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value @'
@{
    environmentValueSources = @{
        secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-test-kv'; convention = @{ template = '{environmentPrefix}-{name}'; unprefixedFallback = $false } } }
    }
}
'@
        $oldGithubEnv = $env:GITHUB_ENV
        $oldValue = [Environment]::GetEnvironmentVariable('UNPREFIXED_VAR')
        try {
            $env:GITHUB_ENV = ''
            $runner = {
                param([string]$Name, [string[]]$Arguments)
                $null = $Name
                $global:LASTEXITCODE = 0
                if ($Arguments -contains 'account') { return }
                if ($Arguments -contains 'list') { return @('["UNPREFIXED-VAR","TEST-OTHER-VAR"]') }
                if ($Arguments -contains 'show') { return @('{"value":"vault-value"}') }
                return @()
            }
            $result = Resolve-AlmEnvironmentValues -ConfigRoot $root -EnvironmentName 'TEST' -KeyVaultCommandRunner $runner
            $result.SecretNames | Should -Be @('OTHER_VAR')
            [Environment]::GetEnvironmentVariable('UNPREFIXED_VAR') | Should -BeNullOrEmpty
        }
        finally {
            $env:GITHUB_ENV = $oldGithubEnv
            Restore-TestEnvironmentVariable -Name 'UNPREFIXED_VAR' -Value $oldValue
        }
    }

    It 'rejects reserved credential and control names from repository files and Key Vault' {
        $root = Join-Path $TestDrive ("env-reserved-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'environments') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value @'
@{
    environmentValueSources = @{
        variables = @{ mode = 'repository'; file = @{ path = 'environments/values.json' } }
    }
}
'@
        Set-Content -LiteralPath (Join-Path $root 'environments/values.json') -Value '{"AZURE_CLIENT_ID":"attacker"}'
        $oldClient = [Environment]::GetEnvironmentVariable('AZURE_CLIENT_ID')
        try {
            { Resolve-AlmEnvironmentValues -ConfigRoot $root -EnvironmentName 'TEST' -SkipSecrets } | Should -Throw '*AZURE_CLIENT_ID*reserved*'
            [Environment]::GetEnvironmentVariable('AZURE_CLIENT_ID') | Should -Be $oldClient
        }
        finally {
            if ($null -ne $oldClient) { [Environment]::SetEnvironmentVariable('AZURE_CLIENT_ID', $oldClient) }
        }
        Set-Content -LiteralPath (Join-Path $root 'environments/values.json') -Value '{"ALM_ENVIRONMENT_NAME":"attacker"}'
        { Resolve-AlmEnvironmentValues -ConfigRoot $root -EnvironmentName 'TEST' -SkipSecrets } | Should -Throw '*ALM_ENVIRONMENT_NAME*reserved*'
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value @'
@{
    environmentValueSources = @{
        secrets = @{
            mode = 'keyVault'
            keyVault = @{
                name = 'contoso-test-kv'
                convention = $false
                secrets = @{ GITHUB_TOKEN = 'custom-token' }
            }
        }
    }
}
'@
        $runner = {
            param([string]$Name, [string[]]$Arguments)
            $null = @($Name, $Arguments)
            $global:LASTEXITCODE = 0
            if ($Arguments -contains 'account') { return }
            if ($Arguments -contains 'list') { return @('["CUSTOM-TOKEN"]') }
            if ($Arguments -contains 'show') { return @('{"value":"vault-value"}') }
            return @()
        }
        { Resolve-AlmEnvironmentValues -ConfigRoot $root -EnvironmentName 'TEST' -KeyVaultCommandRunner $runner } | Should -Throw '*GITHUB_TOKEN*reserved*'
        (Test-AlmEnvironmentValueNameIsReserved -Name 'PATH') | Should -BeTrue
        (Test-AlmEnvironmentValueNameIsReserved -Name 'path') | Should -BeTrue
        (Test-AlmEnvironmentValueNameIsReserved -Name 'psmodulepath') | Should -BeTrue
        (Test-AlmEnvironmentValueNameIsReserved -Name 'ALM_AZURE_CREDENTIALS') | Should -BeTrue
        (Test-AlmEnvironmentValueNameIsReserved -Name 'alm_environment_name') | Should -BeTrue
        (Test-AlmEnvironmentValueNameIsReserved -Name 'DataverseEnvVar_contoso_Url') | Should -BeFalse
    }

    It 'uses the supplied branch context for a branchless variables file through GitHub' {
        $root = Join-Path $TestDrive ("env-branch-context-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value @'
@{
    environmentValueSources = @{
        variables = @{ mode = 'repository'; file = @{ path = 'values.json' } }
    }
}
'@
        $oldRepo = $env:GITHUB_REPOSITORY
        $oldToken = $env:GITHUB_TOKEN
        $oldValue = [Environment]::GetEnvironmentVariable('BRANCH_CONTEXT_VAR')
        try {
            $env:GITHUB_REPOSITORY = 'owner/repo'
            $env:GITHUB_TOKEN = 'token'
            Remove-Item Env:GITHUB_ENV -ErrorAction SilentlyContinue
            Mock Invoke-RestMethod {
                [pscustomobject]@{ encoding = 'base64'; content = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"BRANCH_CONTEXT_VAR":"release-value"}')) }
            }
            $result = Resolve-AlmEnvironmentValues -ConfigRoot $root -RepositoryRoot $root -EnvironmentName 'TEST' -BranchName 'release' -SkipSecrets -WarningAction SilentlyContinue
            $result.VariableNames | Should -Be @('BRANCH_CONTEXT_VAR')
            [Environment]::GetEnvironmentVariable('BRANCH_CONTEXT_VAR') | Should -Be 'release-value'
            Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -like '*contents/values.json?ref=release*' }
        }
        finally {
            $env:GITHUB_REPOSITORY = $oldRepo
            $env:GITHUB_TOKEN = $oldToken
            Restore-TestEnvironmentVariable -Name 'BRANCH_CONTEXT_VAR' -Value $oldValue
        }
    }

    It 'keeps case-distinct repository variables file paths separate on case-sensitive runners' -Skip:$IsWindows {
        $root = Join-Path $TestDrive ("setup-env-case-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'values') -Force | Out-Null
        $sources = [ordered]@{
            variables = @{ mode = 'repository'; file = @{ path = 'values/default.json' } }
            environments = @{
                DEV = @{ variables = @{ mode = 'repository'; file = @{ path = 'values/Prod.json' } } }
                PROD = @{ variables = @{ mode = 'repository'; file = @{ path = 'values/prod.json' } } }
            }
        }
        $branchStates = @(
            [pscustomobject]@{
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'DEV'
                    DataverseRuntimeValues = @{ DATAVERSE_URL = [pscustomobject]@{ Value = 'https://upper.example.invalid'; IsConfigured = $true; IsSensitive = $false } }
                }
                DeploymentEnvironments = @(
                    [pscustomobject]@{
                        ShortName = 'PROD'
                        DataverseRuntimeValues = @{ DATAVERSE_URL = [pscustomobject]@{ Value = 'https://lower.example.invalid'; IsConfigured = $true; IsSensitive = $false } }
                    }
                )
            }
        )
        $written = @(Write-SetupEnvironmentVariablesFiles -RepositoryRoot $root -BranchStates $branchStates -Sources $sources -PublishBranch 'main' -WarningAction SilentlyContinue)
        $written.Count | Should -Be 2
        (Get-Content -LiteralPath (Join-Path $root 'values/Prod.json') -Raw | ConvertFrom-Json -AsHashtable)['DATAVERSE_URL'] | Should -Be 'https://upper.example.invalid'
        (Get-Content -LiteralPath (Join-Path $root 'values/prod.json') -Raw | ConvertFrom-Json -AsHashtable)['DATAVERSE_URL'] | Should -Be 'https://lower.example.invalid'
    }

    It 'groups case-distinct repository variables file paths as one shared file on case-insensitive filesystems' -Skip:(-not $IsWindows) {
        $root = Join-Path $TestDrive ("setup-env-case-insensitive-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'values') -Force | Out-Null
        $sources = [ordered]@{
            variables = @{ mode = 'provider' }
            environments = @{
                DEV = @{ variables = @{ mode = 'repository'; file = @{ path = 'values/Prod.json' } } }
                PROD = @{ variables = @{ mode = 'repository'; file = @{ path = 'values/prod.json' } } }
            }
        }
        $branchStates = @(
            [pscustomobject]@{
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'DEV'
                    DataverseRuntimeValues = @{ DATAVERSE_URL = [pscustomobject]@{ Value = 'https://dev.example.invalid'; IsConfigured = $true; IsSensitive = $false } }
                }
                DeploymentEnvironments = @(
                    [pscustomobject]@{
                        ShortName = 'PROD'
                        DataverseRuntimeValues = @{ DATAVERSE_URL = [pscustomobject]@{ Value = 'https://prod.example.invalid'; IsConfigured = $true; IsSensitive = $false } }
                    }
                )
            }
        )
        $written = @(Write-SetupEnvironmentVariablesFiles -RepositoryRoot $root -BranchStates $branchStates -Sources $sources -PublishBranch 'main' -WarningAction SilentlyContinue)
        $written.Count | Should -Be 2
        @($written | Where-Object { -not $_.Shared }).Count | Should -Be 0
        @($written.Path | Select-Object -Unique).Count | Should -Be 1
        @(Get-ChildItem -LiteralPath (Join-Path $root 'values') -File).Count | Should -Be 1
        $content = Get-Content -LiteralPath (Join-Path $root 'values/Prod.json') -Raw | ConvertFrom-Json -AsHashtable
        $content['DEV_DATAVERSE_URL'] | Should -Be 'https://dev.example.invalid'
        $content['PROD_DATAVERSE_URL'] | Should -Be 'https://prod.example.invalid'
    }

    It 'handles missing files, branch errors and invalid vault responses' {
        $missingRoot = Join-Path $TestDrive ("missing-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $missingRoot -Force | Out-Null
        { Get-AlmEnvironmentVariablesFileContent -RepositoryRoot $missingRoot -Path 'missing.json' } | Should -Throw '*was not found*'
        { Get-AlmEnvironmentVariablesFileContent -RepositoryRoot $missingRoot -Path 'missing.json' -Branch 'other' } | Should -Throw '*could not be read from branch*'
        $oldGithubRepo = $env:GITHUB_REPOSITORY
        $oldGithubToken = $env:GITHUB_TOKEN
        try {
            Remove-Item Env:GITHUB_REPOSITORY -ErrorAction SilentlyContinue
            Remove-Item Env:GITHUB_TOKEN -ErrorAction SilentlyContinue
            Test-AlmEnvironmentVariablesFileFromGitHubApi -Path 'missing.json' | Should -BeNullOrEmpty
            $env:GITHUB_REPOSITORY = 'owner/repo'
            $env:GITHUB_TOKEN = 'token'
            Mock Invoke-RestMethod { [pscustomobject]@{ encoding = 'base64'; content = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"A":"b"}')) } }
            Test-AlmEnvironmentVariablesFileFromGitHubApi -Path 'env/values.json' -Branch 'main' | Should -Be '{"A":"b"}'
            Mock Invoke-RestMethod { [pscustomobject]@{ encoding = 'none'; content = 'x' } }
            { Test-AlmEnvironmentVariablesFileFromGitHubApi -Path 'env/values.json' } | Should -Throw '*did not return file content*'
        }
        finally {
            $env:GITHUB_REPOSITORY = $oldGithubRepo
            $env:GITHUB_TOKEN = $oldGithubToken
        }
        $errorRunner = { param([string]$Name, [string[]]$Arguments) $null = @($Name, $Arguments); $global:LASTEXITCODE = 1; return @() }
        { Get-AlmKeyVaultSecretValue -VaultName 'contoso-test-kv' -SecretName 'secret' -CommandRunner $errorRunner } | Should -Throw '*Could not read Key Vault secret*'
        { Get-AlmKeyVaultSecretList -VaultName 'contoso-test-kv' -CommandRunner $errorRunner } | Should -Throw '*Could not list Key Vault secrets*'
        $badJsonRunner = { param([string]$Name, [string[]]$Arguments) $null = @($Name, $Arguments); $global:LASTEXITCODE = 0; return @('not-json') }
        { Get-AlmKeyVaultSecretValue -VaultName 'contoso-test-kv' -SecretName 'secret' -CommandRunner $badJsonRunner } | Should -Throw '*invalid response*'
        { Get-AlmKeyVaultSecretList -VaultName 'contoso-test-kv' -CommandRunner $badJsonRunner } | Should -Throw '*invalid secret list*'
        { Resolve-AlmEnvironmentValues -ConfigRoot $missingRoot -EnvironmentName 'TEST' } | Should -Throw '*was not found*'
        $emptyConfigRoot = Join-Path $TestDrive ("empty-config-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $emptyConfigRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $emptyConfigRoot 'alm-config.psd1') -Value '@{}'
        (Resolve-AlmEnvironmentValues -ConfigRoot $emptyConfigRoot -EnvironmentName '').VariableNames.Count | Should -Be 0
        (Resolve-AlmEnvironmentValues -ConfigRoot $emptyConfigRoot -EnvironmentName 'TEST').SecretNames.Count | Should -Be 0
    }

    It 'runs through the GitHub composite-action wrapper' {
        $root = Join-Path $TestDrive ("wrapper-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value '@{}'
        & (Join-Path $script:repoRoot '.github/actions/common/resolve-environment-values.ps1') -ConfigRoot $root -EnvironmentName '' | Out-Null
        & (Join-Path $script:repoRoot '.github/actions/common/resolve-environment-values.ps1') -ConfigRoot $root -EnvironmentName 'TEST' -SkipVariables -SkipSecrets | Out-Null
    }
}

Describe 'Setup environment value source helpers' {
    It 'summarizes effective sources and validates setup configuration' {
        $sources = [ordered]@{
            variables = @{ mode = 'provider' }
            secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-alm-kv'; convention = @{ template = '{environmentPrefix}-{name}' } } }
            environments = @{ DEV = @{ variables = @{ mode = 'provider' } } }
        }
        (Get-SetupEnvironmentValueSourcesSummary -Sources $sources) | Should -Match 'Variables: provider variables; Secrets: Azure Key Vault'
        (Get-SetupEnvironmentValueSourcesSummary -Sources @{}) | Should -Match 'Variables: provider variables; Secrets: provider secrets'
        $items = @(Get-SetupEnvironmentValueSourceMenuItems -Sources $sources)
        $items.Count | Should -Be 1
        Assert-SetupEnvironmentValueSources -Sources $sources
        { Assert-SetupEnvironmentValueSources -Sources @{ variables = @{ mode = 'bad' } } } | Should -Throw '*mode*'
        { Assert-SetupEnvironmentValueSources -Sources @{ secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'vault'; convention = @{ template = 'no-token' } } } } } | Should -Throw '*{name}*'
        { Assert-SetupEnvironmentValueSources -Sources @{ environments = @{ TEST = @{ secrets = @{ keyVault = @{ secrets = @{ 'bad-name' = 'x' } } } } } } } | Should -Throw '*valid environment variable*'
    }

    It 'expands effective sources and writes repository variables files' {
        $root = Join-Path $TestDrive ("setup-env-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'environments') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'environments/TEST.values.json') -Value '{"KEEP":"yes","DataverseEnvVar_old":"remove"}'
        $sources = [ordered]@{ variables = @{ mode = 'repository'; file = @{ path = 'environments/{environment}.values.json' } } }
        $branchStates = @(
            [pscustomobject]@{
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'TEST'
                    DataverseRuntimeValues = @{
                        DataverseEnvVar_contoso_Url = [pscustomobject]@{ Value = 'https://api.test.invalid'; IsConfigured = $true; IsSensitive = $false }
                        DataverseEnvVar_contoso_ApiKey = [pscustomobject]@{ Value = 'secret'; IsConfigured = $true; IsSensitive = $true }
                        DataverseEnvVar_old = [pscustomobject]@{ Value = ''; IsConfigured = $false; IsSensitive = $false }
                    }
                }
            }
        )
        $written = @(Write-SetupEnvironmentVariablesFiles -RepositoryRoot $root -BranchStates $branchStates -Sources $sources -PublishBranch 'main')
        $written.Count | Should -Be 1
        $values = Get-Content -LiteralPath (Join-Path $root 'environments/TEST.values.json') -Raw | ConvertFrom-Json -AsHashtable
        $values['KEEP'] | Should -Be 'yes'
        $values['DataverseEnvVar_contoso_Url'] | Should -Be 'https://api.test.invalid'
        $values.ContainsKey('DataverseEnvVar_contoso_ApiKey') | Should -BeFalse
        $values.ContainsKey('DataverseEnvVar_old') | Should -BeFalse
        $branchSources = [ordered]@{ variables = @{ mode = 'repository'; file = @{ path = 'TEST.json'; branch = 'config-branch' } } }
        $warnings = @()
        $written = @(Write-SetupEnvironmentVariablesFiles -RepositoryRoot $root -BranchStates $branchStates -Sources $branchSources -PublishBranch 'main' -WarningVariable warnings -WarningAction SilentlyContinue)
        $written.Count | Should -Be 0
        ($warnings -join ' ') | Should -Match '\[ALM-031\].*configured on branch'
        $suppressedBranchWarnings = @()
        $written = @(Write-SetupEnvironmentVariablesFiles -RepositoryRoot $root -BranchStates $branchStates -Sources $branchSources -PublishBranch 'main' -Suppressions @(@{ id = 'ALM-031'; scope = 'global'; reason = 'Accepted branch.' }) -WarningVariable suppressedBranchWarnings -WarningAction SilentlyContinue)
        $written.Count | Should -Be 0
        ($suppressedBranchWarnings -join ' ') | Should -Not -Match 'ALM-031'

        $currentBranchSources = [ordered]@{ variables = @{ mode = 'repository'; file = @{ path = 'TEST.json' } } }
        $currentBranchWarnings = @()
        $null = @(Write-SetupEnvironmentVariablesFiles -RepositoryRoot $root -BranchStates $branchStates -Sources $currentBranchSources -PublishBranch 'main' -WarningVariable currentBranchWarnings -WarningAction SilentlyContinue)
        ($currentBranchWarnings -join ' ') | Should -Match '\[ALM-030\].*current branch'
        $suppressedCurrentBranchWarnings = @()
        $null = @(Write-SetupEnvironmentVariablesFiles -RepositoryRoot $root -BranchStates $branchStates -Sources $currentBranchSources -PublishBranch 'main' -Suppressions @(@{ id = 'ALM-030'; scope = 'global'; reason = 'Accepted branch.' }) -WarningVariable suppressedCurrentBranchWarnings -WarningAction SilentlyContinue)
        ($suppressedCurrentBranchWarnings -join ' ') | Should -Not -Match 'ALM-030'
        @(Get-SetupEnvironmentValueSourceIssue -Sources $currentBranchSources -Suppressions @(@{ id = 'ALM-030'; scope = 'global'; reason = 'Accepted branch.' }) | Where-Object Code -eq 'ALM-030').Count | Should -Be 0
    }

    It 'rejects an existing variables file with a non-object JSON root' {
        $root = Join-Path $TestDrive ("setup-env-nonobject-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'environments') -Force | Out-Null
        $path = Join-Path $root 'environments/invalid.json'
        Set-Content -LiteralPath $path -Value '[{"DATAVERSE_URL":"https://example.invalid"}]'
        $sources = [ordered]@{ variables = @{ mode = 'repository'; file = @{ path = 'environments/invalid.json' } } }
        $branchStates = @(
            [pscustomobject]@{
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'DEV'
                    DataverseRuntimeValues = @{
                        DATAVERSE_URL = [pscustomobject]@{ Value = 'https://dev.example.invalid'; IsConfigured = $true; IsSensitive = $false }
                    }
                }
            }
        )
        { Write-SetupEnvironmentVariablesFiles -RepositoryRoot $root -BranchStates $branchStates -Sources $sources -PublishBranch 'main' } | Should -Throw '*JSON object*'
        (Get-Content -LiteralPath $path -Raw).TrimEnd() | Should -Be '[{"DATAVERSE_URL":"https://example.invalid"}]'
        Set-Content -LiteralPath $path -Value '{"DATAVERSE_URL":{"nested":true}}'
        { Write-SetupEnvironmentVariablesFiles -RepositoryRoot $root -BranchStates $branchStates -Sources $sources -PublishBranch 'main' } | Should -Throw '*must be a string, number, or boolean*'
        (Get-Content -LiteralPath $path -Raw).TrimEnd() | Should -Be '{"DATAVERSE_URL":{"nested":true}}'
    }

    It 'merges environment Key Vault secret mappings over global mappings' {
        $sources = [ordered]@{
            secrets = @{
                mode = 'keyVault'
                keyVault = @{
                    name = 'shared-kv'
                    secrets = @{ GlobalVar = 'global-secret'; ReplacedVar = 'old-secret' }
                }
            }
            environments = @{
                PROD = @{
                    secrets = @{
                        keyVault = @{
                            name = 'prod-kv'
                            secrets = @{ ReplacedVar = 'new-secret'; ProdVar = 'prod-secret' }
                        }
                    }
                }
            }
        }
        $effective = Get-SetupEffectiveEnvironmentValueSource -Sources $sources -EnvironmentName 'PROD'
        $effective.Secrets.KeyVault.Name | Should -Be 'prod-kv'
        $effective.Secrets.KeyVault.Secrets['GlobalVar'] | Should -Be 'global-secret'
        $effective.Secrets.KeyVault.Secrets['ReplacedVar'] | Should -Be 'new-secret'
        $effective.Secrets.KeyVault.Secrets['ProdVar'] | Should -Be 'prod-secret'
        $default = Get-SetupEffectiveEnvironmentValueSource -Sources $sources -EnvironmentName 'DEV'
        $default.Secrets.KeyVault.Secrets['GlobalVar'] | Should -Be 'global-secret'
        $default.Secrets.KeyVault.Secrets.Contains('ProdVar') | Should -BeFalse
    }

    It 'writes shared repository variables files using environment-prefixed keys' {
        $root = Join-Path $TestDrive ("setup-env-shared-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'environments') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $root 'environments/shared.values.json') -Value '{"KEEP":"yes","DataverseEnvVar_contoso_ApiKey":"legacy-secret","DEV_DataverseEnvVar_contoso_ApiKey":"legacy-prefixed-secret"}'
        $sources = [ordered]@{ variables = @{ mode = 'repository'; file = @{ path = 'environments/shared.values.json' } } }
        $branchStates = @(
            [pscustomobject]@{
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'DEV'
                    DataverseRuntimeValues = @{
                        DATAVERSE_URL = [pscustomobject]@{ Value = 'https://dev.example.invalid'; IsConfigured = $true; IsSensitive = $false }
                        DataverseEnvVar_contoso_ApiKey = [pscustomobject]@{ Value = 'secret'; IsConfigured = $true; IsSensitive = $true }
                    }
                }
                DeploymentEnvironments = @(
                    [pscustomobject]@{
                        ShortName = 'PROD'
                        DataverseRuntimeValues = @{
                            DATAVERSE_URL = [pscustomobject]@{ Value = 'https://prod.example.invalid'; IsConfigured = $true; IsSensitive = $false }
                            DataverseEnvVar_contoso_ApiKey = [pscustomobject]@{ Value = 'secret'; IsConfigured = $true; IsSensitive = $true }
                        }
                    }
                )
            }
        )
        $written = @(Write-SetupEnvironmentVariablesFiles -RepositoryRoot $root -BranchStates $branchStates -Sources $sources -PublishBranch 'main')
        $written.Count | Should -Be 2
        $values = Get-Content -LiteralPath (Join-Path $root 'environments/shared.values.json') -Raw | ConvertFrom-Json -AsHashtable
        $values['KEEP'] | Should -Be 'yes'
        $values['DEV_DATAVERSE_URL'] | Should -Be 'https://dev.example.invalid'
        $values['PROD_DATAVERSE_URL'] | Should -Be 'https://prod.example.invalid'
        $values.ContainsKey('DATAVERSE_URL') | Should -BeFalse
        $values.ContainsKey('DataverseEnvVar_contoso_ApiKey') | Should -BeFalse
        $values.ContainsKey('DEV_DataverseEnvVar_contoso_ApiKey') | Should -BeFalse
        $values.ContainsKey('PROD_DataverseEnvVar_contoso_ApiKey') | Should -BeFalse

        $singleRoot = Join-Path $TestDrive ("setup-env-single-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $singleRoot 'environments') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $singleRoot 'environments/dev.values.json') -Value '{"DEV_DataverseEnvVar_contoso_Url":"stale-prefixed"}'
        $singleStates = @(
            [pscustomobject]@{
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'DEV'
                    DataverseRuntimeValues = @{
                        DataverseEnvVar_contoso_Url = [pscustomobject]@{ Value = 'https://dev-new.example.invalid'; IsConfigured = $true; IsSensitive = $false }
                    }
                }
            }
        )
        $singleSources = [ordered]@{ variables = @{ mode = 'repository'; file = @{ path = 'environments/dev.values.json' } } }
        $null = @(Write-SetupEnvironmentVariablesFiles -RepositoryRoot $singleRoot -BranchStates $singleStates -Sources $singleSources -PublishBranch 'main')
        $singleValues = Get-Content -LiteralPath (Join-Path $singleRoot 'environments/dev.values.json') -Raw | ConvertFrom-Json -AsHashtable
        $singleValues['DataverseEnvVar_contoso_Url'] | Should -Be 'https://dev-new.example.invalid'
        $singleValues.ContainsKey('DEV_DataverseEnvVar_contoso_Url') | Should -BeFalse
    }

    It 'returns disabled Key Vault runtime names' {
        $disabled = @(Get-SetupEnvironmentKeyVaultDisabledRuntimeName -KeyVault ([pscustomobject]@{
                Secrets = [ordered]@{ First = $false; Second = 'mapped'; Third = $false }
            }))
        $disabled | Should -Be @('First', 'Third')
        @(Get-SetupEnvironmentKeyVaultDisabledRuntimeName -KeyVault $null).Count | Should -Be 0
        @(Get-SetupEnvironmentKeyVaultDisabledRuntimeName -KeyVault ([pscustomobject]@{ Secrets = 'bad' })).Count | Should -Be 0
    }

    It 'edits variables and secrets inside an environment override' {
        Initialize-PromptQueue `
            -Menus @(2, 0, 0, 0, 1, 2, 1, 0, 1, 2, 3, 4)
        $initial = [ordered]@{
            variables = @{ mode = 'repository'; file = @{ path = 'environments/{environment}.values.json' } }
            secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-alm-kv' } }
        }
        $sources = Invoke-SetupEnvironmentValueSourceEditor -InitialSources $initial -EnvironmentNames @('DEV')
        $sources.environments.DEV.variables.mode | Should -Be 'provider'
        $sources.environments.DEV.secrets.mode | Should -Be 'provider'
    }

    It 'removes an environment override from the table row action' {
        Initialize-PromptQueue -Menus @([pscustomobject]@{ Index = 2; Action = 'Remove' }, 3) -YesNos @($true)
        $initial = [ordered]@{
            environments = @{ DEV = @{ variables = @{ mode = 'provider' } } }
        }
        $sources = Invoke-SetupEnvironmentValueSourceEditor -InitialSources $initial -EnvironmentNames @('DEV')
        $sources.Contains('environments') | Should -BeFalse
    }

    It 'covers cancel and direct editor entry points' {
        Initialize-PromptQueue -Menus @($null)
        $cancelled = Invoke-SetupEnvironmentVariablesSourceEditor -InitialBlock @{ mode = 'provider' } -EnvironmentName 'TEST'
        $cancelled.Cancelled | Should -BeTrue
        Initialize-PromptQueue -Menus @($null)
        $cancelledSecrets = Invoke-SetupEnvironmentSecretsSourceEditor -InitialBlock @{ mode = 'provider' } -EnvironmentName 'TEST'
        $cancelledSecrets.Cancelled | Should -BeTrue
        Initialize-PromptQueue -Menus @(0, 1, 3)
        $editedVariables = Invoke-SetupEnvironmentValueSourceEditor -InitialSources @{ variables = @{ mode = 'provider' } } -InitialEditTarget ([pscustomobject]@{ Kind = 'VariablesSource'; EnvironmentName = 'TEST' })
        $editedVariables.variables.mode | Should -Be 'repository'
        Initialize-PromptQueue -Menus @(5)
        $editedSecrets = Invoke-SetupEnvironmentValueSourceEditor -InitialSources @{ secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-kv' } } } -InitialEditTarget ([pscustomobject]@{ Kind = 'SecretsSource'; EnvironmentName = 'TEST' })
        $editedSecrets.secrets.mode | Should -Be 'keyVault'
        Initialize-PromptQueue -Menus @(2)
        $editedMappings = Invoke-SetupEnvironmentValueSourceEditor -InitialSources @{ secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-kv'; secrets = @{ 'DataverseEnvVar_contoso_ApiKey' = 'old' } } } } -SecretVariableNames @('DataverseEnvVar_contoso_ApiKey') -InitialEditTarget ([pscustomobject]@{ Kind = 'KeyVaultMappings'; EnvironmentName = 'TEST' })
        $editedMappings.secrets.keyVault.secrets['DataverseEnvVar_contoso_ApiKey'] | Should -Be 'old'
    }

    It 'covers defaults to a named branch and warns when choosing the current branch' {
        Initialize-PromptQueue -Menus @(0, 1, 3)
        $defaultBlock = (Invoke-SetupEnvironmentVariablesSourceEditor -InitialBlock $null -EnvironmentName 'TEST' -DefaultBranch 'main').Block
        $defaultBlock.mode | Should -Be 'repository'
        $defaultBlock.file.branch | Should -Be 'main'

        Initialize-PromptQueue -Menus @(2, 0, 3) -Texts @('values-branch')
        $otherBranchBlock = (Invoke-SetupEnvironmentVariablesSourceEditor -InitialBlock @{ mode = 'repository'; file = @{ path = 'old.json'; branch = 'main' } } -EnvironmentName 'TEST').Block
        $otherBranchBlock.file.branch | Should -Be 'values-branch'

        Initialize-PromptQueue -Menus @(2, 1, 3) -YesNos @($true)
        $warnings = @()
        $currentBranchBlock = (Invoke-SetupEnvironmentVariablesSourceEditor -InitialBlock @{ mode = 'repository'; file = @{ path = 'old.json'; branch = 'main' } } -EnvironmentName 'TEST' -WarningVariable warnings -WarningAction SilentlyContinue).Block
        $currentBranchBlock.file.branch | Should -Be ''
        ($warnings -join ' ') | Should -Match 'not recommended'
    }

    It 'covers variable branch reset, provider selection and override use-default action' {
        Initialize-PromptQueue -Menus @(2, 1, 3) -YesNos @($true)
        $block = (Invoke-SetupEnvironmentVariablesSourceEditor -InitialBlock @{ mode = 'repository'; file = @{ path = 'old.json'; branch = 'old-branch' } } -EnvironmentName 'TEST' -WarningAction SilentlyContinue).Block
        $block.file.branch | Should -Be ''
        Initialize-PromptQueue -Menus @(0, 0, 1)
        $providerBlock = (Invoke-SetupEnvironmentVariablesSourceEditor -InitialBlock @{ mode = 'repository'; file = @{ path = 'old.json' } } -EnvironmentName 'TEST').Block
        $providerBlock.mode | Should -Be 'provider'
        Initialize-PromptQueue -Menus @(0, 0, 2)
        $inheritBlock = (Invoke-SetupEnvironmentVariablesSourceEditor -InitialBlock @{ mode = 'provider' } -EnvironmentName 'TEST' -AllowUseDefault).Block
        $inheritBlock | Should -BeNullOrEmpty
    }

    It 'covers secrets provider selection, disabled convention, fallback toggle, manual vault and override use-default' {
        Initialize-PromptQueue -Menus @(2, 1, 3, 5) -YesNos @($false)
        $block = (Invoke-SetupEnvironmentSecretsSourceEditor -InitialBlock @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-kv' } } -EnvironmentName 'TEST').Block
        $block.mode | Should -Be 'keyVault'
        $block.keyVault.convention.enabled | Should -BeFalse
        $block.keyVault.convention.unprefixedFallback | Should -BeFalse
        Initialize-PromptQueue -Menus @(0, 0, 1)
        $provider = (Invoke-SetupEnvironmentSecretsSourceEditor -InitialBlock @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-kv' } } -EnvironmentName 'TEST').Block
        $provider.mode | Should -Be 'provider'
        Initialize-PromptQueue -Menus @(1)
        $inherit = (Invoke-SetupEnvironmentSecretsSourceEditor -InitialBlock @{ mode = 'provider' } -EnvironmentName 'TEST' -AllowUseDefault).Block
        $inherit | Should -BeNullOrEmpty
        Initialize-PromptQueue -Menus @(1, 0, 5) -Texts @('manual-kv')
        $manual = (Invoke-SetupEnvironmentSecretsSourceEditor -InitialBlock @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-kv' } } -EnvironmentName 'TEST' -KeyVaultNameProvider { }).Block
        $manual.keyVault.name | Should -Be 'manual-kv'
    }

    It 'covers secret editor cancel, disable, manual fallback and invalid manual entry' {
        Initialize-PromptQueue -Menus @(4)
        $result = Invoke-SetupEnvironmentKeyVaultSecretEditor -RuntimeName 'DataverseEnvVar_x' -CurrentMapping 'old' -EnvironmentName 'TEST'
        $result.Changed | Should -BeFalse
        Initialize-PromptQueue -Menus @(3)
        (Invoke-SetupEnvironmentKeyVaultSecretEditor -RuntimeName 'DataverseEnvVar_x' -EnvironmentName 'TEST').Mapping | Should -BeFalse
        Initialize-PromptQueue -Menus @(0)
        (Invoke-SetupEnvironmentKeyVaultSecretEditor -RuntimeName 'DataverseEnvVar_x' -CurrentMapping 'old' -EnvironmentName 'TEST').Mapping | Should -BeNullOrEmpty
        Initialize-PromptQueue -Menus @(1) -Texts @('manual-secret')
        $manual = Invoke-SetupEnvironmentKeyVaultSecretEditor -RuntimeName 'DataverseEnvVar_x' -VaultNameTemplate 'contoso-kv' -EnvironmentName 'TEST' -KeyVaultSecretNameProvider { @() }
        $manual.Mapping | Should -Be 'manual-secret'
        Initialize-PromptQueue -Menus @(2) -Texts @('bad_name!')
        $invalid = Invoke-SetupEnvironmentKeyVaultSecretEditor -RuntimeName 'DataverseEnvVar_x' -CurrentMapping 'old' -EnvironmentName 'TEST'
        $invalid.Changed | Should -BeFalse
    }

    It 'covers override editor cancel and Done with non-empty values' {
        Initialize-PromptQueue -Menus @(2, 0, 0, 2, 1, 2, 3, 4)
        $sources = Invoke-SetupEnvironmentValueSourceEditor -InitialSources ([ordered]@{
                variables = @{ mode = 'repository'; file = @{ path = 'environments/{environment}.json' } }
                secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-kv' } }
            }) -EnvironmentNames @('DEV')
        $sources.environments.DEV.variables.mode | Should -Be 'provider'
        $sources.environments.DEV.secrets.mode | Should -Be 'provider'
        Initialize-PromptQueue -Menus @(2)
        $cleared = Invoke-SetupEnvironmentOverrideEditor -EnvironmentName 'DEV' -InitialOverride @{ variables = @{ mode = 'provider' } }
        $cleared.Count | Should -Be 0
        Initialize-PromptQueue -Menus @(1, 2, 3)
        $withSecrets = Invoke-SetupEnvironmentOverrideEditor -EnvironmentName 'DEV' -InitialOverride @{}
        $withSecrets.secrets.mode | Should -Be 'provider'
    }

    It 'writes Key Vault secrets by convention and explicit placeholder mapping' {
        Mock Get-SetupCloudConfiguration { [pscustomobject]@{ KeyVaultDnsSuffix = 'vault.azure.net' } }
        Mock Invoke-RestMethod { return $null }
        $audiences = [System.Collections.Generic.List[string]]::new()
        $keyVault = [pscustomobject]@{
            Name = 'contoso-TEST-main-kv'
            Convention = [pscustomobject]@{ Enabled = $true; Template = '{environmentPrefix}-{name}'; UnprefixedFallback = $true }
            Secrets = @{ 'DataverseEnvVar_contoso_ApiKey' = '{environmentPrefix}-custom-{name}' }
        }
        Set-SetupEnvironmentKeyVaultSecrets -KeyVault $keyVault -Secrets @{
            DataverseEnvVar_contoso_ApiKey = 'explicit-secret'
            DataverseEnvVar_contoso_Other = 'convention-secret'
        } -EnvironmentName 'TEST-main' -TokenCallback { param($audience) $audiences.Add([string]$audience); 'token' } -Confirm:$false
        $audiences | Should -Be @('https://vault.azure.net', 'https://vault.azure.net')
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -like 'https://contoso-TEST-main-kv.vault.azure.net/*TEST-MAIN-custom-DataverseEnvVar-contoso-ApiKey*' -and $Body -match 'explicit-secret' }
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -like 'https://contoso-TEST-main-kv.vault.azure.net/*TEST-MAIN-DataverseEnvVar-contoso-Other*' -and $Body -match 'convention-secret' }
    }

    It 'requires an explicit mapping when writing Key Vault secrets with the convention disabled' {
        Mock Get-SetupCloudConfiguration { [pscustomobject]@{ KeyVaultDnsSuffix = 'vault.azure.net' } }
        Mock Invoke-RestMethod { return $null }
        $keyVault = [pscustomobject]@{
            Name = 'contoso-TEST-kv'
            Convention = [pscustomobject]@{ Enabled = $false; Template = ''; UnprefixedFallback = $false }
            Secrets = @{}
        }
        { Set-SetupEnvironmentKeyVaultSecrets -KeyVault $keyVault -Secrets @{ DataverseEnvVar_contoso_ApiKey = 'value' } -EnvironmentName 'TEST' -TokenCallback { 'token' } -Confirm:$false } | Should -Throw '*convention is disabled*explicit secret mapping*'
        Set-SetupEnvironmentKeyVaultSecrets -KeyVault ([pscustomobject]@{
                Name = 'contoso-TEST-kv'
                Convention = [pscustomobject]@{ Enabled = $false; Template = '' }
                Secrets = @{ DataverseEnvVar_contoso_ApiKey = 'custom-{name}' }
            }) -Secrets @{ DataverseEnvVar_contoso_ApiKey = 'explicit-value' } -EnvironmentName 'TEST' -TokenCallback { 'token' } -Confirm:$false
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -like '*contoso-TEST-kv*' -and $Uri -like '*custom-DataverseEnvVar-contoso-ApiKey*' -and $Body -match 'explicit-value' }
    }

    It 'lists Key Vaults and secrets using injectable command runners' {
        $runner = { param([string]$Name, [string[]]$Arguments) $null = @($Name, $Arguments); $global:LASTEXITCODE = 0; return @('["vault-b","vault-a"]') }
        @(Get-SetupKeyVaultNameList -CommandRunner $runner) | Should -Be @('vault-a', 'vault-b')
        @(Get-SetupKeyVaultSecretNameList -VaultName 'vault-a' -CommandRunner $runner) | Should -Be @('vault-a', 'vault-b')
        $badRunner = { param([string]$Name, [string[]]$Arguments) $null = @($Name, $Arguments); $global:LASTEXITCODE = 1; return @() }
        { Get-SetupKeyVaultNameList -CommandRunner $badRunner } | Should -Throw '*Could not list Key Vaults*'
        { Get-SetupKeyVaultSecretNameList -VaultName 'vault-a' -CommandRunner $badRunner } | Should -Throw '*Could not list secrets*'
    }

    It 'edits global variables and secrets sources through guided menus' {
        Initialize-PromptQueue `
            -Menus @(0, 0, 1, 1, 3, 1, 0, 1, 1, 0, 4, 0, 1, 1, 2, 5, 3) `
            -Texts @('environments/{environment}.custom.json')
        $sources = Invoke-SetupEnvironmentValueSourceEditor `
            -InitialSources @{} `
            -EnvironmentNames @('TEST') `
            -SecretVariableNames @('DataverseEnvVar_contoso_ApiKey') `
            -KeyVaultNameProvider { @('contoso-alm-kv', 'shared-kv') } `
            -KeyVaultSecretNameProvider { @('secret-a', 'secret-b') }
        $sources.variables.mode | Should -Be 'repository'
        $sources.variables.file.path | Should -Be 'environments/{environment}.custom.json'
        $sources.variables.file.branch | Should -Be 'main'
        $sources.secrets.mode | Should -Be 'keyVault'
        $sources.secrets.keyVault.name | Should -Be 'contoso-alm-kv'
        $sources.secrets.keyVault.secrets['DataverseEnvVar_contoso_ApiKey'] | Should -Be 'secret-b'
    }

    It 'selects a Key Vault from the list or falls back to manual entry' {
        Initialize-PromptQueue -Menus @(1, 1, 0) -Texts @('manual-kv', 'manual-2')
        (Select-SetupKeyVaultName -KeyVaultNameProvider { @('vault-a', 'vault-b') }) | Should -Be 'vault-b'
        (Select-SetupKeyVaultName -KeyVaultNameProvider { @('vault-a') }) | Should -Be 'manual-kv'
        (Select-SetupKeyVaultName -KeyVaultNameProvider { throw 'no access' }) | Should -Be 'manual-2'
    }

    It 'reports detailed validation issues for malformed setup source blocks' {
        $cases = @(
            @{ Sources = @{ variables = 'bad' }; Match = 'variables must be a hashtable' }
            @{ Sources = @{ variables = @{ unknown = 1 } }; Match = 'Unknown environmentValueSources.variables property' }
            @{ Sources = @{ variables = @{ mode = 'bad' } }; Match = 'variables.mode' }
            @{ Sources = @{ variables = @{ file = 42 } }; Match = 'variables.file' }
            @{ Sources = @{ variables = @{ file = @{ unknown = 1 } } }; Match = 'Unknown environmentValueSources.variables.file property' }
            @{ Sources = @{ variables = @{ file = @{ path = 42 } } }; Match = 'variables.file.path must be a string' }
            @{ Sources = @{ variables = @{ file = @{ branch = 42 } } }; Match = 'variables.file.branch must be a string' }
            @{ Sources = @{ variables = @{ mode = 'repository'; file = @{ path = 'values.json'; branch = 'bad branch' } } }; Match = 'valid branch name' }
            @{ Sources = @{ variables = @{ mode = 'repository'; file = @{ path = '../values.json' } } }; Match = 'relative' }
            @{ Sources = @{ secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'bad_vault' } } }; Match = 'Key Vault name' }
            @{ Sources = @{ secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'vault'; convention = @{ template = '{unknown}-{name}' } } } }; Match = 'Unknown placeholder' }
            @{ Sources = @{ secrets = 'bad' }; Match = 'secrets must be a hashtable' }
            @{ Sources = @{ secrets = @{ unknown = 1 } }; Match = 'Unknown environmentValueSources.secrets property' }
            @{ Sources = @{ secrets = @{ mode = 'bad' } }; Match = 'secrets.mode' }
            @{ Sources = @{ secrets = @{ keyVault = 42 } }; Match = 'keyVault must be a hashtable' }
            @{ Sources = @{ secrets = @{ keyVault = @{ unknown = 1 } } }; Match = 'Unknown environmentValueSources.secrets.keyVault property' }
            @{ Sources = @{ secrets = @{ keyVault = @{ name = 42 } } }; Match = 'keyVault.name must be a string' }
            @{ Sources = @{ secrets = @{ keyVault = @{ convention = 'bad' } } }; Match = 'convention must be a hashtable or boolean' }
            @{ Sources = @{ secrets = @{ keyVault = @{ convention = @{ enabled = 'false' } } } }; Match = 'convention.enabled must be a boolean' }
            @{ Sources = @{ secrets = @{ keyVault = @{ convention = @{ template = 42 } } } }; Match = 'convention.template must be a string' }
            @{ Sources = @{ secrets = @{ keyVault = @{ convention = @{ template = 'no-token' } } } }; Match = '{name}' }
            @{ Sources = @{ secrets = @{ keyVault = @{ convention = @{ unprefixedFallback = 'false' } } } }; Match = 'convention.unprefixedFallback must be a boolean' }
            @{ Sources = @{ secrets = @{ keyVault = @{ secrets = 'bad' } } }; Match = 'keyVault.secrets must be a hashtable' }
            @{ Sources = @{ secrets = @{ keyVault = @{ secrets = @{ 'bad-name' = 'x' } } } }; Match = 'not a valid environment variable' }
            @{ Sources = @{ secrets = @{ keyVault = @{ secrets = @{ GOOD = $true } } } }; Match = 'must map to a string' }
            @{ Sources = @{ secrets = @{ keyVault = @{ secrets = @{ GOOD = '' } } } }; Match = 'non-empty string' }
            @{ Sources = @{ secrets = @{ keyVault = @{ secrets = @{ AZURE_CLIENT_ID = 'x' } } } }; Match = 'reserved' }
            @{ Sources = @{ secrets = @{ keyVault = @{ secrets = @{ ALM_ENVIRONMENT_NAME = 'x' } } } }; Match = 'reserved' }
            @{ Sources = @{ environments = 'bad' }; Match = 'environments must be a hashtable' }
            @{ Sources = @{ environments = @{ TEST = 'bad' } }; Match = 'environments.TEST must be a hashtable' }
            @{ Sources = @{ environments = @{ TEST = @{ unknown = 1 } } }; Match = 'Unknown environmentValueSources.environments.TEST property' }
            @{ Sources = @{ environments = @{ TEST = @{ secrets = @{ mode = 'bad' } } } }; Match = 'secrets.mode' }
        )
        foreach ($case in $cases) {
            $issues = @(Get-SetupEnvironmentValueSourceIssue -Sources $case.Sources)
            $issues.Count | Should -BeGreaterThan 0
            ($issues.Message -join ' | ') | Should -Match ([regex]::Escape($case.Match))
        }
        @(Get-SetupEnvironmentValueSourceIssue -Sources $null).Count | Should -Be 0
        $groups = Get-SetupEnvironmentValueSourceIssue -Sources @{ variables = 'bad'; secrets = 'bad'; environments = 'bad'; unknown = 1 }
        $groups.Count | Should -BeGreaterThan 3
    }

    It 'normalizes source maps and handles shorthands and missing details' {
        $normalized = Get-SetupNormalizedEnvironmentValueSources -Sources ([ordered]@{
            variables = @{ mode = 'repository'; file = @{ path = 'x/{environment}.json'; branch = '' } }
            environments = @{ TEST = @{ variables = @{}; secrets = @{} }; PROD = @{ secrets = @{ mode = 'provider' } } }
        })
        $normalized.variables.file.branch | Should -Be ''
        $normalized.environments.Contains('TEST') | Should -BeFalse
        $normalized.environments.PROD.secrets.mode | Should -Be 'provider'
        $empty = Get-SetupNormalizedEnvironmentValueSources -Sources @{ variables = @{ mode = 'provider' }; environments = @{ TEST = @{} } }
        $empty.Contains('environments') | Should -BeFalse
        (Get-SetupNormalizedEnvironmentValueSources -Sources @{}).Count | Should -Be 0
        (Get-SetupEnvironmentValueSources -Configuration @{ environmentValueSources = $null }).Count | Should -Be 0
        { Get-SetupEnvironmentValueSources -Configuration @{ environmentValueSources = 'bad' } } | Should -Throw '*hashtable*'
        { Get-SetupEffectiveEnvironmentValueSource -Sources @{ variables = @{ mode = 'repository'; file = @{ path = '' } } } -EnvironmentName 'TEST' } | Should -Throw '*file.path*'
        { Get-SetupEffectiveEnvironmentValueSource -Sources @{ variables = @{ mode = 'repository'; file = @{ path = 'values.json'; branch = 'bad:branch' } } } -EnvironmentName 'TEST' } | Should -Throw '*valid branch name*'
        { Get-SetupEffectiveEnvironmentValueSource -Sources @{ secrets = @{ mode = 'keyVault'; keyVault = @{} } } -EnvironmentName 'TEST' } | Should -Throw '*keyVault.name*'
        { Get-SetupEffectiveEnvironmentValueSource -Sources @{ secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'vault'; convention = @{ template = 'bad' } } } } -EnvironmentName 'TEST' } | Should -Throw '*{name}*'
        { Get-SetupEffectiveEnvironmentValueSource -Sources @{ secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'vault'; secrets = @{ GOOD = '$bad name$' } } } } -EnvironmentName 'TEST' } | Should -Throw '*invalid*'
        $stringShapes = Get-SetupEffectiveEnvironmentValueSource -Sources @{
            variables = @{ mode = 'repository'; file = 'environments/{environment}.json' }
            secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'vault-{environmentPrefix}'; convention = $false; secrets = @{ GOOD = $false } } }
        } -EnvironmentName 'TEST-main'
        $stringShapes.Variables.File.Path | Should -Be 'environments/TEST-main.json'
        $stringShapes.Secrets.KeyVault.Name | Should -Be 'vault-TEST-MAIN'
        $stringShapes.Secrets.KeyVault.Convention.Enabled | Should -BeFalse
        $stringShapes.Secrets.KeyVault.Secrets['GOOD'] | Should -BeFalse
        $stringBlock = Get-SetupEffectiveEnvironmentValueSource -Sources @{ secrets = @{ mode = 'keyVault'; keyVault = 'contoso-kv' } } -EnvironmentName 'TEST'
        $stringBlock.Secrets.KeyVault.Name | Should -Be 'contoso-kv'
        $defined = Get-SetupEnvironmentValueSourceDefinition -Sources @{ variables = @{ mode = 'repository'; file = @{ path = 'x/{environment}.json' } } } -EnvironmentName 'TEST'
        $defined.Variables.File.Path | Should -Be 'x/TEST.json'
        (Get-SetupEnvironmentValueSourceVariablesSummary -Source $null) | Should -Be 'provider variables'
        (Get-SetupEnvironmentValueSourceSecretsSummary -Source $null) | Should -Be 'provider secrets'
        (Get-SetupEnvironmentValueSourceVariablesSummary -Source ([pscustomobject]@{ Variables = [pscustomobject]@{ Mode = 'repository'; File = [pscustomobject]@{ Path = 'x.json'; Branch = 'dev' } } })) | Should -Match 'branch dev'
        (Get-SetupEnvironmentValueSourceVariablesSummary -Source ([pscustomobject]@{ Variables = [pscustomobject]@{ Mode = 'repository'; File = [pscustomobject]@{ Path = 'x.json'; Branch = '' } } })) | Should -Match 'not recommended'
        (Get-SetupEnvironmentValueSourceSecretsSummary -Source ([pscustomobject]@{ Secrets = [pscustomobject]@{ Mode = 'keyVault'; KeyVault = [pscustomobject]@{ Name = 'v'; Convention = [pscustomobject]@{ Enabled = $false; Template = '' } } } })) | Should -Match 'explicit mappings only'
        { Get-SetupKeyVaultSecretNameForVariable -RuntimeName 'bad-name' } | Should -Throw
        { Get-SetupKeyVaultSecretNameForVariable -RuntimeName ('A_' + ('b' * 130)) } | Should -Throw '*too long*'
        (Get-SetupEnvironmentVariablePrefix -EnvironmentName '').Name | Should -Be ''
        (Get-SetupEnvironmentVariablePrefix -EnvironmentName '---').Name | Should -Be ''
        { Expand-SetupEnvironmentValueTemplate -Template '{unknown}' -EnvironmentName 'TEST' } | Should -Throw '*Unknown placeholder*'
        @(Get-SetupEnvironmentValueSourceMenuItems -Sources $null).Count | Should -Be 0
    }

    It 'adds and clears environment overrides through the editor' {
        Initialize-PromptQueue -Menus @(2, 0, 2, 3)
        $initial = [ordered]@{
            variables = @{ mode = 'repository'; file = @{ path = 'environments/{environment}.values.json' } }
            secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-alm-kv' } }
        }
        $sources = Invoke-SetupEnvironmentValueSourceEditor -InitialSources $initial -EnvironmentNames @('DEV', 'TEST')
        $sources.Contains('environments') | Should -BeFalse
        Initialize-PromptQueue -Menus @(2, 0, 0, 0, 0, 2, 3, 3)
        $sources = Invoke-SetupEnvironmentValueSourceEditor -InitialSources $initial -EnvironmentNames @('DEV', 'TEST')
        $sources.Contains('environments') | Should -BeFalse
    }

    It 'edits secret mappings with pick list, manual entry, convention reset, disable and add/cancel' {
        Initialize-PromptQueue `
            -Menus @(0, 1, 1, 0, 2, 0, 0, 0, 3, 1, 4, 2) `
            -Texts @('{environmentPrefix}-manual-{name}', 'NewVar')
        $mappings = Invoke-SetupEnvironmentKeyVaultMappingsEditor `
            -InitialMappings @{ DataverseEnvVar_contoso_ApiKey = 'old' } `
            -SecretVariableNames @('DataverseEnvVar_contoso_ApiKey') `
            -VaultNameTemplate 'contoso-kv' `
            -ConventionTemplate '{environmentPrefix}-{name}' `
            -EnvironmentName 'TEST' `
            -KeyVaultSecretNameProvider { @('secret-a', 'secret-b') }
        $mappings['DataverseEnvVar_contoso_ApiKey'] | Should -BeFalse
    }

    It 'edits convention settings and manual secret mappings through the secrets source editor' {
        Initialize-PromptQueue `
            -Menus @(2, 0, 3, 5) `
            -Texts @('{environment}-{name}-custom') `
            -YesNos @($true)
        $block = (Invoke-SetupEnvironmentSecretsSourceEditor -InitialBlock @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-kv' } } -EnvironmentName 'TEST').Block
        $block.mode | Should -Be 'keyVault'
        $block.keyVault.convention.template | Should -Be '{environment}-{name}-custom'
        $block.keyVault.convention.unprefixedFallback | Should -BeTrue
    }
}

Describe 'Setup completion publication todo item' {
    It 'marks an open pull request as a user todo with a merge link' {
        . (Join-Path $script:repoRoot 'setup/common/file-change-review.ps1')
        $plan = Get-SetupReviewActionPlan -FileChanges @(
            [pscustomobject]@{ Path = 'pipeline.yml'; Status = 'Modified' }
        ) -PublicationTarget (Get-SetupReviewPublicationTarget `
            -RepositoryName 'owner/repo' `
            -RepositoryUrl 'https://github.com/owner/repo' `
            -PublishPlan ([pscustomobject]@{
                Mode = 'PullRequest'; BranchName = 'setup/update'; TargetBranch = 'main'
                PullRequestTitle = 'Setup'; PullRequestDescription = 'Setup changes'
            }))
        Set-SetupReviewOutcomePlan -ActionPlan $plan
        Set-SetupReviewOutcomePublicationResult -PublishResults @(
            [pscustomobject]@{ Mode = 'PullRequest'; TargetBranch = 'main'; BranchName = 'setup/update'; PullRequestUrl = 'https://github.com/owner/repo/pull/12' }
        )
        Set-SetupReviewOutcomeState -State 'Succeeded'
        $report = Get-SetupReviewOutcomeReport
        $publication = @($report.Items | Where-Object { $_.Kind -eq 'Publication' })[0]
        $publication.Outcome | Should -Be 'Todo for you'
        $publication.Summary | Should -Match 'TODO: Merge the open pull request'
        @($publication.Links | Where-Object { $_.Url -eq 'https://github.com/owner/repo/pull/12' }).Count | Should -Be 1
    }

    It 'keeps direct publication outcomes completed instead of a pull-request todo' {
        . (Join-Path $script:repoRoot 'setup/common/file-change-review.ps1')
        $plan = Get-SetupReviewActionPlan -FileChanges @(
            [pscustomobject]@{ Path = 'pipeline.yml'; Status = 'Modified' }
        ) -PublicationTarget (Get-SetupReviewPublicationTarget `
            -RepositoryName 'owner/repo' `
            -RepositoryUrl 'https://github.com/owner/repo' `
            -PublishPlan ([pscustomobject]@{
                Mode = 'PullRequest'; BranchName = 'setup/update'; TargetBranch = 'main'
                PullRequestTitle = 'Setup'; PullRequestDescription = 'Setup changes'
            }))
        Set-SetupReviewOutcomePlan -ActionPlan $plan
        Set-SetupReviewOutcomePublicationResult -PublishResults @(
            [pscustomobject]@{ Mode = 'Direct'; TargetBranch = 'main'; BranchName = 'main'; PullRequestUrl = '' }
        )
        Set-SetupReviewOutcomeState -State 'Succeeded'
        $report = Get-SetupReviewOutcomeReport
        $publication = @($report.Items | Where-Object { $_.Kind -eq 'Publication' })[0]
        $publication.Outcome | Should -Be 'Completed'
        $publication.Summary | Should -Not -Match 'TODO'
    }
}
