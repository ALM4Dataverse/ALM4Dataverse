BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'scripts/analyzer.ps1')
    . (Join-Path $PSScriptRoot 'helpers/PesterMockHelpers.ps1')

    function Get-AnalyzerFindingKey {
        param(
            [Parameter(Mandatory)]
            [System.Management.Automation.Language.Ast]$Ast,
            [Parameter(Mandatory)]
            $Diagnostic,
            [Parameter(Mandatory)]
            [string]$Path
        )

        $node = $null
        $source = ''
        if ($null -ne $Diagnostic.Extent) {
            $source = $Diagnostic.Extent.Text
            $node = $Ast.Find({
                param($candidate)
                $candidate.Extent.StartOffset -eq $Diagnostic.Extent.StartOffset -and
                    $candidate.Extent.EndOffset -eq $Diagnostic.Extent.EndOffset
            }, $true)
            if ($null -eq $node) {
                $node = $Ast.FindAll({
                    param($candidate)
                    $candidate -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                        $candidate.Extent.StartOffset -le $Diagnostic.Extent.StartOffset -and
                        $candidate.Extent.EndOffset -ge $Diagnostic.Extent.EndOffset
                }, $true) | Sort-Object { $_.Extent.StartOffset } -Descending | Select-Object -First 1
            }
        }
        while ($null -ne $node -and $node -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) {
            $node = $node.Parent
        }
        $functionName = if ($null -ne $node) { $node.Name } else { '<script>' }
        '{0}|{1}|{2}|{3}' -f $Path.Replace('\', '/'), $Diagnostic.RuleName, $functionName, $source
    }
}

