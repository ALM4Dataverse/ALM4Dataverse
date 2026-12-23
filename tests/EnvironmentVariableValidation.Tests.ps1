[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixtures create isolated temporary artifacts under Pester TestDrive.')]
param()

BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')

    function New-TestEnvironmentVariableSolutionPackage {
        param(
            [Parameter(Mandatory)][string]$Path,
            [Parameter()][hashtable]$Entries = @{}
        )
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
        $zip = [System.IO.Compression.ZipFile]::Open($Path, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $xml = '<ImportExportXml><SolutionManifest><Version>1.0.0.0</Version></SolutionManifest></ImportExportXml>'
            $entry = $zip.CreateEntry('solution.xml')
            $writer = [System.IO.StreamWriter]::new($entry.Open())
            try { $writer.Write($xml) } finally { $writer.Dispose() }
            foreach ($name in $Entries.Keys) {
                $entry = $zip.CreateEntry([string]$name)
                $writer = [System.IO.StreamWriter]::new($entry.Open())
                try { $writer.Write([string]$Entries[$name]) } finally { $writer.Dispose() }
            }
        }
        finally { $zip.Dispose() }
    }
}

Describe 'Environment variable definition metadata and validation' {
    It 'parses metadata and applies length, regex and numeric rules without exposing the value' {
        $config = '{"control":{"customerrormessage":"Enter the full site URL"},"validation":{"minlength":30,"maxlength":200,"regex":"^https://[a-z0-9-]+\\.sharepoint\\.com/sites/[^/]+/?$"}}'
        $definition = Get-AlmEnvironmentVariableDefinitionMetadata -Definition @{
            schemaname         = 'joh_testText'
            displayname        = [pscustomobject]@{ default = 'Test URL' }
            isrequired         = 1
            hint               = 'https://contoso.sharepoint.com/sites/hr'
            learnmoreurl       = 'https://example.invalid/runbook'
            inputcontrolconfig = $config
        }
        $definition.SchemaName | Should -Be 'joh_testText'
        $definition.IsRequired | Should -BeTrue
        $definition.Hint | Should -Be 'https://contoso.sharepoint.com/sites/hr'
        $definition.LearnMoreUrl | Should -Be 'https://example.invalid/runbook'
        $definition.Config.CustomErrorMessage | Should -Be 'Enter the full site URL'
        $definition.HasValidationRules | Should -BeTrue
        $definition.HasNewMetadata | Should -BeTrue

        $short = Test-AlmEnvironmentVariableValue -Definition $definition -Value 'bad-secret-value'
        $short.Status | Should -Be 'Invalid'
        $short.Rule | Should -Be 'minlength'
        $short.Message | Should -Be 'Enter the full site URL'
        $short.Message | Should -Not -Match 'bad-secret-value'

        $badRegex = Test-AlmEnvironmentVariableValue -Definition $definition -Value 'https://bad.example.invalid/sites/hr/extra'
        $badRegex.Status | Should -Be 'Invalid'
        $badRegex.Rule | Should -Be 'regex'

        $valid = Test-AlmEnvironmentVariableValue -Definition $definition -Value 'https://contoso.sharepoint.com/sites/hr'
        $valid.Status | Should -Be 'Valid'
        $valid.IsValid | Should -BeTrue

        $numericDefinition = @{
            schemaname         = 'contoso_limit'
            hint               = '10.5'
            inputcontrolconfig = '{"inputcontroltype":"textbox","control":{"minvalue":1,"maxvalue":10},"validation":{"minvalue":1,"maxvalue":10,"maxdecimalplaces":1}}'
        }
        $tooManyPlaces = Test-AlmEnvironmentVariableValue -Definition $numericDefinition -Value '9.55'
        $tooManyPlaces.Status | Should -Be 'Invalid'
        $tooManyPlaces.Rule | Should -Be 'maxdecimalplaces'
        $tooManyPlaces.Message | Should -Match "contoso_limit.*at most 1 decimal place"
        $tooManyPlaces.Message | Should -Match "Use a value such as '10\.5'"
        (Test-AlmEnvironmentVariableValue -Definition $numericDefinition -Value 'not-a-number').Status | Should -Be 'Invalid'
        (Test-AlmEnvironmentVariableValue -Definition $numericDefinition -Value '11').Rule | Should -Be 'maxvalue'
        (Test-AlmEnvironmentVariableValue -Definition $numericDefinition -Value '0').Rule | Should -Be 'minvalue'
        (Test-AlmEnvironmentVariableValue -Definition $numericDefinition -Value '9.5').Status | Should -Be 'Valid'
    }

    It 'reports malformed metadata as unassessable and supports control input types' {
        (ConvertFrom-AlmEnvironmentVariableInputControlConfig -Value '').HasConfiguration | Should -BeFalse
        (ConvertFrom-AlmEnvironmentVariableInputControlConfig -Value '{bad').IsValid | Should -BeFalse
        (ConvertFrom-AlmEnvironmentVariableInputControlConfig -Value '[]').ParseError | Should -Match 'JSON object'
        (ConvertFrom-AlmEnvironmentVariableInputControlConfig -Value 42).IsValid | Should -BeFalse

        $toggle = Get-AlmEnvironmentVariableDefinitionMetadata -Definition @{ schemaname = 'contoso_flag'; inputcontrolconfig = '{"inputcontroltype":"toggle","futurekey":true}' }
        $toggle.InputControlType | Should -Be 'toggle'
        $toggle.Config.HasUnknownRules | Should -BeFalse
        (Get-AlmEnvironmentVariableValidationSummary -Definition $toggle) | Should -Match 'Input control type: toggle'

        $unknownRuleDefinition = @{ schemaname = 'contoso_unknown'; inputcontrolconfig = '{"validation":{"minlenght":30}}' }
        $unknownRule = Test-AlmEnvironmentVariableValue -Definition $unknownRuleDefinition -Value 'x'
        $unknownRule.Status | Should -Be 'Unassessable'
        $unknownRule.Reason | Should -Match 'unrecognized validation rules: minlenght'
        (Get-AlmEnvironmentVariableValidationSummary -Definition $unknownRuleDefinition) | Should -Match 'unrecognized rules: minlenght'

        $badRegex = Test-AlmEnvironmentVariableValue -Definition @{ schemaname = 'contoso_bad'; inputcontrolconfig = '{"validation":{"regex":"("}}' } -Value 'x'
        $badRegex.Status | Should -Be 'Unassessable'
        $badRegex.Reason | Should -Match 'regular expression'

        $badLength = Test-AlmEnvironmentVariableValue -Definition @{ schemaname = 'contoso_len'; inputcontrolconfig = '{"validation":{"minlength":"abc"}}' } -Value 'x'
        $badLength.Status | Should -Be 'Unassessable'

        $badRange = Test-AlmEnvironmentVariableValue -Definition @{ schemaname = 'contoso_range'; inputcontrolconfig = '{"validation":{"minvalue":10,"maxvalue":1}}' } -Value '5'
        $badRange.Status | Should -Be 'Unassessable'

        $maxLength = Test-AlmEnvironmentVariableValue -Definition @{ schemaname = 'contoso_max'; inputcontrolconfig = '{"validation":{"maxlength":2}}' } -Value 'abc'
        $maxLength.Rule | Should -Be 'maxlength'
        $maxLength.Message | Should -Not -Match 'abc'

        (Get-AlmEnvironmentVariableBoolean -Value 'true') | Should -BeTrue
        (Get-AlmEnvironmentVariableBoolean -Value 1) | Should -BeTrue
        (Get-AlmEnvironmentVariableBoolean -Value 'no') | Should -BeFalse
        (Get-AlmEnvironmentVariableTextValue -Value ([pscustomobject]@{ Label = [pscustomobject]@{ default = 'Shown' } })) | Should -Be 'Shown'
    }

    It 'reads definitions and value components from packages and unpacked solution source' {
        $definitionXml = @'
<environmentvariabledefinition schemaname="joh_testText">
  <displayname default="testText"><label description="testText" languagecode="1033" /></displayname>
  <hint default="https://contoso.sharepoint.com/sites/hr"><label description="https://contoso.sharepoint.com/sites/hr" languagecode="1033" /></hint>
  <inputcontrolconfig>{"validation":{"minlength":30}}</inputcontrolconfig>
  <isrequired>1</isrequired>
  <learnmoreurl>https://example.invalid/runbook</learnmoreurl>
</environmentvariabledefinition>
'@
        $valueXml = '<environmentvariablevalue><schemaname>joh_testText</schemaname><value>secret</value></environmentvariablevalue>'
        $zipPath = Join-Path $TestDrive 'Example_managed.zip'
        New-TestEnvironmentVariableSolutionPackage -Path $zipPath -Entries @{
            'Entities/environmentvariabledefinition/joh_testText/environmentvariabledefinition.xml' = $definitionXml
            'Entities/environmentvariablevalue/joh_testText/environmentvariablevalue.xml' = $valueXml
        }

        $package = Get-AlmEnvironmentVariableDefinitionFromSolutionPackage -Path $zipPath -SolutionName 'Example'
        $package.IsReadable | Should -BeTrue
        $package.Definitions.Count | Should -Be 1
        $package.Definitions[0].SchemaName | Should -Be 'joh_testText'
        $package.Definitions[0].IsRequired | Should -BeTrue
        $package.Definitions[0].Hint | Should -Be 'https://contoso.sharepoint.com/sites/hr'
        $package.Definitions[0].LearnMoreUrl | Should -Be 'https://example.invalid/runbook'
        $package.ValueComponents.Count | Should -Be 1
        $package.ValueComponents[0].SchemaName | Should -Be 'joh_testText'

        $missing = Get-AlmEnvironmentVariableDefinitionFromSolutionPackage -Path (Join-Path $TestDrive 'missing.zip')
        $missing.IsReadable | Should -BeFalse
        $notZip = Join-Path $TestDrive 'bad.zip'
        Set-Content -LiteralPath $notZip -Value 'not a zip'
        (Get-AlmEnvironmentVariableDefinitionFromSolutionPackage -Path $notZip).IsReadable | Should -BeFalse

        $artifact = Join-Path $TestDrive 'artifact'
        New-Item -ItemType Directory -Path (Join-Path $artifact 'solutions') -Force | Out-Null
        $unmanaged = Join-Path $artifact 'solutions/Example.zip'
        New-TestEnvironmentVariableSolutionPackage -Path $unmanaged -Entries @{
            'Entities/environmentvariabledefinition/joh_testText/environmentvariabledefinition.xml' = $definitionXml
        }
        $config = @{ solutions = @(@{ name = 'Example'; deployUnmanaged = $true }) }
        $fromArtifact = Get-AlmArtifactEnvironmentVariableDefinition -ArtifactsPath $artifact -Config $config
        $fromArtifact.Definitions.Count | Should -Be 1
        $fromArtifact.Definitions[0].SolutionName | Should -Be 'Example'

        $missingArtifact = Join-Path $TestDrive 'artifact-missing'
        New-Item -ItemType Directory -Path (Join-Path $missingArtifact 'solutions') -Force | Out-Null
        $missingArtifactResult = Get-AlmArtifactEnvironmentVariableDefinition -ArtifactsPath $missingArtifact -Config @{ solutions = @(@{ name = 'Missing' }) }
        $missingArtifactResult.UnreadablePackages.Count | Should -Be 1
        $missingArtifactResult.UnreadablePackages[0].SolutionName | Should -Be 'Missing'
        $missingArtifactResult.UnreadablePackages[0].ErrorMessage | Should -Match 'not found'

        $sourceRoot = Join-Path $TestDrive 'source'
        $sourceSolution = Join-Path $sourceRoot 'solutions/Example'
        New-Item -ItemType Directory -Path (Join-Path $sourceSolution 'Entities/environmentvariabledefinition/joh_testText') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $sourceSolution 'Entities/environmentvariablevalue/joh_testText') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $sourceSolution 'Entities/environmentvariabledefinition/joh_testText/environmentvariabledefinition.xml') -Value $definitionXml
        Set-Content -LiteralPath (Join-Path $sourceSolution 'Entities/environmentvariablevalue/joh_testText/environmentvariablevalue.xml') -Value $valueXml
        Set-Content -LiteralPath (Join-Path $sourceSolution 'customizations.xml') -Value '<ImportExportXml><Entities><EnvironmentVariableDefinition><schemaname>legacy_defined</schemaname><isrequired>0</isrequired></EnvironmentVariableDefinition></Entities></ImportExportXml>'
        $source = Get-AlmEnvironmentVariableDefinitionFromSolutionSource -SolutionPath $sourceSolution -SolutionName 'Example'
        $source.Definitions.Count | Should -Be 2
        $source.ValueComponents.Count | Should -Be 1
        $legacy = $source.Definitions | Where-Object SchemaName -eq 'legacy_defined'
        $legacy.HasNewMetadata | Should -BeFalse
        $missingSource = Get-AlmEnvironmentVariableDefinitionFromSolutionSource -SolutionPath (Join-Path $TestDrive 'no-solution')
        $missingSource.Definitions.Count | Should -Be 0

        $caseSolution = Join-Path $sourceRoot 'solutions/CaseTest'
        New-Item -ItemType Directory -Path (Join-Path $caseSolution 'Other') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $caseSolution 'Other/Customizations.xml') -Value '<ImportExportXml><Entities><EnvironmentVariableDefinition><schemaname>case_defined</schemaname><isrequired>0</isrequired></EnvironmentVariableDefinition><EnvironmentVariableValue><schemaname>case_defined</schemaname><value>secret</value></EnvironmentVariableValue></Entities></ImportExportXml>'
        $caseSource = Get-AlmEnvironmentVariableDefinitionFromSolutionSource -SolutionPath $caseSolution -SolutionName 'CaseTest'
        $caseSource.Definitions.Count | Should -Be 1
        $caseSource.ValueComponents.Count | Should -Be 1

        $malformedZip = Join-Path $TestDrive 'malformed-definition.zip'
        New-TestEnvironmentVariableSolutionPackage -Path $malformedZip -Entries @{
            'Entities/environmentvariabledefinition/contoso_broken/environmentvariabledefinition.xml' = '<environmentvariabledefinition><broken'
        }
        $malformed = Get-AlmEnvironmentVariableDefinitionFromSolutionPackage -Path $malformedZip -SolutionName 'Example'
        $malformed.IsReadable | Should -BeTrue
        $malformed.Definitions.Count | Should -Be 1
        $malformed.Definitions[0].SchemaName | Should -Be 'contoso_broken'
        $malformed.Definitions[0].Config.IsValid | Should -BeFalse
    }
}
