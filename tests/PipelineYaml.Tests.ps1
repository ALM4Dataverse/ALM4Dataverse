BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $policy = Import-PowerShellDataFile (Join-Path $repoRoot 'scripts/powershell-validation.psd1')
    Import-Module powershell-yaml -RequiredVersion $policy.Tools['powershell-yaml']
    $yamlRoots = @(
        '.github/workflows'
        '.github/actions'
        'copy-to-your-repo/.github/workflows'
        'pipelines'
    )
    $script:yamlFiles = @(
        foreach ($root in $yamlRoots) {
            Get-ChildItem -LiteralPath (Join-Path $repoRoot $root) -Recurse -File |
                Where-Object { $_.Extension -in '.yml', '.yaml' }
        }
    )
    $script:buildTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/build.yml') -Raw
    $script:buildJobTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/jobs/build.yml') -Raw

    # Evaluate the Azure Pipelines runtime conditions the template emits so
    # pull-request target-branch selection is tested as behavior, not text. Only
    # and/or/eq/succeeded and variables[...] are used by these conditions.
    if (-not ('AlmAzureConditionTestEvaluator' -as [type])) {
        Add-Type -TypeDefinition @'
public static class AlmAzureConditionTestEvaluator
{
    public static bool Eq(object left, object right)
    {
        return string.Equals((string)left, (string)right, System.StringComparison.OrdinalIgnoreCase);
    }

    public static bool And(params bool[] values)
    {
        foreach (var value in values) { if (!value) { return false; } }
        return true;
    }

    public static bool Or(params bool[] values)
    {
        foreach (var value in values) { if (value) { return true; } }
        return false;
    }
}
'@
    }

    function Test-AzureCondition {
        param(
            [Parameter(Mandatory)][string]$Condition,
            [Parameter(Mandatory)][hashtable]$Variables
        )

        $expression = $Condition.Replace('and(', '[AlmAzureConditionTestEvaluator]::And(').
            Replace('or(', '[AlmAzureConditionTestEvaluator]::Or(').
            Replace('eq(', '[AlmAzureConditionTestEvaluator]::Eq(').
            Replace('succeeded()', '$true')
        foreach ($variableName in $Variables.Keys) {
            $value = ([string]$Variables[$variableName]).Replace("'", "''")
            $expression = $expression.Replace("variables['$variableName']", "'$value'")
        }
        return [bool](& ([scriptblock]::Create($expression)))
    }
}