Describe 'Validation orchestration and coverage enforcement' {
    BeforeEach {
        $script:savedValidationExitCode = $global:LASTEXITCODE
        $script:savedValidationSummary = $env:GITHUB_STEP_SUMMARY
        $env:GITHUB_STEP_SUMMARY = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.md')
        # Pester 6 fails an unmatched filtered mock instead of calling the real command, and a
        # module-qualified call inside a mock now reaches that mock again. Capture the real
        # command before mocking it, then delegate through the capture.
        $null = Get-PesterRealCommand -Name Set-Content
        Mock Import-PowerShellDataFile {
            @{ Tools = @{}; AnalyzerSettings = @{ IncludeRules = @('PSAvoidAssignmentToAutomaticVariable') }; Exceptions = @() }
        } -ParameterFilter { $Path -like '*powershell-validation.psd1' }
        Mock Invoke-ScriptAnalyzer { @() }
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'diff') { return "pipelines/scripts/common.ps1`0" }
            if ($args -contains 'ls-files' -and $args -notcontains '-z') {
                'pipelines/scripts/common.ps1'
                'alm-config-defaults.psd1'
                'setup/common/console-runtime-and-rendering.ps1'
                'setup-azdo.ps1'
                'setup-github.ps1'
                'deleted-source.ps1'
            }
        }
        Mock Invoke-Pester {
            [pscustomobject]@{
                TotalCount = 4; FailedCount = 0; FailedContainersCount = 0; PassedCount = 4
                CodeCoverage = @{ CommandsExecuted = @([pscustomobject]@{ File = (Join-Path $repoRoot 'pipelines/scripts/common.ps1') }); CommandsMissed = @() }
            }
        }
        # Exercise report production without overwriting the outer validation run's TestResults.
        Mock Set-Content {
            & (Get-PesterRealCommand -Name Set-Content) -LiteralPath (Join-Path $TestDrive ([IO.Path]::GetFileName($LiteralPath))) -Value $Value
        } -ParameterFilter { $LiteralPath -match '[\\/]TestResults[\\/]' }
        Mock Set-Content { Invoke-PesterRealCommand -Name Set-Content -Parameters $PesterBoundParameters }
    }

    AfterEach {
        $global:LASTEXITCODE = $script:savedValidationExitCode
        $env:GITHUB_STEP_SUMMARY = $script:savedValidationSummary
    }

    It 'configures executable coverage, writes reports, and passes covered changes' {
        $output = & (Join-Path $repoRoot 'scripts/Test-PowerShell.ps1') -AllFilesCoverage
        $output | Should -Contain 'Passed 4 PowerShell tests.'
        Should -Invoke Invoke-Pester -Times 1 -Exactly
        (Get-Content (Join-Path $TestDrive 'coverage-files.json') -Raw | ConvertFrom-Json).Percent | Should -Be 100
        Test-Path (Join-Path $TestDrive 'coverage-all-files.json') | Should -BeTrue
        $allCoveragePaths = @(Get-Content (Join-Path $TestDrive 'coverage-all-files.json') -Raw | ConvertFrom-Json | ForEach-Object Path)
        $allCoveragePaths | Should -Contain 'setup/common/console-runtime-and-rendering.ps1'
        $allCoveragePaths | Should -Not -Contain 'setup-azdo.ps1'
        $allCoveragePaths | Should -Not -Contain 'setup-github.ps1'
        Get-Content $env:GITHUB_STEP_SUMMARY -Raw | Should -Match 'common.ps1'
    }

    It 'instruments only changed files and skips the all-file report by default' {
        # Pester pays per instrumented file, so local runs must not cover the whole repository
        # unless the diagnostic all-file report is asked for.
        # The previous case wrote the all-file report into the shared TestDrive.
        Remove-Item -LiteralPath (Join-Path $TestDrive 'coverage-all-files.json') -ErrorAction Ignore
        Mock Invoke-Pester {
            $instrumented = @($Configuration.CodeCoverage.Path.Value)
            "$($instrumented.Count)|$($instrumented[0])" |
                Set-Content -LiteralPath (Join-Path $TestDrive 'instrumented.txt')
            [pscustomobject]@{
                TotalCount = 4; FailedCount = 0; FailedContainersCount = 0; PassedCount = 4
                CodeCoverage = @{ CommandsExecuted = @([pscustomobject]@{ File = (Join-Path $repoRoot 'pipelines/scripts/common.ps1') }); CommandsMissed = @() }
            }
        }
        $output = & (Join-Path $repoRoot 'scripts/Test-PowerShell.ps1')
        $output | Should -Contain 'Passed 4 PowerShell tests.'
        $instrumented = (Get-Content -LiteralPath (Join-Path $TestDrive 'instrumented.txt') -Raw).Trim()
        $count, $path = $instrumented -split '\|', 2
        $count | Should -Be '1'
        [IO.Path]::GetFullPath($path) |
            Should -Be ([IO.Path]::GetFullPath((Join-Path $repoRoot 'pipelines/scripts/common.ps1')))
        Test-Path (Join-Path $TestDrive 'coverage-all-files.json') | Should -BeFalse
        Test-Path (Join-Path $TestDrive 'coverage-files.json') | Should -BeTrue
    }

    It 'exempts standalone setup entrypoints from command coverage' {
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'diff') { return "setup-azdo.ps1`0setup-github.ps1`0" }
            if ($args -contains 'ls-files' -and $args -notcontains '-z') {
                'setup-azdo.ps1'
                'setup-github.ps1'
                'setup/common/console-runtime-and-rendering.ps1'
                'deleted-source.ps1'
            }
        }

        $output = & (Join-Path $repoRoot 'scripts/Test-PowerShell.ps1')
        $output | Should -Contain 'Passed 4 PowerShell tests.'
        @(Get-Content (Join-Path $TestDrive 'coverage-files.json') -Raw | ConvertFrom-Json).Count | Should -Be 0
    }

    It 'skips coverage instrumentation, reports and the threshold when requested' {
        # Run the copied validator in a fixture so cleanup does not touch TestResults of
        # the repository hosting this test suite.
        $fixtureRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        foreach ($relativePath in 'scripts/Test-PowerShell.ps1', 'scripts/coverage.ps1', 'scripts/analyzer.ps1', 'scripts/sharding.ps1', 'scripts/powershell-validation.psd1') {
            $destination = Join-Path $fixtureRoot $relativePath
            New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
            Copy-Item -LiteralPath (Join-Path $repoRoot $relativePath) -Destination $destination -Force
        }
        $resultsRoot = Join-Path $fixtureRoot 'TestResults'
        New-Item -ItemType Directory -Path $resultsRoot -Force | Out-Null
        foreach ($staleName in 'coverage.xml', 'coverage-files.json', 'coverage-all-files.json', 'coverage-summary.md', 'shard-instrumented.txt', 'shard-1-coverage.json', 'shard-1-coverage.xml', 'keep.txt') {
            [IO.File]::WriteAllText((Join-Path $resultsRoot $staleName), 'stale')
        }
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'ls-files' -and $args -notcontains '-z') { 'scripts/coverage.ps1' }
        }
        $coverageEnabledPath = Join-Path $TestDrive 'coverage-enabled.txt'
        Remove-Item -LiteralPath $coverageEnabledPath -ErrorAction Ignore
        Mock Invoke-Pester {
            [IO.File]::WriteAllText($coverageEnabledPath, [string]$Configuration.CodeCoverage.Enabled.Value)
            [pscustomobject]@{
                TotalCount = 4; FailedCount = 0; FailedContainersCount = 0; PassedCount = 4
                CodeCoverage = @{ CommandsExecuted = @(); CommandsMissed = @([pscustomobject]@{ File = (Join-Path $fixtureRoot 'scripts/coverage.ps1') }) }
            }
        }

        $output = & (Join-Path $fixtureRoot 'scripts/Test-PowerShell.ps1') -AllFilesCoverage -SkipCoverage
        $output | Should -Contain 'Passed 4 PowerShell tests.'
        Get-Content -LiteralPath $coverageEnabledPath -Raw | Should -Be 'False'
        foreach ($removed in 'coverage.xml', 'coverage-files.json', 'coverage-all-files.json', 'coverage-summary.md', 'shard-instrumented.txt', 'shard-1-coverage.json', 'shard-1-coverage.xml') {
            Test-Path (Join-Path $resultsRoot $removed) | Should -BeFalse
        }
        Test-Path (Join-Path $resultsRoot 'keep.txt') | Should -BeTrue
        Get-Content $env:GITHUB_STEP_SUMMARY -Raw | Should -Match 'skipped for this run'
    }

    It 'writes coverage reports before failing under-covered changed files' {
        Mock Invoke-Pester {
            [pscustomobject]@{
                TotalCount = 4; FailedCount = 0; FailedContainersCount = 0; PassedCount = 4
                CodeCoverage = @{ CommandsExecuted = @(); CommandsMissed = @([pscustomobject]@{ File = (Join-Path $repoRoot 'pipelines/scripts/common.ps1') }) }
            }
        }
        { & (Join-Path $repoRoot 'scripts/Test-PowerShell.ps1') } | Should -Throw '*below 65%*common.ps1*'
        (Get-Content (Join-Path $TestDrive 'coverage-files.json') -Raw | ConvertFrom-Json).Passed | Should -BeFalse
        Test-Path (Join-Path $TestDrive 'coverage-summary.md') | Should -BeTrue
    }

    It 'rejects zero or failed tests even when coverage would pass' -ForEach @(
        @{ Total = 0; Failed = 0; Containers = 0 }
        @{ Total = 1; Failed = 1; Containers = 0 }
        @{ Total = 1; Failed = 0; Containers = 1 }
    ) {
        Mock Invoke-Pester {
            [pscustomobject]@{
                TotalCount = $Total; FailedCount = $Failed; FailedContainersCount = $Containers; PassedCount = 0
                CodeCoverage = @{ CommandsExecuted = @(); CommandsMissed = @() }
            }
        }
        { & (Join-Path $repoRoot 'scripts/Test-PowerShell.ps1') } | Should -Throw '*Pester failed*'
        Test-Path (Join-Path $TestDrive 'coverage-files.json') | Should -BeTrue
    }

    It 'adds failed test names and errors to the job summary' {
        Mock Invoke-Pester {
            [pscustomobject]@{
                TotalCount = 2; FailedCount = 1; FailedContainersCount = 0; PassedCount = 1
                Tests = @(
                    [pscustomobject]@{
                        Result = 'Failed'
                        ExpandedName = 'Deployment options fails when PAC output is invalid'
                        ErrorRecord = [pscustomobject]@{
                            Exception = [Exception]::new('Expected HTTP error status: 403')
                        }
                    }
                )
                CodeCoverage = @{ CommandsExecuted = @(); CommandsMissed = @() }
            }
        }

        { & (Join-Path $repoRoot 'scripts/Test-PowerShell.ps1') } | Should -Throw '*Pester failed*'
        $jobSummary = Get-Content $env:GITHUB_STEP_SUMMARY -Raw
        $jobSummary | Should -Match '# Failed PowerShell tests'
        $jobSummary | Should -Match 'Deployment options fails when PAC output is invalid'
        $jobSummary | Should -Match 'Expected HTTP error status: 403'
        Get-Content (Join-Path $TestDrive 'failed-tests-summary.md') -Raw | Should -Match 'Tests: 1 failed, 0 containers failed, 0 blocks failed'
    }

    It 'reports block-only failures and includes their error text' {
        Mock Invoke-Pester {
            [pscustomobject]@{
                TotalCount = 1; FailedCount = 0; FailedContainersCount = 0; FailedBlocksCount = 1; PassedCount = 1
                FailedBlocks = @(
                    [pscustomobject]@{
                        Result = 'Failed'
                        ExpandedName = 'Validation orchestration'
                        ErrorRecord = @([pscustomobject]@{
                            Exception = [Exception]::new('AfterAll failed')
                        })
                    }
                )
                CodeCoverage = @{ CommandsExecuted = @(); CommandsMissed = @() }
            }
        }

        { & (Join-Path $repoRoot 'scripts/Test-PowerShell.ps1') } | Should -Throw '*1 blocks failed*'
        $jobSummary = Get-Content $env:GITHUB_STEP_SUMMARY -Raw
        $jobSummary | Should -Match 'Validation orchestration'
        $jobSummary | Should -Match 'AfterAll failed'
    }

    It 'fails immediately if Git cannot enumerate repository files' {
        Mock git { $global:LASTEXITCODE = 1 }
        { & (Join-Path $repoRoot 'scripts/Test-PowerShell.ps1') } | Should -Throw '*Could not enumerate repository files*'
        Should -Invoke Invoke-Pester -Times 0 -Exactly
    }

    It 'attributes name-only diagnostic extents to the nearest owning function' -ForEach @(
        @{ FunctionName = 'New-SolutionCheckSeverityCount' }
        @{ FunctionName = 'New-Count' }
    ) {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'pipelines/scripts/build.ps1'), [ref]$tokens, [ref]$parseErrors)
        $definition = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $FunctionName
        }, $true)
        # Analyzer can highlight only a function name, not its body; synthesize that exact
        # extent from the current AST so comment/line changes do not invalidate this regression.
        $startOffset = $definition.Extent.StartOffset + 'function '.Length
        $diagnostic = [pscustomobject]@{
            Extent = [pscustomobject]@{ Text = $FunctionName; StartOffset = $startOffset; EndOffset = $startOffset + $FunctionName.Length }
            Line = $definition.Extent.StartLineNumber
            RuleName = 'PSUseShouldProcessForStateChangingFunctions'
            Message = 'Constructor finding'
        }
        Mock Invoke-ScriptAnalyzer { $diagnostic } -ParameterFilter { $Path -like '*build.ps1' }
        Mock Import-PowerShellDataFile {
            @{ Tools = @{}; AnalyzerSettings = @{}; Exceptions = @(
                @{ Path = 'pipelines/scripts/build.ps1'; Rule = $diagnostic.RuleName; Function = $FunctionName; Source = $FunctionName; Reason = 'In-memory constructor.' }
            ) }
        } -ParameterFilter { $Path -like '*powershell-validation.psd1' }
        Mock git {
            $global:LASTEXITCODE = 0
            if ($args -contains 'diff') { return "pipelines/scripts/common.ps1`0" }
            if ($args -contains 'ls-files' -and $args -notcontains '-z') { 'pipelines/scripts/common.ps1'; 'pipelines/scripts/build.ps1' }
        }
        & (Join-Path $repoRoot 'scripts/Test-PowerShell.ps1') | Should -Contain 'Passed 4 PowerShell tests.'
        Should -Invoke Invoke-Pester -Times 1 -Exactly
    }

    It 'resolves analyzer commands against engine modules and restores the caller module path' {
        Mock Invoke-ScriptAnalyzer {
            [pscustomobject]@{ ObservedModulePath = $env:PSModulePath }
        }
        $callerModulePath = Join-Path $TestDrive 'caller-modules'
        $savedModulePath = $env:PSModulePath
        try {
            $env:PSModulePath = $callerModulePath
            $diagnostic = Invoke-EngineModuleScriptAnalyzer -Path (Join-Path $repoRoot 'pipelines/scripts/common.ps1') -Settings @{}
            $env:PSModulePath | Should -Be $callerModulePath
        }
        finally {
            $env:PSModulePath = $savedModulePath
        }
        # Resolution must not depend on whichever modules the developer or runner
        # installed, or findings and their runtime would vary by machine.
        $diagnostic.ObservedModulePath | Should -Be (Join-Path $PSHOME 'Modules')
    }

    It 'reports file-level analyzer diagnostics that have no source extent' {
        Mock Invoke-ScriptAnalyzer {
            [pscustomobject]@{ Extent = $null; Line = $null; RuleName = 'PSUseBOMForUnicodeEncodedFile'; Message = 'Missing BOM encoding' }
        }
        { & (Join-Path $repoRoot 'scripts/Test-PowerShell.ps1') } | Should -Throw '*common.ps1:<file>: PSUseBOMForUnicodeEncodedFile: Missing BOM encoding*'
        Should -Invoke Invoke-Pester -Times 0 -Exactly
    }
}

