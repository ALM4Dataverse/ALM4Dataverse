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
}

Describe 'Workflow and pipeline YAML validation' {
    It 'publishes only a completed pre-validation BUILD snapshot on both providers' {
        $azdo = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/build.yml') -Raw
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
        foreach ($templateName in @('build.yml', 'export.yml', 'import.yml', 'stages/deploy-environment.yml')) {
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
        foreach ($templateName in @('build.yml', 'export.yml', 'import.yml', 'stages/deploy-environment.yml', 'test.yml')) {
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
        $buildTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/build.yml') -Raw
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
        $buildTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/build.yml') -Raw

        # The template must never hand an object map to the length() expression
        # function; the documented contract accepts strings and arrays only.
        $buildTemplate | Should -Not -Match 'length\(parameters\.buildValidationEnvironments\)'

        # The fallback variable and group exist only under the empty-map guard, so a
        # matching branch entry cannot duplicate them; the branch group comes later
        # and is the only group an entry can emit.
        $emptyMapGuard = $buildTemplate.IndexOf("eq(convertToJson(parameters.buildValidationEnvironments), '{}')")
        $emptyMapGuard | Should -BeGreaterThan -1
        $fallbackVariable = $buildTemplate.IndexOf('value: ${{ parameters.buildEnvironmentName }}')
        $fallbackGroup = $buildTemplate.IndexOf("group: 'Environment-`${{ parameters.buildEnvironmentName }}'")
        $branchGroup = $buildTemplate.IndexOf("group: 'Environment-`${{ branch.value }}'")
        $emptyMapGuard | Should -BeLessThan $fallbackVariable
        $fallbackVariable | Should -BeLessThan $fallbackGroup
        $fallbackGroup | Should -BeLessThan $branchGroup
        ([regex]::Matches($buildTemplate, 'group: ''Environment-\$\{\{ parameters\.buildEnvironmentName \}\}''')).Count |
            Should -Be 1
        $buildTemplate | Should -Not -Match 'PowerPlatformSPN:\s*\$\(BuildValidationEnvironmentName\)'
        ([regex]::Matches($buildTemplate, 'PowerPlatformSPN:\s*\$\{\{ parameters\.buildEnvironmentName \}\}')).Count |
            Should -Be 2
        ([regex]::Matches($buildTemplate, 'PowerPlatformSPN:\s*\$\{\{ branch\.value \}\}')).Count |
            Should -Be 2
        [regex]::IsMatch(
            $buildTemplate,
            "(?ms)^        - pwsh: \|(?:(?!^        - ).)*?^          displayName: 'Install Dependencies, Connect and Build artifacts'"
        ) | Should -BeTrue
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

        $buildTemplate = Get-Content -LiteralPath (Join-Path $repoRoot 'pipelines/templates/build.yml') -Raw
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
        @{ Template = 'build.yml'; ConnectedSteps = 2 }
        @{ Template = 'export.yml'; ConnectedSteps = 1 }
        @{ Template = 'import.yml'; ConnectedSteps = 1 }
        @{ Template = 'stages/deploy-environment.yml'; ConnectedSteps = 1 }
        @{ Template = 'stages/analyze-environment.yml'; ConnectedSteps = 1 }
    ) {
        $path = Join-Path $repoRoot "pipelines/templates/$Template"
        $pipeline = Get-Content -LiteralPath $path -Raw | ConvertFrom-Yaml
        $parameter = @($pipeline.parameters | Where-Object { $_.name -eq 'secretVariables' })
        $parameter.Count | Should -Be 1
        $parameter[0].type | Should -Be 'object'
        @($parameter[0].default).Count | Should -Be 0

        $text = Get-Content -LiteralPath $path -Raw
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
