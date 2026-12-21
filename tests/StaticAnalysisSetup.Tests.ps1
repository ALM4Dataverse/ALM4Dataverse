BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'setup/setup-common.ps1')
    $script:defaultsPath = Join-Path $script:repoRoot 'alm-config-defaults.psd1'
}

Describe 'Static analysis configuration helpers' {
    It 'mirrors the shared static analysis defaults' {
        $defaults = Get-SetupStaticAnalysisDefaultSettings
        $shared = (Import-PowerShellDataFile -LiteralPath $script:defaultsPath).staticAnalysis

        $defaults['exclude'].Count | Should -Be $shared.exclude.Count
        $defaults['ecosystems']['npm']['enabled'] | Should -Be $shared.ecosystems.npm.enabled
        $defaults['ecosystems']['npm']['requiredPackages'] | Should -Be @($shared.ecosystems.npm.requiredPackages)
        $defaults['ecosystems']['npm']['presetFiles'].Count | Should -Be @($shared.ecosystems.npm.presetFiles).Count
        $defaults['ecosystems']['npm']['presetFiles'][0]['repositoryPath'] | Should -Be $shared.ecosystems.npm.presetFiles[0].repositoryPath
        $defaults['ecosystems']['npm']['presetFiles'][1]['defaultPath'] | Should -Be $shared.ecosystems.npm.presetFiles[1].defaultPath
        $defaults['ecosystems']['npm']['presetImport'] | Should -Be $shared.ecosystems.npm.presetImport
        $defaults['ecosystems']['npm']['eslintConfigFiles'] | Should -Be @($shared.ecosystems.npm.eslintConfigFiles)
        $defaults['ecosystems']['npm']['lintScriptName'] | Should -Be $shared.ecosystems.npm.lintScriptName
        $defaults['ecosystems']['npm']['lintScriptPattern'] | Should -Be $shared.ecosystems.npm.lintScriptPattern
        $defaults['ecosystems']['dotnet']['enabled'] | Should -Be $shared.ecosystems.dotnet.enabled
        $defaults['ecosystems']['dotnet']['projectFilePattern'] | Should -Be $shared.ecosystems.dotnet.projectFilePattern
        $defaults['ecosystems']['dotnet']['buildPropsFile'] | Should -Be $shared.ecosystems.dotnet.buildPropsFile
        $defaults['ecosystems']['dotnet']['enableAnalyzersProperty'] | Should -Be $shared.ecosystems.dotnet.enableAnalyzersProperty
        $defaults['ecosystems']['dotnet']['analysisModeProperty'] | Should -Be $shared.ecosystems.dotnet.analysisModeProperty
        $defaults['ecosystems']['dotnet']['analysisLevelProperty'] | Should -Be $shared.ecosystems.dotnet.analysisLevelProperty
        $defaults['ecosystems']['dotnet']['legacyAnalysisLevelProperty'] | Should -Be $shared.ecosystems.dotnet.legacyAnalysisLevelProperty
        $defaults['ecosystems']['dotnet']['acceptedAnalysisModes'] | Should -Be @($shared.ecosystems.dotnet.acceptedAnalysisModes)
        $defaults['ecosystems']['dotnet']['legacyAnalyzerPackage'] | Should -Be $shared.ecosystems.dotnet.legacyAnalyzerPackage
        $defaults['ecosystems']['dotnet']['legacyPackageConfigFile'] | Should -Be $shared.ecosystems.dotnet.legacyPackageConfigFile
        $defaults['ecosystems']['dotnet']['requiredAnalyzerPackages'] | Should -Be @($shared.ecosystems.dotnet.requiredAnalyzerPackages)
    }

    It 'reads and copies explicit overrides while preserving unknown members' {
        $config = @{
            staticAnalysis = [ordered]@{
                exclude    = @('legacy/*')
                custom     = 'keep'
                ecosystems = [ordered]@{
                    npm = [ordered]@{ enabled = $false }
                }
            }
        }

        $copy = Get-SetupStaticAnalysisConfiguration -Config $config
        $copy['exclude'] = @('changed/*')
        $copy['ecosystems']['npm']['enabled'] = $true

        $config.staticAnalysis.exclude | Should -Be @('legacy/*')
        $config.staticAnalysis.ecosystems.npm.enabled | Should -BeFalse
        $copy['custom'] | Should -Be 'keep'
        (Get-SetupStaticAnalysisConfiguration -Config @{}).Count | Should -Be 0
        (Get-SetupStaticAnalysisConfiguration -Config @{ staticAnalysis = '' }).Count | Should -Be 0
        { Get-SetupStaticAnalysisConfiguration -Config @{ staticAnalysis = 'invalid' } } | Should -Throw '*staticAnalysis must be a hashtable*'
    }

    It 'merges defaults with overrides and appends array additions' {
        $configuration = [ordered]@{
            exclude    = @('legacy/*')
            ecosystems = [ordered]@{
                npm = [ordered]@{ enabled = $false; requiredPackages = @('custom-eslint-plugin') }
            }
        }

        $effective = Get-SetupStaticAnalysisEffectiveConfiguration -Configuration $configuration
        $effective['exclude'] | Should -Be @('legacy/*')
        $effective['ecosystems']['npm']['enabled'] | Should -BeFalse
        $effective['ecosystems']['dotnet']['enabled'] | Should -BeTrue
        @($effective['ecosystems']['npm']['requiredPackages'])[-1] | Should -Be 'custom-eslint-plugin'
        @($effective['ecosystems']['npm']['requiredPackages']).Count | Should -Be 8
        (Get-SetupStaticAnalysisEffectiveConfiguration -Configuration $null)['ecosystems']['dotnet']['projectFilePattern'] | Should -Be '*.csproj'
    }

    It 'sets and removes dotted paths while cleaning empty containers' {
        $configuration = [ordered]@{ custom = 'keep' }
        Set-SetupStaticAnalysisPathValue -Configuration $configuration -Path 'ecosystems.npm.enabled' -Value $false
        Set-SetupStaticAnalysisPathValue -Configuration $configuration -Path 'exclude' -Value @('legacy/*')
        (Get-SetupStaticAnalysisPathEntry -Configuration $configuration -Path 'ecosystems.npm.enabled').Value | Should -BeFalse
        (Get-SetupStaticAnalysisPathEntry -Configuration $configuration -Path 'missing.path').Present | Should -BeFalse

        Remove-SetupStaticAnalysisPathValue -Configuration $configuration -Path 'ecosystems.npm.enabled'
        $configuration.Contains('ecosystems') | Should -BeFalse
        $configuration.Contains('custom') | Should -BeTrue
        Remove-SetupStaticAnalysisPathValue -Configuration $configuration -Path 'does.not.exist'
        $configuration['custom'] | Should -Be 'keep'
    }

    It 'validates values, shapes and effective runtime compatibility' {
        $valid = [ordered]@{
            exclude    = @('legacy/*')
            ecosystems = [ordered]@{
                npm    = [ordered]@{ enabled = $false; requiredPackages = @('custom-package') }
                dotnet = [ordered]@{ requiredAnalyzerPackages = @('Custom.Analyzer') }
            }
        }
        Test-SetupStaticAnalysisConfiguration -Configuration $valid | Should -BeTrue
        @(Get-SetupStaticAnalysisIssue -Configuration $valid).Count | Should -Be 0
        @(Get-SetupStaticAnalysisIssue -Configuration $null).Count | Should -Be 0

        $badBoolean = [ordered]@{ ecosystems = [ordered]@{ npm = [ordered]@{ enabled = 'yes' } } }
        (Get-SetupStaticAnalysisIssue -Configuration $badBoolean)[0].Message | Should -Match 'ecosystems\.npm\.enabled.*\$true or \$false'
        $badString = [ordered]@{ ecosystems = [ordered]@{ npm = [ordered]@{ lintScriptName = '' } } }
        (Get-SetupStaticAnalysisIssue -Configuration $badString)[0].Message | Should -Match 'lintScriptName.*non-empty text'
        $badPattern = [ordered]@{ ecosystems = [ordered]@{ npm = [ordered]@{ lintScriptPattern = '[' } } }
        (Get-SetupStaticAnalysisIssue -Configuration $badPattern)[0].Message | Should -Match 'valid regular expression'
        $badList = [ordered]@{ exclude = @('legacy/*', 'legacy/*') }
        (Get-SetupStaticAnalysisIssue -Configuration $badList)[0].Message | Should -Match 'duplicate entry'
        $emptyList = [ordered]@{ ecosystems = [ordered]@{ npm = [ordered]@{ requiredPackages = @() } } }
        (Get-SetupStaticAnalysisIssue -Configuration $emptyList)[0].Message | Should -Match 'at least one entry'
        $badPresets = [ordered]@{ ecosystems = [ordered]@{ npm = [ordered]@{ presetFiles = @(@{ repositoryPath = 'a.mjs' }) } } }
        (Get-SetupStaticAnalysisIssue -Configuration $badPresets)[0].Message | Should -Match 'defaultPath'
        $unknownEcosystem = [ordered]@{ ecosystems = [ordered]@{ ruby = @{} } }
        (Get-SetupStaticAnalysisIssue -Configuration $unknownEcosystem)[0].Message | Should -Match 'Unknown staticAnalysis\.ecosystems entry'
        @(Get-SetupStaticAnalysisIssue -Configuration ([ordered]@{ exclude = 'legacy/*' })).Count | Should -Be 0
        @(Get-SetupStaticAnalysisIssue -Configuration ([ordered]@{ ecosystems = [ordered]@{ npm = [ordered]@{ requiredPackages = 'custom-package' } } })).Count | Should -Be 0
        @(Get-SetupStaticAnalysisIssue -Configuration 'invalid')[0].Message | Should -Be 'staticAnalysis must be a hashtable.'

        { Test-SetupStaticAnalysisConfiguration -Configuration $badBoolean } | Should -Throw '*staticAnalysis*'
    }

    It 'summarizes effective checks and reports invalid values' {
        Get-SetupStaticAnalysisSummary -Configuration $null | Should -Be 'npm checks on; .NET checks on; 0 excluded project folder(s)'

        $configuration = [ordered]@{
            exclude    = @('legacy/*')
            ecosystems = [ordered]@{
                npm    = [ordered]@{ enabled = $false }
                dotnet = [ordered]@{ enabled = $false }
            }
        }
        Get-SetupStaticAnalysisSummary -Configuration $configuration | Should -Be 'npm checks off; .NET checks off; 1 excluded project folder(s); 3 override(s)'
        Get-SetupStaticAnalysisWarning -Configuration $configuration | Should -Be ''
        Get-SetupStaticAnalysisSummary -Configuration 'invalid' | Should -Match '^Invalid static analysis configuration:'
        Get-SetupStaticAnalysisWarning -Configuration ([ordered]@{ exclude = @('legacy/*', 'legacy/*') }) | Should -Match '^Fix 1 static analysis setting'
    }
}