Describe 'Workflow and pipeline YAML validation' {
    It 'never puts a pull-request variable inside an inline script' {
        # These variables are undefined outside pull-request runs. Azure DevOps then leaves
        # the macro text in the script and PowerShell runs it as a command.
        $lines = foreach ($file in @($script:yamlFiles | Where-Object { $_.FullName -match '[\\/]pipelines[\\/]' })) {
            Select-String -LiteralPath $file.FullName -Pattern '\$\(System\.PullRequest\.' |
                Where-Object { $_.Line -notmatch '^\s*[A-Z][A-Z0-9_]*: \$\(System\.PullRequest\.[A-Za-z]+\)\s*$' } |
                ForEach-Object { "$($file.Name):$($_.LineNumber): $($_.Line.Trim())" }
        }

        $lines | Should -BeNullOrEmpty
    }

    It 'publishes only a completed pre-validation BUILD snapshot on both providers' {
        $azdo = $script:buildJobTemplate
        $github = Get-Content -LiteralPath (Join-Path $repoRoot '.github/actions/build/action.yml') -Raw
        $azdo.IndexOf('snapshot-build-artifacts.ps1') | Should -BeLessThan $azdo.IndexOf('resolvebuildvalidationbaseline.ps1')
        $azdo.IndexOf('snapshot-build-artifacts.ps1') | Should -BeLessThan $azdo.IndexOf('Deploy baseline and candidate to BUILD validation environment')
        $azdo | Should -Match "condition: and\(always\(\), eq\(variables\['BuildSnapshotStarted'\], 'true'\)\)"
        ([regex]::Matches($azdo, "condition: and\(always\(\), eq\(variables\['snapshot\.Ready'\], 'true'\)")).Count | Should -Be 3
        $azdo.IndexOf('snapshot-build-artifacts.ps1') | Should -BeLessThan $azdo.IndexOf('variable=Ready;isOutput=true')
        $azdo | Should -Match 'targetPath: ''\$\(snapshot\.BaselinePath\)'''
        $azdo | Should -Match 'targetPath: ''\$\(snapshot\.PublishPath\)'''
        $azdo | Should -Not -Match "(?m)^\s*targetPath: '\`$\(Build\.ArtifactStagingDirectory\)'\s*$"
        $github.IndexOf('snapshot-build-artifacts.ps1') | Should -BeLessThan $github.IndexOf('deploy-build-validation.ps1" `')
        ([regex]::Matches($github, "if: always\(\) && steps\.build-and-validation\.outputs\.publish_path != ''")).Count | Should -Be 2
        $github | Should -Not -Match 'path: \$\{\{ github\.workspace \}\}/artifacts/'
        $github | Should -Match 'catch \{\s*\$buildError = \$_'
    }

    It 'publishes operation summaries and keeps generated deployment concurrency non-cancelling' {
        foreach ($actionName in @('build', 'export', 'import', 'deploy')) {
            $action = Get-Content -LiteralPath (Join-Path $repoRoot ".github/actions/$actionName/action.yml") -Raw
            $action | Should -Match 'Write-AlmCiOperationSummary'
            $action | Should -Match '\. "\$env:GITHUB_ACTION_PATH/\.\./\.\./\.\./pipelines/scripts/ci-output\.ps1"'
        }
        foreach ($templateName in @('jobs/build.yml', 'export.yml', 'import.yml', 'stages/deploy-environment.yml')) {
            $template = Get-Content -LiteralPath (Join-Path $repoRoot "pipelines/templates/$templateName") -Raw
            $template | Should -Match 'Write-AlmCiOperationSummary'
        }
        $generator = Get-Content -LiteralPath (Join-Path $repoRoot 'setup/github/workflow-template-updates.ps1') -Raw
        $generator | Should -Match "cancel-in-progress: false"
        $generator | Should -Not -Match "cancel-in-progress: true"
        $generator | Should -Not -Match 'actions: write'
        $generator | Should -Match 'actions: read'
    }

    It 'serializes mutating Azure DevOps stages with sequential lock behavior' {
        foreach ($templateName in @('build.yml', 'export.yml', 'import.yml', 'stages/deploy-environment.yml')) {
            $path = Join-Path $repoRoot "pipelines/templates/$templateName"
            $template = Get-Content -LiteralPath $path -Raw | ConvertFrom-Yaml
            $stage = @($template.stages)[0]
            $stage.lockBehavior | Should -Be 'sequential'
        }
        $deploymentTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/stages/deploy-environment.yml') -Raw
        $deploymentTemplate | Should -Match "group: 'Environment-\$\{\{ parameters\.environmentName \}\}'"
    }

    It 'guards Playwright artifact uploads on both providers when no reports exist' {
        foreach ($templateName in @('jobs/build.yml', 'export.yml', 'import.yml', 'stages/deploy-environment.yml', 'test.yml')) {
            $template = Get-Content -LiteralPath (Join-Path $repoRoot "pipelines/templates/$templateName") -Raw
            $template | Should -Match "displayName: 'Detect Playwright artifacts'"
            $template | Should -Match "condition: and\(always\(\), eq\(variables\['HasPlaywrightReport'\], 'true'\)\)"
            $template | Should -Match "condition: and\(always\(\), eq\(variables\['HasPlaywrightResults'\], 'true'\)\)"
            $template | Should -Not -Match "displayName: 'Publish Playwright report'\s+condition: always\(\)"
            $template | Should -Not -Match "displayName: 'Publish Playwright results'\s+condition: always\(\)"
        }
        foreach ($actionName in @('build', 'export', 'import', 'deploy')) {
            $action = Get-Content -LiteralPath (Join-Path $repoRoot ".github/actions/$actionName/action.yml") -Raw
            $action | Should -Match 'if-no-files-found:\s*ignore'
        }
    }

    It 'publishes the Markdown environment analysis in both provider job summaries' {
        $githubAction = Get-Content -LiteralPath (Join-Path $repoRoot '.github/actions/analyze-environment/action.yml') -Raw
        $azureTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/stages/analyze-environment.yml') -Raw

        $githubAction | Should -Match 'GITHUB_STEP_SUMMARY'
        $githubAction | Should -Match 'ChangeExtension\(\$env:REPORT_PATH, ''\.md''\)'
        $githubAction | Should -Match 'assert-environment-analysis-drift\.ps1'
        $githubAction.IndexOf('Clear previous analysis reports') | Should -BeLessThan $githubAction.IndexOf('Validate shared template version')
        $azureTemplate | Should -Match 'task\.uploadsummary\]\$summaryPath'
        $azureTemplate | Should -Match 'environment-analysis-report\.json'
        $azureTemplate | Should -Match 'assert-environment-analysis-drift\.ps1'
        $azureTemplate | Should -Match 'dependsOn: \[\]'
        $azureTemplate | Should -Match "artifact: 'environment-analysis-report-\$\{\{ parameters\.targetId \}\}'"
        $azureTemplate | Should -Match 'path: s/application'
        $azureTemplate | Should -Match 'path: s/ALM4Dataverse'
        $azureTemplate | Should -Match '-RepositoryPath "\$\(Pipeline\.Workspace\)/s/application"'
        $azureTemplate.IndexOf('Clear previous environment analysis reports') | Should -BeLessThan $azureTemplate.IndexOf('validate-shared-template-version.yml')
        $azureTemplate.IndexOf('PublishPipelineArtifact@1') | Should -BeLessThan $azureTemplate.IndexOf('Fail when confirmed environment drift is detected')
    }

    It 'routes PowerShell command coverage through the tested pull request helper' {
        $workflow = ConvertFrom-Yaml -Yaml (Get-Content -LiteralPath (Join-Path $repoRoot '.github/workflows/validation.yml') -Raw)
        $step = @($workflow.jobs.'validate-powershell'.steps | Where-Object { $_.ContainsKey('name') -and $_['name'] -eq 'Run PowerShell validation suite' })

        $step.Count | Should -Be 1
        $step[0].run | Should -Match '(?m)^\s*\. \./scripts/coverage\.ps1$'
        $step[0].run | Should -Match 'Test-CoverageEnforcementRequired -EventName \$env:GITHUB_EVENT_NAME -EventPath \$env:GITHUB_EVENT_PATH'
        $step[0].run | Should -Match '\$parameters\.AllFilesCoverage = \$true'
        $step[0].run | Should -Match '\$parameters\.SkipCoverage = \$true'
    }

    It 'passes BUILD names and target branches through safely serialized environment values' {
        $azureTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/stages/analyze-environment.yml') -Raw

        $azureTemplate | Should -Match '\$buildPipelineName = ConvertFrom-Json -InputObject \$env:ALM4DATAVERSE_BUILD_PIPELINE_NAME'
        $azureTemplate | Should -Match '\$targetBranch = ConvertFrom-Json -InputObject \$env:ALM4DATAVERSE_TARGET_BRANCH'
        $azureTemplate | Should -Match 'BuildPipelineName \$buildPipelineName'
        $azureTemplate | Should -Match 'BranchName \$targetBranch'
        $azureTemplate | Should -Match 'ALM4DATAVERSE_BUILD_PIPELINE_NAME: \$\{\{ convertToJson\(parameters\.buildPipelineName\) \}\}'
        $azureTemplate | Should -Match 'ALM4DATAVERSE_TARGET_BRANCH: \$\{\{ convertToJson\(parameters\.targetBranch\) \}\}'
        $azureTemplate | Should -Not -Match "BuildPipelineName '\$\{\{ parameters\.buildPipelineName \}\}'"
        $azureTemplate | Should -Not -Match "BranchName '\$\{\{ parameters\.targetBranch \}\}'"
        $azureTemplate | Should -Match '\$env:POWERPLATFORM_BUILD_TOOLS_CLIENT_SECRET'
        $azureTemplate | Should -Match '\$env:BUILD_TOOLS_CLIENT_SECRET'
        $azureTemplate | Should -Match 'POWERPLATFORM_BUILD_TOOLS_CLIENT_SECRET: \$\(PowerPlatformSetConnectionVariables\.BuildTools\.ClientSecret\)'
        $azureTemplate | Should -Match 'BUILD_TOOLS_CLIENT_SECRET: \$\(BuildTools\.ClientSecret\)'
        $azureTemplate | Should -Not -Match "'\$\(PowerPlatformSetConnectionVariables\.BuildTools\.ClientSecret\)'"
        $azureTemplate | Should -Not -Match "'\$\(BuildTools\.ClientSecret\)'"
    }

    It 'parses every repository workflow, action, and Azure DevOps pipeline YAML file' {
        $failures = [System.Collections.Generic.List[string]]::new()
        foreach ($file in $script:yamlFiles) {
            try {
                $null = ConvertFrom-Yaml -Yaml (Get-Content -LiteralPath $file.FullName -Raw) -ErrorAction Stop
            }
            catch {
                $relativePath = [System.IO.Path]::GetRelativePath($repoRoot, $file.FullName)
                $failures.Add(('{0}: {1}' -f $relativePath, $_.Exception.Message))
            }
        }

        $failures | Should -BeNullOrEmpty
    }

    It 'includes portable PAC metadata without exposing other hidden BUILD files' {
        $action = ConvertFrom-Yaml -Yaml (Get-Content -LiteralPath (Join-Path $repoRoot '.github/actions/build/action.yml') -Raw)
        $upload = $action.runs.steps | Where-Object { $_['id'] -eq 'upload-build-artifacts' }
        $upload.with['include-hidden-files'] | Should -BeTrue
        $root = '${{ steps.build-and-validation.outputs.publish_path }}'
        ($upload.with.path.Trim() -split '\r?\n') -join '|' |
            Should -BeExactly "$root/|!$root/**/.*|$root/**/.portalconfig/manifest.yml|$root/**/.portalconfig/portallanguage.yml"
    }

    It 'delimits BUILD tag refspecs and verifies Azure deployment tag commits before moving pointers' {
        $buildTemplate = $script:buildJobTemplate
        $deploymentTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/stages/deploy-environment.yml') -Raw

        $buildTemplate | Should -Match 'refs/tags/\$\{tagName\}:refs/tags/\$\{tagName\}'
        $deploymentTemplate | Should -Match '\$targetCommit -ine \[string\]\$metadata\.sourceCommit'
        $deploymentTemplate.IndexOf('$targetCommit -ine [string]$metadata.sourceCommit') |
            Should -BeLessThan $deploymentTemplate.IndexOf('git tag -f -a "$environmentTag"')
    }

    It 'configures a committer identity before creating the annotated environment tag' {
        $deploymentTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/stages/deploy-environment.yml') -Raw

        $deploymentTemplate | Should -Match '\$env:BUILD_REQUESTEDFOR'
        $deploymentTemplate | Should -Match '\$env:BUILD_REQUESTEDFOREMAIL'
        $deploymentTemplate.IndexOf('git config user.name') |
            Should -BeGreaterThan -1
        $deploymentTemplate.IndexOf('git config user.email') |
            Should -BeGreaterThan $deploymentTemplate.IndexOf('git config user.name')
        $deploymentTemplate.IndexOf('git config user.email') |
            Should -BeLessThan $deploymentTemplate.IndexOf('git tag -f -a "$environmentTag"')
    }

    It 'runs the Azure DevOps apply-config setup from the shared checkout path' {
        $applyConfigTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/apply-config.yml') -Raw
        # checkout with path: alm places the repository under Agent.BuildDirectory,
        # not under the source repository's Build.SourcesDirectory.
        $applyConfigTemplate | Should -Match '\$\(Agent\.BuildDirectory\)/alm/setup-azdo\.ps1'
        $applyConfigTemplate | Should -Not -Match 'Build\.SourcesDirectory\)/alm'
    }

    It 'checks out the manual Playwright test template under fixed paths' {
        $testTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/test.yml') -Raw
        $testTemplate | Should -Match '(?ms)- checkout: self\s+persistCredentials: false\s+fetchDepth: 1\s+displayName: ''Checkout application''\s+path: self'
        $testTemplate | Should -Match '(?ms)- checkout: ALM4Dataverse\s+fetchDepth: 1\s+displayName: ''Checkout ALM4Dataverse''\s+path: alm'
        $testTemplate | Should -Not -Match 'Build\.SourcesDirectory'
    }

    It 'publishes Playwright reports from every GitHub pipeline action' {
        foreach ($actionName in @('build', 'deploy', 'export', 'import')) {
            $action = Get-Content -LiteralPath (Join-Path $repoRoot ".github/actions/$actionName/action.yml") -Raw
            $action | Should -Match 'name: playwright-report'
            $action | Should -Match 'name: playwright-results'
            $action | Should -Match 'write-playwright-summary\.ps1'
        }
    }

    It 'handles legacy Azure DevOps collection URIs and scopes GitHub action credentials' {
        $applyConfigTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/apply-config.yml') -Raw
        $legacyHostCheck = $applyConfigTemplate.IndexOf("if (`$organizationUri.Host -match '^([^.]+)\.visualstudio\.com$')")
        $pathFallback = $applyConfigTemplate.IndexOf('$organizationName = @($organizationUri.AbsolutePath')
        $legacyHostCheck | Should -BeGreaterThan -1
        $legacyHostCheck | Should -BeLessThan $pathFallback

        $applyConfigAction = Get-Content -LiteralPath (Join-Path $repoRoot '.github/actions/apply-config/action.yml') -Raw
        $applyConfigAction | Should -Match 'token: \$\{\{ inputs\.github-token \|\| github\.token \}\}'
        ([regex]::Matches($applyConfigAction, 'persist-credentials: false')).Count | Should -Be 2
        $applyConfigAction | Should -Match "\`$env:GIT_CONFIG_COUNT = '3'"
        $applyConfigAction | Should -Match "\`$env:GIT_CONFIG_KEY_1 = 'user.name'"
        $applyConfigAction | Should -Match "\`$env:GIT_CONFIG_KEY_2 = 'user.email'"
        $applyConfigAction | Should -Match ([regex]::Escape('$env:GIT_CONFIG_GLOBAL = $isolatedGlobalConfig.FullName'))
        $applyConfigAction | Should -Not -Match 'git config --global'
    }

    It 'keeps the branch validation map authoritative over the fallback variable group' {
        $buildTemplate = $script:buildTemplate
        $jobTemplate = $script:buildJobTemplate

        # The template must never hand an object map to the length() expression
        # function; the documented contract accepts strings and arrays only.
        $buildTemplate | Should -Not -Match 'length\(parameters\.buildValidationEnvironments\)'

        # The empty-map branch calls the shared job template with the fallback
        # environment. The non-empty branch generates a selector job and one job
        # template call per map entry; the fallback environment is not referenced
        # by the mapped jobs.
        $emptyMapMarker = "- `${{ if eq(convertToJson(parameters.buildValidationEnvironments), '{}') }}:"
        $nonEmptyMapMarker = "- `${{ if ne(convertToJson(parameters.buildValidationEnvironments), '{}') }}:"
        $emptyMapIndex = $buildTemplate.IndexOf($emptyMapMarker)
        $nonEmptyMapIndex = $buildTemplate.IndexOf($nonEmptyMapMarker)
        $emptyMapIndex | Should -BeGreaterThan -1
        $nonEmptyMapIndex | Should -BeGreaterThan $emptyMapIndex
        $emptyMapScript = $buildTemplate.Substring($emptyMapIndex, $nonEmptyMapIndex - $emptyMapIndex)
        $nonEmptyMapScript = $buildTemplate.Substring($nonEmptyMapIndex)
        $emptyMapScript | Should -Match 'name: BuildJob'
        $emptyMapScript | Should -Match 'buildEnvironmentName: \$\{\{ parameters\.buildEnvironmentName \}\}'
        $emptyMapScript | Should -Not -Match 'each branch in parameters\.buildValidationEnvironments'
        $emptyMapScript | Should -Not -Match 'BuildValidationSelector'
        $nonEmptyMapScript | Should -Match 'job: BuildValidationSelector'
        $nonEmptyMapScript | Should -Match 'each branch in parameters\.buildValidationEnvironments'
        $nonEmptyMapScript | Should -Not -Match 'parameters\.buildEnvironmentName'
        $branchCall = [regex]::Match($nonEmptyMapScript, '(?ms)- template: jobs/build\.yml\s+parameters:\s+(?<parameters>.*?)\n        - template: jobs/build\.yml').Groups['parameters'].Value
        $branchCall | Should -Match 'buildEnvironmentName: \$\{\{ branch\.value \}\}'
        $branchCall | Should -Match 'branchName: \$\{\{ branch\.key \}\}'
        $branchCall | Should -Match 'name: BuildJob_Branch_\$\{\{ replace\('
        $nonEmptyMapScript | Should -Match "(?ms)name: BuildJob_PackOnly\s+buildEnvironmentName: ''\s+selector: BuildValidationSelector"

        # Template expressions inject typed strings directly; convertToJson on a
        # string parameter would include JSON quotes in the value. Only the map
        # object passed to the selector is JSON-serialized.
        $combinedTemplates = $buildTemplate + [Environment]::NewLine + $jobTemplate
        $combinedTemplates | Should -Not -Match 'convertToJson\(parameters\.buildEnvironmentName\)'
        $combinedTemplates | Should -Not -Match 'convertToJson\(branch\.(?:key|value)\)'

        # The selected environment is the only source for the variable group and
        # both service-connection task variants, and its literal inputs are passed
        # without runtime variable indirection.
        ([regex]::Matches($jobTemplate, "group: 'Environment-\$\{\{ parameters\.buildEnvironmentName \}\}'")).Count |
            Should -Be 1
        $jobTemplate | Should -Match 'value: \$\{\{ parameters\.buildEnvironmentName \}\}'
        $jobTemplate | Should -Not -Match 'PowerPlatformSPN:\s*\$\(BuildValidationEnvironmentName\)'
        ([regex]::Matches($jobTemplate, 'PowerPlatformSPN: \$\{\{ parameters\.buildEnvironmentName \}\}')).Count |
            Should -Be 2
        ([regex]::Matches($jobTemplate, 'alm4dataverse-set-connection-variables\.ALM4DataverseSetConnectionVariables@1')).Count |
            Should -Be 1
        ([regex]::Matches($jobTemplate, 'PowerPlatform-BuildTools\.set-connection-variables\.PowerPlatformSetConnectionVariables@2')).Count |
            Should -Be 1
        [regex]::IsMatch(
            $jobTemplate,
            "(?ms)^      - pwsh: \|(?:(?!^      - ).)*?^        displayName: 'Install Dependencies, Connect and Build artifacts'"
        ) | Should -BeTrue
    }

    It 'selects mapped branch validation jobs at runtime without compile-time Build.SourceBranch selectors' {
        $buildTemplate = $script:buildTemplate
        $jobTemplate = $script:buildJobTemplate
        $combined = $buildTemplate + [Environment]::NewLine + $jobTemplate

        # Compile-time template expressions cannot see runtime Build.SourceBranch.
        $combined | Should -Not -Match '\$\{\{[^}]*Build\.SourceBranch'
        $combined | Should -Not -Match "\$\{\{\s*if\s+(?:eq|ne)\(variables\['Build\.SourceBranch'\]"

        # Each mapped job has a runtime branch condition comparing the full ref.
        $jobTemplate | Should -Match "(?m)^    \$\{\{ if ne\(parameters\.branchName, ''\) \}\}:\r?$"
        $quote = "'"
        $branchExpression = "`${{ replace(parameters.branchName, $($quote * 4), $($quote * 6)) }}"
        $expectedConditionValue = "and(succeeded(), or(eq(variables['Build.SourceBranch'], 'refs/heads/$branchExpression'), and(eq(variables['Build.Reason'], 'PullRequest'), or(eq(variables['System.PullRequest.TargetBranch'], 'refs/heads/$branchExpression'), eq(variables['System.PullRequest.TargetBranch'], '$branchExpression')))))"
        $jobTemplate | Should -Match ([regex]::Escape("condition: $expectedConditionValue"))
        $parsedJobTemplate = $jobTemplate | ConvertFrom-Yaml
        $job = @($parsedJobTemplate.jobs)[0]
        $job["`${{ if ne(parameters.branchName, '') }}"]['condition'] | Should -Be $expectedConditionValue

        # Branch names containing a single quote stay valid YAML and double the
        # quote in the Azure Pipelines runtime expression literal.
        $specialBranch = "release/it's#1"
        $escapedBranch = $specialBranch.Replace("'", "''")
        $conditionLine = "condition: and(succeeded(), eq(variables['Build.SourceBranch'], 'refs/heads/$escapedBranch'))"
        $parsedCondition = $conditionLine | ConvertFrom-Yaml
        $parsedCondition.condition | Should -Be "and(succeeded(), eq(variables['Build.SourceBranch'], 'refs/heads/release/it''s#1'))"

        # The selector parses the map object as JSON; service connection and
        # branch names with quotes, hashes, colons and backslashes stay intact.
        $specialEnvironment = 'Build "it''s" #1: main\release'
        $specialBranch = "release/it's#1"
        $specialMapJson = ConvertTo-Json -InputObject ([ordered]@{ $specialBranch = $specialEnvironment }) -Compress
        $parsedSpecial = ConvertFrom-Json -InputObject $specialMapJson -AsHashtable
        $parsedSpecial[$specialBranch] | Should -Be $specialEnvironment
        $buildTemplate | Should -Match 'branchName: \$\{\{ branch\.key \}\}'
        $buildTemplate | Should -Not -Match 'convertToJson\(branch\.key\)'

        # The selector job checks the runtime source branch against the map and
        # gates the pack-only job, so branches without an entry only pack.
        $parsedBuild = $buildTemplate | ConvertFrom-Yaml
        $jobs = @($parsedBuild.stages[0].jobs)
        $nonEmptyMapKey = '${{ if ne(convertToJson(parameters.buildValidationEnvironments), ''{}'') }}'
        $selectorList = @($jobs | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.Contains($nonEmptyMapKey) } | ForEach-Object { $_[$nonEmptyMapKey] })
        $selectorJob = @($selectorList | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.Contains('job') -and $_['job'] -eq 'BuildValidationSelector' })[0]
        $selectorJob | Should -Not -BeNullOrEmpty
        $selectorStep = @($selectorJob.steps | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['name'] -eq 'select' })[0]
        $selectorStep | Should -Not -BeNullOrEmpty
        $selectorStep.env['ALM_BUILD_VALIDATION_ENVIRONMENTS'] | Should -Be '${{ convertToJson(parameters.buildValidationEnvironments) }}'
        $selectorStep.env['ALM_BUILD_SOURCE_BRANCH'] | Should -Be '$(Build.SourceBranch)'
        $selectorStep.env['ALM_BUILD_TARGET_BRANCH'] | Should -Be '$(System.PullRequest.TargetBranch)'

        $savedMap = $env:ALM_BUILD_VALIDATION_ENVIRONMENTS
        $savedBranch = $env:ALM_BUILD_SOURCE_BRANCH
        $savedTarget = $env:ALM_BUILD_TARGET_BRANCH
        try {
            $env:ALM_BUILD_VALIDATION_ENVIRONMENTS = '{"main":"Build-main","release/1.0":"Build-release","feature/it''s":"Build-feature"}'
            foreach ($case in @(
                    @{ Branch = 'refs/heads/main'; Target = ''; PackOnly = 'false' }
                    @{ Branch = 'refs/heads/release/1.0'; Target = ''; PackOnly = 'false' }
                    @{ Branch = "refs/heads/feature/it's"; Target = ''; PackOnly = 'false' }
                    @{ Branch = 'refs/heads/feature/other'; Target = ''; PackOnly = 'true' }
                    @{ Branch = 'refs/tags/v1.0.0'; Target = ''; PackOnly = 'true' }
                    # Pull-request merge refs match the mapped target branch,
                    # which Azure Repos reports as a ref and GitHub as a bare name.
                    @{ Branch = 'refs/pull/42/merge'; Target = 'refs/heads/main'; PackOnly = 'false' }
                    @{ Branch = 'refs/pull/43/merge'; Target = 'main'; PackOnly = 'false' }
                    @{ Branch = "refs/pull/44/merge"; Target = "refs/heads/feature/it's"; PackOnly = 'false' }
                    @{ Branch = 'refs/pull/45/merge'; Target = 'refs/heads/feature/other'; PackOnly = 'true' }
                    # An unresolved macro is not a target branch for the run.
                    @{ Branch = 'refs/pull/46/merge'; Target = '$(System.PullRequest.TargetBranch)'; PackOnly = 'true' }
                )) {
                $env:ALM_BUILD_SOURCE_BRANCH = $case.Branch
                $env:ALM_BUILD_TARGET_BRANCH = $case.Target
                $selectorOutput = & ([scriptblock]::Create($selectorStep.pwsh)) 6>&1 | Out-String
                $selectorOutput | Should -Match "task\.setvariable variable=packOnly;isOutput=true\]$($case.PackOnly)"
            }
        }
        finally {
            $env:ALM_BUILD_VALIDATION_ENVIRONMENTS = $savedMap
            $env:ALM_BUILD_SOURCE_BRANCH = $savedBranch
            $env:ALM_BUILD_TARGET_BRANCH = $savedTarget
        }

        # The pack-only job waits for the selector's packOnly output, and the
        # branch job waits for no other job so only one BUILD job executes.
        $jobTemplate | Should -Match "dependsOn: \$\{\{ parameters\.selector \}\}"
        $jobTemplate | Should -Match "condition: and\(succeeded\(\), eq\(dependencies\.\$\{\{ parameters\.selector \}\}\.outputs\['select\.packOnly'\], 'true'\)\)"

        # Both mapped and pack-only jobs include the shared template version
        # guard as their first step and the job template call passes the version.
        $jobTemplate | Should -Match '(?m)^    steps:\r?\n    # Reject stale caller files[^\r\n]*\r?\n    - template: \.\./steps/validate-shared-template-version\.yml\s+parameters:\s+sharedTemplateVersion: \$\{\{ parameters\.sharedTemplateVersion \}\}'
        $selectorJob.steps[0] | Should -BeOfType [System.Collections.IDictionary]
        $selectorJob.steps[0].template | Should -Be 'steps/validate-shared-template-version.yml'
        $selectorJob.steps[0].parameters.sharedTemplateVersion | Should -Be '${{ parameters.sharedTemplateVersion }}'
        ([regex]::Matches($buildTemplate, 'sharedTemplateVersion: \$\{\{ parameters\.sharedTemplateVersion \}\}')).Count | Should -Be 4

        # The generated job identifiers are valid, unique Azure Pipelines identifiers
        # even for branch names with YAML or Azure expression punctuation. Mapped jobs
        # use a Branch prefix so they cannot collide with the fixed pack-only job.
        # Keep the replace chain shallow enough for Azure Pipelines' expression-depth limit.
        $nameExpression = [regex]::Match($buildTemplate, 'name: BuildJob_(?:Branch_)?\$\{\{ (?<expression>replace\(.+?\)) \}\}').Groups['expression'].Value
        $nameExpression | Should -Not -BeNullOrEmpty
        $nameExpression | Should -Not -Match 'branch\.key(?!\)|,)'
        $nameExpression | Should -Match "replace\(branch\.key, '_', '__'\)"
        ([regex]::Matches($nameExpression, 'replace\(')).Count | Should -BeLessThan 40
        $sampleJobNames = @('BuildJob', 'BuildJob_PackOnly', 'BuildJob_Branch_main', 'BuildJob_Branch_PackOnly', 'BuildJob_Branch_release_1_0', 'BuildJob_Branch_feature__it_s_1')
        foreach ($jobName in $sampleJobNames) {
            $jobName | Should -Match '^[A-Za-z_][A-Za-z0-9_]*$'
        }
        $sampleJobNames | Select-Object -Unique | Should -HaveCount $sampleJobNames.Count
        $sampleJobNames | Should -Not -Contain 'BuildJob_PackOnly_branch'
        $buildTemplate | Should -Not -Match 'name: BuildJob_PackOnly_\$'
    }

    It 'runs a mapped branch job for a pull-request target branch' {
        $parsedJobTemplate = $script:buildJobTemplate | ConvertFrom-Yaml
        $job = @($parsedJobTemplate.jobs)[0]
        $conditionText = [string]$job["`${{ if ne(parameters.branchName, '') }}"]['condition']
        $branchExpression = "`${{ replace(parameters.branchName, '''', '''''') }}"

        $mainCondition = $conditionText.Replace($branchExpression, 'main')

        # Azure Repos reports the target as a full ref; GitHub reports a bare name.
        Test-AzureCondition -Condition $mainCondition -Variables @{
            'Build.SourceBranch'             = 'refs/pull/42/merge'
            'Build.Reason'                   = 'PullRequest'
            'System.PullRequest.TargetBranch' = 'refs/heads/main'
        } | Should -BeTrue
        Test-AzureCondition -Condition $mainCondition -Variables @{
            'Build.SourceBranch'             = 'refs/pull/42/merge'
            'Build.Reason'                   = 'PullRequest'
            'System.PullRequest.TargetBranch' = 'main'
        } | Should -BeTrue

        # A pull request into another branch still runs only that branch's job.
        Test-AzureCondition -Condition $mainCondition -Variables @{
            'Build.SourceBranch'             = 'refs/pull/42/merge'
            'Build.Reason'                   = 'PullRequest'
            'System.PullRequest.TargetBranch' = 'refs/heads/develop'
        } | Should -BeFalse

        # Regular branch pushes keep selecting their own branch.
        Test-AzureCondition -Condition $mainCondition -Variables @{
            'Build.SourceBranch'             = 'refs/heads/main'
            'Build.Reason'                   = 'IndividualCI'
            'System.PullRequest.TargetBranch' = '$(System.PullRequest.TargetBranch)'
        } | Should -BeTrue
        Test-AzureCondition -Condition $mainCondition -Variables @{
            'Build.SourceBranch'             = 'refs/heads/develop'
            'Build.Reason'                   = 'IndividualCI'
            'System.PullRequest.TargetBranch' = '$(System.PullRequest.TargetBranch)'
        } | Should -BeFalse

        # A quote in a branch name is doubled by the template expression, and the
        # runtime expression still compares it as one string literal.
        $specialCondition = $conditionText.Replace($branchExpression, "release/it''s")
        Test-AzureCondition -Condition $specialCondition -Variables @{
            'Build.SourceBranch'             = 'refs/pull/42/merge'
            'Build.Reason'                   = 'PullRequest'
            'System.PullRequest.TargetBranch' = "refs/heads/release/it's"
        } | Should -BeTrue
    }

    It 'signs in to Az PowerShell from the selected Azure DevOps service connection before DEPLOY' {
        $deploymentTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/stages/deploy-environment.yml') -Raw

        $deploymentTemplate | Should -Match 'connect-az\.ps1'
        $deploymentTemplate | Should -Match 'AZURE_CLIENT_ID: \$\(AZURE_CLIENT_ID\)'
        $deploymentTemplate | Should -Match 'AZURE_TENANT_ID: \$\(AZURE_TENANT_ID\)'
        $deploymentTemplate | Should -Match 'AZURE_FEDERATED_TOKEN_FILE: \$\(AZURE_FEDERATED_TOKEN_FILE\)'
        $artifactCheck = $deploymentTemplate.IndexOf('Test-Path -LiteralPath $connectAzScript -PathType Leaf')
        $artifactCall = $deploymentTemplate.IndexOf('& $connectAzScript')
        $artifactCheck | Should -BeGreaterThan -1
        $deploymentTemplate | Should -Match 'Rebuild the artifact using the updated shared ALM4Dataverse version'
        $artifactCheck |
            Should -BeLessThan $artifactCall
        $artifactCall |
            Should -BeLessThan $deploymentTemplate.IndexOf('deploy.ps1')
    }

    It 'validates authentication and deployment inputs before login, staging or mutation on both providers' {
        foreach ($actionName in @('build', 'deploy', 'import')) {
            $action = Get-Content -LiteralPath (Join-Path $repoRoot ".github/actions/$actionName/action.yml") -Raw
            $validateIndex = $action.IndexOf('validate-auth.ps1" -RequireServiceAccount')
            $validateIndex | Should -BeGreaterThan -1
            $validateIndex | Should -BeLessThan $action.IndexOf('Log in to Azure')
            $mutationMarker = switch ($actionName) {
                'build' { 'Build artifacts and validate deployment' }
                'deploy' { 'Install dependencies, connect, and deploy' }
                'import' { 'Install dependencies, connect, and import' }
            }
            $validateIndex | Should -BeLessThan $action.IndexOf($mutationMarker)
        }
        foreach ($actionName in @('export', 'analyze-environment')) {
            $action = Get-Content -LiteralPath (Join-Path $repoRoot ".github/actions/$actionName/action.yml") -Raw
            $validateIndex = $action.IndexOf('validate-auth.ps1"')
            $validateIndex | Should -BeGreaterThan -1
            $validateIndex | Should -BeLessThan $action.IndexOf('Log in to Azure')
        }

        $deploymentTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/stages/deploy-environment.yml') -Raw
        $deployValidate = $deploymentTemplate.IndexOf('& $validateDeploymentScript')
        $deployValidate | Should -BeGreaterThan -1
        $deployValidate | Should -BeLessThan $deploymentTemplate.IndexOf('& $connectAzScript')
        $deployValidate | Should -BeLessThan $deploymentTemplate.IndexOf('deploy.ps1')
        $deploymentTemplate | Should -Match 'validate-deployment-inputs\.ps1'
        $deploymentTemplate | Should -Match '\$requiresAzureSession = \$requiresDataverse'
        $deploymentTemplate | Should -Match 'if \(-not \$requiresAzureSession\)'
        $deploymentTemplate | Should -Match 'if \(\$requiresAzureSession\)'

        $analyzeTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/stages/analyze-environment.yml') -Raw
        $analyzeValidate = $analyzeTemplate.IndexOf('& $validateDeploymentScript')
        $analyzeValidate | Should -BeGreaterThan -1
        $analyzeValidate | Should -BeLessThan $analyzeTemplate.IndexOf('& $connectAzScript')
        $analyzeValidate | Should -BeLessThan $analyzeTemplate.IndexOf('& $analyzerScript')
        $analyzeTemplate | Should -Match 'validate-deployment-inputs\.ps1'
        $analyzeTemplate | Should -Match '\$requiresAzureSession = \$requiresDataverse'
        $analyzeTemplate | Should -Match 'if \(-not \$requiresAzureSession\)'
        $analyzeTemplate | Should -Match 'if \(\$requiresAzureSession\)'

        $buildTemplate = $script:buildJobTemplate
        ([regex]::Matches($buildTemplate, '& \$validateDeploymentScript')).Count | Should -Be 2
        $buildTemplate.IndexOf('& $validateDeploymentScript') |
            Should -BeLessThan $buildTemplate.IndexOf('& "$(Pipeline.Workspace)/alm/pipelines/scripts/connect.ps1"')
        $buildTemplate.LastIndexOf('& $validateDeploymentScript') |
            Should -BeLessThan $buildTemplate.LastIndexOf('connect-az.ps1')
        $buildTemplate.LastIndexOf('& $validateDeploymentScript') |
            Should -BeLessThan $buildTemplate.IndexOf('-Operation BUILD_VALIDATION')

        $importTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/import.yml') -Raw
        $importTemplate.IndexOf('& $validateDeploymentScript') |
            Should -BeLessThan $importTemplate.IndexOf('connect-az.ps1')
        $importTemplate.IndexOf('& $validateDeploymentScript') |
            Should -BeLessThan $importTemplate.IndexOf('import.ps1')

        $exportTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/export.yml') -Raw
        $exportTemplate.IndexOf('& $validateDeploymentScript') |
            Should -BeLessThan $exportTemplate.IndexOf('connect.ps1')
        $exportTemplate.IndexOf('& $validateDeploymentScript') |
            Should -BeLessThan $exportTemplate.IndexOf('export.ps1')
    }

    It 'passes the export default branch through the environment and ignores unresolved macros' {
        $exportTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/export.yml') -Raw

        $exportTemplate | Should -Match ([regex]::Escape('DEFAULT_BRANCH_NAME: $(Build.Repository.DefaultBranch)'))
        $exportTemplate | Should -Match ([regex]::Escape('$defaultBranchName = $env:DEFAULT_BRANCH_NAME'))
        $exportTemplate | Should -Match ([regex]::Escape('$defaultBranchName -match ''^\$\(.+\)$'''))
        $exportTemplate | Should -Match ([regex]::Escape('-DefaultBranchName $defaultBranchName'))
        $exportTemplate | Should -Not -Match ([regex]::Escape('-DefaultBranchName "$(Build.Repository.DefaultBranch)"'))
    }

    It 'maps caller-listed secret variables into every connected <Template> script step' -ForEach @(
        @{ Template = 'build.yml'; StepTemplate = 'jobs/build.yml'; ConnectedSteps = 2 }
        @{ Template = 'export.yml'; StepTemplate = 'export.yml'; ConnectedSteps = 1 }
        @{ Template = 'import.yml'; StepTemplate = 'import.yml'; ConnectedSteps = 1 }
        @{ Template = 'stages/deploy-environment.yml'; StepTemplate = 'stages/deploy-environment.yml'; ConnectedSteps = 1 }
        @{ Template = 'stages/analyze-environment.yml'; StepTemplate = 'stages/analyze-environment.yml'; ConnectedSteps = 1 }
    ) {
        $path = Join-Path $repoRoot "pipelines/templates/$Template"
        $pipeline = Get-Content -LiteralPath $path -Raw | ConvertFrom-Yaml
        $parameter = @($pipeline.parameters | Where-Object { $_.name -eq 'secretVariables' })
        $parameter.Count | Should -Be 1
        $parameter[0].type | Should -Be 'object'
        @($parameter[0].default).Count | Should -Be 0

        $text = Get-Content -LiteralPath (Join-Path $repoRoot "pipelines/templates/$StepTemplate") -Raw
        $mappings = [regex]::Matches($text, '\$\{\{ each secretVariable in parameters\.secretVariables \}\}:\s+\$\{\{ if or\(ne\(parameters\.requiresDataverse, true\), ne\(secretVariable, ''AZURE_CLIENT_SECRET''\)\) \}\}:\s+\$\{\{ secretVariable \}\}: \$\(\$\{\{ secretVariable \}\}\)')
        $mappings.Count | Should -Be $ConnectedSteps
        [regex]::Matches($text, 'connect\.ps1').Count | Should -Be $ConnectedSteps
    }
    It 'keeps the setup, Azure DevOps and GitHub shared template version literals in sync' {
        $versionSourcePath = Join-Path $repoRoot 'setup/common/shared-template-version.ps1'
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($versionSourcePath, [ref]$tokens, [ref]$parseErrors)
        @($parseErrors).Count | Should -Be 0
        $definition = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-AlmSharedTemplateVersion' }, $true)
        $null -ne $definition | Should -BeTrue
        Set-Item -Path 'Function:Get-AlmSharedTemplateVersion' -Value $definition.Body.GetScriptBlock()
        $setupVersion = Get-AlmSharedTemplateVersion

        $azdoGuard = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/steps/validate-shared-template-version.yml') -Raw
        $azdoVersion = [regex]::Match($azdoGuard, '-ne ''(?<version>[^'']+)''').Groups['version'].Value
        $githubGuard = Get-Content -LiteralPath (Join-Path $repoRoot '.github/actions/common/validate-caller-version.ps1') -Raw
        $githubVersion = [regex]::Match($githubGuard, '-ne ''(?<version>[^'']+)''').Groups['version'].Value

        $azdoVersion | Should -Be $setupVersion
        $githubVersion | Should -Be $setupVersion
        . (Join-Path $repoRoot 'setup/common/version-profiles.ps1')
        (Get-AlmVersionProfileCatalog)['current'].TemplateVersion | Should -Be $setupVersion
    }

    It 'guards every shared template and action entry point against stale caller versions' {
        foreach ($templateName in @('build.yml', 'export.yml', 'import.yml', 'stages/deploy-environment.yml', 'stages/analyze-environment.yml')) {
            $templatePath = Join-Path $repoRoot "pipelines/templates/$templateName"
            $template = Get-Content -LiteralPath $templatePath -Raw
            $template | Should -Match ([regex]::Escape('validate-shared-template-version.yml'))
            $template | Should -Match 'sharedTemplateVersion'
        }
        foreach ($actionName in @('build', 'export', 'import', 'deploy', 'analyze-environment')) {
            $actionPath = Join-Path $repoRoot ".github/actions/$actionName/action.yml"
            $action = Get-Content -LiteralPath $actionPath -Raw
            $action | Should -Match 'shared-template-version'
            $action | Should -Match ([regex]::Escape('validate-caller-version.ps1'))
        }
    }

    It 'stops the GitHub build action while generated workflows await replacement' {
        $action = Get-Content -LiteralPath (Join-Path $repoRoot '.github/actions/build/action.yml') -Raw
        $action | Should -Match ([regex]::Escape('validate-replacement-workflows.ps1'))
    }

    It 'pins every maintainer workflow and composite action reference to a full release commit' {
        $failures = [System.Collections.Generic.List[string]]::new()
        foreach ($root in @('.github/workflows', '.github/actions')) {
            $files = Get-ChildItem -LiteralPath (Join-Path $repoRoot $root) -Recurse -File |
                Where-Object { $_.Extension -in '.yml', '.yaml' }
            foreach ($file in $files) {
                $relativePath = [System.IO.Path]::GetRelativePath($repoRoot, $file.FullName)
                $lineNumber = 0
                foreach ($line in Get-Content -LiteralPath $file.FullName) {
                    $lineNumber++
                    $match = [regex]::Match($line, '^\s*(?:-\s+)?uses:\s*(?<target>[^\s#]+)(?:\s+#\s*(?<comment>.+?))?\s*$')
                    if (-not $match.Success) {
                        continue
                    }
                    $target = $match.Groups['target'].Value
                    if ($target.StartsWith('./') -or $target.StartsWith('docker://')) {
                        continue
                    }
                    $at = $target.LastIndexOf('@')
                    $ref = if ($at -ge 0) { $target.Substring($at + 1) } else { '' }
                    $comment = $match.Groups['comment'].Value
                    if ($at -lt 0 -or $ref -notmatch '^[0-9a-f]{40}$' -or $comment -notmatch '^v\d+\.\d+\.\d+$') {
                        $failures.Add(('{0}:{1}: {2}' -f $relativePath, $lineNumber, $line.Trim()))
                    }
                }
            }
        }

        $failures | Should -BeNullOrEmpty
    }
}
