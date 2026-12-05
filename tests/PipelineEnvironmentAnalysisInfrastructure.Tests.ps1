BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/environment-analysis/shared.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/environment-analysis/infrastructure.ps1')

    function az {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester replaces this command.')]
        param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
    }

    function bicep {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester replaces this command.')]
        param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
    }

    function terraform {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester replaces this command.')]
        param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
    }
}

Describe 'Read-only infrastructure analysis' {
    BeforeEach {
        $script:environmentNames = @(
            'TEST_ANALYSIS_SUBSCRIPTION', 'TEST_ANALYSIS_RESOURCE_GROUP', 'TEST_ANALYSIS_TENANT',
            'TEST_ANALYSIS_TERRAFORM_PARAMETER', 'AZURE_TENANT_ID', 'ARM_TENANT_ID', 'ARM_SUBSCRIPTION_ID',
            'ARM_RESOURCE_GROUP', 'ARM_LOCATION', 'ARM_MANAGEMENT_GROUP_ID',
            'TF_DATA_DIR', 'TF_VAR_alm_scope_type', 'TF_VAR_alm_subscription_id',
            'TF_VAR_alm_resource_group', 'TF_VAR_alm_location', 'TF_VAR_alm_management_group_id',
            'TF_VAR_example_name'
        )
        $script:originalEnvironment = @{}
        foreach ($name in $script:environmentNames) {
            $script:originalEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }
        $env:TEST_ANALYSIS_SUBSCRIPTION = 'analysis-subscription'
        $env:TEST_ANALYSIS_RESOURCE_GROUP = 'analysis-resource-group'
        $env:TEST_ANALYSIS_TENANT = 'analysis-tenant'
        $env:TEST_ANALYSIS_TERRAFORM_PARAMETER = 'private-terraform-parameter'
        $env:AZURE_TENANT_ID = 'analysis-tenant'
        $env:TF_DATA_DIR = 'prior-terraform-data'
        $global:LASTEXITCODE = 0
        $script:azCalls = [System.Collections.Generic.List[object]]::new()
        $script:terraformCalls = [System.Collections.Generic.List[object]]::new()
        $script:whatIfOutput = '{"changes":[{"changeType":"Modify","resourceId":"/subscriptions/analysis-subscription/resourceGroups/analysis-resource-group/providers/Microsoft.Storage/storageAccounts/example","before":{"secret":"private-plan-value"},"after":{"secret":"private-plan-value"}}]}'
        $script:terraformPlanExitCode = 2
        $script:terraformOutput = @(
            '{"type":"planned_change","change":{"resource":{"addr":"azurerm_resource_group.example"},"action":"update"}}'
            '{"type":"diagnostic","diagnostic":{"detail":"private-plan-value"}}'
        )

        Mock bicep {
            param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
            $null = $Arguments
            $global:LASTEXITCODE = 0
            '{"parameters":{},"resources":[]}'
        }
        Mock az {
            param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
            $script:azCalls.Add(@($Arguments))
            $global:LASTEXITCODE = 0
            $script:whatIfOutput
        }
        Mock terraform {
            param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
            $script:terraformCalls.Add([pscustomobject]@{
                    Arguments = @($Arguments)
                    DataDirectory = [Environment]::GetEnvironmentVariable('TF_DATA_DIR', 'Process')
                })
            if ($Arguments[0] -eq 'plan') {
                    $global:LASTEXITCODE = $script:terraformPlanExitCode
                $script:terraformOutput
            }
            else {
                $global:LASTEXITCODE = 0
            }
        }
    }

    AfterEach {
        foreach ($name in $script:environmentNames) {
            [Environment]::SetEnvironmentVariable($name, $script:originalEnvironment[$name], 'Process')
        }
        $global:LASTEXITCODE = 0
    }

    It 'runs Bicep What-If and reports resource actions without parameter payloads' {
        Set-Content -LiteralPath (Join-Path $TestDrive 'main.bicep') -Value '// mock'
        $config = @{
            modules = @(@{
                    name = 'storage'
                    type = 'bicep'
                    path = 'main.bicep'
                    scope = @{
                        type = 'resourceGroup'
                        subscriptionId = @{ env = 'TEST_ANALYSIS_SUBSCRIPTION' }
                        resourceGroup = @{ env = 'TEST_ANALYSIS_RESOURCE_GROUP' }
                    }
                })
        }

        $impact = Get-AnalysisInfrastructureImpact -Config $config -ArtifactsPath $TestDrive

        $impact.Status | Should -Be 'Assessed'
        $impact.Operations | Should -HaveCount 1
        $impact.Operations[0].Operation | Should -Be 'Update'
        $impact.Operations[0].Resource | Should -Match 'storageAccounts/example'
        $script:azCalls | Should -HaveCount 1
        $script:azCalls[0] | Should -Contain 'what-if'
        $script:azCalls[0] | Should -Contain 'ResourceIdOnly'
        $script:azCalls[0] | Should -Contain '--no-pretty-print'
        $script:azCalls[0] | Should -Not -Contain 'create'
        (ConvertTo-Json -InputObject $impact -Depth 10) | Should -Not -Match 'private-plan-value'
    }

    It 'marks ignored and ResourceIdOnly Deploy entries unassessed' {
        Set-Content -LiteralPath (Join-Path $TestDrive 'main.bicep') -Value '// mock'
        $script:whatIfOutput = '{"changes":[{"changeType":"Ignore","resourceId":"/subscriptions/test/resourceGroups/test/providers/Microsoft.Storage/storageAccounts/ignored"},{"changeType":"Deploy","resourceId":"/subscriptions/test/resourceGroups/test/providers/Microsoft.Storage/storageAccounts/uncertain"},{"changeType":"NoChange","resourceId":"/subscriptions/test/resourceGroups/test/providers/Microsoft.Storage/storageAccounts/unchanged"}]}'
        $config = @{
            modules = @(@{
                    name = 'storage'
                    type = 'bicep'
                    path = 'main.bicep'
                    scope = @{
                        type = 'resourceGroup'
                        subscriptionId = @{ env = 'TEST_ANALYSIS_SUBSCRIPTION' }
                        resourceGroup = @{ env = 'TEST_ANALYSIS_RESOURCE_GROUP' }
                    }
                })
        }

        $impact = Get-AnalysisInfrastructureImpact -Config $config -ArtifactsPath $TestDrive

        $impact.Status | Should -Be 'PartiallyAssessed'
        $impact.Operations | Should -HaveCount 2
        $impact.Operations.Operation | Should -Be @('Unassessed', 'Unassessed')
        $impact.Operations.Reason | Should -Not -BeNullOrEmpty
        $impact.UnsupportedItems | Should -HaveCount 1
    }

    It 'runs Terraform plan without applying and restores its temporary execution environment' {
        $terraformDirectory = Join-Path $TestDrive 'terraform'
        New-Item -ItemType Directory -Path $terraformDirectory -Force | Out-Null
        $config = @{
            modules = @(@{
                    name = 'network'
                    type = 'terraform'
                    path = 'terraform'
                    scope = @{
                        type = 'subscription'
                        subscriptionId = @{ env = 'TEST_ANALYSIS_SUBSCRIPTION' }
                        location = 'westus'
                    }
                    parameters = @{ example_name = 'TEST_ANALYSIS_TERRAFORM_PARAMETER' }
                })
        }

        $impact = Get-AnalysisInfrastructureImpact -Config $config -ArtifactsPath $TestDrive

        $impact.Status | Should -Be 'Assessed'
        $impact.Operations | Should -HaveCount 1
        $impact.Operations[0].Operation | Should -Be 'Update'
        $impact.Operations[0].Resource | Should -Be 'azurerm_resource_group.example'
        $script:terraformCalls | Should -HaveCount 2
        $script:terraformCalls[0].Arguments | Should -Contain '-lockfile=readonly'
        $script:terraformCalls[1].Arguments | Should -Contain '-detailed-exitcode'
        $script:terraformCalls[1].Arguments | Should -Contain '-json'
        $script:terraformCalls[1].Arguments | Should -Contain '-lock-timeout=0s'
        $script:terraformCalls[1].Arguments[0] | Should -Be 'plan'
        $script:terraformCalls.Arguments | ForEach-Object { $_ | Should -Not -Contain 'apply' }
        $script:terraformCalls[1].DataDirectory | Should -Not -Be 'prior-terraform-data'
        Test-Path -LiteralPath $script:terraformCalls[1].DataDirectory | Should -BeFalse
        [Environment]::GetEnvironmentVariable('TF_DATA_DIR', 'Process') | Should -Be 'prior-terraform-data'
        $global:LASTEXITCODE | Should -Be 0
        (ConvertTo-Json -InputObject $impact -Depth 10) | Should -Not -Match 'private-plan-value|private-terraform-parameter'
    }

    It 'clears a handled Terraform plan failure after reporting the module as unassessed' {
        $terraformDirectory = Join-Path $TestDrive 'terraform'
        New-Item -ItemType Directory -Path $terraformDirectory -Force | Out-Null
        $script:terraformPlanExitCode = 23
        $config = @{
            modules = @(@{
                    name = 'network'
                    type = 'terraform'
                    path = 'terraform'
                    scope = @{ type = 'subscription'; subscriptionId = @{ env = 'TEST_ANALYSIS_SUBSCRIPTION' }; location = 'westus' }
                })
        }

        $impact = Get-AnalysisInfrastructureImpact -Config $config -ArtifactsPath $TestDrive

        $impact.Modules[0].Status | Should -Be 'Unassessed'
        $impact.Operations[0].Operation | Should -Be 'Unassessed'
        $global:LASTEXITCODE | Should -Be 0
    }

    It 'marks an unknown Terraform action as unassessed rather than omitting it' {
        $script:terraformOutput = @('{"type":"planned_change","change":{"resource":{"addr":"example.resource"},"action":"future_action"}}')
        $plan = [pscustomobject]@{ Type = 'terraform'; ExitCode = 2; Output = $script:terraformOutput }

        $operations = @(ConvertFrom-AnalysisTerraformPlan -Output $plan.Output)

        $operations | Should -HaveCount 1
        $operations[0].Operation | Should -Be 'Unassessed'
        $operations[0].Reason | Should -Not -BeNullOrEmpty
    }
}
