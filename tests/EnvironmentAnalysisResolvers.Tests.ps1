[Diagnostics.CodeAnalysis.SuppressMessageAttribute(
    'PSAvoidGlobalVars',
    '',
    Justification = 'Pester mock scriptblocks need shared fixture state across isolated scopes.'
)]
param()

BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    $script:githubResolver = Join-Path $script:repoRoot '.github/actions/analyze-environment/resolve-artifacts.ps1'
    $script:azdoResolver = Join-Path $script:repoRoot 'pipelines/scripts/resolve-azdo-environment-analysis.ps1'
    Add-Type -AssemblyName System.IO.Compression

    function gh {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Arguments', Justification = 'Mock CLI signature; Pester inspects arguments.')]
        param([Parameter(ValueFromRemainingArguments)][string[]]$Arguments)
    }

    function Write-ResolverArtifact {
        param(
            [Parameter(Mandatory)][string]$Path,
            [switch]$WrapInArtifactsDirectory
        )

        $parent = Split-Path -Parent $Path
        if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
            $null = New-Item -ItemType Directory -Path $parent -Force
        }
        $file = [System.IO.File]::Open($Path, [System.IO.FileMode]::Create)
        $archive = [System.IO.Compression.ZipArchive]::new($file, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entryName = if ($WrapInArtifactsDirectory) { 'artifacts/alm-config.psd1' } else { 'alm-config.psd1' }
            $entry = $archive.CreateEntry($entryName)
            $writer = [System.IO.StreamWriter]::new($entry.Open())
            try {
                $writer.Write("@{ solutions = @(@{ name = 'Example' }) }")
            }
            finally {
                $writer.Dispose()
            }
            if ($WrapInArtifactsDirectory) {
                $nestedEntry = $archive.CreateEntry('artifacts/artifacts/nested.txt')
                $nestedWriter = [System.IO.StreamWriter]::new($nestedEntry.Open())
                try {
                    $nestedWriter.Write('nested artifact content')
                }
                finally {
                    $nestedWriter.Dispose()
                }
            }
        }
        finally {
            $archive.Dispose()
            $file.Dispose()
        }
    }

    function Write-ResolverArtifactDirectory {
        param([Parameter(Mandatory)][string]$Path)
        $null = New-Item -ItemType Directory -Path $Path -Force
        Set-Content -LiteralPath (Join-Path $Path 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }) }"
    }

    function New-ResolverBuildRelease {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
            'PSUseShouldProcessForStateChangingFunctions',
            '',
            Justification = 'Creates an in-memory test fixture without external side effects.'
        )]
        param(
            [Parameter(Mandatory)][string]$BranchName,
            [Parameter(Mandatory)][string]$RunId
        )

        $encodedBranch = [System.Uri]::EscapeDataString($BranchName)
        return [pscustomobject]@{
            tag_name = "release-$RunId"
            prerelease = $true
            body = "<!-- alm4dataverse-build-branch:$encodedBranch -->`nBuild: Example`nSource commit: $('b' * 40)`nBUILD run: [$RunId](https://github.com/example/application/actions/runs/$RunId)"
        }
    }

    function Initialize-AzDoRepositoryFixture {
        param(
            [Parameter(Mandatory)][string]$Path,
            [Parameter(Mandatory)][ValidateSet('tag', 'legacy', 'missing')][string]$PointerMode
        )

        $remote = "$Path.remote.git"
        $null = New-Item -ItemType Directory -Path $Path -Force
        & git init --quiet --bare $remote
        if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the local bare Git fixture.' }
        & git init --quiet $Path
        if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the local application Git fixture.' }
        & git -C $Path config user.name Test
        & git -C $Path config user.email test@example.invalid
        Set-Content -LiteralPath (Join-Path $Path 'fixture.txt') -Value 'test'
        & git -C $Path add fixture.txt
        & git -C $Path commit --quiet -m fixture
        if ($LASTEXITCODE -ne 0) { throw 'Could not commit the local Git fixture.' }
        $global:azdoFixtureCommit = (& git -C $Path rev-parse HEAD).Trim()
        if ($LASTEXITCODE -ne 0) { throw 'Could not resolve the local Git fixture commit.' }
        & git -C $Path remote add origin $remote
        if ($LASTEXITCODE -ne 0) { throw 'Could not configure the local Git fixture origin.' }
        if ($PointerMode -eq 'tag') {
            & git -C $Path tag -a deployed/TEST -m "ALM4Dataverse environment deployment pointer`nBUILD run: 100"
        }
        elseif ($PointerMode -eq 'legacy') {
            & git -C $Path tag deployed/TEST
        }
        if ($PointerMode -ne 'missing') {
            & git -C $Path push --quiet origin refs/tags/deployed/TEST
            if ($LASTEXITCODE -ne 0) { throw 'Could not publish the local deployment pointer fixture.' }
        }
    }
}

