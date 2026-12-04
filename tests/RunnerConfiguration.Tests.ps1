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
}
