BeforeAll {
    . (Join-Path (Split-Path $PSScriptRoot -Parent) 'pipelines/scripts/common.ps1')
    function terraform {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester replaces this command.')]
        param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
    }
}

Describe 'Terraform infrastructure deployment' {
    BeforeEach {
        $script:names = @(
            'AZURE_TENANT_ID', 'ARM_TENANT_ID', 'ARM_SUBSCRIPTION_ID', 'ARM_RESOURCE_GROUP',
            'ARM_LOCATION', 'ARM_MANAGEMENT_GROUP_ID', 'TF_VAR_alm_scope_type',
            'TF_VAR_alm_subscription_id', 'TF_VAR_alm_resource_group', 'TF_VAR_alm_location',
            'TF_VAR_alm_management_group_id', 'TF_VAR_example_config', 'TF_VAR_example_empty'
        )
        $script:originalEnvironment = @{}
        foreach ($name in $script:names) {
            $script:originalEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }
        $script:originalExitCode = $global:LASTEXITCODE
        $script:originalLocation = (Get-Location).Path
        $script:expectedEnvironment = @{
            AZURE_TENANT_ID = 'authenticated-tenant'
            ARM_TENANT_ID = 'previous-tenant'
            ARM_SUBSCRIPTION_ID = 'previous-subscription'
            ARM_RESOURCE_GROUP = 'previous-resource-group'
            ARM_LOCATION = 'previous-location'
            ARM_MANAGEMENT_GROUP_ID = 'previous-management-group'
            TF_VAR_alm_scope_type = 'previous-scope'
            TF_VAR_alm_subscription_id = $null
            TF_VAR_alm_resource_group = 'previous-tf-resource-group'
            TF_VAR_alm_location = $null
            TF_VAR_alm_management_group_id = 'previous-tf-management-group'
            TF_VAR_example_config = 'previous-parameter'
            TF_VAR_example_empty = ''
        }
        foreach ($name in $script:names) {
            if ($null -eq $script:expectedEnvironment[$name]) {
                Remove-Item -Path "Env:$name" -ErrorAction SilentlyContinue
            }
            else {
                [Environment]::SetEnvironmentVariable($name, $script:expectedEnvironment[$name], 'Process')
            }
        }
        # Older PowerShell/.NET versions remove an environment variable when set to an empty string.
        $script:emptyValue = [Environment]::GetEnvironmentVariable('TF_VAR_example_empty', 'Process')
        $script:expectedEnvironment.TF_VAR_example_empty = $script:emptyValue
        $script:modulePath = Join-Path $TestDrive 'terraform'
        New-Item -ItemType Directory -Path $script:modulePath -Force | Out-Null
        $script:module = [pscustomobject]@{
            Type = 'terraform'
            IsPath = $true
            Source = 'terraform'
            Scope = @{ type = 'subscription'; subscriptionId = 'example-subscription'; location = 'westus' }
            Parameters = [ordered]@{ example_config = 'example parameter'; example_empty = '' }
        }
        $script:calls = [System.Collections.Generic.List[object]]::new()
        $script:failureCommand = ''
        $script:failureMode = ''
        Mock terraform {
            param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
            $environment = @{}
            foreach ($name in $script:names) {
                $environment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
            }
            $script:calls.Add([pscustomobject]@{
                Arguments = @($Arguments)
                Location = (Get-Location).Path
                Environment = $environment
            })
            if ($Arguments[0] -eq $script:failureCommand) {
                if ($script:failureMode -eq 'throw') { throw 'Terraform CLI could not start' }
                $global:LASTEXITCODE = 23
            }
            else { $global:LASTEXITCODE = 0 }
        }
    }

    AfterEach {
        foreach ($name in $script:names) {
            if ($null -eq $script:originalEnvironment[$name]) {
                Remove-Item -Path "Env:$name" -ErrorAction SilentlyContinue
            }
            else {
                [Environment]::SetEnvironmentVariable($name, $script:originalEnvironment[$name], 'Process')
            }
        }
        $global:LASTEXITCODE = $script:originalExitCode
    }

    It 'passes <ScopeType> scope and parameters to init and apply and restores the environment' -TestCases @(
        @{
            ScopeType = 'resourceGroup'
            Scope = @{ type = 'resourceGroup'; subscriptionId = 'example-subscription'; resourceGroup = 'example-group' }
            Subscription = 'example-subscription'; ResourceGroup = 'example-group'; Location = ''; ManagementGroup = ''
        }
        @{
            ScopeType = 'subscription'
            Scope = @{ type = 'subscription'; subscriptionId = 'example-subscription'; location = 'westus' }
            Subscription = 'example-subscription'; ResourceGroup = ''; Location = 'westus'; ManagementGroup = ''
        }
        @{
            ScopeType = 'managementGroup'
            Scope = @{ type = 'managementGroup'; managementGroupId = 'example-management-group'; location = 'westus' }
            Subscription = ''; ResourceGroup = ''; Location = 'westus'; ManagementGroup = 'example-management-group'
        }
        @{
            ScopeType = 'tenant'
            Scope = @{ type = 'tenant'; location = 'westus' }
            Subscription = ''; ResourceGroup = ''; Location = 'westus'; ManagementGroup = ''
        }
    ) {
        param($ScopeType, $Scope, $Subscription, $ResourceGroup, $Location, $ManagementGroup)
        $script:module.Scope = $Scope
        Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module)

        $script:calls | Should -HaveCount 2
        $script:calls[0].Arguments | Should -Be @('init', '-input=false', '-upgrade=false')
        $script:calls[1].Arguments | Should -Be @('apply', '-input=false', '-auto-approve')
        foreach ($call in $script:calls) {
            $call.Location | Should -Be $script:modulePath
            $call.Environment.ARM_TENANT_ID | Should -Be 'authenticated-tenant'
            $call.Environment.ARM_SUBSCRIPTION_ID | Should -Be $(if ($Subscription) { $Subscription } else { $null })
            $call.Environment.TF_VAR_alm_scope_type | Should -Be $ScopeType
            $call.Environment.TF_VAR_alm_subscription_id | Should -Be $(if ($Subscription) { $Subscription } else { $script:emptyValue })
            $call.Environment.TF_VAR_alm_resource_group | Should -Be $(if ($ResourceGroup) { $ResourceGroup } else { $script:emptyValue })
            $call.Environment.TF_VAR_alm_location | Should -Be $(if ($Location) { $Location } else { $script:emptyValue })
            $call.Environment.TF_VAR_alm_management_group_id | Should -Be $(if ($ManagementGroup) { $ManagementGroup } else { $script:emptyValue })
            $call.Environment.TF_VAR_example_config | Should -Be 'example parameter'
            $call.Environment.TF_VAR_example_empty | Should -Be $script:emptyValue
            $call.Environment.ARM_RESOURCE_GROUP | Should -Be 'previous-resource-group'
            $call.Environment.ARM_LOCATION | Should -Be 'previous-location'
            $call.Environment.ARM_MANAGEMENT_GROUP_ID | Should -Be 'previous-management-group'
        }
        (Get-Location).Path | Should -Be $script:originalLocation
        foreach ($name in $script:names) {
            [Environment]::GetEnvironmentVariable($name, 'Process') | Should -Be $script:expectedEnvironment[$name] -Because "$name must be restored"
        }
    }

    It 'restores environment and location after <Command> <Mode>' -TestCases @(
        @{ Command = 'init'; Mode = 'failure'; Message = '*initialization failed with exit code 23*'; Count = 1 }
        @{ Command = 'apply'; Mode = 'failure'; Message = '*apply failed with exit code 23*'; Count = 2 }
        @{ Command = 'init'; Mode = 'throw'; Message = '*Terraform CLI could not start*'; Count = 1 }
        @{ Command = 'apply'; Mode = 'throw'; Message = '*Terraform CLI could not start*'; Count = 2 }
    ) {
        param($Command, $Mode, $Message, $Count)
        $script:failureCommand = $Command
        $script:failureMode = $Mode
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw $Message
        $script:calls | Should -HaveCount $Count
        $script:calls[-1].Arguments[0] | Should -Be $Command
        (Get-Location).Path | Should -Be $script:originalLocation
        foreach ($name in $script:names) {
            [Environment]::GetEnvironmentVariable($name, 'Process') | Should -Be $script:expectedEnvironment[$name] -Because "$name must be restored"
        }
    }
}
