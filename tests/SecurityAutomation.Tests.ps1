BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $script:repoRoot = $repoRoot
}

Describe 'Repository security automation' {
    It 'requires maintainer review for privileged automation paths in CODEOWNERS' {
        $codeownersPath = Join-Path $script:repoRoot '.github/CODEOWNERS'
        Test-Path -LiteralPath $codeownersPath -PathType Leaf | Should -BeTrue
        $ownersByPattern = @{}
        foreach ($line in @(Get-Content -LiteralPath $codeownersPath)) {
            $trimmed = $line.Trim()
            if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed.StartsWith('#')) { continue }
            $parts = $trimmed -split '\s+', 2
            $ownersByPattern[$parts[0]] = $parts[1].Trim()
        }
        foreach ($requiredPattern in @(
            '/.github/workflows/'
            '/.github/actions/'
            '/.github/agents/'
            '/.github/skills/'
            '/.agents/skills/'
            '/setup-*'
            '/setup/'
            '/pipelines/scripts/'
            '/scripts/'
        )) {
            $ownersByPattern.ContainsKey($requiredPattern) | Should -BeTrue -Because "CODEOWNERS must cover $requiredPattern"
            $ownersByPattern[$requiredPattern] | Should -Match '^@[A-Za-z0-9-]+/[A-Za-z0-9._-]+$'
        }
    }

    It 'runs a pinned checksum-verified gitleaks scan and includes it in required validation' {
        $workflowPath = Join-Path $script:repoRoot '.github/workflows/validation.yml'
        $workflow = Get-Content -LiteralPath $workflowPath -Raw
        $workflow | Should -Match '(?m)^  workflow_call:'
        $workflow | Should -Match '(?m)^  secret-scan:'
        $workflow.Contains('version=8.30.1') | Should -BeTrue
        $workflow.Contains('gitleaks_${version}_linux_x64.tar.gz') | Should -BeTrue
        $workflow.Contains('551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb') | Should -BeTrue
        $workflow.Contains('sha256sum --check --status') | Should -BeTrue
        $workflow.Contains('gitleaks dir . --config .gitleaks.toml --no-banner --redact --verbose') | Should -BeTrue
        $workflow.Contains('needs: [secret-scan, validate-powershell, validate-github-actions]') | Should -BeTrue
        $workflow.Contains('SECRET_SCAN_RESULT: ${{ needs.secret-scan.result }}') | Should -BeTrue
        $workflow.Contains('test "$SECRET_SCAN_RESULT" = success') | Should -BeTrue
        $workflow | Should -Match 'https://github\.com/gitleaks/gitleaks/releases/download/v\$\{version\}/\$\{archive\}'
        $workflow | Should -Not -Match 'gitleaks/releases/latest'
    }

    It 'extends default gitleaks rules with narrow documented placeholder allowlists' {
        $configPath = Join-Path $script:repoRoot '.gitleaks.toml'
        Test-Path -LiteralPath $configPath -PathType Leaf | Should -BeTrue
        $config = Get-Content -LiteralPath $configPath -Raw
        $config | Should -Match '(?ms)^\[extend\]\s+useDefault\s*=\s*true'
        $allowlistBlocks = @([regex]::Matches($config, '(?ms)^\[\[allowlists\]\]\s*(.*?)(?=^\[\[allowlists\]\]|\z)') |
            ForEach-Object { $_.Groups[1].Value })
        $allowlistBlocks.Count | Should -Be 2
        $placeholderBlocks = @($allowlistBlocks | Where-Object { $_ -match 'fake\|dummy\|placeholder\|sample' })
        $placeholderBlocks.Count | Should -Be 1
        $placeholderBlock = $placeholderBlocks[0]
        $placeholderBlock | Should -Match 'secret\|token\|password\|key\|credential'
        $placeholderBlock | Should -Not -Match 'regexTarget\s*=\s*"line"'
        $placeholderBlock.Contains("'''(?i)^(?:fake|dummy|placeholder|sample)") | Should -BeTrue
        $placeholderBlock.Contains('(?:[-_][a-z0-9]+)*$''') | Should -BeTrue
        $config.Contains('Invoke-Alm4dCli -Arguments') | Should -BeTrue
        $config | Should -Not -Match '(?m)^\s*paths\s*='
        $config.Contains("path = '''^tests/CliOperations\.Tests\.ps1$'''") | Should -BeTrue
        $config.Contains("'''^\s*") | Should -BeTrue
        $config.Contains('$auth') | Should -BeTrue
        $config.Contains('Invoke-Alm4dCli -Arguments') | Should -BeTrue
        $config.Contains('-StateDir \$StateDir\s*$') | Should -BeTrue
        ([regex]::Matches($config, '(?m)^\s*path\s*=')).Count | Should -Be 1
        ([regex]::Matches($config, 'regexTarget\s*=\s*"line"')).Count | Should -Be 1
    }

    It 'keeps Dependabot on manifest ecosystems and documents every dependency surface' {
        $dependabot = Get-Content -LiteralPath (Join-Path $script:repoRoot '.github/dependabot.yml') -Raw
        $dependabot.Contains('package-ecosystem: "devcontainers"') | Should -BeTrue
        $dependabot.Contains('package-ecosystem: "github-actions"') | Should -BeTrue
        $dependabot.Contains('.github/contributing/maintainers.md#dependency-coverage') | Should -BeTrue

        $maintainers = Get-Content -LiteralPath (Join-Path $script:repoRoot '.github/contributing/maintainers.md') -Raw
        $maintainers | Should -Match '(?m)^### Dependency Coverage'
        foreach ($surface in @(
            'PAC CLI'
            'Screenshot-capture NuGet packages'
            'Screenshot-capture Playwright npm tooling'
            'Bootstrap downloads'
            'scripts/powershell-validation.psd1'
            'gitleaks 8.30.1'
            'Validation and Copilot workflow toolchains'
            '`pip` installer'
            'Dockerfile'
        )) {
            $maintainers.Contains($surface) | Should -BeTrue -Because "dependency coverage must document $surface"
        }
    }

    It 'pins the devcontainer base image by digest and keeps feature artifacts digest-locked' {
        $devContainerPath = Join-Path $script:repoRoot '.devcontainer/devcontainer.json'
        $options = [System.Text.Json.JsonDocumentOptions]::new()
        $options.CommentHandling = [System.Text.Json.JsonCommentHandling]::Skip
        $options.AllowTrailingCommas = $true
        $document = [System.Text.Json.JsonDocument]::Parse((Get-Content -LiteralPath $devContainerPath -Raw), $options)
        try {
            $image = $document.RootElement.GetProperty('image').GetString()
            $powerShellRuntime = $document.RootElement.GetProperty('features').
                GetProperty('ghcr.io/devcontainers/features/powershell:2').
                GetProperty('version').GetString()
        }
        finally {
            $document.Dispose()
        }

        $image | Should -Match '^mcr\.microsoft\.com/devcontainers/base:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}$'
        $powerShellRuntime | Should -Match '^(?:latest|stable|lts|preview|none|\d+\.\d+(?:\.\d+)?)$'
        $lock = Get-Content -LiteralPath (Join-Path $script:repoRoot '.devcontainer/devcontainer-lock.json') -Raw | ConvertFrom-Json
        $powerShellFeature = $lock.features.'ghcr.io/devcontainers/features/powershell:2'
        $powerShellFeature.resolved | Should -Match '^ghcr\.io/devcontainers/features/powershell@sha256:[0-9a-f]{64}$'
        $powerShellFeature.integrity | Should -Match '^sha256:[0-9a-f]{64}$'
        $powerShellFeature.version | Should -Match '^\d+\.\d+\.\d+$'
    }
}
