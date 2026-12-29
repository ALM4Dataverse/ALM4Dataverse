BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
}

Describe 'Release packaging' {
    It 'generates standalone installers with valid syntax and no unresolved placeholders' {
        $releaseDirectory = Join-Path $TestDrive 'release'
        & (Join-Path $repoRoot 'prepare-release.ps1') -TagName v0.0.0-test -OutputDir $releaseDirectory | Out-Null
        foreach ($name in @('setup-azdo.ps1', 'setup-github.ps1', 'setup-gitlab.ps1')) {
            $generatedPath = Join-Path $releaseDirectory $name
            $content = Get-Content -LiteralPath $generatedPath -Raw
            $bytes = [System.IO.File]::ReadAllBytes($generatedPath)
            @($bytes[0], $bytes[1], $bytes[2]) | Should -Be @(0xEF, 0xBB, 0xBF)
            $content | Should -Not -Match '__ALM4DATAVERSE_REF__|__ALM4DATAVERSE_VERSION__|__RNWOOD_DATAVERSE_VERSION__|__UPSTREAM_REPO__|__SETUP_COMMON_LIB__|__SETUP_AZDO_BOOTSTRAP_LIB__|__SETUP_AZDO_LIB__|__SETUP_GITHUB_BOOTSTRAP_LIB__|__SETUP_GITHUB_LIB__|__SETUP_GITLAB_BOOTSTRAP_LIB__|__SETUP_GITLAB_LIB__'
            $content | Should -Match '\$script:ALM4DataverseVersion = ''v0\.0\.0-test'''
            $tokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($generatedPath, [ref]$tokens, [ref]$parseErrors)
            @($parseErrors).Count | Should -Be 0
            $functionNames = @($ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst]
            }, $false).Name)
            $functionNames | Should -Contain 'Write-SetupLauncherOperationResult'
            if ($name -eq 'setup-azdo.ps1') {
                $functionNames | Should -Contain 'Install-PortableGit'
                $functionNames | Should -Contain 'Initialize-AzDoAuthentication'
                $functionNames | Should -Contain 'Get-AzDoCallerSecretVariableBlock'
                $functionNames | Should -Contain 'Get-AzDoLauncherRepositories'
            }
            elseif ($name -eq 'setup-gitlab.ps1') {
                $functionNames | Should -Contain 'Install-PortableGit'
                $functionNames | Should -Contain 'Invoke-GitLabApi'
                $functionNames | Should -Contain 'Get-GitLabAccessibleRepository'
                $functionNames | Should -Contain 'Get-GitLabDashboardSnapshot'
            }
            else {
                $functionNames | Should -Contain 'Install-PortableGitHubCli'
                $functionNames | Should -Contain 'Invoke-GhApi'
                $functionNames | Should -Contain 'Get-GitHubAccessibleRepository'
                $functionNames | Should -Contain 'Get-GitHubLauncherRepositories'
            }
        }

        $cliPackage = Join-Path $releaseDirectory 'alm4d-cli.zip'
        Test-Path -LiteralPath $cliPackage -PathType Leaf | Should -BeTrue

        $checksumsPath = Join-Path $releaseDirectory 'SHA256SUMS'
        Test-Path -LiteralPath $checksumsPath -PathType Leaf | Should -BeTrue
        $checksumEntries = @{}
        foreach ($line in @(Get-Content -LiteralPath $checksumsPath)) {
            $line | Should -Match '^[0-9a-f]{64}  [^/\\]+$'
            $hash, $assetName = $line -split '  ', 2
            $checksumEntries[$assetName] = $hash
        }
        @($checksumEntries.Keys | Sort-Object) | Should -Be @('alm4d-cli.zip', 'setup-azdo.ps1', 'setup-github.ps1', 'setup-gitlab.ps1')
        foreach ($assetName in $checksumEntries.Keys) {
            $checksumEntries[$assetName] | Should -Be ((Get-FileHash -LiteralPath (Join-Path $releaseDirectory $assetName) -Algorithm SHA256).Hash.ToLowerInvariant())
        }
        @([System.IO.File]::ReadAllBytes($checksumsPath))[0] | Should -Not -Be 0xEF

        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [System.IO.Compression.ZipFile]::OpenRead($cliPackage)
        try {
            $entries = @($archive.Entries | ForEach-Object { $_.FullName.Replace('\', '/') })
            $entries | Should -Contain 'cli/Alm4Dataverse.Cli.psd1'
            $entries | Should -Contain 'cli/bin/alm4d.ps1'
            $entries | Should -Contain 'setup/setup-common.ps1'
            $entries | Should -Contain 'pipelines/scripts/common.ps1'
            $entries | Should -Contain 'alm-config-defaults.psd1'
            $entries | Should -Contain 'setup-github.ps1'
            $entries | Should -Contain 'setup-azdo.ps1'
            $entries | Should -Contain 'setup-gitlab.ps1'
        }
        finally {
            $archive.Dispose()
        }

        Get-ChildItem -LiteralPath $releaseDirectory -Filter '*.wsb' -File | Should -BeNullOrEmpty
    }

    It 'publishes shared setup assets and updates stable only for version-tag releases' {
        $workflowPath = Join-Path $repoRoot '.github/workflows/stable-release.yml'
        $workflow = Get-Content -LiteralPath $workflowPath -Raw
        $workflow.Contains("- 'v[0-9]+.[0-9]+.[0-9]+'") | Should -BeTrue
        $workflow.Contains("- 'v[0-9]+.[0-9]+.[0-9]+.[0-9]+'") | Should -BeTrue
        $workflow | Should -Match 'prepare-release\.ps1'
        $workflow | Should -Match 'git tag -f stable'
        $workflow.Contains("name: 'setup-azdo.ps1'") | Should -BeTrue
        $workflow.Contains("name: 'setup-github.ps1'") | Should -BeTrue
        $workflow.Contains("name: 'setup-gitlab.ps1'") | Should -BeTrue
        $workflow.Contains("name: 'alm4d-cli.zip'") | Should -BeTrue
        $workflow.Contains("name: 'SHA256SUMS'") | Should -BeTrue
        $workflow | Should -Match 'CHECKSUMS_FILE=release/SHA256SUMS'
        $workflow | Should -Match '(?ms)^  validate:\s+uses: \./\.github/workflows/validation\.yml'
        $workflow | Should -Match '(?ms)^  create-stable-release:\s+needs: validate'
        $workflow | Should -Not -Match 'does not wait on Repository Validation'
        $workflow | Should -Match 'compare its SHA-256 hash with \[SHA256SUMS\]'
        $workflow.IndexOf('name: Create GitHub Release') | Should -BeLessThan $workflow.IndexOf('name: Update stable tag')
        $workflow.IndexOf('Uploaded ${assetName} as release asset') | Should -BeLessThan $workflow.IndexOf('git tag -f stable')
        $workflow | Should -Not -Match '\.wsb|WSB'
        $workflow | Should -Match 'https://alm4dataverse\.github\.io/\$\{TAG_NAME\}/getting-started/quickstart-github/'
        $workflow.Contains('ALM4Dataverse Setup and Dashboard in XrmToolBox (Recommended)') | Should -BeTrue
        $workflow.Contains('https://www.xrmtoolbox.com/plugins/Alm4Dataverse.XrmToolBox/') | Should -BeTrue
        $workflow.Contains('https://alm4dataverse.github.io/alm4dataverse-toolbox/stable/power-platform-toolbox-sideload/') | Should -BeTrue
        $workflow | Should -Match 'Power Platform ToolBox marketplace approval'
        $universalBomTrim = "TrimStart((([char]0xFEFF).ToString() + 'ï»¿').ToCharArray())"
        $workflow.Contains($universalBomTrim) | Should -BeTrue
        $workflow | Should -Not -Match 'TrimStart\(\[char\]0xFEFF\)'

        Get-ChildItem -LiteralPath $repoRoot -Filter '*.wsb' -File | Should -BeNullOrEmpty
    }

    It 'does not direct users to a floating latest release download for code execution' {
        $paths = @(
            'setup-azdo.ps1'
            'setup-github.ps1'
            'setup-gitlab.ps1'
            'README.md'
            'AGENTS.md'
            'CONTRIBUTING.md'
            'SECURITY.md'
            '.github/workflows/stable-release.yml'
        ) + @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'docs') -Filter '*.md' -Recurse | ForEach-Object {
            [System.IO.Path]::GetRelativePath($repoRoot, $_.FullName).Replace('\', '/')
        }) + @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'copy-to-your-repo') -Filter '*.md' -Recurse | ForEach-Object {
            [System.IO.Path]::GetRelativePath($repoRoot, $_.FullName).Replace('\', '/')
        })
        foreach ($relativePath in $paths) {
            $content = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw
            $content | Should -Not -Match 'releases/latest' -Because "$relativePath must pin code execution to a reviewed tag"
        }
        $tagPinnedDocs = @(
            'docs/setup/run-setup-script.md'
        )
        foreach ($relativePath in $tagPinnedDocs) {
            $content = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw
            $content | Should -Match 'releases/download/\$releaseTag'
            $content | Should -Match 'setup-(?:github|azdo|gitlab)\.ps1'
            $content | Should -Match 'SHA256SUMS'
        }
        foreach ($relativePath in $tagPinnedDocs) {
            $content = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw
            $content | Should -Match 'Get-FileHash'
            $content | Should -Match 'SHA256SUMS verification failed'
        }
    }
}