Describe 'GitHub environment analysis artifact resolver' {
    BeforeEach {
        $script:savedResolverEnvironment = @{}
        foreach ($name in @('GITHUB_REPOSITORY', 'GH_TOKEN', 'RUNNER_TEMP', 'GITHUB_OUTPUT')) {
            $script:savedResolverEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
        }
        $env:GITHUB_REPOSITORY = 'example/application'
        $env:GH_TOKEN = 'fake-read-only-token'
        $env:RUNNER_TEMP = Join-Path $TestDrive 'runner-temp'
        $env:GITHUB_OUTPUT = Join-Path $TestDrive 'github-analysis.outputs'
        $global:githubPointerMode = 'tag'
        $global:githubCandidateRuns = $true
        $global:githubCandidateBranch = 'main'
        $global:githubCandidateRunId = '200'
        $global:githubBaselineArtifactExpired = $true
        $global:githubBaselineRunMissing = $false
        Mock Invoke-RestMethod {
            if ($Uri -match '/git/ref/tags/' -and $global:githubPointerMode -eq 'missing') {
                return $null
            }
            if ($Uri -match '/git/ref/tags/') {
                if ($global:githubPointerMode -eq 'legacy') {
                    return @{ object = @{ type = 'commit'; sha = ('a' * 40) } }
                }
                return @{ object = @{ type = 'tag'; sha = 'tag-sha' } }
            }
            if ($Uri -match '/git/tags/') {
                return @{ message = "Deployment pointer`nBUILD run: 100`nRelease tag: release-1"; object = @{ type = 'commit'; sha = ('a' * 40) } }
            }
            if ($Uri -match '/releases\?') {
                if (-not $global:githubCandidateRuns) { return @() }
                if ($Uri -match 'page=1$') {
                    return @(
                        (New-ResolverBuildRelease -BranchName 'other' -RunId '300')
                        (New-ResolverBuildRelease -BranchName 'main' -RunId '202')
                        (New-ResolverBuildRelease -BranchName 'main' -RunId '203')
                        (New-ResolverBuildRelease -BranchName $global:githubCandidateBranch -RunId $global:githubCandidateRunId)
                        (New-ResolverBuildRelease -BranchName $global:githubCandidateBranch -RunId '199')
                    )
                }
                return @()
            }
            if ($Uri -match '/actions/runs/(200|201|199|300|202|203)$') {
                $runId = [regex]::Match($Uri, '/actions/runs/(?<id>\d+)$').Groups['id'].Value
                $status = 'completed'
                $conclusion = 'success'
                if ($runId -eq '202') { $conclusion = 'failure' }
                if ($runId -eq '203') { $status = 'in_progress'; $conclusion = '' }
                return [pscustomobject]@{
                    id = [long]$runId
                    path = '.github/workflows/BUILD.yml'
                    status = $status
                    conclusion = $conclusion
                    head_sha = ('b' * 40)
                    head_branch = 'main'
                }
            }
            if ($Uri -match 'head_sha=') {
                $baseline = [pscustomobject]@{
                    id = 100
                    path = '.github/workflows/BUILD.yml'
                    status = 'completed'
                    conclusion = 'success'
                    head_sha = ('a' * 40)
                    head_branch = 'main'
                }
                return @{ workflow_runs = @($baseline) }
            }
            if ($Uri -match '/actions/runs/100') {
                if ($global:githubBaselineRunMissing) { return $null }
                return [pscustomobject]@{
                    id = 100; path = '.github/workflows/BUILD.yml'; status = 'completed'
                    conclusion = 'success'; head_sha = ('a' * 40); head_branch = 'main'
                }
            }
            return @()
        }
        Mock gh {
            $global:LASTEXITCODE = 0
            $destinationIndex = [Array]::IndexOf($Arguments, '--dir') + 1
            $destination = [string]$Arguments[$destinationIndex]
            if ($Arguments -contains 'run' -and $Arguments -contains 'download') {
                if ($Arguments -contains '100' -and $global:githubBaselineArtifactExpired) {
                    $global:LASTEXITCODE = 1
                    return 'artifact expired'
                }
                Write-ResolverArtifactDirectory -Path $destination
                return 'Downloaded artifacts'
            }
            if ($Arguments -contains 'release' -and $Arguments -contains 'download') {
                Write-ResolverArtifact -Path (Join-Path $destination 'artifacts.zip')
                return 'Downloaded release asset'
            }
            return ''
        }
    }

    AfterEach {
        foreach ($name in $script:savedResolverEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedResolverEnvironment[$name])
        }
        Remove-Variable -Name githubPointerMode, githubCandidateRuns, githubCandidateBranch, githubCandidateRunId, githubBaselineArtifactExpired -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name githubBaselineRunMissing -Scope Global -ErrorAction SilentlyContinue
    }

    It 'downloads candidate and baseline artifacts with a release fallback' {
        & $script:githubResolver -EnvironmentName TEST -BranchName main -OutputRoot (Join-Path $env:RUNNER_TEMP 'alm4dataverse-environment-analysis')

        $outputs = Get-Content -LiteralPath $env:GITHUB_OUTPUT
        $candidatePath = ($outputs | Where-Object { $_ -like 'candidate_path=*' }) -replace '^candidate_path=', ''
        $baselinePath = ($outputs | Where-Object { $_ -like 'baseline_path=*' }) -replace '^baseline_path=', ''
        $candidatePath | Should -Match 'run-[0-9a-f]{32}[\\/]candidate$'
        Test-Path -LiteralPath (Join-Path $candidatePath 'alm-config.psd1') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $baselinePath 'alm-config.psd1') | Should -BeTrue
        $outputs | Should -Contain 'candidate_run_id=200'
        $outputs | Should -Contain 'baseline_run_id=100'
        $outputs | Should -Contain 'candidate_source=ActionsArtifact'
        $outputs | Should -Contain 'baseline_source=ReleaseAsset'
        $outputs | Should -Contain 'baseline_state=Available'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -match '/releases\?' -and $Uri -match 'page=1$'
        }
    }

    It 'skips failed and in-progress newer BUILD releases' {
        & $script:githubResolver -EnvironmentName TEST -BranchName main -OutputRoot (Join-Path $env:RUNNER_TEMP 'alm4dataverse-environment-analysis')

        (Get-Content -LiteralPath $env:GITHUB_OUTPUT) | Should -Contain 'candidate_run_id=200'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -match '/actions/runs/202$' }
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -match '/actions/runs/203$' }
    }

    It 'skips run lookups for older releases after validating the newest candidate' {
        & $script:githubResolver -EnvironmentName TEST -BranchName main -OutputRoot (Join-Path $env:RUNNER_TEMP 'alm4dataverse-environment-analysis')

        (Get-Content -LiteralPath $env:GITHUB_OUTPUT) | Should -Contain 'candidate_run_id=200'
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly -ParameterFilter { $Uri -match '/actions/runs/199$' }
    }

    It 'selects the candidate using the encoded source-branch metadata in BUILD releases' {
        $global:githubCandidateBranch = 'feature/analysis'
        $global:githubCandidateRunId = '201'
        & $script:githubResolver -EnvironmentName TEST -BranchName 'feature/analysis' -OutputRoot (Join-Path $env:RUNNER_TEMP 'alm4dataverse-environment-analysis')

        (Get-Content -LiteralPath $env:GITHUB_OUTPUT) | Should -Contain 'candidate_run_id=201'
    }

    It 'uses the retained Release asset when the deployed BUILD run was deleted' {
        $global:githubBaselineRunMissing = $true
        & $script:githubResolver -EnvironmentName TEST -BranchName main -OutputRoot (Join-Path $env:RUNNER_TEMP 'alm4dataverse-environment-analysis')

        $outputs = Get-Content -LiteralPath $env:GITHUB_OUTPUT
        $outputs | Should -Contain 'baseline_source=ReleaseAsset'
        $outputs | Should -Contain 'baseline_state=Available'
    }

    It 'supports candidate-only analysis when the deployment pointer is absent' {
        $global:githubPointerMode = 'missing'
        & $script:githubResolver -EnvironmentName TEST -BranchName main -OutputRoot (Join-Path $env:RUNNER_TEMP 'alm4dataverse-environment-analysis')
        $outputs = Get-Content -LiteralPath $env:GITHUB_OUTPUT
        $outputs | Should -Contain 'baseline_path='
        $outputs | Should -Contain 'baseline_state=NoDeploymentRecorded'
        Should -Invoke gh -Times 1 -Exactly -ParameterFilter { $Arguments -contains 'run' -and $Arguments -contains 'download' }
    }

    It 'resolves a legacy commit pointer to its unique successful BUILD' {
        $global:githubPointerMode = 'legacy'
        $global:githubBaselineArtifactExpired = $false
        & $script:githubResolver -EnvironmentName TEST -BranchName main -OutputRoot (Join-Path $env:RUNNER_TEMP 'alm4dataverse-environment-analysis')
        (Get-Content -LiteralPath $env:GITHUB_OUTPUT) | Should -Contain 'baseline_run_id=100'
    }

    It 'rejects a branch without a successful candidate BUILD' {
        $global:githubCandidateRuns = $false
        { & $script:githubResolver -EnvironmentName TEST -BranchName main -OutputRoot (Join-Path $env:RUNNER_TEMP 'alm4dataverse-environment-analysis') } |
            Should -Throw '*No successful BUILD release*'
    }
}

