BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    . (Join-Path $repoRoot 'tests/helpers/SetupTestHelpers.ps1')
    # Fail closed at external boundaries: later mocks simulate provider/native behavior while
    # generated configuration and workflow files are still written to real fixture directories.
    function git { throw 'Unexpected live Git command' }
    function gh { throw 'Unexpected live GitHub command' }
    function Get-VSTeamProject {}
    function Get-VSTeamExtension {}
    function Add-VSTeamExtension {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)][string]$PublisherId,
            [Parameter(Mandatory)][string]$ExtensionId
        )
    }
    function Set-VSTeamDefaultProject {
        [CmdletBinding(SupportsShouldProcess = $true)]
        param($Project)
        if ($PSCmdlet.ShouldProcess($Project, 'Set default project')) { throw 'Unexpected live project configuration.' }
    }
    function Get-VSTeamBuildDefinition {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param($ProjectName, $Id)
    }
    function Get-VSTeamGitRepository {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Mock command signature; Pester inspects this argument.')]
        [CmdletBinding()]
        param($ProjectName)
    }
    function Get-VSTeamGitCommit {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Mock command signature; Pester inspects this argument.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepositoryId', Justification = 'Mock command signature; Pester inspects this argument.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Top', Justification = 'Mock command signature; Pester inspects this argument.')]
        [CmdletBinding()]
        param($ProjectName, $RepositoryId, $Top)
        throw 'Unexpected live commit lookup.'
    }
    function Invoke-VSTeamRequest {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Method', Justification = 'Mock command signature; Pester inspects this argument.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Resource', Justification = 'Mock command signature; Pester inspects this argument.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Body', Justification = 'Mock command signature; Pester inspects this argument.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ContentType', Justification = 'Mock command signature; Pester inspects this argument.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Version', Justification = 'Mock command signature; Pester inspects this argument.')]
        [CmdletBinding()]
        param($Method, $Resource, $Body, $ContentType, $Version)
        throw 'Unexpected live Azure DevOps request.'
    }
    function Add-VSTeamGitRepository {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Name', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($ProjectName, $Name)
        throw 'Unexpected live repository creation.'
    }
}

Describe 'New-repository entrypoint routing' {
    It 'bypasses the mode menu and passes new-repository mode to Azure DevOps initialization' {
        $tokens = $null
        $parseErrors = $null
        $entrypointAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'setup-azdo.ps1'), [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty

        $modeBranch = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.IfStatementAst] -and
            $node.Extent.Text.Contains("'New or existing repository'") -and
            $node.Clauses[0].Item1.Extent.Text.Trim() -eq '$SharedRepositoryOnly'
        }, $true)
        $modeBranch | Should -Not -BeNullOrEmpty
        $newRepositoryClause = @($modeBranch.Clauses | Where-Object { $_.Item1.Extent.Text.Trim() -eq '$NewRepository' })
        $newRepositoryClause.Count | Should -Be 1
        $newRepositoryClause[0].Item2.Extent.Text | Should -Match '\$script:existingSetupMode\s*=\s*\$false'
        $newRepositoryClause[0].Item2.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Select-FromMenu'
        }, $true).Count | Should -Be 0
        $modeBranch.Clauses[0].Item2.Extent.Text | Should -Match '\$script:sharedRepositoryOnlyMode\s*=\s*\$true'
        $modeBranch.Clauses[0].Item2.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Select-FromMenu'
        }, $true).Count | Should -Be 0
        $modeBranch.ElseClause.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Select-FromMenu'
        }, $true).Count | Should -BeGreaterThan 0
        $modeBranch.Extent.Text | Should -Match 'Update a shared repository only'
        $modeBranch.Extent.Text | Should -Match 'Create a shared repository only'
        $modeBranch.Extent.Text | Should -Match '\$script:createSharedRepositoryOnlyMode\s*=\s*\$setupModeChoice -eq 2'
        $modeBranch.Extent.Text | Should -Match '\$script:sharedRepositoryOnlyMode\s*=\s*\$setupModeChoice -eq 3'

        $sharedRepositoryCreateCall = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Invoke-AzDoSharedRepositoryCreateOnlySetup'
        }, $true)
        $sharedRepositoryCreateCall | Should -Not -BeNullOrEmpty

        $sharedRepositoryOnlyCall = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Invoke-AzDoSharedRepositoryOnlySetup'
        }, $true)
        $sharedRepositoryOnlyCall | Should -Not -BeNullOrEmpty

        $initializationCall = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Initialize-AzDoProjectAndRepository' -and
            $node.Extent.Text -match '-NewRepository:\s*\$NewRepository'
        }, $true)
        $initializationCall | Should -Not -BeNullOrEmpty
    }

    It 'bypasses the mode menu and selects new setup mode for GitHub initialization' {
        $tokens = $null
        $parseErrors = $null
        $entrypointAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'setup-github.ps1'), [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty

        $modeBranch = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.IfStatementAst] -and
            $node.Extent.Text.Contains("'New or existing repository'") -and
            $node.Clauses[0].Item1.Extent.Text.Trim() -eq '$SharedRepositoryOnly'
        }, $true)
        $modeBranch | Should -Not -BeNullOrEmpty
        $newRepositoryClause = @($modeBranch.Clauses | Where-Object { $_.Item1.Extent.Text.Trim() -eq '$NewRepository' })
        $newRepositoryClause.Count | Should -Be 1
        $newRepositoryClause[0].Item2.Extent.Text | Should -Match '\$script:existingSetupMode\s*=\s*\$false'
        $newRepositoryClause[0].Item2.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Select-FromMenu'
        }, $true).Count | Should -Be 0
        $modeBranch.Clauses[0].Item2.Extent.Text | Should -Match '\$script:sharedRepositoryOnlyMode\s*=\s*\$true'
        $modeBranch.Clauses[0].Item2.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Select-FromMenu'
        }, $true).Count | Should -Be 0
        $modeBranch.ElseClause.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Select-FromMenu'
        }, $true).Count | Should -BeGreaterThan 0
        $modeBranch.Extent.Text | Should -Match 'Update a shared repository only'
        $modeBranch.Extent.Text | Should -Match 'Create a shared repository only'
        $modeBranch.Extent.Text | Should -Match '\$script:createSharedRepositoryOnlyMode\s*=\s*\$setupModeChoice -eq 2'
        $modeBranch.Extent.Text | Should -Match '\$script:sharedRepositoryOnlyMode\s*=\s*\$setupModeChoice -eq 3'

        $sharedRepositoryCreateCall = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Invoke-GitHubSharedRepositoryCreateOnlySetup'
        }, $true)
        $sharedRepositoryCreateCall | Should -Not -BeNullOrEmpty

        $sharedRepositoryOnlyCall = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Invoke-GitHubSharedRepositoryOnlySetup'
        }, $true)
        $sharedRepositoryOnlyCall | Should -Not -BeNullOrEmpty

        $initializationCall = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Initialize-GitHubApplicationRepositoryContext' -and
            $node.Extent.Text -match '-NewSetupMode:\s*\(-not\s+\$script:existingSetupMode\)'
        }, $true)
        $initializationCall | Should -Not -BeNullOrEmpty
    }
}