Describe 'Repository analyzer policy' {
    It 'has no unused-parameter, naming, or output-type findings' {
        $policy = Import-PowerShellDataFile (Join-Path $repoRoot 'scripts/powershell-validation.psd1')
        $reviewedExceptionKeys = @{}
        foreach ($exception in $policy.Exceptions) {
            $reviewedExceptionKeys[('{0}|{1}|{2}|{3}' -f
                    $exception.Path.Replace('\', '/'),
                    $exception.Rule,
                    $exception.Function,
                    $exception.Source)] = $true
        }
        $paths = @(& git -C $repoRoot ls-files --cached --others --exclude-standard |
            Where-Object { $_ -match '\.(ps1|psm1|psd1)$' -and (Test-Path (Join-Path $repoRoot $_)) } | Sort-Object -Unique)
        $findings = @(
            foreach ($path in $paths) {
                $fullPath = Join-Path $repoRoot $path
                $tokens = $null
                $parseErrors = $null
                $ast = [System.Management.Automation.Language.Parser]::ParseFile($fullPath, [ref]$tokens, [ref]$parseErrors)
                foreach ($diagnostic in @(Invoke-EngineModuleScriptAnalyzer -Path $fullPath -Settings $policy.AnalyzerSettings |
                            Where-Object { $_.RuleName -in @('PSReviewUnusedParameter','PSUseSingularNouns','PSUseApprovedVerbs','PSUseOutputTypeCorrectly') })) {
                    $key = Get-AnalyzerFindingKey -Ast $ast -Diagnostic $diagnostic -Path $path
                    if (-not $reviewedExceptionKeys.ContainsKey($key)) {
                        $diagnostic
                    }
                }
            }
        )
        $findings | Should -BeNullOrEmpty
    }

    It 'limits blanket unused-parameter suppressions to empty mock command stubs' {
        $paths = @(& git -C $repoRoot ls-files --cached --others --exclude-standard |
            Where-Object { $_ -match '\.(ps1|psm1)$' } | Sort-Object -Unique)
        foreach ($path in $paths) {
            $tokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot $path), [ref]$tokens, [ref]$parseErrors)
            foreach ($paramBlock in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.ParamBlockAst] }, $true)) {
                foreach ($attribute in $paramBlock.Attributes) {
                    if ($attribute.TypeName.FullName -notmatch 'SuppressMessage(Attribute)?$' -or
                        $attribute.PositionalArguments.Count -lt 2 -or
                        $attribute.PositionalArguments[0].Value -ne 'PSReviewUnusedParameter') { continue }
                    @($attribute.NamedArguments | Where-Object { $_.ArgumentName -eq 'Justification' -and -not [string]::IsNullOrWhiteSpace($_.Argument.Value) }).Count | Should -Be 1
                    if ([string]::IsNullOrWhiteSpace($attribute.PositionalArguments[1].Value)) {
                        $path | Should -BeLike 'tests/*'
                        $paramBlock.Parent.Parent | Should -BeOfType ([System.Management.Automation.Language.FunctionDefinitionAst])
                        $paramBlock.Parent.EndBlock.Statements.Count | Should -Be 0
                    }
                }
            }
        }
    }

    It 'matches each reviewed state-change exception exactly once without disabling the rule' {
        $policy = Import-PowerShellDataFile (Join-Path $repoRoot 'scripts/powershell-validation.psd1')
        $exceptions = @($policy.Exceptions | Where-Object { $_.Rule -eq 'PSUseShouldProcessForStateChangingFunctions' })
        $exceptions.Count | Should -Be 18
        foreach ($group in $exceptions | Group-Object Path) {
            $diagnostics = @(Invoke-ScriptAnalyzer -Path (Join-Path $repoRoot $group.Name) -Settings $policy.AnalyzerSettings |
                Where-Object { $_.RuleName -eq 'PSUseShouldProcessForStateChangingFunctions' })
            $diagnostics.Count | Should -Be $group.Count
            foreach ($exception in $group.Group) {
                $exception.Source | Should -Be $exception.Function
                @($diagnostics | Where-Object { $_.Extent.Text -eq $exception.Source }).Count | Should -Be 1
                $exception.Reason | Should -Not -BeNullOrEmpty
            }
        }
        @(Invoke-ScriptAnalyzer -ScriptDefinition 'function New-UnreviewedResource { Set-Content resource.txt example }' -Settings $policy.AnalyzerSettings |
            Where-Object { $_.RuleName -eq 'PSUseShouldProcessForStateChangingFunctions' }).Count | Should -Be 1
    }

    It 'defines each function name at most once in every tracked PowerShell file' {
        # NUL-delimited output preserves paths with spaces or non-ASCII characters.
        $rawPaths = @(& git -c core.quotepath=false -C $repoRoot ls-files -z --cached --others --exclude-standard)
        $gitExitCode = $LASTEXITCODE
        $gitExitCode | Should -Be 0 -Because 'the duplicate guard must enumerate tracked files successfully'
        $paths = @((@($rawPaths) -join "`0").Split([char]0, [StringSplitOptions]::RemoveEmptyEntries) |
            Where-Object { $_ -match '\.(ps1|psm1)$' -and (Test-Path -LiteralPath (Join-Path $repoRoot $_)) } |
            Sort-Object -Unique)
        $paths | Should -Not -BeNullOrEmpty -Because 'the duplicate guard must inspect the tracked PowerShell files'
        $paths | Should -Contain 'setup/setup-common.ps1'
        $duplicates = @()
        foreach ($path in $paths) {
            $tokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile(
                (Join-Path $repoRoot $path), [ref]$tokens, [ref]$parseErrors)
            foreach ($group in @($ast.FindAll({
                            param($node)
                            $node -is [System.Management.Automation.Language.FunctionDefinitionAst]
                        }, $true) | Group-Object Name | Where-Object Count -gt 1)) {
                $lines = @($group.Group | ForEach-Object { $_.Extent.StartLineNumber })
                $duplicates += "${path}: function '$($group.Name)' is defined $($group.Count) times at lines $($lines -join ', ')"
            }
        }
        $duplicates | Should -BeNullOrEmpty
    }

    It 'uses default rules with only the intentional host-output exclusion' {
        $policy = Import-PowerShellDataFile (Join-Path $repoRoot 'scripts/powershell-validation.psd1')
        $policy.AnalyzerSettings.IncludeDefaultRules | Should -BeTrue
        $policy.AnalyzerSettings.ContainsKey('IncludeRules') | Should -BeFalse
        $policy.AnalyzerSettings.ExcludeRules | Should -Be @('PSAvoidUsingWriteHost')
    }

    It 'reports naming, unused parameters, and empty catches without rejecting host output' {
        $policy = Import-PowerShellDataFile (Join-Path $repoRoot 'scripts/powershell-validation.psd1')
        $definition = 'function Parse-Things { param($Unused) Write-Host "status"; try { Get-Item missing } catch {} }'
        $rules = @(Invoke-ScriptAnalyzer -ScriptDefinition $definition -Settings $policy.AnalyzerSettings | Select-Object -ExpandProperty RuleName)
        $rules | Should -Contain PSUseApprovedVerbs
        $rules | Should -Contain PSReviewUnusedParameter
        $rules | Should -Contain PSAvoidUsingEmptyCatchBlock
        $rules | Should -Not -Contain PSAvoidUsingWriteHost
    }
}

