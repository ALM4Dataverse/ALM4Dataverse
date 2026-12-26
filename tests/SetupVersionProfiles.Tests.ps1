BeforeDiscovery {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    # The release tags are the evidence for the catalog. The profile catalog arrived in
    # v1.38.0; earlier releases have no catalog of their own to compare with.
    $releaseTags = @(& git -C $repoRoot tag --list 'v*' 2>$null | Where-Object { $_ -cmatch '^v\d+\.\d+\.\d+(\.\d+)?$' })
    if ($env:GITHUB_REF_TYPE -eq 'tag' -and $env:GITHUB_REF_NAME -cmatch '^v\d+\.\d+\.\d+(\.\d+)?$') {
        # A release run checks one version. Newer tags exist when an older release is run
        # again or a hotfix is published, and that code can't describe them.
        $releaseTags = @($releaseTags | Where-Object { [version]$_.Substring(1) -le [version]$env:GITHUB_REF_NAME.Substring(1) }) + $env:GITHUB_REF_NAME
    }
    $releaseTags = @($releaseTags | Sort-Object -Unique { [version]$_.Substring(1) } | Where-Object { [version]$_.Substring(1) -ge [version]'1.38.0' })
    $script:releaseCases = @($releaseTags | ForEach-Object { @{ Tag = $_ } })
    $script:isUpstreamCi = $env:GITHUB_ACTIONS -eq 'true' -and $env:GITHUB_REPOSITORY -eq 'ALM4Dataverse/ALM4Dataverse'
}

BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'setup/common/shared-template-version.ps1')
    . (Join-Path $script:repoRoot 'setup/common/version-profiles.ps1')
}

Describe 'Released versions' {
    It 'has the release tags to compare with in the upstream repository' -Skip:(-not $script:isUpstreamCi) -TestCases @{ TagCount = $script:releaseCases.Count } {
        $TagCount | Should -BeGreaterThan 0 -Because 'these checks need a checkout with every tag (fetch-depth: 0)'
    }

    It 'describes <Tag> exactly as that release does' -Skip:($script:releaseCases.Count -eq 0) -ForEach $script:releaseCases {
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

    It 'sends a newer release to its own setup instead of downgrading it' {
        $state = Resolve-AlmSetupVersionState -Ref 'v99.0.0'
        $state.Supported | Should -BeFalse
        $state.Floating | Should -BeFalse
        $state.Warnings -join ' ' | Should -Match "newer than this version.*from the 'v99.0.0' release"
        { Invoke-SetupVersionPreflight -Ref 'v99.0.0' } | Should -Throw "*newer than this version*"
        Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'v99.0.0') -Capability 'core' -FeatureName 'Setup' | Should -Match 'newer than this version'
    }

    It 'does not treat <Ref> as a release' -ForEach @(@{ Ref = 'v1.57' }, @{ Ref = 'v1.57.1-contoso' }, @{ Ref = '1.57.1' }, @{ Ref = 'v1.30.0' }, @{ Ref = 'V1.57.1' }, @{ Ref = 'v01.57.1' }, @{ Ref = 'v1.057.1' }) {
        (Resolve-AlmVersionProfile -Ref $Ref).Supported | Should -BeFalse
    }

}