Describe 'Azure DevOps repository selection and working trees' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-azdo.ps1'
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        $script:workingTemp = $env:TEMP
        $script:workingExitCode = Get-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
        # Production working-tree helpers allocate under TEMP; redirect even failed clones
        # into this case's disposable tree and preserve whether LASTEXITCODE existed at all.
        $env:TEMP = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item $env:TEMP -ItemType Directory | Out-Null
        $global:LASTEXITCODE = 0
        $script:ALM4DataverseRef = 'stable'
        $script:workingHasCommits = $true
        $script:workingCheckoutFallback = $false
        $script:workingFailure = ''
        $script:repoMenuIndex = 0
        $script:workingRepository = [pscustomobject]@{ Id = 'shared-id'; Name = 'shared'; remoteUrl = 'https://example.invalid/shared'; defaultBranch = 'refs/heads/main' }
        Mock Write-Section {}
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Select-FromMenu { $script:repoMenuIndex }
        Mock Read-TextWithDefault { 'newrepo' }
        Mock Read-YesNo { $true }
        Mock Get-VSTeamGitRepository { $script:workingRepository; [pscustomobject]@{ Id = 'main-id'; Name = 'main'; remoteUrl = 'https://example.invalid/main'; defaultBranch = 'refs/heads/main' } }
        Mock Add-VSTeamGitRepository { [pscustomobject]@{ Id = 'new-id'; Name = $Name } }
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'clone') { New-Item $args[-1] -ItemType Directory -Force | Out-Null }
            if ($args -contains 'rev-parse' -and -not $script:workingHasCommits) { $global:LASTEXITCODE = 1 }
            if ($args -contains 'checkout' -and $script:workingCheckoutFallback -and $args -notcontains '-b' -and $args -notcontains '-B') { $global:LASTEXITCODE = 1 }
            if ($script:workingFailure -and $args -contains $script:workingFailure) { $global:LASTEXITCODE = 1; 'Simulated working tree failure' }
        }
    }

    AfterEach {
        $env:TEMP = $script:workingTemp
        if ($script:workingExitCode) { $global:LASTEXITCODE = $script:workingExitCode.Value }
        else { Remove-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue }
    }

    It 'checks commit presence and treats lookup failures as empty' {
        Mock Get-VSTeamGitCommit { [pscustomobject]@{ commitId = 'commit-1' } }
        Test-AzDoGitRepositoryCommit -Project project -RepositoryId shared-id | Should -BeTrue

        Mock Get-VSTeamGitCommit {}
        Test-AzDoGitRepositoryCommit -Project project -RepositoryId shared-id | Should -BeFalse

        Mock Get-VSTeamGitCommit { throw 'lookup failed' }
        Test-AzDoGitRepositoryCommit -Project project -RepositoryId shared-id | Should -BeFalse
    }

    It 'starts an Azure DevOps repository import with its source URL' {
        Mock Invoke-VSTeamRequest { [pscustomobject]@{ id = 'import-1' } }

        $result = Start-AzDoGitRepositoryImport `
            -RepositoryId shared-id `
            -SourceGitUrl 'https://example.invalid/template.git'

        $result.id | Should -Be 'import-1'
        Should -Invoke Invoke-VSTeamRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'POST' -and
            $Resource -eq 'git/repositories/shared-id/importRequests' -and
            $Body -like '*https://example.invalid/template.git*'
        }

        Start-AzDoGitRepositoryImport `
            -RepositoryId shared-id `
            -SourceGitUrl 'https://example.invalid/template.git' `
            -WhatIf | Should -BeNullOrEmpty
        Should -Invoke Invoke-VSTeamRequest -Times 1 -Exactly
    }

    It 'waits for import completion and reports failed, invalid and timed-out requests' {
        Mock Start-Sleep {}
        Mock Invoke-VSTeamRequest { [pscustomobject]@{ status = 'completed' } }

        $result = Wait-AzDoGitRepositoryImport `
            -RepositoryId shared-id `
            -ImportResponse ([pscustomobject]@{ ImportRequestId = 'import-1' })

        $result.status | Should -Be 'completed'
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 5 }

        Mock Invoke-VSTeamRequest { [pscustomobject]@{ state = 'failed'; message = 'example failure' } }
        {
            Wait-AzDoGitRepositoryImport `
                -RepositoryId shared-id `
                -ImportResponse ([pscustomobject]@{ id = 'import-2' })
        } | Should -Throw '*Repository import did not succeed. Status: failed*'

        {
            Wait-AzDoGitRepositoryImport -RepositoryId shared-id -ImportResponse ([pscustomobject]@{})
        } | Should -Throw '*Unable to determine import request ID*'

        {
            Wait-AzDoGitRepositoryImport `
                -RepositoryId shared-id `
                -ImportResponse ([pscustomobject]@{ importRequestId = 'import-3' }) `
                -TimeoutSeconds 0
        } | Should -Throw '*Timed out waiting for repository import*'
    }

    It 'continues polling when an import status response has no fields' {
        Mock Start-Sleep {}
        $script:importStatusResponses = [System.Collections.Generic.Queue[object]]::new()
        $script:importStatusResponses.Enqueue([pscustomobject]@{})
        $script:importStatusResponses.Enqueue([pscustomobject]@{ status = 'succeeded' })
        Mock Invoke-VSTeamRequest { $script:importStatusResponses.Dequeue() }

        $result = Wait-AzDoGitRepositoryImport `
            -RepositoryId shared-id `
            -ImportResponse ([pscustomobject]@{ id = 'import-1' })

        $result.status | Should -Be 'succeeded'
        Should -Invoke Invoke-VSTeamRequest -Times 2 -Exactly
    }

    It 'loads the caller pipeline helper before preparing the main repository working tree' {
        $tokens = $null
        $parseErrors = $null
        $entrypointAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'setup-azdo.ps1'), [ref]$tokens, [ref]$parseErrors)
        $providerAst = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-azdo.ps1'
        $helperDefinition = $providerAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
            $node.Name -eq 'Get-AzDoCallerSecretVariableBlock'
        }, $true)
        $helperLoad = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.IfStatementAst] -and
            $node.Extent.Text.Contains('$setupAzDoSourcePath') -and
            $node.Extent.Text.Contains('__SETUP_AZDO_LIB__')
        }, $true)
        $setupStep = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Invoke-WithErrorHandling' -and
            $node.Extent.Text.Contains('Preparing main repository working tree')
        }, $true)

        $helperDefinition | Should -Not -BeNullOrEmpty
        $helperLoad | Should -Not -BeNullOrEmpty
        $setupStep | Should -Not -BeNullOrEmpty
        $helperLoad.Extent.StartOffset | Should -BeLessThan $setupStep.Extent.StartOffset
    }

    It 'selects the preferred shared repository while excluding the application repository' {
        $result = Select-AzDoSharedRepository -ProjectName project -PreferredRepositoryName shared -ExcludeRepositoryName main
        $result.Id | Should -Be shared-id
        Should -Invoke Add-VSTeamGitRepository -Times 0 -Exactly
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            @($Items).Count -eq 2 -and
            $Items[0] -like 'Use current*' -and
            @($ActionItems) -contains 'Create a new repository'
        }
    }

    It 'limits shared repository selection to existing repositories when requested' {
        $result = Select-AzDoSharedRepository -ProjectName project -PreferredRepositoryName shared -ExcludeRepositoryName main -ExistingOnly
        $result.Id | Should -Be shared-id
        Should -Invoke Add-VSTeamGitRepository -Times 0 -Exactly
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            @($Items).Count -eq 1 -and
            @($Items) -notcontains 'Create a new repository' -and
            @($ActionItems).Count -eq 0
        }
    }

    It 'fails when existing-only shared repository selection has no candidate' {
        Mock Get-VSTeamGitRepository {
            [pscustomobject]@{ Id = 'main-id'; Name = 'main'; remoteUrl = 'https://example.invalid/main' }
        }

        { Select-AzDoSharedRepository -ProjectName project -ExcludeRepositoryName main -ExistingOnly } |
            Should -Throw '*No existing shared repository is available*'
        Should -Invoke Add-VSTeamGitRepository -Times 0 -Exactly
        Should -Invoke Select-FromMenu -Times 0 -Exactly
    }

    It 'automatically uses an accessible preferred shared repository' {
        $result = Select-AzDoSharedRepository -ProjectName project -PreferredRepositoryName shared -ExcludeRepositoryName main -UsePreferredIfAvailable
        $result.Id | Should -Be shared-id
        Should -Invoke Select-FromMenu -Times 0 -Exactly
    }

    It 'opens the selection menu when the preferred shared repository is inaccessible' {
        Mock Get-VSTeamGitRepository {
            [pscustomobject]@{ Id = 'replacement-id'; Name = 'replacement'; remoteUrl = 'https://example.invalid/replacement' }
        }
        $script:repoMenuIndex = 0

        $result = Select-AzDoSharedRepository -ProjectName project -PreferredRepositoryName missing -UsePreferredIfAvailable

        $result.Name | Should -Be replacement
        Should -Invoke Select-FromMenu -Times 1 -Exactly
    }

    It 'does not prompt when a required preferred shared repository is inaccessible' {
        Mock Get-VSTeamGitRepository {
            [pscustomobject]@{ Id = 'main-id'; Name = 'main' }
        }

        { Select-AzDoSharedRepository -ProjectName project -PreferredRepositoryName missing -UsePreferredIfAvailable -RequirePreferred } |
            Should -Throw '*not accessible*'
        Should -Invoke Select-FromMenu -Times 0 -Exactly
    }

    It 'validates a preferred shared repository without prompting' {
        $result = Select-AzDoSharedRepository -ProjectName project -PreferredRepositoryName shared -ValidatePreferredOnly

        $result.Name | Should -Be shared
        Should -Invoke Select-FromMenu -Times 0 -Exactly
    }

    It 'returns no repository when preferred-only validation cannot find it' {
        Mock Get-VSTeamGitRepository {
            [pscustomobject]@{ Id = 'main-id'; Name = 'main' }
        }

        $result = Select-AzDoSharedRepository -ProjectName project -PreferredRepositoryName missing -ValidatePreferredOnly

        $result | Should -BeNullOrEmpty
        Should -Invoke Select-FromMenu -Times 0 -Exactly
    }

    It 'updates shared repository state from the local scaffold and removes an old clone' {
        $localCopyRoot = Join-Path $TestDrive 'local-copy-to-your-repo'
        $previousClone = Join-Path $TestDrive 'previous-shared-clone'
        New-Item -ItemType Directory -Path $localCopyRoot, $previousClone -Force | Out-Null
        $state = [ordered]@{
            Repository = $null
            Name = ''
            Ref = ''
            CopyRoot = $localCopyRoot
            ClonePath = $previousClone
            UsesLocalCopyRoot = $true
            ValidationError = 'Configured shared repository was unavailable.'
        }
        $initialization = [pscustomobject]@{
            SharedRepo = $script:workingRepository
            SharedRepoName = 'shared'
            SharedRepositoryRef = 'stable'
            SharedRepositorySelectionError = ''
        }

        $result = Set-AzDoSharedRepositoryState `
            -RepositoryState $state `
            -Initialization $initialization `
            -AccessToken fake-token `
            -UpstreamGitSource https://example.invalid/upstream

        $result.Name | Should -Be shared
        $result.Ref | Should -Be stable
        $result.CopyRoot | Should -Be $localCopyRoot
        $result.ValidationError | Should -Be ''
        (Test-Path -LiteralPath $previousClone) | Should -BeFalse
        Should -Invoke git -Times 0 -Exactly
    }

    It 'preserves an automatic seed result in shared repository state' {
        $copyRoot = Join-Path $TestDrive 'seeded-copy-to-your-repo'
        New-Item -ItemType Directory -Path $copyRoot -Force | Out-Null
        $state = [ordered]@{
            Repository = [pscustomobject]@{ Id = 'shared-id'; Name = 'shared' }
            Name = 'shared'
            Id = 'shared-id'
            Ref = 'main'
            CopyRoot = $copyRoot
            ClonePath = $null
            UsesLocalCopyRoot = $true
            CreatedDuringSetup = $true
            UpdateKind = 'Unknown'
            PendingUpdate = $false
            UpdateStatus = ''
            UpdateStrategy = ''
            VersionUpdatedDuringSetup = $false
        }
        $initialization = [pscustomobject]@{
            SharedRepo = [pscustomobject]@{
                Id = 'shared-id'
                Name = 'shared'
                CreatedDuringSetup = $true
            }
            SharedRepoName = 'shared'
            SharedRepositoryRef = 'main'
            SharedRepositorySeedState = [pscustomobject]@{
                UpdateKind = 'Seed'
                UpdateStatus = "Seeded from 'feature/templates'."
                PendingUpdate = $false
                CanFastForward = $false
                IsAhead = $false
                Changed = $true
            }
        }

        $result = Set-AzDoSharedRepositoryState `
            -RepositoryState $state `
            -Initialization $initialization `
            -AccessToken fake-token `
            -UpstreamGitSource https://example.invalid/upstream

        $result.VersionUpdatedDuringSetup | Should -BeTrue
        $result.UpdateKind | Should -Be 'Seed'
        $result.UpdateStrategy | Should -Be 'Seed'
        $result.UpdateStatus | Should -Be "Seeded from 'feature/templates'."
    }

    It 'does not prepare shared repository state when WhatIf is requested' {
        $state = [ordered]@{
            Repository = $null
            Name = ''
            Ref = ''
            CopyRoot = $null
            ClonePath = $null
            UsesLocalCopyRoot = $false
        }
        $initialization = [pscustomobject]@{
            SharedRepo = $script:workingRepository
            SharedRepoName = 'shared'
            SharedRepositoryRef = 'stable'
        }

        $result = Set-AzDoSharedRepositoryState `
            -RepositoryState $state `
            -Initialization $initialization `
            -AccessToken fake-token `
            -UpstreamGitSource https://example.invalid/upstream `
            -WhatIf

        $result.Name | Should -Be ''
        $result.CopyRoot | Should -BeNullOrEmpty
        Should -Invoke git -Times 0 -Exactly
    }

    It 'checks out the selected repository ref before using it as a template source' {
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'clone') {
                $destination = [string]$args[-1]
                New-Item -ItemType Directory -Path (Join-Path $destination 'copy-to-your-repo') -Force | Out-Null
            }
            elseif ($args -contains 'for-each-ref') {
                'refs/remotes/origin/main'
                'refs/tags/v1.2.3+build.7'
            }
        }
        $state = [ordered]@{
            Repository = $null
            Name = ''
            Ref = ''
            CopyRoot = $null
            ClonePath = $null
            UsesLocalCopyRoot = $false
        }
        $initialization = [pscustomobject]@{
            SharedRepo = $script:workingRepository
            SharedRepoName = 'shared'
            SharedRepositoryRef = 'refs/tags/v1.2.3+build.7'
        }

        try {
            $result = Set-AzDoSharedRepositoryState `
                -RepositoryState $state `
                -Initialization $initialization `
                -AccessToken fake-token `
                -UpstreamGitSource https://example.invalid/upstream

            $result.CopyRoot | Should -Be (Join-Path $result.ClonePath 'copy-to-your-repo')
            (Test-Path -LiteralPath $result.CopyRoot -PathType Container) | Should -BeTrue
            Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'clone' }
            Should -Invoke git -Times 1 -Exactly -ParameterFilter {
                $args -contains 'checkout' -and
                $args -contains '--detach' -and
                $args -contains 'refs/tags/v1.2.3+build.7'
            }
        }
        finally {
            if ($state.ClonePath -and (Test-Path -LiteralPath $state.ClonePath)) {
                Remove-Item -LiteralPath $state.ClonePath -Recurse -Force
            }
        }
    }

    It 'opens a release tag that an earlier version recorded without refs/tags/' {
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'clone') {
                New-Item -ItemType Directory -Path (Join-Path ([string]$args[-1]) 'copy-to-your-repo') -Force | Out-Null
            }
            elseif ($args -contains 'for-each-ref') {
                'refs/remotes/origin/main'
                'refs/tags/v1.57.1'
            }
        }
        $state = [ordered]@{ Repository = $null; Name = ''; Ref = ''; CopyRoot = $null; ClonePath = $null; UsesLocalCopyRoot = $false }
        $initialization = [pscustomobject]@{ SharedRepo = $script:workingRepository; SharedRepoName = 'shared'; SharedRepositoryRef = 'v1.57.1' }
        try {
            $null = Set-AzDoSharedRepositoryState -RepositoryState $state -Initialization $initialization -AccessToken fake-token -UpstreamGitSource https://example.invalid/upstream
            Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'checkout' -and $args -contains 'refs/tags/v1.57.1' }
        }
        finally {
            if ($state.ClonePath -and (Test-Path -LiteralPath $state.ClonePath)) { Remove-Item -LiteralPath $state.ClonePath -Recurse -Force }
        }
    }

    It 'moves the template clone to the chosen release' {
        $clone = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:gitPath = (Get-Command git -CommandType Application | Select-Object -First 1).Source
        Mock git { & $script:gitPath @args; $global:LASTEXITCODE = $LASTEXITCODE }
        & git init -q -b main $clone
        foreach ($version in 'v1.57.1', 'v1.58.0') {
            Set-Content -LiteralPath (Join-Path $clone 'version.txt') -NoNewline $version
            & git -C $clone add .
            & git -C $clone -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm $version
            & git -C $clone tag $version
        }
        & git -C $clone checkout -q --detach refs/tags/v1.57.1

        Switch-AzDoSharedRepositoryCloneToTag -ClonePath $clone -TagRef 'refs/tags/v1.58.0'
        Get-Content -LiteralPath (Join-Path $clone 'version.txt') -Raw | Should -Be 'v1.58.0'
    }

    It 'seeds a shared repository with the release tag that applications can pin' {
        $script:gitPath = (Get-Command git -CommandType Application | Select-Object -First 1).Source
        Mock git { & $script:gitPath @args; $global:LASTEXITCODE = $LASTEXITCODE }
        Mock Invoke-WithErrorHandling { & $ScriptBlock }
        Mock Get-SharedRepositoryUpstreamGitAuthArguments { @() }
        $upstream = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $shared = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        & git init -q -b main $upstream
        & git -C $upstream -c user.name=Fixture -c user.email=fixture@example.invalid commit -q --allow-empty -m Release
        & git -C $upstream -c user.name=Fixture -c user.email=fixture@example.invalid tag -a v1.58.1 -m v1.58.1
        & git init -q --bare -b main $shared
        $repository = [pscustomobject]@{ remoteUrl = $shared }
        @(Get-AzDoSharedRepositoryRefName -Repository $repository -AccessToken fake-token).Count | Should -Be 0

        $null = Initialize-AzDoSharedRepositoryFromUpstream -RepositoryName shared -RepositoryRemoteUrl $shared -UpstreamGitSource $upstream -Reference v1.58.1 -AccessToken fake-token

        $refNames = [string[]]@(Get-AzDoSharedRepositoryRefName -Repository $repository -AccessToken fake-token)
        $refNames | Sort-Object | Should -Be @('refs/heads/main', 'refs/tags/v1.58.1')
        { Assert-AzDoSharedRepositoryTag -RefNames $refNames -Ref 'refs/tags/v1.58.1' -RepositoryName shared } | Should -Not -Throw
        { Assert-AzDoSharedRepositoryTag -RefNames $refNames -Ref 'refs/tags/v1.59.0' -RepositoryName shared } | Should -Throw "*'shared' has no tag 'v1.59.0'*"
        { Assert-AzDoSharedRepositoryTag -RefNames @() -Ref 'refs/tags/v1.59.0' -RepositoryName shared } | Should -Not -Throw
        Resolve-AzDoRecordedReleaseRef -RefNames $refNames -Ref 'v1.58.1' | Should -Be 'refs/tags/v1.58.1'
        Resolve-AzDoRecordedReleaseRef -RefNames ($refNames + 'refs/heads/v1.58.1') -Ref 'v1.58.1' | Should -Be 'v1.58.1'
        Resolve-AzDoRecordedReleaseRef -RefNames $refNames -Ref 'v1.57.1' | Should -Be 'v1.57.1'
        Resolve-AzDoRecordedReleaseRef -RefNames $refNames -Ref 'main' | Should -Be 'main'
    }

    It 'clones and checks out the selected GitHub source for Azure Repos templates' {
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'clone') {
                $destination = [string]$args[-1]
                New-Item -ItemType Directory -Path (Join-Path $destination 'copy-to-your-repo') -Force | Out-Null
            }
            elseif ($args -contains 'show-ref') {
                $global:LASTEXITCODE = 1
            }
        }
        $state = [ordered]@{
            Repository = $null
            Name = ''
            Ref = ''
            CopyRoot = $null
            ClonePath = $null
            UsesLocalCopyRoot = $false
        }
        $initialization = [pscustomobject]@{
            SharedRepo = $script:workingRepository
            SharedRepoName = 'shared'
            SharedRepositoryRef = 'main'
        }

        try {
            $result = Set-AzDoSharedRepositoryState `
                -RepositoryState $state `
                -Initialization $initialization `
                -AccessToken fake-token `
                -UpstreamGitSource https://example.invalid/upstream `
                -SharedSourceProvider GitHub `
                -SharedSourceRepository example/shared `
                -SharedSourceRef v1.2.3

            $result.Name | Should -Be shared
            $result.CopyRoot | Should -Be (Join-Path $result.ClonePath 'copy-to-your-repo')
            (Test-Path -LiteralPath $result.CopyRoot -PathType Container) | Should -BeTrue
            Should -Invoke git -Times 1 -Exactly -ParameterFilter {
                $args -contains 'clone' -and $args -contains 'https://github.com/example/shared.git'
            }
            Should -Invoke git -Times 1 -Exactly -ParameterFilter {
                $args -contains 'checkout' -and
                $args -contains '--detach' -and
                $args -contains 'v1.2.3'
            }
        }
        finally {
            if ($state.ClonePath -and (Test-Path -LiteralPath $state.ClonePath)) {
                Remove-Item -LiteralPath $state.ClonePath -Recurse -Force
            }
        }
    }

    It 'checks out a GitHub shared-source branch using its remote-tracking ref' {
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'clone') {
                $destination = [string]$args[-1]
                New-Item -ItemType Directory -Path (Join-Path $destination 'copy-to-your-repo') -Force | Out-Null
            }
        }
        $state = [ordered]@{
            Repository = $null
            Name = ''
            Ref = ''
            CopyRoot = $null
            ClonePath = $null
            UsesLocalCopyRoot = $false
        }
        $initialization = [pscustomobject]@{
            SharedRepo = $script:workingRepository
            SharedRepoName = 'shared'
            SharedRepositoryRef = 'main'
        }

        try {
            $result = Set-AzDoSharedRepositoryState `
                -RepositoryState $state `
                -Initialization $initialization `
                -AccessToken fake-token `
                -UpstreamGitSource https://example.invalid/upstream `
                -SharedSourceProvider GitHub `
                -SharedSourceRepository example/shared `
                -SharedSourceRef agents/ppbt-review-safety-controls

            $result.Name | Should -Be shared
            Should -Invoke git -Times 1 -Exactly -ParameterFilter {
                $args -contains 'show-ref' -and
                $args -contains 'refs/remotes/origin/agents/ppbt-review-safety-controls'
            }
            Should -Invoke git -Times 1 -Exactly -ParameterFilter {
                $args -contains 'checkout' -and
                $args -contains '--detach' -and
                $args -contains 'refs/remotes/origin/agents/ppbt-review-safety-controls'
            }
        }
        finally {
            if ($state.ClonePath -and (Test-Path -LiteralPath $state.ClonePath)) {
                Remove-Item -LiteralPath $state.ClonePath -Recurse -Force
            }
        }
    }

    It 'uses upstream templates while a newly selected shared repository is empty' {
        $script:sharedCloneCount = 0
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'clone') {
                $script:sharedCloneCount++
                New-Item -ItemType Directory -Path $args[-1] -Force | Out-Null
                if ($script:sharedCloneCount -eq 2) {
                    New-Item -ItemType Directory -Path (Join-Path $args[-1] 'copy-to-your-repo') -Force | Out-Null
                }
            }
            elseif ($args -contains 'rev-parse') {
                $global:LASTEXITCODE = 128
            }
        }
        $state = [ordered]@{
            Repository = $null
            Name = ''
            Ref = ''
            CopyRoot = $null
            ClonePath = $null
            UsesLocalCopyRoot = $false
        }
        $initialization = [pscustomobject]@{
            SharedRepo = $script:workingRepository
            SharedRepoName = 'new-shared'
            SharedRepositoryRef = 'main'
            SharedRepositorySelectionError = ''
        }
        Add-Member -InputObject $initialization.SharedRepo -NotePropertyName 'CreatedDuringSetup' -NotePropertyValue $true -Force

        try {
            $result = Set-AzDoSharedRepositoryState `
                -RepositoryState $state `
                -Initialization $initialization `
                -AccessToken fake-token `
                -UpstreamGitSource https://example.invalid/upstream

            $result.ClonePath | Should -Match 'ALM4Dataverse-UpstreamTemplates-'
            $result.CreatedDuringSetup | Should -BeTrue
            (Test-Path -LiteralPath $result.CopyRoot -PathType Container) | Should -BeTrue
            $script:sharedCloneCount | Should -Be 2
        }
        finally {
            if ($state.ClonePath -and (Test-Path -LiteralPath $state.ClonePath)) {
                Remove-Item -LiteralPath $state.ClonePath -Recurse -Force
            }
        }
    }

    It 'preserves new-repository state only while the same Azure DevOps repository remains selected' {
        $copyRoot = Join-Path $TestDrive 'copy-to-your-repo'
        New-Item -ItemType Directory -Path $copyRoot -Force | Out-Null
        $state = [ordered]@{
            Repository = [pscustomobject]@{ Id = 'shared-id'; Name = 'shared' }
            Name = 'shared'
            Id = 'shared-id'
            Ref = 'main'
            CopyRoot = $copyRoot
            ClonePath = $null
            UsesLocalCopyRoot = $true
            CreatedDuringSetup = $true
        }
        $initialization = [pscustomobject]@{
            SharedRepo = [pscustomobject]@{ Id = 'shared-id'; Name = 'shared'; remoteUrl = 'https://example.invalid/shared' }
            SharedRepoName = 'shared'
            SharedRepositoryRef = 'main'
            SharedRepositorySelectionError = ''
        }

        $result = Set-AzDoSharedRepositoryState `
            -RepositoryState $state `
            -Initialization $initialization `
            -AccessToken fake-token `
            -UpstreamGitSource https://example.invalid/upstream
        $result.CreatedDuringSetup | Should -BeTrue

        $initialization.SharedRepo = [pscustomobject]@{ Id = 'replacement-id'; Name = 'replacement'; remoteUrl = 'https://example.invalid/replacement' }
        $initialization.SharedRepoName = 'replacement'
        $result = Set-AzDoSharedRepositoryState `
            -RepositoryState $state `
            -Initialization $initialization `
            -AccessToken fake-token `
            -UpstreamGitSource https://example.invalid/upstream
        $result.CreatedDuringSetup | Should -BeFalse
    }

    It 'resets shared repository update strategy and backup choices when selecting a different repository' {
        $copyRoot = Join-Path $TestDrive 'copy-to-your-repo'
        New-Item -ItemType Directory -Path $copyRoot -Force | Out-Null
        $state = [ordered]@{
            Repository = [pscustomobject]@{ Id = 'shared-id'; Name = 'shared'; remoteUrl = 'https://example.invalid/shared' }
            Name = 'shared'
            Id = 'shared-id'
            Ref = 'main'
            Reference = 'stable'
            CopyRoot = $copyRoot
            ClonePath = $null
            UsesLocalCopyRoot = $true
            UpdateKind = 'Diverged'
            PendingUpdate = $true
            UpdateStatus = "Diverged from 'stable'; define an update strategy."
            UpdateStrategy = 'Reset'
            CreateBackupBeforeUpdate = $true
            BackupChoiceConfirmed = $true
            BackupBranchCreatedDuringSetup = $true
            BackupBranchName = 'alm4dataverse-setup-backup/main/test'
            BackupSourceBranch = 'main'
        }
        $initialization = [pscustomobject]@{
            SharedRepo = [pscustomobject]@{ Id = 'shared-id'; Name = 'shared'; remoteUrl = 'https://example.invalid/shared' }
            SharedRepoName = 'shared'
            SharedRepositoryRef = 'main'
            SharedRepositorySelectionError = ''
        }

        $result = Set-AzDoSharedRepositoryState `
            -RepositoryState $state `
            -Initialization $initialization `
            -AccessToken fake-token `
            -UpstreamGitSource https://example.invalid/upstream
        $result.UpdateStrategy | Should -Be 'Reset'
        $result.CreateBackupBeforeUpdate | Should -BeTrue
        $result.BackupChoiceConfirmed | Should -BeTrue

        $initialization.SharedRepo = [pscustomobject]@{ Id = 'replacement-id'; Name = 'replacement'; remoteUrl = 'https://example.invalid/replacement' }
        $initialization.SharedRepoName = 'replacement'
        $result = Set-AzDoSharedRepositoryState `
            -RepositoryState $state `
            -Initialization $initialization `
            -AccessToken fake-token `
            -UpstreamGitSource https://example.invalid/upstream
        $result.UpdateKind | Should -Be 'Unknown'
        $result.PendingUpdate | Should -BeFalse
        $result.UpdateStrategy | Should -Be ''
        $result.CreateBackupBeforeUpdate | Should -BeFalse
        $result.BackupChoiceConfirmed | Should -BeFalse
        $result.BackupBranchCreatedDuringSetup | Should -BeFalse
        $result.BackupBranchName | Should -Be ''
        $result.BackupSourceBranch | Should -Be ''
    }

    It 'uses upstream templates while shared repository selection is deferred' -ForEach @(
        @{ SharedRepositoryName = 'missing'; SelectionError = "Configured shared repository 'missing' was not found or accessible in project 'project'." }
        @{ SharedRepositoryName = ''; SelectionError = 'No shared repository is configured in alm-config.psd1.' }
    ) {
        $previousTempDirectory = $env:TMPDIR
        $env:TMPDIR = $TestDrive
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'clone') {
                New-Item -ItemType Directory -Path (Join-Path ([string]$args[-1]) 'copy-to-your-repo') -Force | Out-Null
            }
        }
        $state = [ordered]@{
            Repository = $null
            Name = $SharedRepositoryName
            Ref = 'stable'
            CopyRoot = $null
            ClonePath = $null
            UsesLocalCopyRoot = $false
            ValidationError = $SelectionError
        }
        $initialization = [pscustomobject]@{
            SharedRepo = $null
            SharedRepoName = $SharedRepositoryName
            SharedRepositoryRef = 'stable'
            SharedRepositorySelectionError = $SelectionError
        }

        try {
            $result = Set-AzDoSharedRepositoryState `
                -RepositoryState $state `
                -Initialization $initialization `
                -AccessToken fake-token `
                -UpstreamGitSource https://example.invalid/upstream

            $result.Repository | Should -BeNullOrEmpty
            $result.Name | Should -Be $SharedRepositoryName
            $result.Ref | Should -Be stable
            $result.ValidationError | Should -Be $SelectionError
            $result.ClonePath | Should -Match 'ALM4Dataverse-UpstreamTemplates-'
            (Test-Path -LiteralPath $result.CopyRoot -PathType Container) | Should -BeTrue
            Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'clone' }
        }
        finally {
            $env:TMPDIR = $previousTempDirectory
            if ($state.ClonePath -and (Test-Path -LiteralPath $state.ClonePath)) {
                Remove-Item -LiteralPath $state.ClonePath -Recurse -Force
            }
        }
    }

    It 'creates a shared repository after rejecting an empty name' {
        $script:repoMenuIndex = 1
        $script:repositoryNames = [System.Collections.Generic.Queue[string]]::new()
        @(' ', 'newrepo') | ForEach-Object { $script:repositoryNames.Enqueue($_) }
        Mock Read-TextWithDefault { $script:repositoryNames.Dequeue() }
        $result = Select-AzDoSharedRepository -ProjectName project -PreferredRepositoryName shared -ExcludeRepositoryName main
        $result.Name | Should -Be newrepo
        Should -Invoke Add-VSTeamGitRepository -Times 1 -Exactly -ParameterFilter { $ProjectName -eq 'project' -and $Name -eq 'newrepo' }
    }

    It 'asks before creating a shared repository and retries the name when declined' {
        $script:repoMenuIndex = 1
        $script:repositoryNames = [System.Collections.Generic.Queue[string]]::new()
        @('newrepo', 'otherrepo') | ForEach-Object { $script:repositoryNames.Enqueue($_) }
        Mock Read-TextWithDefault { $script:repositoryNames.Dequeue() }
        $script:createConfirmations = [System.Collections.Generic.Queue[bool]]::new()
        $script:createConfirmationDefaults = @()
        @($false, $true) | ForEach-Object { $script:createConfirmations.Enqueue($_) }
        Mock Read-YesNo {
            $script:createConfirmationDefaults += [bool]$DefaultNo
            $script:createConfirmations.Dequeue()
        }

        $result = Select-AzDoSharedRepository -ProjectName project -PreferredRepositoryName shared -ExcludeRepositoryName main

        $result.Name | Should -Be otherrepo
        Should -Invoke Read-YesNo -Times 2 -Exactly
        $script:createConfirmationDefaults | Should -Be @($true, $true)
        Should -Invoke Add-VSTeamGitRepository -Times 1 -Exactly -ParameterFilter { $ProjectName -eq 'project' -and $Name -eq 'otherrepo' }
    }

    It 'creates and selects the main repository or respects a cancelled choice' {
        $result = Select-AzDoMainRepository -ProjectName project -SharedRepositoryName shared
        $result.Id | Should -Be new-id
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Title -eq 'Select the main repository' -and
            @($ActionItems) -contains 'Create a new repository'
        }
        $script:repoMenuIndex = 1
        $result = Select-AzDoMainRepository -ProjectName project -SharedRepositoryName shared
        $result.Id | Should -Be main-id
        Mock Select-FromMenu { $null }
        { Select-AzDoMainRepository -ProjectName project } | Should -Throw '*No main repository selected*'
        { Select-AzDoSharedRepository -ProjectName project } | Should -Throw '*No shared repository selected*'
    }

    It 'creates the main repository directly when new-repository setup was selected' {
        $result = Select-AzDoMainRepository -ProjectName project -NewRepository

        $result.Name | Should -Be newrepo
        $result.IsNewRepository | Should -BeTrue
        Should -Invoke Get-VSTeamGitRepository -Times 0 -Exactly
        Should -Invoke Select-FromMenu -Times 0 -Exactly
        Should -Invoke Add-VSTeamGitRepository -Times 1 -Exactly -ParameterFilter {
            $ProjectName -eq 'project' -and $Name -eq 'newrepo'
        }
    }

    It 'limits existing-repository and config application to existing application repositories' {
        $result = Select-AzDoMainRepository -ProjectName project -ExistingOnly
        $result.Id | Should -Be main-id
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter { @($Items).Count -eq 2 -and $Items -notcontains 'Create a new repository' }
        Should -Invoke Add-VSTeamGitRepository -Times 0 -Exactly

        Mock Get-VSTeamGitRepository {}
        { Select-AzDoMainRepository -ProjectName project -ExistingOnly } |
            Should -Throw '*Existing-repository setup requires an existing application repository*'
        { Select-AzDoMainRepository -ProjectName project -ExistingOnly -ApplyConfig } |
            Should -Throw '*ApplyConfig requires an existing application repository*'
    }

    It 'treats an existing repository with no commits as new' {
        Mock Get-VSTeamGitRepository {
            [pscustomobject]@{ Id = 'empty-id'; Name = 'empty'; remoteUrl = 'https://example.invalid/empty'; defaultBranch = ''; size = 0 }
        }
        $script:repoMenuIndex = 0

        $result = Select-AzDoMainRepository -ProjectName project -ExistingOnly

        $result.Id | Should -Be empty-id
        $result.IsNewRepository | Should -BeTrue
    }

    It 'treats a populated existing repository as existing' {
        Mock Get-VSTeamGitRepository {
            [pscustomobject]@{ Id = 'existing-id'; Name = 'existing'; remoteUrl = 'https://example.invalid/existing'; defaultBranch = 'refs/heads/main'; size = 42 }
        }
        $script:repoMenuIndex = 0

        $result = Select-AzDoMainRepository -ProjectName project -ExistingOnly

        $result.IsNewRepository | Should -BeFalse
    }

    It 'prepares existing, fallback and empty working branches' -ForEach @(
        @{ HasCommits = $true; Fallback = $false }
        @{ HasCommits = $true; Fallback = $true }
        @{ HasCommits = $false; Fallback = $false }
    ) {
        $script:workingHasCommits = $HasCommits
        $script:workingCheckoutFallback = $Fallback
        $originalLocation = (Get-Location).Path
        $result = New-AzDoRepoWorkingTree -TargetRepo $script:workingRepository -AccessToken fake-token -WorkBranch setup/main
        $result.BaseBranch | Should -Be main
        Test-Path $result.Path | Should -BeTrue
        (Get-Location).Path | Should -Be $originalLocation
        Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains '-B' -and $args -contains 'setup/main' }
    }

    It 'removes failed working trees and restores location and preference' -ForEach @(
        @{ Command = 'clone' }
        @{ Command = 'checkout' }
    ) {
        $script:workingFailure = $Command
        $originalLocation = (Get-Location).Path
        $originalPreference = $ErrorActionPreference
        { New-AzDoRepoWorkingTree -TargetRepo $script:workingRepository -AccessToken fake-token } | Should -Throw
        (Get-Location).Path | Should -Be $originalLocation
        $ErrorActionPreference | Should -Be $originalPreference
        @(Get-ChildItem $env:TEMP -Directory -Filter 'ALM4Dataverse-MainRepo-*').Count | Should -Be 0
    }

    It 'reads extension mode, shared repository and branch mappings only from alm-config.psd1' {
        $root = Join-Path $TestDrive 'existing'
        New-Item (Join-Path $root pipelines) -ItemType Directory -Force | Out-Null
        (Get-AzDoExtensionModeFromWorkingTree -RepoRoot $root -Branch main).IsConfigured | Should -BeFalse
        Set-Content (Join-Path $root 'pipelines/EXPORT.yml') 'useAlm4DataverseExtension: true'
        Set-Content (Join-Path $root 'pipelines/IMPORT.yml') 'useAlm4DataverseExtension: false'
        Set-Content (Join-Path $root 'pipelines/BUILD.yml') "repository: ALM4Dataverse`ntype: git`nname: shared"
        Set-Content (Join-Path $root 'pipelines/DEPLOY-main.yml') "environmentName: 'TEST'`nenvironmentName: 'TEST'`nenvironmentName: 'PROD'"
        $unconfiguredExtensionMode = Get-AzDoExtensionModeFromWorkingTree -RepoRoot $root -Branch main
        $unconfiguredExtensionMode.IsConfigured | Should -BeFalse
        $unconfiguredExtensionMode.HasConflict | Should -BeFalse
        Get-AzDoSharedRepositoryNameFromWorkingTree -RepoRoot $root -Branch main | Should -BeNullOrEmpty
        Get-AzDoDeploymentEnvironmentNamesFromWorkingTree -RepoRoot $root -Branch main | Should -BeNullOrEmpty

        $configPath = Join-Path $root 'alm-config.psd1'
        Set-Content $configPath "@{ provider = 'azDO'; repository = 'shared'; ref = 'stable'; azDOUseAlm4DataverseExtension = `$false; branches = @{} }"
        $configuredExtensionMode = Get-AzDoExtensionModeFromWorkingTree -RepoRoot $root -Branch main
        $configuredExtensionMode.IsConfigured | Should -BeTrue
        $configuredExtensionMode.HasConflict | Should -BeFalse
        $configuredExtensionMode.UseAlm4DataverseExtension | Should -BeFalse
        $configuredExtensionMode.SourceFiles | Should -Be @($configPath)
        Get-AzDoSharedRepositoryNameFromWorkingTree -RepoRoot $root -Branch main | Should -Be 'shared'
        Get-AzDoDeploymentEnvironmentNamesFromWorkingTree -RepoRoot $root -Branch main | Should -BeNullOrEmpty

        Set-Content $configPath "@{ provider = 'azDO'; repository = 'shared'; ref = 'stable'; azDOUseAlm4DataverseExtension = `$false; branches = @{ main = @{ deploymentEnvironments = @('Configured') } } }"
        Get-AzDoDeploymentEnvironmentNamesFromWorkingTree -RepoRoot $root -Branch main | Should -Be @('Configured')
    }
}

Describe 'GitHub clone base branch initialization' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        $definition = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-GitHubCloneBaseBranchCheckout'
        }, $false)
        Set-Item -Path 'Function:Invoke-GitHubCloneBaseBranchCheckout' -Value $definition.Body.GetScriptBlock()
    }

    BeforeEach {
        $script:cloneHasCommit = $false
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'checkout') {
                $global:LASTEXITCODE = 1
                'The requested branch does not exist.'
            }
            elseif ($args -contains 'rev-parse' -and -not $script:cloneHasCommit) {
                $global:LASTEXITCODE = 128
                'fatal: Needed a single revision'
            }
        }
    }

    It 'points an empty clone at an unborn default branch' {
        $originalPreference = $ErrorActionPreference

        Invoke-GitHubCloneBaseBranchCheckout -RepoRoot $TestDrive -DefaultBranch main

        $ErrorActionPreference | Should -Be $originalPreference
        Should -Invoke git -Times 1 -Exactly -ParameterFilter {
            $args -contains 'symbolic-ref' -and $args -contains 'HEAD' -and $args -contains 'refs/heads/main'
        }
    }

    It 'still fails when an initialized clone is missing its base branch' {
        $script:cloneHasCommit = $true

        { Invoke-GitHubCloneBaseBranchCheckout -RepoRoot $TestDrive -DefaultBranch main } | Should -Throw "*Failed to check out repository base branch 'main'*"
        Should -Invoke git -Times 0 -Exactly -ParameterFilter { $args -contains 'symbolic-ref' }
    }
}

