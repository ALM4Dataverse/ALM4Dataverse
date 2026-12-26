BeforeDiscovery {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'The test definitions below read these values during discovery.')]
    param()
    $repoRoot = Split-Path $PSScriptRoot -Parent
    # The release tags are the evidence for the catalog. The profile catalog arrived in
    # v1.38.0; earlier releases have no catalog of their own to compare with.
    $releaseTags = @(& git -C $repoRoot tag --list 'v*' 2>$null | Where-Object { $_ -cmatch '^v\d+\.\d+\.\d+(\.\d+)?$' })
    if ($env:GITHUB_REF_TYPE -eq 'tag' -and $env:GITHUB_REF_NAME -cmatch '^v\d+\.\d+\.\d+(\.\d+)?$') { $releaseTags += $env:GITHUB_REF_NAME }
    $releaseTags = @($releaseTags | Sort-Object -Unique { [version]$_.Substring(1) } | Where-Object { [version]$_.Substring(1) -ge [version]'1.38.0' })
    $releaseCases = @($releaseTags | ForEach-Object { @{ Tag = $_ } })
    $isUpstreamCi = $env:GITHUB_ACTIONS -eq 'true' -and $env:GITHUB_REPOSITORY -eq 'ALM4Dataverse/ALM4Dataverse'
}

BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'setup/common/shared-template-version.ps1')
    . (Join-Path $script:repoRoot 'setup/common/version-profiles.ps1')
    $script:latestTag = "v$(Get-AlmLatestReleaseVersion)"
}

Describe 'Released versions' {
    It 'has the release tags to compare with in the upstream repository' -Skip:(-not $isUpstreamCi) -TestCases @{ TagCount = $releaseCases.Count } {
        $TagCount | Should -BeGreaterThan 0 -Because 'these checks need a checkout with every tag (fetch-depth: 0)'
    }

    It 'describes <Tag> exactly as that release does' -Skip:($releaseCases.Count -eq 0) -ForEach $releaseCases {
        [version]$Tag.Substring(1) | Should -BeLessOrEqual ([version](Get-AlmLatestReleaseVersion)) -Because 'Get-AlmLatestReleaseVersion must be set to a version before its tag is pushed. See Version Profiles in .github/contributing/maintainers.md'

        $source = @(& git -C $script:repoRoot show "${Tag}:setup/common/version-profiles.ps1" 2>$null) -join "`n"
        if (-not $source) { $source = Get-Content -LiteralPath (Join-Path $script:repoRoot 'setup/common/version-profiles.ps1') -Raw }
        $released = & { . ([scriptblock]::Create($source)); (Get-AlmVersionProfileCatalog)['current'] }

        $resolved = Resolve-AlmVersionProfile -Ref $Tag
        $resolved.Supported | Should -BeTrue
        $resolved.Floating | Should -BeFalse
        $resolved.Label | Should -Be $Tag
        $freeze = "a later change must not alter what $Tag supports. Add a fixed profile that ends at $Tag before changing the current profile"
        $resolved.TemplateVersion | Should -Be ([string]$released.TemplateVersion) -Because $freeze
        (@($resolved.Capabilities | Sort-Object) -join ',') | Should -Be (@($released.Capabilities | Sort-Object) -join ',') -Because $freeze
        @($resolved.PinOptions) | Should -Be @($Tag)
    }

    It 'covers each version with one profile, in ascending order' {
        $previous = [version]'0.0.0'
        foreach ($entry in (Get-AlmVersionProfileCatalog).Values) {
            [version]$entry.FirstVersion | Should -BeGreaterThan $previous
            $previous = [version]$entry.ReleaseVersion
        }
    }

    It 'gives the current profile the template version this setup generates' {
        (Get-AlmVersionProfileCatalog)['current'].TemplateVersion | Should -Be (Get-AlmSharedTemplateVersion)
    }

    It 'never offers an older release as an upgrade' {
        foreach ($release in @(Get-AlmSupportedVersionProfiles)) {
            $options = @((Resolve-AlmSetupVersionState -Ref $release.Label).UpgradeOptions)
            foreach ($option in $options) { $option.ReleaseVersion | Should -BeGreaterThan $release.ReleaseVersion }
        }
        @((Resolve-AlmSetupVersionState -Ref $script:latestTag).UpgradeOptions).Count | Should -Be 0
        @((Resolve-AlmSetupVersionState -Ref 'v99.0.0').UpgradeOptions).Count | Should -Be 0
        @((Resolve-AlmSetupVersionState -Ref 'v1.57.1').UpgradeOptions | ForEach-Object { $_.Label }) | Should -Be @($script:latestTag)
    }

    It 'sends a newer release to its own setup instead of downgrading it' {
        $state = Resolve-AlmSetupVersionState -Ref 'v99.0.0'
        $state.Supported | Should -BeFalse
        $state.Floating | Should -BeFalse
        $state.Warnings -join ' ' | Should -Match "newer than this version.*from the 'v99.0.0' release"
        { Invoke-SetupVersionPreflight -Ref 'v99.0.0' } | Should -Throw "*newer than this version*"
        Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'v99.0.0') -Capability 'core' -FeatureName 'Setup' | Should -Match 'newer than this version'
    }

    It 'does not treat <Ref> as a release' -ForEach @(@{ Ref = 'v1.57' }, @{ Ref = 'v1.57.1-contoso' }, @{ Ref = '1.57.1' }, @{ Ref = 'v1.30.0' }, @{ Ref = 'V1.57.1' }) {
        (Resolve-AlmVersionProfile -Ref $Ref).Supported | Should -BeFalse
    }

    It 'recognizes a commit by the template version of its generated files' {
        $current = Resolve-AlmVersionProfile -Ref ('a' * 40) -CallerTemplateVersion (Get-AlmSharedTemplateVersion)
        $current.Supported | Should -BeTrue
        $current.Floating | Should -BeFalse
        # Several releases share template version 13, so only the features all of them have are assumed.
        (Resolve-AlmVersionProfile -Ref ('a' * 40) -CallerTemplateVersion '13').Capabilities | Should -Not -Contain 'static-analysis'
    }

    It 'does not offer unreleased changes as a version to pin' {
        Mock Get-AlmLatestReleaseVersion { '1.53.1' }
        @(Get-AlmSupportedVersionProfiles)[-1].Label | Should -Be 'v1.53.1'
        (Resolve-AlmVersionProfile -Ref 'main').PinOptions | Should -Be @('v1.53.1')
        @((Resolve-AlmSetupVersionState -Ref 'main').PinOptions).Count | Should -Be 0
    }
}