Describe 'Static analysis setup editor' {
    BeforeEach {
        $script:textAnswers = [System.Collections.Generic.Queue[string]]::new()
        $script:yesNo = $false
        Mock Read-TextWithDefault {
            param($Prompt, $DefaultValue, [switch]$AllowEmpty)
            $null = @($Prompt, $AllowEmpty)
            if ($script:textAnswers.Count -eq 0) { return $DefaultValue }
            return $script:textAnswers.Dequeue()
        }
        Mock Read-YesNo { return $script:yesNo }
        Mock Write-Section {}
    }

    It 'adds, edits and removes excluded project folder patterns' {
        $script:menuAnswers = [System.Collections.Generic.Queue[object]]::new()
        $script:menuAnswers.Enqueue('Add excluded project folder')
        $script:menuAnswers.Enqueue('Done')
        $script:textAnswers.Enqueue('legacy/*')
        Mock Select-FromMenu {
            param($Title, $Items)
            $null = $Title
            $answer = $script:menuAnswers.Dequeue()
            if ($answer -is [int]) { return $answer }
            if ($answer -is [string]) { return [Array]::IndexOf(@($Items), $answer) }
            return $answer
        }
        $result = Invoke-SetupStaticAnalysisEditor -InitialConfiguration ([ordered]@{}) -HelpRef 'main'
        $result.Changed | Should -BeTrue
        $result.Configuration['exclude'] | Should -Be @('legacy/*')
        $result.Issues.Count | Should -Be 0

        $script:menuAnswers.Clear()
        $script:menuAnswers.Enqueue(2) # Excluded project folder table row
        $script:menuAnswers.Enqueue('Done')
        $script:textAnswers.Enqueue('tools/old')
        $script:capturedSections = $null
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections)
            $null = @($MenuSections)
            if ($Title -like 'Configure static analysis*') { $script:capturedSections = @($MenuSections) }
            $answer = $script:menuAnswers.Dequeue()
            if ($answer -is [int]) { return $answer }
            if ($answer -is [string]) { return [Array]::IndexOf(@($Items), $answer) }
            return $answer
        }
        $edited = Invoke-SetupStaticAnalysisEditor -InitialConfiguration ([ordered]@{ exclude = @('legacy/*') }) -HelpRef 'main'
        $edited.Changed | Should -BeTrue
        $edited.Configuration['exclude'] | Should -Be @('tools/old')
        $table = @($script:capturedSections | Where-Object Title -eq 'Excluded project folders')[0]
        $table.Columns | Should -Be @('Pattern')
        $table.Rows[0].Actions[0].Name | Should -Be 'Remove'

        $script:yesNo = $true
        $script:menuAnswers.Clear()
        $script:menuAnswers.Enqueue([pscustomobject]@{ Kind = 'RowAction'; Index = 2; Action = 'Remove' })
        $script:menuAnswers.Enqueue('Done')
        $removed = Invoke-SetupStaticAnalysisEditor -InitialConfiguration ([ordered]@{ exclude = @('legacy/*', 'tools/old') }) -HelpRef 'main'
        $removed.Changed | Should -BeTrue
        $removed.Configuration['exclude'] | Should -Be @('tools/old')

        $script:menuAnswers.Clear()
        $script:menuAnswers.Enqueue([pscustomobject]@{ Kind = 'RowAction'; Index = 2; Action = 'Remove' })
        $script:menuAnswers.Enqueue('Done')
        $removedLast = Invoke-SetupStaticAnalysisEditor -InitialConfiguration ([ordered]@{ exclude = @('legacy/*'); custom = 'keep' }) -HelpRef 'main'
        $removedLast.Configuration.Contains('exclude') | Should -BeFalse
        $removedLast.Configuration['custom'] | Should -Be 'keep'
    }

    It 'rejects duplicate exclusions, clears patterns, resets overrides and cancels' {
        $script:menuAnswers = [System.Collections.Generic.Queue[object]]::new()
        Mock Select-FromMenu {
            param($Title, $Items)
            $null = $Title
            $answer = $script:menuAnswers.Dequeue()
            if ($answer -is [string]) { return [Array]::IndexOf(@($Items), $answer) }
            return $answer
        }
        $script:menuAnswers.Enqueue('Add excluded project folder')
        $script:menuAnswers.Enqueue('Done')
        $script:textAnswers.Enqueue('legacy/*')
        $duplicate = Invoke-SetupStaticAnalysisEditor -InitialConfiguration ([ordered]@{ exclude = @('legacy/*') }) -HelpRef 'main'
        $duplicate.Changed | Should -BeFalse
        $duplicate.Configuration['exclude'] | Should -Be @('legacy/*')

        $script:menuAnswers.Enqueue(2)
        $script:menuAnswers.Enqueue('Done')
        $script:textAnswers.Enqueue('')
        $cleared = Invoke-SetupStaticAnalysisEditor -InitialConfiguration ([ordered]@{ exclude = @('legacy/*') }) -HelpRef 'main'
        $cleared.Changed | Should -BeTrue
        $cleared.Configuration.Contains('exclude') | Should -BeFalse

        $script:yesNo = $true
        $script:menuAnswers.Enqueue('Reset all static analysis overrides')
        $script:menuAnswers.Enqueue('Done')
        $reset = Invoke-SetupStaticAnalysisEditor -InitialConfiguration ([ordered]@{ exclude = @('legacy/*'); ecosystems = [ordered]@{ npm = [ordered]@{ enabled = $false } } }) -HelpRef 'main'
        $reset.Changed | Should -BeTrue
        $reset.Configuration.Count | Should -Be 0

        $script:menuAnswers.Enqueue('Reset all static analysis overrides')
        $script:menuAnswers.Enqueue('Done')
        $resetWithUnknown = Invoke-SetupStaticAnalysisEditor -InitialConfiguration ([ordered]@{ exclude = @('legacy/*'); custom = 'keep-unknown'; ecosystems = [ordered]@{ npm = [ordered]@{ enabled = $false } } }) -HelpRef 'main'
        $resetWithUnknown.Changed | Should -BeTrue
        $resetWithUnknown.Configuration['custom'] | Should -Be 'keep-unknown'
        $resetWithUnknown.Configuration.Contains('exclude') | Should -BeFalse
        $resetWithUnknown.Configuration.Contains('ecosystems') | Should -BeFalse

        $script:menuAnswers.Enqueue('Reset all static analysis overrides')
        $script:menuAnswers.Enqueue('Done')
        $resetWithMalformed = Invoke-SetupStaticAnalysisEditor -InitialConfiguration ([ordered]@{ custom = 'keep-unknown'; ecosystems = [ordered]@{ npm = 'bad'; ruby = @{ keep = $true } } }) -HelpRef 'main'
        $resetWithMalformed.Changed | Should -BeTrue
        $resetWithMalformed.Configuration['custom'] | Should -Be 'keep-unknown'
        $resetWithMalformed.Configuration['ecosystems']['ruby']['keep'] | Should -BeTrue
        $resetWithMalformed.Configuration['ecosystems'].Contains('npm') | Should -BeFalse

        $script:menuAnswers.Enqueue('Reset all static analysis overrides')
        $script:menuAnswers.Enqueue('Done')
        $resetMalformedRoot = Invoke-SetupStaticAnalysisEditor -InitialConfiguration ([ordered]@{ custom = 'keep-unknown'; ecosystems = 'bad' }) -HelpRef 'main'
        $resetMalformedRoot.Changed | Should -BeTrue
        $resetMalformedRoot.Configuration['custom'] | Should -Be 'keep-unknown'
        $resetMalformedRoot.Configuration.Contains('ecosystems') | Should -BeFalse

        Mock Select-FromMenu { return $null }
        (Invoke-SetupStaticAnalysisEditor -InitialConfiguration ([ordered]@{}) -HelpRef 'main') | Should -BeNullOrEmpty
    }

    It 'resets scalar overrides and removes list entries when cleared' {
        $script:mainDone = $false
        $script:npmStep = 0
        Mock Select-FromMenu {
            param($Title, $Items)
            $items = @($Items)
            if ($Title -like 'Configure static analysis*') {
                if ($script:mainDone) { return [Array]::IndexOf($items, 'Done') }
                $script:mainDone = $true
                return [Array]::IndexOf($items, 'Configure JavaScript and TypeScript checks')
            }
            if ($Title -like 'Configure JavaScript and TypeScript (npm) checks*') {
                switch ($script:npmStep++) {
                    0 { return [Array]::IndexOf($items, ($items | Where-Object { $_ -like 'Lint script name:*' } | Select-Object -First 1)) }
                    1 { return [Array]::IndexOf($items, ($items | Where-Object { $_ -like 'Required npm package: remove-me' } | Select-Object -First 1)) }
                    default { return [Array]::IndexOf($items, 'Back to static analysis') }
                }
            }
            return $null
        }
        $script:textAnswers.Enqueue('')
        $script:textAnswers.Enqueue('')
        $initial = [ordered]@{
            ecosystems = [ordered]@{
                npm = [ordered]@{
                    lintScriptName   = 'old-lint'
                    requiredPackages = @('remove-me')
                }
            }
        }
        $result = Invoke-SetupStaticAnalysisEditor -InitialConfiguration $initial -HelpRef 'main'
        $result.Changed | Should -BeTrue
        $result.Configuration.Contains('ecosystems') | Should -BeFalse
    }

    It 'starts clean when stored static analysis configuration is malformed' {
        Mock Select-FromMenu {
            param($Title, $Items)
            $null = $Title
            return [Array]::IndexOf(@($Items), 'Done')
        }
        $result = Invoke-SetupStaticAnalysisEditor -InitialConfiguration 'invalid' -HelpRef 'main'
        $result.Changed | Should -BeTrue
        $result.Configuration.Count | Should -Be 0
    }

    It 'edits npm scalar settings, list additions and preset files with table actions' {
        $script:mainDone = $false
        $script:nestedStep = 0
        $script:nestedCalls = @()
        $script:textAnswers.Enqueue('custom-pkg')
        $script:textAnswers.Enqueue('custom-preset.mjs')
        $script:textAnswers.Enqueue('copy-to-your-repo/custom-preset.mjs')
        $script:menuAnswers = [System.Collections.Generic.Queue[object]]::new()
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections)
            $null = @($MenuSections)
            $items = @($Items)
            if ($Title -like 'Configure static analysis*') {
                if ($script:mainDone) { return [Array]::IndexOf($items, 'Done') }
                $script:mainDone = $true
                return [Array]::IndexOf($items, 'Configure JavaScript and TypeScript checks')
            }
            if ($Title -like 'Configure JavaScript and TypeScript (npm) checks*') {
                $script:nestedCalls += [pscustomobject]@{ Title = $Title; Items = $items; Sections = @($MenuSections) }
                switch ($script:nestedStep++) {
                    0 { return [Array]::IndexOf($items, ($items | Where-Object { $_ -like 'JavaScript and TypeScript checks:*' } | Select-Object -First 1)) }
                    1 { return [Array]::IndexOf($items, 'Add required npm package') }
                    2 { return [Array]::IndexOf($items, 'Add preset file') }
                    3 { return [Array]::IndexOf($items, 'Back to static analysis') }
                    default { return [Array]::IndexOf($items, 'Back to static analysis') }
                }
            }
            if ($Title -like 'JavaScript and TypeScript checks*') {
                return [Array]::IndexOf($items, '$true')
            }
            return $null
        }
        $initial = [ordered]@{
            custom     = 'keep'
            ecosystems = [ordered]@{
                npm = [ordered]@{ enabled = $false; requiredPackages = @('existing-pkg') }
            }
        }
        $edited = Invoke-SetupStaticAnalysisEditor -InitialConfiguration $initial -HelpRef 'main'
        $edited.Changed | Should -BeTrue
        $edited.Configuration['custom'] | Should -Be 'keep'
        $edited.Configuration['ecosystems']['npm']['enabled'] | Should -BeTrue
        $edited.Configuration['ecosystems']['npm']['requiredPackages'] | Should -Be @('existing-pkg', 'custom-pkg')
        $preset = $edited.Configuration['ecosystems']['npm']['presetFiles'][0]
        $preset['repositoryPath'] | Should -Be 'custom-preset.mjs'
        $preset['defaultPath'] | Should -Be 'copy-to-your-repo/custom-preset.mjs'
        $script:nestedCalls[0].Items | Should -Contain 'Back to static analysis'
        $script:nestedCalls[0].Items | Should -Not -Contain 'Back'
        $script:nestedCalls[0].Sections | Should -Not -BeNullOrEmpty
    }

    It 'edits and removes list rows, edits .NET scalar values and resets an ecosystem' {
        $script:mainDone = $false
        $script:dotnetStep = 0
        $script:yesNo = $true
        $script:textAnswers.Enqueue('src/*.csproj')
        $script:textAnswers.Enqueue('All')
        $script:textAnswers.Enqueue('Custom.Mode2')
        $script:textAnswers.Enqueue('')
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections)
            $null = @($MenuSections)
            $items = @($Items)
            if ($Title -like 'Configure static analysis*') {
                if ($script:mainDone) { return [Array]::IndexOf($items, 'Done') }
                $script:mainDone = $true
                return [Array]::IndexOf($items, 'Configure .NET analyzer checks')
            }
            if ($Title -like 'Configure .NET analyzer checks*') {
                switch ($script:dotnetStep++) {
                    0 { return [Array]::IndexOf($items, ($items | Where-Object { $_ -like 'Project file pattern:*' } | Select-Object -First 1)) }
                    1 { return [Array]::IndexOf($items, 'Add accepted analysis mode') }
                    2 { return [Array]::IndexOf($items, ($items | Where-Object { $_ -like 'Accepted analysis mode:*Custom.Mode*' } | Select-Object -First 1)) }
                    3 { return [Array]::IndexOf($items, ($items | Where-Object { $_ -like 'Project file pattern:*' } | Select-Object -First 1)) }
                    4 { return [Array]::IndexOf($items, 'Reset .NET analyzer checks to shared defaults') }
                    default { return [Array]::IndexOf($items, 'Back to static analysis') }
                }
            }
            if ($Title -like 'Project file pattern*') { return $null }
            if ($Title -like 'Accepted analysis mode*') { return $null }
            return $null
        }
        $initial = [ordered]@{
            ecosystems = [ordered]@{
                dotnet = [ordered]@{
                    projectFilePattern     = 'old/*.csproj'
                    acceptedAnalysisModes  = @('Custom.Mode')
                    requiredAnalyzerPackages = @('Custom.Analyzer')
                }
            }
        }
        $result = Invoke-SetupStaticAnalysisEditor -InitialConfiguration $initial -HelpRef 'main'
        $result.Changed | Should -BeTrue
        $result.Configuration.Contains('ecosystems') | Should -BeFalse
    }

    It 'edits a preset file row and removes list entries through table row actions' {
        $script:mainDone = $false
        $script:npmStep = 0
        $script:yesNo = $true
        $script:textAnswers.Enqueue('static-analysis/eslint/updated.mjs')
        $script:textAnswers.Enqueue('copy-to-your-repo/static-analysis/eslint/updated.mjs')
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections)
            $null = @($MenuSections)
            $items = @($Items)
            if ($Title -like 'Configure static analysis*') {
                if ($script:mainDone) { return [Array]::IndexOf($items, 'Done') }
                $script:mainDone = $true
                return [Array]::IndexOf($items, 'Configure JavaScript and TypeScript checks')
            }
            if ($Title -like 'Configure JavaScript and TypeScript (npm) checks*') {
                switch ($script:npmStep++) {
                    0 { return [Array]::IndexOf($items, ($items | Where-Object { $_ -eq 'Preset file: static-analysis/eslint/custom.mjs' } | Select-Object -First 1)) }
                    1 { return [pscustomobject]@{ Kind = 'RowAction'; Index = [Array]::IndexOf($items, 'Preset file: static-analysis/eslint/updated.mjs'); Action = 'Remove' } }
                    default { return [Array]::IndexOf($items, 'Back to static analysis') }
                }
            }
            return $null
        }
        $initial = [ordered]@{
            ecosystems = [ordered]@{
                npm = [ordered]@{
                    presetFiles = @(
                        [ordered]@{ repositoryPath = 'static-analysis/eslint/custom.mjs'; defaultPath = 'copy-to-your-repo/static-analysis/eslint/custom.mjs' }
                    )
                }
            }
        }
        $result = Invoke-SetupStaticAnalysisEditor -InitialConfiguration $initial -HelpRef 'main'
        $result.Changed | Should -BeTrue
        $result.Configuration.Contains('ecosystems') | Should -BeFalse
    }

    It 'starts a fresh editor without an initial static analysis block' {
        $script:mainDone = $false
        Mock Select-FromMenu {
            param($Title, $Items)
            $null = $Title
            if ($Title -like 'Configure static analysis*') {
                if ($script:mainDone) { return [Array]::IndexOf(@($Items), 'Done') }
                $script:mainDone = $true
                return [Array]::IndexOf(@($Items), 'Configure .NET analyzer checks')
            }
            return [Array]::IndexOf(@($Items), 'Back to static analysis')
        }
        $result = Invoke-SetupStaticAnalysisEditor -InitialConfiguration $null -HelpRef 'main'
        $result.Changed | Should -BeFalse
        $result.Configuration.Count | Should -Be 0
    }

    It 'builds an Advanced wizard step for static analysis' {
        $state = [pscustomobject]@{
            ConfigurationSettings = [ordered]@{
                staticAnalysis = [ordered]@{ exclude = @('legacy/*') }
            }
        }
        Set-Variable -Name SetupCommandBindingOverrides -Scope Global -Value @{
            'Invoke-SetupStaticAnalysisEditor' = {
                param($InitialConfiguration, $HelpDocRelativePath, $HelpRef)
                $null = @($InitialConfiguration, $HelpDocRelativePath, $HelpRef)
                [pscustomobject]@{ Configuration = [ordered]@{ exclude = @('tools/*') }; Changed = $true; Issues = @() }
            }
        }
        try {
            $step = Get-SetupStaticAnalysisWizardStep -WizardState $state -HelpRef 'main'
            $step.Name | Should -Be 'Static analysis'
            (& $step.Summary) | Should -Be 'npm checks on; .NET checks on; 1 excluded project folder(s); 1 override(s)'
            (& $step.Warning) | Should -Be ''
            & $step.Action
        }
        finally {
            Remove-Variable -Name SetupCommandBindingOverrides -Scope Global -ErrorAction SilentlyContinue
        }
        $state.ConfigurationSettings['staticAnalysis']['exclude'] | Should -Be @('tools/*')
    }
}