Describe 'Repository backup branch WhatIf' {
    It 'does not fetch or publish a backup branch when previewing with WhatIf' {
        Mock git { $global:LASTEXITCODE = 0 }

        $result = New-SetupRepositoryBackupBranch `
            -RepositoryRoot $TestDrive `
            -TargetBranch 'main' `
            -WhatIf

        $result | Should -BeNullOrEmpty
        Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'check-ref-format' }
        Should -Invoke git -Times 0 -Exactly -ParameterFilter { $args -contains 'fetch' -or $args -contains 'push' }
    }
}

Describe 'Shared repository lifecycle in <Provider>' -ForEach @(
    @{ Provider = 'GitHub'; Source = 'setup-github.ps1' }
    @{ Provider = 'Azure DevOps'; Source = 'setup-azdo.ps1' }
) {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint $Source
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        $script:savedRepositoryTemp = $env:TEMP
        $script:savedRepositoryExitCode = Get-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
        $global:LASTEXITCODE = 0
        $env:TEMP = $TestDrive
        $script:ALM4DataverseRef = 'stable'
        $script:upstreamRepo = $repoRoot
        $script:orgName = 'org'
        $script:adoAccessToken = [pscustomobject]@{ Token = 'fake-token' }
        $script:sync = [pscustomobject]@{ LocalHash = 'one'; UpstreamHash = 'one'; UpstreamRef = 'upstream/main'; CanFastForward = $false; IsAhead = $false; MatchesCanonicalUpstreamDefault = $false }
        $script:repositorySelection = 0
        $script:ghUser = 'owner'
        $script:divergenceSelection = 2
        $script:upstreamSourceIsShallow = $false
        $script:upstreamSourceOrigin = 'https://example.invalid/upstream'
        $script:upstreamSourceCommit = 'abcdef'
        $script:fetchedUpstreamCommit = 'abcdef'
        Mock Write-Section {}
        Mock Write-SetupGuidance {}
        Mock Read-YesNo {
            if ($Prompt -like 'Create a backup branch before rewriting*') { return $false }
            $true
        }
        Mock Read-TextWithDefault { if ($Prompt -like '*owner*') { $DefaultValue } else { 'shared' } }
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Invoke-WithErrorHandling { & $ScriptBlock }
        Mock Select-FromMenu {
            if ($Title -like '*diverged*') { $script:divergenceSelection }
            else { $script:repositorySelection }
        }
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains '--is-shallow-repository') {
                if ($script:upstreamSourceIsShallow) { 'true' } else { 'false' }
            }
            elseif ($args -contains '--verify') {
                if ($args -contains '-C') { $script:upstreamSourceCommit } else { $script:fetchedUpstreamCommit }
            }
            elseif ($args -contains 'get-url') { $script:upstreamSourceOrigin }
            elseif ($args -contains '--show-current') { 'main' }
            elseif ($args -contains 'ls-remote') { 'abcdef refs/heads/stable' }
        }
        Mock gh { $global:LASTEXITCODE = 0 }
        if ($Provider -eq 'GitHub') {
            Mock Get-GitHubAccessibleForksOfRepository { [pscustomobject]@{ full_name = 'owner/shared' } }
            Mock Get-GitHubAccessibleRepository { [pscustomobject]@{ full_name = 'owner/shared' }; [pscustomobject]@{ full_name = 'owner/other' } }
            Mock Get-GitHubRepo { [pscustomobject]@{ name = $Repo; nameWithOwner = "$Owner/$Repo"; defaultBranchRef = [pscustomobject]@{ name = 'main' } } }
            Mock Get-GitHubForkSyncState { $script:sync }
            Mock Get-GitHubSharedWorkflowAccessPolicyState {
                [pscustomobject]@{
                    IsPrivate = $true
                    DesiredAccessLevel = 'organization'
                    CurrentAccessLevel = 'organization'
                    ChangeRequired = $false
                }
            }
        }
        else {
            Mock Get-VSTeamProject { [pscustomobject]@{ Name = 'project'; Id = 'project-id' } }
            Mock Set-VSTeamDefaultProject {}
            Mock Select-AzDoMainRepository { [pscustomobject]@{ Name = 'mainrepo'; Id = 'main-id'; defaultBranch = 'refs/heads/main' } }
            Mock New-AzDoRepoWorkingTree { [pscustomobject]@{ Path = $TestDrive; Branch = 'main' } }
            Mock Get-AzDoExtensionModeFromWorkingTree { [pscustomobject]@{ IsConfigured = $true; HasConflict = $false; UseAlm4DataverseExtension = $true; SourceFiles = @('BUILD.yml') } }
            Mock Get-VSTeamExtension { [pscustomobject]@{ publisherId = 'microsoft-IsvExpTools'; extensionId = 'PowerPlatform-BuildTools'; version = '1' }; [pscustomobject]@{ publisherId = 'ALM4Dataverse'; extensionId = 'alm4dataverse-azdo-extensions'; version = '1' } }
            Mock Get-AzDoSharedRepositoryNameFromWorkingTree { 'shared' }
            Mock Select-AzDoSharedRepository { [pscustomobject]@{ Name = 'shared'; Id = 'shared-id'; remoteUrl = 'https://example.invalid/shared' } }
            Mock Test-AzDoGitRepositoryCommit { $true }
            Mock Get-AzDoSharedRepositorySyncState { $script:sync }
        }
    }

    AfterEach {
        $env:TEMP = $script:savedRepositoryTemp
        if ($script:savedRepositoryExitCode) { $global:LASTEXITCODE = $script:savedRepositoryExitCode.Value }
        else { Remove-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue }
    }

    It 'reuses a repository that already matches upstream' {
        if ($Provider -eq 'GitHub') {
            $result = Initialize-GitHubSharedWorkflowFork -UpstreamFullName upstream/shared -DefaultOwner owner -UpstreamGitSource $repoRoot -Reference stable -PreferredRepositoryFullName owner/shared
            $result.nameWithOwner | Should -Be owner/shared
        }
        else {
            $result = Initialize-AzDoProjectAndRepository
            $result.SelectedProject.Name | Should -Be project
            $result.SharedRepoName | Should -Be shared
        }
        Should -Invoke git -Times 0 -Exactly
        Should -Invoke gh -Times 0 -Exactly
        @(Get-ChildItem $TestDrive -Directory -Filter 'ALM4Dataverse-*').Count | Should -Be 0
    }

    It 'selects an existing Azure DevOps repository for the dashboard without provisioning extensions' -Skip:($Provider -ne 'Azure DevOps') {
        $result = Initialize-AzDoProjectAndRepository `
            -DashboardOnly `
            -ExistingSetupMode `
            -ProjectName project `
            -RepositoryName mainrepo

        $result.SelectedProject.Name | Should -Be project
        $result.MainRepo.Name | Should -Be mainrepo
        $result.SharedRepo | Should -BeNullOrEmpty
        Should -Invoke Get-AzDoExtensionModeFromWorkingTree -Times 0 -Exactly
        Should -Invoke Get-VSTeamExtension -Times 0 -Exactly
        Should -Invoke Select-AzDoSharedRepository -Times 0 -Exactly
    }

    It 'uses the preferred GitHub repository without prompting or checking its version' -Skip:($Provider -ne 'GitHub') {
        $result = Initialize-GitHubSharedWorkflowFork `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -PreferredRepositoryFullName owner/shared `
            -SelectOnly `
            -UsePreferredRepository

        $result.nameWithOwner | Should -Be owner/shared
        Should -Invoke Get-GitHubRepo -Times 1 -Exactly
        Should -Invoke Get-GitHubAccessibleRepository -Times 0 -Exactly
        Should -Invoke Get-GitHubForkSyncState -Times 0 -Exactly
        Should -Invoke Select-FromMenu -Times 0 -Exactly
    }

    It 'offers the upstream repository first when no shared repository is configured' -Skip:($Provider -ne 'GitHub') {
        $script:repositorySelection = 0

        $result = Initialize-GitHubSharedWorkflowFork `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -SelectOnly

        $result.nameWithOwner | Should -Be 'upstream/shared'
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Items[0] -eq 'Use the shared ALM4Dataverse repository directly: upstream/shared' -and
            @($PromptGuidanceLines) -contains 'Enterprise teams should use a fork they control for change control and release management.' -and
            @($ActionItems) -contains 'Create a new repository'
        }
        Should -Invoke Get-GitHubRepo -Times 1 -Exactly -ParameterFilter {
            $Owner -eq 'upstream' -and $Repo -eq 'shared'
        }
        Should -Invoke Get-GitHubForkSyncState -Times 0 -Exactly
        Should -Invoke git -Times 0 -Exactly
        Should -Invoke gh -Times 0 -Exactly
    }

    It 'omits repository creation from GitHub selection when existing repositories are required' -Skip:($Provider -ne 'GitHub') {
        Mock Get-GitHubAccessibleForksOfRepository { @() }
        Mock Get-GitHubAccessibleRepository { @([pscustomobject]@{ full_name = 'owner/current' }) }
        $script:repositorySelection = 0

        $result = Initialize-GitHubSharedWorkflowFork `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -SelectOnly `
            -ExistingOnly

        $result.nameWithOwner | Should -Be 'upstream/shared'
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            @($Items) -notcontains 'Create a new repository' -and
            @($ActionItems).Count -eq 0 -and
            @($Items) -contains 'Use existing repository: owner/current'
        }
        Should -Invoke gh -Times 0 -Exactly
    }

    It 'keeps the configured GitHub repository first while offering the upstream directly' -Skip:($Provider -ne 'GitHub') {
        $script:repositorySelection = 0

        $result = Initialize-GitHubSharedWorkflowFork `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -PreferredRepositoryFullName owner/shared `
            -SelectOnly

        $result.nameWithOwner | Should -Be 'owner/shared'
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Items[0] -eq 'Use current shared workflow repository: owner/shared' -and
            $Items[1] -eq 'Use the shared ALM4Dataverse repository directly: upstream/shared'
        }
    }

    It 'reports a missing configured GitHub shared repository without prompting' -Skip:($Provider -ne 'GitHub') {
        Mock Initialize-GitHubSharedWorkflowFork { throw 'Unexpected shared repository lookup.' }

        $result = Get-GitHubSharedWorkflowRepositoryValidationState `
            -Repository '' `
            -Reference '' `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -ALM4DataverseRef stable

        $result.Repository | Should -Be ''
        $result.Reference | Should -Be ''
        $result.ValidationError | Should -Be 'No shared workflow repository is configured in alm-config.psd1.'
        Should -Invoke Initialize-GitHubSharedWorkflowFork -Times 0 -Exactly
    }

    It 'keeps an inaccessible GitHub shared repository incomplete with its lookup reason' -Skip:($Provider -ne 'GitHub') {
        Mock Initialize-GitHubSharedWorkflowFork { throw 'repository not found' }

        $result = Get-GitHubSharedWorkflowRepositoryValidationState `
            -Repository owner/missing `
            -Reference stable `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -ALM4DataverseRef stable

        $result.Repository | Should -Be owner/missing
        $result.Reference | Should -Be stable
        $result.ValidationError | Should -Be "Could not access configured shared workflow repository 'owner/missing': repository not found"
        Should -Invoke Initialize-GitHubSharedWorkflowFork -Times 1 -Exactly -ParameterFilter {
            $UsePreferredRepository -and $SelectOnly -and $PreferredRepositoryFullName -eq 'owner/missing'
        }
    }

    It 'uses the configured ref or accessible repository default when validating GitHub state' -ForEach @(
        @{ ConfiguredReference = 'saved'; ExpectedReference = 'saved' }
        @{ ConfiguredReference = ''; ExpectedReference = 'stable' }
    ) -Skip:($Provider -ne 'GitHub') {
        $script:validationSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = 'owner/shared'
            defaultBranchRef = [pscustomobject]@{ name = 'stable' }
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:validationSharedWorkflowRepo }

        $result = Get-GitHubSharedWorkflowRepositoryValidationState `
            -Repository owner/shared `
            -Reference $ConfiguredReference `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -ALM4DataverseRef stable

        $result.Repository | Should -Be owner/shared
        $result.Reference | Should -Be $ExpectedReference
        $result.ValidationError | Should -Be ''
        Should -Invoke Initialize-GitHubSharedWorkflowFork -Times 1 -Exactly -ParameterFilter {
            $UsePreferredRepository -and $SelectOnly -and $PreferredRepositoryFullName -eq 'owner/shared'
        }
    }

    It 'uses the current setup ref when validating an upstream repository with ref <ConfiguredReference>' -ForEach @(
        @{ ConfiguredReference = ''; ExpectedReference = 'stable' }
        @{ ConfiguredReference = 'older'; ExpectedReference = 'stable' }
    ) -Skip:($Provider -ne 'GitHub') {
        $script:validationSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = 'upstream/shared'
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:validationSharedWorkflowRepo }

        $result = Get-GitHubSharedWorkflowRepositoryValidationState `
            -Repository upstream/shared `
            -Reference $ConfiguredReference `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -ALM4DataverseRef stable

        $result.Repository | Should -Be upstream/shared
        $result.Reference | Should -Be $ExpectedReference
        $result.ValidationError | Should -Be ''
    }

    It 'allows selecting a GitHub shared repository when none is configured' -Skip:($Provider -ne 'GitHub') {
        $script:selectedSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = 'owner/shared'
            defaultBranchRef = [pscustomobject]@{ name = 'stable' }
        }
        $script:sharedWorkflowRepositoryStateForTest = [ordered]@{
            Repository = ''
            Reference = ''
            ValidationError = 'No shared workflow repository is configured.'
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:selectedSharedWorkflowRepo }

        $result = Select-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryStateForTest `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable

        $result.Repository | Should -Be owner/shared
        $result.Reference | Should -Be stable
        $result.ValidationError | Should -Be ''
        Should -Invoke Initialize-GitHubSharedWorkflowFork -Times 1 -Exactly -ParameterFilter {
            [string]::IsNullOrWhiteSpace($PreferredRepositoryFullName) -and $SelectOnly
        }
    }

    It 'uses the setup ref when selecting the upstream repository directly' -ForEach @(
        @{ PreviousRepository = ''; PreviousReference = '' }
        @{ PreviousRepository = 'upstream/shared'; PreviousReference = 'older' }
    ) -Skip:($Provider -ne 'GitHub') {
        $script:selectedSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = 'upstream/shared'
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        $script:sharedWorkflowRepositoryStateForTest = [ordered]@{
            Repository = $PreviousRepository
            Reference = $PreviousReference
            ValidationError = ''
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:selectedSharedWorkflowRepo }

        $result = Select-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryStateForTest `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable

        $result.Repository | Should -Be 'upstream/shared'
        $result.Reference | Should -Be 'stable'
    }

    It 'selects a GitHub shared repository without checking its version and preserves or defaults its ref' -ForEach @(
        @{ SelectedRepository = 'owner/updated'; DefaultBranch = 'stable'; ExpectedReference = 'stable' }
        @{ SelectedRepository = 'owner/current'; DefaultBranch = 'new-default'; ExpectedReference = 'saved' }
    ) -Skip:($Provider -ne 'GitHub') {
        $script:selectedSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = $SelectedRepository
            defaultBranchRef = [pscustomobject]@{ name = $DefaultBranch }
        }
        $script:sharedWorkflowRepositoryStateForTest = [ordered]@{
            Repository = 'owner/current'
            Reference = 'saved'
            ValidationError = 'Configured repository was unavailable.'
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:selectedSharedWorkflowRepo }
        Mock Initialize-GitHubSharedWorkflowAccessPolicy { [pscustomobject]@{ Verified = $true; Changed = $false; AccessLevel = 'selected actions'; ChangeRequired = $false } }

        $result = Select-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryStateForTest `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable

        $result.Repository | Should -Be $SelectedRepository
        $result.Reference | Should -Be $ExpectedReference
        $result.ValidationError | Should -Be ''
        $result.NewlyCreated | Should -BeFalse
        Should -Invoke Initialize-GitHubSharedWorkflowFork -Times 1 -Exactly -ParameterFilter {
            $PreferredRepositoryFullName -eq 'owner/current' -and $Reference -eq 'stable' -and $SelectOnly
        }
        Should -Invoke Initialize-GitHubSharedWorkflowAccessPolicy -Times 0 -Exactly
    }

    It 'records a newly created shared repository so the update strategy step can complete' -Skip:($Provider -ne 'GitHub') {
        $script:selectedSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner    = 'owner/new-shared'
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
            NewlyCreated     = $true
        }
        $script:sharedWorkflowRepositoryStateForTest = [ordered]@{
            Repository      = ''
            Reference       = ''
            ValidationError = ''
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:selectedSharedWorkflowRepo }

        $result = Select-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryStateForTest `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable

        $result.Repository | Should -Be 'owner/new-shared'
        $result.NewlyCreated | Should -BeTrue
    }

    It 'retains new-repository state when reselecting the same GitHub repository' -Skip:($Provider -ne 'GitHub') {
        $script:selectedSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = 'owner/new-shared'
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        $script:sharedWorkflowRepositoryStateForTest = [ordered]@{
            Repository = 'owner/new-shared'
            Reference = 'main'
            NewlyCreated = $true
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:selectedSharedWorkflowRepo }

        $result = Select-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryStateForTest `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable
        $result.NewlyCreated | Should -BeTrue

        $script:selectedSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = 'owner/existing'
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        $result = Select-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryStateForTest `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable
        $result.NewlyCreated | Should -BeFalse
    }

    It 'checks and updates the selected GitHub repository without prompting again' -Skip:($Provider -ne 'GitHub') {
        $script:selectedSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = 'owner/current'
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        $script:sharedWorkflowRepositoryStateForTest = [ordered]@{
            Repository = 'owner/current'
            Reference = 'saved'
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:selectedSharedWorkflowRepo }
        Mock Initialize-GitHubSharedWorkflowAccessPolicy { [pscustomobject]@{ Verified = $true; Changed = $false; AccessLevel = 'selected actions'; ChangeRequired = $false } }

        $result = Update-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryStateForTest `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -UpdateStrategy FastForward

        $result.Repository | Should -Be owner/current
        $result.Reference | Should -Be saved
        Should -Invoke Initialize-GitHubSharedWorkflowFork -Times 1 -Exactly -ParameterFilter {
            $PreferredRepositoryFullName -eq 'owner/current' -and $UsePreferredRepository -and $SelectOnly -and $Reference -eq 'stable'
        }
        Should -Invoke Initialize-GitHubSharedWorkflowAccessPolicy -Times 1 -Exactly -ParameterFilter {
            $Owner -eq 'owner' -and $Repo -eq 'current'
        }
    }

    It 'checks a new GitHub repository access policy without comparing or changing its history' -Skip:($Provider -ne 'GitHub') {
        $state = [ordered]@{
            Repository = 'owner/new-shared'
            Reference = 'main'
            UpdateKind = 'UpToDate'
            UpdateStatus = "Created and aligned to 'stable'."
            PendingUpdate = $false
            UpdateStrategy = 'None'
        }
        Mock Get-GitHubSharedWorkflowAccessPolicyState {
            [pscustomobject]@{
                ChangeRequired = $true
                DesiredAccessLevel = 'organization'
            }
        }
        Mock Initialize-GitHubSharedWorkflowFork { throw 'History comparison must not run.' }

        $result = Update-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $state `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -AccessPolicyCheckOnly

        $result.ActionsAccessPolicyCheckedDuringSetup | Should -BeTrue
        $result.ActionsAccessPolicyChangedDuringSetup | Should -BeFalse
        $result.ActionsAccessPolicyChangeRequired | Should -BeTrue
        $result.ActionsAccessLevel | Should -Be 'organization'
        $result.UpdateStatus | Should -Be "Created and aligned to 'stable'."
        Should -Invoke Get-GitHubSharedWorkflowAccessPolicyState -Times 1 -Exactly -ParameterFilter {
            $Owner -eq 'owner' -and $Repo -eq 'new-shared'
        }
        Should -Invoke Initialize-GitHubSharedWorkflowFork -Times 0 -Exactly
    }

    It 'does not update the selected GitHub repository when WhatIf is requested' -Skip:($Provider -ne 'GitHub') {
        $script:sharedWorkflowRepositoryStateForTest = [ordered]@{
            Repository = 'owner/current'
            Reference = 'saved'
        }
        Mock Initialize-GitHubSharedWorkflowFork {}
        Mock Initialize-GitHubSharedWorkflowAccessPolicy { [pscustomobject]@{ Verified = $true; Changed = $false; AccessLevel = 'selected actions'; ChangeRequired = $false } }

        $result = Update-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryStateForTest `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -UpdateStrategy FastForward `
            -WhatIf

        $result.Repository | Should -Be 'owner/current'
        $result.Reference | Should -Be saved
        Should -Invoke Initialize-GitHubSharedWorkflowFork -Times 0 -Exactly
        Should -Invoke Initialize-GitHubSharedWorkflowAccessPolicy -Times 0 -Exactly
    }

    It 'checks the selected GitHub repository without changing it' -Skip:($Provider -ne 'GitHub') {
        $script:selectedSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = 'owner/current'
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        $script:sharedWorkflowRepositoryStateForTest = [ordered]@{
            Repository = 'owner/current'
            Reference = 'saved'
        }
        $script:sync = [pscustomobject]@{
            LocalHash = 'local'
            UpstreamHash = 'upstream'
            UpstreamRef = 'upstream/stable'
            CanFastForward = $true
            IsAhead = $false
            MatchesCanonicalUpstreamDefault = $false
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:selectedSharedWorkflowRepo }
        Mock Initialize-GitHubSharedWorkflowAccessPolicy { [pscustomobject]@{ Verified = $true; Changed = $false; AccessLevel = 'selected actions'; ChangeRequired = $false } }

        $result = Update-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $script:sharedWorkflowRepositoryStateForTest `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -CheckOnly

        $result.Repository | Should -Be owner/current
        $result.PendingUpdate | Should -BeTrue
        $result.UpdateStatus | Should -Match 'Fast-forward'
        Should -Invoke Initialize-GitHubSharedWorkflowFork -Times 1 -Exactly -ParameterFilter {
            $PreferredRepositoryFullName -eq 'owner/current' -and $SelectOnly -and $UsePreferredRepository
        }
        Should -Invoke Initialize-GitHubSharedWorkflowAccessPolicy -Times 0 -Exactly
    }

    It 'never checks or changes the upstream shared workflow repository directly' -ForEach @(
        @{ CheckOnly = $true }
        @{ CheckOnly = $false }
    ) -Skip:($Provider -ne 'GitHub') {
        $state = [ordered]@{
            Repository = 'upstream/shared'
            Reference = 'older'
            UpdateKind = ''
            PendingUpdate = $true
            UpdateStatus = ''
            UpdateStrategy = ''
            Changed = $true
        }
        Mock Initialize-GitHubSharedWorkflowFork { throw 'The upstream repository must not be reloaded.' }
        Mock Initialize-GitHubSharedWorkflowAccessPolicy { throw 'The upstream repository must not be modified.' }

        if ($CheckOnly) {
            $result = Update-GitHubSharedWorkflowRepositoryState `
                -RepositoryState $state `
                -UpstreamFullName upstream/shared `
                -DefaultOwner owner `
                -UpstreamGitSource $repoRoot `
                -Reference stable `
                -CheckOnly
        }
        else {
            $result = Update-GitHubSharedWorkflowRepositoryState `
                -RepositoryState $state `
                -UpstreamFullName upstream/shared `
                -DefaultOwner owner `
                -UpstreamGitSource $repoRoot `
                -Reference stable `
                -UpdateStrategy Reset
        }

        $result.UpdateKind | Should -Be 'UpToDate'
        $result.PendingUpdate | Should -BeFalse
        $result.UpdateStrategy | Should -Be 'None'
        $result.Changed | Should -BeFalse
        $result.Reference | Should -Be 'stable'
        $result.UpdateStatus | Should -Be "Using the upstream repository directly at 'stable'; the source repository will not be modified."
        Should -Invoke Initialize-GitHubSharedWorkflowFork -Times 0 -Exactly
        Should -Invoke Initialize-GitHubSharedWorkflowAccessPolicy -Times 0 -Exactly
        Should -Invoke git -Times 0 -Exactly
    }

    It 'reselects and reconciles only the shared repository when given existing Azure DevOps context' -Skip:($Provider -ne 'Azure DevOps') {
        $selectedProject = [pscustomobject]@{ Name = 'project'; Id = 'project-id' }
        $mainRepository = [pscustomobject]@{ Name = 'mainrepo'; Id = 'main-id'; IsNewRepository = $false }
        $mainRepositoryWorkingTree = [pscustomobject]@{ Path = $TestDrive; Branch = 'main' }
        Mock Select-AzDoSharedRepository {
            [pscustomobject]@{
                Name = 'replacement'
                Id = 'replacement-id'
                remoteUrl = 'https://example.invalid/replacement'
                defaultBranch = 'refs/heads/main'
            }
        }

        $result = Initialize-AzDoProjectAndRepository `
            -SharedRepositoryOnly `
            -SelectedProjectForSharedRepository $selectedProject `
            -MainRepoForSharedRepository $mainRepository `
            -MainRepoWorkingTreeForSharedRepository $mainRepositoryWorkingTree `
            -MainRepoWorkingRootForSharedRepository $TestDrive `
            -AccessTokenForSharedRepository 'fake-token' `
            -PreferredSharedRepositoryName shared `
            -PreferredSharedRepositoryRef stable

        $result.SelectedProject.Name | Should -Be project
        $result.MainRepo.Name | Should -Be mainrepo
        $result.SharedRepoName | Should -Be replacement
        $result.SharedRepositoryRef | Should -Be main
        Should -Invoke Select-AzDoSharedRepository -Times 1 -Exactly -ParameterFilter {
            $ProjectName -eq 'project' -and
            $PreferredRepositoryName -eq 'shared' -and
            $ExcludeRepositoryName -eq 'mainrepo'
        }
        Should -Invoke Get-VSTeamProject -Times 0 -Exactly
        Should -Invoke Select-AzDoMainRepository -Times 0 -Exactly
        Should -Invoke Get-AzDoSharedRepositorySyncState -Times 1 -Exactly
    }

    It 'selects the shared repository without checking its version when requested' -Skip:($Provider -ne 'Azure DevOps') {
        $selectedProject = [pscustomobject]@{ Name = 'project'; Id = 'project-id' }
        $mainRepository = [pscustomobject]@{ Name = 'mainrepo'; Id = 'main-id'; IsNewRepository = $false }
        $mainRepositoryWorkingTree = [pscustomobject]@{ Path = $TestDrive; Branch = 'main' }
        Mock Select-AzDoSharedRepository {
            [pscustomobject]@{
                Name = 'replacement'
                Id = 'replacement-id'
                remoteUrl = 'https://example.invalid/replacement'
                defaultBranch = 'refs/heads/main'
            }
        }

        $result = Initialize-AzDoProjectAndRepository `
            -SharedRepositoryOnly `
            -SkipSharedRepositoryVersionUpdate `
            -SelectedProjectForSharedRepository $selectedProject `
            -MainRepoForSharedRepository $mainRepository `
            -MainRepoWorkingTreeForSharedRepository $mainRepositoryWorkingTree `
            -MainRepoWorkingRootForSharedRepository $TestDrive `
            -AccessTokenForSharedRepository 'fake-token' `
            -PreferredSharedRepositoryName shared `
            -PreferredSharedRepositoryRef stable

        $result.SharedRepoName | Should -Be replacement
        Should -Invoke Get-AzDoSharedRepositorySyncState -Times 0 -Exactly
        Should -Invoke Select-AzDoSharedRepository -Times 1 -Exactly -ParameterFilter {
            -not $UsePreferredIfAvailable -and -not $RequirePreferred
        }
    }

    It 'checks the selected shared repository version without prompting again' -Skip:($Provider -ne 'Azure DevOps') {
        $selectedProject = [pscustomobject]@{ Name = 'project'; Id = 'project-id' }
        $mainRepository = [pscustomobject]@{ Name = 'mainrepo'; Id = 'main-id'; IsNewRepository = $false }
        $mainRepositoryWorkingTree = [pscustomobject]@{ Path = $TestDrive; Branch = 'main' }

        $result = Initialize-AzDoProjectAndRepository `
            -SharedRepositoryOnly `
            -UsePreferredSharedRepository `
            -SelectedProjectForSharedRepository $selectedProject `
            -MainRepoForSharedRepository $mainRepository `
            -MainRepoWorkingTreeForSharedRepository $mainRepositoryWorkingTree `
            -MainRepoWorkingRootForSharedRepository $TestDrive `
            -AccessTokenForSharedRepository 'fake-token' `
            -PreferredSharedRepositoryName shared `
            -PreferredSharedRepositoryRef stable

        $result.SharedRepoName | Should -Be shared
        Should -Invoke Select-AzDoSharedRepository -Times 1 -Exactly -ParameterFilter {
            $UsePreferredIfAvailable -and $RequirePreferred -and $PreferredRepositoryName -eq 'shared'
        }
        Should -Invoke Select-FromMenu -Times 0 -Exactly
        Should -Invoke Get-AzDoSharedRepositorySyncState -Times 1 -Exactly
    }

    It 'preselects an explicit Azure shared repository and ref ahead of the application config' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Get-AzDoSharedRepositoryNameFromWorkingTree { 'configured-shared' }
        Mock Select-AzDoSharedRepository {
            [pscustomobject]@{
                Name = $PreferredRepositoryName
                Id = 'selected-shared-id'
                remoteUrl = 'https://example.invalid/selected-shared'
                defaultBranch = 'refs/heads/main'
            }
        }

        $result = Initialize-AzDoProjectAndRepository `
            -SkipSharedRepositoryVersionUpdate `
            -PreferredSharedRepositoryName 'selected-shared' `
            -PreferredSharedRepositoryRef 'release/2026.1'

        $result.SharedRepoName | Should -Be 'selected-shared'
        $result.SharedRepositoryRef | Should -Be 'release/2026.1'
        Should -Invoke Select-AzDoSharedRepository -Times 1 -Exactly -ParameterFilter {
            $PreferredRepositoryName -eq 'selected-shared' -and
            $UsePreferredIfAvailable -and
            -not $RequirePreferred
        }
    }

    It 'uses the selected Azure shared repository default branch when no ref is supplied' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Get-AzDoSharedRepositoryNameFromWorkingTree { 'configured-shared' }
        Mock Select-AzDoSharedRepository {
            [pscustomobject]@{
                Name = $PreferredRepositoryName
                Id = 'selected-shared-id'
                remoteUrl = 'https://example.invalid/selected-shared'
                defaultBranch = 'refs/heads/selected-default'
            }
        }
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value "@{ provider = 'azDO'; repository = 'configured-shared'; ref = 'old-app-ref' }"

        $result = Initialize-AzDoProjectAndRepository `
            -SkipSharedRepositoryVersionUpdate `
            -PreferredSharedRepositoryName 'selected-shared'

        $result.SharedRepositoryRef | Should -Be 'selected-default'
    }

    It 'uses the configured Azure shared repository without checking its version at startup' -Skip:($Provider -ne 'Azure DevOps') {
        $result = Initialize-AzDoProjectAndRepository -SkipSharedRepositoryVersionUpdate

        $result.SharedRepoName | Should -Be shared
        Should -Invoke Select-AzDoSharedRepository -Times 1 -Exactly -ParameterFilter {
            $UsePreferredIfAvailable -and -not $RequirePreferred
        }
        Should -Invoke Get-AzDoSharedRepositorySyncState -Times 0 -Exactly
    }

    It 'defers an inaccessible Azure shared repository without prompting during existing setup' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Select-AzDoSharedRepository {
            if ($ValidatePreferredOnly) {
                return $null
            }
            throw 'Unexpected shared repository prompt.'
        }

        $result = Initialize-AzDoProjectAndRepository `
            -ExistingSetupMode `
            -DeferSharedRepositorySelection `
            -SkipSharedRepositoryVersionUpdate

        $result.SharedRepo | Should -BeNullOrEmpty
        $result.SharedRepoName | Should -BeNullOrEmpty
        $result.SharedRepositorySelectionError | Should -Be "Configured shared repository 'shared' was not found or accessible in project 'project'."
        Should -Invoke Select-AzDoSharedRepository -Times 1 -Exactly -ParameterFilter {
            $ValidatePreferredOnly -and $PreferredRepositoryName -eq 'shared'
        }
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Title -eq 'Select the target Azure DevOps project'
        }
        Should -Invoke Get-AzDoSharedRepositorySyncState -Times 0 -Exactly
    }

    It 'reports a missing Azure shared repository configuration without prompting' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Get-AzDoSharedRepositoryNameFromWorkingTree { '' }

        $result = Initialize-AzDoProjectAndRepository `
            -ExistingSetupMode `
            -DeferSharedRepositorySelection `
            -SkipSharedRepositoryVersionUpdate

        $result.SharedRepositorySelectionError | Should -Be 'No shared repository is configured in alm-config.psd1.'
        Should -Invoke Select-AzDoSharedRepository -Times 0 -Exactly
    }

    It 'shows Azure shared repository lookup failures as a selection reason' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Select-AzDoSharedRepository { throw 'service unavailable' }

        $result = Initialize-AzDoProjectAndRepository `
            -ExistingSetupMode `
            -DeferSharedRepositorySelection `
            -SkipSharedRepositoryVersionUpdate

        $result.SharedRepo | Should -BeNullOrEmpty
        $result.SharedRepositorySelectionError | Should -Be "Could not verify configured shared repository 'shared' in project 'project': service unavailable"
        Should -Invoke Select-AzDoSharedRepository -Times 1 -Exactly -ParameterFilter { $ValidatePreferredOnly }
    }

    It 'uses the platform temporary directory when TEMP is unset' -Skip:($Provider -ne 'GitHub') {
        $env:TEMP = $null

        $result = Initialize-GitHubSharedWorkflowFork -UpstreamFullName upstream/shared -DefaultOwner owner -UpstreamGitSource $repoRoot -Reference stable -PreferredRepositoryFullName owner/shared

        $result.nameWithOwner | Should -Be owner/shared
    }

    It 'lists each accessible fork once in the shared workflow choices' -Skip:($Provider -ne 'GitHub') {
        Mock Get-GitHubAccessibleForksOfRepository {
            [pscustomobject]@{ full_name = 'first-org/shared' }
            [pscustomobject]@{ full_name = 'FIRST-ORG/SHARED' }
            [pscustomobject]@{ full_name = 'second-org/shared' }
        }
        Mock Get-GitHubAccessibleRepository {
            [pscustomobject]@{ full_name = 'first-org/shared' }
            [pscustomobject]@{ full_name = 'second-org/shared' }
            [pscustomobject]@{ full_name = 'third-org/other' }
        }
        $script:repositorySelection = 2

        $result = Initialize-GitHubSharedWorkflowFork -UpstreamFullName upstream/shared -DefaultOwner owner -UpstreamGitSource $repoRoot -Reference stable

        $result.nameWithOwner | Should -Be 'second-org/shared'
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Title -eq 'Select shared workflow repository' -and
            @($Items | Where-Object { $_ -like 'Use existing fork: *' }).Count -eq 2 -and
            @($Items) -contains 'Use existing fork: first-org/shared' -and
            @($Items) -contains 'Use existing fork: second-org/shared' -and
            @($Items) -contains 'Use existing repository: third-org/other'
        }
    }

    It 'prompts for a shared repository owner defaulting to the main repository owner for <CreationMode> creation' -ForEach @(
        @{ CreationMode = 'Public'; CreationSelection = 0 }
        @{ CreationMode = 'Private'; CreationSelection = 1 }
    ) -Skip:($Provider -ne 'GitHub') {
        Mock Get-GitHubAccessibleForksOfRepository { @() }
        Mock Get-GitHubAccessibleRepository { @() }
        $script:repositorySelection = 1
        $script:ownerPromptDefault = $null
        $script:sharedRepoCreateArgs = @()
        Mock Read-TextWithDefault {
            if ($Prompt -eq 'Shared workflow repository owner (user or organization)') {
                $script:ownerPromptDefault = $DefaultValue
                return $DefaultValue
            }
            return 'shared'
        }
        Mock Select-FromMenu {
            if ($Title -like 'How should*') { $CreationSelection }
            else { 1 }
        }
        Mock gh {
            $script:sharedRepoCreateArgs = @($args)
            $global:LASTEXITCODE = 0
        }
        Mock Get-GitHubForkSyncState {
            [pscustomobject]@{
                IsEmpty = $script:sharedRepoCreateArgs -contains '--private'
                UpstreamRef = 'upstream/stable'
                LocalHash = 'one'
                UpstreamHash = 'one'
                CanFastForward = $false
                IsAhead = $false
                MatchesCanonicalUpstreamDefault = $false
            }
        }

        $result = Initialize-GitHubSharedWorkflowFork -UpstreamFullName upstream/shared -DefaultOwner main-org -UpstreamGitSource $repoRoot -Reference stable

        $script:ownerPromptDefault | Should -Be 'main-org'
        $result.nameWithOwner | Should -Be 'main-org/shared'
        Should -Invoke Read-TextWithDefault -Times 1 -Exactly -ParameterFilter {
            $Prompt -eq 'Shared workflow repository owner (user or organization)' -and $DefaultValue -eq 'main-org'
        }
        if ($CreationMode -eq 'Public') {
            $script:sharedRepoCreateArgs | Should -Contain '--org'
            $script:sharedRepoCreateArgs | Should -Contain 'main-org'
            $script:sharedRepoCreateArgs | Should -Contain 'fork'
        }
        else {
            $script:sharedRepoCreateArgs | Should -Contain 'create'
            $script:sharedRepoCreateArgs | Should -Contain 'main-org/shared'
            $script:sharedRepoCreateArgs | Should -Contain '--private'
            $script:sharedRepoCreateArgs | Should -Not -Contain '--add-readme'
        }
    }

    It 'confirms before creating a GitHub shared workflow repository' -Skip:($Provider -ne 'GitHub') {
        Mock Get-GitHubAccessibleForksOfRepository { @() }
        Mock Get-GitHubAccessibleRepository { @() }
        Mock Read-TextWithDefault {
            if ($Prompt -eq 'Shared workflow repository owner (user or organization)') { return $DefaultValue }
            return 'shared'
        }
        Mock Select-FromMenu {
            if ($Title -like 'How should*') { 1 }
            else { 1 }
        }
        $script:creationConfirmed = $false
        Mock Read-YesNo { $script:creationConfirmed = [bool]$DefaultNo; $true }
        Mock gh { $global:LASTEXITCODE = 0 }
        Mock Get-GitHubForkSyncState {
            [pscustomobject]@{
                IsEmpty = $true
                UpstreamRef = 'upstream/stable'
                LocalHash = ''
                UpstreamHash = 'abcdef'
                CanFastForward = $false
                IsAhead = $false
                MatchesCanonicalUpstreamDefault = $false
            }
        }

        $result = Initialize-GitHubSharedWorkflowFork -UpstreamFullName upstream/shared -DefaultOwner main-org -UpstreamGitSource $repoRoot -Reference stable

        $result.nameWithOwner | Should -Be 'main-org/shared'
        $script:creationConfirmed | Should -BeTrue
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter {
            $Prompt -like 'Create private repository*' -and $DefaultNo
        }
        Should -Invoke Select-FromMenu -Times 2 -Exactly
    }

    It 'waits for a newly created inline shared repository before loading and syncing it' -Skip:($Provider -ne 'GitHub') {
        Mock Get-GitHubAccessibleForksOfRepository { @() }
        Mock Get-GitHubAccessibleRepository { @() }
        $script:repositorySelection = 1
        Mock Read-TextWithDefault {
            if ($Prompt -eq 'Shared workflow repository owner (user or organization)') { return $DefaultValue }
            return 'shared'
        }
        Mock Select-FromMenu {
            if ($Title -like 'How should*') { 1 }
            else { $script:repositorySelection }
        }
        Mock Read-YesNo { $true }
        Mock gh { $global:LASTEXITCODE = 0 }
        Mock Get-GitHubForkSyncState {
            [pscustomobject]@{
                IsEmpty = $true
                UpstreamRef = 'upstream/stable'
                LocalHash = ''
                UpstreamHash = 'abcdef'
                CanFastForward = $false
                IsAhead = $false
                MatchesCanonicalUpstreamDefault = $false
            }
        }
        Mock Invoke-GitHubSharedWorkflowRepositorySync {
            [pscustomobject]@{
                UpdateKind = 'Seed'
                UpdateStatus = 'Seeded.'
                PendingUpdate = $false
                Changed = $true
                CanFastForward = $false
                IsAhead = $false
                MatchesCanonicalUpstreamDefault = $false
            }
        }
        $script:createdRepoLookupAttempts = 0
        Mock Get-GitHubRepo {
            $script:createdRepoLookupAttempts++
            if ($script:createdRepoLookupAttempts -eq 1) {
                throw "repository '$Owner/$Repo' is not visible yet"
            }
            [pscustomobject]@{ nameWithOwner = "$Owner/$Repo"; defaultBranchRef = [pscustomobject]@{ name = 'main' } }
        }
        Mock Start-Sleep { }

        $result = Initialize-GitHubSharedWorkflowFork -UpstreamFullName upstream/shared -DefaultOwner main-org -UpstreamGitSource $repoRoot -Reference stable

        $result.nameWithOwner | Should -Be 'main-org/shared'
        $result.NewlyCreated | Should -BeTrue
        $script:createdRepoLookupAttempts | Should -Be 2
        Should -Invoke Start-Sleep -Times 1 -Exactly
        Should -Invoke gh -Times 1 -Exactly -ParameterFilter { $args -contains 'create' }
        Should -Invoke Invoke-GitHubSharedWorkflowRepositorySync -Times 1 -Exactly
    }

    It 'cancels GitHub shared workflow repository creation when the confirmation is declined' -Skip:($Provider -ne 'GitHub') {
        Mock Get-GitHubAccessibleForksOfRepository { @() }
        Mock Get-GitHubAccessibleRepository { @() }
        Mock Read-TextWithDefault {
            if ($Prompt -eq 'Shared workflow repository owner (user or organization)') { return $DefaultValue }
            return 'shared'
        }
        Mock Select-FromMenu {
            if ($Title -like 'How should*') { 1 }
            else { 1 }
        }
        Mock Read-YesNo { $false }

        { Initialize-GitHubSharedWorkflowFork -UpstreamFullName upstream/shared -DefaultOwner main-org -UpstreamGitSource $repoRoot -Reference stable } |
            Should -Throw '*__ALM4DATAVERSE_WIZARD_BACK__*'
        Should -Invoke gh -Times 0 -Exactly
    }

    It 'fast-forwards only after approval and restores command state' {
        $script:sync.UpstreamHash = 'two'
        $script:sync.CanFastForward = $true
        if ($Provider -eq 'GitHub') {
            $script:repositorySelection = 1
            Initialize-GitHubSharedWorkflowFork -UpstreamFullName upstream/shared -DefaultOwner owner -UpstreamGitSource $repoRoot -Reference stable | Out-Null
        }
        else { Initialize-AzDoProjectAndRepository | Out-Null }
        Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains '--ff-only' }
        Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'push' }
    }

    It 'honors each explicit divergence action' -ForEach @(
        @{ Selection = 0; ExpectedCommand = 'rebase' }
        @{ Selection = 1; ExpectedCommand = 'reset' }
        @{ Selection = 2; ExpectedCommand = '' }
    ) {
        $script:sync.UpstreamHash = 'two'
        $script:divergenceSelection = $Selection
        if ($Provider -eq 'GitHub') {
            $script:repositorySelection = 1
            Initialize-GitHubSharedWorkflowFork -UpstreamFullName upstream/shared -DefaultOwner owner -UpstreamGitSource $repoRoot -Reference stable | Out-Null
        }
        else { Initialize-AzDoProjectAndRepository | Out-Null }
        if ($ExpectedCommand) {
            Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains $ExpectedCommand }
            Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains '--force-with-lease' }
        }
        else { Should -Invoke git -Times 0 -Exactly }
    }

    It 'leaves an ahead shared repository unchanged when reset is selected again' {
        $script:sync.UpstreamHash = 'two'
        $script:sync.CanFastForward = $false
        $script:sync.IsAhead = $true
        if ($Provider -eq 'GitHub') {
            $result = Invoke-GitHubSharedWorkflowRepositorySync `
                -RepositoryFullName owner/shared `
                -DefaultBranch main `
                -WorkRoot $TestDrive `
                -UpstreamFullName owner/upstream `
                -UpstreamGitSource $repoRoot `
                -Reference stable `
                -UpdateStrategy Reset `
                -CreateBackup $true
        }
        else {
            $result = Invoke-AzDoSharedRepositorySync `
                -ProjectName project `
                -RepositoryId shared-id `
                -RepositoryName shared `
                -RepositoryRemoteUrl 'https://example.invalid/shared' `
                -UpstreamGitSource $repoRoot `
                -Reference stable `
                -AccessToken fake-token `
                -UpdateStrategy Reset `
                -CreateBackup $true
        }
        $result.UpdateKind | Should -Be 'Ahead'
        $result.Changed | Should -BeFalse
        $result.BackupBranchCreated | Should -BeFalse
        Should -Invoke git -Times 0 -Exactly -ParameterFilter { $args -contains 'reset' -or $args -contains 'push' }
    }

    It 'propagates native sync failure and cleans the temporary repository' {
        $script:sync.UpstreamHash = 'two'
        $script:sync.CanFastForward = $true
        Mock git { $global:LASTEXITCODE = 1 }
        if ($Provider -eq 'GitHub') {
            $script:repositorySelection = 1
            { Initialize-GitHubSharedWorkflowFork -UpstreamFullName upstream/shared -DefaultOwner owner -UpstreamGitSource $repoRoot -Reference stable } |
                Should -Throw '*merge failed*'
        }
        else { { Initialize-AzDoProjectAndRepository } | Should -Throw '*merge failed*' }
        @(Get-ChildItem $TestDrive -Directory -Filter 'ALM4Dataverse-*').Count | Should -Be 0
    }

    It 'records the automatic GitHub shared repository comparison without changing the repository' -Skip:($Provider -ne 'GitHub') {
        $script:selectedSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = 'owner/current'
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        $script:sync = [pscustomobject]@{
            LocalHash = 'local'
            UpstreamHash = 'upstream'
            UpstreamRef = 'upstream/stable'
            CanFastForward = $true
            IsAhead = $false
            MatchesCanonicalUpstreamDefault = $false
        }
        $state = [ordered]@{
            Repository = 'owner/current'
            Reference = 'saved'
            UpdateKind = ''
            PendingUpdate = $false
            UpdateStatus = ''
            UpdateStrategy = ''
            CanFastForward = $false
            IsAhead = $false
            MatchesCanonicalUpstreamDefault = $false
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:selectedSharedWorkflowRepo }
        Mock Initialize-GitHubSharedWorkflowAccessPolicy { [pscustomobject]@{ Verified = $true; Changed = $false; AccessLevel = 'selected actions'; ChangeRequired = $false } }

        $result = Update-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $state `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -CheckOnly

        $result.UpdateKind | Should -Be FastForward
        $result.PendingUpdate | Should -BeTrue
        $result.UpdateStrategy | Should -Be ''
        $result.CanFastForward | Should -BeTrue
        Should -Invoke git -Times 0 -Exactly
        Should -Invoke Initialize-GitHubSharedWorkflowAccessPolicy -Times 0 -Exactly
    }

    It 'marks a matching GitHub shared repository as needing no update strategy' -Skip:($Provider -ne 'GitHub') {
        $script:selectedSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = 'owner/current'
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        $script:sync = [pscustomobject]@{
            LocalHash = 'same'
            UpstreamHash = 'same'
            UpstreamRef = 'upstream/stable'
            CanFastForward = $false
            IsAhead = $false
            MatchesCanonicalUpstreamDefault = $false
        }
        $state = [ordered]@{
            Repository = 'owner/current'
            Reference = 'saved'
            UpdateKind = ''
            PendingUpdate = $false
            UpdateStatus = ''
            UpdateStrategy = ''
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:selectedSharedWorkflowRepo }
        Mock Initialize-GitHubSharedWorkflowAccessPolicy { [pscustomobject]@{ Verified = $true; Changed = $false; AccessLevel = 'selected actions'; ChangeRequired = $false } }

        $result = Update-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $state `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -CheckOnly

        $result.UpdateKind | Should -Be UpToDate
        $result.PendingUpdate | Should -BeFalse
        $result.UpdateStrategy | Should -Be None
        Get-GitHubSharedWorkflowRepositoryUpdateSummary -RepositoryState $result -Reference stable |
            Should -Match 'No action needed'
    }

    It 'seeds an existing empty GitHub shared repository from the selected upstream ref' -Skip:($Provider -ne 'GitHub') {
        $script:sync = [pscustomobject]@{
            IsEmpty = $true
            UpstreamRef = 'upstream/stable'
            UpstreamHash = 'seed-hash'
            LocalHash = ''
            MatchesCanonicalUpstreamDefault = $false
            CanFastForward = $false
            IsAhead = $false
        }

        $check = Invoke-GitHubSharedWorkflowRepositorySync `
            -RepositoryFullName owner/shared `
            -DefaultBranch main `
            -WorkRoot $TestDrive `
            -UpstreamFullName owner/upstream `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -CheckOnly

        $check.UpdateKind | Should -Be Seed
        $check.PendingUpdate | Should -BeTrue
        $check.Changed | Should -BeFalse
        Get-GitHubSharedWorkflowRepositoryUpdateSummary -RepositoryState @{
            UpdateKind = 'Seed'
            UpdateStatus = $check.UpdateStatus
            PendingUpdate = $true
            UpdateStrategy = 'Seed'
        } -Reference stable | Should -Be "Seed from 'stable' on apply"

        $result = Invoke-GitHubSharedWorkflowRepositorySync `
            -RepositoryFullName owner/shared `
            -DefaultBranch main `
            -WorkRoot $TestDrive `
            -UpstreamFullName owner/upstream `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -UpdateStrategy Seed

        $result.UpdateKind | Should -Be Seed
        $result.PendingUpdate | Should -BeFalse
        $result.Changed | Should -BeTrue
        Should -Invoke git -Times 1 -Exactly -ParameterFilter {
            $args -contains 'checkout' -and
            $args -contains '-b' -and
            $args -contains 'main' -and
            $args -contains 'upstream/stable'
        }
        Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'push' -and $args -contains 'main' }
    }

    It 'fails if the upstream repository reaches shared-repository reconciliation' -Skip:($Provider -ne 'GitHub') {
        $script:sync = [pscustomobject]@{
            IsEmpty = $false
            UpstreamRef = 'upstream/stable'
            UpstreamHash = 'upstream-hash'
            LocalHash = 'different-hash'
            MatchesCanonicalUpstreamDefault = $false
            CanFastForward = $false
            IsAhead = $false
        }

        {
            Invoke-GitHubSharedWorkflowRepositorySync `
                -RepositoryFullName 'ALM4Dataverse/ALM4Dataverse' `
                -DefaultBranch main `
                -WorkRoot $TestDrive `
                -UpstreamFullName 'alm4dataverse/alm4dataverse' `
                -UpstreamGitSource $repoRoot `
                -Reference stable `
                -UpdateStrategy Reset
        } | Should -Throw '*update assessment should have marked it up to date*'

        Should -Invoke Get-GitHubForkSyncState -Times 0 -Exactly
        Should -Invoke git -Times 0 -Exactly
    }

    It 'applies a selected GitHub fast-forward strategy without prompting' -Skip:($Provider -ne 'GitHub') {
        $script:selectedSharedWorkflowRepo = [pscustomobject]@{
            nameWithOwner = 'owner/current'
            defaultBranchRef = [pscustomobject]@{ name = 'main' }
        }
        $script:sync = [pscustomobject]@{
            LocalHash = 'local'
            UpstreamHash = 'upstream'
            UpstreamRef = 'upstream/stable'
            CanFastForward = $true
            IsAhead = $false
            MatchesCanonicalUpstreamDefault = $false
        }
        $state = [ordered]@{
            Repository = 'owner/current'
            Reference = 'saved'
            UpdateKind = ''
            PendingUpdate = $false
            UpdateStatus = ''
            UpdateStrategy = ''
        }
        Mock Initialize-GitHubSharedWorkflowFork { $script:selectedSharedWorkflowRepo }
        Mock Initialize-GitHubSharedWorkflowAccessPolicy { [pscustomobject]@{ Verified = $true; Changed = $false; AccessLevel = 'selected actions'; ChangeRequired = $false } }

        $result = Update-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $state `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -UpdateStrategy FastForward

        $result.PendingUpdate | Should -BeFalse
        $result.Changed | Should -BeTrue
        Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains '--ff-only' }
        Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'push' }
        Should -Invoke Read-YesNo -Times 0 -Exactly
        Should -Invoke Select-FromMenu -Times 0 -Exactly
        Should -Invoke Initialize-GitHubSharedWorkflowAccessPolicy -Times 1 -Exactly
    }

    It 'creates a requested GitHub backup before applying a history reset' -Skip:($Provider -ne 'GitHub') {
        $script:sync = [pscustomobject]@{
            IsEmpty = $false
            LocalHash = 'local'
            UpstreamHash = 'upstream'
            UpstreamRef = 'upstream/stable'
            MatchesCanonicalUpstreamDefault = $false
            CanFastForward = $false
            IsAhead = $false
        }
        Mock New-SetupRepositoryBackupBranch {
            [pscustomobject]@{ BackupBranch = 'backup/main'; TargetBranch = $TargetBranch }
        }

        $result = Invoke-GitHubSharedWorkflowRepositorySync `
            -RepositoryFullName owner/shared `
            -DefaultBranch main `
            -WorkRoot $TestDrive `
            -UpstreamFullName owner/upstream `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -UpdateStrategy Reset `
            -CreateBackup $true

        $result.BackupBranchCreated | Should -BeTrue
        $result.BackupBranchName | Should -Be 'backup/main'
        $result.BackupSourceBranch | Should -Be main
        Should -Invoke New-SetupRepositoryBackupBranch -Times 1 -Exactly -ParameterFilter {
            $RepositoryRoot -eq $TestDrive -and $TargetBranch -eq 'main'
        }
    }

    It 'asks for the GitHub backup decision with Apply-time timing' -Skip:($Provider -ne 'GitHub') {
        $script:backupPromptGuidance = @()
        Mock Read-YesNo {
            $script:backupPromptGuidance = @($PromptGuidanceLines)
            $false
        }

        Confirm-GitHubSharedWorkflowBackup `
            -RepositoryFullName owner/shared `
            -DefaultBranch main `
            -UpdateStrategy Rebase | Should -BeFalse

        $script:backupPromptGuidance | Should -Contain "The backup will be created on 'owner/shared' from branch 'main' when you apply changes."
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter {
            $Prompt -eq "Create a backup branch before rewriting shared workflow repository 'owner/shared'?" -and
            $DefaultNo
        }
    }

    It 'records a GitHub shared repository check failure without stopping setup' -Skip:($Provider -ne 'GitHub') {
        Mock Initialize-GitHubSharedWorkflowFork { throw 'repository not found' }
        $state = [ordered]@{
            Repository = 'owner/missing'
            Reference = 'saved'
            UpdateKind = ''
            PendingUpdate = $false
            UpdateStatus = ''
            UpdateStrategy = ''
        }

        $result = Update-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $state `
            -UpstreamFullName upstream/shared `
            -DefaultOwner owner `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -CheckOnly `
            -ContinueOnCheckError

        $result.UpdateKind | Should -Be Error
        $result.UpdateStatus | Should -Match 'repository not found'
        $result.PendingUpdate | Should -BeFalse
    }

    It 'reports an empty Azure DevOps shared repository as needing a seed' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Test-AzDoGitRepositoryCommit { $false }

        $result = Get-AzDoSharedRepositoryUpdateState `
            -ProjectName project `
            -RepositoryId shared-id `
            -RepositoryName shared `
            -RepositoryRemoteUrl 'https://example.invalid/shared' `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -AccessToken fake-token

        $result.UpdateKind | Should -Be Seed
        $result.PendingUpdate | Should -BeTrue
        Should -Invoke Get-AzDoSharedRepositorySyncState -Times 0 -Exactly
        Should -Invoke git -Times 0 -Exactly
    }

    It 'applies an Azure DevOps fast-forward strategy without prompting' -Skip:($Provider -ne 'Azure DevOps') {
        $script:sync.UpstreamHash = 'two'
        $script:sync.CanFastForward = $true

        $result = Invoke-AzDoSharedRepositorySync `
            -ProjectName project `
            -RepositoryId shared-id `
            -RepositoryName shared `
            -RepositoryRemoteUrl 'https://example.invalid/shared' `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -AccessToken fake-token `
            -UpdateStrategy FastForward

        $result.PendingUpdate | Should -BeFalse
        $result.Changed | Should -BeTrue
        Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains '--ff-only' }
        Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'push' }
        Should -Invoke Read-YesNo -Times 0 -Exactly
        Should -Invoke Select-FromMenu -Times 0 -Exactly
    }

    It 'leaves an Azure DevOps shared repository unchanged when selected' -Skip:($Provider -ne 'Azure DevOps') {
        $script:sync.UpstreamHash = 'two'
        $script:sync.CanFastForward = $true

        $result = Invoke-AzDoSharedRepositorySync `
            -ProjectName project `
            -RepositoryId shared-id `
            -RepositoryName shared `
            -RepositoryRemoteUrl 'https://example.invalid/shared' `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -AccessToken fake-token `
            -UpdateStrategy LeaveUnchanged

        $result.Changed | Should -BeFalse
        Should -Invoke git -Times 0 -Exactly
    }

    It 'records an Azure DevOps shared repository check failure without stopping setup' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Get-AzDoSharedRepositorySyncState { throw 'service unavailable' }

        $result = Get-AzDoSharedRepositoryUpdateState `
            -ProjectName project `
            -RepositoryId shared-id `
            -RepositoryName shared `
            -RepositoryRemoteUrl 'https://example.invalid/shared' `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -AccessToken fake-token `
            -ContinueOnError

        $result.UpdateKind | Should -Be Error
        $result.UpdateStatus | Should -Match 'service unavailable'
        $result.PendingUpdate | Should -BeFalse
    }

    It 'formats an Azure DevOps update strategy for the menu' -Skip:($Provider -ne 'Azure DevOps') {
        $state = [ordered]@{
            UpdateKind = 'FastForward'
            UpdateStatus = "Fast-forward from 'stable' is available."
            PendingUpdate = $true
            UpdateStrategy = ''
            VersionUpdatedDuringSetup = $false
        }

        Get-AzDoSharedRepositoryUpdateSummary -RepositoryState $state -Reference stable |
            Should -Match 'Update strategy required'
    }

    It 'formats Azure DevOps selected strategies as running on apply' -Skip:($Provider -ne 'Azure DevOps') {
        foreach ($case in @(
                @{ Strategy = 'FastForward'; Expected = "Fast-forward to 'stable' on apply" }
                @{ Strategy = 'Rebase'; Expected = "Rebase onto 'stable' on apply" }
                @{ Strategy = 'Reset'; Expected = "Reset to 'stable' on apply" }
                @{ Strategy = 'Seed'; Expected = "Seed from 'stable' on apply" }
                @{ Strategy = 'LeaveUnchanged'; Expected = 'Leave unchanged (no repository update on apply)' }
            )) {
            $state = [ordered]@{
                UpdateKind = 'Diverged'
                UpdateStatus = "Diverged from 'stable'; define an update strategy."
                PendingUpdate = $true
                UpdateStrategy = $case.Strategy
                VersionUpdatedDuringSetup = $false
            }

            Get-AzDoSharedRepositoryUpdateSummary -RepositoryState $state -Reference stable |
                Should -Be $case.Expected
        }
    }

    It 'initializes an empty shared repository from the requested upstream ref' {
        $script:sync.UpstreamHash = 'two'
        if ($Provider -eq 'GitHub') {
            $script:repositorySelection = 2
            Mock Select-FromMenu {
                if ($Title -like 'How should*') { 1 }
                else { $script:repositorySelection }
            }
            Mock Get-GitHubForkSyncState {
                [pscustomobject]@{
                    IsEmpty = $true
                    UpstreamRef = 'upstream/stable'
                    LocalHash = ''
                    UpstreamHash = 'two'
                    CanFastForward = $false
                    IsAhead = $false
                    MatchesCanonicalUpstreamDefault = $false
                }
            }
            Initialize-GitHubSharedWorkflowFork -UpstreamFullName upstream/shared -DefaultOwner owner -UpstreamGitSource $repoRoot -Reference stable | Out-Null
            Should -Invoke gh -Times 1 -Exactly -ParameterFilter {
                $args -contains 'create' -and $args -notcontains '--add-readme'
            }
            Should -Invoke git -Times 1 -Exactly -ParameterFilter {
                $args -contains 'checkout' -and $args -contains '-b' -and $args -contains 'main'
            }
            Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'push' }
            Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter { $Prompt -like 'Create private repository*' }
        }
        else {
            Mock Test-AzDoGitRepositoryCommit { $false }
            Mock Select-AzDoSharedRepository {
                [pscustomobject]@{
                    Id = 'shared-id'
                    Name = 'shared'
                    remoteUrl = 'https://example.invalid/shared'
                    CreatedDuringSetup = $true
                }
            }
            Initialize-AzDoProjectAndRepository -SkipSharedRepositoryVersionUpdate | Out-Null
            Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'init' }
            Should -Invoke git -Times 1 -Exactly -ParameterFilter {
                $args -contains 'checkout' -and
                $args -contains '-B' -and
                $args -contains 'main' -and
                $args -contains 'origin/stable'
            }
            Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'push' }
            Should -Invoke Read-YesNo -Times 0 -Exactly -ParameterFilter { $Prompt -like 'Seed Azure DevOps shared repository*' }
        }
    }

    It 'seeds a new Azure shared repository from the selected template source and ref' -Skip:($Provider -ne 'Azure DevOps') {
        $script:seedSyncResult = [pscustomobject]@{
            UpdateKind = 'Seed'
            UpdateStatus = "Seeded from 'release/templates'."
            PendingUpdate = $false
            CanFastForward = $false
            IsAhead = $false
            Changed = $true
        }
        Mock Test-AzDoGitRepositoryCommit { $false }
        Mock Select-AzDoSharedRepository {
            [pscustomobject]@{
                Id = 'shared-id'
                Name = 'shared'
                remoteUrl = 'https://example.invalid/shared'
                CreatedDuringSetup = $true
            }
        }
        Mock Invoke-AzDoSharedRepositorySync { $script:seedSyncResult }

        $result = Initialize-AzDoProjectAndRepository `
            -SkipSharedRepositoryVersionUpdate `
            -SharedTemplateGitSource https://github.com/example/shared.git `
            -SharedTemplateRef release/templates

        $result.SharedRepositorySeedState.UpdateStatus | Should -Be "Seeded from 'release/templates'."
        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 1 -Exactly -ParameterFilter {
            $UpstreamGitSource -eq 'https://github.com/example/shared.git' -and
            $Reference -eq 'release/templates' -and
            $UpdateStrategy -eq 'Seed'
        }
    }

    It 'uses the origin remote when seeding from a shallow local Azure DevOps upstream' -Skip:($Provider -ne 'Azure DevOps') {
        $script:upstreamSourceIsShallow = $true

        Initialize-AzDoSharedRepositoryFromUpstream `
            -RepositoryName shared `
            -RepositoryRemoteUrl 'https://example.invalid/shared' `
            -UpstreamGitSource $repoRoot `
            -Reference stable `
            -AccessToken fake-token

        Should -Invoke git -Times 1 -Exactly -ParameterFilter {
            $args -contains 'remote' -and
            $args -contains 'add' -and
            $args -contains 'origin' -and
            $args -contains 'https://example.invalid/upstream'
        }
        Should -Invoke git -Times 1 -Exactly -ParameterFilter {
            $args -contains 'checkout' -and
            $args -contains '-B' -and
            $args -contains 'origin/stable'
        }
    }

    It 'rejects a shallow upstream when its origin no longer points at the selected commit' -Skip:($Provider -ne 'Azure DevOps') {
        $script:upstreamSourceIsShallow = $true
        $script:fetchedUpstreamCommit = '123456'

        {
            Initialize-AzDoSharedRepositoryFromUpstream `
                -RepositoryName shared `
                -RepositoryRemoteUrl 'https://example.invalid/shared' `
                -UpstreamGitSource $repoRoot `
                -Reference stable `
                -AccessToken fake-token
        } | Should -Throw '*does not match the selected local commit*'

        Should -Invoke git -Times 0 -ParameterFilter { $args -contains 'push' }
    }

    It 'seeds an empty Azure DevOps shared repository from a full commit SHA upstream ref' -Skip:($Provider -ne 'Azure DevOps') {
        $commitSha = 'a'.PadRight(40, 'a')
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains '--is-shallow-repository') { 'false' }
            elseif ($args -contains 'ls-remote') { $global:LASTEXITCODE = 2 }
            elseif ($args -contains 'rev-parse' -and $args -contains '--verify') { $commitSha }
        }

        Initialize-AzDoSharedRepositoryFromUpstream `
            -RepositoryName shared `
            -RepositoryRemoteUrl 'https://example.invalid/shared' `
            -UpstreamGitSource $repoRoot `
            -Reference $commitSha `
            -AccessToken fake-token

        Should -Invoke git -Times 1 -Exactly -ParameterFilter {
            $args -contains 'checkout' -and $args -contains '-B' -and $args[-1] -eq $commitSha
        }
        Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'push' }
    }

    It 'creates a project and resolves conflicting extension mode before installing dependencies' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Select-FromMenu { if ($Title -like '*project*') { 1 } else { 0 } }
        Mock New-AzDoProject { [pscustomobject]@{ name = 'shared'; id = 'new-project-id' } }
        Mock Get-AzDoExtensionModeFromWorkingTree { [pscustomobject]@{ IsConfigured = $false; HasConflict = $true; UseAlm4DataverseExtension = $null; SourceFiles = @('EXPORT.yml', 'IMPORT.yml') } }
        Mock Read-YesNo { $Prompt -notlike 'Use ALM4Dataverse*' }
        $script:extensionsInstalled = $false
        Mock Get-VSTeamExtension { if ($script:extensionsInstalled) { [pscustomobject]@{ publisherId = 'microsoft-IsvExpTools'; extensionId = 'PowerPlatform-BuildTools'; version = '1' } } }
        Mock Add-VSTeamExtension { $script:extensionsInstalled = $true }
        $result = Initialize-AzDoProjectAndRepository
        $result.SelectedProject.Name | Should -Be shared
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Title -eq 'Select the target Azure DevOps project' -and
            @($ActionItems) -contains 'Create a new project'
        }
        Should -Invoke New-AzDoProject -Times 1 -Exactly -ParameterFilter { $ProjectName -eq 'shared' -and $Visibility -eq 'private' }
        Should -Invoke Add-VSTeamExtension -Times 1 -Exactly -ParameterFilter {
            $PublisherId -eq 'microsoft-IsvExpTools' -and $ExtensionId -eq 'PowerPlatform-BuildTools'
        }
    }

    Context 'Branch publication with generated files' {
        BeforeEach {
            $script:publishRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            New-Item $script:publishRoot -ItemType Directory | Out-Null
            $script:publishHasChanges = $true
            $script:publishTargetExists = $true
            $script:publishDefaultExists = $true
            $script:publishHeadExists = $true
            $script:publishPullRequestBranchExists = $false
            $script:publishFailureCommand = ''
            $script:publishExistingPr = $false
            $script:publishPlan = [pscustomobject]@{ Mode = 'Direct'; BranchName = 'release'; TargetBranch = 'release'; CommitMessage = 'Setup'; PullRequestTitle = 'Setup'; PullRequestDescription = 'Configure automation' }
            Mock git {
                $global:LASTEXITCODE = 0
                # `git diff --cached --quiet` uses 1 for changes, unlike the failure codes simulated below.
                if ($args -contains 'diff' -and $args -contains '--cached' -and $script:publishHasChanges) { $global:LASTEXITCODE = 1 }
                if ($args -contains 'ls-remote') {
                    $exists = if ($args[-1] -eq 'release') { $script:publishTargetExists } else { $script:publishDefaultExists }
                    if (-not $exists) { $global:LASTEXITCODE = 2 }
                }
                if ($args -contains 'show-ref') {
                    if (-not $script:publishPullRequestBranchExists) { $global:LASTEXITCODE = 1 }
                }
                if ($args -contains 'rev-parse' -and -not $script:publishHeadExists) { $global:LASTEXITCODE = 1 }
                if ($script:publishFailureCommand -and $args -contains $script:publishFailureCommand) { $global:LASTEXITCODE = 1 }
            }
            Mock gh {
                $global:LASTEXITCODE = 0
                if ($args -contains 'list') {
                    if ($script:publishExistingPr) { '[{"number":7,"url":"https://example.invalid/pr/7"}]' }
                    else { '[]' }
                }
                elseif ($args -contains 'create') { 'https://example.invalid/pr/7' }
            }
            $script:publicationParameters = @{
                RepoRoot = $script:publishRoot; ConfiguredBranch = 'release'; DefaultBranch = 'main'
                PublishPlan = $script:publishPlan; CopyRoot = (Join-Path $repoRoot 'copy-to-your-repo')
                Solutions = @(@{ name = 'Example'; deployUnmanaged = $false })
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'TEST' })
                BuildValidationEnabled = $true; BuildValidationEnvironmentName = 'Build'
            }
            if ($Provider -eq 'GitHub') {
                $script:publicationHelper = 'Publish-GitHubBranchSetupChange'
                $script:publicationParameters.SharedWorkflowRepository = 'owner/shared'
                $script:publicationParameters.SharedWorkflowReference = 'stable'
                $script:publicationParameters.PromotionMode = 'environment-approval'
            }
            else {
                $script:publicationHelper = 'Publish-AzDoBranchSetupChange'
                $script:publicationParameters.AccessToken = 'fake-token'
                $script:publicationParameters.Repository = [pscustomobject]@{ Id = 'repo-id'; Name = 'repo' }
                $script:publicationParameters.SharedRepositoryName = 'shared'
                $script:publicationParameters.UseAlm4DataverseExtension = $false
                Mock New-AzDoPullRequest { [pscustomobject]@{ _links = [pscustomobject]@{ web = [pscustomobject]@{ href = 'https://example.invalid/pr/7' } }; url = 'https://example.invalid/pr/7' } }
            }
        }

        It 'publishes <Mode> changes from an existing or seeded branch' -ForEach @(
            @{ Mode = 'Direct'; TargetExists = $true; DefaultExists = $true }
            @{ Mode = 'Direct'; TargetExists = $false; DefaultExists = $false }
            @{ Mode = 'PullRequest'; TargetExists = $true; DefaultExists = $true }
            @{ Mode = 'PullRequest'; TargetExists = $false; DefaultExists = $true }
            @{ Mode = 'PullRequest'; TargetExists = $false; DefaultExists = $false }
        ) {
            $script:publishPlan.Mode = $Mode
            $script:publishTargetExists = $TargetExists
            $script:publishDefaultExists = $DefaultExists
            $script:publishHeadExists = $TargetExists
            if ($Mode -eq 'PullRequest') { $script:publishPlan.BranchName = 'setup/release' }
            $originalLocation = (Get-Location).Path
            $originalPreference = $ErrorActionPreference
            $result = & $script:publicationHelper @script:publicationParameters
            $result.HasChanges | Should -BeTrue
            $result.TargetBranch | Should -Be release
            $result.Mode | Should -Be $Mode
            if ($Mode -eq 'PullRequest') { $result.PullRequestUrl | Should -Be 'https://example.invalid/pr/7' }
            if ($Provider -eq 'GitHub' -and $Mode -eq 'Direct' -and -not $TargetExists -and -not $DefaultExists) {
                Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains '--orphan' -and $args -contains 'release' }
            }
            (Get-Location).Path | Should -Be $originalLocation
            $ErrorActionPreference | Should -Be $originalPreference
            (Import-PowerShellDataFile (Join-Path $script:publishRoot 'alm-config.psd1')).solutions[0].name | Should -Be Example
            Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'commit' -and $args -contains '-m' -and $args -contains 'Setup' }
        }

        It 'seeds the default branch when a new repository is published to another branch' -Skip:($Provider -ne 'Azure DevOps') {
            $script:publishTargetExists = $false
            $script:publishDefaultExists = $false
            $script:publishHeadExists = $false
            $result = & $script:publicationHelper @script:publicationParameters
            $result.HasChanges | Should -BeTrue
            Should -Invoke git -Times 1 -Exactly -ParameterFilter {
                $args -contains 'push' -and $args -contains 'HEAD:refs/heads/main'
            }
        }

        It 'keeps an existing default branch untouched' -Skip:($Provider -ne 'Azure DevOps') {
            $script:publishTargetExists = $false
            $script:publishDefaultExists = $true
            $script:publishHeadExists = $true
            $result = & $script:publicationHelper @script:publicationParameters
            $result.HasChanges | Should -BeTrue
            Should -Invoke git -Times 0 -Exactly -ParameterFilter {
                $args -contains 'push' -and $args -contains 'HEAD:refs/heads/main'
            }
        }

        It 'ensures an unchanged branch exists without committing or opening a PR' {
            $script:publishHasChanges = $false
            $result = & $script:publicationHelper @script:publicationParameters
            $result.HasChanges | Should -BeFalse
            $result.PullRequestUrl | Should -BeNullOrEmpty
            Should -Invoke git -Times 0 -Exactly -ParameterFilter { $args -contains 'commit' }
            Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'push' }
            if ($Provider -eq 'GitHub') { Should -Invoke gh -Times 0 -Exactly }
            else { Should -Invoke New-AzDoPullRequest -Times 0 -Exactly }
        }

        It 'restores location and preference after a failed <Command>' -ForEach @(
            @{ Command = 'fetch' }
            @{ Command = 'checkout' }
            @{ Command = 'add' }
            @{ Command = 'commit' }
            @{ Command = 'push' }
        ) {
            $script:publishFailureCommand = $Command
            $originalLocation = (Get-Location).Path
            $originalPreference = $ErrorActionPreference
            { & $script:publicationHelper @script:publicationParameters } | Should -Throw
            (Get-Location).Path | Should -Be $originalLocation
            $ErrorActionPreference | Should -Be $originalPreference
        }

        It 'updates an existing GitHub pull request rather than creating another' -Skip:($Provider -ne 'GitHub') {
            $script:publishPlan.Mode = 'PullRequest'
            $script:publishExistingPr = $true
            $result = & $script:publicationHelper @script:publicationParameters
            $result.PullRequestUrl | Should -Be 'https://example.invalid/pr/7'
            Should -Invoke gh -Times 1 -Exactly -ParameterFilter { $args -contains 'edit' }
            Should -Invoke gh -Times 0 -Exactly -ParameterFilter { $args -contains 'create' }
        }

        It 'continues a previously pushed Azure DevOps pull-request branch without resetting its history' -Skip:($Provider -ne 'Azure DevOps') {
            $script:publishPlan.Mode = 'PullRequest'
            $script:publishPlan.BranchName = 'setup/release'
            $script:publishPullRequestBranchExists = $true
            $script:publishHasChanges = $false

            $result = & $script:publicationHelper @script:publicationParameters

            $result.HasChanges | Should -BeFalse
            Should -Invoke git -Times 1 -Exactly -ParameterFilter {
                $args -contains 'checkout' -and
                $args -contains '-B' -and
                $args -contains 'setup/release' -and
                $args -contains 'origin/setup/release'
            }
            Should -Invoke New-AzDoPullRequest -Times 0 -Exactly
        }

        It 'uses the Azure DevOps API URL when a pull-request response has no web link' -Skip:($Provider -ne 'Azure DevOps') {
            $script:publishPlan.Mode = 'PullRequest'
            $script:publishPlan.BranchName = 'setup/release'
            Mock New-AzDoPullRequest { [pscustomobject]@{ url = 'https://example.invalid/_apis/pullRequests/7' } }

            $result = & $script:publicationHelper @script:publicationParameters

            $result.PullRequestUrl | Should -Be 'https://example.invalid/_apis/pullRequests/7'
        }
    }
}

Describe 'Azure DevOps shared repository full setup Apply timing' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-azdo.ps1'
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        $script:setupUpdateState = [ordered]@{
            Repository = [pscustomobject]@{ Id = 'shared-id'; Name = 'shared'; remoteUrl = 'https://example.invalid/shared' }
            Name = 'shared'
            Id = 'shared-id'
            Ref = 'main'
            Reference = 'stable'
            CopyRoot = $null
            ClonePath = $null
            UsesLocalCopyRoot = $false
            UpdateKind = 'FastForward'
            PendingUpdate = $true
            UpdateStatus = "Fast-forward from 'stable' is available."
            UpdateStrategy = 'FastForward'
            CanFastForward = $true
            IsAhead = $false
            CreatedDuringSetup = $false
            VersionUpdatedDuringSetup = $false
            CreateBackupBeforeUpdate = $false
            BackupChoiceConfirmed = $false
            BackupBranchCreatedDuringSetup = $false
            BackupBranchName = ''
            BackupSourceBranch = ''
        }
        $script:setupUpdateAssessment = [pscustomobject]@{
            UpdateKind = 'FastForward'
            UpdateStatus = "Fast-forward from 'stable' is available."
            PendingUpdate = $true
            CanFastForward = $true
            IsAhead = $false
            MatchesCanonicalUpstreamDefault = $false
            Changed = $false
        }
        Mock Write-Section {}
        Mock Invoke-WithSpectreStatus { param($Status, $ScriptBlock, [switch]$CaptureOutputInPanel) $null = @($Status, $CaptureOutputInPanel); & $ScriptBlock }
        Mock Invoke-WithErrorHandling { param($OperationName, $StatusMessage, $ScriptBlock, [switch]$CaptureOutputInPanel) $null = @($OperationName, $StatusMessage, $CaptureOutputInPanel); & $ScriptBlock }
        Mock Get-AzDoSharedRepositoryUpdateState { $script:setupUpdateAssessment }
        Mock Invoke-AzDoSharedRepositorySync {
            param($ProjectName, $RepositoryId, $RepositoryName, $RepositoryRemoteUrl, $UpstreamGitSource, $Reference, $AccessToken, $UpdateStrategy, $PromptForStrategy, $CreateBackup)
            $null = @($ProjectName, $RepositoryId, $RepositoryName, $RepositoryRemoteUrl, $UpstreamGitSource, $Reference, $AccessToken, $PromptForStrategy, $UpdateStrategy)
            $backup = [bool]$CreateBackup
            [pscustomobject]@{
                UpdateKind = $script:setupUpdateAssessment.UpdateKind
                UpdateStatus = "Updated to '$Reference'."
                PendingUpdate = $false
                CanFastForward = $false
                IsAhead = $false
                Changed = $true
                BackupBranchCreated = $backup
                BackupBranchName = if ($backup) { 'alm4dataverse-setup-backup/main/test' } else { '' }
                BackupSourceBranch = if ($backup) { 'main' } else { '' }
            }
        }
    }

    It 'asks for the shared repository backup decision with Apply-time wording and defaults to No' {
        $script:capturedBackupPrompt = ''
        $script:capturedBackupGuidance = @()
        $script:capturedBackupDefaultNo = $false
        Mock Read-YesNo {
            $script:capturedBackupPrompt = [string]$Prompt
            $script:capturedBackupGuidance = @($PromptGuidanceLines)
            $script:capturedBackupDefaultNo = [bool]$DefaultNo
            $false
        }

        $result = Confirm-AzDoSharedRepositoryBackup `
            -RepositoryName shared `
            -DefaultBranch main `
            -UpdateStrategy Reset `
            -DocumentationRef stable

        $result | Should -BeFalse
        $script:capturedBackupPrompt | Should -Be "Create a backup branch before rewriting shared repository 'shared'?"
        $script:capturedBackupGuidance | Should -Contain "The backup will be created on 'shared' from branch 'main' when you apply changes."
        $script:capturedBackupGuidance | Should -Contain "It preserves only the shared repository's current history before the 'Reset' operation."
        $script:capturedBackupDefaultNo | Should -BeTrue
        Should -Invoke Read-YesNo -Times 1 -Exactly
    }

    It 'applies the selected update once during pre-apply and refreshes the local template source' {
        $localCopyRoot = Join-Path $TestDrive 'local-copy-to-your-repo'
        $previousClone = Join-Path $TestDrive 'previous-shared-clone'
        New-Item -ItemType Directory -Path $localCopyRoot, $previousClone -Force | Out-Null
        $state = [ordered]@{}
        foreach ($key in $script:setupUpdateState.Keys) { $state[$key] = $script:setupUpdateState[$key] }
        $state.CopyRoot = $localCopyRoot
        $state.ClonePath = $previousClone
        $state.UsesLocalCopyRoot = $true

        $result = Invoke-AzDoSharedRepositorySetupPreApply `
            -RepositoryState $state `
            -ProjectName project `
            -AccessToken fake-token `
            -SharedTemplateGitSource 'https://example.invalid/upstream' `
            -SharedTemplateRef stable `
            -UpstreamGitSource 'https://example.invalid/upstream'

        $result.Changed | Should -BeTrue
        $result.TemplateSourceRefreshed | Should -BeTrue
        Should -Invoke Get-AzDoSharedRepositoryUpdateState -Times 1 -Exactly
        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 1 -Exactly -ParameterFilter {
            $ProjectName -eq 'project' -and
            $RepositoryName -eq 'shared' -and
            $Reference -eq 'stable' -and
            $UpdateStrategy -eq 'FastForward' -and
            -not [bool]$CreateBackup
        }
        $state.PendingUpdate | Should -BeFalse
        $state.VersionUpdatedDuringSetup | Should -BeTrue
        $state.UpdateStrategy | Should -Be 'FastForward'
        $state.CopyRoot | Should -Be $localCopyRoot
        (Test-Path -LiteralPath $previousClone) | Should -BeFalse
    }

    It 'creates the confirmed backup branch during pre-apply before a rebase rewrite' {
        $script:setupUpdateAssessment.UpdateKind = 'Diverged'
        $script:setupUpdateAssessment.UpdateStatus = "Diverged from 'stable'; define an update strategy."
        $script:setupUpdateAssessment.CanFastForward = $false
        $localCopyRoot = Join-Path $TestDrive 'local-copy-to-your-repo'
        New-Item -ItemType Directory -Path $localCopyRoot -Force | Out-Null
        $state = [ordered]@{}
        foreach ($key in $script:setupUpdateState.Keys) { $state[$key] = $script:setupUpdateState[$key] }
        $state.CopyRoot = $localCopyRoot
        $state.UsesLocalCopyRoot = $true
        $state.UpdateKind = 'Diverged'
        $state.UpdateStatus = $script:setupUpdateAssessment.UpdateStatus
        $state.UpdateStrategy = 'Rebase'
        $state.CreateBackupBeforeUpdate = $true
        $state.BackupChoiceConfirmed = $true

        $result = Invoke-AzDoSharedRepositorySetupPreApply `
            -RepositoryState $state `
            -ProjectName project `
            -AccessToken fake-token `
            -SharedTemplateGitSource 'https://example.invalid/upstream' `
            -SharedTemplateRef stable `
            -UpstreamGitSource 'https://example.invalid/upstream'

        $result.Changed | Should -BeTrue
        $result.BackupBranchCreated | Should -BeTrue
        $result.BackupBranchName | Should -Be 'alm4dataverse-setup-backup/main/test'
        $result.TemplateSourceRefreshed | Should -BeTrue
        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 1 -Exactly -ParameterFilter {
            $UpdateStrategy -eq 'Rebase' -and [bool]$CreateBackup
        }
        $state.VersionUpdatedDuringSetup | Should -BeTrue
        $state.BackupBranchCreatedDuringSetup | Should -BeTrue
        $state.BackupBranchName | Should -Be 'alm4dataverse-setup-backup/main/test'
        $state.BackupSourceBranch | Should -Be 'main'
    }

    It 'runs a confirmed Rebase without a backup when the user chose No' {
        $script:setupUpdateAssessment.UpdateKind = 'Diverged'
        $script:setupUpdateAssessment.UpdateStatus = "Diverged from 'stable'; define an update strategy."
        $script:setupUpdateAssessment.CanFastForward = $false
        $localCopyRoot = Join-Path $TestDrive 'local-copy-to-your-repo'
        New-Item -ItemType Directory -Path $localCopyRoot -Force | Out-Null
        $state = [ordered]@{}
        foreach ($key in $script:setupUpdateState.Keys) { $state[$key] = $script:setupUpdateState[$key] }
        $state.CopyRoot = $localCopyRoot
        $state.UsesLocalCopyRoot = $true
        $state.UpdateKind = 'Diverged'
        $state.UpdateStrategy = 'Rebase'
        $state.CreateBackupBeforeUpdate = $false
        $state.BackupChoiceConfirmed = $true

        $result = Invoke-AzDoSharedRepositorySetupPreApply `
            -RepositoryState $state `
            -ProjectName project `
            -AccessToken fake-token `
            -SharedTemplateGitSource 'https://example.invalid/upstream' `
            -SharedTemplateRef stable `
            -UpstreamGitSource 'https://example.invalid/upstream'

        $result.Changed | Should -BeTrue
        $result.BackupBranchCreated | Should -BeFalse
        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 1 -Exactly -ParameterFilter {
            $UpdateStrategy -eq 'Rebase' -and -not [bool]$CreateBackup
        }
    }

    It 'refuses to run <Strategy> without a confirmed backup decision' -ForEach @(
        @{ Strategy = 'Rebase' }
        @{ Strategy = 'Reset' }
    ) {
        $script:setupUpdateAssessment.UpdateKind = 'Diverged'
        $script:setupUpdateAssessment.UpdateStatus = "Diverged from 'stable'; define an update strategy."
        $script:setupUpdateAssessment.CanFastForward = $false
        $state = [ordered]@{}
        foreach ($key in $script:setupUpdateState.Keys) { $state[$key] = $script:setupUpdateState[$key] }
        $state.UpdateKind = 'Diverged'
        $state.UpdateStrategy = $Strategy
        $state.CreateBackupBeforeUpdate = $false
        $state.BackupChoiceConfirmed = $false

        {
            Invoke-AzDoSharedRepositorySetupUpdate `
                -RepositoryState $state `
                -ProjectName project `
                -AccessToken fake-token `
                -UpstreamGitSource 'https://example.invalid/upstream' `
                -Reference stable `
                -UpdateStrategy $Strategy
        } | Should -Throw '*backup decision must be confirmed*'

        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 0 -Exactly
        $state.PendingUpdate | Should -BeTrue
    }

    It 'rejects a stale strategy after re-assessment during Apply' {
        $script:setupUpdateAssessment.UpdateKind = 'Diverged'
        $script:setupUpdateAssessment.UpdateStatus = "Diverged from 'stable'; define an update strategy."
        $script:setupUpdateAssessment.CanFastForward = $false

        {
            Invoke-AzDoSharedRepositorySetupUpdate `
                -RepositoryState $script:setupUpdateState `
                -ProjectName project `
                -AccessToken fake-token `
                -UpstreamGitSource 'https://example.invalid/upstream' `
                -Reference stable `
                -UpdateStrategy FastForward
        } | Should -Throw '*Fast-forward is no longer available*'

        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 0 -Exactly
        $script:setupUpdateState.PendingUpdate | Should -BeTrue
    }

    It 'treats a repository that no longer needs an update as a no-op and still refreshes templates' {
        $script:setupUpdateAssessment.UpdateKind = 'UpToDate'
        $script:setupUpdateAssessment.UpdateStatus = "Already up to date with 'stable'."
        $script:setupUpdateAssessment.PendingUpdate = $false
        $script:setupUpdateAssessment.CanFastForward = $false

        $result = Invoke-AzDoSharedRepositorySetupUpdate `
            -RepositoryState $script:setupUpdateState `
            -ProjectName project `
            -AccessToken fake-token `
            -UpstreamGitSource 'https://example.invalid/upstream' `
            -Reference stable `
            -UpdateStrategy FastForward

        $result.Changed | Should -BeFalse
        $result.PendingUpdate | Should -BeFalse
        $result.UpdateStrategy | Should -Be 'None'
        $result.RefreshTemplateSource | Should -BeTrue
        $script:setupUpdateState.PendingUpdate | Should -BeFalse
        $script:setupUpdateState.UpdateKind | Should -Be 'UpToDate'
        $script:setupUpdateState.UpdateStrategy | Should -Be 'None'
        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 0 -Exactly
    }

    It 'fails the Apply update when re-assessment reports an error' {
        $script:setupUpdateAssessment = [pscustomobject]@{
            UpdateKind = 'Error'
            UpdateStatus = 'Check failed: service unavailable'
            PendingUpdate = $false
            CanFastForward = $false
            IsAhead = $false
            Changed = $false
        }

        {
            Invoke-AzDoSharedRepositorySetupUpdate `
                -RepositoryState $script:setupUpdateState `
                -ProjectName project `
                -AccessToken fake-token `
                -UpstreamGitSource 'https://example.invalid/upstream' `
                -Reference stable `
                -UpdateStrategy FastForward
        } | Should -Throw '*service unavailable*'

        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 0 -Exactly
        $script:setupUpdateState.PendingUpdate | Should -BeTrue
    }

    It 'does not check or change the shared repository when ShouldProcess declines the update' {
        $result = Invoke-AzDoSharedRepositorySetupUpdate `
            -RepositoryState $script:setupUpdateState `
            -ProjectName project `
            -AccessToken fake-token `
            -UpstreamGitSource 'https://example.invalid/upstream' `
            -Reference stable `
            -UpdateStrategy FastForward `
            -WhatIf

        $result.Skipped | Should -BeTrue
        $result.Changed | Should -BeFalse
        $result.PendingUpdate | Should -BeTrue
        Should -Invoke Get-AzDoSharedRepositoryUpdateState -Times 0 -Exactly
        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 0 -Exactly
    }

    It 'does not check or change the shared repository for LeaveUnchanged in pre-apply' {
        $script:setupUpdateState.UpdateStrategy = 'LeaveUnchanged'

        $result = Invoke-AzDoSharedRepositorySetupPreApply `
            -RepositoryState $script:setupUpdateState `
            -ProjectName project `
            -AccessToken fake-token `
            -SharedTemplateGitSource 'https://example.invalid/upstream' `
            -SharedTemplateRef stable `
            -UpstreamGitSource 'https://example.invalid/upstream'

        $result.Changed | Should -BeFalse
        $result.TemplateSourceRefreshed | Should -BeFalse
        $script:setupUpdateState.UpdateStrategy | Should -Be 'LeaveUnchanged'
        Should -Invoke Get-AzDoSharedRepositoryUpdateState -Times 0 -Exactly
        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 0 -Exactly
    }

    It 'propagates a sync failure from pre-apply without refreshing the template source' {
        $localCopyRoot = Join-Path $TestDrive 'local-copy-to-your-repo'
        $previousClone = Join-Path $TestDrive 'previous-shared-clone'
        New-Item -ItemType Directory -Path $localCopyRoot, $previousClone -Force | Out-Null
        $state = [ordered]@{}
        foreach ($key in $script:setupUpdateState.Keys) { $state[$key] = $script:setupUpdateState[$key] }
        $state.CopyRoot = $localCopyRoot
        $state.ClonePath = $previousClone
        $state.UsesLocalCopyRoot = $true
        Mock Invoke-AzDoSharedRepositorySync { throw 'push rejected' }

        {
            Invoke-AzDoSharedRepositorySetupPreApply `
                -RepositoryState $state `
                -ProjectName project `
                -AccessToken fake-token `
                -SharedTemplateGitSource 'https://example.invalid/upstream' `
                -SharedTemplateRef stable `
                -UpstreamGitSource 'https://example.invalid/upstream'
        } | Should -Throw '*push rejected*'

        $state.PendingUpdate | Should -BeTrue
        $state.VersionUpdatedDuringSetup | Should -BeFalse
        $state.CopyRoot | Should -Be $localCopyRoot
        (Test-Path -LiteralPath $previousClone) | Should -BeTrue
    }

    It 'clones the updated shared repository as the Apply template source when no local scaffold is used' {
        $oldClone = Join-Path $TestDrive 'old-shared-clone'
        $oldCopyRoot = Join-Path $oldClone 'copy-to-your-repo'
        New-Item -ItemType Directory -Path $oldCopyRoot -Force | Out-Null
        $state = [ordered]@{}
        foreach ($key in $script:setupUpdateState.Keys) { $state[$key] = $script:setupUpdateState[$key] }
        $state.CopyRoot = $oldCopyRoot
        $state.ClonePath = $oldClone
        $state.UsesLocalCopyRoot = $false
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'clone') {
                $destination = [string]$args[-1]
                New-Item -ItemType Directory -Path (Join-Path $destination 'copy-to-your-repo') -Force | Out-Null
            }
            elseif ($args -contains 'for-each-ref') {
                'refs/remotes/origin/main'
            }
        }

        try {
            $result = Invoke-AzDoSharedRepositorySetupPreApply `
                -RepositoryState $state `
                -ProjectName project `
                -AccessToken fake-token `
                -SharedTemplateGitSource 'https://example.invalid/upstream' `
                -SharedTemplateRef stable `
                -UpstreamGitSource 'https://example.invalid/upstream'

            $result.TemplateSourceRefreshed | Should -BeTrue
            $state.ClonePath | Should -Match 'ALM4Dataverse-SharedRepo-'
            $state.CopyRoot | Should -Be (Join-Path $state.ClonePath 'copy-to-your-repo')
            (Test-Path -LiteralPath $state.CopyRoot -PathType Container) | Should -BeTrue
            (Test-Path -LiteralPath $oldClone) | Should -BeFalse
            Should -Invoke git -Times 1 -Exactly -ParameterFilter { $args -contains 'clone' }
        }
        finally {
            if ($state.ClonePath -and (Test-Path -LiteralPath $state.ClonePath)) {
                Remove-Item -LiteralPath $state.ClonePath -Recurse -Force
            }
        }
    }

    It 'keeps shared repository strategy selection free of sync calls and wires the Apply pre-step' {
        $tokens = $null
        $parseErrors = $null
        $entrypointAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'setup-azdo.ps1'), [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty
        $strategyStep = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.HashtableAst] -and
            $node.Extent.Text.Contains("Name = 'Define shared repository update strategy'")
        }, $true)
        $strategyStep | Should -Not -BeNullOrEmpty
        $strategyStep.Extent.Text | Should -Not -Match 'Invoke-AzDoSharedRepositorySync'
        $strategyStep.Extent.Text | Should -Match 'Confirm-AzDoSharedRepositoryBackup'
        $strategyStep.Extent.Text | Should -Match 'Apply changes'
        $strategyStep.Extent.Text | Should -Match 'CreateBackupBeforeUpdate'
        $strategyText = $strategyStep.Extent.Text
        $strategyText.IndexOf("`$script:sharedRepositoryState.UpdateStrategy = ''") |
            Should -BeGreaterThan -1
        $strategyText.IndexOf("`$script:sharedRepositoryState.UpdateStrategy = ''") |
            Should -BeLessThan $strategyText.IndexOf('& $refreshSharedRepositoryUpdateState')
        $strategyText.IndexOf('Confirm-AzDoSharedRepositoryBackup') |
            Should -BeLessThan $strategyText.IndexOf('$script:sharedRepositoryState.BackupChoiceConfirmed = $backupChoiceConfirmed')
        $preApplyCall = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Invoke-AzDoSharedRepositorySetupPreApply'
        }, $true)
        $preApplyCall | Should -Not -BeNullOrEmpty
        $wizardCall = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Invoke-AzDoBranchAwareSetup'
        }, $true)
        $wizardCall | Should -Not -BeNullOrEmpty
        $wizardCall.Extent.Text | Should -Match '-PreApplyAction\s+\$preApplyAction'
    }

    It 'restores pending plan state but keeps applied facts when template source refresh fails after a successful sync' {
        $localCopyRoot = Join-Path $TestDrive 'local-copy-to-your-repo'
        New-Item -ItemType Directory -Path $localCopyRoot -Force | Out-Null
        $state = [ordered]@{}
        foreach ($key in $script:setupUpdateState.Keys) { $state[$key] = $script:setupUpdateState[$key] }
        $state.CopyRoot = $localCopyRoot
        $state.UsesLocalCopyRoot = $true
        Mock Set-AzDoSharedRepositoryState { throw 'clone failed' }

        {
            Invoke-AzDoSharedRepositorySetupPreApply `
                -RepositoryState $state `
                -ProjectName project `
                -AccessToken fake-token `
                -SharedTemplateGitSource 'https://example.invalid/upstream' `
                -SharedTemplateRef stable `
                -UpstreamGitSource 'https://example.invalid/upstream'
        } | Should -Throw '*clone failed*'

        $state.PendingUpdate | Should -BeTrue
        $state.VersionUpdatedDuringSetup | Should -BeTrue
        $state.UpdateStrategy | Should -Be 'FastForward'
        $state.CopyRoot | Should -Be $localCopyRoot
    }

    It 'keeps a completed rebase and backup visible and does not repeat them when Apply is retried' {
        $script:setupUpdateAssessment.UpdateKind = 'Diverged'
        $script:setupUpdateAssessment.UpdateStatus = "Diverged from 'stable'; define an update strategy."
        $script:setupUpdateAssessment.CanFastForward = $false
        $localCopyRoot = Join-Path $TestDrive 'local-copy-to-your-repo'
        New-Item -ItemType Directory -Path $localCopyRoot -Force | Out-Null
        $state = [ordered]@{}
        foreach ($key in $script:setupUpdateState.Keys) { $state[$key] = $script:setupUpdateState[$key] }
        $state.CopyRoot = $localCopyRoot
        $state.UsesLocalCopyRoot = $true
        $state.UpdateKind = 'Diverged'
        $state.UpdateStatus = $script:setupUpdateAssessment.UpdateStatus
        $state.UpdateStrategy = 'Rebase'
        $state.CreateBackupBeforeUpdate = $true
        $state.BackupChoiceConfirmed = $true
        Mock Set-AzDoSharedRepositoryState { throw 'clone failed' }

        {
            Invoke-AzDoSharedRepositorySetupPreApply `
                -RepositoryState $state `
                -ProjectName project `
                -AccessToken fake-token `
                -SharedTemplateGitSource 'https://example.invalid/upstream' `
                -SharedTemplateRef stable `
                -UpstreamGitSource 'https://example.invalid/upstream'
        } | Should -Throw '*clone failed*'

        $state.VersionUpdatedDuringSetup | Should -BeTrue
        $state.BackupBranchCreatedDuringSetup | Should -BeTrue
        $state.BackupBranchName | Should -Be 'alm4dataverse-setup-backup/main/test'
        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 1 -Exactly

        # The retry re-assesses the repository. The history and backup already happened,
        # so the retry refreshes templates without creating a second backup branch.
        $script:setupUpdateAssessment.UpdateKind = 'UpToDate'
        $script:setupUpdateAssessment.UpdateStatus = "Already up to date with 'stable'."
        $script:setupUpdateAssessment.PendingUpdate = $false
        Mock Set-AzDoSharedRepositoryState {
            param($RepositoryState, $Initialization, $AccessToken, $UpstreamGitSource, $SharedSourceProvider, $SharedSourceRepository, $SharedSourceRef)
            $null = @($Initialization, $AccessToken, $UpstreamGitSource, $SharedSourceProvider, $SharedSourceRepository, $SharedSourceRef)
            $RepositoryState.CopyRoot = $localCopyRoot
        }

        $retryResult = Invoke-AzDoSharedRepositorySetupPreApply `
            -RepositoryState $state `
            -ProjectName project `
            -AccessToken fake-token `
            -SharedTemplateGitSource 'https://example.invalid/upstream' `
            -SharedTemplateRef stable `
            -UpstreamGitSource 'https://example.invalid/upstream'

        $retryResult.TemplateSourceRefreshed | Should -BeTrue
        $retryResult.Changed | Should -BeFalse
        $state.VersionUpdatedDuringSetup | Should -BeTrue
        $state.BackupBranchCreatedDuringSetup | Should -BeTrue
        $state.BackupBranchName | Should -Be 'alm4dataverse-setup-backup/main/test'
        Should -Invoke Invoke-AzDoSharedRepositorySync -Times 1 -Exactly
    }

    It 'keeps applied update facts across a refresh and clears them when the repository or target changes' {
        $state = [ordered]@{}
        foreach ($key in $script:setupUpdateState.Keys) { $state[$key] = $script:setupUpdateState[$key] }
        $state.VersionUpdatedDuringSetup = $true
        $state.BackupBranchCreatedDuringSetup = $true
        $state.BackupBranchName = 'alm4dataverse-setup-backup/main/test'
        $state.BackupSourceBranch = 'main'
        $state.AppliedUpdateRepositoryId = 'shared-id'
        $state.AppliedUpdateReference = 'stable'
        $state.AppliedUpdateStrategy = 'Rebase'

        (Update-AzDoSharedRepositoryAppliedUpdateState -RepositoryState $state -RepositoryId 'shared-id' -Reference 'stable') | Should -BeTrue
        $state.VersionUpdatedDuringSetup | Should -BeTrue
        $state.BackupBranchName | Should -Be 'alm4dataverse-setup-backup/main/test'

        Mock Get-AzDoSetupPipelineDefinitionPlan { [pscustomobject]@{ Changes = @(); Definitions = @([pscustomobject]@{ Id = 0; Name = 'BUILD' }) } }
        Mock Get-AzDoSetupPipelinePermissionChanges { @() }
        Mock Get-AzDoSetupBuildServicePermissionChange { $null }
        $changes = @(Get-AzDoSetupResourceChange `
                -BranchStates @() `
                -OrganizationName 'org' `
                -SelectedProject ([pscustomobject]@{ Name = 'project' }) `
                -MainRepo ([pscustomobject]@{ Name = 'main' }) `
                -SharedRepositoryName 'shared' `
                -SharedRepositoryState $state)
        ($changes | Where-Object { $_.Resource -eq 'Shared repository history' }).Action | Should -Be 'Already applied'
        ($changes | Where-Object { $_.Resource -eq 'Shared repository backup branch' }).Target | Should -Be 'shared/alm4dataverse-setup-backup/main/test'

        (Update-AzDoSharedRepositoryAppliedUpdateState -RepositoryState $state -RepositoryId 'other-id' -Reference 'stable') | Should -BeFalse
        $state.VersionUpdatedDuringSetup | Should -BeFalse
        $state.BackupBranchCreatedDuringSetup | Should -BeFalse
        $state.BackupBranchName | Should -Be ''
        $state.AppliedUpdateReference | Should -Be ''

        $state.VersionUpdatedDuringSetup = $true
        $state.AppliedUpdateRepositoryId = 'shared-id'
        $state.AppliedUpdateReference = 'stable'
        (Update-AzDoSharedRepositoryAppliedUpdateState -RepositoryState $state -RepositoryId 'shared-id' -Reference 'v1.53.0') | Should -BeFalse
        $state.VersionUpdatedDuringSetup | Should -BeFalse
        $state.AppliedUpdateReference | Should -Be ''

        $state.VersionUpdatedDuringSetup = $true
        $state.BackupBranchCreatedDuringSetup = $true
        $state.BackupBranchName = 'alm4dataverse-setup-backup/main/test'
        $state.AppliedUpdateRepositoryId = 'shared-id'
        $state.AppliedUpdateReference = 'stable'
        (Update-AzDoSharedRepositoryAppliedUpdateState -RepositoryState $state -RepositoryId 'shared-id' -Reference 'stable' -Clear) | Should -BeFalse
        $state.VersionUpdatedDuringSetup | Should -BeFalse
        $state.BackupBranchCreatedDuringSetup | Should -BeFalse
        $state.BackupBranchName | Should -Be ''
    }

    It 'shows the currently selected shared repository name in the Azure DevOps completion summary' {
        $tokens = $null
        $parseErrors = $null
        $entrypointAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'setup-azdo.ps1'), [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty
        $completionCall = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq 'Show-SetupCompletionScreen' -and
            $node.Extent.Text.Contains('Azure DevOps setup completed successfully!')
        }, $true)
        $completionCall | Should -Not -BeNullOrEmpty
        $completionText = $completionCall.Extent.Text
        $completionText | Should -Match "'Shared repository'\s*=\s*\$\(if"
        $completionText | Should -Match 'sharedRepositoryState\.Name'
        $completionText | Should -Match '\$sharedRepoName'
    }

    It 'clears GitHub strategy state before prompting and guards unconfirmed backup choices' {
        $tokens = $null
        $parseErrors = $null
        $githubAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'setup-github.ps1'), [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty
        $strategyStep = $githubAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.HashtableAst] -and
            $node.Extent.Text.Contains("Name = 'Define shared repository update strategy'")
        }, $true)
        $strategyStep | Should -Not -BeNullOrEmpty
        $strategyText = $strategyStep.Extent.Text
        $strategyText.IndexOf("`$script:sharedWorkflowRepositoryState.UpdateStrategy = ''") |
            Should -BeGreaterThan -1
        $strategyText.IndexOf("`$script:sharedWorkflowRepositoryState.UpdateStrategy = ''") |
            Should -BeLessThan $strategyText.IndexOf('& $refreshSharedWorkflowRepositoryUpdateState')
        $strategyText.IndexOf('Confirm-GitHubSharedWorkflowBackup') |
            Should -BeLessThan $strategyText.IndexOf('$script:sharedWorkflowRepositoryState.UpdateStrategy = $selectedStrategy')
        $preApplyAction = $githubAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
            $node.Extent.Text.StartsWith('$preApplyAction = {')
        }, $true)
        $preApplyAction | Should -Not -BeNullOrEmpty
        $preApplyAction.Extent.Text | Should -Match 'BackupChoiceConfirmed'
    }

    It 'guards shared-repository-only backup decisions on both providers' {
        $azdoSource = Get-Content -LiteralPath (Join-Path $repoRoot 'setup/azdo/repository-selection-and-import.ps1') -Raw
        $githubSource = Get-Content -LiteralPath (Join-Path $repoRoot 'setup/github/shared-workflow-repository.ps1') -Raw

        foreach ($source in @($azdoSource, $githubSource)) {
            $source | Should -Match 'BackupChoiceConfirmed = \$false'
            $source | Should -Match 'if \(\$shouldUpdate -and \$strategy -in @\(''Rebase'', ''Reset''\) -and -not \[bool\]\$state\.BackupChoiceConfirmed\)'
            $source | Should -Match 'A backup decision must be confirmed before rewriting shared repository'
        }
        $azdoConfirmIndex = $azdoSource.LastIndexOf('$createBackup = Confirm-AzDoSharedRepositoryBackup')
        $azdoAssignIndex = $azdoSource.LastIndexOf('$state.UpdateStrategy = $selectedStrategy')
        $azdoConfirmIndex | Should -BeGreaterThan -1
        $azdoAssignIndex | Should -BeGreaterThan $azdoConfirmIndex
        $githubConfirmIndex = $githubSource.LastIndexOf('$createBackup = Confirm-GitHubSharedWorkflowBackup')
        $githubAssignIndex = $githubSource.LastIndexOf('$state.UpdateStrategy = $selectedStrategy')
        $githubConfirmIndex | Should -BeGreaterThan -1
        $githubAssignIndex | Should -BeGreaterThan $githubConfirmIndex
    }
}