Describe 'Setup version pin generation compatibility' {
    BeforeAll {
        $script:runningTemplateVersion = Get-AlmSharedTemplateVersion
        $script:pinnedTemplateVersion = [string](Get-AlmVersionProfileCatalog)['v1.37.1'].TemplateVersion
    }

    It 'offers the latest release as the pin for a moving branch' {
        $state = Resolve-AlmSetupVersionState -Ref 'main'
        $state.PinOptions | Should -Be @($script:latestTag)
        $pinChoices = @(Get-AlmSetupVersionChoices -VersionState $state | Where-Object { $_.Action -eq 'Pin' })
        $pinChoices.Count | Should -Be 1
        $pinChoices[0].Ref | Should -Be $script:latestTag
    }

    It 'hides a pin target whose release uses a different shared template version' {
        $state = Resolve-AlmSetupVersionState -Ref 'main' -TemplateVersion $script:pinnedTemplateVersion
        @($state.PinOptions).Count | Should -Be 0
        @(Get-AlmSetupVersionChoices -VersionState $state -TemplateVersion $script:pinnedTemplateVersion | Where-Object { $_.Action -eq 'Pin' }) | Should -BeNullOrEmpty
    }

    It 'lists only upgrades this setup can generate' {
        $choices = @(Get-AlmSetupVersionChoices -VersionState (Resolve-AlmSetupVersionState -Ref 'v1.26.1'))
        @($choices | ForEach-Object { $_.Action }) | Should -Be @('Upgrade', 'Keep')
        $choices[0].Label | Should -Be "Upgrade and pin to $script:latestTag (latest)"
        $older = @(Get-AlmSetupVersionChoices -VersionState (Resolve-AlmSetupVersionState -Ref 'v1.26.1') -TemplateVersion '13' | Where-Object { $_.Action -eq 'Upgrade' })
        @($older | ForEach-Object { $_.Ref }) | Should -Be @('v1.53.1', 'v1.50.0', 'v1.49.2')
    }

    It 'names the first release that has a feature' {
        Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1') -Capability 'playwright' -FeatureName 'Configure UI tests' | Should -Match 'v1\.44\.0 or later'
        Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1') -Capability 'package-deployer' -FeatureName 'Package Deployer' | Should -Match 'v1\.54\.0 or later'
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
        Get-AlmSetupTemplateVersionMismatchMessage -VersionState (Resolve-AlmSetupVersionState -Ref 'v1.57.1') | Should -Be ''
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
