BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    . (Join-Path $repoRoot 'tests/helpers/SetupTestHelpers.ps1')
    function Get-DataverseEnvironment {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($AccessToken)
    }
    function Get-VSTeamServiceEndpoint {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($ProjectName)
    }
    function Add-VSTeamVariableGroup {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($ProjectName, $Name, $Type, $Variables, $Description)
    }
    function Update-VSTeamVariableGroup {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fallback always throws and cannot mutate provider state.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($ProjectName, $Id, $Name, $Type, $Variables, $Description)
    }
    function Initialize-AzDoVariableGroupExclusiveLock {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($Organization, $Project, $VariableGroupId, $VariableGroupName)
    }
    function Get-VSTeamBuildDefinition {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($ProjectName, $Id)
    }
    # Nonempty fallbacks make an unmocked provider mutation fail rather than call an installed
    # module; removal retains its ShouldProcess boundary for mutation-guard cases.
    function Invoke-VSTeamRequest {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Method', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Resource', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Body', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ContentType', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Version', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Area', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Id', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'QueryString', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($Method, $Resource, $Body, $ContentType, $Version, $Area, $ProjectName, $Id, $QueryString)
        throw 'Unexpected live provider request.'
    }
    function Add-VSTeamServiceEndpoint {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'EndpointName', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'EndpointType', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Object', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($ProjectName, $EndpointName, $EndpointType, $Object)
        throw 'Unexpected live endpoint creation.'
    }
    function Remove-VSTeamServiceEndpoint {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Force', Justification = 'Pester mock command parameter.')]
        [CmdletBinding(SupportsShouldProcess = $true)]
        param($ProjectName, $Id, [switch]$Force)
        if ($PSCmdlet.ShouldProcess($Id, 'Remove service endpoint')) { throw 'Unexpected live endpoint deletion.' }
    }
}

Describe 'Setup provider source aggregators' {
    It 'loads the Azure DevOps helper modules into the caller scope' {
        $loaded = & {
            . (Join-Path $repoRoot 'setup/setup-azdo.ps1')
            [bool](Get-Command -Name Get-AzDoCallerSecretVariableBlock -ErrorAction SilentlyContinue)
        }

        $loaded | Should -BeTrue
    }

    It 'loads the GitHub helper modules into the caller scope' {
        $loaded = & {
            . (Join-Path $repoRoot 'setup/setup-github.ps1')
            [bool](Get-Command -Name Get-GitHubAccessibleRepository -ErrorAction SilentlyContinue)
        }

        $loaded | Should -BeTrue
    }

    It 'loads the GitLab helper modules into the caller scope' {
        $loaded = & {
            . (Join-Path $repoRoot 'setup/setup-gitlab.ps1')
            [bool](Get-Command -Name Get-GitLabAccessibleRepository -ErrorAction SilentlyContinue)
        }

        $loaded | Should -BeTrue
    }
}

Describe 'Setup bootstrap source aggregators' {
    It 'loads Azure DevOps bootstrap helpers into the caller scope' {
        $loaded = & {
            . (Join-Path $repoRoot 'setup/setup-azdo-bootstrap.ps1')
            [bool](Get-Command -Name Install-PortableGit -ErrorAction SilentlyContinue)
        }

        $loaded | Should -BeTrue
    }

    It 'loads GitHub bootstrap helpers into the caller scope' {
        $loaded = & {
            . (Join-Path $repoRoot 'setup/setup-github-bootstrap.ps1')
            [bool](Get-Command -Name Install-PortableGitHubCli -ErrorAction SilentlyContinue)
        }

        $loaded | Should -BeTrue
    }

    It 'loads GitLab bootstrap helpers into the caller scope' {
        $loaded = & {
            . (Join-Path $repoRoot 'setup/setup-gitlab-bootstrap.ps1')
            [bool](Get-Command -Name Install-PortableGit -ErrorAction SilentlyContinue)
        }

        $loaded | Should -BeTrue
    }
}

Describe 'Portable Git bootstrap' -ForEach @(
    @{ ScriptPath = 'setup/azdo/bootstrap.ps1' }
    @{ ScriptPath = 'setup/gitlab/bootstrap.ps1' }
) {
    BeforeAll {
        $script:portableGitInfo = Get-PortableGitBootstrapInfo
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot $ScriptPath), [ref]$tokens, [ref]$parseErrors)
        $definition = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Install-PortableGit'
        }, $false)
        Set-Item -Path 'Function:Install-PortableGit' -Value $definition.Body.GetScriptBlock()
    }

    It 'uses system Git without downloading a Windows executable on non-Windows systems' -Skip:([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) {
        $script:systemGitCommand = [pscustomobject]@{ Source = Join-Path $TestDrive 'usr/bin/git' }
        Mock Get-Command { $script:systemGitCommand }
        Mock Invoke-WebRequest { throw 'Unexpected Windows Git download.' }
        Mock Start-Process { throw 'Unexpected Windows Git extraction.' }

        $gitBinDirectory = Install-PortableGit -Destination $TestDrive

        $gitBinDirectory | Should -Be (Split-Path -Parent $script:systemGitCommand.Source)
        Should -Invoke Get-Command -Times 1 -Exactly
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'reuses a cached portable Windows Git installation whose version marker matches the pin' {
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $destination | Out-Null
        $gitDirectory = Join-Path $destination 'Git'
        $expectedGitBinDirectory = Join-Path $gitDirectory 'bin'
        New-Item -ItemType Directory -Path $expectedGitBinDirectory -Force | Out-Null
        New-Item -ItemType File -Path (Join-Path $expectedGitBinDirectory 'git.exe') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $gitDirectory '.alm4dataverse-version') -Value $script:portableGitInfo.Version -NoNewline
        Mock Invoke-WebRequest { throw 'Unexpected Windows Git download.' }

        $gitBinDirectory = Install-PortableGit -Destination $destination -Platform ([System.PlatformID]::Win32NT)

        $gitBinDirectory | Should -Be $expectedGitBinDirectory
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'replaces a portable Windows Git cache whose version marker differs from the pin' {
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $destination | Out-Null
        $gitDirectory = Join-Path $destination 'Git'
        $expectedGitBinDirectory = Join-Path $gitDirectory 'bin'
        New-Item -ItemType Directory -Path $expectedGitBinDirectory -Force | Out-Null
        New-Item -ItemType File -Path (Join-Path $expectedGitBinDirectory 'git.exe') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $gitDirectory '.alm4dataverse-version') -Value '0.0.0-old' -NoNewline
        Mock Invoke-WebRequest {
            Set-Content -LiteralPath $OutFile -Value 'installer'
        }
        Mock Get-FileHash { [pscustomobject]@{ Hash = $script:portableGitInfo.Sha256 } }
        Mock Start-Process {
            $gitBinDirectory = Join-Path (Join-Path (Split-Path -Parent $FilePath) 'Git') 'bin'
            New-Item -ItemType Directory -Path $gitBinDirectory -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $gitBinDirectory 'git.exe') -Force | Out-Null
            [pscustomobject]@{ ExitCode = 0 }
        }

        $gitBinDirectory = Install-PortableGit -Destination $destination -Platform ([System.PlatformID]::Win32NT)

        $gitBinDirectory | Should -Be $expectedGitBinDirectory
        (Get-Content -LiteralPath (Join-Path $gitDirectory '.alm4dataverse-version') -Raw) | Should -Be $script:portableGitInfo.Version
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly
    }

    It 'replaces a portable Windows Git cache without the current version marker' {
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $destination | Out-Null
        $gitDirectory = Join-Path $destination 'Git'
        $expectedGitBinDirectory = Join-Path $gitDirectory 'bin'
        New-Item -ItemType Directory -Path $expectedGitBinDirectory -Force | Out-Null
        New-Item -ItemType File -Path (Join-Path $expectedGitBinDirectory 'git.exe') -Force | Out-Null
        Mock Invoke-WebRequest {
            Set-Content -LiteralPath $OutFile -Value 'installer'
        }
        Mock Get-FileHash { [pscustomobject]@{ Hash = $script:portableGitInfo.Sha256 } }
        Mock Start-Process {
            $gitBinDirectory = Join-Path (Join-Path (Split-Path -Parent $FilePath) 'Git') 'bin'
            New-Item -ItemType Directory -Path $gitBinDirectory -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $gitBinDirectory 'git.exe') -Force | Out-Null
            [pscustomobject]@{ ExitCode = 0 }
        }

        $gitBinDirectory = Install-PortableGit -Destination $destination -Platform ([System.PlatformID]::Win32NT)

        $gitBinDirectory | Should -Be $expectedGitBinDirectory
        (Get-Content -LiteralPath (Join-Path $gitDirectory '.alm4dataverse-version') -Raw) | Should -Be $script:portableGitInfo.Version
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly
    }

    It 'downloads, verifies and extracts pinned Windows Git when it is not cached' {
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $destination | Out-Null
        $expectedGitBinDirectory = Join-Path (Join-Path $destination 'Git') 'bin'
        $script:gitDownloadUri = $null
        Mock Invoke-WebRequest {
            $script:gitDownloadUri = $Uri
            Set-Content -LiteralPath $OutFile -Value 'installer'
        }
        Mock Get-FileHash {
            [pscustomobject]@{ Hash = $script:portableGitInfo.Sha256 }
        }
        Mock Start-Process {
            $gitBinDirectory = Join-Path (Join-Path (Split-Path -Parent $FilePath) 'Git') 'bin'
            New-Item -ItemType Directory -Path $gitBinDirectory -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $gitBinDirectory 'git.exe') -Force | Out-Null
            [pscustomobject]@{ ExitCode = 0 }
        }

        $gitBinDirectory = Install-PortableGit -Destination $destination -Platform ([System.PlatformID]::Win32NT)

        $gitBinDirectory | Should -Be $expectedGitBinDirectory
        $script:gitDownloadUri | Should -Be $script:portableGitInfo.Url
        $script:gitDownloadUri | Should -Match '/releases/download/v2\.56\.1\.windows\.2/'
        Test-Path (Join-Path $destination 'PortableGit.exe') | Should -BeFalse
        (Get-Content -LiteralPath (Join-Path (Join-Path $destination 'Git') '.alm4dataverse-version') -Raw) | Should -Be $script:portableGitInfo.Version
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        Should -Invoke Get-FileHash -Times 1 -Exactly
        Should -Invoke Start-Process -Times 1 -Exactly
    }

    It 'rejects a Windows Git installer whose SHA-256 digest differs from the pin and preserves an existing cache' {
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $destination | Out-Null
        $gitDirectory = Join-Path $destination 'Git'
        $gitBinDirectory = Join-Path $gitDirectory 'bin'
        New-Item -ItemType Directory -Path $gitBinDirectory -Force | Out-Null
        New-Item -ItemType File -Path (Join-Path $gitBinDirectory 'git.exe') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $gitDirectory '.alm4dataverse-version') -Value '0.0.0-old' -NoNewline
        Mock Invoke-WebRequest {
            Set-Content -LiteralPath $OutFile -Value 'tampered-installer'
        }
        Mock Get-FileHash { [pscustomobject]@{ Hash = '0000000000000000000000000000000000000000000000000000000000000000' } }
        Mock Start-Process { throw 'Unexpected Windows Git extraction.' }

        { Install-PortableGit -Destination $destination -Platform ([System.PlatformID]::Win32NT) } |
            Should -Throw '*Portable Git*SHA-256 checksum verification*'
        Should -Invoke Get-FileHash -Times 1 -Exactly
        Should -Invoke Start-Process -Times 0 -Exactly
        Test-Path (Join-Path $destination 'PortableGit.exe') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $gitBinDirectory 'git.exe') -PathType Leaf | Should -BeTrue
        (Get-Content -LiteralPath (Join-Path $gitDirectory '.alm4dataverse-version') -Raw) | Should -Be '0.0.0-old'
    }

    It 'reports a missing Windows Git installer after download' {
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $destination | Out-Null
        Mock Invoke-WebRequest {}
        Mock Get-FileHash { throw 'Unexpected hash of a missing installer.' }
        Mock Start-Process { throw 'Unexpected Windows Git extraction.' }

        { Install-PortableGit -Destination $destination -Platform ([System.PlatformID]::Win32NT) } |
            Should -Throw '*Failed to download Git installer*'
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        Should -Invoke Get-FileHash -Times 0 -Exactly
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'fails with an install instruction when system Git is unavailable on non-Windows systems' -Skip:([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) {
        Mock Get-Command { $null }
        Mock Invoke-WebRequest { throw 'Unexpected Windows Git download.' }

        { Install-PortableGit -Destination $TestDrive } |
            Should -Throw '*Git must be installed and available on PATH*'
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }
}

Describe 'GitHub CLI bootstrap' {
    BeforeAll {
        $repoRoot = Split-Path $PSScriptRoot -Parent
        . (Join-Path $repoRoot 'setup/setup-common.ps1')
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'setup/github/bootstrap.ps1'), [ref]$tokens, [ref]$parseErrors)
        $definition = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Install-PortableGitHubCli'
        }, $false)
        Set-Item -Path 'Function:Install-PortableGitHubCli' -Value $definition.Body.GetScriptBlock()
    }

    BeforeEach {
        $script:savedProcessorArchitecture = $env:PROCESSOR_ARCHITECTURE
        $env:PROCESSOR_ARCHITECTURE = 'AMD64'
    }

    AfterEach {
        $env:PROCESSOR_ARCHITECTURE = $script:savedProcessorArchitecture
    }

    It 'uses the system GitHub CLI on non-Windows systems' {
        $script:systemGhCommand = [pscustomobject]@{ Source = Join-Path $TestDrive 'usr/bin/gh' }
        Mock Get-Command { $script:systemGhCommand }
        Mock Invoke-RestMethod { throw 'Unexpected GitHub CLI release request.' }
        Mock Invoke-WebRequest { throw 'Unexpected GitHub CLI archive download.' }

        $binDirectory = Install-PortableGitHubCli -Destination $TestDrive -Platform ([System.PlatformID]::Unix)

        $binDirectory | Should -Be (Split-Path -Parent $script:systemGhCommand.Source)
        Should -Invoke Get-Command -Times 1 -Exactly
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'fails with an install instruction when the system GitHub CLI is missing on non-Windows systems' {
        Mock Get-Command { $null }
        Mock Invoke-RestMethod { throw 'Unexpected GitHub CLI release request.' }

        { Install-PortableGitHubCli -Destination $TestDrive -Platform ([System.PlatformID]::Unix) } |
            Should -Throw '*GitHub CLI (gh) must be installed and available on PATH*'
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }

    It 'reuses a cached GitHub CLI executable whose version marker matches the pin' {
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $destination | Out-Null
        $installDirectory = Join-Path $destination 'GitHubCLI'
        $expectedBinDirectory = Join-Path $installDirectory 'bin'
        New-Item -ItemType Directory -Path $expectedBinDirectory -Force | Out-Null
        New-Item -ItemType File -Path (Join-Path $expectedBinDirectory 'gh.exe') -Force | Out-Null
        $expectedInfo = Get-GitHubCliBootstrapInfo -Architecture 'amd64'
        Set-Content -LiteralPath (Join-Path $installDirectory '.alm4dataverse-version') -Value "$($expectedInfo.Version)-amd64" -NoNewline
        Mock Invoke-WebRequest { throw 'Unexpected GitHub CLI archive download.' }

        Install-PortableGitHubCli -Destination $destination -Platform ([System.PlatformID]::Win32NT) |
            Should -Be $expectedBinDirectory
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'replaces a cached GitHub CLI executable whose marker records another architecture' {
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $destination | Out-Null
        $installDirectory = Join-Path $destination 'GitHubCLI'
        $expectedBinDirectory = Join-Path $installDirectory 'bin'
        New-Item -ItemType Directory -Path $expectedBinDirectory -Force | Out-Null
        New-Item -ItemType File -Path (Join-Path $expectedBinDirectory 'gh.exe') -Force | Out-Null
        $expectedInfo = Get-GitHubCliBootstrapInfo -Architecture 'amd64'
        Set-Content -LiteralPath (Join-Path $installDirectory '.alm4dataverse-version') -Value "$($expectedInfo.Version)-arm64" -NoNewline
        Mock Invoke-WebRequest {
            Set-Content -LiteralPath $OutFile -Value 'archive'
        }
        Mock Get-FileHash { [pscustomobject]@{ Hash = $expectedInfo.Sha256 } }
        Mock Expand-SetupConsoleArchive {
            $binDirectory = Join-Path $DestinationPath 'bin'
            New-Item -ItemType Directory -Path $binDirectory -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $binDirectory 'gh.exe') -Force | Out-Null
        }

        Install-PortableGitHubCli -Destination $destination -Platform ([System.PlatformID]::Win32NT) |
            Should -Be $expectedBinDirectory
        (Get-Content -LiteralPath (Join-Path $installDirectory '.alm4dataverse-version') -Raw) | Should -Be "$($expectedInfo.Version)-amd64"
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly
    }

    It 'downloads the pinned GitHub CLI archive for <Architecture> and removes it after extraction' -ForEach @(
        @{ ProcessorArchitecture = 'AMD64'; Architecture = 'amd64' }
        @{ ProcessorArchitecture = 'ARM64'; Architecture = 'arm64' }
        @{ ProcessorArchitecture = 'x86'; Architecture = '386' }
    ) {
        $env:PROCESSOR_ARCHITECTURE = $ProcessorArchitecture
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $destination | Out-Null
        $installDirectory = Join-Path $destination 'GitHubCLI'
        $expectedBinDirectory = Join-Path $installDirectory 'bin'
        New-Item -ItemType Directory -Path $installDirectory -Force | Out-Null
        $expectedInfo = Get-GitHubCliBootstrapInfo -Architecture $Architecture
        $script:ghDownloadUri = $null
        Mock Invoke-RestMethod { throw 'Unexpected floating GitHub CLI release request.' }
        Mock Invoke-WebRequest {
            $script:ghDownloadUri = $Uri
            Set-Content -LiteralPath $OutFile -Value 'archive'
        }
        Mock Get-FileHash { [pscustomobject]@{ Hash = $expectedInfo.Sha256 } }
        Mock Expand-SetupConsoleArchive {
            $binDirectory = Join-Path $DestinationPath 'bin'
            New-Item -ItemType Directory -Path $binDirectory -Force | Out-Null
            New-Item -ItemType File -Path (Join-Path $binDirectory 'gh.exe') -Force | Out-Null
        }

        $binDirectory = Install-PortableGitHubCli -Destination $destination -Platform ([System.PlatformID]::Win32NT)

        $binDirectory | Should -Be $expectedBinDirectory
        $script:ghDownloadUri | Should -Be $expectedInfo.Url
        $script:ghDownloadUri | Should -Match "/releases/download/v2\.108\.0/gh_2\.108\.0_windows_$Architecture\.zip$"
        Test-Path (Join-Path $destination 'GitHubCLI.zip') | Should -BeFalse
        (Get-Content -LiteralPath (Join-Path $installDirectory '.alm4dataverse-version') -Raw) | Should -Be "$($expectedInfo.Version)-$Architecture"
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        Should -Invoke Get-FileHash -Times 1 -Exactly
        Should -Invoke Expand-SetupConsoleArchive -Times 1 -Exactly
    }

    It 'rejects a GitHub CLI archive whose SHA-256 digest differs from the pin' {
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $destination | Out-Null
        Mock Invoke-WebRequest {
            Set-Content -LiteralPath $OutFile -Value 'tampered-archive'
        }
        Mock Get-FileHash { [pscustomobject]@{ Hash = '0000000000000000000000000000000000000000000000000000000000000000' } }
        Mock Expand-SetupConsoleArchive { throw 'Unexpected GitHub CLI archive extraction.' }

        { Install-PortableGitHubCli -Destination $destination -Platform ([System.PlatformID]::Win32NT) } |
            Should -Throw '*GitHub CLI*SHA-256 checksum verification*'
        Should -Invoke Get-FileHash -Times 1 -Exactly
        Should -Invoke Expand-SetupConsoleArchive -Times 0 -Exactly
        Test-Path (Join-Path $destination 'GitHubCLI.zip') | Should -BeFalse
    }

    It 'fails when the GitHub CLI archive download creates no file' {
        $destination = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $destination | Out-Null
        Mock Invoke-WebRequest {}
        Mock Get-FileHash { throw 'Unexpected hash of a missing archive.' }
        Mock Expand-SetupConsoleArchive { throw 'Unexpected GitHub CLI archive extraction.' }

        { Install-PortableGitHubCli -Destination $destination -Platform ([System.PlatformID]::Win32NT) } |
            Should -Throw '*Failed to download GitHub CLI archive*'
        Should -Invoke Get-FileHash -Times 0 -Exactly
        Should -Invoke Expand-SetupConsoleArchive -Times 0 -Exactly
    }

    It 'rejects unsupported processor architectures' {
        $env:PROCESSOR_ARCHITECTURE = 'UNSUPPORTED'
        Mock Invoke-WebRequest { throw 'Unexpected GitHub CLI archive download.' }

        { Install-PortableGitHubCli -Destination $TestDrive -Platform ([System.PlatformID]::Win32NT) } |
            Should -Throw '*Unsupported processor architecture*'
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }
}

