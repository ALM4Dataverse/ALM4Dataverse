function Copy-GitLabTemplatesToRepo {
    <#
    .SYNOPSIS
        Copies shared application template files into a GitLab repository clone.
    .DESCRIPTION
        Copies the application scaffold from copy-to-your-repo while preserving an
        existing alm-config.psd1, AGENTS.md and application-owned data files. GitHub
        workflow files and the Azure DevOps APPLY-CONFIG pipeline are not copied because
        GitLab uses the generated .gitlab-ci.yml.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SourceRoot,
        [Parameter(Mandatory)][string]$TargetRoot
    )

    if (-not (Test-Path -LiteralPath $SourceRoot -PathType Container)) {
        throw "Source folder not found: $SourceRoot"
    }
    foreach ($file in @(Get-ChildItem -LiteralPath $SourceRoot -Recurse -File -Force)) {
        $relativePath = [System.IO.Path]::GetRelativePath($SourceRoot, $file.FullName).Replace('\', '/')
        if ($relativePath -like '.github/workflows/*' -or $relativePath -eq 'pipelines/APPLY-CONFIG.yml') { continue }
        $destination = Join-Path $TargetRoot ($relativePath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        if ($relativePath -eq 'alm-config.psd1' -and (Test-Path -LiteralPath $destination)) { continue }
        if ($relativePath -in @('AGENTS.md', 'alm4d.ps1') -and (Test-Path -LiteralPath $destination)) { continue }
        if ($relativePath -like 'data/*' -and (Test-Path -LiteralPath $destination)) { continue }
        $parent = Split-Path -Parent $destination
        if ($parent -and -not (Test-Path -LiteralPath $parent)) { $null = New-Item -ItemType Directory -Path $parent -Force }
        Copy-Item -LiteralPath $file.FullName -Destination $destination -Force
    }
}

function Update-GitLabAlmConfigInRepoClone {
    <#
    .SYNOPSIS
        Writes selected setup settings into alm-config.psd1 in a GitLab clone.
    .DESCRIPTION
        Uses the shared configuration writers so comments, unrelated keys and
        formatting are preserved. Null optional values leave the corresponding
        configuration section unchanged.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$SharedRepository,
        [Parameter(Mandatory)][string]$SharedRef,
        [Parameter(Mandatory)][array]$BranchStates,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter()][AllowNull()][System.Collections.IDictionary]$RunnerConfiguration,
        [Parameter()][System.Collections.IDictionary]$ConfigurationSettings = @{},
        [Parameter()][AllowNull()][array]$Solutions,
        [Parameter()][AllowNull()][array]$Data,
        [Parameter()][AllowNull()]$DataJobSettings,
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter()][AllowNull()][AllowEmptyCollection()][array]$ClassicPowerPagesSites,
        [Parameter()][bool]$BuildValidationEnabled = $false,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$SolutionCheckerSettings,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencies,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencyDefaults,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BuildExportTuning,
        [Parameter()][AllowNull()][pscustomobject]$Modules,
        [Parameter()][switch]$PreserveSolutionCheck
    )

    if (-not $PSCmdlet.ShouldProcess($RepoRoot, 'Update GitLab ALM configuration')) { return $false }
    $configPath = Join-Path $RepoRoot 'alm-config.psd1'
    $templatePath = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot 'copy-to-your-repo/alm-config.psd1' } else { $null }
    $existingConfiguration = if (Test-Path -LiteralPath $configPath -PathType Leaf) { Get-AlmConfigForSetup -ConfigPath $configPath } else { @{} }
    $settings = Get-AlmSetupConfiguration -Provider GitLab -Repository $SharedRepository -Ref $SharedRef -BranchStates $BranchStates -ProviderOptions $ProviderOptions -RunnerConfiguration $RunnerConfiguration -ConfigurationSettings $ConfigurationSettings -ExistingConfiguration $existingConfiguration
    [void](Set-AlmConfigSetupSettingsInFile -ConfigPath $configPath -Settings $settings -CreateIfMissing -TemplatePath $templatePath)
    if ($null -ne $Solutions) {
        [void](Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @($Solutions) -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($null -ne $Data) {
        [void](Set-AlmConfigDataInFile -ConfigPath $configPath -Data @($Data) -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($null -ne $DataJobSettings) {
        [void](Set-AlmConfigDataJobSettingsInFile -ConfigPath $configPath -Settings $DataJobSettings -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($null -ne $AssetsAndHooks) {
        [void](Set-AlmDeploymentAssetsAndHooksInFile -ConfigPath $configPath -Configuration $AssetsAndHooks -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($null -ne $ClassicPowerPagesSites) {
        [void](Set-AlmClassicPowerPagesSitesInFile -ConfigPath $configPath -Site @($ClassicPowerPagesSites) -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($null -ne $RuntimeDependencies) {
        [void](Set-AlmConfigRuntimeDependenciesInFile -ConfigPath $configPath -Configuration $RuntimeDependencies -Defaults $RuntimeDependencyDefaults -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($null -ne $BuildExportTuning) {
        [void](Set-AlmConfigBuildExportTuningInFile -ConfigPath $configPath -Settings $BuildExportTuning -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($null -ne $Modules) {
        [void](Set-AlmConfigModulesInFile -ConfigPath $configPath -Configuration $Modules -CreateIfMissing -TemplatePath $templatePath)
    }
    if (-not $PreserveSolutionCheck) {
        [void](Set-AlmConfigSolutionCheckEnabledInFile -ConfigPath $configPath -Enabled $BuildValidationEnabled -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($null -ne $SolutionCheckerSettings) {
        [void](Set-AlmConfigSolutionCheckerInFile -ConfigPath $configPath -Settings $SolutionCheckerSettings -CreateIfMissing -TemplatePath $templatePath)
    }
    return $true
}

function Get-GitLabBranchMatchExpression {
    <#
    .SYNOPSIS
        Builds a GitLab CI rules expression that matches the configured branches.
    .DESCRIPTION
        The generated pipeline uses one job per operation instead of duplicate jobs
        per branch, so rules compare CI_COMMIT_REF_NAME against the configured branch
        list. Deployment and comparison rules also match an explicit ALM_BRANCH source
        branch override. Names are escaped for a single-quoted YAML scalar.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyCollection()][string[]]$BranchNames = @(),
        [switch]$IncludeAlmBranch
    )

    $clauses = [System.Collections.Generic.List[string]]::new()
    foreach ($branchName in @($BranchNames)) {
        if ([string]::IsNullOrWhiteSpace($branchName)) { continue }
        $escaped = ([string]$branchName).Replace("'", "''").Replace('"', '\"')
        if ($IncludeAlmBranch) {
            $clauses.Add('($CI_COMMIT_REF_NAME == "' + $escaped + '" || $ALM_BRANCH == "' + $escaped + '")')
        }
        else {
            $clauses.Add('$CI_COMMIT_REF_NAME == "' + $escaped + '"')
        }
    }
    if ($clauses.Count -eq 0) { return 'false' }
    if ($clauses.Count -eq 1) { return $clauses[0] }
    return '(' + ($clauses -join ' || ') + ')'
}

function Get-GitLabPipelineYaml {
    <#
    .SYNOPSIS
        Builds the generated .gitlab-ci.yml content for one application repository.
    .DESCRIPTION
        Generates shared jobs that clone the shared ALM4Dataverse project and invoke
        pipelines/scripts/gitlab-run-job.ps1. Development jobs use the convention
        environments Dev-<branch>, BUILD validation jobs use Build-<branch>, and
        deployment and comparison jobs are shared by environment across configured
        branches. Manual promotion is the default; environment-approval relies on
        protected environment approval rules.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$SharedRepository,
        [Parameter(Mandatory)][string]$SharedRef,
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$BranchDefinitions,
        [Parameter()][ValidateSet('manual', 'environment-approval')][string]$PromotionMode = 'manual',
        [Parameter()][bool]$UseProtectedEnvironments = $true,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Playwright = $null,
        [Parameter()][AllowEmptyString()][string]$DefaultBranch = 'main',
        [Parameter()][AllowNull()][System.Collections.IDictionary]$RunnerConfiguration = @{},
        [Parameter()][string]$SharedTemplateVersion = ''
    )

    $escapedSharedRepository = $SharedRepository.Replace("'", "''")
    $escapedSharedRef = $SharedRef.Replace("'", "''")
    $escapedDefaultBranch = $DefaultBranch.Replace("'", "''")
    $requiresDataverseLiteral = if ($RequiresDataverse) { 'true' } else { 'false' }
    $useProtectedEnvironmentsLiteral = if ($UseProtectedEnvironments) { 'true' } else { 'false' }
    $templateVersion = if ([string]::IsNullOrWhiteSpace($SharedTemplateVersion)) { Get-AlmSharedTemplateVersion } else { $SharedTemplateVersion }
    $applyConfigTags = Get-SetupGitLabTagsYaml -Scope export -Configuration $RunnerConfiguration
    $applyConfigImage = Get-SetupGitLabImageYaml -Scope export -Configuration $RunnerConfiguration
    $exportTags = Get-SetupGitLabTagsYaml -Scope export -Configuration $RunnerConfiguration
    $exportImage = Get-SetupGitLabImageYaml -Scope export -Configuration $RunnerConfiguration
    $buildTags = Get-SetupGitLabTagsYaml -Scope build -Configuration $RunnerConfiguration
    $buildImage = Get-SetupGitLabImageYaml -Scope build -Configuration $RunnerConfiguration
    $importTags = Get-SetupGitLabTagsYaml -Scope import -Configuration $RunnerConfiguration
    $importImage = Get-SetupGitLabImageYaml -Scope import -Configuration $RunnerConfiguration
    $deployTags = Get-SetupGitLabTagsYaml -Scope deployment -Configuration $RunnerConfiguration
    $deployImage = Get-SetupGitLabImageYaml -Scope deployment -Configuration $RunnerConfiguration
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('# Setup generates this file from alm-config.psd1: direct edits are not supported.')
    $lines.Add('# Change alm-config.psd1, commit it, and run the APPLY-CONFIG job or setup-gitlab.ps1 -ApplyConfig to regenerate.')
    $lines.Add('')
    $lines.Add('stages:')
    foreach ($stage in @('validate', 'export', 'build', 'deploy', 'import', 'compare', 'test', 'apply-config')) {
        $lines.Add("  - $stage")
    }
    $lines.Add('')
    $lines.Add('variables:')
    $lines.Add("  ALM_SHARED_REPOSITORY: '$escapedSharedRepository'")
    $lines.Add("  ALM_SHARED_REF: '$escapedSharedRef'")
    $lines.Add("  ALM_SHARED_TEMPLATE_VERSION: '$templateVersion'")
    $lines.Add('  ALM_OPERATION: ""')
    $lines.Add('  ALM_ENVIRONMENT: ""')
    $lines.Add('  ALM_BRANCH: ""')
    $lines.Add('  ALM_BUILD_ID: ""')
    $lines.Add('  ALM_COMMIT_MESSAGE: ""')
    $lines.Add("  ALM_DEFAULT_BRANCH: '$escapedDefaultBranch'")
    $lines.Add("  ALM_REQUIRES_DATAVERSE: '$requiresDataverseLiteral'")
    $lines.Add("  ALM_DEPLOYMENT_PROMOTION_MODE: '$PromotionMode'")
    $lines.Add("  ALM_PROTECTED_ENVIRONMENTS: '$useProtectedEnvironmentsLiteral'")
    $lines.Add('')
    $lines.Add('.alm-base:')
    $lines.Add('  before_script:')
    $lines.Add('    - |')
    $lines.Add("        `$ErrorActionPreference = 'Stop'")
    $lines.Add("        `$base = if (`$env:ALM_GITLAB_URL) { `$env:ALM_GITLAB_URL.TrimEnd('/') } elseif (`$env:CI_SERVER_URL) { `$env:CI_SERVER_URL.TrimEnd('/') } else { 'https://gitlab.com' }")
    $lines.Add('        $url = "$base/$($env:ALM_SHARED_REPOSITORY).git"')
    $lines.Add('        $ref = if ($env:ALM_SHARED_REF) { $env:ALM_SHARED_REF } else { ''HEAD'' }')
    $lines.Add('        $token = if ($env:GITLAB_SHARED_TOKEN) { $env:GITLAB_SHARED_TOKEN } elseif ($env:GITLAB_TOKEN) { $env:GITLAB_TOKEN } elseif ($env:GL_TOKEN) { $env:GL_TOKEN } elseif ($env:GITLAB_PAT) { $env:GITLAB_PAT } else { $env:CI_JOB_TOKEN }')
    $lines.Add('        $user = if ($env:GITLAB_SHARED_TOKEN -or $env:GITLAB_TOKEN -or $env:GL_TOKEN -or $env:GITLAB_PAT) { ''oauth2'' } else { ''gitlab-ci-token'' }')
    $lines.Add('        $basic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("$($user):$token"))')
    $lines.Add('        $header = "http.extraheader=AUTHORIZATION: basic $basic"')
    $lines.Add('        if (Test-Path alm) { Remove-Item -Recurse -Force alm }')
    $lines.Add('        git init --quiet alm')
    $lines.Add('        git -C alm remote add origin $url')
    $lines.Add('        git -C alm -c $header fetch --quiet --depth 1 origin $ref')
    $lines.Add('        if ($LASTEXITCODE -ne 0) { git -C alm -c $header fetch --quiet origin $ref }')
    $lines.Add('        if ($LASTEXITCODE -ne 0) { throw "Could not fetch shared ALM4Dataverse project ''$($env:ALM_SHARED_REPOSITORY)'' at ''$ref''." }')
    $lines.Add('        git -C alm checkout --quiet --detach FETCH_HEAD')
    $lines.Add('  id_tokens:')
    $lines.Add('    ALM_OIDC_TOKEN:')
    $lines.Add('      aud: api://AzureADTokenExchange')
    $lines.Add('  timeout: 6h')
    $lines.Add('  interruptible: false')
    $lines.Add('')
    $lines.Add('apply-config:')
    $lines.Add('  extends: .alm-base')
    $lines.Add('  stage: apply-config')
    $lines.Add("  $applyConfigTags")
    if (-not [string]::IsNullOrWhiteSpace($applyConfigImage)) { $lines.Add("  $applyConfigImage") }
    $lines.Add('  rules:')
    $lines.Add('    - if: ''$ALM_OPERATION == "apply-config"''')
    $lines.Add('      when: on_success')
    $lines.Add('    - if: ''$CI_PIPELINE_SOURCE == "web"''')
    $lines.Add('      when: manual')
    $lines.Add('      allow_failure: true')
    $lines.Add('  script:')
    $lines.Add('    - pwsh -NoLogo -NoProfile -File ./alm/pipelines/scripts/gitlab-run-job.ps1 -Operation ApplyConfig -SharedTemplateVersion "$ALM_SHARED_TEMPLATE_VERSION"')
    $lines.Add('  artifacts:')
    $lines.Add('    when: always')
    $lines.Add('    expire_in: 30 days')
    $lines.Add('    paths:')
    $lines.Add('      - alm4dataverse-summary.md')
    $lines.Add('')

    $configuredBranches = [System.Collections.Generic.List[string]]::new()
    $validationBranches = [System.Collections.Generic.List[string]]::new()
    $nonValidationBranches = [System.Collections.Generic.List[string]]::new()
    $deploymentEnvironments = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase)
    $branchSeen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($definition in @($BranchDefinitions)) {
        $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'BranchName')
        if ([string]::IsNullOrWhiteSpace($branchName) -or -not $branchSeen.Add($branchName)) { continue }
        $expectedDevEnvironment = "Dev-$branchName"
        $devEnvironmentName = [string](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'DevEnvironmentName')
        if ([string]::IsNullOrWhiteSpace($devEnvironmentName)) {
            $devEnvironmentName = $expectedDevEnvironment
        }
        elseif ($devEnvironmentName -ine $expectedDevEnvironment) {
            throw "GitLab development environment for branch '$branchName' must be '$expectedDevEnvironment'. The generated pipeline attaches Dev-<branch> to the current branch."
        }
        $buildValidationEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'BuildValidationEnabled')
        $buildValidationEnvironmentName = [string](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'BuildValidationEnvironmentName')
        if ($buildValidationEnabled) {
            $expectedBuildEnvironment = "Build-$branchName"
            if (-not [string]::IsNullOrWhiteSpace($buildValidationEnvironmentName) -and $buildValidationEnvironmentName -ine $expectedBuildEnvironment) {
                throw "GitLab BUILD validation environment for branch '$branchName' must be '$expectedBuildEnvironment'. The generated pipeline attaches Build-<branch> to the current branch."
            }
            $validationBranches.Add($branchName)
        }
        else { $nonValidationBranches.Add($branchName) }
        $configuredBranches.Add($branchName)

        foreach ($environment in @(Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'DeploymentEnvironments')) {
            $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
            if ([string]::IsNullOrWhiteSpace($environmentName)) { continue }
            if (-not $deploymentEnvironments.Contains($environmentName)) {
                $deploymentEnvironments[$environmentName] = [pscustomobject]@{
                    Name              = $environmentName
                    Branches          = [System.Collections.Generic.List[string]]::new()
                    ScheduledBranches = [System.Collections.Generic.List[string]]::new()
                }
            }
            $entry = $deploymentEnvironments[$environmentName]
            if (@($entry.Branches) -notcontains $branchName) { $entry.Branches.Add($branchName) }
            if ([bool](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ScheduledAnalysisEnabled') -and @($entry.ScheduledBranches) -notcontains $branchName) {
                $entry.ScheduledBranches.Add($branchName)
            }
        }
    }

    $jobIdSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($configuredBranches.Count -gt 0) {
        $branchExpression = Get-GitLabBranchMatchExpression -BranchNames @($configuredBranches)

        $lines.Add('export:')
        $lines.Add('  extends: .alm-base')
        $lines.Add('  stage: export')
        $lines.Add('  environment:')
        $lines.Add('    name: Dev-$CI_COMMIT_REF_NAME')
        $lines.Add("  $exportTags")
        if (-not [string]::IsNullOrWhiteSpace($exportImage)) { $lines.Add("  $exportImage") }
        $lines.Add('  rules:')
        $lines.Add("    - if: '$branchExpression && `$ALM_OPERATION == `"export`"'")
        $lines.Add('      when: on_success')
        $lines.Add("    - if: '$branchExpression && `$CI_PIPELINE_SOURCE == `"web`"'")
        $lines.Add('      when: manual')
        $lines.Add('      allow_failure: true')
        $lines.Add('  script:')
        $lines.Add('    - pwsh -NoLogo -NoProfile -File ./alm/pipelines/scripts/gitlab-run-job.ps1 -Operation Export -SharedTemplateVersion "$ALM_SHARED_TEMPLATE_VERSION"')
        $lines.Add('  artifacts:')
        $lines.Add('    when: always')
        $lines.Add('    expire_in: 30 days')
        $lines.Add('    paths:')
        $lines.Add('      - export-logs/')
        $lines.Add('      - playwright-report/')
        $lines.Add('      - playwright-results/')
        $lines.Add('      - alm4dataverse-summary.md')
        $lines.Add('')

        if ($validationBranches.Count -gt 0) {
            $validationBranchExpression = Get-GitLabBranchMatchExpression -BranchNames @($validationBranches)
            $lines.Add('build-validation:')
            $lines.Add('  extends: .alm-base')
            $lines.Add('  stage: build')
            $lines.Add('  environment:')
            $lines.Add('    name: Build-$CI_COMMIT_REF_NAME')
            $lines.Add("  $buildTags")
            if (-not [string]::IsNullOrWhiteSpace($buildImage)) { $lines.Add("  $buildImage") }
            $lines.Add('  rules:')
            $lines.Add("    - if: '$validationBranchExpression && `$CI_PIPELINE_SOURCE == `"push`" && `$ALM_OPERATION == `"`"'")
            $lines.Add('      when: on_success')
            $lines.Add("    - if: '$validationBranchExpression && `$ALM_OPERATION == `"build`"'")
            $lines.Add('      when: on_success')
            $lines.Add("    - if: '$validationBranchExpression && `$CI_PIPELINE_SOURCE == `"web`"'")
            $lines.Add('      when: manual')
            $lines.Add('      allow_failure: true')
            $lines.Add('  script:')
            $lines.Add('    - pwsh -NoLogo -NoProfile -File ./alm/pipelines/scripts/gitlab-run-job.ps1 -Operation Build -EnvironmentName "Build-$($env:CI_COMMIT_REF_NAME)" -SharedTemplateVersion "$ALM_SHARED_TEMPLATE_VERSION"')
            $lines.Add('  artifacts:')
            $lines.Add('    when: always')
            $lines.Add('    expire_in: 90 days')
            $lines.Add('    paths:')
            $lines.Add('      - artifacts/')
            $lines.Add('      - alm4dataverse-summary.md')
            $lines.Add('')
        }

        if ($nonValidationBranches.Count -gt 0) {
            $buildBranchExpression = Get-GitLabBranchMatchExpression -BranchNames @($nonValidationBranches)
            $lines.Add('build:')
            $lines.Add('  extends: .alm-base')
            $lines.Add('  stage: build')
            $lines.Add('  environment:')
            $lines.Add('    name: Dev-$CI_COMMIT_REF_NAME')
            $lines.Add("  $buildTags")
            if (-not [string]::IsNullOrWhiteSpace($buildImage)) { $lines.Add("  $buildImage") }
            $lines.Add('  rules:')
            $lines.Add("    - if: '$buildBranchExpression && `$CI_PIPELINE_SOURCE == `"push`" && `$ALM_OPERATION == `"`"'")
            $lines.Add('      when: on_success')
            $lines.Add("    - if: '$buildBranchExpression && `$ALM_OPERATION == `"build`"'")
            $lines.Add('      when: on_success')
            $lines.Add("    - if: '$buildBranchExpression && `$CI_PIPELINE_SOURCE == `"web`"'")
            $lines.Add('      when: manual')
            $lines.Add('      allow_failure: true')
            $lines.Add('  script:')
            $lines.Add('    - pwsh -NoLogo -NoProfile -File ./alm/pipelines/scripts/gitlab-run-job.ps1 -Operation Build -SharedTemplateVersion "$ALM_SHARED_TEMPLATE_VERSION"')
            $lines.Add('  artifacts:')
            $lines.Add('    when: always')
            $lines.Add('    expire_in: 90 days')
            $lines.Add('    paths:')
            $lines.Add('      - artifacts/')
            $lines.Add('      - alm4dataverse-summary.md')
            $lines.Add('')
        }

        $lines.Add('import:')
        $lines.Add('  extends: .alm-base')
        $lines.Add('  stage: import')
        $lines.Add('  environment:')
        $lines.Add('    name: Dev-$CI_COMMIT_REF_NAME')
        $lines.Add("  $importTags")
        if (-not [string]::IsNullOrWhiteSpace($importImage)) { $lines.Add("  $importImage") }
        $lines.Add('  rules:')
        $lines.Add("    - if: '$branchExpression && `$ALM_OPERATION == `"import`"'")
        $lines.Add('      when: on_success')
        $lines.Add("    - if: '$branchExpression && `$CI_PIPELINE_SOURCE == `"web`"'")
        $lines.Add('      when: manual')
        $lines.Add('      allow_failure: true')
        $lines.Add('  script:')
        $lines.Add('    - pwsh -NoLogo -NoProfile -File ./alm/pipelines/scripts/gitlab-run-job.ps1 -Operation Import -SharedTemplateVersion "$ALM_SHARED_TEMPLATE_VERSION"')
        $lines.Add('  artifacts:')
        $lines.Add('    when: always')
        $lines.Add('    expire_in: 30 days')
        $lines.Add('    paths:')
        $lines.Add('      - playwright-report/')
        $lines.Add('      - playwright-results/')
        $lines.Add('      - alm4dataverse-summary.md')
        $lines.Add('')

        $playwrightEnabled = $null -ne $Playwright -and [bool](Get-OptionalObjectPropertyValue -InputObject $Playwright -PropertyName 'enabled') -and [bool](Get-OptionalObjectPropertyValue -InputObject $Playwright -PropertyName 'devWorkflow')
        if ($playwrightEnabled) {
            $lines.Add('test:')
            $lines.Add('  extends: .alm-base')
            $lines.Add('  stage: test')
            $lines.Add('  environment:')
            $lines.Add('    name: Dev-$CI_COMMIT_REF_NAME')
            $lines.Add("  $exportTags")
            if (-not [string]::IsNullOrWhiteSpace($exportImage)) { $lines.Add("  $exportImage") }
            $lines.Add('  rules:')
            $lines.Add("    - if: '$branchExpression && `$ALM_OPERATION == `"test`"'")
            $lines.Add('      when: on_success')
            $lines.Add("    - if: '$branchExpression && `$CI_PIPELINE_SOURCE == `"web`"'")
            $lines.Add('      when: manual')
            $lines.Add('      allow_failure: true')
            $lines.Add('  script:')
            $lines.Add('    - pwsh -NoLogo -NoProfile -File ./alm/pipelines/scripts/gitlab-run-job.ps1 -Operation Test -SharedTemplateVersion "$ALM_SHARED_TEMPLATE_VERSION"')
            $lines.Add('  artifacts:')
            $lines.Add('    when: always')
            $lines.Add('    expire_in: 30 days')
            $lines.Add('    paths:')
            $lines.Add('      - playwright-report/')
            $lines.Add('      - playwright-results/')
            $lines.Add('      - alm4dataverse-summary.md')
            $lines.Add('')
        }
    }

    foreach ($environmentName in @($deploymentEnvironments.Keys)) {
        $entry = $deploymentEnvironments[$environmentName]
        $escapedEnvironment = ([string]$entry.Name).Replace("'", "''")
        $environmentBranches = @($entry.Branches)
        $environmentBranchExpression = Get-GitLabBranchMatchExpression -BranchNames $environmentBranches -IncludeAlmBranch
        $baseId = ('deploy-' + (($entry.Name.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')))
        if ([string]::IsNullOrWhiteSpace($baseId) -or $baseId -eq 'deploy-') { $baseId = 'deploy-stage' }
        $jobId = $baseId
        $suffix = 2
        while (-not $jobIdSet.Add($jobId)) { $jobId = "$baseId-$suffix"; $suffix++ }
        $lines.Add("${jobId}:")
        $lines.Add('  extends: .alm-base')
        $lines.Add('  stage: deploy')
        $lines.Add('  environment:')
        $lines.Add("    name: '$escapedEnvironment'")
        $lines.Add('  rules:')
        $lines.Add("    - if: '$environmentBranchExpression && `$ALM_OPERATION == `"deploy`" && `$ALM_ENVIRONMENT == `"$escapedEnvironment`"'")
        $lines.Add('      when: on_success')
        $lines.Add("    - if: '$environmentBranchExpression && `$CI_PIPELINE_SOURCE == `"web`" && `$ALM_ENVIRONMENT == `"$escapedEnvironment`"'")
        if ($PromotionMode -eq 'environment-approval') {
            $lines.Add('      when: on_success')
        }
        else {
            $lines.Add('      when: manual')
            $lines.Add('      allow_failure: true')
        }
        $lines.Add("  $deployTags")
        if (-not [string]::IsNullOrWhiteSpace($deployImage)) { $lines.Add("  $deployImage") }
        $lines.Add('  script:')
        $lines.Add("    - pwsh -NoLogo -NoProfile -File ./alm/pipelines/scripts/gitlab-run-job.ps1 -Operation Deploy -EnvironmentName '$escapedEnvironment' -SharedTemplateVersion `"`$ALM_SHARED_TEMPLATE_VERSION`"")
        $lines.Add('  artifacts:')
        $lines.Add('    when: always')
        $lines.Add('    expire_in: 30 days')
        $lines.Add('    paths:')
        $lines.Add('      - playwright-report/')
        $lines.Add('      - playwright-results/')
        $lines.Add('      - alm4dataverse-summary.md')
        $lines.Add('')

        $compareId = ('compare-' + (($entry.Name.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')))
        if ([string]::IsNullOrWhiteSpace($compareId) -or $compareId -eq 'compare-') { $compareId = 'compare-stage' }
        $compareJobId = $compareId
        $suffix = 2
        while (-not $jobIdSet.Add($compareJobId)) { $compareJobId = "$compareId-$suffix"; $suffix++ }
        $scheduledBranches = @($entry.ScheduledBranches)
        $lines.Add("${compareJobId}:")
        $lines.Add('  extends: .alm-base')
        $lines.Add('  stage: compare')
        $lines.Add('  environment:')
        $lines.Add("    name: '$escapedEnvironment'")
        $lines.Add('  rules:')
        $lines.Add("    - if: '$environmentBranchExpression && `$ALM_OPERATION == `"compare`" && `$ALM_ENVIRONMENT == `"$escapedEnvironment`"'")
        $lines.Add('      when: on_success')
        if ($scheduledBranches.Count -gt 0) {
            $scheduledBranchExpression = Get-GitLabBranchMatchExpression -BranchNames $scheduledBranches
            $lines.Add("    - if: '$scheduledBranchExpression && `$CI_PIPELINE_SOURCE == `"schedule`" && `$ALM_ENVIRONMENT == `"$escapedEnvironment`"'")
            $lines.Add('      when: on_success')
        }
        $lines.Add("    - if: '$environmentBranchExpression && `$CI_PIPELINE_SOURCE == `"web`" && `$ALM_ENVIRONMENT == `"$escapedEnvironment`"'")
        $lines.Add('      when: manual')
        $lines.Add('      allow_failure: true')
        $lines.Add("  $deployTags")
        if (-not [string]::IsNullOrWhiteSpace($deployImage)) { $lines.Add("  $deployImage") }
        $lines.Add('  script:')
        $lines.Add("    - pwsh -NoLogo -NoProfile -File ./alm/pipelines/scripts/gitlab-run-job.ps1 -Operation Compare -EnvironmentName '$escapedEnvironment' -SharedTemplateVersion `"`$ALM_SHARED_TEMPLATE_VERSION`"")
        $lines.Add('  artifacts:')
        $lines.Add('    when: always')
        $lines.Add('    expire_in: 30 days')
        $lines.Add('    paths:')
        $lines.Add('      - environment-analysis-report.json')
        $lines.Add('      - environment-analysis-report.md')
        $lines.Add('      - alm4dataverse-summary.md')
        $lines.Add('')
    }

    return (($lines -join "`n").TrimEnd() + "`n")
}

function Update-GitLabPipelineInRepoClone {
    <#
    .SYNOPSIS
        Writes or updates .gitlab-ci.yml in a GitLab repository clone.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$SharedRepository,
        [Parameter(Mandatory)][string]$SharedRef,
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$BranchDefinitions,
        [Parameter()][ValidateSet('manual', 'environment-approval')][string]$PromotionMode = 'manual',
        [Parameter()][bool]$UseProtectedEnvironments = $true,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Playwright = $null,
        [Parameter()][AllowEmptyString()][string]$DefaultBranch = 'main',
        [Parameter()][AllowNull()][System.Collections.IDictionary]$RunnerConfiguration = @{},
        [Parameter()][string]$SharedTemplateVersion = ''
    )

    if (-not $PSCmdlet.ShouldProcess($RepoRoot, 'Update GitLab CI pipeline')) { return $false }
    $path = Join-Path $RepoRoot '.gitlab-ci.yml'
    $content = Get-GitLabPipelineYaml -SharedRepository $SharedRepository -SharedRef $SharedRef -BranchDefinitions $BranchDefinitions -PromotionMode $PromotionMode -UseProtectedEnvironments $UseProtectedEnvironments -RequiresDataverse $RequiresDataverse -Playwright $Playwright -DefaultBranch $DefaultBranch -RunnerConfiguration $RunnerConfiguration -SharedTemplateVersion $SharedTemplateVersion
    $old = if (Test-Path -LiteralPath $path -PathType Leaf) { [System.IO.File]::ReadAllText($path) } else { '' }
    if ($old -ceq $content) { return $false }
    [System.IO.File]::WriteAllText($path, $content, [System.Text.UTF8Encoding]::new($false))
    return $true
}

function Invoke-GitLabSetupArtifactGeneration {
    <#
    .SYNOPSIS
        Generates configuration and .gitlab-ci.yml for one GitLab setup publication.
    .DESCRIPTION
        Shared by preview and apply so both paths use the same generators. This
        function only writes files below RepoRoot and does not contact GitLab.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$SharedRepository,
        [Parameter(Mandatory)][string]$SharedRef,
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$BranchDefinitions,
        [Parameter()][ValidateSet('manual', 'environment-approval')][string]$PromotionMode = 'manual',
        [Parameter()][bool]$UseProtectedEnvironments = $true,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Playwright = $null,
        [Parameter()][AllowEmptyString()][string]$DefaultBranch = 'main',
        [Parameter()][AllowNull()][System.Collections.IDictionary]$RunnerConfiguration = @{},
        [Parameter()][AllowNull()][array]$Solutions,
        [Parameter()][AllowNull()][array]$Data,
        [Parameter()][AllowNull()]$DataJobSettings,
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter()][AllowNull()][AllowEmptyCollection()][array]$ClassicPowerPagesSites,
        [Parameter()][bool]$BuildValidationEnabled = $false,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$SolutionCheckerSettings,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencies,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencyDefaults,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BuildExportTuning,
        [Parameter()][AllowNull()][pscustomobject]$Modules,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter()][System.Collections.IDictionary]$ConfigurationSettings = @{},
        [Parameter()][switch]$PreserveSolutionCheck
    )

    $script:SetupRunnerConfiguration = if ($RunnerConfiguration) { Get-SetupRunnerConfiguration -Configuration @{ runner = $RunnerConfiguration } } else { @{} }
    Copy-GitLabTemplatesToRepo -SourceRoot $CopyRoot -TargetRoot $RepoRoot
    $branchStates = @(foreach ($definition in @($BranchDefinitions)) {
            $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'BranchName')
            $devEnvironmentName = [string](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'DevEnvironmentName')
            $deploymentEnvironments = @(Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'DeploymentEnvironments')
            $buildValidationEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'BuildValidationEnabled')
            $buildValidationEnvironmentName = [string](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'BuildValidationEnvironmentName')
            [pscustomobject]@{
                BranchName = $branchName
                DevEnvironmentConfiguration = if ($devEnvironmentName) { [pscustomobject]@{ ShortName = $devEnvironmentName; Url = ''; Credentials = $null; ServiceAccountUPN = '' } } else { $null }
                DeploymentEnvironments = @($deploymentEnvironments | ForEach-Object { [pscustomobject]@{ ShortName = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ShortName'); ScheduledAnalysisEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ScheduledAnalysisEnabled') } })
                BuildValidationEnabled = $buildValidationEnabled
                BuildValidationEnvironmentName = $buildValidationEnvironmentName
                BuildValidationEnvironmentConfiguration = if ($buildValidationEnabled -and $buildValidationEnvironmentName) { [pscustomobject]@{ ShortName = $buildValidationEnvironmentName; Url = ''; Credentials = $null; ServiceAccountUPN = '' } } else { $null }
                BuildValidationBaselineRelease = if ($buildValidationEnabled) { [string](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'BuildValidationBaselineRelease') } else { '' }
            }
        })
    Update-GitLabAlmConfigInRepoClone -RepoRoot $RepoRoot -SharedRepository $SharedRepository -SharedRef $SharedRef -BranchStates $branchStates -ProviderOptions $ProviderOptions -RunnerConfiguration $RunnerConfiguration -ConfigurationSettings $ConfigurationSettings -Solutions $Solutions -Data $Data -DataJobSettings $DataJobSettings -AssetsAndHooks $AssetsAndHooks -ClassicPowerPagesSites $ClassicPowerPagesSites -BuildValidationEnabled $BuildValidationEnabled -SolutionCheckerSettings $SolutionCheckerSettings -RuntimeDependencies $RuntimeDependencies -RuntimeDependencyDefaults $RuntimeDependencyDefaults -BuildExportTuning $BuildExportTuning -Modules $Modules -PreserveSolutionCheck:$PreserveSolutionCheck | Out-Null
    Update-GitLabPipelineInRepoClone -RepoRoot $RepoRoot -SharedRepository $SharedRepository -SharedRef $SharedRef -BranchDefinitions $BranchDefinitions -PromotionMode $PromotionMode -UseProtectedEnvironments $UseProtectedEnvironments -RequiresDataverse $RequiresDataverse -Playwright $Playwright -DefaultBranch $DefaultBranch -RunnerConfiguration $RunnerConfiguration | Out-Null
}
