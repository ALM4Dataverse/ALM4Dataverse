BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
}

Describe 'Runner configuration' {
    It 'inherits provider defaults and replaces them with a job override' {
        $configuration = @{
            GitHub = @{
                default = @{ runsOn = @('ubuntu-latest') }
                jobs = @{
                    deployment = @{ runsOn = @('self-hosted', 'linux') }
                }
            }
        }

        (Get-SetupEffectiveRunner -Provider GitHub -Scope build -Configuration $configuration).runsOn |
            Should -Be @('ubuntu-latest')
        (Get-SetupEffectiveRunner -Provider GitHub -Scope deployment -Configuration $configuration).runsOn |
            Should -Be @('self-hosted', 'linux')
    }

    It 'rejects conflicting Azure DevOps pool settings' {
        {
            Assert-SetupRunnerConfiguration -Configuration @{
                azDO = @{
                    default = @{
                        pool = @{
                            name = 'self-hosted'
                            vmImage = 'ubuntu-latest'
                        }
                    }
                }
            }
        } | Should -Throw '*cannot specify both name and vmImage*'
    }

    It 'rejects unknown job scopes' {
        {
            Assert-SetupRunnerConfiguration -Configuration @{
                GitHub = @{
                    jobs = @{
                        test = @{ runsOn = @('ubuntu-latest') }
                    }
                }
            }
        } | Should -Throw '*Unsupported runner scope*'
    }

    It 'retains the Azure hosted pool when no runner configuration is provided' {
        (Get-SetupEffectiveRunner -Provider azDO -Scope build -Configuration @{}).pool.vmImage |
            Should -Be 'windows-2022'
    }

    It 'quotes a single GitHub runner label' {
        Get-SetupGitHubRunsOnValue -Scope build -Configuration @{
            GitHub = @{ default = @{ runsOn = @('Linux: x64') } }
        } | Should -Be "runs-on: 'Linux: x64'"
    }

    It 'does not accept setup or release runner scopes' {
        {
            Get-SetupEffectiveRunner -Provider GitHub -Scope setup -Configuration @{}
        } | Should -Throw
    }

    It 'copies only supported provider configuration and rejects unsupported providers' {
        Get-SetupRunnerConfiguration -Configuration @{
            runner = @{
                GitHub = @{ default = @{ runsOn = @('ubuntu-latest') } }
            }
        } | Should -HaveCount 1

        {
            Get-SetupRunnerConfiguration -Configuration @{
                runner = @{ Other = @{} }
            }
        } | Should -Throw '*Unsupported runner provider*'
    }

    It 'returns an empty active configuration when no active variable is set' {
        Remove-Variable -Name SetupRunnerConfiguration -Scope Script -ErrorAction SilentlyContinue
        (Get-SetupActiveRunnerConfiguration).Count | Should -Be 0
    }

    It 'validates runner structure and label values' {
        foreach ($invalid in @(
                @{ GitHub = 'invalid' },
                @{ GitHub = @{ default = 'invalid' } },
                @{ GitHub = @{ jobs = @{ build = 'invalid' } } },
                @{ GitHub = @{ default = @{ runsOn = @() } } },
                @{ GitHub = @{ default = @{ runsOn = @(' ') } } },
                @{ azDO = @{ default = @{ pool = 'invalid' } } },
                @{ azDO = @{ default = @{ pool = @{} } } },
                @{ azDO = @{ default = @{ pool = @{ demands = @(' ') } } } }
            )) {
            { Assert-SetupRunnerConfiguration -Configuration $invalid } | Should -Throw
        }
    }

    It 'resolves containers and Azure demand overrides' {
        $configuration = @{
            azDO = @{
                default = @{
                    pool = @{ name = 'Hosted'; demands = @('one') }
                    container = @{ image = 'base' }
                }
                jobs = @{
                    export = @{
                        pool = @{ name = 'Hosted'; demands = @('two') }
                        container = @{ image = 'override' }
                    }
                }
            }
        }
        $effective = Get-SetupEffectiveRunner -Provider azDO -Scope export -Configuration $configuration
        $effective.pool.demands | Should -Be @('two')
        $effective.container.image | Should -Be 'override'
    }

    It 'summarizes provider defaults and overrides' {
        Get-SetupRunnerConfigurationSummary -Configuration @{} | Should -Be 'Provider defaults'
        Get-SetupRunnerConfigurationSummary -Configuration @{
            GitHub = @{ jobs = @{ build = @{}; export = @{} } }
        } | Should -Be 'GitHub configured; 2 job override(s)'
    }

    It 'renders multiple labels and optional container YAML' {
        Get-SetupGitHubRunsOnValue -Scope build -Configuration @{
            GitHub = @{ default = @{ runsOn = @('self-hosted', 'linux') } }
        } | Should -Be "runs-on: ['self-hosted', 'linux']"
        Get-SetupGitHubContainerYaml -Scope build -Configuration @{
            GitHub = @{ default = @{ container = @{ image = 'example/image:1' } } }
        } | Should -Be "container:`n            image: 'example/image:1'"
        Get-SetupGitHubContainerYaml -Scope build -Configuration @{
            GitHub = @{ default = @{ container = @{ image = '' } } }
        } | Should -Be ''
    }

    It 'edits a GitHub default while preserving the other provider' {
        $script:menuResponses = [System.Collections.Queue]::new()
        $script:menuResponses.Enqueue(0) # Keep current container image
        $script:menuResponses.Enqueue(4) # Done with overrides
        Mock Select-FromMenu { $script:menuResponses.Dequeue() }
        Mock Read-TextWithDefault { 'self-hosted, linux' }

        $result = Invoke-SetupRunnerConfigurationEditor -Provider GitHub -InitialConfiguration @{
            GitHub = @{ default = @{ runsOn = @('ubuntu-latest'); container = @{ image = 'old' } } }
            azDO = @{ default = @{ pool = @{ vmImage = 'windows-2022' } } }
        }

        $result.GitHub.default.runsOn | Should -Be @('self-hosted', 'linux')
        $result.GitHub.default.container.image | Should -Be 'old'
        $result.azDO.default.pool.vmImage | Should -Be 'windows-2022'
    }

    It 'edits an Azure hosted default and a self-hosted demand override' {
        $script:menuResponses = [System.Collections.Queue]::new()
        $script:menuResponses.Enqueue(0) # Hosted default
        $script:menuResponses.Enqueue(4) # Done with overrides
        Mock Select-FromMenu { $script:menuResponses.Dequeue() }
        $script:textResponses = [System.Collections.Queue]::new()
        $script:textResponses.Enqueue('ubuntu-22.04')
        $script:textResponses.Enqueue('example/image:1')
        Mock Read-TextWithDefault { $script:textResponses.Dequeue() }

        $result = Invoke-SetupRunnerConfigurationEditor -Provider azDO -InitialConfiguration @{}

        $result.azDO.default.pool.vmImage | Should -Be 'ubuntu-22.04'
        $result.azDO.default.container.image | Should -Be 'example/image:1'
    }

    It 'edits Azure self-hosted demands and removes a container' {
        $script:menuResponses = [System.Collections.Queue]::new()
        $script:menuResponses.Enqueue(1) # Self-hosted default
        $script:menuResponses.Enqueue(1) # Change demands
        $script:menuResponses.Enqueue(2) # Remove existing container
        $script:menuResponses.Enqueue(4) # Done with overrides
        Mock Select-FromMenu { $script:menuResponses.Dequeue() }
        $script:textResponses = [System.Collections.Queue]::new()
        $script:textResponses.Enqueue('pool')
        $script:textResponses.Enqueue('Agent.OS -equals Linux')
        Mock Read-TextWithDefault { $script:textResponses.Dequeue() }

        $result = Invoke-SetupRunnerConfigurationEditor -Provider azDO -InitialConfiguration @{
            azDO = @{
                default = @{
                    pool = @{ name = 'old'; demands = @('old') }
                    container = @{ image = 'old/image' }
                }
            }
        }

        $result.azDO.default.pool.name | Should -Be 'pool'
        $result.azDO.default.pool.demands | Should -Be @('Agent.OS -equals Linux')
        $result.azDO.default.container.image | Should -Be ''
    }
}