Describe 'GitHub empty shared repository detection' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        $script:savedEmptyRepoExitCode = Get-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
        $global:LASTEXITCODE = 0
        $script:emptyRepoNativeGitPath = (Get-Command git -CommandType Application | Select-Object -First 1).Source
        Mock git {
            $gitOutput = & $script:emptyRepoNativeGitPath @args 2>&1
            $gitExitCode = $LASTEXITCODE
            $global:LASTEXITCODE = $gitExitCode
            $gitOutput
        }
        Mock gh {
            $cloneOutput = & $script:emptyRepoNativeGitPath clone $script:emptyRepoRemote ([string]$args[-1]) 2>&1
            $cloneExitCode = $LASTEXITCODE
            $global:LASTEXITCODE = $cloneExitCode
            if ($cloneExitCode -ne 0) {
                throw "Failed to clone the local empty repository: $cloneOutput"
            }
            $cloneOutput
        }
        Mock Resolve-UpstreamGitRemoteSource { '' }
    }

    AfterEach {
        if ($script:savedEmptyRepoExitCode) { $global:LASTEXITCODE = $script:savedEmptyRepoExitCode.Value }
        else { Remove-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue }
    }

    It 'detects an empty GitHub shared repository before selecting a default branch' {
        $script:emptyRepoRemote = Join-Path $TestDrive 'empty-shared.git'
        $script:emptyRepoUpstream = Join-Path $TestDrive 'upstream'
        $workRoot = Join-Path $TestDrive 'shared-work'
        & $script:emptyRepoNativeGitPath init --bare --initial-branch=main $script:emptyRepoRemote | Out-Null
        & $script:emptyRepoNativeGitPath init --initial-branch=stable $script:emptyRepoUpstream | Out-Null
        & $script:emptyRepoNativeGitPath -C $script:emptyRepoUpstream config user.name 'ALM4Dataverse E2E'
        & $script:emptyRepoNativeGitPath -C $script:emptyRepoUpstream config user.email 'e2e@example.invalid'
        Set-Content -LiteralPath (Join-Path $script:emptyRepoUpstream 'template.txt') -Value 'shared workflow template' -NoNewline
        & $script:emptyRepoNativeGitPath -C $script:emptyRepoUpstream add template.txt
        & $script:emptyRepoNativeGitPath -C $script:emptyRepoUpstream commit -m 'Add shared workflow template' | Out-Null

        $result = Get-GitHubForkSyncState `
            -ForkFullName owner/shared `
            -WorkRoot $workRoot `
            -UpstreamGitSource $script:emptyRepoUpstream `
            -UpstreamFullName owner/upstream `
            -Reference stable `
            -DefaultBranch main

        $result.IsEmpty | Should -BeTrue
        $result.UpstreamRef | Should -Be 'upstream/stable'
        $result.LocalHash | Should -Be ''
        Should -Invoke gh -Times 1 -Exactly
    }
}