Describe 'Dataverse setup authentication callbacks in <ScriptName>' -ForEach @(
    @{ ScriptName = 'setup-azdo.ps1' }
    @{ ScriptName = 'setup-github.ps1' }
) {
    BeforeEach {
        $script:savedProviderTenant = Get-Variable -Name TenantId -Scope Global -ErrorAction SilentlyContinue
        Set-Variable -Name TenantId -Scope Global -Value 'example.com'
        $script:providerTrace = [System.Collections.Generic.List[string]]::new()
        $script:providerCallbackToken = $null
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint $ScriptName
        # Import only the function under test, not the installer's interactive entry point.
        $definition = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-DataverseEnvironmentCatalog'
        }, $false)
        Set-Item -Path Function:Get-DataverseEnvironmentCatalog -Value $definition.Body.GetScriptBlock()
        Mock Get-Variable { $null } -ParameterFilter { $Name -eq 'dataverseEnvironmentCatalog' -and $Scope -eq 'Script' }
        Mock Get-AuthToken {
            $script:providerTrace.Add('authentication') | Out-Null
            [pscustomobject]@{ AccessToken = 'fake-token' }
        }
        Mock Get-DataverseEnvironment {
            $script:providerTrace.Add('discovery') | Out-Null
            $script:providerCallbackToken = & $AccessToken 'https://globaldisco.crm.dynamics.com/'
            [pscustomobject]@{ FriendlyName = 'Test Environment' }
        }
    }

    AfterEach {
        if ($null -ne $script:savedProviderTenant) {
            Set-Variable -Name TenantId -Scope Global -Value $script:savedProviderTenant.Value
        }
        else {
            Remove-Variable -Name TenantId -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It 'acquires the discovery token before invoking the provider callback' {
        $parameters = @{ ForceRefresh = $true }
        if ((Get-Command Get-DataverseEnvironmentCatalog).Parameters.ContainsKey('TenantId')) { $parameters.TenantId = 'example.com' }
        Get-DataverseEnvironmentCatalog @parameters | Out-Null
        $script:providerTrace.ToArray() | Should -Be @('authentication', 'discovery')
        $script:providerCallbackToken | Should -Be 'fake-token'
        Should -Invoke Get-AuthToken -Times 1 -Exactly -ParameterFilter { $ResourceUrl -eq 'https://globaldisco.crm.dynamics.com' }
    }

    It 'rejects a callback resource that does not match the pre-acquired discovery token' {
        Mock Get-DataverseEnvironment {
            & $AccessToken 'https://resource.example.com' | Out-Null
            [pscustomobject]@{ FriendlyName = 'Test Environment' }
        }
        $parameters = @{ ForceRefresh = $true }
        if ((Get-Command Get-DataverseEnvironmentCatalog).Parameters.ContainsKey('TenantId')) { $parameters.TenantId = 'example.com' }
        { Get-DataverseEnvironmentCatalog @parameters } | Should -Throw '*unexpected resource*'
    }

    It 'propagates authentication failure instead of returning a successful environment list' {
        Mock Get-AuthToken { throw 'Authentication denied' }
        $parameters = @{ ForceRefresh = $true }
        if ((Get-Command Get-DataverseEnvironmentCatalog).Parameters.ContainsKey('TenantId')) { $parameters.TenantId = 'example.com' }
        { Get-DataverseEnvironmentCatalog @parameters } | Should -Throw '*Authentication denied*'
        Should -Invoke Get-DataverseEnvironment -Times 0 -Exactly
    }
}

Describe 'Azure DevOps lookup failure handling' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-azdo.ps1'
        foreach ($name in @('Get-PowerPlatformSCCredential', 'Get-AzDoVariableGroupByName', 'Get-AzDoVariableGroupVariable', 'Initialize-AzDoVariableGroup', 'Initialize-AzDoDataverseRuntimeValueState', 'Update-AzDoVariableGroup')) {
            $definition = $ast.Find({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
            }, $false)
            Set-Item -Path "Function:$name" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        Mock Get-VSTeamServiceEndpoint { throw 'Service connection lookup denied' }
        Mock Add-VSTeamVariableGroup { [pscustomobject]@{ id = 7 } }
        Mock Update-VSTeamVariableGroup { throw 'Unexpected VSTeam typed variable group update.' }
        Mock Initialize-AzDoVariableGroupExclusiveLock {}
        Mock Select-FromMenu { throw 'Unexpected interactive selection' }
    }

    It 'does not start credential provisioning after a failed service connection lookup' {
        { Get-PowerPlatformSCCredential -ProjectName project -EnvironmentName TEST } | Should -Throw '*Service connection lookup denied*'
        Should -Invoke Select-FromMenu -Times 0 -Exactly
    }

    It 'reuses a readable service connection when Graph token acquisition requires admin consent' {
        $script:ALM4DataverseRef = 'stable'
        Mock Get-VSTeamServiceEndpoint {
            [pscustomobject]@{
                name = 'TEST'
                authorization = [pscustomobject]@{
                    scheme = 'WorkloadIdentityFederation'
                    parameters = [pscustomobject]@{
                        applicationId = 'application-client'
                        tenantId = 'tenant.example.invalid'
                    }
                }
            }
        }
        Mock Get-AuthToken {
            throw 'AADSTS65001: The user or administrator has not consented to use the application.'
        }
        Mock Select-FromMenu { 0 }

        $result = Get-PowerPlatformSCCredential `
            -ProjectName project `
            -EnvironmentName TEST `
            -TenantId 'tenant.example.invalid'

        $result.ApplicationId | Should -Be 'application-client'
        $result.IsExistingServiceConnection | Should -BeTrue
        $result.AuthType | Should -Be 'WIF'
        Should -Invoke Select-FromMenu -Times 1 -Exactly
    }

    It 'does not create a variable group after an unclassified lookup failure' {
        Mock Invoke-VSTeamRequest { throw 'Variable group lookup denied' } -ParameterFilter {
            $Area -eq 'distributedtask' -and $Resource -eq 'variablegroups'
        }
        { Initialize-AzDoVariableGroup -Organization org -Project project  -GroupName Environment-TEST -Variables @{} -RequireDeploymentApproval $false } | Should -Throw '*Variable group lookup denied*'
        Should -Invoke Add-VSTeamVariableGroup -Times 0 -Exactly
        Should -Invoke Invoke-VSTeamRequest -Times 0 -Exactly -ParameterFilter { $Method -eq 'POST' }
    }

    It 'does not treat HTTP permission failure as a missing variable group' {
        Mock Invoke-VSTeamRequest {
            throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Permission denied', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Forbidden))
        } -ParameterFilter {
            $Area -eq 'distributedtask' -and $Resource -eq 'variablegroups'
        }
        { Initialize-AzDoVariableGroup -Organization org -Project project  -GroupName Environment-TEST -Variables @{} -RequireDeploymentApproval $false } | Should -Throw '*Permission denied*'
        Should -Invoke Add-VSTeamVariableGroup -Times 0 -Exactly
        Should -Invoke Invoke-VSTeamRequest -Times 0 -Exactly -ParameterFilter { $Method -eq 'POST' }
    }

    It 'creates a variable group only after a confirmed missing resource' {
        $script:variableGroupGetCount = 0
        $script:variableGroupCreateBody = $null
        Mock Invoke-VSTeamRequest {
            if ($Method -eq 'GET') {
                $script:variableGroupGetCount++
                if ($script:variableGroupGetCount -eq 1) {
                    throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Not found', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound))
                }

                return [pscustomobject]@{
                    value = @([pscustomobject]@{
                        id = 7
                        variables = [pscustomobject]@{}
                    })
                }
            }

            if ($Method -eq 'POST') {
                $script:variableGroupCreateBody = $Body
                return [pscustomobject]@{ id = 7 }
            }
        } -ParameterFilter {
            $Area -eq 'distributedtask' -and $Resource -eq 'variablegroups'
        }
        $result = Initialize-AzDoVariableGroup -Organization org -Project project  -GroupName Environment-TEST -Variables @{} -RequireDeploymentApproval $false
        $result.id | Should -Be 7
        $createPayload = $script:variableGroupCreateBody | ConvertFrom-Json -AsHashtable
        $createPayload.name | Should -Be Environment-TEST
        $createPayload.type | Should -Be Vsts
        Should -Invoke Invoke-VSTeamRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'POST' -and
            $Area -eq 'distributedtask' -and
            $Resource -eq 'variablegroups' -and
            $Version -eq '5.1-preview.1' -and
            $ContentType -eq 'application/json'
        }
        Should -Invoke Add-VSTeamVariableGroup -Times 0 -Exactly
    }

    It 'updates variable groups through raw REST without VSTeam user decoration' {
        $script:variableGroupUpdateBody = $null
        Mock Invoke-VSTeamRequest {
            if ($Method -eq 'GET') {
                return [pscustomobject]@{
                    value = @([pscustomobject]@{
                        id = 7
                        description = 'existing group'
                        createdBy = $null
                        modifiedBy = $null
                        variables = [pscustomobject]@{
                            Keep = [pscustomobject]@{ value = $null; isSecret = $true }
                            Replace = [pscustomobject]@{ value = 'old' }
                            DeleteMe = [pscustomobject]@{ value = 'old-value' }
                            DeleteSecret = [pscustomobject]@{ value = $null; isSecret = $true }
                        }
                    })
                }
            }

            if ($Method -eq 'PUT') {
                $script:variableGroupUpdateBody = $Body
                return [pscustomobject]@{}
            }
        } -ParameterFilter {
            $Area -eq 'distributedtask' -and $Resource -eq 'variablegroups'
        }

        $result = Update-AzDoVariableGroup -ProjectName project -GroupName Environment-TEST -Variables @{
            Replace = 'new'
            Added = 'value'
        } -SecretVariables @{
            Sensitive = 'new-secret-value'
        } -VariablesToDelete @('DeleteMe', 'DeleteSecret') -Confirm:$false

        $result.id | Should -Be 7
        $updatePayload = $script:variableGroupUpdateBody | ConvertFrom-Json -AsHashtable
        $updatePayload.name | Should -Be Environment-TEST
        $updatePayload.type | Should -Be Vsts
        $updatePayload.variables.Keep.value | Should -BeNull
        $updatePayload.variables.Keep.isSecret | Should -BeTrue
        $updatePayload.variables.Replace.value | Should -Be new
        $updatePayload.variables.Added.value | Should -Be value
        $updatePayload.variables.Sensitive.value | Should -Be 'new-secret-value'
        $updatePayload.variables.Sensitive.isSecret | Should -BeTrue
        $updatePayload.variables.ContainsKey('DeleteMe') | Should -BeFalse
        $updatePayload.variables.ContainsKey('DeleteSecret') | Should -BeFalse
        Should -Invoke Invoke-VSTeamRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'PUT' -and
            $Area -eq 'distributedtask' -and
            $Resource -eq 'variablegroups' -and
            $Id -eq '7' -and
            $Version -eq '5.1-preview.1' -and
            $ContentType -eq 'application/json'
        }
        Should -Invoke Update-VSTeamVariableGroup -Times 0 -Exactly
    }

    It 'does not submit an unchanged variable group update' {
        Mock Invoke-VSTeamRequest {
            [pscustomobject]@{
                value = @([pscustomobject]@{
                    id = 7
                    description = 'existing group'
                    variables = [pscustomobject]@{
                        Existing = [pscustomobject]@{ value = 'same'; isSecret = $false }
                    }
                })
            }
        } -ParameterFilter {
            $Method -eq 'GET' -and $Area -eq 'distributedtask' -and $Resource -eq 'variablegroups'
        }

        $result = Update-AzDoVariableGroup `
            -ProjectName project `
            -GroupName Environment-TEST `
            -Variables @{ Existing = 'same' } `
            -Confirm:$false

        $result.id | Should -Be 7
        Should -Invoke Invoke-VSTeamRequest -Times 0 -Exactly -ParameterFilter {
            $Method -eq 'PUT' -and $Area -eq 'distributedtask' -and $Resource -eq 'variablegroups'
        }
    }

    It 'treats a blank Azure variable-group value as missing' {
        Mock Get-AzDoVariableGroupByName {
            [pscustomobject]@{
                variables = [pscustomobject]@{
                    DataverseConnRef_contoso_sharedsharepointonline = [pscustomobject]@{
                        value = ''
                        isSecret = $false
                    }
                }
            }
        }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }

        Initialize-AzDoDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements @([pscustomobject]@{
                    RuntimeName = 'DataverseConnRef_contoso_sharedsharepointonline'
                    IsSensitive = $false
                }) `
            -ProjectName project

        (Get-SetupDataverseRuntimeValueState `
                -EnvironmentConfiguration $environment `
                -RuntimeName 'DataverseConnRef_contoso_sharedsharepointonline').IsConfigured | Should -BeFalse
    }

    It 'does not treat a plaintext Azure variable as a configured sensitive requirement' {
        Mock Get-AzDoVariableGroupByName {
            [pscustomobject]@{
                variables = [pscustomobject]@{
                    DataverseEnvVar_contoso_APIKey = [pscustomobject]@{
                        value = 'plaintext-value'
                        isSecret = $false
                    }
                }
            }
        }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }

        Initialize-AzDoDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements @([pscustomobject]@{
                    RuntimeName = 'DataverseEnvVar_contoso_APIKey'
                    IsSensitive = $true
                }) `
            -ProjectName project

        $state = Get-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -RuntimeName 'DataverseEnvVar_contoso_APIKey'
        $state.IsConfigured | Should -BeFalse
        $state.Value | Should -BeNullOrEmpty
    }

    It 'counts a marked Azure secret as configured for an allowed-secret CMR placeholder' {
        Mock Get-AzDoVariableGroupByName {
            [pscustomobject]@{
                variables = [pscustomobject]@{
                    CONTOSO_CMR_READERS = [pscustomobject]@{
                        value = $null
                        isSecret = $true
                    }
                }
            }
        }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }

        Initialize-AzDoDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements @([pscustomobject]@{
                    RuntimeName = 'CONTOSO_CMR_READERS'
                    IsSensitive = $false
                    AllowSecret = $true
                    PassAsSecret = $true
                }) `
            -ProjectName project

        $state = Get-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -RuntimeName 'CONTOSO_CMR_READERS'
        $state.IsConfigured | Should -BeTrue
        $state.IsSensitive | Should -BeTrue
        $state.Value | Should -BeNullOrEmpty
        $writeSet = Get-SetupDataverseRuntimeValueWriteSet `
            -EnvironmentConfiguration $environment `
            -RuntimeValueRequirements @([pscustomobject]@{ RuntimeName = 'CONTOSO_CMR_READERS'; IsSensitive = $false; AllowSecret = $true })
        $writeSet.SecretsToDelete | Should -Not -Contain 'CONTOSO_CMR_READERS'
        $writeSet.SecretVariables.ContainsKey('CONTOSO_CMR_READERS') | Should -BeFalse
        Get-SetupDataverseSecretVariableName -Requirements @([pscustomobject]@{ RuntimeName = 'CONTOSO_CMR_READERS'; IsSensitive = $false; PassAsSecret = $true }) |
            Should -Contain 'CONTOSO_CMR_READERS'
    }

    It 'counts a marked Azure secret as configured without reading its value' {
        Mock Get-AzDoVariableGroupByName {
            [pscustomobject]@{
                variables = [pscustomobject]@{
                    DataverseEnvVar_contoso_APIKey = [pscustomobject]@{
                        value = $null
                        isSecret = $true
                    }
                }
            }
        }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }

        Initialize-AzDoDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements @([pscustomobject]@{
                    RuntimeName = 'DataverseEnvVar_contoso_APIKey'
                    IsSensitive = $true
                }) `
            -ProjectName project

        $state = Get-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -RuntimeName 'DataverseEnvVar_contoso_APIKey'
        $state.IsConfigured | Should -BeTrue
        $state.Value | Should -BeNullOrEmpty
    }

    It 'retrieves variable groups without requiring non-null user metadata' {
        Mock Invoke-VSTeamRequest {
            [pscustomobject]@{
                value = @([pscustomobject]@{
                    id = 7
                    createdBy = $null
                    modifiedBy = $null
                    variables = [pscustomobject]@{}
                })
            }
        } -ParameterFilter {
            $Area -eq 'distributedtask' -and $Resource -eq 'variablegroups'
        }

        $group = Get-AzDoVariableGroupByName -ProjectName project -GroupName Environment-TEST

        $group.id | Should -Be 7
        $group.createdBy | Should -BeNullOrEmpty
        Should -Invoke Invoke-VSTeamRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'GET' -and
            $Area -eq 'distributedtask' -and
            $Resource -eq 'variablegroups' -and
            $ProjectName -eq 'project' -and
            $Version -eq '5.1-preview.1' -and
            $QueryString.groupName -eq 'Environment-TEST'
        }
    }
}

Describe 'Azure DevOps Dataverse runtime value storage' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-azdo.ps1'
        foreach ($name in @(
                'Get-AzDoDataverseVariableGroupSeedVariables'
                'Get-AzDoVariableGroupVariable'
                'Set-AzDoEnvironmentConfiguration'
                'Initialize-AzDoPipelinePermission'
                'Initialize-AzDoVariableGroup'
                'Update-AzDoVariableGroup'
                'Initialize-DataverseApplicationUser'
                'Initialize-DataverseServiceAccountUser'
            )) {
            $definition = $ast.Find({
                    param($node)
                    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
                }, $false)
            if ($null -eq $definition) {
                throw "Could not load setup function '$name' for provider runtime value tests."
            }
            Set-Item -Path "Function:$name" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        Mock Get-VSTeamServiceEndpoint { return @() }
        Mock Initialize-AzDoVariableGroup { return [pscustomobject]@{ id = 7 } }
        Mock Update-AzDoVariableGroup { return [pscustomobject]@{} }
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
    }

    It 'deletes values that are no longer required by the selected solutions' {
        $environment = [pscustomobject]@{
            ShortName = 'DEV'
            Url = 'https://dev.example.invalid'
            ServiceAccountUPN = 'service@example.invalid'
            IsDevelopmentEnvironment = $true
            Credentials = [pscustomobject]@{
                IsExistingServiceConnection = $true
                AuthType = 'WIF'
                ApplicationId = 'example-application-id'
                TenantId = 'example-tenant-id'
            }
            DataverseRuntimeValues = @{
                DataverseEnvVar_contoso_APIEndpoint = [pscustomobject]@{
                    Value = 'https://api.example.invalid'
                    IsConfigured = $true
                    IsSensitive = $false
                }
                DataverseEnvVar_contoso_APIKey = [pscustomobject]@{
                    Value = 'example-secret-value'
                    IsConfigured = $true
                    IsSensitive = $true
                }
            }
        }

        Set-AzDoEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -OrganizationName org `
            -ProjectName project `
            -RuntimeValueRequirements @() `
            -Confirm:$false

        Should -Invoke Update-AzDoVariableGroup -Times 1 -Exactly -ParameterFilter {
            $Variables.Count -eq 0 -and
            $SecretVariables.Count -eq 0 -and
            $VariablesToDelete -contains 'DataverseEnvVar_contoso_APIEndpoint' -and
            $VariablesToDelete -contains 'DataverseEnvVar_contoso_APIKey'
        }
    }

    It 'seeds and updates the service account business unit variable group value' {
        $environment = [pscustomobject]@{
            ShortName                    = 'DEV'
            Url                          = 'https://dev.example.invalid'
            ServiceAccountUPN            = 'service@example.invalid'
            ServiceAccountBusinessUnit   = 'Contoso'
            IsDevelopmentEnvironment     = $true
            Credentials                  = [pscustomobject]@{
                IsExistingServiceConnection = $true
                AuthType                    = 'WIF'
                ApplicationId               = 'example-application-id'
                TenantId                    = 'example-tenant-id'
            }
        }
        $script:initializedVariables = $null
        Mock Initialize-AzDoVariableGroup {
            $script:initializedVariables = $Variables
            [pscustomobject]@{
                id        = 7
                variables = [pscustomobject]@{
                    DataverseServiceAccountBusinessUnit = [pscustomobject]@{ value = 'Fabrikam'; isSecret = $false }
                }
            }
        }

        Set-AzDoEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -OrganizationName org `
            -ProjectName project `
            -RuntimeValueRequirements @() `
            -Confirm:$false

        $script:initializedVariables['DataverseServiceAccountBusinessUnit'] | Should -Be 'Contoso'
        Should -Invoke Initialize-DataverseServiceAccountUser -Times 1 -Exactly -ParameterFilter {
            $ServiceAccountUPN -eq 'service@example.invalid' -and $BusinessUnitName -eq 'Contoso'
        }
        Should -Invoke Update-AzDoVariableGroup -Times 1 -Exactly -ParameterFilter {
            $Variables['DataverseServiceAccountBusinessUnit'] -eq 'Contoso'
        }
    }

    It 'omits the empty service account business unit from variable group seeds' {
        $rootSeed = Get-AzDoDataverseVariableGroupSeedVariables -ServiceAccountUPN 'service@example.invalid' -ServiceAccountBusinessUnit ''
        $rootSeed.ContainsKey('DataverseServiceAccountBusinessUnit') | Should -BeFalse
        $rootSeed['DataverseServiceAccountUPN'] | Should -Be 'service@example.invalid'

        $namedSeed = Get-AzDoDataverseVariableGroupSeedVariables -ServiceAccountUPN 'service@example.invalid' -ServiceAccountBusinessUnit 'Contoso'
        $namedSeed['DataverseServiceAccountBusinessUnit'] | Should -Be 'Contoso'
    }

    It 'removes a stale service account business unit variable when the desired value is empty' {
        $environment = [pscustomobject]@{
            ShortName                  = 'DEV'
            Url                        = 'https://dev.example.invalid'
            ServiceAccountUPN          = 'service@example.invalid'
            ServiceAccountBusinessUnit = ''
            IsDevelopmentEnvironment   = $true
            Credentials                = [pscustomobject]@{
                IsExistingServiceConnection = $true
                AuthType                    = 'WIF'
                ApplicationId               = 'example-application-id'
                TenantId                    = 'example-tenant-id'
            }
        }
        Mock Initialize-AzDoVariableGroup {
            [pscustomobject]@{
                id        = 7
                variables = [pscustomobject]@{
                    DataverseServiceAccountBusinessUnit = [pscustomobject]@{ value = 'Contoso'; isSecret = $false }
                }
            }
        }

        Set-AzDoEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -OrganizationName org `
            -ProjectName project `
            -RuntimeValueRequirements @() `
            -Confirm:$false

        Should -Invoke Update-AzDoVariableGroup -Times 1 -Exactly -ParameterFilter {
            $Variables.Count -eq 0 -and
            @($Variables.Keys) -notcontains 'DataverseServiceAccountBusinessUnit' -and
            @($VariablesToDelete) -contains 'DataverseServiceAccountBusinessUnit'
        }
    }

    It 'leaves an existing root business unit variable group value unchanged when both are empty' {
        $environment = [pscustomobject]@{
            ShortName                  = 'DEV'
            Url                        = 'https://dev.example.invalid'
            ServiceAccountUPN          = 'service@example.invalid'
            ServiceAccountBusinessUnit = ''
            IsDevelopmentEnvironment   = $true
            Credentials                = [pscustomobject]@{
                IsExistingServiceConnection = $true
                AuthType                    = 'WIF'
                ApplicationId               = 'example-application-id'
                TenantId                    = 'example-tenant-id'
            }
        }
        Mock Initialize-AzDoVariableGroup {
            [pscustomobject]@{
                id        = 7
                variables = [pscustomobject]@{
                    DataverseServiceAccountBusinessUnit = [pscustomobject]@{ value = ''; isSecret = $false }
                }
            }
        }

        Set-AzDoEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -OrganizationName org `
            -ProjectName project `
            -RuntimeValueRequirements @() `
            -Confirm:$false

        Should -Invoke Update-AzDoVariableGroup -Times 0 -Exactly
    }

    It 'authorizes both EXPORT and IMPORT for the development variable group' {
        $environment = [pscustomobject]@{
            ShortName                   = 'Dev-main'
            IsDevelopmentEnvironment    = $true
            PowerPlatformEnvironmentId  = '22222222-2222-2222-2222-222222222222'
            Credentials                 = [pscustomobject]@{
                IsExistingServiceConnection = $true
                AuthType                    = 'Secret'
                ApplicationId               = 'example-application-id'
                TenantId                    = 'example-tenant-id'
            }
        }
        $script:authorizedPipelines = [System.Collections.Generic.List[string]]::new()
        Mock Initialize-AzDoPipelinePermission {
            $script:authorizedPipelines.Add("$ResourceType/$PipelineId")
        }

        Set-AzDoEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -OrganizationName org `
            -ProjectName project `
            -ExportPipeline ([pscustomobject]@{ id = 7 }) `
            -ImportPipeline ([pscustomobject]@{ id = 8 }) `
            -AnalysisPipeline ([pscustomobject]@{ id = 9 }) `
            -RequiresDataverse $false `
            -RuntimeValueRequirements @() `
            -Confirm:$false

        $script:authorizedPipelines | Should -Contain 'variablegroup/7'
        $script:authorizedPipelines | Should -Contain 'variablegroup/8'
        $script:authorizedPipelines | Should -Contain 'variablegroup/9'
    }
}

Describe 'Provider mutation guards in <ScriptName>: <Helper>' -ForEach @(
    @{ ScriptName = 'setup-azdo.ps1'; Helper = 'New-AzDoProject' }
    @{ ScriptName = 'setup-azdo.ps1'; Helper = 'Start-AzDoGitRepositoryImport' }
    @{ ScriptName = 'setup-azdo.ps1'; Helper = 'New-AzDoRepoWorkingTree' }
    @{ ScriptName = 'setup-azdo.ps1'; Helper = 'Set-AzDoAccessControlEntry' }
    @{ ScriptName = 'setup-azdo.ps1'; Helper = 'New-EntraIdApplication' }
    @{ ScriptName = 'setup-azdo.ps1'; Helper = 'Update-AzDoVariableGroup' }
    @{ ScriptName = 'setup-azdo.ps1'; Helper = 'Update-AlmConfigInWorkingTree' }
    @{ ScriptName = 'setup-azdo.ps1'; Helper = 'Update-AzDoBuildPipelineInWorkingTree' }
    @{ ScriptName = 'setup-azdo.ps1'; Helper = 'Update-DeployPipelineInWorkingTree' }
    @{ ScriptName = 'setup-azdo.ps1'; Helper = 'New-AzDoPullRequest' }
    @{ ScriptName = 'setup-azdo.ps1'; Helper = 'Set-AzDoEnvironmentConfiguration' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'Remove-GitHubActionsSecret' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'Set-GitHubEnvironmentSecret' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'Set-GitHubEnvironmentVariable' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'Set-GitHubRepoSecret' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'Set-GitHubRepoVariable' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'Set-GitHubPrefixedEnvironmentCredential' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'Set-GitHubRepositoryImmutableSubject' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'New-GitHubRepositoryInteractive' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'New-EntraIdApplication' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'Update-AlmConfigInRepoClone' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'Update-BuildWorkflowInRepoClone' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'Update-DeployWorkflowInRepoClone' }
    @{ ScriptName = 'setup-github.ps1'; Helper = 'Set-GitHubEnvironmentConfiguration' }
) {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint $ScriptName
        $definition = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $Helper
        }, $false)
        if ($null -eq $definition) {
            $setupManifest = Import-PowerShellDataFile -LiteralPath (Join-Path $repoRoot 'setup/setup-sources.psd1')
            foreach ($relativePath in $setupManifest.Common) {
                $tokens = $null
                $parseErrors = $null
                $commonAst = [System.Management.Automation.Language.Parser]::ParseFile(
                    (Join-Path $repoRoot "setup/$relativePath"), [ref]$tokens, [ref]$parseErrors)
                $definition = $commonAst.Find({
                    param($node)
                    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                        $node.Name -eq $Helper -and
                        $node.Parent -is [System.Management.Automation.Language.NamedBlockAst]
                }, $false)
                if ($null -ne $definition) { break }
            }
        }
        Set-Item -Path "Function:$Helper" -Value $definition.Body.GetScriptBlock()
        Set-Item -Path 'Function:gh' -Value { throw 'Unexpected GitHub CLI call' }
        Set-Item -Path 'Function:git' -Value { throw 'Unexpected Git call' }
    }

    It 'returns before prompts, authentication, service calls or file changes under WhatIf' {
        Mock Get-AuthToken { throw 'Unexpected authentication' }
        Mock Invoke-RestMethod { throw 'Unexpected REST call' }
        Mock Invoke-WebRequest { throw 'Unexpected web request' }
        Mock Select-FromMenu { throw 'Unexpected selection' }
        Mock Read-TextWithDefault { throw 'Unexpected input' }
        Mock Write-Section { throw 'Unexpected wizard section' }
        Mock Set-Content { throw 'Unexpected file write' }
        Mock New-Item { throw 'Unexpected filesystem creation' }
        Mock Remove-Item { throw 'Unexpected filesystem removal' }
        Mock gh { throw 'Unexpected GitHub CLI call' }
        Mock git { throw 'Unexpected Git call' }
        $parameters = @{}
        # Populate mandatory bindings only to reach the early ShouldProcess guard. The fake
        # values are not a valid provisioning request and must never reach any mocked boundary.
        foreach ($parameter in (Get-Command $Helper).Parameters.Values) {
            if (@($parameter.Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] -and $_.Mandatory }).Count -eq 0) { continue }
            $parameters[$parameter.Name] = switch ($parameter.ParameterType.FullName) {
                'System.Boolean' { $true }
                'System.Int64' { 1L }
                'System.Int32' { 1 }
                'System.Guid' { [guid]::Empty }
                'System.Collections.Hashtable' { @{ example = 'value' } }
                'System.Array' { ,@([pscustomobject]@{ Name = 'TEST' }) }
                'System.Object' { [pscustomobject]@{ Name = 'example'; remoteUrl = 'https://example.invalid/repository'; use_default = $true } }
                default {
                    if ($parameter.Name -in @('SecretValue','VariableValue','AccessToken','Token')) { 'fake-sensitive-value' }
                    else { 'example' }
                }
            }
        }
        & $Helper @parameters -WhatIf | Out-Null
        foreach ($command in @('Get-AuthToken','Invoke-RestMethod','Invoke-WebRequest','Select-FromMenu','Read-TextWithDefault','Write-Section','Set-Content','New-Item','Remove-Item','gh','git')) {
            Should -Invoke $command -Times 0 -Exactly
        }
    }
}

