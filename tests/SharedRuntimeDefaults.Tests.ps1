BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    . (Join-Path $repoRoot 'setup/azdo/repository-setup-state.ps1')
    . (Join-Path $repoRoot 'setup/github/repository-api-and-access.ps1')
    . (Join-Path $repoRoot 'setup/github/shared-workflow-repository.ps1')
    . (Join-Path $repoRoot 'setup/gitlab/repository-api.ps1')
    . (Join-Path $repoRoot 'setup/gitlab/branch-aware-setup.ps1')

    function Get-SharedDefaultsWarning {
        param($Defaults)
        @(Get-SetupRuntimeDependencyIssue -Configuration (Get-SetupRuntimeDependencyConfiguration -Config @{}) -Defaults $Defaults |
                Where-Object Key -eq 'sharedDefaults')
    }

    function Get-SharedTemplateRoot {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path (Join-Path $root 'copy-to-your-repo') -Force
        Set-Content -LiteralPath (Join-Path $root 'alm-config-defaults.psd1') -Value "@{ nodeVersion = '18' }"
        return $root
    }
}

Describe 'Shared runtime defaults from the selected shared repository' {
    BeforeEach {
        $script:SetupSharedRuntimeDependencyDefaultsCache = @{}
    }

    It 'parses repository text as data and rejects text that would run code' {
        $defaults = Get-SetupRuntimeDependencyDefaults -Content ([char]0xFEFF + "@{ nodeVersion = '24'; scriptDependencies = @{ Example = '1.0.0' } }") -Source "'shared' at 'main'"
        $defaults.IsAvailable | Should -BeTrue
        $defaults.NodeVersion | Should -Be '24'
        $defaults.ScriptDependencies['Example'] | Should -Be '1.0.0'
        $defaults.SourcePath | Should -Be "'shared' at 'main'"

        { Get-SetupRuntimeDependencyDefaults -Content '@{ nodeVersion = (Get-Date) }' } | Should -Throw
        { Get-SetupRuntimeDependencyDefaults -Content '<html>Sign in</html>' } | Should -Throw
        { Get-SetupRuntimeDependencyDefaults -Content '@{ nodeVersion = ' } | Should -Throw '*not a valid PowerShell data file*'
    }

    It 'reads the shipped defaults the same way as the file' {
        $path = Join-Path $repoRoot 'alm-config-defaults.psd1'
        $fromText = Get-SetupRuntimeDependencyDefaults -Content (Get-Content -LiteralPath $path -Raw) -Source $path
        $fromFile = Get-SetupRuntimeDependencyDefaults -Path $path
        ($fromText | ConvertTo-Json -Depth 5) | Should -Be ($fromFile | ConvertTo-Json -Depth 5)
    }

    It 'does not warn before a shared repository is selected' {
        Mock Invoke-RestMethod { throw 'Nothing should be read.' }
        Mock Invoke-GhApi { throw 'Nothing should be read.' }
        Mock Get-GitLabProjectFile { throw 'Nothing should be read.' }
        $unselected = @(
            Get-AzDoSharedRuntimeDependencyDefaults -RepositoryState ([ordered]@{ Repository = $null; Ref = 'main' }) -OrganizationName 'org' -ProjectName 'project' -AccessToken 'token'
            Get-GitHubSharedRuntimeDependencyDefaults -RepositoryState ([ordered]@{ Repository = ''; Reference = '' }) -TemplateRoot $TestDrive
            Get-GitLabSharedRuntimeDependencyDefaults
        )
        foreach ($defaults in $unselected) {
            $defaults.IsAvailable | Should -BeFalse
            Get-SharedDefaultsWarning -Defaults $defaults | Should -BeNullOrEmpty
        }
    }

    It 'warns with the repository and version when the selected version cannot be read' {
        Mock Get-GitLabProjectFile { throw '404 File Not Found' }
        $defaults = Get-GitLabSharedRuntimeDependencyDefaults -ProjectPath 'acme/shared' -Ref 'v1.0.0'
        $warning = @(Get-SharedDefaultsWarning -Defaults $defaults)
        $warning.Count | Should -Be 1
        $warning[0].Code | Should -Be 'ALM-039'
        $warning[0].Message | Should -Match "'acme/shared' at 'v1\.0\.0'"
    }

    It 'reads once for each selection and retries a failed read after a minute' {
        $script:sharedReadCount = 0
        $script:sharedReadFails = $true
        $reader = {
            $script:sharedReadCount++
            if ($script:sharedReadFails) { throw 'Forbidden' }
            "@{ nodeVersion = '24' }"
        }
        (Get-SetupSharedRuntimeDependencyDefaults -Source 'a' -CacheKey 'a' -ReadContent $reader).IsAvailable | Should -BeFalse
        $script:sharedReadFails = $false
        (Get-SetupSharedRuntimeDependencyDefaults -Source 'a' -CacheKey 'a' -ReadContent $reader).IsAvailable | Should -BeFalse
        $script:sharedReadCount | Should -Be 1

        $script:SetupSharedRuntimeDependencyDefaultsCache['a'].ReadAt = [datetime]::UtcNow.AddMinutes(-2)
        (Get-SetupSharedRuntimeDependencyDefaults -Source 'a' -CacheKey 'a' -ReadContent $reader).IsAvailable | Should -BeTrue
        $null = Get-SetupSharedRuntimeDependencyDefaults -Source 'a' -CacheKey 'a' -ReadContent $reader
        $script:sharedReadCount | Should -Be 2
        $null = Get-SetupSharedRuntimeDependencyDefaults -Source 'b' -CacheKey 'b' -ReadContent $reader
        $script:sharedReadCount | Should -Be 3
    }

    It 'requests the Azure Repos <Type> selected by <Ref>' -ForEach @(
        @{ Ref = 'main'; Type = 'branch'; Version = 'main' }
        @{ Ref = 'refs/heads/feature/a b'; Type = 'branch'; Version = 'feature%2Fa%20b' }
        @{ Ref = 'refs/tags/v1.2.3'; Type = 'tag'; Version = 'v1.2.3' }
        @{ Ref = ('a' * 40); Type = 'commit'; Version = ('a' * 40) }
    ) {
        Mock Invoke-RestMethod { [pscustomobject]@{ content = "@{ nodeVersion = '24' }" } }
        $state = [ordered]@{ Name = 'shared'; Repository = [pscustomobject]@{ Id = 'repo-id' }; Ref = $Ref; CopyRoot = (Join-Path $repoRoot 'copy-to-your-repo') }
        $defaults = Get-AzDoSharedRuntimeDependencyDefaults -RepositoryState $state -OrganizationName 'org' -ProjectName 'my project' -AccessToken 'token'
        $defaults.NodeVersion | Should -Be '24'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri.OriginalString -like 'https://dev.azure.com/org/my%20project/_apis/git/repositories/repo-id/items*' -and
            $Uri.OriginalString -like "*versionDescriptor.versionType=$Type&versionDescriptor.version=$Version&*" -and
            $Headers.Authorization -eq 'Bearer token'
        }
    }

    It 'reads the checked-out clone when Azure DevOps uses a GitHub shared source' {
        Mock Invoke-RestMethod { throw 'No Azure Repos copy exists.' }
        $state = [ordered]@{ Name = 'owner/shared'; Repository = $null; SourceProvider = 'GitHub'; Ref = 'main'; CopyRoot = (Join-Path (Get-SharedTemplateRoot) 'copy-to-your-repo') }
        (Get-AzDoSharedRuntimeDependencyDefaults -RepositoryState $state -OrganizationName 'org' -ProjectName 'project' -AccessToken 'token').NodeVersion | Should -Be '18'
    }

    It 'uses the release that will seed an empty Azure Repos repository, then the repository itself' {
        $root = Get-SharedTemplateRoot
        & git -C $root init --quiet
        & git -C $root config user.email 'fixture@example.invalid'
        & git -C $root config user.name 'Fixture'
        & git -C $root add .
        & git -C $root commit --quiet -m 'Release'
        & git -C $root tag 'v1.0.0'
        Set-Content -LiteralPath (Join-Path $root 'alm-config-defaults.psd1') -Value "@{ nodeVersion = '20' }"

        Mock Invoke-RestMethod { [pscustomobject]@{ content = "@{ nodeVersion = '24' }" } }
        $state = [ordered]@{ Name = 'shared'; Repository = [pscustomobject]@{ Id = 'repo-id' }; Ref = 'main'; Reference = 'v1.0.0'; UpdateKind = 'Seed'; CopyRoot = (Join-Path $root 'copy-to-your-repo') }
        $parameters = @{ RepositoryState = $state; OrganizationName = 'org'; ProjectName = 'project'; AccessToken = 'token' }
        (Get-AzDoSharedRuntimeDependencyDefaults @parameters).NodeVersion | Should -Be '18'
        $state.Reference = 'missing'
        (Get-AzDoSharedRuntimeDependencyDefaults @parameters).NodeVersion | Should -Be '20'
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
        $state.UpdateKind = 'UpToDate'
        (Get-AzDoSharedRuntimeDependencyDefaults @parameters).NodeVersion | Should -Be '24'
    }

    It 'follows the GitHub repository and reference as the selection changes' {
        Mock Invoke-GhApi {
            $node = if ($Endpoint -like '*ref=v2.0.0') { '26' } else { '24' }
            [pscustomobject]@{ content = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("@{ nodeVersion = '$node' }")) }
        }
        $state = [ordered]@{ Repository = ''; Reference = ''; ValidationError = '' }
        $templateRoot = Get-SharedTemplateRoot
        $command = Get-Command Get-GitHubSharedRuntimeDependencyDefaults
        $wizardState = [pscustomobject]@{ RepositoryRoot = 'app' }
        Set-SetupRuntimeDependencyDefaultsReader -WizardState $wizardState -Reader {
            & $command -RepositoryState $state -TemplateRoot $templateRoot
        }.GetNewClosure()

        $wizardState.RuntimeDependencyDefaults.IsSourceSelected | Should -BeFalse
        $state.Repository = 'owner/shared'
        $state.Reference = 'main'
        $wizardState.RuntimeDependencyDefaults.NodeVersion | Should -Be '24'
        $state.Reference = 'v2.0.0'
        $wizardState.RuntimeDependencyDefaults.NodeVersion | Should -Be '26'
        Should -Invoke Invoke-GhApi -Times 1 -Exactly -ParameterFilter { $Endpoint -eq 'repos/owner/shared/contents/alm-config-defaults.psd1?ref=v2.0.0' }
        $state.UpdateKind = 'Seed'
        $wizardState.RuntimeDependencyDefaults.NodeVersion | Should -Be '18'
    }

    It 'follows the GitLab project and reference stored in setup state' {
        Mock Get-GitLabProjectFile { "@{ nodeVersion = '$(if ($Ref -eq 'main') { '24' } else { '26' })' }" }
        $repo = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $repo
        $state = Get-GitLabSetupState -RepoRoot $repo -Config @{ repository = 'acme/shared'; ref = 'main' }
        $state.RuntimeDependencyDefaults.NodeVersion | Should -Be '24'
        $state.SharedRef = 'v2.0.0'
        $state.RuntimeDependencyDefaults.NodeVersion | Should -Be '26'
        Should -Invoke Get-GitLabProjectFile -Times 1 -Exactly -ParameterFilter { $ProjectPath -eq 'acme/shared' -and $Path -eq 'alm-config-defaults.psd1' -and $Ref -eq 'v2.0.0' }
    }
}