Describe 'Shared repository upstream ref resolution' {
    BeforeAll {
        foreach ($entryPoint in @('setup-github.ps1', 'setup-azdo.ps1')) {
            $providerAst = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint $entryPoint
            foreach ($definition in $providerAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
                Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
            }
        }
    }

    BeforeEach {
        $script:savedRefResolutionExitCode = Get-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
        $global:LASTEXITCODE = 0
        $script:refNativeGit = (Get-Command git -CommandType Application | Select-Object -First 1).Source
        $script:refRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $script:refRoot -Force
        $script:refUpstream = Join-Path $script:refRoot 'upstream'
        $script:refSharedBare = Join-Path $script:refRoot 'shared.git'

        & $script:refNativeGit init --quiet --initial-branch=main $script:refUpstream | Out-Null
        & $script:refNativeGit -C $script:refUpstream config user.name 'Fixture'
        & $script:refNativeGit -C $script:refUpstream config user.email 'fixture@example.invalid'
        & $script:refNativeGit -C $script:refUpstream config commit.gpgsign false
        Set-Content -LiteralPath (Join-Path $script:refUpstream 'template.txt') -Value 'one' -NoNewline
        & $script:refNativeGit -C $script:refUpstream add template.txt | Out-Null
        & $script:refNativeGit -C $script:refUpstream commit --quiet -m 'one' | Out-Null
        & $script:refNativeGit init --bare --quiet --initial-branch=main $script:refSharedBare | Out-Null
        & $script:refNativeGit -C $script:refUpstream push --quiet $script:refSharedBare main | Out-Null

        Mock git {
            $gitOutput = & $script:refNativeGit @args 2>&1
            $gitExitCode = $LASTEXITCODE
            $global:LASTEXITCODE = $gitExitCode
            $gitOutput
        }
        Mock gh {
            $cloneOutput = & $script:refNativeGit clone $script:refSharedBare ([string]$args[-1]) 2>&1
            $cloneExitCode = $LASTEXITCODE
            $global:LASTEXITCODE = $cloneExitCode
            if ($cloneExitCode -ne 0) {
                throw "Failed to clone the fixture shared repository: $cloneOutput"
            }
            $cloneOutput
        }
        # Keep the comparison against the local upstream fixture only.
        Mock Resolve-UpstreamGitRemoteSource { '' }
    }

    AfterEach {
        if ($script:savedRefResolutionExitCode) { $global:LASTEXITCODE = $script:savedRefResolutionExitCode.Value }
        else { Remove-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue }
    }

    It 'compares an annotated upstream tag by its commit for GitHub' {
        & $script:refNativeGit -C $script:refUpstream tag -a 'v1.2.3' -m 'Release v1.2.3' | Out-Null
        $workRoot = Join-Path $script:refRoot 'github-work'

        $sync = Get-GitHubForkSyncState `
            -ForkFullName owner/shared `
            -WorkRoot $workRoot `
            -UpstreamGitSource $script:refUpstream `
            -UpstreamFullName owner/upstream `
            -Reference 'v1.2.3' `
            -DefaultBranch main
        $sync.LocalHash | Should -Be $sync.UpstreamHash

        $result = Invoke-GitHubSharedWorkflowRepositorySync `
            -RepositoryFullName owner/shared `
            -DefaultBranch main `
            -WorkRoot $workRoot `
            -UpstreamFullName owner/upstream `
            -UpstreamGitSource $script:refUpstream `
            -Reference 'v1.2.3' `
            -UpdateStrategy Reset
        $result.UpdateKind | Should -Be 'UpToDate'
        $result.Changed | Should -BeFalse
        Should -Invoke git -Times 0 -Exactly -ParameterFilter { $args -contains 'reset' -or $args -contains 'push' }
    }

    It 'compares an annotated upstream tag by its commit for Azure DevOps' {
        & $script:refNativeGit -C $script:refUpstream tag -a 'v1.2.3' -m 'Release v1.2.3' | Out-Null
        Mock Test-AzDoGitRepositoryCommit { $true }
        Mock Invoke-WithSpectreStatus { param($Status, $ScriptBlock) $null = $Status; & $ScriptBlock }
        Mock Invoke-WithErrorHandling { param($OperationName, $StatusMessage, $ScriptBlock, [switch]$CaptureOutputInPanel) $null = @($OperationName, $StatusMessage, $CaptureOutputInPanel); & $ScriptBlock }

        $result = Invoke-AzDoSharedRepositorySync `
            -ProjectName project `
            -RepositoryId shared-id `
            -RepositoryName shared `
            -RepositoryRemoteUrl $script:refSharedBare `
            -UpstreamGitSource $script:refUpstream `
            -Reference 'v1.2.3' `
            -AccessToken fake-token `
            -UpdateStrategy Reset
        $result.UpdateKind | Should -Be 'UpToDate'
        $result.Changed | Should -BeFalse
        Should -Invoke git -Times 0 -Exactly -ParameterFilter { $args -contains 'reset' -or $args -contains 'push' }
    }

    It 'resolves a full commit SHA upstream ref for GitHub' {
        Set-Content -LiteralPath (Join-Path $script:refUpstream 'template.txt') -Value 'two' -NoNewline
        & $script:refNativeGit -C $script:refUpstream add template.txt | Out-Null
        & $script:refNativeGit -C $script:refUpstream commit --quiet -m 'two' | Out-Null
        $secondCommit = (& $script:refNativeGit -C $script:refUpstream rev-parse HEAD).Trim()
        & $script:refNativeGit -C $script:refUpstream push --quiet $script:refSharedBare main | Out-Null

        $result = Invoke-GitHubSharedWorkflowRepositorySync `
            -RepositoryFullName owner/shared `
            -DefaultBranch main `
            -WorkRoot (Join-Path $script:refRoot 'github-sha-work') `
            -UpstreamFullName owner/upstream `
            -UpstreamGitSource $script:refUpstream `
            -Reference $secondCommit `
            -UpdateStrategy Reset
        $result.UpdateKind | Should -Be 'UpToDate'
        $result.Changed | Should -BeFalse
        Should -Invoke git -Times 0 -Exactly -ParameterFilter { $args -contains 'reset' -or $args -contains 'push' }
    }

    It 'resolves a full commit SHA upstream ref for Azure DevOps' {
        Set-Content -LiteralPath (Join-Path $script:refUpstream 'template.txt') -Value 'two' -NoNewline
        & $script:refNativeGit -C $script:refUpstream add template.txt | Out-Null
        & $script:refNativeGit -C $script:refUpstream commit --quiet -m 'two' | Out-Null
        $secondCommit = (& $script:refNativeGit -C $script:refUpstream rev-parse HEAD).Trim()
        & $script:refNativeGit -C $script:refUpstream push --quiet $script:refSharedBare main | Out-Null
        Mock Test-AzDoGitRepositoryCommit { $true }
        Mock Invoke-WithSpectreStatus { param($Status, $ScriptBlock) $null = $Status; & $ScriptBlock }
        Mock Invoke-WithErrorHandling { param($OperationName, $StatusMessage, $ScriptBlock, [switch]$CaptureOutputInPanel) $null = @($OperationName, $StatusMessage, $CaptureOutputInPanel); & $ScriptBlock }

        $result = Invoke-AzDoSharedRepositorySync `
            -ProjectName project `
            -RepositoryId shared-id `
            -RepositoryName shared `
            -RepositoryRemoteUrl $script:refSharedBare `
            -UpstreamGitSource $script:refUpstream `
            -Reference $secondCommit `
            -AccessToken fake-token `
            -UpdateStrategy Reset
        $result.UpdateKind | Should -Be 'UpToDate'
        $result.Changed | Should -BeFalse
        Should -Invoke git -Times 0 -Exactly -ParameterFilter { $args -contains 'reset' -or $args -contains 'push' }
    }
}

