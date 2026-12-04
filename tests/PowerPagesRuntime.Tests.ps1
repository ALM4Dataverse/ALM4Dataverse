BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')

    function New-TestSiteConfig {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper builds an in-memory table.')]
        param([hashtable]$Overrides = @{})
        $entry = @{ name = 'Portal'; path = 'pages/portal'; websiteId = '11111111-1111-1111-1111-111111111111' }
        foreach ($key in $Overrides.Keys) { $entry[$key] = $Overrides[$key] }
        return @{ classicPowerPagesSites = @($entry) }
    }
}

Describe 'Classic Power Pages runtime helpers' {
    BeforeEach {
        $script:root = Join-Path ([IO.Path]::GetTempPath()) "pages-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory -Path (Join-Path $script:root 'pages/portal/deployment-profiles') -Force | Out-Null
    }
    AfterEach {
        Remove-Item -LiteralPath $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    Context 'Get-AlmClassicPowerPagesSite' {
        It 'returns nothing when the key is absent' {
            @(Get-AlmClassicPowerPagesSite -Config @{} -BaseDirectory $script:root).Count | Should -Be 0
        }

        It 'normalizes defaults and profile maps' {
            $config = New-TestSiteConfig @{ deploymentProfiles = @{ '*' = 'default'; PROD = 'prod' } }
            $site = @(Get-AlmClassicPowerPagesSite -Config $config -BaseDirectory $script:root)[0]
            $site.ModelVersion | Should -Be 1
            $site.RelativePath | Should -Be 'pages/portal'
            $site.DeploymentProfiles['PROD'] | Should -Be 'prod'
        }

        It 'rejects <Case>' -ForEach @(
            @{ Case = 'a path outside the repository'; Overrides = @{ path = '../escape' }; Message = '*stay within*' }
            @{ Case = 'a bad website id'; Overrides = @{ websiteId = 'nope' }; Message = '*websiteId*' }
            @{ Case = 'an unsupported model version'; Overrides = @{ modelVersion = 3 }; Message = '*modelVersion*' }
            @{ Case = 'a profile name that is a path'; Overrides = @{ deploymentProfiles = @{ '*' = '..\x' } }; Message = '*profile name*' }
            @{ Case = 'a missing folder'; Overrides = @{ path = 'pages/missing' }; Message = '*does not exist*' }
        ) {
            { Get-AlmClassicPowerPagesSite -Config (New-TestSiteConfig $Overrides) -BaseDirectory $script:root } | Should -Throw $Message
        }

        It 'allows a missing folder for the first export' {
            $config = New-TestSiteConfig @{ path = 'pages/new' }
            { Get-AlmClassicPowerPagesSite -Config $config -BaseDirectory $script:root -AllowMissingPath } | Should -Not -Throw
        }

        It 'rejects duplicate names' {
            $config = New-TestSiteConfig
            $config.classicPowerPagesSites += @{ name = 'portal'; path = 'pages/other'; websiteId = '22222222-2222-2222-2222-222222222222' }
            { Get-AlmClassicPowerPagesSite -Config $config -BaseDirectory $script:root -AllowMissingPath } | Should -Throw '*duplicate*'
        }
    }

    Context 'Resolve-ClassicPowerPagesDeploymentProfile' {
        BeforeEach {
            $script:siteRoot = Join-Path $script:root 'pages/portal'
            foreach ($name in 'prod', 'test') {
                Set-Content -LiteralPath (Join-Path $script:siteRoot "deployment-profiles/$name.deployment.yml") -Value ''
            }
        }

        It 'prefers the explicit environment mapping, case-insensitively' {
            $site = [pscustomobject]@{ Name = 'Portal'; DeploymentProfiles = @{ '*' = 'test'; prod = 'prod' } }
            Resolve-ClassicPowerPagesDeploymentProfile -Site $site -EnvironmentName 'PROD' -SiteRoot $script:siteRoot | Should -Be 'prod'
        }

        It 'falls back to the wildcard, then the lower-cased environment convention, then PAC default' {
            $withWildcard = [pscustomobject]@{ Name = 'Portal'; DeploymentProfiles = @{ '*' = 'test' } }
            Resolve-ClassicPowerPagesDeploymentProfile -Site $withWildcard -EnvironmentName 'UAT' -SiteRoot $script:siteRoot | Should -Be 'test'
            $none = [pscustomobject]@{ Name = 'Portal'; DeploymentProfiles = @{} }
            Resolve-ClassicPowerPagesDeploymentProfile -Site $none -EnvironmentName 'TEST' -SiteRoot $script:siteRoot | Should -Be 'test'
            Resolve-ClassicPowerPagesDeploymentProfile -Site $none -EnvironmentName 'UAT' -SiteRoot $script:siteRoot | Should -BeNullOrEmpty
            Resolve-ClassicPowerPagesDeploymentProfile -Site $none -EnvironmentName '' -SiteRoot $script:siteRoot | Should -BeNullOrEmpty
        }

        It 'fails when a mapped profile file is missing' {
            $site = [pscustomobject]@{ Name = 'Portal'; DeploymentProfiles = @{ UAT = 'uat' } }
            { Resolve-ClassicPowerPagesDeploymentProfile -Site $site -EnvironmentName 'UAT' -SiteRoot $script:siteRoot } | Should -Throw '*uat.deployment.yml*'
        }
    }

    Context 'Copy-ClassicPowerPagesSiteContent' {
        It 'keeps manifest.yml and profiles but drops environment manifests' {
            $source = Join-Path $script:root 'pages/portal'
            Set-Content -LiteralPath (Join-Path $source 'manifest.yml') -Value 'deleted'
            Set-Content -LiteralPath (Join-Path $source 'org.crm-manifest.yml') -Value 'state'
            Set-Content -LiteralPath (Join-Path $source 'deployment-profiles/prod.deployment.yml') -Value ''
            New-Item -ItemType Directory -Path (Join-Path $source 'web-pages') | Out-Null
            Set-Content -LiteralPath (Join-Path $source 'web-pages/home.yml') -Value 'page'

            $destination = Join-Path $script:root 'artifact/pages/portal'
            Copy-ClassicPowerPagesSiteContent -SourcePath $source -DestinationPath $destination

            Test-Path (Join-Path $destination 'manifest.yml') | Should -BeTrue
            Test-Path (Join-Path $destination 'deployment-profiles/prod.deployment.yml') | Should -BeTrue
            Test-Path (Join-Path $destination 'web-pages/home.yml') | Should -BeTrue
            Test-Path (Join-Path $destination 'org.crm-manifest.yml') | Should -BeFalse
        }
    }

    Context 'PAC invocations' {
        BeforeEach {
            $script:pacCalls = [System.Collections.Generic.List[object]]::new()
            Mock Invoke-PacPagesCommand { $script:pacCalls.Add($Arguments) }
            $script:site = [pscustomobject]@{
                Name = 'Portal'; RelativePath = 'pages/portal'; Path = (Join-Path $script:root 'pages/portal')
                WebsiteId = '11111111-1111-1111-1111-111111111111'; ModelVersion = 2
            }
        }

        It 'downloads with overwrite and restores deployment profiles and manifest.yml that PAC removed' {
            Set-Content -LiteralPath (Join-Path $script:site.Path 'manifest.yml') -Value 'deleted'
            Set-Content -LiteralPath (Join-Path $script:site.Path 'deployment-profiles/prod.deployment.yml') -Value 'p'
            Mock Invoke-PacPagesCommand {
                $script:pacCalls.Add($Arguments)
                Remove-Item -LiteralPath (Join-Path $script:site.Path 'deployment-profiles') -Recurse -Force
                Remove-Item -LiteralPath (Join-Path $script:site.Path 'manifest.yml') -Force
            }

            Export-ClassicPowerPagesSite -Site $script:site -EnvironmentUrl 'https://dev.example.invalid'

            $arguments = $script:pacCalls[0]
            $arguments | Should -Contain '--overwrite'
            $arguments[($arguments.IndexOf('--modelVersion') + 1)] | Should -Be '2'
            Test-Path (Join-Path $script:site.Path 'manifest.yml') | Should -BeTrue
            Test-Path (Join-Path $script:site.Path 'deployment-profiles/prod.deployment.yml') | Should -BeTrue
        }

        It 'uploads with the profile and never forces a full upload' {
            Publish-ClassicPowerPagesSite -Site $script:site -SiteRoot $script:site.Path -EnvironmentUrl 'https://prod.example.invalid' -ProfileName 'prod'
            $arguments = $script:pacCalls[0]
            $arguments[($arguments.IndexOf('--deploymentProfile') + 1)] | Should -Be 'prod'
            $arguments | Should -Not -Contain '--forceUploadAll'
        }

        It 'omits the profile flag when none is resolved' {
            Publish-ClassicPowerPagesSite -Site $script:site -SiteRoot $script:site.Path -EnvironmentUrl 'https://prod.example.invalid'
            $script:pacCalls[0] | Should -Not -Contain '--deploymentProfile'
        }
    }
}

Describe 'Power Pages code site helpers' {
    BeforeEach {
        $script:root = Join-Path ([IO.Path]::GetTempPath()) "sites-$([guid]::NewGuid().ToString('N'))"
        $script:project = Join-Path $script:root 'code-sites/spa'
        New-Item -ItemType Directory -Path (Join-Path $script:project 'dist') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:project 'dist/index.html') -Value '<html/>'
        Set-Content -LiteralPath (Join-Path $script:project 'powerpages.config.json') -Value '{"siteName":"Spa","compiledPath":"dist"}'
    }
    AfterEach {
        Remove-Item -LiteralPath $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'resolves codeSites paths with the same containment rules as codeApps' {
        $paths = @(Get-SolutionCodeSitePath -Solution @{ name = 'S'; codeSites = 'code-sites/spa' } -BaseDirectory $script:root)
        $paths.Count | Should -Be 1
        { Get-SolutionCodeSitePath -Solution @{ name = 'S'; codeSites = @('../x') } -BaseDirectory $script:root } | Should -Throw '*stay within*'
    }

    It 'lists compiled files and rejects secret-like output' {
        $manifest = Get-CodeSiteRuntimeManifest -CodeSitePath $script:project
        $manifest.SiteName | Should -Be 'Spa'
        @($manifest.CompiledFiles).RelativePath | Should -Contain 'index.html'

        Set-Content -LiteralPath (Join-Path $script:project 'dist/.env') -Value 'X=1'
        { Get-CodeSiteRuntimeManifest -CodeSitePath $script:project } | Should -Throw '*unsafe runtime file*'
    }

    It 'requires compiled output unless the build has not run yet' {
        Remove-Item -LiteralPath (Join-Path $script:project 'dist') -Recurse -Force
        { Get-CodeSiteRuntimeManifest -CodeSitePath $script:project } | Should -Throw '*not found*'
        { Get-CodeSiteRuntimeManifest -CodeSitePath $script:project -AllowMissingOutput } | Should -Not -Throw
    }

    It 'rejects a compiledPath that escapes the project' {
        Set-Content -LiteralPath (Join-Path $script:project 'powerpages.config.json') -Value '{"siteName":"Spa","compiledPath":"../out"}'
        { Get-CodeSiteRuntimeManifest -CodeSitePath $script:project } | Should -Throw '*within its project*'
    }
}