Describe 'Provider alm-config writers' {
    BeforeAll {
        foreach ($target in @(
                @{ Source = 'setup-azdo.ps1'; Helper = 'Update-AlmConfigInWorkingTree' }
                @{ Source = 'setup-github.ps1'; Helper = 'Update-AlmConfigInRepoClone' }
            )) {
            $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint $target.Source
            $definition = $ast.Find({
                    param($node)
                    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $target.Helper
                }, $false)
            Set-Item -Path "Function:$($target.Helper)" -Value $definition.Body.GetScriptBlock()
        }
    }

    It 'serializes the same dataJobs.maxParallel block for both providers' {
        $settings = Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 5 } }
        $outputs = @{}
        foreach ($provider in @('azdo', 'github')) {
            $root = Join-Path $TestDrive $provider
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value @'
@{
    provider = 42
    data = @()
    dataJobs = @{
        auditTrail = 'keep'
    }
}
'@
            if ($provider -eq 'azdo') {
                Update-AlmConfigInWorkingTree -RepoRoot $root -BuildValidationEnabled $false -DataJobSettings $settings | Out-Null
            }
            else {
                Update-AlmConfigInRepoClone -RepoRoot $root -BuildValidationEnabled $false -DataJobSettings $settings | Out-Null
            }
            $outputs[$provider] = Get-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Raw
            $configuration = Import-PowerShellDataFile -LiteralPath (Join-Path $root 'alm-config.psd1')
            $configuration.dataJobs.maxParallel | Should -Be 5
            $configuration.dataJobs.auditTrail | Should -Be 'keep'
        }
        $outputs['azdo'] | Should -Be $outputs['github']
    }

    It 'keeps a semantically unchanged configuration byte-identical for both providers' {
        $configurationTemplate = @'
@{
    d365Apps = @(
        @{ uniqueName = 'msdyn_SalesApp'; minimumVersion = '1.0.0.0' }
    )
    solutionCheck = @{
        enabled = $false
        failThreshold = 'High'
    }
}
'@
        foreach ($provider in @('azdo', 'github')) {
            $root = Join-Path $TestDrive "idempotent-$provider"
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $configPath = Join-Path $root 'alm-config.psd1'
            Set-Content -LiteralPath $configPath -Value $configurationTemplate
            $originalContent = Get-Content -LiteralPath $configPath -Raw
            $configuration = Get-AlmConfigForSetup -ConfigPath $configPath
            $settings = @{ d365Apps = @(Get-SetupD365AppConfiguration -Configuration $configuration) }

            if ($provider -eq 'azdo') {
                Update-AlmConfigInWorkingTree `
                    -RepoRoot $root `
                    -BuildValidationEnabled $false `
                    -SetupSettings $settings | Should -BeFalse
            }
            else {
                Update-AlmConfigInRepoClone `
                    -RepoRoot $root `
                    -BuildValidationEnabled $false `
                    -SetupSettings $settings | Out-Null
            }

            (Get-Content -LiteralPath $configPath -Raw) | Should -BeExactly $originalContent
        }
    }
}

Describe 'GitHub credential writes: <Helper>' -ForEach @(
    @{ Helper = 'Set-GitHubEnvironmentSecret'; Settings = @{ Owner = 'owner'; Repo = 'repo'; EnvironmentName = 'TEST'; SecretName = 'CLIENT_SECRET'; SecretValue = "fake-secret`r`n" }; ExpectedValue = 'fake-secret' }
    @{ Helper = 'Set-GitHubRepoSecret'; Settings = @{ Owner = 'owner'; Repo = 'repo'; SecretName = 'CLIENT_SECRET'; SecretValue = "fake-secret`n" }; ExpectedValue = 'fake-secret' }
    @{ Helper = 'Set-GitHubEnvironmentVariable'; Settings = @{ Owner = 'owner'; Repo = 'repo'; EnvironmentName = 'TEST'; VariableName = 'URL'; VariableValue = 'https://example.invalid/' }; ExpectedValue = 'https://example.invalid/' }
    @{ Helper = 'Set-GitHubRepoVariable'; Settings = @{ Owner = 'owner'; Repo = 'repo'; VariableName = 'URL'; VariableValue = 'https://example.invalid/' }; ExpectedValue = 'https://example.invalid/' }
) {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        $definition = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $Helper
        }, $false)
        Set-Item -Path "Function:$Helper" -Value $definition.Body.GetScriptBlock()
        Set-Item -Path 'Function:gh' -Value { throw 'Unmocked GitHub CLI call' }
    }

    BeforeEach {
        $script:savedCredentialExitCode = $global:LASTEXITCODE
        Mock gh {
            $script:credentialArguments = @($args)
            $global:LASTEXITCODE = 0
        }
    }

    AfterEach {
        $global:LASTEXITCODE = $script:savedCredentialExitCode
    }

    It 'runs the approved mutation once with the expected repository and normalized value' {
        & $Helper @Settings -Confirm:$false
        Should -Invoke gh -Times 1 -Exactly
        $script:credentialArguments | Should -Contain 'owner/repo'
        $script:credentialArguments | Should -Contain $ExpectedValue
        $script:credentialArguments | Should -Contain '--body'
        if ($Settings.ContainsKey('EnvironmentName')) { $script:credentialArguments | Should -Contain 'TEST' }
    }

    It 'propagates native failure and restores the error preference' {
        Mock gh { $global:LASTEXITCODE = 1; 'CLI denied' }
        $previousPreference = $ErrorActionPreference
        { & $Helper @Settings -Confirm:$false } | Should -Throw '*CLI denied*'
        $ErrorActionPreference | Should -Be $previousPreference
        Should -Invoke gh -Times 1 -Exactly
    }
}

Describe 'GitHub repository access listing' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        foreach ($name in @('Get-GitHubAccessibleRepository', 'Get-GitHubAccessibleForksOfRepository')) {
            $definition = $ast.Find({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
            }, $false)
            Set-Item -Path "Function:$name" -Value $definition.Body.GetScriptBlock()
        }
        function Invoke-TestGhApiAccessibleRepositoryStub {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Endpoint, [switch]$AllowNotFound)
        }
        Set-Item -Path 'Function:Invoke-GhApi' -Value (Get-Command -Name Invoke-TestGhApiAccessibleRepositoryStub -CommandType Function).ScriptBlock
    }

    BeforeEach {
        Mock Invoke-GhApi {
            @(
                [pscustomobject]@{ full_name = 'OWNER/shared'; fork = $true; parent = [pscustomobject]@{ full_name = 'upstream/shared' } }
                [pscustomobject]@{ full_name = 'OWNER/shared'; fork = $true; parent = [pscustomobject]@{ full_name = 'upstream/shared' } }
                [pscustomobject]@{ full_name = 'other/shared'; fork = $true; parent = [pscustomobject]@{ full_name = 'upstream/shared' } }
                [pscustomobject]@{ full_name = 'org/shared'; fork = $false }
                [pscustomobject]@{ full_name = 'owner/unrelated'; fork = $true; parent = [pscustomobject]@{ full_name = 'other/upstream' } }
            )
        }
    }

    It 'returns repositories owned by, shared with, or available through organizations for the account' {
        $repoNames = @(Get-GitHubAccessibleRepository).full_name

        $repoNames | Should -Contain 'OWNER/shared'
        $repoNames | Should -Contain 'org/shared'
        $repoNames | Should -Contain 'other/shared'
        $repoNames | Should -Contain 'owner/unrelated'
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter {
            $Endpoint -eq 'user/repos?affiliation=owner,collaborator,organization_member&sort=updated&per_page=100'
        }
    }

    It 'returns each matching upstream fork once regardless of owner' {
        @(Get-GitHubAccessibleForksOfRepository -UpstreamFullName upstream/shared).full_name | Should -Be @('OWNER/shared', 'other/shared')
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter {
            $Endpoint -eq 'user/repos?affiliation=owner,collaborator,organization_member&sort=updated&per_page=100'
        }
    }

    It 'returns no repositories when the authenticated endpoint is empty' {
        Mock Invoke-GhApi { @() }

        @(Get-GitHubAccessibleRepository).Count | Should -Be 0
        @(Get-GitHubAccessibleForksOfRepository -UpstreamFullName upstream/shared).Count | Should -Be 0
    }
}

Describe 'GitHub repository listing' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        $definition = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-GitHubRepoList'
        }, $false)
        Set-Item -Path 'Function:Get-GitHubRepoList' -Value $definition.Body.GetScriptBlock()
        function Invoke-TestGhApiRepoListStub {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Endpoint)
        }
        Set-Item -Path 'Function:Invoke-GhApi' -Value (Get-Command -Name Invoke-TestGhApiRepoListStub -CommandType Function).ScriptBlock
    }

    BeforeEach {
        Mock Invoke-GhApi {
            @(
                [pscustomobject]@{
                    full_name     = 'user/personal'
                    name          = 'personal'
                    owner         = [pscustomobject]@{ login = 'user' }
                    default_branch = 'main'
                }
                [pscustomobject]@{
                    full_name     = 'org/shared'
                    name          = 'shared'
                    owner         = [pscustomobject]@{ login = 'org' }
                    default_branch = 'develop'
                }
                [pscustomobject]@{
                    full_name     = 'other/collaborated'
                    name          = 'collaborated'
                    owner         = [pscustomobject]@{ login = 'other' }
                    default_branch = 'main'
                }
            )
        }
    }

    It 'includes personal, organization and collaborator repositories in the existing selection shape' {
        $repos = @(Get-GitHubRepoList)

        $repos.nameWithOwner | Should -Be @('user/personal', 'org/shared', 'other/collaborated')
        $repos[1].owner.login | Should -Be 'org'
        $repos[1].defaultBranchRef.name | Should -Be 'develop'
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter {
            $Endpoint -eq 'user/repos?affiliation=owner,collaborator,organization_member&sort=updated&per_page=100'
        }
    }
}

Describe 'GitHub API response handling' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        $definition = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-GhApi'
        }, $false)
        Set-Item -Path 'Function:Invoke-GhApi' -Value $definition.Body.GetScriptBlock()
        Set-Item -Path 'Function:gh' -Value { throw 'Unmocked GitHub CLI call' }
    }

    BeforeEach {
        $script:savedApiExitCode = $global:LASTEXITCODE
    }

    AfterEach {
        $global:LASTEXITCODE = $script:savedApiExitCode
    }

    It 'parses successful JSON responses and restores the caller error preference' {
        Mock gh { $global:LASTEXITCODE = 0; '{"login":"example-user"}' }
        $previousPreference = $ErrorActionPreference

        $response = Invoke-GhApi -Endpoint 'user'

        $response.login | Should -Be 'example-user'
        $ErrorActionPreference | Should -Be $previousPreference
        Should -Invoke gh -Times 1 -Exactly
    }

    It 'sends request bodies and returns null for an allowed not-found response' {
        Mock gh { $global:LASTEXITCODE = 0; '{"accepted":true}' }
        (Invoke-GhApi -Endpoint 'repos/example/repository/hooks' -Method POST -Body @{ accepted = $true }).accepted |
            Should -BeTrue

        Mock gh { $global:LASTEXITCODE = 1; 'HTTP 404: Not Found' }
        Invoke-GhApi -Endpoint 'repos/example/repository/missing' -AllowNotFound |
            Should -BeNullOrEmpty
    }

    It 'explains the required permission when Actions configuration reads are denied' {
        Mock gh { $global:LASTEXITCODE = 1; 'HTTP 403: Resource not accessible by integration' }

        {
            Invoke-GhApi -Endpoint 'repos/example/repository/actions/variables/AZURE_CLIENT_ID'
        } | Should -Throw '*Variables: read*'
    }

    It 'recommends secret read permission for repository-scoped Actions secrets' {
        Mock gh { $global:LASTEXITCODE = 1; 'HTTP 403: Resource not accessible by integration' }

        {
            Invoke-GhApi -Endpoint 'repos/example/repository/actions/secrets/AZURE_CLIENT_SECRET'
        } | Should -Throw '*Secrets: read*'
    }

    It 'explains environment access when environment-scoped Actions reads are denied' {
        Mock gh { $global:LASTEXITCODE = 1; 'HTTP 403: Resource not accessible by integration' }

        {
            Invoke-GhApi -Endpoint 'repos/example/repository/environments/PROD/variables/AZURE_CLIENT_ID'
        } | Should -Throw "*environment 'PROD'*Environments: read*access to that environment*"
    }

    It 'recommends environment read permission for environment-scoped Actions secrets' {
        Mock gh { $global:LASTEXITCODE = 1; 'HTTP 403: Resource not accessible by integration' }

        {
            Invoke-GhApi -Endpoint 'repos/example/repository/environments/PROD/secrets/AZURE_CLIENT_SECRET'
        } | Should -Throw "*environment 'PROD'*Environments: read*access to that environment*"
    }

    It 'throws for other CLI failures after restoring the caller error preference' {
        Mock gh { $global:LASTEXITCODE = 3; 'Request denied' }
        $previousPreference = $ErrorActionPreference

        { Invoke-GhApi -Endpoint 'user' } | Should -Throw '*exit code 3*Request denied*'

        $ErrorActionPreference | Should -Be $previousPreference
    }
}

