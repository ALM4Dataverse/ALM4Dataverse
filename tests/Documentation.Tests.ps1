BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $script:documentationChecker = Join-Path $repoRoot '.github/scripts/test-documentation.ps1'
    $policy = Import-PowerShellDataFile (Join-Path $repoRoot 'scripts/powershell-validation.psd1')
    Import-Module powershell-yaml -RequiredVersion $policy.Tools['powershell-yaml']
}

Describe 'Documentation validation' {
    BeforeEach {
        $script:documentRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:documentRoot -Force | Out-Null
    }

    It 'validates repository links, examples and configuration references' {
        { & $script:documentationChecker } | Should -Not -Throw
    }

    It 'documents the effective browser test stages and first deployment mode' {
        . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
        $settings = Get-AlmPlaywrightTestConfiguration -Config @{}
        $template = Import-PowerShellDataFile (Join-Path $repoRoot 'copy-to-your-repo/alm-config.psd1')
        $reference = Get-Content (Join-Path $repoRoot 'docs/config/alm-config.md') -Raw
        $browserTests = Get-Content (Join-Path $repoRoot 'docs/usage/adding-ui-tests.md') -Raw

        # The runtime expands an empty runOn list. Comparing with the raw
        # defaults file would describe a different first run to operators.
        $stages = "@('" + ($settings.RunOn -join "', '") + "')"
        $browserTests | Should -Match ('(?m)^\| `runOn` \| Array \| `' + [regex]::Escape($stages) + '`')
        $mode = [regex]::Escape("'$($template.GitHubDeploymentPromotionMode)'")
        $reference | Should -Match ('(?m)^\| `GitHubDeploymentPromotionMode` \| String \| `' + $mode + '`')
    }

    It 'indexes build workarounds by their editor, configuration key and CLI command' {
        $reference = Get-Content (Join-Path $repoRoot 'docs/config/alm-config.md') -Raw
        $reference | Should -Match '(?m)^\| \[Build workarounds\]\(.*build-export-tuning\.md#build-concurrency-workarounds-and-version-collision-guard\) \| \[`workarounds`\]\(\.\./setup/build-export-tuning\.md#agent-file-attachment-workaround\) \| \[workaround\]\(.*cli/workaround\.md\)'
    }

    It 'accepts local anchors, escaped paths and valid fenced examples without fetching external links' {
        $target = Join-Path $script:documentRoot 'target file.md'
        Set-Content -LiteralPath $target -Value '# Target heading'
        $path = Join-Path $script:documentRoot 'valid.md'
        Set-Content -LiteralPath $path -Value @(
            '# Fixture'
            '[Local](target%20file.md#target-heading)'
            '[Self](#fixture)'
            '[Published](https://alm4dataverse.github.io/v1.47.0/faqs/#should-i-use-azure-devops-github-or-gitlab)'
            '[External](https://example.invalid/unavailable)'
            '```powershell'
            'Get-Item .'
            '```'
            '```yaml'
            'key: value'
            '```'
            '```json'
            '{"key": true}'
            '```'
        )
        { & $script:documentationChecker -Paths $path -SkipCoverage } | Should -Not -Throw
    }

    It 'rejects <Label>' -ForEach @(
        @{ Label = 'missing local files'; Text = '[Missing](missing.md)'; Message = '*missing link target*' }
        @{ Label = 'missing heading anchors'; Text = "# Fixture`n[Missing](#missing)"; Message = '*missing heading*' }
        @{ Label = 'missing published documentation pages'; Text = '[Missing](https://alm4dataverse.github.io/v1.47.0/not-a-page/)'; Message = '*missing documentation site page*' }
        @{ Label = 'missing published heading anchors'; Text = '[Missing](https://alm4dataverse.github.io/v1.47.0/faqs/#not-a-heading)'; Message = '*missing documentation site heading*' }
        @{ Label = 'malformed PowerShell'; Text = (@('```powershell', 'if (', '```') -join "`n"); Message = '*invalid powershell example*' }
        @{ Label = 'malformed YAML'; Text = (@('```yaml', 'key: [unclosed', '```') -join "`n"); Message = '*invalid yaml example*' }
        @{ Label = 'malformed JSON'; Text = (@('```json', '{invalid', '```') -join "`n"); Message = '*invalid json example*' }
    ) {
        $path = Join-Path $script:documentRoot 'invalid.md'
        Set-Content -LiteralPath $path -Value $Text
        { & $script:documentationChecker -Paths $path -SkipCoverage } | Should -Throw $Message
    }

    It 'points README documentation links at floating pages on the published site' {
        $readme = Get-Content -LiteralPath (Join-Path $repoRoot 'README.md') -Raw
        @([regex]::Matches($readme, '\]\(docs/[^)]*\.md(?:#[^)]*)?\)')).Count | Should -Be 0
        $siteLinks = @([regex]::Matches($readme, '\]\((https://alm4dataverse\.github\.io/[^)]+)\)') |
            ForEach-Object { $_.Groups[1].Value })
        $siteLinks.Count | Should -BeGreaterThan 0
        foreach ($link in $siteLinks) {
            if ($link -eq 'https://alm4dataverse.github.io/') { continue }
            # Project sections such as /alm4dataverse-toolbox/ have their own
            # floating /stable/ version alongside the main site's /stable/ pages.
            $link | Should -Match '^https://alm4dataverse\.github\.io/(?:[^/]+/)?stable/'
        }
    }
}