Describe 'Validation gate enforcement' {
    BeforeEach {
        $fixtureRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
        # Inject regressions into a disposable source copy. A child validator must fail before
        # reaching Pester, avoiding recursive execution of this validation suite.
        # Copy only the validator and the files these cases edit. Copying the whole repository
        # made each child analyzer pass scan every tracked source file, which dominated this
        # suite; the policy exceptions for files that are absent simply stay unmatched, and
        # the cases assert one specific failure rather than the absence of others.
        $sourcePaths = @(
            'scripts/Test-PowerShell.ps1'
            'scripts/analyzer.ps1'
            'scripts/sharding.ps1'
            'scripts/coverage.ps1'
            'scripts/powershell-validation.psd1'
            'setup/azdo/identity-and-variable-groups.ps1'
        )
        foreach ($relativePath in $sourcePaths) {
            $destinationPath = Join-Path $fixtureRoot $relativePath
            New-Item -ItemType Directory -Path (Split-Path $destinationPath -Parent) -Force | Out-Null
            Copy-Item -LiteralPath (Join-Path $repoRoot $relativePath) -Destination $destinationPath -Force
        }
        & git -C $fixtureRoot init --quiet
        $LASTEXITCODE | Should -Be 0
        Set-Content -LiteralPath (Join-Path $fixtureRoot 'validator-entry.ps1') -Value @'
param([string]$ValidatorPath)
try {
    & $ValidatorPath
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
'@
    }

    It 'fails on an unexpected analyzer finding' {
        Set-Content -LiteralPath (Join-Path $fixtureRoot 'regression-probe.ps1') -Value '$matches = @()'
        $output = @(& pwsh -NoProfile -File (Join-Path $fixtureRoot 'validator-entry.ps1') -ValidatorPath (Join-Path $fixtureRoot 'scripts/Test-PowerShell.ps1') 2>&1)
        $LASTEXITCODE | Should -Not -Be 0
        ($output | Out-String) | Should -Match 'PSAvoidAssignmentToAutomaticVariable'
    }

    It 'fails when a documented exception no longer matches' {
        $setupPath = Join-Path $fixtureRoot 'setup/azdo/identity-and-variable-groups.ps1'
        $content = (Get-Content -LiteralPath $setupPath -Raw).Replace(
            'ConvertTo-SecureString -String $adoAccessToken.Token -AsPlainText -Force', '$null')
        Set-Content -LiteralPath $setupPath -Value $content
        $output = @(& pwsh -NoProfile -File (Join-Path $fixtureRoot 'validator-entry.ps1') -ValidatorPath (Join-Path $fixtureRoot 'scripts/Test-PowerShell.ps1') 2>&1)
        $LASTEXITCODE | Should -Not -Be 0
        ($output | Out-String) | Should -Match 'Analyzer exception must match exactly one\s+finding;\s+found 0'
    }
}