Describe 'Repository configuration and synchronization in <Provider>' -ForEach @(
    @{ Provider = 'GitHub'; Source = 'setup-github.ps1' }
    @{ Provider = 'Azure DevOps'; Source = 'setup-azdo.ps1' }
) {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint $Source
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        $script:discoveryExitCode = Get-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
        $global:LASTEXITCODE = 0
        $script:discoveryRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item (Join-Path $script:discoveryRoot '.github/workflows') -ItemType Directory -Force | Out-Null
        New-Item (Join-Path $script:discoveryRoot 'pipelines') -ItemType Directory -Force | Out-Null
        Set-Content (Join-Path $script:discoveryRoot '.github/workflows/BUILD.yml') 'uses: owner/shared/.github/actions/build@stable'
        Set-Content (Join-Path $script:discoveryRoot '.github/workflows/DEPLOY-release.yml') "environment-name: 'WorkflowValue'"
        Set-Content (Join-Path $script:discoveryRoot 'pipelines/BUILD.yml') "buildEnvironmentName: PipelineValue"
        Set-Content (Join-Path $script:discoveryRoot 'pipelines/DEPLOY-release.yml') "environmentName: PipelineValue"
        $script:discoveryEmpty = $false
        $script:discoveryNoCommit = $false
        $script:syncFastForward = $false
        $script:syncAhead = $false
        $script:syncFailure = ''
        $script:discoveryAlmConfig = '@{ solutionCheck = @{ enabled = $true }; branches = @{} }'
        Mock git {
            $global:LASTEXITCODE = 0
            if ($script:syncFailure -and $args -contains $script:syncFailure) { $global:LASTEXITCODE = 1; 'Simulated native failure'; return }
            if ($args -contains 'for-each-ref') { if (-not $script:discoveryEmpty) { 'origin/main'; 'origin/release'; 'origin/HEAD' } }
            elseif ($args -contains 'ls-tree') {
                if ($Provider -eq 'GitHub') { '.github/workflows/BUILD.yml'; '.github/workflows/DEPLOY-main.yml'; '.github/workflows/DEPLOY-release.yml' }
                else { 'pipelines/BUILD.yml'; 'pipelines/DEPLOY-main.yml'; 'pipelines/DEPLOY-release.yml' }
            }
            elseif ($args -contains 'show') {
                if ($args[-1] -like '*alm-config.psd1') { $script:discoveryAlmConfig }
                elseif ($Provider -eq 'GitHub') { "environment-name: 'TEST'`nenvironment-name: 'Missing'" }
                else { "environmentName: 'TEST'`nenvironmentName: 'Missing'`nbuildEnvironmentName: 'Build'" }
            }
            elseif ($args -contains 'ls-remote') { 'bbbb refs/heads/stable' }
            elseif ($args -contains 'rev-parse') {
                if ($args -contains '--is-inside-work-tree') { 'true' }
                elseif ($args[-1] -eq 'HEAD' -and $script:discoveryNoCommit) { $global:LASTEXITCODE = 128 }
                elseif ($args[-1] -eq 'HEAD') { 'aaaa' }
                else { 'bbbb' }
            }
            elseif ($args -contains 'merge-base') {
                $ancestor = if ($args[-2] -eq 'HEAD') { $script:syncFastForward } else { $script:syncAhead }
                if (-not $ancestor) { $global:LASTEXITCODE = 1 }
            }
            elseif ($args[-1] -eq 'remote') { 'upstream-github' }
        }
        Mock Get-GitRepoFileContentFromRemoteBranch {
            if ($RelativePath -ne 'alm-config.psd1') {
                throw "Setup state must not read caller file '$RelativePath'."
            }
            $script:discoveryAlmConfig
        }
        Mock gh {
            $global:LASTEXITCODE = 0
            if ($script:syncFailure -eq 'clone') { $global:LASTEXITCODE = 1; 'Simulated clone failure' }
        }
        if ($Provider -eq 'GitHub') {
            Mock Resolve-GitTargetRefFromRemote { 'upstream/stable' }
            Mock Get-GitHubExistingEnvironmentState {
                if ($EnvironmentName -eq 'Missing') { return $null }
                [pscustomobject]@{ ShortName = $EnvironmentName; FriendlyName = $EnvironmentName; Url = 'https://test.example.com'; Credentials = $null; ServiceAccountUPN = 'service@example.com'; StorageScope = 'Environment' }
            }
        }
        else {
            Mock Get-VSTeamBuildDefinition { if (-not $script:discoveryEmpty) { [pscustomobject]@{ name = 'DEPLOY-release'; process = $null } } }
            Mock Get-AzDoExistingEnvironmentState {
                if ($EnvironmentName -eq 'Missing') { return $null }
                [pscustomobject]@{ ShortName = $EnvironmentName; FriendlyName = $EnvironmentName; Url = 'https://test.example.com'; Credentials = $null; ServiceAccountUPN = 'service@example.com' }
            }
        }
    }

    AfterEach {
        if ($script:discoveryExitCode) { $global:LASTEXITCODE = $script:discoveryExitCode.Value }
        else { Remove-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue }
    }

    It 'ignores deploy definitions that belong to another repository' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Get-VSTeamBuildDefinition {
            [pscustomobject]@{ name = 'DEPLOY-other'; process = $null; repository = [pscustomobject]@{ id = 'other-id' } }
            [pscustomobject]@{ name = 'DEPLOY-release'; process = $null; repository = [pscustomobject]@{ id = 'repo-id' } }
        }

        Get-AzDoRegisteredDeployPipelineBranch -ProjectName project -RepositoryId repo-id |
            Should -Be @('release')
    }

    It 'uses branch settings only from alm-config.psd1' {
        $providerName = if ($Provider -eq 'GitHub') { 'GitHub' } else { 'azDO' }
        $script:discoveryAlmConfig = "@{ provider = '$providerName'; repository = 'owner/shared'; ref = 'stable'; branches = @{ main = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @('Configured'); scheduledAnalysisEnvironments = @('Configured'); buildValidation = @{ environmentName = 'ConfiguredBuild'; baselineRelease = '1.2.3' } } } }"

        if ($Provider -eq 'GitHub') {
            $result = Get-GitHubRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -RepoOwner owner -RepoName repo -DefaultBranch main -SkipProviderState
            $result.DeploymentBranchMappings.BranchName | Should -Be @('main')
            $result.DeploymentBranchMappings[0].Environments.ShortName | Should -Be 'Configured'
            $result.DeploymentBranchMappings[0].Environments[0].ScheduledAnalysisEnabled | Should -BeTrue
            $result.SharedWorkflowRepository | Should -Be 'owner/shared'
            $result.SharedWorkflowReference | Should -Be 'stable'
            $initialMapping = @(Get-GitHubInitialBranchMapping -ExistingSetupState $result -DefaultBranch main)[0]
        }
        else {
            $result = Get-AzDoRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -ProjectName project -DefaultBranch main -SkipProviderState
            $result.BranchStates.BranchName | Should -Be @('main')
            $result.BranchStates[0].DeploymentEnvironments.ShortName | Should -Be 'Configured'
            $result.BranchStates[0].DeploymentEnvironments[0].ScheduledAnalysisEnabled | Should -BeTrue
            $initialMapping = @(Get-AzDoInitialBranchMapping -ExistingSetupState $result -DefaultBranch main)[0]
        }

        $result.BuildValidationEnvironmentName | Should -Be 'ConfiguredBuild'
        $result.BuildValidationEnabled | Should -BeTrue
        $initialMapping.ExistingDevEnvironment.ShortName | Should -Be 'DEV'
        $initialMapping.BuildValidationBaselineRelease | Should -Be '1.2.3'
        Should -Invoke Get-GitRepoFileContentFromRemoteBranch -Times 1 -Exactly -ParameterFilter { $RelativePath -eq 'alm-config.psd1' }
    }

    It 'does not import branch settings from caller files when config is missing or empty' {
        $providerName = if ($Provider -eq 'GitHub') { 'GitHub' } else { 'azDO' }
        if ($Provider -eq 'GitHub') {
            $getSetupState = {
                Get-GitHubRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -RepoOwner owner -RepoName repo -DefaultBranch main -SkipProviderState
            }
            $getInitialMapping = {
                param($state)
                @(Get-GitHubInitialBranchMapping -ExistingSetupState $state -DefaultBranch main)[0]
            }
        }
        else {
            $getSetupState = {
                Get-AzDoRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -ProjectName project -DefaultBranch main -SkipProviderState
            }
            $getInitialMapping = {
                param($state)
                @(Get-AzDoInitialBranchMapping -ExistingSetupState $state -DefaultBranch main)[0]
            }
        }

        foreach ($configContent in @('', "@{ provider = '$providerName'; branches = @{} }")) {
            $script:discoveryAlmConfig = $configContent
            $result = & $getSetupState
            $result.BranchStates.Count | Should -Be 0
            $result.BuildValidationEnabled | Should -BeFalse
            $initialMapping = & $getInitialMapping $result
            $initialMapping.BranchName | Should -Be 'main'
            $initialMapping.Environments.Count | Should -Be 0
            $initialMapping.BuildValidationEnvironmentName | Should -BeNullOrEmpty
        }
        Should -Invoke Get-GitRepoFileContentFromRemoteBranch -Times 2 -Exactly -ParameterFilter { $RelativePath -eq 'alm-config.psd1' }
    }

    It 'keeps the service account business unit discovered from provider state' {
        $providerName = if ($Provider -eq 'GitHub') { 'GitHub' } else { 'azDO' }
        $script:discoveryAlmConfig = "@{ provider = '$providerName'; branches = @{ main = @{ deploymentEnvironments = @('Configured') } } }"
        if ($Provider -eq 'GitHub') {
            Mock Get-GitHubExistingEnvironmentState {
                [pscustomobject]@{
                    ShortName                  = $EnvironmentName
                    FriendlyName               = $EnvironmentName
                    Url                        = 'https://test.example.com'
                    Credentials                = $null
                    ServiceAccountUPN          = 'service@example.com'
                    ServiceAccountBusinessUnit = 'Contoso'
                    StorageScope               = 'Environment'
                }
            }
            $result = Get-GitHubRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -RepoOwner owner -RepoName repo -DefaultBranch main
            $environment = $result.DeploymentBranchMappings[0].Environments[0]
        }
        else {
            Mock Get-AzDoExistingEnvironmentState {
                [pscustomobject]@{
                    ShortName                  = $EnvironmentName
                    FriendlyName               = $EnvironmentName
                    Url                        = 'https://test.example.com'
                    Credentials                = $null
                    ServiceAccountUPN          = 'service@example.com'
                    ServiceAccountBusinessUnit = 'Contoso'
                }
            }
            $result = Get-AzDoRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -ProjectName project -DefaultBranch main
            $environment = $result.BranchStates[0].DeploymentEnvironments[0]
        }

        $environment.ServiceAccountBusinessUnit | Should -Be 'Contoso'
    }

    It 'does not seed a default branch for a new repository' {
        $state = [pscustomobject]@{
            DeploymentBranchMappings           = @()
            BranchStates                       = @()
            DeploymentEnvironments             = @()
            DevEnvironment                     = $null
            ExistingBuildValidationEnvironment = $null
            BuildValidationEnvironmentName     = ''
            BuildValidationEnabled             = $false
            ExistingConfiguration              = $null
        }

        $mappings = @(
            if ($Provider -eq 'GitHub') {
                Get-GitHubInitialBranchMapping -ExistingSetupState $state -DefaultBranch main -NewRepository
            }
            else {
                Get-AzDoInitialBranchMapping -ExistingSetupState $state -DefaultBranch main -NewRepository
            }
        )

        $mappings.Count | Should -Be 0
    }

    It 'converts legacy pipeline facts into branch settings when alm-config.psd1 has no branches' {
        Mock Get-GitRepoFileContentFromRemoteBranch {
            if ($RelativePath -eq 'alm-config.psd1') { return $script:discoveryAlmConfig }
            $key = "$Branch|$RelativePath"
            if ($script:legacyFiles.ContainsKey($key)) { return $script:legacyFiles[$key] }
            if ($script:legacyFiles.ContainsKey($RelativePath)) { return $script:legacyFiles[$RelativePath] }
            ''
        }
        if ($Provider -eq 'GitHub') {
            $script:legacyFiles = @{
                'main|.github/workflows/BUILD.yml'             = "uses: owner/shared/.github/actions/build@stable`nenvironment-name: 'Build-main'"
                'release|.github/workflows/BUILD.yml'          = 'uses: owner/shared/.github/actions/build@stable'
                '.github/workflows/DEPLOY-main.yml'            = "environment-name: 'TEST'`nenvironment-name: 'PROD'"
                '.github/workflows/DEPLOY-release.yml'         = "environment-name: 'UAT'"
            }
            $result = Get-GitHubRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -RepoOwner owner -RepoName repo -DefaultBranch main
            $result.SharedWorkflowRepository | Should -Be 'owner/shared'
            $result.SharedWorkflowReference | Should -Be 'stable'
            $releaseEnvironments = ($result.DeploymentBranchMappings | Where-Object BranchName -eq 'release').Environments.ShortName
            ($result.DeploymentBranchMappings | Where-Object BranchName -eq 'main').Environments.ShortName | Should -Be @('TEST', 'PROD')
        }
        else {
            $script:legacyFiles = @{
                'main|pipelines/BUILD.yml'             = "buildEnvironmentName: 'Build-main'"
                'pipelines/DEPLOY-main.yml'            = "environmentName: 'TEST'`nenvironmentName: 'PROD'"
                'pipelines/DEPLOY-release.yml'         = "environmentName: 'UAT'"
            }
            $result = Get-AzDoRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -ProjectName project -DefaultBranch main
            $releaseEnvironments = ($result.BranchStates | Where-Object BranchName -eq 'release').DeploymentEnvironments.ShortName
            ($result.BranchStates | Where-Object BranchName -eq 'main').DeploymentEnvironments.ShortName | Should -Be @('TEST', 'PROD')
        }

        $result.LegacyConfigurationConversion.Status | Should -Be 'Converted'
        $result.LegacyConfigurationConversion.BranchNames | Should -Be @('main', 'release')
        $result.BuildValidationEnvironmentName | Should -Be 'Build-main'
        $releaseEnvironments | Should -Be @('UAT')
    }

    It 'keeps first-run defaults when no legacy evidence exists' {
        Mock Get-GitRepoFileContentFromRemoteBranch {
            if ($RelativePath -eq 'alm-config.psd1') { return $script:discoveryAlmConfig }
            ''
        }
        $script:discoveryEmpty = $true
        if ($Provider -eq 'GitHub') {
            $result = Get-GitHubRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -RepoOwner owner -RepoName repo -DefaultBranch main
            $result.DeploymentBranchMappings.Count | Should -Be 0
        }
        else {
            $result = Get-AzDoRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -ProjectName project -DefaultBranch main
            $result.BranchStates.Count | Should -Be 0
        }
        $result.LegacyConfigurationConversion.Status | Should -Be 'NotRequired'
    }

    It 'skips legacy pipeline discovery for an Azure repository with no commits' -Skip:($Provider -ne 'Azure DevOps') {
        $script:discoveryNoCommit = $true

        $result = Get-AzDoRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -ProjectName project -DefaultBranch main

        $result.BranchStates.Count | Should -Be 0
        $result.LegacyConfigurationConversion.Status | Should -Be 'NotRequired'
        $result.RepositoryHasCommittedHead | Should -BeFalse
        (Get-AzDoInitialBranchMapping -ExistingSetupState $result -DefaultBranch main)[0].BranchName | Should -Be 'main'
        Should -Invoke Get-VSTeamBuildDefinition -Times 0 -Exactly
    }

    It 'reports a failed legacy conversion and continues with empty branch state' {
        Mock Get-GitRepoFileContentFromRemoteBranch {
            if ($RelativePath -eq 'alm-config.psd1') { return $script:discoveryAlmConfig }
            throw 'Simulated read failure'
        }
        if ($Provider -eq 'GitHub') {
            $result = Get-GitHubRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -RepoOwner owner -RepoName repo -DefaultBranch main
            $result.DeploymentBranchMappings.Count | Should -Be 0
        }
        else {
            $result = Get-AzDoRepositoryExistingSetupState -RepoRoot $script:discoveryRoot -ProjectName project -DefaultBranch main
            $result.BranchStates.Count | Should -Be 0
        }
        $result.LegacyConfigurationConversion.Status | Should -Be 'Failed'
        $result.LegacyConfigurationConversion.ErrorMessage | Should -Be 'Simulated read failure'
    }

    It 'classifies divergent, fast-forward and ahead repository histories' -ForEach @(
        @{ FastForward = $false; Ahead = $false }
        @{ FastForward = $true; Ahead = $false }
        @{ FastForward = $false; Ahead = $true }
    ) {
        $script:syncFastForward = $FastForward
        $script:syncAhead = $Ahead
        if ($Provider -eq 'GitHub') {
            $result = Get-GitHubForkSyncState -ForkFullName owner/shared -WorkRoot $script:discoveryRoot -UpstreamGitSource https://example.invalid/shared -UpstreamFullName upstream/shared -Reference stable -DefaultBranch main
        }
        else {
            $result = Get-AzDoSharedRepositorySyncState -RepositoryRemoteUrl https://example.invalid/shared -WorkRoot $script:discoveryRoot -UpstreamGitSource https://example.invalid/upstream -Reference stable -AccessToken fake-token
        }
        $result.LocalHash | Should -Be aaaa
        $result.UpstreamHash | Should -Be bbbb
        $result.CanFastForward | Should -Be $FastForward
        $result.IsAhead | Should -Be $Ahead
    }

    It 'reports clone failure and restores error preference' {
        $script:syncFailure = 'clone'
        $originalPreference = $ErrorActionPreference
        if ($Provider -eq 'GitHub') {
            { Get-GitHubForkSyncState -ForkFullName owner/shared -WorkRoot $script:discoveryRoot -UpstreamGitSource https://example.invalid/shared -UpstreamFullName upstream/shared -Reference stable -DefaultBranch main } | Should -Throw '*clone*'
        }
        else {
            { Get-AzDoSharedRepositorySyncState -RepositoryRemoteUrl https://example.invalid/shared -WorkRoot $script:discoveryRoot -UpstreamGitSource https://example.invalid/upstream -Reference stable -AccessToken fake-token } | Should -Throw '*clone*'
        }
        $ErrorActionPreference | Should -Be $originalPreference
    }
}

Describe '<Provider> scaffold re-sync' -ForEach @(
    @{ Provider = 'GitHub'; Script = 'setup-github.ps1' }
    @{ Provider = 'AzDo'; Script = 'setup-azdo.ps1' }
) {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint $Script
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        Mock Write-Section {}
        $script:scaffoldSource = Join-Path $TestDrive "source-$([guid]::NewGuid().ToString('N'))"
        $script:scaffoldTarget = Join-Path $TestDrive "target-$([guid]::NewGuid().ToString('N'))"
        foreach ($relativePath in @('AGENTS.md', 'data/system/import.ps1', 'pipelines/BUILD.yml', 'pipelines/DEPLOY-main.yml', 'README-scaffold.md')) {
            $path = Join-Path $script:scaffoldSource $relativePath
            New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null
            Set-Content -LiteralPath $path -Value "scaffold $relativePath" -NoNewline
        }
        New-Item -ItemType Directory -Path $script:scaffoldTarget | Out-Null

        $script:invokeScaffoldSync = {
            if ($Provider -eq 'GitHub') {
                Copy-WorkflowTemplatesToRepo -SourceRoot $script:scaffoldSource -TargetRoot $script:scaffoldTarget -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable
            }
            else {
                Sync-CopyToYourRepoIntoGitRepo -SourceRoot $script:scaffoldSource -TargetRoot $script:scaffoldTarget
            }
        }
    }

    It 'creates application-owned files when missing' {
        & $script:invokeScaffoldSync

        Get-Content -LiteralPath (Join-Path $script:scaffoldTarget 'AGENTS.md') -Raw | Should -Be 'scaffold AGENTS.md'
        Get-Content -LiteralPath (Join-Path $script:scaffoldTarget 'data/system/import.ps1') -Raw | Should -Be 'scaffold data/system/import.ps1'
    }

    It 'installs the application launcher at the repository root' {
        $launcherPath = Join-Path $repoRoot 'copy-to-your-repo/alm4d.ps1'
        Copy-Item -LiteralPath $launcherPath -Destination $script:scaffoldSource

        & $script:invokeScaffoldSync

        $installedPath = Join-Path $script:scaffoldTarget 'alm4d.ps1'
        (Get-FileHash -LiteralPath $installedPath).Hash | Should -Be (Get-FileHash -LiteralPath $launcherPath).Hash
    }

    It 'keeps customized application-owned files and still refreshes other scaffold files' {
        foreach ($relativePath in @('AGENTS.md', 'data/system/import.ps1', 'README-scaffold.md')) {
            $path = Join-Path $script:scaffoldTarget $relativePath
            New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null
            Set-Content -LiteralPath $path -Value 'customized' -NoNewline
        }

        & $script:invokeScaffoldSync

        Get-Content -LiteralPath (Join-Path $script:scaffoldTarget 'AGENTS.md') -Raw | Should -Be 'customized'
        Get-Content -LiteralPath (Join-Path $script:scaffoldTarget 'data/system/import.ps1') -Raw | Should -Be 'customized'
        Get-Content -LiteralPath (Join-Path $script:scaffoldTarget 'README-scaffold.md') -Raw | Should -Be 'scaffold README-scaffold.md'
    }

    It 'copies only its own platform workflow and pipeline files' {
        Copy-Item -Path (Join-Path $repoRoot 'copy-to-your-repo/*') -Destination $script:scaffoldSource -Recurse -Force

        & $script:invokeScaffoldSync

        Test-Path -LiteralPath (Join-Path $script:scaffoldTarget '.github/workflows/APPLY-CONFIG.yml') | Should -Be ($Provider -eq 'GitHub')
        Test-Path -LiteralPath (Join-Path $script:scaffoldTarget '.github/workflows/CLEANUP-RELEASES.yml') | Should -Be ($Provider -eq 'GitHub')
        Test-Path -LiteralPath (Join-Path $script:scaffoldTarget 'pipelines/APPLY-CONFIG.yml') | Should -Be ($Provider -eq 'AzDo')
    }

    It 'leaves existing Azure DevOps BUILD and DEPLOY callers for the pipeline updaters' {
        if ($Provider -ne 'AzDo') { Set-ItResult -Skipped -Because 'GitHub callers live under .github/workflows and are covered by workflow generation tests'; return }
        New-Item -ItemType Directory -Path (Join-Path $script:scaffoldTarget 'pipelines') | Out-Null
        Set-Content -LiteralPath (Join-Path $script:scaffoldTarget 'pipelines/BUILD.yml') -Value 'customized build' -NoNewline
        Set-Content -LiteralPath (Join-Path $script:scaffoldTarget 'pipelines/DEPLOY-main.yml') -Value 'customized deploy' -NoNewline

        & $script:invokeScaffoldSync

        Get-Content -LiteralPath (Join-Path $script:scaffoldTarget 'pipelines/BUILD.yml') -Raw | Should -Be 'customized build'
        Get-Content -LiteralPath (Join-Path $script:scaffoldTarget 'pipelines/DEPLOY-main.yml') -Raw | Should -Be 'customized deploy'
    }

    It 'regenerates the Azure DevOps EXPORT caller and keeps its secretVariables block' {
        if ($Provider -ne 'AzDo') { Set-ItResult -Skipped -Because 'GitHub workflows are generated by workflow generation tests'; return }
        New-Item -ItemType Directory -Path (Join-Path $script:scaffoldTarget 'pipelines') | Out-Null
        Set-Content -LiteralPath (Join-Path $script:scaffoldTarget 'pipelines/EXPORT.yml') -Value @"
stages:
- template: pipelines/templates/export.yml@ALM4Dataverse
  parameters:
    useAlm4DataverseExtension: true
    secretVariables:
    - DataverseEnvVar_contoso_APIKey
      # nested comment
    - DataverseEnvVar_contoso_Other
"@

        Update-AzDoExportPipelineInWorkingTree -RepoRoot $script:scaffoldTarget -SharedRepositoryName shared

        $content = Get-Content -LiteralPath (Join-Path $script:scaffoldTarget 'pipelines/EXPORT.yml') -Raw
        $content | Should -Match '(?m)^\s+name: shared\s*$'
        $content | Should -Match "sharedTemplateVersion: '15'"
        $content | Should -Match '(?m)^    secretVariables:\r?\n    - DataverseEnvVar_contoso_APIKey\r?\n      # nested comment\r?\n    - DataverseEnvVar_contoso_Other\s*$'
    }

    It 'returns an empty secretVariables block for a missing caller or a caller without one' {
        if ($Provider -ne 'AzDo') { Set-ItResult -Skipped -Because 'Azure DevOps helper only'; return }
        Get-AzDoCallerSecretVariableBlock -Path (Join-Path $script:scaffoldTarget 'missing.yml') | Should -BeExactly ''
        Get-AzDoCallerSecretVariableBlock -Path (Join-Path $script:scaffoldSource 'pipelines/BUILD.yml') | Should -BeExactly ''
    }

    It 'copies the static APPLY-CONFIG pipeline and rewrites the shared repository' {
        if ($Provider -ne 'AzDo') { Set-ItResult -Skipped -Because 'Azure DevOps scaffold only'; return }
        Set-Content -LiteralPath (Join-Path $script:scaffoldSource 'pipelines/APPLY-CONFIG.yml') -Value @"
resources:
  repositories:
    - repository: ALM4Dataverse
      type: git
      name: ALM4Dataverse
      ref: 'refs/heads/main'
"@

        Sync-CopyToYourRepoIntoGitRepo `
            -SourceRoot $script:scaffoldSource `
            -TargetRoot $script:scaffoldTarget `
            -SharedRepositoryName shared `
            -SharedRepositoryRef 'refs/tags/v1.2.3+build.7'

        $content = Get-Content -LiteralPath (Join-Path $script:scaffoldTarget 'pipelines/APPLY-CONFIG.yml') -Raw
        $content | Should -Match '(?m)^\s+name: shared\s*$'
        $content | Should -Match "ref: 'refs/tags/v1.2.3\+build.7'"
    }

    It 'copies the static APPLY-CONFIG workflow and rewrites the shared action reference' {
        if ($Provider -ne 'GitHub') { Set-ItResult -Skipped -Because 'GitHub scaffold only'; return }
        New-Item -ItemType Directory -Path (Join-Path $script:scaffoldSource '.github/workflows') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:scaffoldSource '.github/workflows/APPLY-CONFIG.yml') -Value @"
        uses: ALM4Dataverse/ALM4Dataverse/.github/actions/apply-config@main
        with:
          shared-repository: ALM4Dataverse/ALM4Dataverse
          shared-ref: main
"@

        Copy-WorkflowTemplatesToRepo -SourceRoot $script:scaffoldSource -TargetRoot $script:scaffoldTarget -SharedWorkflowRepository owner/shared -SharedWorkflowRef stable

        $content = Get-Content -LiteralPath (Join-Path $script:scaffoldTarget '.github/workflows/APPLY-CONFIG.yml') -Raw
        $content | Should -Match 'uses: owner/shared/.github/actions/apply-config@stable'
        $content | Should -Match 'shared-repository: owner/shared'
        $content | Should -Match 'shared-ref: stable'
    }

    It 'resolves the repository headlessly for the apply-config caller' {
        if ($Provider -ne 'GitHub') { Set-ItResult -Skipped -Because 'GitHub helper only'; return }
        Mock Get-GitHubRepoList { throw 'A supplied repository must not list /user/repos.' }
        Mock Get-GitHubRepo { [pscustomobject]@{ owner = @{ login = 'owner' }; name = 'app'; nameWithOwner = 'owner/app'; defaultBranchRef = @{ name = 'main' } } }
        Mock Select-FromMenu { throw 'The repository menu must not run for a supplied repository name.' }
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Invoke-WithErrorHandling { & $ScriptBlock }
        Mock Get-GitHubRepositoryIdentity { [pscustomobject]@{ OwnerId = 1; RepositoryId = 2; UseImmutableSubject = $false } }
        Mock Invoke-GitHubCloneBaseBranchCheckout { }
        Mock Get-GitHubRepositoryExistingSetupState { [pscustomobject]@{ DevEnvironment = $null; BranchStates = @(); DeploymentBranchMappings = @(); ExistingConfiguration = $null; BuildValidationEnabled = $false } }
        Mock git { $global:LASTEXITCODE = 0 }
        Mock gh {
            param([Parameter(ValueFromRemainingArguments)][string[]]$Arguments)
            $global:LASTEXITCODE = 0
            if ($Arguments -contains 'clone') {
                New-Item -ItemType Directory -Path $Arguments[3] | Out-Null
                New-Item -ItemType Directory -Path (Join-Path $Arguments[3] '.git') | Out-Null
            }
            elseif (($Arguments -join ' ') -match '/user') { 'owner' }
        }

        $context = Initialize-GitHubApplicationRepositoryContext -ApplyConfig -RepoFullName 'owner/app'

        $context.RepoFullName | Should -Be 'owner/app'
        $context.DefaultBranch | Should -Be 'main'
        Should -Invoke Select-FromMenu -Times 0 -Exactly
        Should -Invoke Get-GitHubRepoList -Times 0 -Exactly
    }
}
Describe 'Azure DevOps pull request fallback' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-azdo.ps1'
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
        # Real git runs against a local bare origin so the push and commit behaviour is exercised.
        $script:realGit = (Get-Command git -CommandType Application | Select-Object -First 1).Source
    }

    BeforeEach {
        Mock git { & $script:realGit @args }
        $env:APPLY_CONFIG_ARTIFACT_DIR = $null
        $script:origin = Join-Path $TestDrive ('origin-' + [guid]::NewGuid().ToString('N'))
        $script:clone = Join-Path $TestDrive ('clone-' + [guid]::NewGuid().ToString('N'))
        & $script:realGit init -q --bare $script:origin
        New-Item -ItemType Directory -Path $script:clone | Out-Null
        Push-Location $script:clone
        try {
            & $script:realGit init -q -b main
            & $script:realGit config user.name 'Test'
            & $script:realGit config user.email 'test@example.invalid'
            Set-Content -LiteralPath 'README.md' -Value 'base'
            & $script:realGit add -A
            & $script:realGit commit -q -m 'base'
            & $script:realGit remote add origin $script:origin
            & $script:realGit push -q origin main
            & $script:realGit checkout -q -b apply-config
            Set-Content -LiteralPath 'settings.json' -Value '{}'
        }
        finally {
            Pop-Location
        }
        $script:publishPlan = [pscustomobject]@{
            Mode                   = 'PullRequest'
            BranchName             = 'apply-config'
            TargetBranch           = 'main'
            CommitMessage          = 'Apply settings'
            PullRequestTitle       = 'Apply settings'
            PullRequestDescription = 'Regenerate'
        }
    }
    AfterEach {
        $env:APPLY_CONFIG_ARTIFACT_DIR = $null
    }

    It 'pushes the branch and copies the committed files to the artifact folder when the pull request fails' {
        $env:APPLY_CONFIG_ARTIFACT_DIR = Join-Path $TestDrive 'apply-config-files'
        Mock New-AzDoPullRequest { throw 'TF401027: not authorized' }

        { Publish-AzDoRepoChange -RepoRoot $script:clone -PublishPlan $script:publishPlan -AccessToken 'token' -Repository ([pscustomobject]@{ Id = 'repo-id' }) } |
            Should -Throw '*Pull request creation failed*TF401027*apply-config-files*'

        Get-Content -LiteralPath (Join-Path $env:APPLY_CONFIG_ARTIFACT_DIR 'settings.json') | Should -Be '{}'
        & $script:realGit --git-dir $script:origin rev-parse --verify --quiet refs/heads/apply-config | Should -Not -BeNullOrEmpty
    }

    It 'rethrows the pull request error when no artifact folder is configured' {
        Mock New-AzDoPullRequest { throw 'TF401027: not authorized' }

        { Publish-AzDoRepoChange -RepoRoot $script:clone -PublishPlan $script:publishPlan -AccessToken 'token' -Repository ([pscustomobject]@{ Id = 'repo-id' }) } |
            Should -Throw 'TF401027: not authorized'
    }
}