Describe 'GitHub setup authentication and application repository context' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        foreach ($name in @('Invoke-GitHubCliAuthenticationCommand', 'Invoke-GitHubCliCapture', 'Get-GitHubCliScopeState', 'Initialize-GitHubCliWorkflowScope', 'Initialize-GitHubSetupAuthentication', 'Set-GitHubCloneCredentialHelper', 'Initialize-GitHubApplicationRepositoryContext')) {
            $definition = $ast.Find({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
            }, $false)
            Set-Item -Path "Function:$name" -Value $definition.Body.GetScriptBlock()
        }

        Set-Item -Path 'Function:gh' -Value { throw 'Unmocked GitHub CLI call' }
        Set-Item -Path 'Function:git' -Value { throw 'Unmocked Git call' }
        function Invoke-TestGhApiAuthenticationStub {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Endpoint, [switch]$AllowNotFound)
        }
        Set-Item -Path 'Function:Invoke-GhApi' -Value (Get-Command -Name Invoke-TestGhApiAuthenticationStub -CommandType Function).ScriptBlock
        function Get-GitHubRepoList {}
        function Get-GitHubRepositoryIdentity {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Owner, $Repo, [switch]$AllowUnavailableOidcSettings)
        }
        function Get-GitHubRepositoryExistingSetupState {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($RepoRoot, $RepoOwner, $RepoName, $DefaultBranch, $TenantId, [switch]$SkipProviderState)
        }
        function Invoke-GitHubCloneBaseBranchCheckout {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($RepoRoot, $DefaultBranch)
        }
        function New-GitHubRepositoryInteractive {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty test command stub; repository creation is mocked.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($DefaultOwner)
        }
    }

    BeforeEach {
        $script:ALM4DataverseRef = 'stable'
        $script:ghUser = 'example-owner'
        $script:savedSetupGitHubExitCode = $global:LASTEXITCODE
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Invoke-WithErrorHandling { & $ScriptBlock }
    }

    AfterEach {
        $global:LASTEXITCODE = $script:savedSetupGitHubExitCode
    }

    It 'uses the existing GitHub login in apply-config mode without Azure authentication' {
        $script:authenticationGhCalls = @()
        Mock gh {
            $script:authenticationGhCalls += ,@($args)
            if ($args[0] -eq 'auth' -and $args[1] -eq 'status') {
                $global:LASTEXITCODE = 0
                return
            }
            if ($args[0] -eq 'api' -and $args[-1] -eq '.login') {
                $global:LASTEXITCODE = 0
                return 'example-user'
            }
            if ($args[0] -eq 'api' -and $args[-1] -eq '.id') {
                $global:LASTEXITCODE = 0
                return '42'
            }

            throw 'Unexpected GitHub CLI command.'
        }
        Mock Select-FromMenu { 0 }

        $result = Initialize-GitHubSetupAuthentication -ApplyConfig

        $result.TenantId | Should -BeNullOrEmpty
        $result.GitHubUser | Should -Be 'example-user'
        $result.GitHubUserId | Should -Be 42
        $script:authenticationGhCalls.Count | Should -Be 3
        Should -Invoke Select-FromMenu -Times 1 -Exactly
        @($script:authenticationGhCalls | Where-Object { $_[0] -eq 'auth' -and $_[1] -eq 'status' }).Count | Should -Be 0
    }

    It 'captures an unauthenticated GitHub CLI status without terminating under strict errors' {
        Mock gh {
            $global:LASTEXITCODE = 1
            Write-Error 'You are not logged into any GitHub hosts.'
        }

        $result = Invoke-GitHubCliCapture -Arguments @('auth', 'status', '--hostname', 'github.com')

        $result.ExitCode | Should -Be 1
        ($result.Output -join ' ') | Should -Match 'not logged into any GitHub hosts'
    }

    It 'continues headless apply-config when a token cannot read the user profile' {
        Mock gh {
            if ($args[0] -eq 'auth' -and $args[1] -eq 'status') {
                $global:LASTEXITCODE = 0
                return
            }
            if ($args[0] -eq 'api' -and $args[-1] -eq '.login') {
                $global:LASTEXITCODE = 1
                return 'Resource not accessible by integration'
            }
            if ($args[0] -eq 'api' -and $args[-1] -eq '.id') {
                $global:LASTEXITCODE = 1
                return 'Resource not accessible by integration'
            }

            throw 'Unexpected GitHub CLI command.'
        }

        $result = Initialize-GitHubSetupAuthentication -ApplyConfig -Headless

        $result.GitHubUser | Should -BeNullOrEmpty
        $result.GitHubUserId | Should -BeNullOrEmpty
    }

    It 'continues interactive apply-config when an authenticated token cannot read the user profile' {
        $script:authenticationGhCalls = @()
        Mock gh {
            $script:authenticationGhCalls += ,@($args)
            if ($args[0] -eq 'auth' -and $args[1] -eq 'status') {
                $global:LASTEXITCODE = 0
                return 'Logged in to github.com.'
            }
            if ($args[0] -eq 'api' -and $args[-1] -in @('.login', '.id')) {
                $global:LASTEXITCODE = 1
                return 'Resource not accessible by integration'
            }

            throw 'Unexpected GitHub CLI command.'
        }
        Mock Select-FromMenu { 0 }

        $result = Initialize-GitHubSetupAuthentication -ApplyConfig

        $result.GitHubUser | Should -BeNullOrEmpty
        $result.GitHubUserId | Should -BeNullOrEmpty
        Should -Invoke Select-FromMenu -Times 1 -Exactly
        @($script:authenticationGhCalls | Where-Object { $_[0] -eq 'auth' -and $_[1] -in @('login', 'logout') }).Count |
            Should -Be 0
    }

    It 'opens browser authentication when the GitHub CLI has no existing login' {
        $script:authenticationGhCalls = @()
        $script:loginProfileCalls = 0
        Mock gh {
            $script:authenticationGhCalls += ,@($args)
            if ($args[0] -eq 'auth' -and $args[1] -eq 'status') {
                $global:LASTEXITCODE = 1
                return 'Not logged in.'
            }
            if ($args[0] -eq 'auth' -and $args[1] -eq 'login') {
                $global:LASTEXITCODE = 0
                return
            }
            if ($args[0] -eq 'api' -and $args[-1] -eq '.login') {
                $script:loginProfileCalls++
                if ($script:loginProfileCalls -eq 1) {
                    $global:LASTEXITCODE = 1
                    return 'Not logged in.'
                }
                $global:LASTEXITCODE = 0
                return 'example-user'
            }
            if ($args[0] -eq 'api' -and $args[-1] -eq '.id') {
                $global:LASTEXITCODE = 0
                return '42'
            }

            throw 'Unexpected GitHub CLI command.'
        }
        Mock Select-FromMenu { 0 }

        $result = Initialize-GitHubSetupAuthentication -ApplyConfig

        $result.GitHubUser | Should -Be 'example-user'
        $result.GitHubUserId | Should -Be 42
        $script:authenticationGhCalls.Count | Should -Be 5
        Should -Invoke Select-FromMenu -Times 0 -Exactly
        $loginCall = $script:authenticationGhCalls |
            Where-Object { $_[0] -eq 'auth' -and $_[1] -eq 'login' } |
            Select-Object -First 1
        ($loginCall -join ' ') | Should -Match 'auth login --web --hostname github\.com --scopes workflow'
    }

    It 'reads reported GitHub CLI scopes and treats unreported scopes as unknown' {
        Mock gh {
            $global:LASTEXITCODE = 0
            "- Token scopes: 'gist', 'read:org', 'repo'"
        }

        $state = Get-GitHubCliScopeState

        $state.Known | Should -BeTrue
        $state.Scopes | Should -Contain 'repo'
        $state.Scopes | Should -Not -Contain 'workflow'

        Mock gh {
            $global:LASTEXITCODE = 0
            '- Token scopes: none'
        }

        $unknown = Get-GitHubCliScopeState

        $unknown.Known | Should -BeFalse
        $unknown.Scopes.Count | Should -Be 0
    }

    It 'uses the active account scopes when the GitHub CLI has multiple logins' {
        Mock gh {
            $global:LASTEXITCODE = 1
            @(
                'github.com'
                '  X Logged in to github.com account other-user (keyring)'
                '  - Active account: false'
                "  - Token scopes: 'gist', 'repo', 'workflow'"
                '  - Logged in to github.com account example-owner (keyring)'
                '  - Active account: true'
                "  - Token scopes: 'gist', 'repo'"
            )
        }

        $state = Get-GitHubCliScopeState

        $state.Known | Should -BeTrue
        $state.Scopes | Should -Contain 'repo'
        $state.Scopes | Should -Not -Contain 'workflow'
    }

    It 'refreshes workflow scope from the active account when an inactive cached login is invalid' {
        $savedGhToken = $env:GH_TOKEN
        $savedGhEnterpriseToken = $env:GH_ENTERPRISE_TOKEN
        $env:GH_TOKEN = $null
        $env:GH_ENTERPRISE_TOKEN = $null
        try {
            $script:scopeStatusChecks = 0
            Mock gh {
                if ($args[0] -eq 'auth' -and $args[1] -eq 'status') {
                    $script:scopeStatusChecks++
                    $global:LASTEXITCODE = 1
                    $activeScopes = if ($script:scopeStatusChecks -eq 1) {
                        "'gist', 'repo'"
                    }
                    else {
                        "'gist', 'repo', 'workflow'"
                    }
                    return @(
                        'github.com'
                        '  - Logged in to github.com account expired-user (keyring)'
                        '  - Active account: false'
                        "  - Token scopes: 'gist', 'repo', 'workflow'"
                        '  - Logged in to github.com account example-owner (keyring)'
                        '  - Active account: true'
                        "  - Token scopes: $activeScopes"
                    )
                }

                throw 'Unexpected GitHub CLI command.'
            }
            Mock Invoke-GitHubCliAuthenticationCommand { 0 }

            Initialize-GitHubCliWorkflowScope

            Should -Invoke Invoke-GitHubCliAuthenticationCommand -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join ' ') -match 'auth refresh --hostname github\.com --scopes workflow'
            }
            $script:scopeStatusChecks | Should -Be 2
        }
        finally {
            $env:GH_TOKEN = $savedGhToken
            $env:GH_ENTERPRISE_TOKEN = $savedGhEnterpriseToken
        }
    }

    It 'adds the workflow scope to an existing OAuth login' {
        $savedGhToken = $env:GH_TOKEN
        $savedGhEnterpriseToken = $env:GH_ENTERPRISE_TOKEN
        $env:GH_TOKEN = $null
        $env:GH_ENTERPRISE_TOKEN = $null
        try {
            $script:scopeChecks = 0
            Mock Get-GitHubCliScopeState {
                $script:scopeChecks++
                if ($script:scopeChecks -eq 1) {
                    return [pscustomobject]@{ Known = $true; Scopes = @('gist', 'repo') }
                }
                return [pscustomobject]@{ Known = $true; Scopes = @('gist', 'repo', 'workflow') }
            }
            Mock Invoke-GitHubCliAuthenticationCommand { 0 }

            Initialize-GitHubCliWorkflowScope

            Should -Invoke Invoke-GitHubCliAuthenticationCommand -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join ' ') -match 'auth refresh --hostname github\.com --scopes workflow'
            }
            $script:scopeChecks | Should -Be 2
        }
        finally {
            $env:GH_TOKEN = $savedGhToken
            $env:GH_ENTERPRISE_TOKEN = $savedGhEnterpriseToken
        }
    }

    It 'skips the interactive workflow scope check for apply and headless runs' {
        Mock Get-GitHubCliScopeState { throw 'Scope lookup must not run.' }

        Initialize-GitHubCliWorkflowScope -ApplyConfig
        Initialize-GitHubCliWorkflowScope -Headless
    }

    It 'streams GitHub CLI device instructions to the browser while login waits' {
        Mock Get-SetupWebHost { [pscustomobject]@{ Server = [pscustomobject]@{} } }
        Mock Write-Host {}
        Mock Publish-SetupWebBusy {}
        Mock Publish-SetupWebDeviceCode {}
        Mock gh {
            $global:LASTEXITCODE = 0
            '! Did you know? Read more at https://gh.io/gh-expiring-tokens'
            '! First copy your one-time code: ABCD-1234'
            'Open this URL to continue in your web browser: https://github.com/login/device'
        }

        $exitCode = Invoke-GitHubCliAuthenticationCommand `
            -Arguments @('auth', 'login', '--web', '--hostname', 'github.com') `
            -Status 'Waiting for GitHub sign-in in your browser...' `
            -ShowDeviceMessages

        $exitCode | Should -Be 0
        Should -Invoke Publish-SetupWebBusy -Times 1 -Exactly -ParameterFilter {
            $Message -eq 'Waiting for GitHub sign-in in your browser...'
        }
        Should -Invoke Publish-SetupWebDeviceCode -Times 1 -Exactly -ParameterFilter {
            $Message -match 'ABCD-1234' -and
            $Message -match 'https://github.com/login/device' -and
            $Message -notmatch 'gh\.io'
        }
        Should -Invoke Publish-SetupWebDeviceCode -Times 2 -Exactly -ParameterFilter {
            $Message -eq ''
        }
        Should -Invoke Publish-SetupWebBusy -Times 1 -Exactly -ParameterFilter {
            $Message -eq 'Completing GitHub sign-in...'
        }
    }

    It 'returns only the native exit code when console setup runs the GitHub CLI' {
        Mock Get-SetupWebHost { $null }
        Mock Write-Host {}
        Mock gh {
            $global:LASTEXITCODE = 0
            'Open this URL to continue in your web browser: https://github.com/login/device'
        }

        $exitCode = Invoke-GitHubCliAuthenticationCommand `
            -Arguments @('auth', 'login', '--web', '--hostname', 'github.com') `
            -Status 'Waiting for GitHub sign-in in your browser...' `
            -ShowDeviceMessages

        $exitCode | Should -BeOfType [int]
        $exitCode | Should -Be 0
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -eq 'Open this URL to continue in your web browser: https://github.com/login/device'
        }
    }

    It 'does not promote GitHub CLI sign-in stderr into a terminating error' {
        $previousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Stop'
        try {
            Mock Get-SetupWebHost { [pscustomobject]@{ Server = [pscustomobject]@{} } }
            Mock Write-Host {}
            Mock Publish-SetupWebBusy {}
            Mock Publish-SetupWebDeviceCode {}
            Mock gh {
                $global:LASTEXITCODE = 0
                Write-Error 'Open this URL to continue in your web browser: https://github.com/login/device'
            }

            $exitCode = Invoke-GitHubCliAuthenticationCommand `
                -Arguments @('auth', 'login', '--web', '--hostname', 'github.com') `
                -Status 'Waiting for GitHub sign-in in your browser...' `
                -ShowDeviceMessages

            $exitCode | Should -Be 0
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
    }

    It 'clones and inspects the selected existing repository in setup mode' {
        $script:selectedRepository = [pscustomobject]@{
            name             = 'application'
            nameWithOwner    = 'example-owner/application'
            owner            = [pscustomobject]@{ login = 'example-owner' }
            defaultBranchRef = [pscustomobject]@{ name = 'release' }
        }
        $script:existingRepositoryState = [pscustomobject]@{ IsConfigured = $true }

        Mock Get-GitHubRepoList { @($script:selectedRepository) }
        Mock Select-FromMenu { 0 }
        Mock Get-GitHubRepositoryIdentity {
            [pscustomobject]@{ OwnerId = 11; RepositoryId = 22; UseImmutableSubject = $true }
        }
        Mock Get-GitHubRepositoryExistingSetupState { $script:existingRepositoryState }
        Mock Invoke-GitHubCloneBaseBranchCheckout {}
        Mock gh { $global:LASTEXITCODE = 0 }
        Mock git { $global:LASTEXITCODE = 0 }

        $result = Initialize-GitHubApplicationRepositoryContext -ExistingSetupMode

        $result.RepoFullName | Should -Be 'example-owner/application'
        $result.RepoOwnerId | Should -Be 11
        $result.RepoId | Should -Be 22
        $result.DefaultBranch | Should -Be 'release'
        $result.CloneRoot | Should -Not -BeNullOrEmpty
        $result.ExistingSetupState.IsConfigured | Should -BeTrue
        $result.IsNewRepository | Should -BeFalse
        Should -Invoke Invoke-GitHubCloneBaseBranchCheckout -Times 1 -Exactly
        Should -Invoke Get-GitHubRepositoryExistingSetupState -Times 1 -Exactly -ParameterFilter {
            $RepoRoot -eq $result.CloneRoot -and $RepoOwner -eq 'example-owner' -and $RepoName -eq 'application' -and
            $DefaultBranch -eq 'release' -and -not $SkipProviderState
        }
    }

    It 'presents new repository creation as an action in the repository selection menu' {
        $script:selectedRepository = [pscustomobject]@{
            name             = 'application'
            nameWithOwner    = 'example-owner/application'
            owner            = [pscustomobject]@{ login = 'example-owner' }
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        $script:createdRepository = [pscustomobject]@{
            name             = 'new-application'
            nameWithOwner    = 'example-owner/new-application'
            owner            = [pscustomobject]@{ login = 'example-owner' }
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        $script:existingRepositoryState = [pscustomobject]@{ IsConfigured = $false }

        Mock Get-GitHubRepoList { @($script:selectedRepository) }
        Mock Select-FromMenu { 0 }
        Mock New-GitHubRepositoryInteractive { $script:createdRepository }
        Mock Get-GitHubRepositoryIdentity {
            [pscustomobject]@{ OwnerId = 11; RepositoryId = 33; UseImmutableSubject = $true }
        }
        Mock Get-GitHubRepositoryExistingSetupState { $script:existingRepositoryState }
        Mock Invoke-GitHubCloneBaseBranchCheckout {}
        Mock gh { $global:LASTEXITCODE = 0 }
        Mock git { $global:LASTEXITCODE = 0 }

        $result = Initialize-GitHubApplicationRepositoryContext

        $result.RepoFullName | Should -Be 'example-owner/new-application'
        $result.IsNewRepository | Should -BeTrue
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            @($ActionItems) -contains 'Create a new repository'
        }
    }

    It 'allows unavailable OIDC settings when loading a dashboard repository' {
        $script:selectedRepository = [pscustomobject]@{
            name             = 'application'
            nameWithOwner    = 'example-owner/application'
            owner            = [pscustomobject]@{ login = 'example-owner' }
            defaultBranchRef = [pscustomobject]@{ name = 'release' }
        }
        $script:dashboardCloneRoot = $null

        Mock Get-GitHubRepoList { @($script:selectedRepository) }
        Mock Select-FromMenu { 0 }
        Mock Get-GitHubRepositoryIdentity {
            [pscustomobject]@{
                OwnerId = 11
                RepositoryId = 22
                UseImmutableSubject = $true
                OidcSettingsAvailable = $false
            }
        }
        Mock Invoke-GhApi {
            [pscustomobject]@{ content = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('dashboard config')) }
        }
        Mock Get-AlmConfigForSetup {
            @{ branches = @{ main = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @() } } }
        }

        try {
            $result = Initialize-GitHubApplicationRepositoryContext -ExistingSetupMode -Dashboard
            $script:dashboardCloneRoot = $result.CloneRoot

            Should -Invoke Get-GitHubRepositoryIdentity -Times 1 -Exactly -ParameterFilter {
                $AllowUnavailableOidcSettings
            }
            $result.RepoFullName | Should -Be 'example-owner/application'
        }
        finally {
            if ($script:dashboardCloneRoot -and (Test-Path -LiteralPath $script:dashboardCloneRoot)) {
                Remove-Item -LiteralPath $script:dashboardCloneRoot -Recurse -Force
            }
        }
    }

    It 'configures a fresh clone to authenticate git through the GitHub CLI' {
        $script:cloneCredentialGitCalls = @()
        Mock git {
            $script:cloneCredentialGitCalls += ,@($args)
            $global:LASTEXITCODE = 0
        }

        Set-GitHubCloneCredentialHelper -RepoRoot '/tmp/example-repository'

        $script:cloneCredentialGitCalls.Count | Should -Be 2
        ($script:cloneCredentialGitCalls[0] -join ' ') |
            Should -Match 'config --local --replace-all credential\.helper'
        $script:cloneCredentialGitCalls[0][-1] | Should -Be ''
        ($script:cloneCredentialGitCalls[1] -join ' ') |
            Should -Match 'config --local --add credential\.helper !gh auth git-credential'
    }

    It 'creates a new repository without repeating the repository selection menu' {
        $script:createdRepository = [pscustomobject]@{
            name             = 'new-application'
            nameWithOwner    = 'example-owner/new-application'
            owner            = [pscustomobject]@{ login = 'example-owner' }
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        $script:existingRepositoryState = [pscustomobject]@{ IsConfigured = $false }

        Mock New-GitHubRepositoryInteractive { $script:createdRepository }
        Mock Get-GitHubRepoList { throw 'Repository listing must not run when creating a new repository.' }
        Mock Select-FromMenu { throw 'Repository selection must not prompt when creating a new repository.' }
        Mock Get-GitHubRepositoryIdentity {
            [pscustomobject]@{ OwnerId = 11; RepositoryId = 33; UseImmutableSubject = $true }
        }
        Mock Get-GitHubRepositoryExistingSetupState { $script:existingRepositoryState }
        Mock Invoke-GitHubCloneBaseBranchCheckout {}
        Mock gh { $global:LASTEXITCODE = 0 }
        Mock git { $global:LASTEXITCODE = 0 }

        $result = Initialize-GitHubApplicationRepositoryContext -NewSetupMode

        $result.RepoFullName | Should -Be 'example-owner/new-application'
        $result.IsNewRepository | Should -BeTrue
        Should -Invoke New-GitHubRepositoryInteractive -Times 1 -Exactly -ParameterFilter {
            $DefaultOwner -eq 'example-owner'
        }
        Should -Invoke Get-GitHubRepoList -Times 0 -Exactly
        Should -Invoke Select-FromMenu -Times 0 -Exactly
    }

    It 'continues full setup with the active GitHub account after switching from an invalid cached login' {
        $savedGhToken = $env:GH_TOKEN
        $savedGhEnterpriseToken = $env:GH_ENTERPRISE_TOKEN
        $env:GH_TOKEN = $null
        $env:GH_ENTERPRISE_TOKEN = $null
        $script:authenticationGhCalls = @()
        $script:activeGitHubAccount = $false
        $script:authenticationMenuCalls = 0
        try {
            Mock gh {
                $script:authenticationGhCalls += ,@($args)
                if ($args[0] -eq 'auth' -and $args[1] -eq 'status' -and $args -contains '--json') {
                    $global:LASTEXITCODE = 1
                    return @('expired_user', 'valid_user')
                }
                if ($args[0] -eq 'auth' -and $args[1] -eq 'switch') {
                    $script:activeGitHubAccount = $true
                    $global:LASTEXITCODE = 0
                    return
                }
                if ($args[0] -eq 'auth' -and $args[1] -eq 'status') {
                    $global:LASTEXITCODE = 1
                    return 'An invalid cached login remains.'
                }
                if ($args[0] -eq 'api' -and $args[-1] -eq '.login') {
                    if ($script:activeGitHubAccount) {
                        $global:LASTEXITCODE = 0
                        return 'valid_user'
                    }
                    $global:LASTEXITCODE = 1
                    return 'The active login is expired.'
                }
                if ($args[0] -eq 'api' -and $args[-1] -eq '.id') {
                    $global:LASTEXITCODE = 0
                    return '42'
                }

                throw 'Unexpected GitHub CLI command.'
            }
            Mock Select-FromMenu {
                $script:authenticationMenuCalls++
                if ($script:authenticationMenuCalls -eq 1) { return 1 }
                return 0
            }
            Mock Get-AuthToken {
                if ($ListAccountsOnly) {
                    return @('azure@example.com')
                }
                return [pscustomobject]@{
                    AccessToken = 'azure-token'
                    Account = [pscustomobject]@{ Username = 'azure@example.com' }
                    TenantId = 'tenant'
                }
            }
            Mock Assert-ValidTenantIdentifier {}
            Mock Invoke-GitHubCliAuthenticationCommand { throw 'Full setup should reuse the active GitHub account.' }

            Connect-GitHubLauncherAccount -SwitchAccount | Should -Be 'valid_user'
            $result = Initialize-GitHubSetupAuthentication -TenantId 'tenant'

            $result.GitHubUser | Should -Be 'valid_user'
            $script:activeGitHubAccount | Should -BeTrue
            $script:authenticationMenuCalls | Should -Be 3
            Should -Invoke Invoke-GitHubCliAuthenticationCommand -Times 0 -Exactly
        }
        finally {
            $env:GH_TOKEN = $savedGhToken
            $env:GH_ENTERPRISE_TOKEN = $savedGhEnterpriseToken
        }
    }

    It 'rejects new-repository setup combined with existing repository options' {
        { Initialize-GitHubApplicationRepositoryContext -NewSetupMode -ExistingSetupMode } |
            Should -Throw '*NewSetupMode cannot be combined*'
        { Initialize-GitHubApplicationRepositoryContext -NewSetupMode -ApplyConfig } |
            Should -Throw '*NewSetupMode cannot be combined*'
        { Initialize-GitHubApplicationRepositoryContext -NewSetupMode -RepoFullName 'owner/app' } |
            Should -Throw '*NewSetupMode cannot be combined*'
    }
}

Describe 'Azure DevOps organization selection' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-azdo.ps1'
        $definition = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Initialize-AzDoOrganization'
        }, $false)
        Set-Item -Path 'Function:Initialize-AzDoOrganization' -Value $definition.Body.GetScriptBlock()
        $organizationListDefinition = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-AzDoOrganizationList'
        }, $false)
        Set-Item -Path 'Function:Get-AzDoOrganizationList' -Value $organizationListDefinition.Body.GetScriptBlock()
        function Set-VSTeamAccount {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty test command stub; it performs no account or service mutation.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Account, $SecurePersonalAccessToken, [switch]$UseBearerToken, [switch]$Force)
        }
    }

    BeforeEach {
        $script:secureToken = [System.Security.SecureString]::new()
        $script:previousAdoAccessToken = Get-Variable -Name adoAccessToken -Scope Global -ErrorAction SilentlyContinue
        Set-Variable -Name adoAccessToken -Value ([pscustomobject]@{ Token = '' }) -Scope Global
        Mock Invoke-WithErrorHandling { & $ScriptBlock }
        Mock Test-SetupDebugEnabled { $true }
        Mock Write-SetupDebug {}
    }

    AfterEach {
        if ($script:previousAdoAccessToken) {
            Set-Variable -Name adoAccessToken -Value $script:previousAdoAccessToken.Value -Scope Global
        }
        else {
            Remove-Variable -Name adoAccessToken -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It 'deduplicates organizations and disambiguates duplicate names in the selection menu' {
        $script:organizationMenuItems = @()
        Mock Invoke-RestMethod {
            if ($Uri -like '*profiles/me*') {
                return [pscustomobject]@{ publicAlias = 'member-alias' }
            }

            [pscustomobject]@{
                value = @(
                    [pscustomobject]@{ accountId = 'organization-id'; accountName = 'Example'; accountUri = 'https://dev.azure.com/example' }
                    [pscustomobject]@{ accountId = 'organization-id'; accountName = 'Example'; accountUri = 'https://dev.azure.com/duplicate' }
                    [pscustomobject]@{ accountId = $null; accountUri = 'https://dev.azure.com/example-alt'; accountName = 'Example' }
                    [pscustomobject]@{ accountId = $null; accountUri = $null; accountName = 'Solo' }
                )
            }
        }
        Mock Select-FromMenu {
            $script:organizationMenuItems = @($Items)
            0
        }
        Mock Set-VSTeamAccount {}

        $organization = Initialize-AzDoOrganization

        $organization.Name | Should -Be 'Example'
        $organization.Uri | Should -Be 'https://dev.azure.com/example'
        $script:organizationMenuItems | Should -Contain 'Example (https://dev.azure.com/example)'
        $script:organizationMenuItems | Should -Contain 'Example (https://dev.azure.com/example-alt)'
        $script:organizationMenuItems | Should -Contain 'Solo'
        Should -Invoke Set-VSTeamAccount -Times 1 -Exactly -ParameterFilter {
            $Account -eq 'Example' -and $UseBearerToken -and $Force
        }
    }

    It 'returns without configuring VSTeam when the organization menu is cancelled' {
        Mock Invoke-RestMethod {
            if ($Uri -like '*profiles/me*') {
                return [pscustomobject]@{ publicAlias = $null; id = 'member-id' }
            }

            [pscustomobject]@{
                value = @(
                    [pscustomobject]@{ accountId = 'organization-id'; accountName = 'Example'; accountUri = 'https://dev.azure.com/example' }
                )
            }
        }
        Mock Select-FromMenu { $null }
        Mock Set-VSTeamAccount {}

        Initialize-AzDoOrganization | Should -BeNullOrEmpty

        Should -Invoke Set-VSTeamAccount -Times 0 -Exactly
    }

    It 'connects directly with a supplied organization name for headless setup' {
        Mock Select-FromMenu { throw 'The organization menu must not run for a supplied organization name.' }
        Mock Invoke-RestMethod { throw 'The discovery API must not run for a supplied organization name.' }
        Mock Set-VSTeamAccount {}
        Set-Variable -Name adoAccessToken -Value ([pscustomobject]@{ Token = 'example-bearer-token' }) -Scope Global

        $organization = Initialize-AzDoOrganization -OrganizationName 'contoso'

        $organization.Name | Should -Be 'contoso'
        $organization.Uri | Should -Be 'https://dev.azure.com/contoso'
        Should -Invoke Set-VSTeamAccount -Times 1 -Exactly -ParameterFilter {
            $Account -eq 'contoso' -and $UseBearerToken -and $Force
        }
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }
}

Describe 'Azure DevOps project creation' {
    BeforeAll {
        . (Join-Path $repoRoot 'setup/azdo/organization-and-project-setup.ps1')
        function Get-VSTeamProcess { throw 'An unmocked process request must not run.' }
        function Add-VSTeamProject {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($ProjectName, $ProcessTemplate, $Visibility)
        }
    }

    BeforeEach {
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Write-Section {}
        Mock Get-VSTeamProcess {
            [pscustomobject]@{ name = 'Scrum'; id = 'scrum-id' }
            [pscustomobject]@{ name = 'Agile'; id = 'agile-id' }
        }
        Mock Add-VSTeamProject { [pscustomobject]@{ name = $ProjectName; id = 'project-id' } }
        Mock Select-FromMenu { 1 }
        Mock Read-YesNo { $true }
    }

    It 'creates a private project with the chosen process after confirmation' {
        (New-AzDoProject -Organization 'contoso' -ProjectName ' Sample ').id | Should -Be 'project-id'

        Should -Invoke Add-VSTeamProject -Times 1 -Exactly -ParameterFilter {
            $ProjectName -eq 'Sample' -and $ProcessTemplate -eq 'Scrum' -and $Visibility -eq 'private'
        }
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter {
            $DefaultNo -and ($PromptGuidanceLines -join ' ') -match 'happens immediately'
        }
    }

    It 'keeps Agile when the process menu is cancelled' {
        Mock Select-FromMenu { $null }
        New-AzDoProject -Organization 'contoso' -ProjectName 'Sample' | Should -Not -BeNullOrEmpty
        Should -Invoke Add-VSTeamProject -Times 1 -Exactly -ParameterFilter { $ProcessTemplate -eq 'Agile' }
    }

    It 'creates nothing when the project is not confirmed, named or allowed a process' {
        { New-AzDoProject -Organization 'contoso' -ProjectName ' ' } | Should -Throw '*cannot be empty*'
        New-AzDoProject -Organization 'contoso' -ProjectName 'Sample' -WhatIf | Should -BeNullOrEmpty
        Mock Read-YesNo { $false }
        { New-AzDoProject -Organization 'contoso' -ProjectName 'Sample' } | Should -Throw '*was not confirmed*'
        Mock Get-VSTeamProcess {}
        { New-AzDoProject -Organization 'contoso' -ProjectName 'Sample' } | Should -Throw '*Unable to list Azure DevOps processes*'
        Should -Invoke Add-VSTeamProject -Times 0 -Exactly
    }

    It 'reports a creation that returns no project' {
        Mock Add-VSTeamProject {}
        { New-AzDoProject -Organization 'contoso' -ProjectName 'Sample' } | Should -Throw '*returned no result*'
    }

    It 'reads the organization name from <Text>' -ForEach @(
        @{ Text = 'contoso' }
        @{ Text = ' https://dev.azure.com/contoso/ ' }
        @{ Text = 'https://contoso.visualstudio.com/' }
    ) {
        ConvertTo-AzDoOrganizationName -InputText $Text | Should -Be 'contoso'
    }
}

Describe 'Provider cleanup failure handling' {
    BeforeAll {
        foreach ($provider in @(
            @{ Path = 'setup-azdo.ps1'; Name = 'New-AzDoRepoWorkingTree' }
            @{ Path = 'setup-github.ps1'; Name = 'Get-GitHubEnvironmentCapability' }
        )) {
            $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint $provider.Path
            $definition = $ast.Find({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $provider.Name
            }, $false)
            Set-Item -Path "Function:$($provider.Name)" -Value $definition.Body.GetScriptBlock()
        }
        Set-Item -Path 'Function:git' -Value { throw 'Unmocked Git call' }
        function Invoke-TestGhApiCleanupStub {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Endpoint, $Method, $Body, [switch]$AllowNotFound)
        }
        Set-Item -Path 'Function:Invoke-GhApi' -Value (Get-Command -Name Invoke-TestGhApiCleanupStub -CommandType Function).ScriptBlock
    }

    BeforeEach {
        $script:savedCleanupExitCode = $global:LASTEXITCODE
        $script:savedCleanupTemp = $env:TEMP
        # Clone/probe cleanup is production behavior; any created folders must belong to Pester.
        $env:TEMP = $TestDrive
    }

    AfterEach {
        $global:LASTEXITCODE = $script:savedCleanupExitCode
        $env:TEMP = $script:savedCleanupTemp
    }

    It 'preserves the original clone failure when temporary-folder cleanup also fails' {
        Mock git { $global:LASTEXITCODE = 1; 'Original clone failure' }
        Mock Remove-Item { throw 'fake-cleanup-secret' }
        Mock Test-Path { $false }
        $previousPreference = $ErrorActionPreference
        { New-AzDoRepoWorkingTree -TargetRepo ([pscustomobject]@{ Name = 'repo'; remoteUrl = 'https://example.invalid/repo' }) -AccessToken fake-token -Confirm:$false } |
            Should -Throw '*Original clone failure*'
        $ErrorActionPreference | Should -Be $previousPreference
        Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { $ErrorAction -eq 'Stop' }
    }

    It 'preserves successful capability results and emits a nonsensitive cleanup diagnostic' {
        Mock Invoke-GhApi {} -ParameterFilter { $Method -eq 'PUT' }
        Mock Invoke-GhApi { throw 'fake-cleanup-secret' } -ParameterFilter { $Method -eq 'DELETE' }
        $output = @(Get-GitHubEnvironmentCapability -Owner owner -Repo repo -ApprovalReviewerId 7 -Verbose 4>&1)
        $result = $output | Where-Object { $_ -isnot [System.Management.Automation.VerboseRecord] }
        $result.EnvironmentsAvailable | Should -BeTrue
        $result.ApprovalsAvailable | Should -BeTrue
        $messages = @($output | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] })
        $messages.Message | Should -Contain 'Could not remove the temporary environment probe; continuing cleanup.'
        ($messages | Out-String) | Should -Not -Match 'fake-cleanup-secret'
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter { $Method -eq 'DELETE' -and $AllowNotFound }
    }

    It 'reports an unavailable probe and still attempts cleanup' {
        Mock Invoke-GhApi { throw 'Environments unavailable' } -ParameterFilter { $Method -eq 'PUT' }
        Mock Invoke-GhApi {} -ParameterFilter { $Method -eq 'DELETE' }
        $result = Get-GitHubEnvironmentCapability -Owner owner -Repo repo
        $result.EnvironmentsAvailable | Should -BeFalse
        $result.Message | Should -Match 'Environments unavailable'
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter { $Method -eq 'DELETE' }
    }
}

Describe 'HTTP missing-resource classification' {
    It 'recognizes only HTTP 404, including wrapped exceptions' -ForEach @(
        @{ Status = 404; Expected = $true; Wrapped = $false }
        @{ Status = 404; Expected = $true; Wrapped = $true }
        @{ Status = 403; Expected = $false; Wrapped = $false }
        @{ Status = 500; Expected = $false; Wrapped = $true }
    ) {
        $exception = [Microsoft.PowerShell.Commands.HttpResponseException]::new('Failure', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]$Status))
        if ($Wrapped) { $exception = [System.Exception]::new('Wrapped failure', $exception) }
        $record = [System.Management.Automation.ErrorRecord]::new($exception, 'Probe', [System.Management.Automation.ErrorCategory]::NotSpecified, $null)
        Test-SetupResourceNotFound -ErrorRecord $record | Should -Be $Expected
    }

    It 'does not infer absence from exception text' {
        $record = [System.Management.Automation.ErrorRecord]::new([System.Exception]::new('Resource not found or request failed'), 'Probe', [System.Management.Automation.ErrorCategory]::NotSpecified, $null)
        Test-SetupResourceNotFound -ErrorRecord $record | Should -BeFalse
    }
}

Describe 'Generated GitHub workflow files' {
    BeforeAll {
        $policy = Import-PowerShellDataFile (Join-Path $repoRoot 'scripts/powershell-validation.psd1')
        Import-Module powershell-yaml -RequiredVersion $policy.Tools['powershell-yaml']
        $actionlintCommand = Get-Command actionlint -ErrorAction SilentlyContinue
        $script:actionlintPath = if ($null -ne $actionlintCommand) { $actionlintCommand.Source } else { $null }
        if ($env:ACTIONLINT_REQUIRED -eq 'true' -and -not $script:actionlintPath) {
            throw 'ACTIONLINT_REQUIRED is true, but actionlint was not found on PATH.'
        }
        # Optional locally, mandatory when ACTIONLINT_REQUIRED is set above; validate via stdin
        # so linting sees the generated text without depending on the test process's location.
        function Assert-GeneratedWorkflowActionlint {
            param([Parameter(Mandatory)][string]$Content)
            if (-not $script:actionlintPath) { return }
            $output = @($Content | & $script:actionlintPath - 2>&1)
            $exitCode = $LASTEXITCODE
            if ($exitCode -ne 0) {
                throw "actionlint rejected a generated workflow: $($output -join [Environment]::NewLine)"
            }
        }
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        foreach ($name in @('Get-GitHubSecretsJsonBody', 'Test-GitHubWorkflowPackageDeployerEnabled', 'Update-BuildWorkflowInRepoClone', 'Update-DeployWorkflowInRepoClone', 'Update-EnvironmentAnalysisWorkflowInRepoClone', 'Update-ExportWorkflowInRepoClone', 'Update-ImportWorkflowInRepoClone', 'Update-TestWorkflowInRepoClone', 'Get-SecretJsonInputBlock', 'Get-SecretJsonBlockContent', 'Merge-SecretJsonInput')) {
            $definition = $ast.Find({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
            }, $false)
            Set-Item -Path "Function:$name" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        $workingRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $workingRoot | Out-Null
    }

    It 'generates build validation inputs and safely quotes the environment' -ForEach @(
        @{ Enabled = $true }
        @{ Enabled = $false }
    ) {
        $runtimeSecretNames = if ($Enabled) { @('DataverseEnvVar_contoso_APIKey', 'CONTOSO_CMR_READERS') } else { @() }
        Update-BuildWorkflowInRepoClone -RepoRoot $workingRoot -SharedWorkflowRepository owner/shared -SharedWorkflowReference stable -BuildEnvironmentName "Build's" -BuildValidationEnabled $Enabled -DataverseRuntimeSecretNames $runtimeSecretNames
        $content = Get-Content (Join-Path $workingRoot '.github/workflows/BUILD.yml') -Raw
        $workflow = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedWorkflowActionlint -Content $content
        $content | Should -Match 'uses: owner/shared/.github/actions/build@stable'
        $content | Should -Match 'alm4dataverse-export-build'
        $content | Should -Match "shared-template-version: '15'"
        $content | Should -Match 'ALM4Dataverse BUILD branch=\{0\} sha=\{1\}'
        # The run name has four placeholders; the fourth argument keeps GitHub's
        # format() from rejecting the workflow before any job starts.
        $buildNameLine = @($content -split "`n" | Where-Object { $_ -match '^\s+build-name:' }) | Select-Object -First 1
        $buildNameLine | Should -Match 'github\.run_number'
        if ($Enabled) {
            $content | Should -Match "name: 'Build''s'"
            $content | Should -Match 'AZURE_CLIENT_SECRET'
            $content | Should -Match "toJSON\(secrets\['DataverseEnvVar_contoso_APIKey'\]\)"
            $content | Should -Match "toJSON\(secrets\['CONTOSO_CMR_READERS'\]\)"
            $workflow.jobs['build'].concurrency.group | Should -Be "alm4dataverse-environment-Build's"
            $workflow.jobs['build'].concurrency.'cancel-in-progress' | Should -BeFalse
        }
        else {
            $content | Should -Match "environment-name: ''"
            $content | Should -Not -Match 'AZURE_CLIENT_SECRET'
            @($workflow.jobs['build'].Keys) | Should -Not -Contain 'concurrency'
        }
        Update-BuildWorkflowInRepoClone -RepoRoot $workingRoot -SharedWorkflowRepository owner/shared -SharedWorkflowReference stable -BuildEnvironmentName "Build's" -BuildValidationEnabled $Enabled -DataverseRuntimeSecretNames $runtimeSecretNames
        Get-Content (Join-Path $workingRoot '.github/workflows/BUILD.yml') -Raw | Should -Be $content
    }

    It 'uses a Windows runner for BUILD and DEPLOY when Package Deployer is enabled' {
        Set-Content -LiteralPath (Join-Path $workingRoot 'alm-config.psd1') -Value '@{ usePackageDeployer = $true }'

        Update-BuildWorkflowInRepoClone -RepoRoot $workingRoot -SharedWorkflowRepository owner/shared -SharedWorkflowReference stable -BuildEnvironmentName '' -BuildValidationEnabled $false
        $buildContent = Get-Content (Join-Path $workingRoot '.github/workflows/BUILD.yml') -Raw
        $null = ConvertFrom-Yaml -Yaml $buildContent -ErrorAction Stop
        Assert-GeneratedWorkflowActionlint -Content $buildContent
        $buildContent | Should -Match 'runs-on: ''windows-latest'''

        Update-DeployWorkflowInRepoClone -RepoRoot $workingRoot -Branch main -DeploymentEnvironments @([pscustomobject]@{ ShortName = 'TEST' }) -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable
        $deployContent = Get-Content (Join-Path $workingRoot '.github/workflows/DEPLOY-main.yml') -Raw
        Assert-GeneratedWorkflowActionlint -Content $deployContent
        $deployContent | Should -Match 'runs-on: ''windows-latest'''
    }

    It 'rejects a non-Boolean usePackageDeployer while generating workflows' {
        Set-Content -LiteralPath (Join-Path $workingRoot 'alm-config.psd1') -Value '@{ usePackageDeployer = ''true'' }'

        { Update-BuildWorkflowInRepoClone -RepoRoot $workingRoot -SharedWorkflowRepository owner/shared -SharedWorkflowReference stable -BuildEnvironmentName '' -BuildValidationEnabled $false } |
            Should -Throw '*usePackageDeployer must be*'
    }

    It 'keeps an explicitly configured GitHub runner for Package Deployer' {
        Set-Content -LiteralPath (Join-Path $workingRoot 'alm-config.psd1') -Value '@{ usePackageDeployer = $true }'
        $runnerConfiguration = [ordered]@{
            GitHub = @{
                default = @{ runsOn = @('self-hosted', 'windows', 'dataverse') }
            }
        }
        Set-Variable -Name SetupRunnerConfiguration -Scope Script -Value $runnerConfiguration
        try {
            Update-BuildWorkflowInRepoClone -RepoRoot $workingRoot -SharedWorkflowRepository owner/shared -SharedWorkflowReference stable -BuildEnvironmentName '' -BuildValidationEnabled $false
        }
        finally {
            Remove-Variable -Name SetupRunnerConfiguration -Scope Script -ErrorAction SilentlyContinue
        }

        $buildContent = Get-Content (Join-Path $workingRoot '.github/workflows/BUILD.yml') -Raw
        $buildContent | Should -Match "runs-on: \['self-hosted', 'windows', 'dataverse'\]"
    }

    It 'serializes branch-mapped BUILD validation deployments per environment' {
        $branchMap = [ordered]@{ main = 'TEST'; 'release/1.0' = 'QA' }
        Update-BuildWorkflowInRepoClone `
            -RepoRoot $workingRoot `
            -SharedWorkflowRepository owner/shared `
            -SharedWorkflowReference stable `
            -BuildEnvironmentName '' `
            -BuildValidationEnabled $true `
            -BuildValidationEnvironments $branchMap
        $path = Join-Path $workingRoot '.github/workflows/BUILD.yml'
        $content = Get-Content -LiteralPath $path -Raw
        $workflow = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedWorkflowActionlint -Content $content
        $workflow.jobs['build-validation'].concurrency.group | Should -Match "format\('alm4dataverse-environment-\{0\}', fromJSON"
        $workflow.jobs['build-validation'].concurrency.group | Should -Match 'github\.ref_name'
        $workflow.jobs['build-validation'].concurrency.'cancel-in-progress' | Should -BeFalse
        @($workflow.jobs['build'].Keys) | Should -Not -Contain 'concurrency'
    }

    It 'chains deployment stages with stable unique job IDs in <Mode> mode' -ForEach @(
        @{ Mode = 'manual-gate-tag' }
        @{ Mode = 'environment-approval' }
    ) {
        $environments = @('QA', 'qa!', '!!!', "Prod's") | ForEach-Object { [pscustomobject]@{ ShortName = $_ } }
        Update-DeployWorkflowInRepoClone -RepoRoot $workingRoot -Branch main -DeploymentEnvironments @($environments) -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable -PromotionMode $Mode -DataverseRuntimeSecretNames @('DataverseEnvVar_contoso_APIKey')
        $content = Get-Content (Join-Path $workingRoot '.github/workflows/DEPLOY-main.yml') -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedWorkflowActionlint -Content $content
        $content | Should -Match 'deploy-qa:'
        $content | Should -Match 'deploy-qa-2:'
        $content | Should -Match 'deploy-stage-3:'
        $content | Should -Match 'needs: deploy-qa-2'
        $content | Should -Match "environment: 'Prod''s'"
        $content | Should -Match 'ALM4Dataverse DEPLOY branch=\{0\} sha=\{1\} build=\{2\}'
        $content | Should -Match "toJSON\(secrets\['DataverseEnvVar_contoso_APIKey'\]\)"
        $content | Should -Match "previous-environment-name: 'QA'"
        $workflow = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        $workflow.jobs['deploy-qa'].concurrency.group | Should -Be 'alm4dataverse-environment-QA'
        $workflow.jobs['deploy-qa'].concurrency.'cancel-in-progress' | Should -BeFalse
        $workflow.jobs['deploy-qa-2'].concurrency.group | Should -Be 'alm4dataverse-environment-qa!'
        $workflow.jobs['deploy-qa-2'].concurrency.'cancel-in-progress' | Should -BeFalse
        $workflow.jobs['deploy-stage-3'].concurrency.'cancel-in-progress' | Should -BeFalse
        $workflow.jobs["deploy-prod-s"].concurrency.group | Should -Be "alm4dataverse-environment-Prod's"
        $workflow.jobs["deploy-prod-s"].concurrency.'cancel-in-progress' | Should -BeFalse
        if ($Mode -eq 'environment-approval') {
            $content | Should -Match 'alm4dataverse-build-deploy-main'
            $content | Should -Match "needs\['deploy-qa'\].result == 'success'"
        }

        else {
            $content | Should -Not -Match 'repository_dispatch:'
            $content | Should -Match 'type: choice'
        }
        Update-DeployWorkflowInRepoClone -RepoRoot $workingRoot -Branch main -DeploymentEnvironments @() -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable
        Test-Path (Join-Path $workingRoot '.github/workflows/DEPLOY-main.yml') | Should -BeFalse
        Update-DeployWorkflowInRepoClone -RepoRoot $workingRoot -Branch main -DeploymentEnvironments @() -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable
        Test-Path (Join-Path $workingRoot '.github/workflows/DEPLOY-main.yml') | Should -BeFalse
    }

    It 'generates one read-only scheduled workflow for every configured branch and environment' {
        $definitions = @(
            [pscustomobject]@{
                BranchName = 'main'
                DeploymentEnvironments = @(
                    [pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $true }
                    [pscustomobject]@{ ShortName = 'PROD'; ScheduledAnalysisEnabled = $false }
                )
            }
            [pscustomobject]@{
                BranchName = 'release/1.0'
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'QA'; ScheduledAnalysisEnabled = $true })
            }
        )
        Update-EnvironmentAnalysisWorkflowInRepoClone `
            -RepoRoot $workingRoot `
            -BranchDefinitions $definitions `
            -SharedWorkflowRepository owner/shared `
            -SharedWorkflowRef stable `
            -DataverseRuntimeSecretNames @('DataverseEnvVar_contoso_APIKey')

        $path = Join-Path $workingRoot '.github/workflows/COMPARE.yml'
        $content = Get-Content -LiteralPath $path -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedWorkflowActionlint -Content $content
        $content | Should -Match '(?m)^name: COMPARE\s*$'
        $content | Should -Match "cron: '17 3 \* \* \*'"
        $content | Should -Match 'actions: read'
        $content | Should -Match 'contents: read'
        $content | Should -Not -Match 'contents: write'
        $content | Should -Match 'id-token: write'
        $content | Should -Match 'main / TEST'
        $content | Should -Match 'main / PROD'
        $content | Should -Match 'release/1.0 / QA'
        $content | Should -Match 'environment-analysis-release-1\.0-QA'
        $content | Should -Match "if: github.event_name == 'schedule' \|\| \(github.event_name == 'workflow_dispatch' && inputs.target == 'main / TEST'\)"
        $content | Should -Match "if: github.event_name == 'workflow_dispatch' && inputs.target == 'main / PROD'"
        $content | Should -Match "if: github.event_name == 'schedule' \|\| \(github.event_name == 'workflow_dispatch' && inputs.target == 'release/1.0 / QA'\)"
        $content | Should -Not -Match 'matrix\.'
        $content | Should -Match 'uses: owner/shared/.github/actions/analyze-environment@stable'
        $content | Should -Match '(?m)^\s+uses: actions/upload-artifact@[0-9a-f]{40} # v\d+\.\d+\.\d+\s*$'
        $content | Should -Not -Match 'uses: actions/upload-artifact@v\d+'
        $content | Should -Match "toJSON\(secrets\['DataverseEnvVar_contoso_APIKey'\]\)"
        $workflow = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        $workflow.jobs['analyze_1'].environment.name | Should -Be 'TEST'
        $workflow.jobs['analyze_1'].environment.deployment | Should -BeFalse
        Update-EnvironmentAnalysisWorkflowInRepoClone `
            -RepoRoot $workingRoot `
            -BranchDefinitions @() `
            -SharedWorkflowRepository owner/shared `
            -SharedWorkflowRef stable
        Test-Path -LiteralPath $path | Should -BeFalse
    }

    It 'bounds long environment analysis artifact names with deterministic hashes' {
        $longBranch = 'feature/' + ('a' * 170)
        $longEnvironment = 'TEST_' + ('b' * 110)
        $definitions = @(
            [pscustomobject]@{
                BranchName = $longBranch
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = $longEnvironment; ScheduledAnalysisEnabled = $false })
            }
            [pscustomobject]@{
                BranchName = $longBranch + '-2'
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = $longEnvironment; ScheduledAnalysisEnabled = $false })
            }
        )
        Update-EnvironmentAnalysisWorkflowInRepoClone -RepoRoot $workingRoot -BranchDefinitions $definitions -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable
        $path = Join-Path $workingRoot '.github/workflows/COMPARE.yml'
        $firstContent = Get-Content -LiteralPath $path -Raw
        $workflow = ConvertFrom-Yaml -Yaml $firstContent -ErrorAction Stop
        $names = foreach ($jobId in @('analyze_1', 'analyze_2')) {
            $step = @($workflow.jobs[$jobId].steps | Where-Object { $_['name'] -eq 'Upload environment analysis report' } | Select-Object -First 1)
            [string]$step[0].with.name
        }
        @($names).Count | Should -Be 2
        foreach ($name in $names) {
            $name.Length | Should -BeLessOrEqual 256
            $name | Should -Match '^environment-analysis-.*-[0-9a-f]{8}$'
        }
        $names[0] | Should -Not -Be $names[1]
        Update-EnvironmentAnalysisWorkflowInRepoClone -RepoRoot $workingRoot -BranchDefinitions $definitions -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable
        Get-Content -LiteralPath $path -Raw | Should -Be $firstContent
    }

    It 'keeps manual comparisons available without scheduling opted-out targets' {
        $definitions = @([pscustomobject]@{
                BranchName = 'main'
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'QA'; ScheduledAnalysisEnabled = $false })
            })
        Update-EnvironmentAnalysisWorkflowInRepoClone `
            -RepoRoot $workingRoot `
            -BranchDefinitions $definitions `
            -SharedWorkflowRepository owner/shared `
            -SharedWorkflowRef stable

        $content = Get-Content -LiteralPath (Join-Path $workingRoot '.github/workflows/COMPARE.yml') -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedWorkflowActionlint -Content $content
        $content | Should -Not -Match '(?m)^\s+schedule:'
        $content | Should -Match 'workflow_dispatch:'
        $content | Should -Match "if: github.event_name == 'workflow_dispatch' && inputs.target == 'main / QA'"
    }

    It 'preserves status-aware predecessor guards in <Mode> mode' -ForEach @(
        @{ Mode = 'manual-gate-tag' }
        @{ Mode = 'environment-approval' }
    ) {
        $environments = @([pscustomobject]@{ ShortName = 'TEST-main' }, [pscustomobject]@{ ShortName = 'PROD' })
        Update-DeployWorkflowInRepoClone -RepoRoot $workingRoot -Branch main -DeploymentEnvironments $environments -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable -PromotionMode $Mode
        $content = Get-Content (Join-Path $workingRoot '.github/workflows/DEPLOY-main.yml') -Raw
        Assert-GeneratedWorkflowActionlint -Content $content
        $workflow = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        $condition = [string]$workflow.jobs['deploy-prod']['if']
        $condition | Should -Match '!cancelled\(\)'
        $workflow.jobs['deploy-prod'].needs | Should -Be 'deploy-test-main'
        if ($Mode -eq 'environment-approval') {
            $condition | Should -Match "needs\['deploy-test-main'\].result == 'success'"
        }
    }

    It 'gates manual-gate-tag deployments on the selected target environment' {
        Update-DeployWorkflowInRepoClone -RepoRoot $workingRoot -Branch main -DeploymentEnvironments @([pscustomobject]@{ ShortName = 'TEST' }, [pscustomobject]@{ ShortName = 'PROD' }) -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable -PromotionMode 'manual-gate-tag'
        $workflow = Get-Content (Join-Path $workingRoot '.github/workflows/DEPLOY-main.yml') -Raw | ConvertFrom-Yaml
        $condition = [string]$workflow.jobs['deploy-prod']['if']
        $condition | Should -Match '!cancelled\(\)'
        $condition | Should -Match "inputs.target-environment == 'PROD'"
        $workflow.jobs['deploy-prod'].needs | Should -Be 'deploy-test'
    }

    It 'regenerates EXPORT and IMPORT with the shared ref and template version' {
        Update-ExportWorkflowInRepoClone -RepoRoot $workingRoot -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable -DataverseRuntimeSecretNames @('DataverseEnvVar_contoso_APIKey')
        Update-ImportWorkflowInRepoClone -RepoRoot $workingRoot -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable -DataverseRuntimeSecretNames @('DataverseEnvVar_contoso_APIKey')

        $exportContent = Get-Content (Join-Path $workingRoot '.github/workflows/EXPORT.yml') -Raw
        $importContent = Get-Content (Join-Path $workingRoot '.github/workflows/IMPORT.yml') -Raw
        $null = ConvertFrom-Yaml -Yaml $exportContent -ErrorAction Stop
        $null = ConvertFrom-Yaml -Yaml $importContent -ErrorAction Stop
        Assert-GeneratedWorkflowActionlint -Content $exportContent
        Assert-GeneratedWorkflowActionlint -Content $importContent

        $exportContent | Should -Match 'uses: owner/shared/.github/actions/export@stable'
        $templateVersion = Get-AlmSharedTemplateVersion
        $exportContent | Should -Match ("shared-template-version: '{0}'" -f [regex]::Escape($templateVersion))
        $exportContent | Should -Match 'WORKFLOW_DISPATCH_TOKEN'
        $exportContent | Should -Match "toJSON\(secrets\['DataverseEnvVar_contoso_APIKey'\]\)"
        $importContent | Should -Match 'uses: owner/shared/.github/actions/import@stable'
        $importContent | Should -Match ("shared-template-version: '{0}'" -f [regex]::Escape($templateVersion))
        $importContent | Should -Match "toJSON\(secrets\['DataverseEnvVar_contoso_APIKey'\]\)"
        $importContent | Should -Match '(?ms)workflow_dispatch:\s+inputs:\s+source-commit:.*?required: false'
        $importContent | Should -Match "source-commit: .*inputs\['source-commit'\]"
        $importContent | Should -Not -Match 'WORKFLOW_DISPATCH_TOKEN'
        $exportWorkflow = ConvertFrom-Yaml -Yaml $exportContent -ErrorAction Stop
        $importWorkflow = ConvertFrom-Yaml -Yaml $importContent -ErrorAction Stop
        $exportWorkflow.jobs.export.concurrency.group | Should -Match "alm4dataverse-environment-.*Dev-\{0\}.*github\.ref_name"
        $exportWorkflow.jobs.export.concurrency.'cancel-in-progress' | Should -BeFalse
        $importWorkflow.jobs.import.concurrency.group | Should -Be $exportWorkflow.jobs.export.concurrency.group
        $importWorkflow.jobs.import.concurrency.'cancel-in-progress' | Should -BeFalse
        $importActionContent = Get-Content (Join-Path $repoRoot '.github/actions/import/action.yml') -Raw
        $importActionContent | Should -Match 'Verify source commit is on the selected branch'
        $importActionContent | Should -Match 'merge-base --is-ancestor'
        $importActionContent | Should -Match 'ref: \$\{\{ github.ref \}\}'

        Update-ExportWorkflowInRepoClone -RepoRoot $workingRoot -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable
        Get-Content (Join-Path $workingRoot '.github/workflows/EXPORT.yml') -Raw | Should -Be $exportContent
    }

    It 'maps certificate secrets when certificate authentication is selected' {
        $workingRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $workingRoot -Force | Out-Null

        Update-TestWorkflowInRepoClone `
            -RepoRoot $workingRoot `
            -SharedWorkflowRepository 'owner/shared' `
            -SharedWorkflowRef 'stable' `
            -Playwright ([ordered]@{ enabled = $true; devWorkflow = $true; accounts = @('maker'); accountAuthentication = 'Certificate' }) `
            -DefaultBranch 'main'

        $content = Get-Content (Join-Path $workingRoot '.github/workflows/TEST.yml') -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        $content | Should -Match 'ALM_TEST_MAKER_CERTIFICATE'
        $content | Should -Match 'ALM_TEST_MAKER_CERTIFICATE_PASSWORD'
        $content | Should -Not -Match 'ALM_TEST_MAKER_PASSWORD'
    }

    It 'generates a manual TEST workflow with only configured account secrets' {
        $workingRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $workingRoot -Force | Out-Null
        $playwright = [ordered]@{ enabled = $true; devWorkflow = $true; accounts = @('maker', 'approver') }

        Update-TestWorkflowInRepoClone `
            -RepoRoot $workingRoot `
            -SharedWorkflowRepository 'owner/shared' `
            -SharedWorkflowRef 'stable' `
            -Playwright $playwright `
            -DefaultBranch 'main'

        $content = Get-Content (Join-Path $workingRoot '.github/workflows/TEST.yml') -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        $content | Should -Match 'name: TEST'
        $content | Should -Match 'ALM_TEST_MAKER_PASSWORD'
        $content | Should -Match 'ALM_TEST_APPROVER_TOTP_SECRET'
        $content | Should -Not -Match 'AZURE_CLIENT_SECRET'
        $content | Should -Match "shared-template-version: '15'"

        Update-TestWorkflowInRepoClone `
            -RepoRoot $workingRoot `
            -SharedWorkflowRepository 'owner/shared' `
            -SharedWorkflowRef 'stable' `
            -Playwright ([ordered]@{ enabled = $false }) `
            -DefaultBranch 'main'
        Test-Path (Join-Path $workingRoot '.github/workflows/TEST.yml') | Should -BeFalse
    }

    It 'keeps secret-input merges byte-stable for <Label> generated newlines' -ForEach @(
        @{ Label = 'LF'; Newline = "`n" }
        @{ Label = 'CRLF'; Newline = "`r`n" }
        @{ Label = 'mixed'; Newline = "`n" }
    ) {
        $lines = @('jobs:', '  build:', '    with:', '      environment-name: DEV', '      secrets-json: >-', '        {"VALUE": "${{ secrets.VALUE }}"}')
        $generated = $lines -join $Newline
        if ($Label -eq 'mixed') { $generated = $generated.Replace('    with:' + "`n", '    with:' + "`r`n") }
        $first = Merge-SecretJsonInput -ExistingContent '' -GeneratedContent $generated
        $second = Merge-SecretJsonInput -ExistingContent $first -GeneratedContent $generated
        $second | Should -BeExactly $first
        $first | Should -BeExactly ($lines -join [Environment]::NewLine)
    }

    It 'carries custom secrets from a single job into every job of the branch-aware BUILD split' {
        $existing = @'
jobs:
    build:
        runs-on: ubuntu-latest
        environment:
            name: Build-main
        steps:
            - uses: owner/shared/.github/actions/build@stable
              with:
                environment-name: Build-main
                secrets-json: >-
                    {
                        "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.AZURE_CLIENT_SECRET) }},
                        "MY_HOOK_SECRET": ${{ toJSON(secrets.MY_HOOK_SECRET) }}
                    }
'@
        $generated = @'
jobs:
    build-validation:
        runs-on: ubuntu-latest
        environment:
            name: ${{ fromJSON('{"main":"Build-main"}')[github.ref_name] }}
        steps:
            - uses: owner/shared/.github/actions/build@stable
              with:
                environment-name: ${{ fromJSON('{"main":"Build-main"}')[github.ref_name] }}
                secrets-json: >-
                    {
                        "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.AZURE_CLIENT_SECRET) }}
                    }
    build:
        runs-on: ubuntu-latest
        steps:
            - uses: owner/shared/.github/actions/build@stable
              with:
                environment-name: ''
                secrets-json: >-
                    {
                    }
'@
        $merged = Merge-SecretJsonInput -ExistingContent $existing -GeneratedContent $generated

        ([regex]::Matches($merged, '"MY_HOOK_SECRET"')).Count | Should -Be 2
        ([regex]::Matches($merged, '"AZURE_CLIENT_SECRET"')).Count | Should -Be 1
        # The validation job keeps its regenerated secret and gains the custom one
        # with a separating comma; the plain job gains only the custom entry.
        $merged | Should -Match '"AZURE_CLIENT_SECRET": \${{ toJSON\(secrets.AZURE_CLIENT_SECRET\) }},'
        $merged | Should -Not -Match 'build:\r?\n[\s\S]*?AZURE_CLIENT_SECRET'
        $merged | Should -Match 'environment-name: ''''\r?\n[\s\S]*?"MY_HOOK_SECRET"'

        $second = Merge-SecretJsonInput -ExistingContent $merged -GeneratedContent $generated
        $second | Should -BeExactly $merged
    }

    It 'preserves COMPARE secrets only for exact branch and environment matches' {
        $existing = @'
jobs:
  compare-quoted-branch:
    runs-on: ubuntu-latest
    steps:
      - uses: owner/shared/.github/actions/analyze-environment@stable
        with:
          environment-name: TEST
          branch-name: 'feature/it''s'
          secrets-json: >-
            {
              "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.AZURE_CLIENT_SECRET) }},
              "FEATURE_HOOK_SECRET": ${{ toJSON(secrets.FEATURE_HOOK_SECRET) }}
            }
  compare-release:
    runs-on: ubuntu-latest
    steps:
      - uses: owner/shared/.github/actions/analyze-environment@stable
        with:
          environment-name: TEST
          branch-name: release/1.0
          secrets-json: >-
            {
              "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.AZURE_CLIENT_SECRET) }},
              "RELEASE_HOOK_SECRET": ${{ toJSON(secrets.RELEASE_HOOK_SECRET) }}
            }
  compare-removed:
    runs-on: ubuntu-latest
    steps:
      - uses: owner/shared/.github/actions/analyze-environment@stable
        with:
          environment-name: TEST
          branch-name: feature/old
          secrets-json: >-
            {
              "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.AZURE_CLIENT_SECRET) }},
              "OLD_HOOK_SECRET": ${{ toJSON(secrets.OLD_HOOK_SECRET) }}
            }
'@
        $generated = @'
jobs:
  compare-release:
    runs-on: ubuntu-latest
    steps:
      - uses: owner/shared/.github/actions/analyze-environment@stable
        with:
          environment-name: TEST
          branch-name: release/1.0
          secrets-json: >-
            {
              "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.AZURE_CLIENT_SECRET) }}
            }
  compare-quoted-branch:
    runs-on: ubuntu-latest
    steps:
      - uses: owner/shared/.github/actions/analyze-environment@stable
        with:
          environment-name: TEST
          branch-name: 'feature/it''s'
          secrets-json: >-
            {
              "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.AZURE_CLIENT_SECRET) }}
            }
  compare-new:
    runs-on: ubuntu-latest
    steps:
      - uses: owner/shared/.github/actions/analyze-environment@stable
        with:
          environment-name: TEST
          branch-name: feature/new
          secrets-json: >-
            {
              "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.AZURE_CLIENT_SECRET) }}
            }
'@

        $merged = Merge-SecretJsonInput -ExistingContent $existing -GeneratedContent $generated
        $mergedLines = [regex]::Split($merged, "`r`n|`n|`r")
        $mergedBlocks = @(Get-SecretJsonInputBlock -Lines $mergedLines)
        $secretsByTarget = @{}
        foreach ($block in $mergedBlocks) {
            $blockLines = @($mergedLines[$block.StartLine..$block.EndLine])
            $entries = Get-SecretJsonBlockContent -Lines $blockLines
            $secretsByTarget["$($block.BranchName)|$($block.EnvironmentName)"] = @($entries.Entries | ForEach-Object Key)
        }

        $secretsByTarget["feature/it's|TEST"] | Should -Contain 'FEATURE_HOOK_SECRET'
        $secretsByTarget["feature/it's|TEST"] | Should -Not -Contain 'RELEASE_HOOK_SECRET'
        $secretsByTarget['release/1.0|TEST'] | Should -Contain 'RELEASE_HOOK_SECRET'
        $secretsByTarget['release/1.0|TEST'] | Should -Not -Contain 'MAIN_HOOK_SECRET'
        $secretsByTarget['feature/new|TEST'] | Should -Not -Contain 'OLD_HOOK_SECRET'
        $merged | Should -Not -Match 'OLD_HOOK_SECRET|feature/old'

        $second = Merge-SecretJsonInput -ExistingContent $merged -GeneratedContent $generated
        $second | Should -BeExactly $merged
    }

    It 'does not use legacy secret fallbacks for COMPARE inputs without a source branch' {
        $existing = @'
jobs:
    old-analysis:
        steps:
            - uses: owner/shared/.github/actions/analyze-environment@stable
              with:
                  environment-name: TEST
                  branch-name: 'feature/old'
                  secrets-json: >-
                      {
                          "OLD_CUSTOM_SECRET": ${{ toJSON(secrets.OLD_CUSTOM_SECRET) }}
                      }
    legacy-analysis:
        steps:
            - uses: owner/shared/.github/actions/analyze-environment@stable
              with:
                  environment-name: TEST
                  secrets-json: >-
                      {
                          "LEGACY_CUSTOM_SECRET": ${{ toJSON(secrets.LEGACY_CUSTOM_SECRET) }}
                      }
'@
        $generated = @'
jobs:
    compare-analysis:
        steps:
            - uses: owner/shared/.github/actions/analyze-environment@stable
              with:
                  environment-name: TEST
                  branch-name: ''
                  secrets-json: >-
                      {
                          "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.AZURE_CLIENT_SECRET) }}
                      }
'@

        $merged = Merge-SecretJsonInput -ExistingContent $existing -GeneratedContent $generated
        $merged | Should -Not -Match 'OLD_CUSTOM_SECRET|LEGACY_CUSTOM_SECRET'
    }

    It 'treats unreadable existing JSON as verbatim content outside the split' {
        $existing = @'
jobs:
    build:
        with:
            environment-name: DEV
            secrets-json: '{"VALUE": "${{ secrets.VALUE }}"}'
'@
        $generated = @'
jobs:
    build:
        with:
            environment-name: DEV
            secrets-json: >-
                {
                    "VALUE": "${{ secrets.VALUE }}"
                }
'@
        $merged = Merge-SecretJsonInput -ExistingContent $existing -GeneratedContent $generated
        # The flow scalar cannot be read at key level, so the existing single-line
        # block is carried over verbatim with the generated environment name kept.
        $merged | Should -Match 'secrets-json: ''\{"VALUE": "\$\{\{ secrets\.VALUE \}\}"\}'''
        $second = Merge-SecretJsonInput -ExistingContent $merged -GeneratedContent $generated
        $second | Should -BeExactly $merged
    }

    It 'reads parseable JSON block keys without evaluating expressions' {
        $entries = Get-SecretJsonBlockContent -Lines @(
            '                    {',
            '                        "AZURE_CLIENT_SECRET": ${{ toJSON(secrets.AZURE_CLIENT_SECRET) }},',
            '                        "MY_HOOK_SECRET": ${{ toJSON(secrets.MY_HOOK_SECRET) }}',
            '                    }'
        )
        $entries.HasBody | Should -BeTrue
        $entries.Clean | Should -BeTrue
        @($entries.Entries | ForEach-Object Key) | Should -Be @('AZURE_CLIENT_SECRET', 'MY_HOOK_SECRET')

        $flowScalar = Get-SecretJsonBlockContent -Lines @('    secrets-json: ''{"A": 1}''')
        $flowScalar.HasBody | Should -BeFalse

        $singleLine = Get-SecretJsonBlockContent -Lines @('        {"A": 1}')
        $singleLine.HasBody | Should -BeFalse
    }
}