Describe 'Version choices' {
    # These rules don't depend on what a particular release supports, so they use a small
    # fixed catalog. The real one changes with every capability and release.
    BeforeAll {
        function Get-TestCatalog {
            param([string]$Latest, [string]$CurrentFirst, [string]$CurrentTemplate)
            $catalog = [ordered]@{}
            foreach ($row in @(@('1.0.0', '1.0.0', '1'), @('1.1.0', '1.2.0', '2'), @('1.3.0', '1.3.4', '2'), @('1.4.0', '1.5.0', '3'))) {
                $catalog["v$($row[1])"] = @{ Label = "v$($row[1])"; FirstVersion = $row[0]; ReleaseVersion = $row[1]; TemplateVersion = $row[2]; Floating = $false; Capabilities = @("since-$($row[0])") }
            }
            $catalog['current'] = @{ Label = "v$Latest"; FirstVersion = $CurrentFirst; ReleaseVersion = $Latest; TemplateVersion = $CurrentTemplate; Floating = $true; Capabilities = @("since-$CurrentFirst"); Aliases = @('main', 'stable') }
            return $catalog
        }
    }

    BeforeEach {
        Mock Get-AlmLatestReleaseVersion { '1.7.0' }
        Mock Get-AlmSharedTemplateVersion { '3' }
        Mock Get-AlmVersionProfileCatalog { Get-TestCatalog -Latest '1.7.0' -CurrentFirst '1.6.0' -CurrentTemplate '3' }
    }

    It 'offers <Ref> only newer releases: <Expected>' -ForEach @(
        @{ Ref = 'v1.0.0'; Expected = @('v1.2.0', 'v1.3.4', 'v1.5.0', 'v1.7.0') }
        @{ Ref = 'v1.3.2'; Expected = @('v1.3.4', 'v1.5.0', 'v1.7.0') }
        @{ Ref = 'v1.6.0'; Expected = @('v1.7.0') }
        @{ Ref = 'v1.7.0'; Expected = @() }
        @{ Ref = 'v99.0.0'; Expected = @() }
        @{ Ref = 'main'; Expected = @() }
    ) {
        @((Resolve-AlmSetupVersionState -Ref $Ref).UpgradeOptions | ForEach-Object { $_.Label }) | Should -Be $Expected
    }

    It 'offers a commit only the newest release, and assumes only the features its template version guarantees' {
        $commit = Resolve-AlmVersionProfile -Ref ('a' * 40) -CallerTemplateVersion '2'
        $commit.Supported | Should -BeTrue
        $commit.Floating | Should -BeFalse
        $commit.Capabilities | Should -Be @('since-1.1.0')
        @(Get-AlmVersionProfileUpgradeOptions -VersionProfile $commit | ForEach-Object { $_.Label }) | Should -Be @('v1.7.0')
    }

    It 'offers the latest release as the pin for a moving branch' {
        $state = Resolve-AlmSetupVersionState -Ref 'main'
        $state.PinOptions | Should -Be @('v1.7.0')
        $pinChoices = @(Get-AlmSetupVersionChoices -VersionState $state | Where-Object { $_.Action -eq 'Pin' })
        $pinChoices.Count | Should -Be 1
        $pinChoices[0].Ref | Should -Be 'v1.7.0'
    }

    It 'hides a pin target whose release uses a different shared template version' {
        $state = Resolve-AlmSetupVersionState -Ref 'main' -TemplateVersion '2'
        @($state.PinOptions).Count | Should -Be 0
        @(Get-AlmSetupVersionChoices -VersionState $state -TemplateVersion '2' | Where-Object { $_.Action -eq 'Pin' }) | Should -BeNullOrEmpty
    }

    It 'lists only upgrades this setup can generate' {
        $choices = @(Get-AlmSetupVersionChoices -VersionState (Resolve-AlmSetupVersionState -Ref 'v1.0.0'))
        @($choices | ForEach-Object { $_.Action }) | Should -Be @('Upgrade', 'Upgrade')
        $choices[0].Label | Should -Be 'Upgrade and pin to v1.7.0 (latest)'
        $older = @(Get-AlmSetupVersionChoices -VersionState (Resolve-AlmSetupVersionState -Ref 'v1.0.0') -TemplateVersion '2' | Where-Object { $_.Action -eq 'Upgrade' })
        @($older | ForEach-Object { $_.Ref }) | Should -Be @('v1.3.4', 'v1.2.0')
    }

    It 'offers to keep a version only when this setup can generate files for it' {
        $state = Resolve-AlmSetupVersionState -Ref 'v1.0.0'
        $template = [string]$state.TemplateVersion
        @(Get-AlmSetupVersionChoices -VersionState $state -TemplateVersion $template | ForEach-Object { $_.Action }) | Should -Contain 'Keep'
        @(Get-AlmSetupVersionChoices -VersionState $state -TemplateVersion ([string]([int]$template + 1)) | ForEach-Object { $_.Action }) | Should -Not -Contain 'Keep'
    }

    It 'writes <Ref> as <Expected> for <Provider>' -ForEach @(
        @{ Provider = 'azDO'; Ref = 'v1.5.0'; Expected = 'refs/tags/v1.5.0' }
        @{ Provider = 'azDO'; Ref = 'refs/tags/v1.5.0'; Expected = 'refs/tags/v1.5.0' }
        @{ Provider = 'azDO'; Ref = 'stable'; Expected = 'stable' }
        @{ Provider = 'azDO'; Ref = ('a' * 40); Expected = ('a' * 40) }
        @{ Provider = 'GitHub'; Ref = 'v1.5.0'; Expected = 'v1.5.0' }
    ) {
        ConvertTo-AlmSharedVersionRef -Provider $Provider -Ref $Ref | Should -Be $Expected
    }

    It 'does not identify a newly chosen commit from files generated for the previous version' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $root
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') "@{ ref = 'v1.0.0' }"
        Mock Get-AlmCallerTemplateVersion { '1' }
        Mock Get-AlmSharedTemplateVersion { '4' }
        function Get-OptionalAlmConfigForSetup { param($ConfigPath) $null = $ConfigPath }
        Mock Get-OptionalAlmConfigForSetup { Import-PowerShellDataFile -LiteralPath $ConfigPath }
        Get-AlmSetupTemplateVersionForRef -RepositoryRoot $root -Ref ('a' * 40) | Should -Be '4'
        Get-AlmSetupTemplateVersionForRef -RepositoryRoot $root -Ref 'v1.0.0' | Should -Be '1'
        Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') "@{ ref = '$('a' * 40)' }"
        Get-AlmSetupTemplateVersionForRef -RepositoryRoot $root -Ref ('a' * 40) | Should -Be '1'
    }

    It 'does not offer unreleased changes as a version to pin' {
        Mock Get-AlmLatestReleaseVersion { '1.5.0' }
        Mock Get-AlmSharedTemplateVersion { '4' }
        Mock Get-AlmVersionProfileCatalog { Get-TestCatalog -Latest '1.5.0' -CurrentFirst '1.6.0' -CurrentTemplate '4' }
        @(Get-AlmSupportedVersionProfiles)[-1].Label | Should -Be 'v1.5.0'
        (Resolve-AlmVersionProfile -Ref 'main').PinOptions | Should -Be @('v1.5.0')
        @((Resolve-AlmSetupVersionState -Ref 'main').PinOptions).Count | Should -Be 0
    }
}

Describe 'Setup version pin generation compatibility' {
    BeforeAll {
        $script:runningTemplateVersion = Get-AlmSharedTemplateVersion
        $script:pinnedTemplateVersion = [string](Get-AlmVersionProfileCatalog)['v1.37.1'].TemplateVersion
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

        # Setup in these releases doesn't recognize its own version, so don't recommend it.
        $selfRejecting = Get-AlmSetupTemplateVersionMismatchMessage -VersionState (Resolve-AlmSetupVersionState -Ref 'v1.53.1') -TemplateVersion $script:runningTemplateVersion
        $selfRejecting | Should -Match 'Choose a version that uses template version'
        $selfRejecting | Should -Not -Match 'Run setup from'
    }

    It 'accepts a pinned release that matches this setup template version' {
        $state = Resolve-AlmSetupVersionState -Ref 'v1.37.1'

        Get-AlmSetupTemplateVersionMismatchMessage -VersionState $state -TemplateVersion $script:pinnedTemplateVersion | Should -Be ''
        Get-AlmSetupTemplateVersionMismatchMessage -VersionState (Resolve-AlmSetupVersionState -Ref 'v1.57.1') -TemplateVersion '15' | Should -Be ''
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