Describe 'Azure DevOps deploy pipeline resource names' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-azdo.ps1'
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    It 'qualifies pipeline names with the repository only when a name is available' {
        Get-AzDoPipelineDefinitionName -RepositoryName 'app' -PipelineName 'BUILD' | Should -Be 'app-BUILD'
        Get-AzDoPipelineDefinitionName -RepositoryName '' -PipelineName 'DEPLOY-main' | Should -Be 'DEPLOY-main'
    }

    It 'creates DEPLOY callers that reference the repository-qualified BUILD pipeline' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'pipelines') -Force | Out-Null

        $null = Update-DeployPipelineInWorkingTree `
            -Environments @([pscustomobject]@{ ShortName = 'TEST' }) `
            -RepoRoot $root `
            -Branch develop `
            -SharedRepositoryName shared `
            -BuildPipelineName 'app-BUILD'

        $content = Get-Content -LiteralPath (Join-Path $root 'pipelines/DEPLOY-develop.yml') -Raw
        $content | Should -Match "(?m)^\s+source: 'app-BUILD'\r?$"
        $content | Should -Not -Match "source: 'BUILD'"
    }

    It 'creates repository-qualified BUILD references for new ApplyConfig callers' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'pipelines') -Force | Out-Null

        $null = Update-DeployPipelineInWorkingTree `
            -Environments @([pscustomobject]@{ ShortName = 'TEST' }) `
            -RepoRoot $root `
            -Branch develop `
            -SharedRepositoryName shared `
            -BuildPipelineName 'app-BUILD' `
            -PreserveBuildPipelineSource

        $content = Get-Content -LiteralPath (Join-Path $root 'pipelines/DEPLOY-develop.yml') -Raw
        $content | Should -Match "(?m)^\s+source: 'app-BUILD'\r?$"
        $content | Should -Not -Match "source: 'BUILD'"
    }

    It 'preserves the existing BUILD resource reference when ApplyConfig regenerates callers' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'pipelines') -Force | Out-Null
        $existing = @"
resources:
  pipelines:
    - pipeline: build
      source: 'BUILD'
      trigger:
        branches:
          include:
          - develop
"@
        [System.IO.File]::WriteAllText((Join-Path $root 'pipelines/DEPLOY-develop.yml'), $existing)

        $null = Update-DeployPipelineInWorkingTree `
            -Environments @([pscustomobject]@{ ShortName = 'TEST' }) `
            -RepoRoot $root `
            -Branch develop `
            -SharedRepositoryName shared `
            -BuildPipelineName 'app-BUILD' `
            -PreserveBuildPipelineSource

        $content = Get-Content -LiteralPath (Join-Path $root 'pipelines/DEPLOY-develop.yml') -Raw
        $content | Should -Match "source: 'BUILD'"
        $content | Should -Not -Match "source: 'app-BUILD'"
    }

    It 'updates the shared repository name and ref in an existing DEPLOY caller' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'pipelines') -Force | Out-Null
        $existing = @"
resources:
  pipelines:
    - pipeline: build
      source: 'BUILD'
  repositories:
    - repository: ALM4Dataverse
      type: git
      name: old-shared
      ref: 'refs/heads/main'
"@
        [System.IO.File]::WriteAllText((Join-Path $root 'pipelines/DEPLOY-develop.yml'), $existing)

        $null = Update-DeployPipelineInWorkingTree `
            -Environments @([pscustomobject]@{ ShortName = 'TEST' }) `
            -RepoRoot $root `
            -Branch develop `
            -SharedRepositoryName 'new-shared' `
            -SharedRepositoryRef 'release' `
            -BuildPipelineName 'app-BUILD' `
            -PreserveBuildPipelineSource

        $content = Get-Content -LiteralPath (Join-Path $root 'pipelines/DEPLOY-develop.yml') -Raw
        $content | Should -Match "name: new-shared"
        $content | Should -Match "ref: 'refs/heads/release'"
        $content | Should -Match "source: 'BUILD'"
    }

    It 'rewrites an existing DEPLOY caller to the repository-qualified BUILD pipeline' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'pipelines') -Force | Out-Null
        $existing = @"
