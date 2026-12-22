BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'setup/common/shared-template-version.ps1')
    . (Join-Path $script:repoRoot 'setup/common/version-profiles.ps1')
}

Describe 'Setup version pin generation compatibility' {
    BeforeAll {
        $catalog = Get-AlmVersionProfileCatalog
        $script:runningTemplateVersion = Get-AlmSharedTemplateVersion
        $script:pinnedTemplateVersion = [string]$catalog['v1.37.1'].TemplateVersion
    }

    It 'hides a pin target whose release uses a different shared template version' {
        $script:runningTemplateVersion | Should -Not -Be $script:pinnedTemplateVersion

        $state = Resolve-AlmSetupVersionState -Ref 'main'
        $state.PinOptions | Should -Not -Contain 'v1.37.1'
        @(Get-AlmSetupVersionChoices -VersionState $state | Where-Object { $_.Action -eq 'Pin' }) | Should -BeNullOrEmpty
    }

    It 'offers the pin when this setup generates the release template version' {
        $state = Resolve-AlmSetupVersionState -Ref 'main' -TemplateVersion $script:pinnedTemplateVersion
        $state.PinOptions | Should -Contain 'v1.37.1'
        $pinChoices = @(Get-AlmSetupVersionChoices -VersionState $state -TemplateVersion $script:pinnedTemplateVersion |
                Where-Object { $_.Action -eq 'Pin' })

        $pinChoices.Count | Should -Be 1
        $pinChoices[0].Ref | Should -Be 'v1.37.1'
    }

    It 'reports an actionable mismatch for a pinned release this setup cannot generate' {
        $state = Resolve-AlmSetupVersionState -Ref 'v1.37.1'

        $message = Get-AlmSetupTemplateVersionMismatchMessage -VersionState $state -TemplateVersion $script:runningTemplateVersion

        $message | Should -Match 'v1\.37\.1'
        $message | Should -Match "template version $([regex]::Escape($script:pinnedTemplateVersion))"
        $message | Should -Match "template version $([regex]::Escape($script:runningTemplateVersion))"
        $message | Should -Match 'Run setup from the v1\.37\.1 release'
    }

    It 'accepts a pinned release that matches this setup template version' {
        $state = Resolve-AlmSetupVersionState -Ref 'v1.37.1'

        Get-AlmSetupTemplateVersionMismatchMessage -VersionState $state -TemplateVersion $script:pinnedTemplateVersion | Should -Be ''
    }

    It 'checks template compatibility before <EntryPoint> writes generated files' -ForEach @(
        @{ EntryPoint = 'setup-github.ps1'; Generator = 'Invoke-GitHubBranchAwareSetup' }
        @{ EntryPoint = 'setup-azdo.ps1'; Generator = 'Invoke-AzDoBranchAwareSetup' }
    ) {
        $content = Get-Content -LiteralPath (Join-Path $script:repoRoot $EntryPoint) -Raw
        $guardIndex = $content.IndexOf('Get-AlmSetupTemplateVersionMismatchMessage')
        $generatorIndex = $content.IndexOf($Generator)

        $guardIndex | Should -BeGreaterThan 0
        $generatorIndex | Should -BeGreaterThan $guardIndex
    }
}
