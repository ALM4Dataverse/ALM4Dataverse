BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
}

Describe 'Guided setup deployment assurance configuration' {
    It 'reads defaults, preserves unknown settings and writes back the block' {
        $defaults = Get-SetupDeploymentAssuranceConfiguration -Config @{}
        $defaults.Preflight | Should -BeFalse
        $defaults.Verification | Should -BeFalse
        @($defaults.BackupEnvironments).Count | Should -Be 0

        $configuration = Get-SetupDeploymentAssuranceConfiguration -Config @{
            deploymentAssurance = @{ preflight = $false; verification = $false; custom = 'kept'; backup = @{ environments = @('PROD', 'TEST'); extra = 1 } }
        }
        $configuration.Preflight | Should -BeFalse
        $configuration.AdditionalAssuranceSettings['custom'] | Should -Be 'kept'
        $configuration.AdditionalAssuranceSettings['backup.extra'] | Should -Be 1
        $data = ConvertTo-SetupDeploymentAssuranceConfigurationData -Configuration $configuration
        $data.deploymentAssurance.preflight | Should -BeFalse
        $data.deploymentAssurance.backup.environments | Should -Contain 'PROD'
        $data.deploymentAssurance.backup.extra | Should -Be 1
        $data.deploymentAssurance.custom | Should -Be 'kept'

        $settings = @{}
        Set-SetupDeploymentAssuranceConfigurationSetting -Settings $settings -Configuration $configuration
        $settings.deploymentAssurance.verification | Should -BeFalse
        (Get-SetupDeploymentAssuranceSummary -Configuration $configuration) | Should -Match 'preflight off.*verification off.*PROD, TEST'
        (Get-SetupDeploymentAssuranceSummary -Configuration $defaults) | Should -Match 'backup opt-in off'

        $bad = @(
            @{ Preflight = 'yes'; Verification = $true; BackupEnvironments = @(); AdditionalAssuranceSettings = @{} }
            @{ Preflight = $true; Verification = 'yes'; BackupEnvironments = @(); AdditionalAssuranceSettings = @{} }
        )
        foreach ($candidate in $bad) {
            @(Test-SetupDeploymentAssuranceConfiguration -Configuration ([pscustomobject]$candidate)).Count | Should -BeGreaterThan 0
        }
        $issues = @(Test-SetupDeploymentAssuranceConfiguration -Configuration ([pscustomobject]@{ Preflight = $true; Verification = $true; BackupEnvironments = @('', 'PROD', 'prod', 'UNKNOWN'); AdditionalAssuranceSettings = @{} }) -KnownEnvironments @('PROD'))
        $issues.Count | Should -BeGreaterThan 2
        { Assert-SetupDeploymentAssuranceConfiguration -Configuration ([pscustomobject]@{ Preflight = 'bad'; Verification = $true; BackupEnvironments = @(); AdditionalAssuranceSettings = @{} }) } | Should -Throw '*Deployment assurance configuration is invalid*'
    }

    It 'lists configured environment names and supports the editor' {
        $branchStates = @(
            [pscustomobject]@{
                DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'DEV' }
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'TEST' }, [pscustomobject]@{ ShortName = 'PROD' })
                BuildValidationEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Build-main' }
            }
        )
        $names = @(Get-SetupDeploymentAssuranceKnownEnvironmentName -BranchStates $branchStates)
        $names | Should -Contain 'DEV'
        $names | Should -Contain 'PROD'
        $names | Should -Contain 'Build-main'

        $configNames = @(Get-SetupDeploymentAssuranceKnownEnvironmentNameFromConfig -Config @{
                branches = @{
                    main = @{
                        developmentEnvironment      = 'Dev-main'
                        deploymentEnvironments      = @('TEST', 'PROD')
                        scheduledAnalysisEnvironments = @('TEST')
                        buildValidation             = @{ environmentName = 'Build-main' }
                    }
                }
            })
        $configNames | Should -Contain 'Dev-main'
        $configNames | Should -Contain 'TEST'
        $configNames | Should -Contain 'PROD'
        $configNames | Should -Contain 'Build-main'
        $configNames.Count | Should -Be 4

        $configuration = Get-SetupDeploymentAssuranceConfiguration -Config @{}
        Mock Write-Section {}
        Mock Select-FromMenu { return $null }
        $result = Invoke-SetupDeploymentAssuranceEditor -Configuration $configuration -KnownEnvironments $names -HelpDocRelativePath 'docs/setup/deployment-assurance.md' -HelpRef 'main'
        $result.Changed | Should -BeFalse
        $result.Configuration.Preflight | Should -BeFalse

        Mock Select-FromMenu { return 3 }
        Mock Read-YesNo { return $true }
        $edited = Invoke-SetupDeploymentAssuranceEditor -Configuration $configuration -KnownEnvironments $names -HelpDocRelativePath 'docs/setup/deployment-assurance.md' -HelpRef 'main' -InitialEditTarget ([pscustomobject]@{ Kind = 'Preflight' })
        $edited.Changed | Should -BeTrue
        $edited.Configuration.Preflight | Should -BeTrue
    }

    It 'classifies the configuration keys and supports the verification hook stage' {
        $ownership = @(Get-SetupConfigurationOwnership -Configuration @{
                deploymentAssurance = @{ preflight = $true; verification = $true; backup = @{ environments = @('TEST'); custom = 1 } }
                hooks = @{ postDeployVerification = @('verify.ps1') }
            })
        ($ownership | Where-Object Path -eq 'deploymentAssurance').Status | Should -Be 'Managed'
        ($ownership | Where-Object Path -eq 'deploymentAssurance.backup.custom').Status | Should -Be 'Preserved'
        @(Get-SetupDeploymentHookStageName) | Should -Contain 'postDeployVerification'
        @(Get-AlmHookEntries -Config @{ hooks = @{ postDeployVerification = @(@{ path = 'verify.ps1'; skipWhenDataverseDisabled = $true }) } } -HookType 'postDeployVerification')[0].Path | Should -Be 'verify.ps1'
        $previousProfile = Get-Variable -Name SetupVersionProfile -Scope Script -ErrorAction SilentlyContinue
        try {
            $script:SetupVersionProfile = Resolve-AlmVersionProfile -Ref 'v1.37.1'
            @(Get-SetupDeploymentHookStageName) | Should -Not -Contain 'postDeployVerification'
            @(Get-SetupDeploymentHookStageName) | Should -Not -Contain 'preImport'
            @(Get-SetupDeploymentHookStageName) | Should -Not -Contain 'preSolutionImport'
            @(Get-SetupDeploymentHookStageName) | Should -Contain 'preDeploy'
            $legacyAfterUpgrade = @{ hooks = @{ afterUpgrade = @('hooks/after.ps1') } }
            @(Get-AlmUnsupportedConfigKey -Config $legacyAfterUpgrade -VersionProfile $script:SetupVersionProfile).Key | Should -Contain 'deploymentOrder'
            $script:SetupVersionProfile = Resolve-AlmVersionProfile -Ref 'current'
            @(Get-SetupDeploymentHookStageName) | Should -Contain 'postDeployVerification'
            @(Get-SetupDeploymentHookStageName) | Should -Contain 'preImport'
            @(Get-SetupDeploymentHookStageName) | Should -Contain 'postSolutionUpgrade'
            @(Get-AlmUnsupportedConfigKey -Config $legacyAfterUpgrade -VersionProfile $script:SetupVersionProfile).Count | Should -Be 0
        }
        finally {
            if ($null -ne $previousProfile) {
                Set-Variable -Name SetupVersionProfile -Scope Script -Value $previousProfile.Value
            }
            else {
                Remove-Variable -Name SetupVersionProfile -Scope Script -ErrorAction SilentlyContinue
            }
        }
    }
}