resources:
  pipelines:
    - pipeline: build
      source: 'BUILD'
      trigger:
        branches:
          include:
          - develop
"@
        [System.IO.File]::WriteAllText((Join-Path $root 'pipelines/DEPLOY-develop.yml'), $existing)

        $null = Update-DeployPipelineInWorkingTree `
            -Environments @([pscustomobject]@{ ShortName = 'TEST' }) `
            -RepoRoot $root `
            -Branch develop `
            -SharedRepositoryName shared `
            -BuildPipelineName 'app-BUILD'

        $content = Get-Content -LiteralPath (Join-Path $root 'pipelines/DEPLOY-develop.yml') -Raw
        $content | Should -Match "source: 'app-BUILD'"
        $content | Should -Not -Match "source: 'BUILD'"
        $content | Should -Match 'environmentName: TEST'
    }
}

Describe 'GitHub repository OIDC metadata access' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    It 'returns null when a forbidden endpoint is tolerated' {
        Mock gh {
            $global:LASTEXITCODE = 1
            Write-Error 'gh: Resource not accessible by integration (HTTP 403)'
        }

        Invoke-GhApi -Endpoint 'repos/owner/repo/actions/oidc/customization/sub' -AllowForbidden | Should -BeNullOrEmpty
    }

    It 'throws for a forbidden endpoint when the caller does not tolerate it' {
        Mock gh {
            $global:LASTEXITCODE = 1
            Write-Error 'gh: Resource not accessible by integration (HTTP 403)'
        }

        { Invoke-GhApi -Endpoint 'repos/owner/repo/actions/oidc/customization/sub' } | Should -Throw '*403*'
    }

    It 'reports the OIDC subject setting as unknown when it cannot be read' {
        Mock Invoke-GhApi {
            if ($Endpoint -eq 'repos/owner/repo') {
                [pscustomobject]@{ id = 2; owner = [pscustomobject]@{ id = 1 } }
            }
        }

        $identity = Get-GitHubRepositoryIdentity -Owner owner -Repo repo -AllowUnavailableOidcSettings

        $identity.OidcSettingsAvailable | Should -BeFalse
        $identity.UseImmutableSubject | Should -BeNullOrEmpty
        $identity.OwnerId | Should -Be 1
        $identity.RepositoryId | Should -Be 2
    }

    It 'fails when the OIDC subject setting is required but unreadable' {
        Mock Invoke-GhApi {
            if ($Endpoint -eq 'repos/owner/repo') {
                [pscustomobject]@{ id = 2; owner = [pscustomobject]@{ id = 1 } }
            }
        }

        { Get-GitHubRepositoryIdentity -Owner owner -Repo repo } | Should -Throw '*admin permission*'
    }

    It 'reports the OIDC subject setting when it can be read' {
        Mock Invoke-GhApi {
            if ($Endpoint -eq 'repos/owner/repo') {
                [pscustomobject]@{ id = 2; owner = [pscustomobject]@{ id = 1 } }
            }
            else {
                [pscustomobject]@{ use_default = $true; use_immutable_subject = $true }
            }
        }

        $identity = Get-GitHubRepositoryIdentity -Owner owner -Repo repo -AllowUnavailableOidcSettings

        $identity.OidcSettingsAvailable | Should -BeTrue
        $identity.UseImmutableSubject | Should -BeTrue
    }
}

Describe 'GitHub shared workflow Actions access policy preview' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    It 'detects an access-policy update without writing provider state' {
        $script:accessPolicyEndpoints = @()
        Mock Invoke-GhApi {
            $script:accessPolicyEndpoints += $Endpoint
            if ($Endpoint -eq 'repos/owner/shared') {
                return [pscustomobject]@{
                    private = $true
                    owner = [pscustomobject]@{ type = 'Organization' }
                }
            }
            [pscustomobject]@{ access_level = 'user' }
        }

        $state = Get-GitHubSharedWorkflowAccessPolicyState -Owner owner -Repo shared

        $state.IsPrivate | Should -BeTrue
        $state.DesiredAccessLevel | Should -Be organization
        $state.CurrentAccessLevel | Should -Be user
        $state.ChangeRequired | Should -BeTrue
        $script:accessPolicyEndpoints | Should -Be @(
            'repos/owner/shared'
            'repos/owner/shared/actions/permissions/access'
        )
        Should -Invoke Invoke-GhApi -Times 2 -Exactly -ParameterFilter { $Method -ne 'PUT' }
    }

    It 'plans the access-policy write, its completed state, and an unverified review consistently' {
        $planned = Get-GitHubSharedWorkflowAccessPolicyPlanChange -RepositoryState ([ordered]@{
                Repository = 'owner/shared'
                IsUpstreamRepository = $false
                ActionsAccessPolicyCheckedDuringSetup = $true
                ActionsAccessPolicyChangedDuringSetup = $false
                ActionsAccessPolicyChangeRequired = $true
                ActionsAccessLevel = 'organization'
            })
        $planned.Action | Should -Be 'Update'
        $planned.Details | Should -Match "'organization'"

        $applied = Get-GitHubSharedWorkflowAccessPolicyPlanChange -RepositoryState ([ordered]@{
                Repository = 'owner/shared'
                IsUpstreamRepository = $false
                ActionsAccessPolicyCheckedDuringSetup = $true
                ActionsAccessPolicyChangedDuringSetup = $true
                ActionsAccessLevel = 'organization'
            })
        $applied.Action | Should -Be 'Already applied'

        $unverified = Get-GitHubSharedWorkflowAccessPolicyPlanChange -RepositoryState ([ordered]@{
                Repository = 'owner/shared'
                IsUpstreamRepository = $false
                ActionsAccessPolicyCheckedDuringSetup = $false
            })
        $unverified.Action | Should -Be 'Review'
        $unverified.Details | Should -Match 'could not verify'

        $upstream = Get-GitHubSharedWorkflowAccessPolicyPlanChange -RepositoryState ([ordered]@{
                Repository = 'owner/upstream'
                IsUpstreamRepository = $true
            })
        $upstream | Should -BeNullOrEmpty
    }
}

Describe 'GitHub Actions pull-request creation permission' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    It 'does not enable the permission when the default-No confirmation is declined' {
        $script:permissionWriteCount = 0
        Mock Invoke-GhApi {
            if ($Method -eq 'PUT') {
                $script:permissionWriteCount++
            }
            [pscustomobject]@{
                default_workflow_permissions = 'read'
                can_approve_pull_request_reviews = $false
            }
        }
        Mock Read-YesNo { $false }

        $result = Initialize-GitHubPullRequestCreationPolicy -Owner owner -Repo application

        $result | Should -BeFalse
        $script:permissionWriteCount | Should -Be 0
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter { $DefaultNo }
    }

    It 'records an approved permission change and preserves default workflow permissions' {
        $script:permissionWriteCount = 0
        $script:permissionUpdateBody = $null
        Mock Invoke-GhApi {
            if ($Method -eq 'PUT') {
                $script:permissionWriteCount++
                $script:permissionUpdateBody = $Body
                return
            }
            [pscustomobject]@{
                default_workflow_permissions = 'read'
                can_approve_pull_request_reviews = $false
            }
        }
        Mock Read-YesNo { $true }

        $result = Initialize-GitHubPullRequestCreationPolicy -Owner owner -Repo application

        $result | Should -BeTrue
        $script:permissionWriteCount | Should -Be 1
        $script:permissionUpdateBody.default_workflow_permissions | Should -Be 'read'
        $script:permissionUpdateBody.can_approve_pull_request_reviews | Should -BeTrue
    }
}

Describe 'GitHub push failure diagnostics' {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint 'setup-github.ps1'
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    It 'asks for the workflow scope on the push credentials when a push is rejected for workflow files' {
        $output = @(' ! [remote rejected] main -> main (refusing to allow an OAuth App to create or update workflow `.github/workflows/BUILD.yml` without `workflow` scope)')

        { Assert-GitHubPushSucceeded -Target main -Output $output } |
            Should -Throw '*gh auth refresh -s workflow*'
    }

    It 'includes the captured output for other push failures' {
        { Assert-GitHubPushSucceeded -Target main -Output @('remote: Repository not found.', 'fatal: repository not found') } |
            Should -Throw '*Repository not found*'
    }

    Context 'moving the generated workflows into replace-github-workflows' {
        BeforeAll {
            # Real git runs against a throwaway repository because the reset sequence depends on
            # git's index semantics; the file-level git mock would hide that behaviour.
            $script:realGit = (Get-Command git -CommandType Application | Select-Object -First 1).Source
        }
        BeforeEach {
            Mock git { & $script:realGit @args }

            $script:clone = Join-Path $TestDrive 'clone'
            Remove-Item -LiteralPath $script:clone -Recurse -Force -ErrorAction SilentlyContinue
            New-Item -ItemType Directory -Path $script:clone | Out-Null
            Push-Location $script:clone
            try {
                & $script:realGit init -q -b main
                & $script:realGit config user.name 'Test'
                & $script:realGit config user.email 'test@example.invalid'
                Set-Content -LiteralPath 'README.md' -Value 'base'
                & $script:realGit add -A
                & $script:realGit commit -q -m 'base'
                $script:baseSha = (& $script:realGit rev-parse HEAD).Trim()

                New-Item -ItemType Directory -Path '.github/workflows' -Force | Out-Null
                Set-Content -LiteralPath '.github/workflows/BUILD.yml' -Value 'name: BUILD'
                Set-Content -LiteralPath 'settings.json' -Value '{}'
                & $script:realGit add -A
                & $script:realGit commit -q -m 'publish'
            }
            finally {
                Pop-Location
            }
        }

        It 'recommits the other changes and puts the complete workflow folder in replace-github-workflows' {
            Push-Location $script:clone
            try {
                $moved = Move-GitHubWorkflowChangeToReplacementFolder -RepoRoot $script:clone -BaseSha $script:baseSha -CommitMessage 'Apply settings'

                $moved -join ',' | Should -Be 'replace-github-workflows/BUILD.yml'
                (& $script:realGit show --name-only --format= HEAD | Out-String).Split([Environment]::NewLine, [StringSplitOptions]::RemoveEmptyEntries) |
                    Sort-Object | Should -Be @('replace-github-workflows/BUILD.yml', 'settings.json')
                (& $script:realGit log -1 --format=%s) | Should -Be 'Apply settings'
                & $script:realGit ls-files -- .github/workflows | Should -BeNullOrEmpty
                Get-Content -LiteralPath 'replace-github-workflows/BUILD.yml' | Should -Be 'name: BUILD'
            }
            finally {
                Pop-Location
            }
        }

        It 'removes stale files from an earlier replacement folder' {
            Push-Location $script:clone
            try {
                New-Item -ItemType Directory -Path 'replace-github-workflows' -Force | Out-Null
                Set-Content -LiteralPath 'replace-github-workflows/REMOVED.yml' -Value 'old'
                & $script:realGit add -A
                & $script:realGit commit -q --amend --no-edit

                $null = Move-GitHubWorkflowChangeToReplacementFolder -RepoRoot $script:clone -BaseSha $script:baseSha -CommitMessage 'Apply settings'

                @(& $script:realGit ls-tree -r --name-only HEAD -- replace-github-workflows) | Should -Be 'replace-github-workflows/BUILD.yml'
            }
            finally {
                Pop-Location
            }
        }

        It 'treats a branch with no earlier commits as the first commit' {
            Push-Location $script:clone
            try {
                # Recreate the publication as a root commit, as a fresh repository would have it.
                & $script:realGit update-ref -d HEAD
                & $script:realGit commit -q -m 'publish'

                $moved = Move-GitHubWorkflowChangeToReplacementFolder -RepoRoot $script:clone -BaseSha '' -CommitMessage 'Apply settings'

                $moved -join ',' | Should -Be 'replace-github-workflows/BUILD.yml'
                @(& $script:realGit show --name-only --format= HEAD) | Should -Contain 'settings.json'
                @(& $script:realGit show --name-only --format= HEAD) | Should -Contain 'replace-github-workflows/BUILD.yml'
                @(& $script:realGit show --name-only --format= HEAD) | Should -Not -Contain '.github/workflows/BUILD.yml'
            }
            finally {
                Pop-Location
            }
        }
    }
}

Describe 'Headless apply-config entrypoint routing' {
    It 'stays unattended for preview and commit with a configured shared source in <ScriptName>' -ForEach @(
        @{ ScriptName = 'setup-github.ps1' }
        @{ ScriptName = 'setup-azdo.ps1' }
    ) {
        $tokens = $null
        $parseErrors = $null
        $entrypointAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot $ScriptName), [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty

        $assignment = $entrypointAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
            $node.Left.Extent.Text -eq '$headlessMode'
        }, $true)
        $assignment | Should -Not -BeNullOrEmpty

        $expression = [scriptblock]::Create(
            "param(`$Commit, `$PreviewOnly, `$ApplyConfig, `$RepositoryFullName, `$missingResourceParameters)`n" +
            $assignment.Right.Extent.Text)
        (& $expression $false $true $true 'owner/repository' @()) | Should -BeTrue
        (& $expression $true $false $true 'owner/repository' @()) | Should -BeTrue
        (& $expression $false $true $false 'owner/repository' @()) | Should -BeFalse
    }
}