Describe 'Azure DevOps environment analysis artifact resolver' {
    BeforeEach {
        $script:savedResolverEnvironment = @{}
        foreach ($name in @('SYSTEM_ACCESSTOKEN', 'SYSTEM_COLLECTIONURI', 'SYSTEM_TEAMPROJECT', 'AGENT_TEMPDIRECTORY')) {
            $script:savedResolverEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
        }
        $env:SYSTEM_ACCESSTOKEN = 'fake-read-only-token'
        $env:SYSTEM_COLLECTIONURI = 'https://dev.azure.com/example/'
        $env:SYSTEM_TEAMPROJECT = 'Example Project'
        $env:AGENT_TEMPDIRECTORY = Join-Path $TestDrive 'agent-temp'
        $null = New-Item -ItemType Directory -Path $env:AGENT_TEMPDIRECTORY -Force
        $global:azdoPointerMode = 'tag'
        $global:azdoCandidateRuns = $true
        $global:azdoArtifactResponseMode = 'collection'
        $global:azdoArtifactArchiveWrapped = $false
        $global:azdoDuplicateLegacyBuilds = $false
        Mock Invoke-RestMethod {
            if ($Uri -match '/build/definitions\?') {
                return @{ value = @([pscustomobject]@{ id = 7; name = 'Example - BUILD' }) }
            }
            if ($Uri -match '/build/builds\?') {
                if (-not $global:azdoCandidateRuns) { return @{ value = @() } }
                return @{ value = @([pscustomobject]@{
                            id = 200; definition = @{ id = 7 }; status = 'completed'; result = 'succeeded'
                            sourceBranch = 'refs/heads/main'; sourceVersion = ('b' * 40)
                        }) }
            }
            if ($Uri -match '/build/builds/100\?') {
                return @{ id = 100; definition = @{ id = 7 }; status = 'completed'; result = 'succeeded' }
            }
            if ($Uri -match '/build/builds/\d+/artifacts\?') {
                if ($global:azdoArtifactResponseMode -eq 'single') {
                    return [pscustomobject]@{ name = 'artifacts'; resource = @{ downloadUrl = 'https://example.invalid/artifact.zip' } }
                }
                return @{ value = @([pscustomobject]@{ name = 'artifacts'; resource = @{ downloadUrl = 'https://example.invalid/artifact.zip' } }) }
            }
            throw "Unexpected Azure DevOps request: $Uri"
        }
        Mock Invoke-WebRequest {
            if (-not [string]::IsNullOrWhiteSpace($OutFile)) {
                Write-ResolverArtifact -Path $OutFile -WrapInArtifactsDirectory:$global:azdoArtifactArchiveWrapped
                return
            }
            if ($Uri -match '/build/builds\?') {
                if ($Uri -match 'continuationToken=next') {
                    return @{ StatusCode = 200; Content = '{"value":[]}'; Headers = @{} }
                }
                $run = @{ id = 100; definition = @{ id = 7 }; status = 'completed'; result = 'succeeded'; sourceVersion = $global:azdoFixtureCommit }
                $matchingRuns = if ($global:azdoDuplicateLegacyBuilds) {
                    @($run, @{ id = 101; definition = @{ id = 7 }; status = 'completed'; result = 'succeeded'; sourceVersion = $global:azdoFixtureCommit })
                }
                else {
                    @($run)
                }
                return @{
                    StatusCode = 200
                    Content = (@{ value = $matchingRuns } | ConvertTo-Json -Depth 5)
                    Headers = @{ 'x-ms-continuationtoken' = 'next' }
                }
            }
        }
    }

    AfterEach {
        foreach ($name in $script:savedResolverEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedResolverEnvironment[$name])
        }
        Remove-Variable -Name azdoPointerMode, azdoCandidateRuns, azdoArtifactResponseMode, azdoArtifactArchiveWrapped, azdoDuplicateLegacyBuilds, azdoFixtureCommit -Scope Global -ErrorAction SilentlyContinue
    }

    It 'downloads the latest successful candidate and the annotated deployed BUILD' {
        $repo = Join-Path $TestDrive "app-repo-$([guid]::NewGuid().ToString('N'))"
        Initialize-AzDoRepositoryFixture -Path $repo -PointerMode 'tag'
        $outputRoot = Join-Path $env:AGENT_TEMPDIRECTORY 'environment-analysis-200-Job_1'
        & $script:azdoResolver -BuildPipelineName 'Example - BUILD' -BranchName main -EnvironmentName TEST -OutputRoot $outputRoot -RepositoryPath $repo

        $candidatePath = Join-Path $outputRoot 'candidate'
        $baselinePath = Join-Path $outputRoot 'baseline'
        Test-Path -LiteralPath (Join-Path $candidatePath 'alm-config.psd1') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $baselinePath 'alm-config.psd1') | Should -BeTrue
        (& git -C $repo cat-file -t refs/tags/deployed/TEST).Trim() | Should -Be 'tag'
    }

    It 'leaves baseline path empty when no deployment pointer exists' {
        $global:azdoPointerMode = 'missing'
        $repo = Join-Path $TestDrive "app-repo-$([guid]::NewGuid().ToString('N'))"
        Initialize-AzDoRepositoryFixture -Path $repo -PointerMode 'missing'
        $outputRoot = Join-Path $env:AGENT_TEMPDIRECTORY 'environment-analysis-201-Job_1'
        & $script:azdoResolver -BuildPipelineName 'Example - BUILD' -BranchName main -EnvironmentName TEST -OutputRoot $outputRoot -RepositoryPath $repo
        Test-Path -LiteralPath (Join-Path $outputRoot 'candidate/alm-config.psd1') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $outputRoot 'baseline') | Should -BeFalse
        $global:LASTEXITCODE | Should -Be 0
    }

    It 'accepts the single-artifact response from the Azure DevOps artifact endpoint' {
        $global:azdoArtifactResponseMode = 'single'
        $repo = Join-Path $TestDrive "app-repo-$([guid]::NewGuid().ToString('N'))"
        Initialize-AzDoRepositoryFixture -Path $repo -PointerMode 'missing'
        $outputRoot = Join-Path $env:AGENT_TEMPDIRECTORY 'environment-analysis-204-Job_1'

        & $script:azdoResolver -BuildPipelineName 'Example - BUILD' -BranchName main -EnvironmentName TEST -OutputRoot $outputRoot -RepositoryPath $repo

        Test-Path -LiteralPath (Join-Path $outputRoot 'candidate/alm-config.psd1') | Should -BeTrue
    }

    It 'normalizes Azure DevOps ZIPs that wrap files in an artifacts directory' {
        $global:azdoPointerMode = 'missing'
        $global:azdoArtifactArchiveWrapped = $true
        $repo = Join-Path $TestDrive "app-repo-$([guid]::NewGuid().ToString('N'))"
        Initialize-AzDoRepositoryFixture -Path $repo -PointerMode 'missing'
        $outputRoot = Join-Path $env:AGENT_TEMPDIRECTORY 'environment-analysis-205-Job_1'

        & $script:azdoResolver -BuildPipelineName 'Example - BUILD' -BranchName main -EnvironmentName TEST -OutputRoot $outputRoot -RepositoryPath $repo

        Test-Path -LiteralPath (Join-Path $outputRoot 'candidate/alm-config.psd1') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $outputRoot 'candidate/artifacts/nested.txt') | Should -BeTrue
    }

    It 'resolves legacy source-commit pointers through paged successful BUILD results' {
        $global:azdoPointerMode = 'legacy'
        $repo = Join-Path $TestDrive "app-repo-$([guid]::NewGuid().ToString('N'))"
        Initialize-AzDoRepositoryFixture -Path $repo -PointerMode 'legacy'
        $outputRoot = Join-Path $env:AGENT_TEMPDIRECTORY 'environment-analysis-202-Job_1'
        & $script:azdoResolver -BuildPipelineName 'Example - BUILD' -BranchName main -EnvironmentName TEST -OutputRoot $outputRoot -RepositoryPath $repo
        Should -Invoke Invoke-WebRequest -Times 4 -Exactly
    }

    It 'rejects multiple successful BUILDs for a legacy deployment commit on one page' {
        $global:azdoPointerMode = 'legacy'
        $global:azdoDuplicateLegacyBuilds = $true
        $repo = Join-Path $TestDrive "app-repo-$([guid]::NewGuid().ToString('N'))"
        Initialize-AzDoRepositoryFixture -Path $repo -PointerMode 'legacy'
        $outputRoot = Join-Path $env:AGENT_TEMPDIRECTORY 'environment-analysis-205-Job_1'

        { & $script:azdoResolver -BuildPipelineName 'Example - BUILD' -BranchName main -EnvironmentName TEST -OutputRoot $outputRoot -RepositoryPath $repo } |
            Should -Throw '*Multiple successful BUILD runs match*'
    }

    It 'requires a dedicated directory below Agent.TempDirectory' {
        $repo = Join-Path $TestDrive "app-repo-$([guid]::NewGuid().ToString('N'))"
        Initialize-AzDoRepositoryFixture -Path $repo -PointerMode 'tag'
        $badPath = Join-Path $TestDrive 'not-agent-temp'
        { & $script:azdoResolver -BuildPipelineName 'Example - BUILD' -BranchName main -EnvironmentName TEST -OutputRoot $badPath -RepositoryPath $repo } |
            Should -Throw '*OutputRoot must be a dedicated*'
        Test-Path -LiteralPath $badPath | Should -BeFalse
    }

    It 'rejects missing successful BUILDs and invalid pointer names' {
        $global:azdoCandidateRuns = $false
        $repo = Join-Path $TestDrive "app-repo-$([guid]::NewGuid().ToString('N'))"
        Initialize-AzDoRepositoryFixture -Path $repo -PointerMode 'tag'
        $path = Join-Path $env:AGENT_TEMPDIRECTORY 'environment-analysis-203-Job_1'
        { & $script:azdoResolver -BuildPipelineName 'Example - BUILD' -BranchName main -EnvironmentName TEST -OutputRoot $path -RepositoryPath $repo } |
            Should -Throw '*No successful BUILD run*'
        { & $script:azdoResolver -BuildPipelineName 'Example - BUILD' -BranchName main -EnvironmentName 'TEST/../PROD' -OutputRoot $path -RepositoryPath $repo } |
            Should -Throw '*not valid for deployment-pointer*'
    }
}