Describe 'GitHub Dataverse runtime value storage' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        foreach ($name in @(
                'Get-GitHubEnvironmentPrefix'
                'Remove-GitHubActionsVariable'
                'Remove-GitHubActionsSecret'
                'Initialize-GitHubDataverseRuntimeValueState'
                'Set-GitHubEnvironmentConfiguration'
            )) {
            $definition = $ast.Find({
                    param($node)
                    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
                }, $false)
            if ($null -eq $definition) {
                throw "Could not load setup function '$name' for provider runtime value tests."
            }
            Set-Item -Path "Function:$name" -Value $definition.Body.GetScriptBlock()
        }

        function Get-GitHubActionsVariableValue {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Owner, $Repo, $VariableName, $EnvironmentName)
        }
        function Get-GitHubCredentialSecretForApply {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', 'Credentials', Justification = 'Mock command signature; Pester inspects these arguments without handling credential contents.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Credentials)
        }
        function Resolve-EntraIdApplicationByAppId {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($ApplicationId, $TenantId)
        }
        function Test-GitHubActionSecretExistence {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Owner, $Repo, $EnvironmentName, $SecretName)
        }
        function Initialize-GitHubEnvironment {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Owner, $Repo, $EnvironmentName, $EnableApprovals, $RequiredReviewerIds)
        }
        function Set-GitHubEnvironmentVariable {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty mock command signature; Pester owns the provider mutation.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Owner, $Repo, $EnvironmentName, $VariableName, $VariableValue)
        }
        function Set-GitHubEnvironmentSecret {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty mock command signature; Pester owns the provider mutation.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Owner, $Repo, $EnvironmentName, $SecretName, $SecretValue)
        }
        function Set-GitHubRepoVariable {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty mock command signature; Pester owns the provider mutation.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Owner, $Repo, $VariableName, $VariableValue)
        }
        function Set-GitHubPrefixedEnvironmentCredential {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Empty mock command signature; Pester owns the provider mutation.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', 'Credentials', Justification = 'Mock command signature; Pester inspects these arguments without handling credential contents.')]
            param($Owner, $Repo, $EnvironmentName, $Credentials, $DataverseUrl, $ServiceAccountUPN, $ServiceAccountBusinessUnit, $UseEnvironmentPrefix)
        }
        function Invoke-TestGhApiEnvironmentStub {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Endpoint, $Method, $Body, [switch]$AllowNotFound, [switch]$AllowForbidden)
        }
        Set-Item -Path 'Function:Invoke-GhApi' -Value (Get-Command -Name Invoke-TestGhApiEnvironmentStub -CommandType Function).ScriptBlock
        function Initialize-DataverseApplicationUser {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($EnvironmentUrl, $ApplicationId, $TenantId)
        }
        function Initialize-DataverseServiceAccountUser {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($EnvironmentUrl, $ServiceAccountUPN, $TenantId)
        }
    }

    BeforeEach {
        Mock Get-GitHubActionsVariableValue { return '' }
        Mock Test-GitHubActionSecretExistence { return $false }
        Mock Initialize-GitHubEnvironment {}
        Mock Set-GitHubEnvironmentVariable {}
        Mock Set-GitHubEnvironmentSecret {}
        Mock Set-GitHubRepoVariable {}
        Mock Set-GitHubPrefixedEnvironmentCredential {}
        Mock Invoke-GhApi {}
        Mock Resolve-EntraIdApplicationByAppId { $null }
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
    }

    It 'treats a blank GitHub variable as missing' {
        $environment = [pscustomobject]@{ ShortName = 'TEST' }

        Initialize-GitHubDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements @([pscustomobject]@{
                    RuntimeName = 'DataverseConnRef_contoso_sharedsharepointonline'
                    IsSensitive = $false
                }) `
            -Owner owner `
            -Repo repo

        (Get-SetupDataverseRuntimeValueState `
                -EnvironmentConfiguration $environment `
                -RuntimeName 'DataverseConnRef_contoso_sharedsharepointonline').IsConfigured | Should -BeFalse
    }

    It 'reads an unprefixed repository variable when repository prefixes are disabled' {
        Mock Get-GitHubActionsVariableValue { return '00000000-0000-0000-0000-000000000001' } -ParameterFilter {
            $VariableName -eq 'DataverseConnRef_contoso_sharedsharepointonline' -and
            [string]::IsNullOrWhiteSpace([string]$EnvironmentName)
        }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }

        Initialize-GitHubDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements @([pscustomobject]@{
                    RuntimeName = 'DataverseConnRef_contoso_sharedsharepointonline'
                    IsSensitive = $false
                }) `
            -Owner owner `
            -Repo repo `
            -UseGitHubEnvironments:$false `
            -UseRepositoryVariablePrefix:$false

        (Get-SetupDataverseRuntimeValueState `
                -EnvironmentConfiguration $environment `
                -RuntimeName 'DataverseConnRef_contoso_sharedsharepointonline').Value |
            Should -Be '00000000-0000-0000-0000-000000000001'
        Should -Invoke Get-GitHubActionsVariableValue -Times 1 -Exactly -ParameterFilter {
            $VariableName -eq 'DataverseConnRef_contoso_sharedsharepointonline' -and
            [string]::IsNullOrWhiteSpace([string]$EnvironmentName)
        }
    }

    It 'reads unprefixed environment variables when environments and repository prefixes are enabled' {
        $script:variableLookups = @()
        Mock Get-GitHubActionsVariableValue {
            $script:variableLookups += [pscustomobject]@{
                VariableName    = [string]$VariableName
                EnvironmentName = [string]$EnvironmentName
            }
            if ($VariableName -eq 'DataverseConnRef_contoso_sharedsharepointonline' -and $EnvironmentName -eq 'TEST') {
                return '00000000-0000-0000-0000-000000000001'
            }
            return ''
        }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }
        $requirements = @([pscustomobject]@{
                RuntimeName = 'DataverseConnRef_contoso_sharedsharepointonline'
                IsSensitive = $false
            })

        Initialize-GitHubDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements $requirements `
            -Owner owner `
            -Repo repo `
            -UseGitHubEnvironments:$true `
            -UseRepositoryVariablePrefix:$true

        $state = Get-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -RuntimeName 'DataverseConnRef_contoso_sharedsharepointonline'
        $state.IsConfigured | Should -BeTrue
        $state.Value | Should -Be '00000000-0000-0000-0000-000000000001'
        $script:variableLookups.Count | Should -Be 1
        $script:variableLookups[0].VariableName | Should -Be 'DataverseConnRef_contoso_sharedsharepointonline'
        $script:variableLookups[0].EnvironmentName | Should -Be 'TEST'

        $writeSet = Get-SetupDataverseRuntimeValueWriteSet `
            -EnvironmentConfiguration $environment `
            -RuntimeValueRequirements $requirements
        $writeSet.Variables['DataverseConnRef_contoso_sharedsharepointonline'] | Should -Be '00000000-0000-0000-0000-000000000001'
        $writeSet.VariablesToDelete | Should -Not -Contain 'DataverseConnRef_contoso_sharedsharepointonline'
    }

    It 'reads environment-prefixed repository variables when environments are disabled and prefixes are enabled' {
        $script:variableLookups = @()
        Mock Get-GitHubActionsVariableValue {
            $script:variableLookups += [pscustomobject]@{
                VariableName    = [string]$VariableName
                EnvironmentName = [string]$EnvironmentName
            }
            if ($VariableName -eq 'TEST_DataverseConnRef_contoso_sharedsharepointonline' -and [string]::IsNullOrWhiteSpace([string]$EnvironmentName)) {
                return '00000000-0000-0000-0000-000000000002'
            }
            return ''
        }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }

        Initialize-GitHubDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements @([pscustomobject]@{
                    RuntimeName = 'DataverseConnRef_contoso_sharedsharepointonline'
                    IsSensitive = $false
                }) `
            -Owner owner `
            -Repo repo `
            -UseGitHubEnvironments:$false `
            -UseRepositoryVariablePrefix:$true

        $state = Get-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -RuntimeName 'DataverseConnRef_contoso_sharedsharepointonline'
        $state.IsConfigured | Should -BeTrue
        $state.Value | Should -Be '00000000-0000-0000-0000-000000000002'
        $script:variableLookups.Count | Should -Be 1
        $script:variableLookups[0].VariableName | Should -Be 'TEST_DataverseConnRef_contoso_sharedsharepointonline'
        $script:variableLookups[0].EnvironmentName | Should -Be ''
    }

    It 'falls back to the prefixed repository variable when environments and prefixes are disabled' {
        $script:variableLookups = @()
        Mock Get-GitHubActionsVariableValue {
            $script:variableLookups += [pscustomobject]@{
                VariableName    = [string]$VariableName
                EnvironmentName = [string]$EnvironmentName
            }
            if ($VariableName -eq 'TEST_DataverseConnRef_contoso_sharedsharepointonline') {
                return '00000000-0000-0000-0000-000000000003'
            }
            return ''
        }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }

        Initialize-GitHubDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements @([pscustomobject]@{
                    RuntimeName = 'DataverseConnRef_contoso_sharedsharepointonline'
                    IsSensitive = $false
                }) `
            -Owner owner `
            -Repo repo `
            -UseGitHubEnvironments:$false `
            -UseRepositoryVariablePrefix:$false

        $state = Get-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -RuntimeName 'DataverseConnRef_contoso_sharedsharepointonline'
        $state.IsConfigured | Should -BeTrue
        $state.Value | Should -Be '00000000-0000-0000-0000-000000000003'
        $script:variableLookups.Count | Should -Be 2
        $script:variableLookups[0].VariableName | Should -Be 'DataverseConnRef_contoso_sharedsharepointonline'
        $script:variableLookups[1].VariableName | Should -Be 'TEST_DataverseConnRef_contoso_sharedsharepointonline'
    }

    It 'does not fall back to prefixed repository variables when environments are enabled' {
        $script:variableLookups = @()
        Mock Get-GitHubActionsVariableValue {
            $script:variableLookups += [pscustomobject]@{
                VariableName    = [string]$VariableName
                EnvironmentName = [string]$EnvironmentName
            }
            if ($VariableName -eq 'TEST_DataverseConnRef_contoso_sharedsharepointonline') {
                throw 'Prefixed repository variables must not be read when environments are enabled.'
            }
            return ''
        }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }

        Initialize-GitHubDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements @([pscustomobject]@{
                    RuntimeName = 'DataverseConnRef_contoso_sharedsharepointonline'
                    IsSensitive = $false
                }) `
            -Owner owner `
            -Repo repo `
            -UseGitHubEnvironments:$true `
            -UseRepositoryVariablePrefix:$true

        $state = Get-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -RuntimeName 'DataverseConnRef_contoso_sharedsharepointonline'
        $state.IsConfigured | Should -BeFalse
        $script:variableLookups.Count | Should -Be 1
        $script:variableLookups[0].VariableName | Should -Be 'DataverseConnRef_contoso_sharedsharepointonline'
        $script:variableLookups[0].EnvironmentName | Should -Be 'TEST'
    }

    It 'detects an allowed-secret CMR placeholder stored as a GitHub secret' {
        Mock Get-GitHubActionsVariableValue { return '' }
        Mock Test-GitHubActionSecretExistence { return $true } -ParameterFilter {
            $SecretName -eq 'CONTOSO_CMR_READERS'
        }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }
        $requirements = @([pscustomobject]@{
                Kind = 'CMR'
                RuntimeName = 'CONTOSO_CMR_READERS'
                DisplayName = 'Principal placeholder'
                IsSensitive = $false
                AllowSecret = $true
                PassAsSecret = $true
            })

        Initialize-GitHubDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements $requirements `
            -Owner owner `
            -Repo repo `
            -UseGitHubEnvironments:$true

        $state = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $environment -RuntimeName 'CONTOSO_CMR_READERS'
        $state.IsConfigured | Should -BeTrue
        $state.IsSensitive | Should -BeTrue
        $writeSet = Get-SetupDataverseRuntimeValueWriteSet -EnvironmentConfiguration $environment -RuntimeValueRequirements $requirements
        $writeSet.SecretsToDelete | Should -Not -Contain 'CONTOSO_CMR_READERS'
        $writeSet.SecretVariables.ContainsKey('CONTOSO_CMR_READERS') | Should -BeFalse
        Should -Invoke Test-GitHubActionSecretExistence -Times 1 -Exactly -ParameterFilter { $SecretName -eq 'CONTOSO_CMR_READERS' }
    }

    It 'retains a configured GitHub secret without asking to replace it' {
        $script:runtimeValueEditorSelections = [System.Collections.Generic.Queue[int]]::new()
        $script:runtimeValueEditorSelections.Enqueue(0)
        $script:runtimeValueEditorSelections.Enqueue(1)
        Mock Test-GitHubActionSecretExistence { return $true }
        Mock Select-FromMenu { return $script:runtimeValueEditorSelections.Dequeue() }
        Mock Read-YesNo { return $false }
        Mock Read-SecretText { throw 'The existing secret should be kept.' }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }
        $requirements = @([pscustomobject]@{
                Kind = 'Environment variable'
                RuntimeName = 'DataverseEnvVar_contoso_APIKey'
                DisplayName = 'API key'
                IsSensitive = $true
                HasDefaultValue = $false
            })

        Initialize-GitHubDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -Requirements $requirements `
            -Owner owner `
            -Repo repo
        Invoke-SetupDataverseRuntimeValueEditor -EnvironmentConfiguration $environment -Requirements $requirements

        $state = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $environment -RuntimeName 'DataverseEnvVar_contoso_APIKey'
        $state.IsConfigured | Should -BeTrue
        $state.Value | Should -BeNull
        Should -Invoke Read-SecretText -Times 0 -Exactly
    }

    It 'writes runtime variables as variables and sensitive values as secrets' {
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.invalid'
            ServiceAccountUPN = 'service@example.invalid'
            ServiceAccountBusinessUnit = 'Contoso'
            Credentials = [pscustomobject]@{
                AuthType = 'WIF'
                ApplicationId = 'example-application-id'
                TenantId = 'example-tenant-id'
                ApplicationObjectId = ''
            }
        }
        Update-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -RuntimeName 'DataverseConnRef_contoso_sharedsharepointonline' `
            -Value '00000000-0000-0000-0000-000000000001' `
            -IsConfigured:$true `
            -IsSensitive:$false
        Update-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -RuntimeName 'DataverseEnvVar_contoso_APIKey' `
            -Value 'example-secret-value' `
            -IsConfigured:$true `
            -IsSensitive:$true

        Set-GitHubEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -TenantId 'example-tenant-id' `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseImmutableWifSubject:$false `
            -Confirm:$false

        Should -Invoke Set-GitHubEnvironmentVariable -Times 1 -Exactly -ParameterFilter {
            $VariableName -eq 'DataverseConnRef_contoso_sharedsharepointonline' -and
            $VariableValue -eq '00000000-0000-0000-0000-000000000001'
        }
        Should -Invoke Set-GitHubEnvironmentSecret -Times 1 -Exactly -ParameterFilter {
            $SecretName -eq 'DataverseEnvVar_contoso_APIKey' -and
            $SecretValue -eq 'example-secret-value'
        }
        Should -Invoke Invoke-GhApi -Times 6 -Exactly -ParameterFilter {
            $Method -eq 'DELETE' -and $AllowNotFound
        }
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter {
            $Endpoint -eq 'repos/owner/repo/environments/TEST/variables/DataverseEnvVar_contoso_APIKey'
        }
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter {
            $Endpoint -eq 'repos/owner/repo/actions/variables/DataverseEnvVar_contoso_APIKey'
        }
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter {
            $Endpoint -eq 'repos/owner/repo/actions/variables/TEST_DataverseEnvVar_contoso_APIKey'
        }
    }

    It 'deletes an environment secret through the GitHub API' {
        Remove-GitHubActionsSecret `
            -Owner owner `
            -Repo repo `
            -EnvironmentName TEST `
            -SecretName DataverseEnvVar_contoso_APIKey `
            -Confirm:$false

        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter {
            $Endpoint -eq 'repos/owner/repo/environments/TEST/secrets/DataverseEnvVar_contoso_APIKey' -and
            $Method -eq 'DELETE' -and
            $AllowNotFound
        }
    }

    It 'removes deselected runtime values instead of writing them back' {
        Mock Remove-GitHubActionsSecret {}
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.invalid'
            ServiceAccountUPN = 'service@example.invalid'
            Credentials = [pscustomobject]@{
                AuthType = 'WIF'
                ApplicationId = 'example-application-id'
                TenantId = 'example-tenant-id'
                ApplicationObjectId = ''
            }
            DataverseRuntimeValues = @{
                DataverseEnvVar_contoso_APIEndpoint = [pscustomobject]@{
                    Value = 'https://api.example.invalid'
                    IsConfigured = $true
                    IsSensitive = $false
                }
                DataverseEnvVar_contoso_APIKey = [pscustomobject]@{
                    Value = 'example-secret-value'
                    IsConfigured = $true
                    IsSensitive = $true
                }
            }
        }

        Set-GitHubEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -TenantId 'example-tenant-id' `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseImmutableWifSubject:$false `
            -RuntimeValueRequirements @() `
            -Confirm:$false

        Should -Invoke Remove-GitHubActionsSecret -Times 1 -Exactly -ParameterFilter {
            $SecretName -eq 'DataverseEnvVar_contoso_APIKey' -and $EnvironmentName -eq 'TEST'
        }
        Should -Invoke Set-GitHubEnvironmentSecret -Times 0 -Exactly -ParameterFilter {
            $SecretName -eq 'DataverseEnvVar_contoso_APIKey'
        }
        Should -Invoke Set-GitHubEnvironmentVariable -Times 0 -Exactly -ParameterFilter {
            $VariableName -eq 'DataverseEnvVar_contoso_APIEndpoint'
        }
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter {
            $Endpoint -eq 'repos/owner/repo/environments/TEST/variables/DataverseEnvVar_contoso_APIEndpoint' -and
            $Method -eq 'DELETE'
        }
    }

    It 'uses environment-prefixed repository variables when prefixes are enabled' {
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.invalid'
            ServiceAccountUPN = 'service@example.invalid'
            Credentials = [pscustomobject]@{
                AuthType = 'WIF'
                ApplicationId = 'example-application-id'
                TenantId = 'example-tenant-id'
                ApplicationObjectId = ''
            }
            DataverseRuntimeValues = @{
                DataverseConnRef_contoso_sharedsharepointonline = [pscustomobject]@{
                    Value = '00000000-0000-0000-0000-000000000001'
                    IsConfigured = $true
                    IsSensitive = $false
                }
            }
        }

        Set-GitHubEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -TenantId 'example-tenant-id' `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseImmutableWifSubject:$false `
            -UseGitHubEnvironments:$false `
            -UseRepositoryVariablePrefix:$true `
            -Confirm:$false

        Should -Invoke Set-GitHubRepoVariable -Times 1 -Exactly -ParameterFilter {
            $VariableName -eq 'TEST_DataverseConnRef_contoso_sharedsharepointonline' -and
            $VariableValue -eq '00000000-0000-0000-0000-000000000001'
        }
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter {
            $Endpoint -eq 'repos/owner/repo/actions/variables/DataverseConnRef_contoso_sharedsharepointonline' -and
            $Method -eq 'DELETE'
        }
    }

    It 'uses unprefixed repository variables when prefixes are disabled' {
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.invalid'
            ServiceAccountUPN = 'service@example.invalid'
            Credentials = [pscustomobject]@{
                AuthType = 'WIF'
                ApplicationId = 'example-application-id'
                TenantId = 'example-tenant-id'
                ApplicationObjectId = ''
            }
            DataverseRuntimeValues = @{
                DataverseConnRef_contoso_sharedsharepointonline = [pscustomobject]@{
                    Value = '00000000-0000-0000-0000-000000000001'
                    IsConfigured = $true
                    IsSensitive = $false
                }
            }
        }

        Set-GitHubEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -TenantId 'example-tenant-id' `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseImmutableWifSubject:$false `
            -UseGitHubEnvironments:$false `
            -UseRepositoryVariablePrefix:$false `
            -Confirm:$false

        Should -Invoke Set-GitHubRepoVariable -Times 1 -Exactly -ParameterFilter {
            $VariableName -eq 'DataverseConnRef_contoso_sharedsharepointonline' -and
            $VariableValue -eq '00000000-0000-0000-0000-000000000001'
        }
        Should -Invoke Invoke-GhApi -Times 0 -Exactly -ParameterFilter {
            $Endpoint -eq 'repos/owner/repo/actions/variables/DataverseConnRef_contoso_sharedsharepointonline' -and
            $Method -eq 'DELETE'
        }
    }

    It 'deletes an environment variable when a non-sensitive override is cleared' {
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.invalid'
            ServiceAccountUPN = 'service@example.invalid'
            ServiceAccountBusinessUnit = 'Contoso'
            Credentials = [pscustomobject]@{
                AuthType = 'WIF'
                ApplicationId = 'example-application-id'
                TenantId = 'example-tenant-id'
                ApplicationObjectId = ''
            }
            DataverseRuntimeValues = @{
                DataverseEnvVar_contoso_APIEndpoint = [pscustomobject]@{
                    Value = ''
                    IsConfigured = $false
                    IsSensitive = $false
                }
            }
        }

        Set-GitHubEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -TenantId 'example-tenant-id' `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseImmutableWifSubject:$false `
            -Confirm:$false

        Should -Invoke Invoke-GhApi -Times 5 -Exactly -ParameterFilter {
            $Method -eq 'DELETE' -and $AllowNotFound
        }
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter {
            $Endpoint -eq 'repos/owner/repo/environments/TEST/variables/DataverseEnvVar_contoso_APIEndpoint'
        }
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter {
            $Endpoint -eq 'repos/owner/repo/actions/variables/DataverseEnvVar_contoso_APIEndpoint'
        }
        Should -Invoke Set-GitHubEnvironmentVariable -Times 0 -Exactly -ParameterFilter {
            $VariableName -eq 'DataverseEnvVar_contoso_APIEndpoint'
        }
    }
}

Describe 'Generated Azure DevOps pipeline files' {
    BeforeAll {
        $script:azurePipelineSchemaPath = $env:AZURE_PIPELINES_SCHEMA
        $script:azurePipelineLanguageServicePath = $env:AZURE_PIPELINES_LANGUAGE_SERVICE
        $nodeCommand = Get-Command node -ErrorAction SilentlyContinue
        $script:nodePath = if ($null -ne $nodeCommand) { $nodeCommand.Source } else { $null }
        $script:azurePipelineValidatorPath = Join-Path $repoRoot 'scripts/validate-azure-pipelines.js'
        if ($env:AZURE_PIPELINES_SCHEMA_REQUIRED -eq 'true' -and
            (-not $script:azurePipelineSchemaPath -or
                -not (Test-Path -LiteralPath $script:azurePipelineSchemaPath) -or
                -not $script:azurePipelineLanguageServicePath -or
                -not $script:nodePath)) {
            throw 'Azure Pipelines schema validation is required, but the schema, language service, or Node.js was not found.'
        }
        # No schema means a local opt-out; required CI prerequisites are checked above.
        # This validates pipeline semantics in addition to ConvertFrom-Yaml syntax checks.
        function Assert-GeneratedAzurePipelineSchema {
            param([Parameter(Mandatory)][string]$Path)
            if (-not $script:azurePipelineSchemaPath) { return }
            $output = @(
                & $script:nodePath $script:azurePipelineValidatorPath `
                    --schema $script:azurePipelineSchemaPath $Path 2>&1
            )
            $exitCode = $LASTEXITCODE
            if ($exitCode -ne 0) {
                throw "Microsoft's Azure Pipelines language service rejected '$Path': $($output -join [Environment]::NewLine)"
            }
        }
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-azdo.ps1'
        foreach ($name in @(
                'ConvertTo-AzDoRepositoryResourceRef'
                'ConvertTo-AzDoRepositoryCheckoutRef'
                'Get-AzDoCallerSecretVariableBlock'
                'Update-AzDoBuildPipelineInWorkingTree'
                'Update-AzDoExportPipelineInWorkingTree'
                'Update-AzDoImportPipelineInWorkingTree'
                'Update-AzDoTestPipelineInWorkingTree'
                'Update-DeployPipelineInWorkingTree'
                'Update-AzDoEnvironmentAnalysisPipelineInWorkingTree'
            )) {
            $definition = $ast.Find({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
            }, $false)
            Set-Item -Path "Function:$name" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        $workingRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $workingRoot 'pipelines') -Force | Out-Null
    }

    It 'writes build settings and replaces deployment stages for extension=<Enabled>' -ForEach @(
        @{ Enabled = $true }
        @{ Enabled = $false }
    ) {
        $sharedRef = 'refs/tags/v1.2.3+build.7'
        Update-AzDoBuildPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -SharedRepositoryRef $sharedRef `
            -BuildEnvironmentName "Build's" `
            -UseAlm4DataverseExtension $Enabled `
            -DataverseRuntimeSecretNames @('DataverseEnvVar_contoso_APIKey')
        $content = Get-Content (Join-Path $workingRoot 'pipelines/BUILD.yml') -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedAzurePipelineSchema -Path (Join-Path $workingRoot 'pipelines/BUILD.yml')
        $content | Should -Match "buildEnvironmentName: 'Build''s'"
        $content | Should -Match ([regex]::Escape("ref: '$sharedRef'"))
        $content | Should -Match ('useAlm4DataverseExtension: ' + $Enabled.ToString().ToLowerInvariant())
        $content | Should -Match "sharedTemplateVersion: '15'"
        $content | Should -Match "secretVariables:`r?`n\s+- 'DataverseEnvVar_contoso_APIKey'"
        $environments = @([pscustomobject]@{ ShortName = 'QA' }, [pscustomobject]@{ ShortName = 'PROD' })
        Update-DeployPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -Branch main `
            -SharedRepositoryName shared `
            -SharedRepositoryRef $sharedRef `
            -Environments $environments `
            -UseAlm4DataverseExtension $Enabled `
            -SecretVariablesByEnvironment @{
                QA = @('DataverseEnvVar_contoso_APIKey')
            } | Should -BeTrue
        $deployContent = Get-Content (Join-Path $workingRoot 'pipelines/DEPLOY-main.yml') -Raw
        $null = ConvertFrom-Yaml -Yaml $deployContent -ErrorAction Stop
        Assert-GeneratedAzurePipelineSchema -Path (Join-Path $workingRoot 'pipelines/DEPLOY-main.yml')
        $deployContent | Should -Match 'environmentName: QA'
        $deployContent | Should -Match 'environmentName: PROD'
        $deployContent | Should -Match ([regex]::Escape("ref: '$sharedRef'"))
        $deployContent | Should -Match "sharedTemplateVersion: '15'"
        $deployContent | Should -Match "environmentName: QA[\s\S]*secretVariables:`r?`n\s+- 'DataverseEnvVar_contoso_APIKey'"
        @([regex]::Matches($deployContent, '(?m)^\s+environmentName:')).Count | Should -Be 2
        Update-DeployPipelineInWorkingTree -RepoRoot $workingRoot -Branch main -SharedRepositoryName shared -Environments $environments -UseAlm4DataverseExtension $Enabled | Should -BeFalse
    }

    It 'generates Dataverse-independent Azure DevOps callers with requiresDataverse false and the client-secret mapping' {
        $secretNames = @('AZURE_CLIENT_SECRET', 'CMR_CONNECTION_REF_contacts')
        Update-AzDoBuildPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -BuildEnvironmentName 'Build' `
            -UseAlm4DataverseExtension $true `
            -RequiresDataverse $false `
            -DataverseRuntimeSecretNames $secretNames
        Update-AzDoExportPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -UseAlm4DataverseExtension $true `
            -RequiresDataverse $false `
            -DataverseRuntimeSecretNames $secretNames
        Update-AzDoImportPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -UseAlm4DataverseExtension $true `
            -RequiresDataverse $false `
            -DataverseRuntimeSecretNames $secretNames
        Update-DeployPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -Branch main `
            -SharedRepositoryName shared `
            -Environments @([pscustomobject]@{ ShortName = 'PROD' }) `
            -UseAlm4DataverseExtension $true `
            -RequiresDataverse $false `
            -SecretVariablesByEnvironment @{ PROD = $secretNames } | Out-Null
        Update-AzDoEnvironmentAnalysisPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -BranchDefinitions @([pscustomobject]@{
                    BranchName             = 'main'
                    DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'PROD' })
                }) `
            -DefaultBranch main `
            -SharedRepositoryName shared `
            -SharedRepositoryRef stable `
            -BuildPipelineName 'Example - BUILD' `
            -UseAlm4DataverseExtension $true `
            -RequiresDataverse $false `
            -SecretVariablesByTarget @{ 'main|PROD' = $secretNames } | Out-Null

        foreach ($pipelineName in @('BUILD', 'EXPORT', 'IMPORT', 'DEPLOY-main', 'COMPARE')) {
            $path = Join-Path $workingRoot "pipelines/$pipelineName.yml"
            $content = Get-Content -LiteralPath $path -Raw
            $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
            Assert-GeneratedAzurePipelineSchema -Path $path
            $content | Should -Match 'requiresDataverse: false'
            $content | Should -Match 'useAlm4DataverseExtension: true'
            $content | Should -Match "secretVariables:`r?`n\s+- 'AZURE_CLIENT_SECRET'"
            $content | Should -Match "- 'CMR_CONNECTION_REF_contacts'"
        }
        Update-AzDoBuildPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -BuildEnvironmentName 'Build' `
            -UseAlm4DataverseExtension $true `
            -RequiresDataverse $false |
            Out-Null
        (Get-Content -LiteralPath (Join-Path $workingRoot 'pipelines/BUILD.yml') -Raw) |
            Should -Match 'requiresDataverse: false'
        (Get-Content -LiteralPath (Join-Path $workingRoot 'pipelines/EXPORT.yml') -Raw) |
            Should -Match 'requiresDataverse: false'
        (Get-Content -LiteralPath (Join-Path $workingRoot 'pipelines/IMPORT.yml') -Raw) |
            Should -Match 'requiresDataverse: false'
    }

    It 'forwards sensitive runtime values to the generated Azure DevOps EXPORT and IMPORT callers' {
        Update-AzDoExportPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -DataverseRuntimeSecretNames @('DataverseEnvVar_contoso_APIKey')
        Update-AzDoImportPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -DataverseRuntimeSecretNames @('DataverseEnvVar_contoso_APIKey')
        Update-AzDoExportPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -DataverseRuntimeSecretNames @('DataverseEnvVar_contoso_APIKey')
        Update-AzDoImportPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -DataverseRuntimeSecretNames @('DataverseEnvVar_contoso_APIKey')

        foreach ($pipelineName in @('EXPORT', 'IMPORT')) {
            $path = Join-Path $workingRoot "pipelines/$pipelineName.yml"
            $content = Get-Content -LiteralPath $path -Raw
            $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
            Assert-GeneratedAzurePipelineSchema -Path $path
            $content | Should -Match "secretVariables:`r?`n\s+- 'DataverseEnvVar_contoso_APIKey'"
            $content | Should -Match 'group: Environment-Dev-\$\{\{ variables\[''Build.SourceBranchName''\] \}\}'
            @([regex]::Matches($content, '(?m)^\s*-\s*''DataverseEnvVar_contoso_APIKey''\s*$')).Count | Should -Be 1
        }
    }

    It 'generates a manual Azure DevOps TEST pipeline with certificate secrets' {
        Update-AzDoTestPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -SharedRepositoryRef main `
            -Playwright ([ordered]@{ enabled = $true; devWorkflow = $true; accounts = @('maker'); accountAuthentication = 'Certificate' }) `
            -DefaultBranch main
        $path = Join-Path $workingRoot 'pipelines/TEST.yml'
        $content = Get-Content -LiteralPath $path -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedAzurePipelineSchema -Path $path
        $content | Should -Match 'ALM_TEST_MAKER_CERTIFICATE'
        $content | Should -Match 'ALM_TEST_MAKER_CERTIFICATE_PASSWORD'
        $content | Should -Not -Match 'ALM_TEST_MAKER_PASSWORD'
    }

    It 'generates a manual Azure DevOps TEST pipeline with only configured account secrets' {
        Update-AzDoTestPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -SharedRepositoryRef main `
            -Playwright ([ordered]@{ enabled = $true; devWorkflow = $true; accounts = @('maker') }) `
            -DefaultBranch main
        $path = Join-Path $workingRoot 'pipelines/TEST.yml'
        $content = Get-Content -LiteralPath $path -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedAzurePipelineSchema -Path $path
        $content | Should -Match 'group: Environment-Dev-\$\{\{ parameters.branch \}\}'
        $content | Should -Match "testSecretVariables:[\s\S]*- ALM_TEST_MAKER_PASSWORD"
        $content | Should -Not -Match 'AZURE_CLIENT_SECRET'
        $content | Should -Match "sharedTemplateVersion: '15'"

        Update-AzDoTestPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -SharedRepositoryRef main `
            -Playwright ([ordered]@{ enabled = $false }) `
            -DefaultBranch main
        Test-Path -LiteralPath $path | Should -BeFalse
    }

    It 'validates escaped branch-mapped BUILD job identifiers with the schema validator' {
        # Each map key becomes part of an Azure Pipelines job identifier, so the
        # generated caller must stay valid YAML for branch names with punctuation.
        $branchMap = [ordered]@{
            main                 = 'Build-main'
            'release/it''s-1.0'  = 'Build-release'
            'feature/new_ui'     = 'Build-feature'
        }
        Update-AzDoBuildPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -SharedRepositoryRef stable `
            -BuildEnvironmentName '' `
            -UseAlm4DataverseExtension $true `
            -BuildValidationEnvironments $branchMap | Should -BeTrue

        $path = Join-Path $workingRoot 'pipelines/BUILD.yml'
        $content = Get-Content -LiteralPath $path -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedAzurePipelineSchema -Path $path
        $content | Should -Match 'buildValidationEnvironments:'
        $content | Should -Match ([regex]::Escape("release/it's-1.0"))
    }

    It 'formats Azure shared refs as branches, tags or commit SHAs' {
        ConvertTo-AzDoRepositoryResourceRef -Ref 'stable' | Should -Be 'refs/heads/stable'
        ConvertTo-AzDoRepositoryResourceRef -Ref 'refs/heads/release/1.x' | Should -Be 'refs/heads/release/1.x'
        ConvertTo-AzDoRepositoryResourceRef -Ref 'refs/tags/v1.2.3+build.7' | Should -Be 'refs/tags/v1.2.3+build.7'
        ConvertTo-AzDoRepositoryCheckoutRef -Ref 'stable' | Should -Be 'refs/remotes/origin/stable'
        ConvertTo-AzDoRepositoryCheckoutRef -Ref 'refs/heads/release/1.x' | Should -Be 'refs/remotes/origin/release/1.x'
        ConvertTo-AzDoRepositoryCheckoutRef -Ref 'refs/tags/v1.2.3+build.7' | Should -Be 'refs/tags/v1.2.3+build.7'

        $commit = '0123456789abcdef0123456789abcdef01234567'
        ConvertTo-AzDoRepositoryResourceRef -Ref $commit | Should -Be $commit
        ConvertTo-AzDoRepositoryCheckoutRef -Ref $commit | Should -Be $commit
        Update-AzDoBuildPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -SharedRepositoryName shared `
            -SharedRepositoryRef $commit `
            -BuildEnvironmentName Build `
            -UseAlm4DataverseExtension $true
        $content = Get-Content (Join-Path $workingRoot 'pipelines/BUILD.yml') -Raw
        $content | Should -Match "ref: '$commit'"
    }

    It 'generates scheduled analysis stages for all targets and a manual target selector' {
        $definitions = @(
            [pscustomobject]@{
                BranchName = 'main'
                DeploymentEnvironments = @(
                    [pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $true }
                    [pscustomobject]@{ ShortName = 'PROD'; ScheduledAnalysisEnabled = $false }
                )
            }
            [pscustomobject]@{
                BranchName = 'release/1.0'
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'QA'; ScheduledAnalysisEnabled = $true })
            }
            [pscustomobject]@{
                BranchName = "feature/o'hare"
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'UAT'; ScheduledAnalysisEnabled = $false })
            }
        )
        Update-AzDoEnvironmentAnalysisPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -BranchDefinitions $definitions `
            -DefaultBranch main `
            -SharedRepositoryName project/shared `
            -SharedRepositoryRef 'refs/tags/v1.2.3+build.7' `
            -BuildPipelineName 'Example - BUILD' `
            -UseAlm4DataverseExtension $true `
            -SecretVariablesByTarget @{ 'main|TEST' = @('DataverseEnvVar_contoso_APIKey') } | Should -BeTrue

        $path = Join-Path $workingRoot 'pipelines/COMPARE.yml'
        $content = Get-Content -LiteralPath $path -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedAzurePipelineSchema -Path $path
        $content | Should -Match "cron: '17 3 \* \* \*'"
        $content | Should -Match "ref: 'refs/tags/v1.2.3\+build.7'"
        $content | Should -Match "values:`r?`n\s+- 'main\|TEST'"
        $content | Should -Match "default: 'main\|TEST'"
        $content | Should -Match "eq\(variables\['Build.Reason'\], 'Schedule'\)"
        $content | Should -Match "eq\(true, true\).*and\(eq\(variables\['Build.Reason'\], 'Manual'\), eq\(parameters.analysisTarget, 'main\|TEST'\)\)"
        $content | Should -Match "eq\(false, true\).*and\(eq\(variables\['Build.Reason'\], 'Manual'\), eq\(parameters.analysisTarget, 'main\|PROD'\)\)"
        $content | Should -Match "and\(eq\(variables\['Build.Reason'\], 'Manual'\), eq\(parameters.analysisTarget, 'release/1.0\|QA'\)\)"
        $content | Should -Match "buildPipelineName: 'Example - BUILD'"
        $content | Should -Match "sharedTemplateVersion: '15'"
        $content | Should -Match "environmentName: 'TEST'[\s\S]*secretVariables:`r?`n\s+- 'DataverseEnvVar_contoso_APIKey'"

        $normalizedContent = $content.Replace("`r`n", "`n")
        $quotedBranchParameters = @(
            "        targetBranch: 'feature/o''hare'"
            "        environmentName: 'UAT'"
            "        buildPipelineName: 'Example - BUILD'"
            '        useAlm4DataverseExtension: true'
            '        requiresDataverse: true'
            "        sharedTemplateVersion: '15'"
        ) -join "`n"
        $customizedContent = $normalizedContent.Replace(
            $quotedBranchParameters,
            $quotedBranchParameters + "`n        secretVariables:`n          - 'DataverseEnvVar_contoso_OHare'"
        )
        $testParameters = @(
            "        environmentName: 'TEST'"
            "        buildPipelineName: 'Example - BUILD'"
            '        useAlm4DataverseExtension: true'
            '        requiresDataverse: true'
            "        sharedTemplateVersion: '15'"
        ) -join "`n"
        $customizedContent = $customizedContent.Replace(
            $testParameters,
            $testParameters + "`n        secretVariables:`n        # Preserve this selected secret`n`n          - 'DataverseEnvVar_contoso_APIKey'"
        )
        $customizedContent | Should -Match "secretVariables:[\s\S]*?DataverseEnvVar_contoso_APIKey"
        $customizedContent | Should -Match "targetBranch: 'feature/o''hare'[\s\S]*?secretVariables:`n\s+- 'DataverseEnvVar_contoso_OHare'"
        Set-Content -LiteralPath $path -Value $customizedContent -NoNewline
        $expandedDefinitions = $definitions + @(
            [pscustomobject]@{
                BranchName = 'feature/next'
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'UAT' })
            }
        )
        Update-AzDoEnvironmentAnalysisPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -BranchDefinitions $expandedDefinitions `
            -DefaultBranch main `
            -SharedRepositoryName project/shared `
            -SharedRepositoryRef stable `
            -BuildPipelineName 'Example - BUILD' `
            -UseAlm4DataverseExtension $true | Should -BeTrue
        $regeneratedContent = Get-Content -LiteralPath $path -Raw
        $regeneratedContent | Should -Match "secretVariables:`r?`n\s+- 'DataverseEnvVar_contoso_APIKey'"
        $regeneratedContent | Should -Match "targetBranch: 'feature/o''hare'[\s\S]*?secretVariables:`r?`n\s+- 'DataverseEnvVar_contoso_OHare'"
        $regeneratedContent | Should -Match "targetBranch: 'feature/next'"

        Update-AzDoEnvironmentAnalysisPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -BranchDefinitions @() `
            -DefaultBranch main `
            -SharedRepositoryName project/shared `
            -SharedRepositoryRef stable `
            -BuildPipelineName 'Example - BUILD' `
            -UseAlm4DataverseExtension $true | Should -BeTrue
        Test-Path -LiteralPath $path | Should -BeFalse
    }

    It 'bounds long environment analysis stage identifiers within the Azure limit' {
        $longBranch = 'feature/' + ('a' * 90)
        $longEnvironment = 'TEST_' + ('b' * 60)
        $definitions = @(
            [pscustomobject]@{
                BranchName = $longBranch
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = $longEnvironment; ScheduledAnalysisEnabled = $false })
            }
            [pscustomobject]@{
                BranchName = $longBranch + '-2'
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = $longEnvironment; ScheduledAnalysisEnabled = $false })
            }
        )
        Update-AzDoEnvironmentAnalysisPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -BranchDefinitions $definitions `
            -DefaultBranch main `
            -SharedRepositoryName project/shared `
            -SharedRepositoryRef stable `
            -BuildPipelineName 'Example - BUILD' `
            -UseAlm4DataverseExtension $true | Should -BeTrue
        $path = Join-Path $workingRoot 'pipelines/COMPARE.yml'
        $content = Get-Content -LiteralPath $path -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedAzurePipelineSchema -Path $path
        $targetIds = @([regex]::Matches($content, "(?m)^\s+targetId: '([^']+)'\s*$") | ForEach-Object { $_.Groups[1].Value })
        $targetIds.Count | Should -Be 2
        foreach ($targetId in $targetIds) {
            ('Analyze_' + $targetId).Length | Should -BeLessOrEqual 64
            $targetId | Should -Match '_[0-9a-f]{8}$'
        }
        $targetIds[0] | Should -Not -Be $targetIds[1]
    }

    It 'does not carry Azure COMPARE secrets to a branch with different casing' {
        $definitions = @([pscustomobject]@{
                BranchName = 'main'
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'QA' })
            })
        Update-AzDoEnvironmentAnalysisPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -BranchDefinitions $definitions `
            -DefaultBranch main `
            -SharedRepositoryName project/shared `
            -SharedRepositoryRef stable `
            -BuildPipelineName 'Example - BUILD' `
            -UseAlm4DataverseExtension $true | Should -BeTrue

        $path = Join-Path $workingRoot 'pipelines/COMPARE.yml'
        $customizedContent = (Get-Content -LiteralPath $path -Raw).Replace(
            "        targetBranch: 'main'",
            "        targetBranch: 'Main'"
        ).Replace(
            "        sharedTemplateVersion: '15'",
            "        sharedTemplateVersion: '15'`n        secretVariables:`n          - 'CASE_DISTINCT_SECRET'"
        )
        Set-Content -LiteralPath $path -Value $customizedContent -NoNewline

        Update-AzDoEnvironmentAnalysisPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -BranchDefinitions $definitions `
            -DefaultBranch main `
            -SharedRepositoryName project/shared `
            -SharedRepositoryRef stable `
            -BuildPipelineName 'Example - BUILD' `
            -UseAlm4DataverseExtension $true | Should -BeTrue

        $regeneratedContent = Get-Content -LiteralPath $path -Raw
        $regeneratedContent | Should -Match "targetBranch: 'main'"
        $regeneratedContent | Should -Not -Match 'CASE_DISTINCT_SECRET'
    }

    It 'omits the Azure schedule when every target opts out but keeps manual selection' {
        $definitions = @([pscustomobject]@{
                BranchName = 'main'
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'QA'; ScheduledAnalysisEnabled = $false })
            })
        Update-AzDoEnvironmentAnalysisPipelineInWorkingTree `
            -RepoRoot $workingRoot `
            -BranchDefinitions $definitions `
            -DefaultBranch main `
            -SharedRepositoryName project/shared `
            -SharedRepositoryRef stable `
            -BuildPipelineName 'Example - BUILD' `
            -UseAlm4DataverseExtension $true | Should -BeTrue

        $path = Join-Path $workingRoot 'pipelines/COMPARE.yml'
        $content = Get-Content -LiteralPath $path -Raw
        $null = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedAzurePipelineSchema -Path $path
        $content | Should -Not -Match '(?m)^schedules:'
        $content | Should -Match "eq\(variables\['Build.Reason'\], 'Manual'\)"
        $content | Should -Match "eq\(parameters.analysisTarget, 'main\|QA'\)"
    }

    It 'preserves per-environment extra deployment parameters when regenerating stages' {
        $deployPath = Join-Path $workingRoot 'pipelines/DEPLOY-main.yml'
        $environments = @([pscustomobject]@{ ShortName = 'QA' }, [pscustomobject]@{ ShortName = 'PROD' })
        Update-DeployPipelineInWorkingTree -RepoRoot $workingRoot -Branch main -SharedRepositoryName shared -Environments $environments | Should -BeTrue
        $original = (Get-Content -LiteralPath $deployPath -Raw).Replace("`r`n", "`n")
        $prodEntry = "      environmentName: PROD`n      useAlm4DataverseExtension: true`n"
        $original | Should -Match ([regex]::Escape($prodEntry))
        $customized = $original.Replace($prodEntry, $prodEntry + "      timeoutInMinutes: 120`n      secretVariables:`n        - DataverseEnvVar_contoso_APIKey`n")
        Set-Content -LiteralPath $deployPath -Value $customized -NoNewline

        $reordered = @([pscustomobject]@{ ShortName = 'UAT' }, [pscustomobject]@{ ShortName = 'PROD' })
        Update-DeployPipelineInWorkingTree -RepoRoot $workingRoot -Branch main -SharedRepositoryName shared -Environments $reordered | Should -BeTrue
        $content = Get-Content -LiteralPath $deployPath -Raw
        $parsed = ConvertFrom-Yaml -Yaml $content -ErrorAction Stop
        Assert-GeneratedAzurePipelineSchema -Path $deployPath

        $stages = @($parsed.stages)
        $stages.Count | Should -Be 2
        $stages[0].parameters.environmentName | Should -Be 'UAT'
        $stages[0].parameters.ContainsKey('secretVariables') | Should -BeFalse
        $stages[1].parameters.environmentName | Should -Be 'PROD'
        $stages[1].parameters.timeoutInMinutes | Should -Be 120
        @($stages[1].parameters.secretVariables) | Should -Be @('DataverseEnvVar_contoso_APIKey')
        $content | Should -Not -Match 'environmentName: QA'

        Update-DeployPipelineInWorkingTree -RepoRoot $workingRoot -Branch main -SharedRepositoryName shared -Environments $reordered | Should -BeFalse
    }

    It 'removes the DEPLOY file when a branch has no deployment environments' {
        $deployPath = Join-Path $workingRoot 'pipelines/DEPLOY-develop.yml'
        Update-DeployPipelineInWorkingTree -RepoRoot $workingRoot -Branch develop -SharedRepositoryName shared -Environments @([pscustomobject]@{ ShortName = 'QA' }) | Should -BeTrue
        Test-Path -LiteralPath $deployPath | Should -BeTrue

        # A branch can have a DEV environment and no deployment target.
        Update-DeployPipelineInWorkingTree -RepoRoot $workingRoot -Branch develop -SharedRepositoryName shared -Environments @() | Should -BeTrue
        Test-Path -LiteralPath $deployPath | Should -BeFalse
        Update-DeployPipelineInWorkingTree -RepoRoot $workingRoot -Branch develop -SharedRepositoryName shared -Environments @() | Should -BeFalse
    }

    It 'preserves an existing BUILD secretVariables block when rewriting the caller' {
        $buildPath = Join-Path $workingRoot 'pipelines/BUILD.yml'
        Update-AzDoBuildPipelineInWorkingTree -RepoRoot $workingRoot -SharedRepositoryName shared -BuildEnvironmentName 'Build' -UseAlm4DataverseExtension $true
        Add-Content -LiteralPath $buildPath -Value "`n    secretVariables:`n      - DataverseEnvVar_contoso_APIKey"

        Update-AzDoBuildPipelineInWorkingTree -RepoRoot $workingRoot -SharedRepositoryName shared -BuildEnvironmentName 'Validation' -UseAlm4DataverseExtension $true
        $parsed = Get-Content -LiteralPath $buildPath -Raw | ConvertFrom-Yaml -ErrorAction Stop
        Assert-GeneratedAzurePipelineSchema -Path $buildPath
        $parameters = @($parsed.stages)[0].parameters
        $parameters.buildEnvironmentName | Should -Be 'Validation'
        @($parameters.secretVariables) | Should -Be @('DataverseEnvVar_contoso_APIKey')
    }

    It 'rejects syntactically valid pipeline YAML that violates the Microsoft schema' {
        if (-not $script:azurePipelineSchemaPath) {
            Set-ItResult -Skipped -Because 'The Azure Pipelines schema validator is installed in CI.'
            return
        }

        $invalidPath = Join-Path $TestDrive 'invalid-pipeline.yml'
        Set-Content -LiteralPath $invalidPath -Value 'stages: not-a-list'
        $null = & $script:nodePath $script:azurePipelineValidatorPath `
            --schema $script:azurePipelineSchemaPath $invalidPath 2>&1
        $LASTEXITCODE | Should -Not -Be 0
    }

    It 'creates missing caller files instead of failing' {
        Update-AzDoBuildPipelineInWorkingTree -RepoRoot $TestDrive -SharedRepositoryName shared -BuildEnvironmentName '' -UseAlm4DataverseExtension $true | Out-Null
        Test-Path (Join-Path $TestDrive 'pipelines/BUILD.yml') | Should -BeTrue
        Update-DeployPipelineInWorkingTree -RepoRoot $workingRoot -Branch absent -SharedRepositoryName shared -Environments @([pscustomobject]@{ ShortName = 'QA' }) | Should -BeTrue
        Get-Content (Join-Path $workingRoot 'pipelines/DEPLOY-absent.yml') -Raw | Should -Match 'environmentName: QA'
    }
}

Describe 'Azure DevOps pipeline and endpoint reconciliation' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-azdo.ps1'
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    Describe 'Azure DevOps provisioning primitives' {
        BeforeAll {
            $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-azdo.ps1'
            foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
                Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
            }

            function Get-VSTeamQueue {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Mock command signature; Pester inspects these arguments.')]
                param($ProjectName)
            }
            function Get-VSTeamUser {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'SubjectTypes', Justification = 'Mock command signature; Pester inspects these arguments.')]
                [CmdletBinding()]
                param($SubjectTypes)
            }
            function Get-VSTeamSecurityNamespace {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Id', Justification = 'Mock command signature; Pester inspects these arguments.')]
                [CmdletBinding()]
                param($Id)
            }
            function Get-VSTeamAccessControlList {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
                [CmdletBinding()]
                param($SecurityNamespaceId, $Token, $Descriptors)
            }
            function Get-VSTeamGroup {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Mock command signature; Pester inspects these arguments.')]
                [CmdletBinding()]
                param($ProjectName)
            }
        }

        BeforeEach {
            $script:previousGlobalAdoAccessToken = Get-Variable -Name adoAccessToken -Scope Global -ErrorAction SilentlyContinue
            Set-Variable -Name adoAccessToken -Value ([pscustomobject]@{ Token = '' }) -Scope Global
            $script:adoAccessToken = Get-Variable -Name adoAccessToken -Scope Global -ValueOnly
            $script:agentQueues = @()
            Mock Get-VSTeamQueue { $script:agentQueues }
            Mock Get-VSTeamUser { @() }
            Mock Get-VSTeamSecurityNamespace { @() }
            Mock Get-VSTeamAccessControlList { @() }
            Mock Get-VSTeamGroup { @() }
            Mock Invoke-VSTeamRequest { }
            Mock Invoke-RestMethod { [pscustomobject]@{ count = 0; value = @() } }
        }

        AfterEach {
            if ($script:previousGlobalAdoAccessToken) {
                Set-Variable -Name adoAccessToken -Value $script:previousGlobalAdoAccessToken.Value -Scope Global
            }
            else {
                Remove-Variable -Name adoAccessToken -Scope Global -ErrorAction SilentlyContinue
            }
        }

        It 'prefers Azure Pipelines then Default and falls back to the first queue' -ForEach @(
            @{
                Queues = @(
                    [pscustomobject]@{ name = 'Default'; id = 1 }
                    [pscustomobject]@{ name = 'Azure Pipelines'; id = 2 }
                )
                Expected = 2
            }
            @{
                Queues = @(
                    [pscustomobject]@{ name = 'First'; id = 3 }
                    [pscustomobject]@{ name = 'Default'; id = 4 }
                )
                Expected = 4
            }
            @{
                Queues = @(
                    [pscustomobject]@{ name = 'First'; id = 5 }
                    [pscustomobject]@{ name = 'Second'; id = 6 }
                )
                Expected = 5
            }
        ) {
            $script:agentQueues = @($Queues)
            Get-AzDoDefaultAgentQueueId -Project 'example-project' | Should -Be $Expected
        }

        It 'rejects an empty queue list and queues without a usable id' {
            { Get-AzDoDefaultAgentQueueId -Project 'example-project' } | Should -Throw '*No agent queues found*'
            $script:agentQueues = @([pscustomobject]@{ name = 'Unusable'; id = 0 })
            { Get-AzDoDefaultAgentQueueId -Project 'example-project' } | Should -Throw '*Unable to resolve an agent queue id*'
        }

        It 'decodes service descriptors and skips malformed identities' {
            $decodedIdentity = 'org\project\Build:project-id'
            $encodedIdentity = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($decodedIdentity)).TrimEnd('=')
            $script:serviceIdentities = @(
                [pscustomobject]@{ descriptor = 'svc.%%%'; displayName = 'Malformed service identity' }
                [pscustomobject]@{ descriptor = "svc.$encodedIdentity"; displayName = 'Example Build Service' }
            )
            Mock Get-VSTeamUser { $script:serviceIdentities }

            Get-AzDoBuildServiceIdentity -ProjectId 'project-id' -ProjectName 'example-project' |
                Should -Be "Microsoft.TeamFoundation.ServiceIdentity;$decodedIdentity"
        }

        It 'throws when no decodable Build Service identity matches the project' {
            Mock Get-VSTeamUser { @([pscustomobject]@{ descriptor = 'svc.%%%'; displayName = 'Malformed service identity' }) }

            { Get-AzDoBuildServiceIdentity -ProjectId 'project-id' -ProjectName 'example-project' } |
                Should -Throw "*Unable to find Build Service identity with descriptor ending 'Build:project-id'*"
        }

        It 'resolves a security action bit by its display name and rejects missing metadata' {
            $namespace = [pscustomobject]@{
                name = 'Git Repositories'
                actions = @([pscustomobject]@{ name = 'Contribute'; displayName = 'Contribute access'; bit = 8 })
            }
            Get-AzDoSecurityNamespaceActionBit -Namespace $namespace -ActionName 'Contribute access' | Should -Be 8

            $missingBitNamespace = [pscustomobject]@{
                name = 'Git Repositories'
                actions = @([pscustomobject]@{ name = 'Contribute' })
            }
            { Get-AzDoSecurityNamespaceActionBit -Namespace $missingBitNamespace -ActionName 'Contribute' } |
                Should -Throw "*Unable to resolve action 'Contribute'*"
        }

        It 'returns the matching access-control entry and treats unreadable ACL data as absent' {
            $script:expectedAce = [pscustomobject]@{ allow = 4; deny = 1 }
            $aceDictionary = @{ 'example-descriptor' = $script:expectedAce }
            Mock Get-VSTeamAccessControlList { [pscustomobject]@{ acesDictionary = $aceDictionary } }

            $ace = Get-AzDoAccessControlEntry -NamespaceId 'namespace-id' -Token 'repoV2/project-id/repository-id' -Descriptor 'example-descriptor'
            $ace.allow | Should -Be 4
            $ace.deny | Should -Be 1

            Mock Get-VSTeamAccessControlList { throw 'ACL lookup failed' }
            Get-AzDoAccessControlEntry -NamespaceId 'namespace-id' -Token 'repoV2/project-id/repository-id' -Descriptor 'example-descriptor' |
                Should -BeNullOrEmpty
        }

        It 'preserves existing repository permission masks and clears only a Contribute deny' {
            Mock Get-AzDoBuildServiceIdentity { ' service-descriptor ' }
            Mock Get-AzDoSecurityNamespaceByName { [pscustomobject]@{ Id = 'namespace-id' } }
            Mock Get-AzDoSecurityNamespaceActionBit { 8 }
            Mock Get-AzDoAccessControlEntry { [pscustomobject]@{ allow = 2; deny = 8 } }
            Mock Set-AzDoAccessControlEntry { }

            Initialize-AzDoBuildServiceRepositoryPermission -ProjectName 'example-project' -ProjectId 'project-id' -RepositoryId 'repository-id'

            Should -Invoke Set-AzDoAccessControlEntry -Times 1 -Exactly -ParameterFilter {
                $NamespaceId -eq 'namespace-id' -and
                $Token -eq 'repoV2/project-id/repository-id' -and
                $Descriptor -eq 'service-descriptor' -and
                $Allow -eq 10 -and
                $Deny -eq 0
            }

            Mock Get-AzDoAccessControlEntry { [pscustomobject]@{ allow = 8; deny = 0 } }
            Initialize-AzDoBuildServiceRepositoryPermission -ProjectName 'example-project' -ProjectId 'project-id' -RepositoryId 'repository-id'
            Should -Invoke Set-AzDoAccessControlEntry -Times 1 -Exactly
        }

        It 'grants Contribute, CreateBranch and PullRequestContribute together' {
            Mock Get-AzDoBuildServiceIdentity { 'service-descriptor' }
            Mock Get-AzDoSecurityNamespaceByName { [pscustomobject]@{ Id = 'namespace-id' } }
            Mock Get-AzDoSecurityNamespaceActionBit {
                switch ($ActionName) {
                    'Contribute' { 4 }
                    'CreateBranch' { 16 }
                    'PullRequestContribute' { 64 }
                }
            }
            Mock Get-AzDoAccessControlEntry { $null }
            Mock Set-AzDoAccessControlEntry { }

            Initialize-AzDoBuildServiceRepositoryPermission -ProjectName 'example-project' -ProjectId 'project-id' -RepositoryId 'repository-id'

            Should -Invoke Set-AzDoAccessControlEntry -Times 1 -Exactly -ParameterFilter { $Allow -eq 84 -and $Deny -eq 0 }
        }

        It 'leaves existing variable-group Approval and ExclusiveLock checks untouched' {
            $script:existingChecks = [pscustomobject]@{
                count = 2
                value = @(
                    [pscustomobject]@{
                        resource = [pscustomobject]@{ type = 'variablegroup'; id = '12' }
                        type = [pscustomobject]@{ name = 'Approval' }
                    }
                    [pscustomobject]@{
                        resource = [pscustomobject]@{ type = 'variablegroup'; id = '12' }
                        type = [pscustomobject]@{ name = 'ExclusiveLock' }
                    }
                )
            }
            Mock Invoke-RestMethod { $script:existingChecks }

            Initialize-AzDoVariableGroupApproval -Organization 'example-org' -Project 'example-project' -VariableGroupId '12' -VariableGroupName 'TEST' -ApproverTeam ([pscustomobject]@{ name = 'TEST deployment approvers' })
            Initialize-AzDoVariableGroupExclusiveLock -Organization 'example-org' -Project 'example-project' -VariableGroupId '12' -VariableGroupName 'TEST'

            Should -Invoke Invoke-RestMethod -Times 2 -Exactly -ParameterFilter { $Method -eq 'Get' }
            Should -Invoke Invoke-VSTeamRequest -Times 0 -Exactly
            Should -Invoke Get-VSTeamGroup -Times 0 -Exactly
        }

        It 'creates missing variable-group Approval and ExclusiveLock checks' {
            $script:createdCheckTypes = @()
            Mock Get-VSTeamGroup {
                [pscustomobject]@{
                    principalName = 'TEST deployment approvers'
                    displayName = 'TEST deployment approvers'
                    originId = 'group-id'
                    descriptor = 'group-descriptor'
                }
            }
            Mock Invoke-VSTeamRequest {
                $check = $Body | ConvertFrom-Json
                $script:createdCheckTypes += $check.type.name
            }

            Initialize-AzDoVariableGroupApproval -Organization 'example-org' -Project 'example-project' -VariableGroupId '12' -VariableGroupName 'TEST' -ApproverTeam ([pscustomobject]@{ name = 'TEST deployment approvers' })
            Initialize-AzDoVariableGroupExclusiveLock -Organization 'example-org' -Project 'example-project' -VariableGroupId '12' -VariableGroupName 'TEST'

            $script:createdCheckTypes | Should -HaveCount 2
            $script:createdCheckTypes[0] | Should -Be 'Approval'
            $script:createdCheckTypes[1] | Should -Be 'ExclusiveLock'
            Should -Invoke Get-VSTeamGroup -Times 1 -Exactly
            Should -Invoke Invoke-VSTeamRequest -Times 2 -Exactly -ParameterFilter {
                $Method -eq 'POST' -and $Resource -eq 'pipelines/checks/configurations'
            }
        }
    }

    BeforeEach {
        $script:adoAccessToken = [pscustomobject]@{ Token = 'fake-token' }
        $script:apiExists = $false
        $script:pipelineDefinition = [pscustomobject]@{ id = 7; name = 'BUILD'; path = '\'; repository = [pscustomobject]@{ id = 'repo-id'; name = 'repo'; defaultBranch = 'refs/heads/main' }; process = [pscustomobject]@{ type = 2; yamlFilename = 'pipelines/BUILD.yml' } }
        $script:apiEndpoint = $null
        Mock Write-Section {}
        Mock Start-Sleep {}
        Mock Get-VSTeamBuildDefinition { if ($script:apiExists) { $script:pipelineDefinition } }
        Mock Invoke-VSTeamRequest { [pscustomobject]@{ id = 7 } }
        Mock Get-VSTeamServiceEndpoint { if ($script:apiEndpoint) { $script:apiEndpoint } }
        Mock Remove-VSTeamServiceEndpoint { $script:apiEndpoint = $null }
        Mock Add-VSTeamServiceEndpoint {
            $script:apiEndpoint = [pscustomobject]@{ id = 8; name = $EndpointName; url = $Object.url; authorization = [pscustomobject]@{ scheme = $Object.authorization.scheme; parameters = [pscustomobject]$Object.authorization.parameters } }
            $script:apiEndpoint
        }
        Mock Invoke-RestMethod {
            if ($Method -eq 'Get') {
                [pscustomobject]@{ value = @([pscustomobject]@{ name = 'TEST'; id = 8 } | Where-Object { $script:apiExists }); pipelines = @([pscustomobject]@{ id = 7; authorized = $true } | Where-Object { $script:apiExists }) }
            }
            else { [pscustomobject]@{ id = 8 } }
        }
    }

    It 'creates or preserves a current YAML pipeline' -ForEach @(
        @{ Exists = $false }
        @{ Exists = $true }
    ) {
        $script:apiExists = $Exists
        Initialize-AzDoYamlPipelineDefinition -Project project -Repository ([pscustomobject]@{ Id = 'repo-id'; Name = 'repo' }) -DefinitionName BUILD -YamlPath /pipelines/BUILD.yml -DefinitionBranch refs/heads/main -QueueId 1
        $writes = if ($Exists) { 0 } else { 1 }
        Should -Invoke Invoke-VSTeamRequest -Times $writes -Exactly -ParameterFilter {
            $payload = $Body | ConvertFrom-Json
            $Method -eq 'POST' -and $payload.process.type -eq 2 -and $payload.process.yamlFilename -eq 'pipelines/BUILD.yml' -and $payload.repository.defaultBranch -eq 'refs/heads/main'
        }
    }

    It 'creates a service connection when endpoint results contain unnamed entries' {
        $script:endpointLookupCount = 0
        Mock Get-VSTeamServiceEndpoint {
            $script:endpointLookupCount++
            if ($script:endpointLookupCount -eq 1) {
                return [pscustomobject]@{ id = 'unnamed-endpoint' }
            }
            return $script:apiEndpoint
        }

        $result = Initialize-AzDoServiceEndpoint `
            -ProjectName project `
            -ServiceEndpointName TEST `
            -EnvironmentUrl 'https://test.example.com' `
            -ApplicationId app-id `
            -TenantId example.com `
            -AuthType WIF

        $result.id | Should -Be 8
        Should -Invoke Add-VSTeamServiceEndpoint -Times 1 -Exactly -ParameterFilter {
            $EndpointType -eq 'powerplatform-spn' -and $Object.url -eq 'https://test.example.com'
        }
    }

    It 'updates a pipeline when the YAML path or branch has changed' {
        $script:apiExists = $true
        Initialize-AzDoYamlPipelineDefinition -Project project -Repository ([pscustomobject]@{ Id = 'repo-id'; Name = 'repo' }) -DefinitionName BUILD -YamlPath pipelines/BUILD-new.yml -DefinitionBranch release -QueueId 1
        Should -Invoke Invoke-VSTeamRequest -Times 1 -Exactly -ParameterFilter {
            $payload = $Body | ConvertFrom-Json
            $Method -eq 'PUT' -and $Resource -eq 'build/definitions/7' -and $payload.process.yamlFilename -eq 'pipelines/BUILD-new.yml' -and $payload.repository.defaultBranch -eq 'refs/heads/release'
        }
    }

    It 'creates, reuses or refreshes an endpoint using <AuthType>' -ForEach @(
        @{ AuthType = 'WIF'; Existing = $false; Drift = $false }
        @{ AuthType = 'WIF'; Existing = $true; Drift = $false }
        @{ AuthType = 'WIF'; Existing = $true; Drift = $true }
        @{ AuthType = 'Secret'; Existing = $false; Drift = $false }
        @{ AuthType = 'Secret'; Existing = $true; Drift = $true }
    ) {
        if ($Existing) { $script:apiEndpoint = [pscustomobject]@{ id = 8; name = 'TEST'; url = 'https://test.example.com'; authorization = [pscustomobject]@{ scheme = 'WorkloadIdentityFederation'; parameters = [pscustomobject]@{ serviceprincipalid = $(if ($Drift) { 'old-app' } else { 'app-id' }); tenantid = 'example.com' } } } }
        $parameters = @{ ProjectName = 'project'; ServiceEndpointName = 'TEST'; EnvironmentUrl = 'https://test.example.com'; ApplicationId = 'app-id'; TenantId = 'example.com'; AuthType = $AuthType }
        if ($AuthType -eq 'Secret') { $parameters.ClientSecret = 'fake-secret' }
        $result = Initialize-AzDoServiceEndpoint @parameters
        $result.id | Should -Be 8
        $writes = if ($Existing -and -not $Drift) { 0 } else { 1 }
        Should -Invoke Add-VSTeamServiceEndpoint -Times $writes -Exactly -ParameterFilter { $EndpointType -eq 'powerplatform-spn' -and $Object.url -eq 'https://test.example.com' }
        $deletes = if ($Existing -and $Drift) { 1 } else { 0 }
        Should -Invoke Remove-VSTeamServiceEndpoint -Times $deletes -Exactly -ParameterFilter { $Id -eq 8 -and $Force }
        if ($AuthType -eq 'Secret') { $result.authorization.parameters.clientSecret | Should -Be fake-secret }
        else { $result.authorization.scheme | Should -Be WorkloadIdentityFederation }
    }

    It 'rejects secret authentication without a secret before creating an endpoint' {
        { Initialize-AzDoServiceEndpoint -ProjectName project -ServiceEndpointName TEST -EnvironmentUrl https://test.example.com -ApplicationId app-id -TenantId example.com -AuthType Secret } | Should -Throw '*ClientSecret is required*'
        Should -Invoke Add-VSTeamServiceEndpoint -Times 0 -Exactly
    }

    It 'does not create an endpoint when existing connections cannot be read' {
        Mock Get-VSTeamServiceEndpoint { throw '403 Forbidden' }

        {
            Initialize-AzDoServiceEndpoint `
                -ProjectName project `
                -ServiceEndpointName TEST `
                -EnvironmentUrl https://test.example.com `
                -ApplicationId app-id `
                -TenantId example.com `
                -AuthType WIF
        } | Should -Throw '*Cannot inspect service connection*Grant service-connection read access*'

        Should -Invoke Add-VSTeamServiceEndpoint -Times 0 -Exactly
    }

    It 'warns when a created WIF endpoint cannot be read back' {
        $script:endpointLookupCount = 0
        Mock Get-VSTeamServiceEndpoint {
            $script:endpointLookupCount++
            if ($script:endpointLookupCount -gt 1) { throw '403 Forbidden' }
            return @()
        }
        Mock Write-Warning {}

        $result = Initialize-AzDoServiceEndpoint `
            -ProjectName project `
            -ServiceEndpointName TEST `
            -EnvironmentUrl https://test.example.com `
            -ApplicationId app-id `
            -TenantId example.com `
            -AuthType WIF

        $result.id | Should -Be 8
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*could not read back its WIF details*'
        }
    }

    It 'creates or reuses deployment environments and grants only missing pipeline permissions' -ForEach @(
        @{ Exists = $false }
        @{ Exists = $true }
    ) {
        $script:apiExists = $Exists
        $result = Initialize-AzDoEnvironment -Organization org -Project project -EnvironmentName TEST -Description Deployment
        $result.id | Should -Be 8
        Initialize-AzDoPipelinePermission -Organization org -Project project -ResourceType endpoint -ResourceId 8 -PipelineId 7
        $writes = if ($Exists) { 0 } else { 1 }
        Should -Invoke Invoke-RestMethod -Times $writes -Exactly -ParameterFilter { $Method -eq 'Post' }
        Should -Invoke Invoke-RestMethod -Times $writes -Exactly -ParameterFilter { $Method -eq 'Patch' -and ($Body | ConvertFrom-Json).pipelines[0].authorized }
    }

    It 'assigns DEPLOY definitions to their configured branch rather than the repository default' {
        Mock Get-AzDoDefaultAgentQueueId { 1 }
        Mock Initialize-AzDoYamlPipelineDefinition {}
        Initialize-AzDoMainRepositoryPipeline -Project project -Repository ([pscustomobject]@{ Id = 'repo-id'; Name = 'repo'; defaultBranch = 'refs/heads/main' }) -YamlFiles @('pipelines/BUILD.yml', 'pipelines/DEPLOY-release.yml')
        Should -Invoke Initialize-AzDoYamlPipelineDefinition -Times 1 -Exactly -ParameterFilter { $DefinitionName -eq 'repo-BUILD' -and $LegacyDefinitionName -eq 'BUILD' -and $DefinitionBranch -eq 'main' }
        Should -Invoke Initialize-AzDoYamlPipelineDefinition -Times 1 -Exactly -ParameterFilter { $DefinitionName -eq 'repo-DEPLOY-release' -and $LegacyDefinitionName -eq 'DEPLOY-release' -and $DefinitionBranch -eq 'release' }
    }
}
