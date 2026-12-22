function Test-GitHubWorkflowPermissionRejection {
    <#
    .SYNOPSIS
        Reports whether git push output shows GitHub refusing workflow-file changes.
    .DESCRIPTION
        Matches both the GitHub App wording (Actions token, "workflows permission") and
        the OAuth wording (gh sign-in, "workflow scope").
    .PARAMETER Output
        Merged stdout/stderr lines captured from the git push call.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][object[]]$Output
    )

    $details = @($Output | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    return (($details -join [Environment]::NewLine) -match 'without .?workflows?.? (permission|scope)')
}

function Get-GitHubWorkflowChangeSet {
    <#
    .SYNOPSIS
        Lists workflow paths changed by commits after BaseSha, including deletions.
    .DESCRIPTION
        Call from inside the clone. Throws when git cannot compare the commits.
    .PARAMETER BaseSha
        Commit the publication branch was created from. Empty when the branch had no commits,
        so every workflow file in HEAD counts as changed.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowEmptyString()][string]$BaseSha
    )

    $diffBase = $BaseSha
    if ([string]::IsNullOrWhiteSpace($diffBase)) {
        $diffBase = (& git hash-object -t tree /dev/null 2>&1 | Out-String).Trim()
    }

    $workflowPaths = @(& git diff --name-only $diffBase HEAD -- .github/workflows 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw 'Failed to list the generated workflow files.'
    }

    return [string[]]$workflowPaths
}

function Move-GitHubWorkflowChangeToReplacementFolder {
    <#
    .SYNOPSIS
        Moves the generated workflow folder out of the publication commit into replace-github-workflows/.
    .DESCRIPTION
        GITHUB_TOKEN cannot push .github/workflows changes. This copies the complete current
        .github/workflows folder to replace-github-workflows/, so applying the change is a
        single folder swap, then recommits the publication without touching .github/workflows.
        Returns the repository-relative paths of the copied files. Call from inside the clone.
    .PARAMETER RepoRoot
        Repository root containing the generated .github/workflows folder.
    .PARAMETER BaseSha
        Commit the publication branch was created from. Empty when the branch had no commits;
        the commit is then removed by deleting the branch ref.
    .PARAMETER CommitMessage
        Message for the replacement commit.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter()][AllowEmptyString()][string]$BaseSha,
        [Parameter(Mandatory)][string]$CommitMessage
    )

    $replacementFolder = 'replace-github-workflows'
    $replacementPath = Join-Path $RepoRoot $replacementFolder
    if (Test-Path -LiteralPath $replacementPath) {
        Remove-Item -LiteralPath $replacementPath -Recurse -Force
    }
    New-Item -ItemType Directory -Path $replacementPath | Out-Null

    $workflowFiles = @(Get-ChildItem -LiteralPath (Join-Path $RepoRoot '.github/workflows') -File -ErrorAction SilentlyContinue)
    foreach ($workflowFile in $workflowFiles) {
        Copy-Item -LiteralPath $workflowFile.FullName -Destination $replacementPath
    }
    $relativePaths = @($workflowFiles | ForEach-Object { "$replacementFolder/$($_.Name)" })

    if ([string]::IsNullOrWhiteSpace($BaseSha)) {
        & git update-ref -d HEAD
    }
    else {
        & git reset --soft $BaseSha
    }
    if ($LASTEXITCODE -ne 0) { throw 'Failed to reset the publication commit.' }

    & git reset --quiet -- .github/workflows
    if ($LASTEXITCODE -ne 0) { throw 'Failed to unstage the workflow files.' }

    & git add -A -- $replacementFolder
    if ($LASTEXITCODE -ne 0) { throw 'Failed to stage the replacement workflow folder.' }

    & git commit -m $CommitMessage | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Git commit failed.' }

    return [string[]]$relativePaths
}

function Assert-GitHubPushSucceeded {
    <#
    .SYNOPSIS
        Throws a diagnosable error for a failed git push.
    .DESCRIPTION
        Call this only when git push reported a nonzero exit code: it always throws.
        The message includes the captured CLI output. Workflow-file rejections name the
        credential permission that is missing.
    .PARAMETER Output
        Merged stdout/stderr lines captured from the git push call.
    .PARAMETER Target
        Branch or ref that was pushed, used in the error message.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][object[]]$Output,
        [Parameter(Mandatory)][string]$Target
    )

    if (Test-GitHubWorkflowPermissionRejection -Output $Output) {
        throw "Git push of '$Target' was rejected because GitHub does not allow these credentials to create or update workflow files. Make sure the push credentials have the workflow permission. For GitHub CLI sign-in, run 'gh auth refresh -s workflow'."
    }

    $details = @($Output | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $detailText = if ($details.Count -gt 0) { " $($details -join ' ')" } else { '' }
    throw "Git push of '$Target' failed.$detailText"
}

function Publish-GitHubRepoChange {
    <#
    .SYNOPSIS
        Commits and pushes prepared worktree changes, optionally creating/updating a PR.
    .DESCRIPTION
        PublishPlan supplies Mode, BranchName, TargetBranch and commit/PR text.
        Stages all files and sets clone-local author identity. Even without a diff,
        pushes the branch but does not create a PR. Returns HasChanges, branch names,
        PullRequestUrl and Mode alongside native command output; callers capture that
        output through the setup operation wrapper. Restores location/error preference
        on failure, but does not roll back remote writes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][object]$PublishPlan
    )

    Push-Location $RepoRoot
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        Assert-SetupUploadedRepositoryFilesPublishable -RepositoryRoot $RepoRoot
        & git add -A
        if ($LASTEXITCODE -ne 0) { throw 'Git add failed.' }

        & git diff --cached --quiet
        $hasChanges = ($LASTEXITCODE -ne 0)

        if (-not $hasChanges) {
            Write-Host "No content changes detected, but ensuring branch '$($PublishPlan.BranchName)' exists on origin..." -ForegroundColor Yellow
            $pushOutput = @(& git push -u origin $PublishPlan.BranchName 2>&1)
            $pushExitCode = $LASTEXITCODE
            $pushOutput | Out-Host
            if ($pushExitCode -ne 0) {
                Assert-GitHubPushSucceeded -Output $pushOutput -Target $PublishPlan.BranchName
            }

            Write-Host 'No changes to commit; repository already contains the required files.' -ForegroundColor Green
            return [pscustomobject]@{
                HasChanges     = $false
                BranchName     = $PublishPlan.BranchName
                TargetBranch   = $PublishPlan.TargetBranch
                PullRequestUrl = $null
                Mode           = $PublishPlan.Mode
            }
        }

        # An unborn branch has no HEAD yet; an empty base tells the workflow helpers to treat HEAD as the first commit.
        $baseSha = (& git rev-parse --verify --quiet HEAD 2>&1 | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) { $baseSha = '' }

        & git config user.name 'ALM4Dataverse Setup'
        & git config user.email 'setup@alm4dataverse.local'
        & git commit -m $PublishPlan.CommitMessage 2>&1
        if ($LASTEXITCODE -ne 0) { throw 'Git commit failed.' }

        # Workflow files cannot be pushed with the default token, so a pull request carries them in replace-github-workflows/.
        $movedWorkflowFiles = @()
        if ($PublishPlan.Mode -eq 'PullRequest') {
            $workflowChanges = @(Get-GitHubWorkflowChangeSet -BaseSha $baseSha)
            if ($workflowChanges.Count -gt 0) {
                $movedWorkflowFiles = @(Move-GitHubWorkflowChangeToReplacementFolder -RepoRoot $RepoRoot -BaseSha $baseSha -CommitMessage $PublishPlan.CommitMessage)
            }
        }

        Write-Host "Pushing to origin/$($PublishPlan.BranchName)..." -ForegroundColor Yellow
        $pushOutput = @(& git push -u origin $PublishPlan.BranchName 2>&1)
        $pushExitCode = $LASTEXITCODE
        $pushOutput | Out-Host
        if ($pushExitCode -ne 0) {
            Assert-GitHubPushSucceeded -Output $pushOutput -Target $PublishPlan.BranchName
        }

        $pullRequestDescription = $PublishPlan.PullRequestDescription
        if ($movedWorkflowFiles.Count -gt 0) {
            $replacementSection = (@(
                    '## Replace workflow files'
                    ''
                    'The generated workflows are in `replace-github-workflows/`, not yet in `.github/workflows/`. Before merging, check out this pull request branch and compare the two folders. Check for any workflow changes made since setup ran.'
                    ''
                    'On this branch, replace `.github/workflows/` with `replace-github-workflows/` by moving the replacement folder into its place. Commit and push with an account allowed to update workflow files, then review the workflow diff and merge. Ask a maintainer if you cannot push to this branch.'
                    ''
                    'BUILD fails on a branch that still contains `replace-github-workflows/`. If this pull request has already been merged as-is, make the replacement in a follow-up pull request.'
                ) -join [Environment]::NewLine)
            $pullRequestDescription = @($PublishPlan.PullRequestDescription, $replacementSection) -join ([Environment]::NewLine * 2)
        }

        $pullRequestUrl = $null
        if ($PublishPlan.Mode -eq 'PullRequest') {
            try {
                $existingPrOutput = (& gh pr list --head $PublishPlan.BranchName --base $PublishPlan.TargetBranch --state open --json number,url 2>&1 | Out-String).Trim()
                if ($LASTEXITCODE -ne 0) {
                    throw 'Failed to query existing pull requests.'
                }

                $existingPullRequests = @()
                if (-not [string]::IsNullOrWhiteSpace($existingPrOutput)) {
                    $existingPullRequests = @($existingPrOutput | ConvertFrom-Json)
                }

                $existingPullRequest = $existingPullRequests | Select-Object -First 1
                if ($existingPullRequest) {
                    Write-Host "Updating existing pull request #$($existingPullRequest.number)..." -ForegroundColor Yellow
                    & gh pr edit $existingPullRequest.number --title $PublishPlan.PullRequestTitle --body $pullRequestDescription 2>&1
                    if ($LASTEXITCODE -ne 0) {
                        throw 'Failed to update the pull request.'
                    }
                    $pullRequestUrl = $existingPullRequest.url
                }
                else {
                    Write-Host "Creating pull request into '$($PublishPlan.TargetBranch)'..." -ForegroundColor Yellow
                    $pullRequestUrl = (& gh pr create --title $PublishPlan.PullRequestTitle --body $pullRequestDescription --base $PublishPlan.TargetBranch --head $PublishPlan.BranchName 2>&1 | Out-String).Trim()
                    if ($LASTEXITCODE -ne 0) {
                        throw 'Failed to create the pull request.'
                    }
                }
            }
            catch {
                $pullRequestError = $_.Exception.Message
                # Fallback: the replacement workflow files go to the artifact so they can still be applied by hand.
                $artifactPath = $null
                if ($movedWorkflowFiles.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($env:APPLY_CONFIG_ARTIFACT_DIR)) {
                    $artifactPath = Copy-ApplyConfigArtifactFile -RepoRoot $RepoRoot -RelativePaths $movedWorkflowFiles
                }
                if (-not $artifactPath) {
                    throw
                }

                throw "Branch '$($PublishPlan.BranchName)' was pushed, but the pull request could not be created: $pullRequestError Open a pull request for that branch manually. The workflow files are in replace-github-workflows/ on that branch and in the apply-config-files run artifact. Before merging, compare the folders, replace .github/workflows with the replacement folder on the pull request branch, then commit and push using an account allowed to update workflow files."
            }
        }

        Write-Host 'Repository updated successfully.' -ForegroundColor Green
        return [pscustomobject]@{
            HasChanges     = $true
            BranchName     = $PublishPlan.BranchName
            TargetBranch   = $PublishPlan.TargetBranch
            PullRequestUrl = $pullRequestUrl
            Mode           = $PublishPlan.Mode
        }
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
        Pop-Location
    }
}

function Invoke-GitHubSetupArtifactGeneration {
    <#
    .SYNOPSIS
        Generates configuration and workflows for one GitHub setup publication.
    .DESCRIPTION
        Shared by publication and preview so both paths use the same generators.
        This function only writes files below RepoRoot; it does not contact GitHub.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$ConfiguredBranch,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$SharedWorkflowRepository,
        [Parameter(Mandatory)][string]$SharedWorkflowReference,
        [Parameter(Mandatory)][string]$PromotionMode,
        [Parameter()][AllowNull()][array]$Solutions,
        [Parameter()][AllowNull()][array]$Data,
        [Parameter()][AllowNull()]$DataJobSettings,
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter()][AllowNull()][AllowEmptyCollection()][array]$ClassicPowerPagesSites,
        [Parameter()][AllowEmptyCollection()][array]$DeploymentEnvironments = @(),
        [Parameter()][AllowEmptyCollection()][array]$DeployWorkflowBranchDefinitions = @(),
        [Parameter()][bool]$BuildValidationEnabled = $false,
        [Parameter()][AllowEmptyString()][string]$BuildValidationEnvironmentName = '',
        [Parameter()][System.Collections.IDictionary]$BuildValidationEnvironments = @{},
        [Parameter()][AllowEmptyCollection()][string[]]$DataverseRuntimeSecretNames = @(),
        [Parameter()][System.Collections.IDictionary]$SetupSettings,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$SolutionCheckerSettings,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencies,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencyDefaults,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BuildExportTuning,
        [Parameter()][AllowNull()][pscustomobject]$Modules,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Playwright,
        [Parameter()][AllowEmptyCollection()][object[]]$BranchStates = @(),
        [Parameter()][switch]$SkipDeployWorkflow
    )

    $script:SetupRunnerConfiguration = if ($SetupSettings -and $SetupSettings.Contains('runner')) {
        Get-SetupRunnerConfiguration -Configuration @{ runner = $SetupSettings.runner }
    }
    else {
        @{}
    }

    Copy-WorkflowTemplatesToRepo `
        -SourceRoot $CopyRoot `
        -TargetRoot $RepoRoot `
        -SharedWorkflowRepository $SharedWorkflowRepository `
        -SharedWorkflowRef $SharedWorkflowReference | Out-Null

    Update-AlmConfigInRepoClone `
        -Solutions $Solutions `
        -Data $Data `
        -DataJobSettings $DataJobSettings `
        -AssetsAndHooks $AssetsAndHooks `
        -ClassicPowerPagesSites $ClassicPowerPagesSites `
        -BuildValidationEnabled $BuildValidationEnabled `
        -RepoRoot $RepoRoot `
        -SetupSettings $SetupSettings `
        -SolutionCheckerSettings $SolutionCheckerSettings `
        -RuntimeDependencies $RuntimeDependencies `
        -RuntimeDependencyDefaults $RuntimeDependencyDefaults `
        -BuildExportTuning $BuildExportTuning `
        -Modules $Modules | Out-Null

    if ($BranchStates.Count -gt 0 -and $SetupSettings -and $SetupSettings.Contains('environmentValueSources')) {
        [void](Write-SetupEnvironmentVariablesFiles `
                -RepositoryRoot $RepoRoot `
                -BranchStates $BranchStates `
                -Sources $SetupSettings['environmentValueSources'] `
                -PublishBranch $ConfiguredBranch `
                -Suppressions @($SetupSettings['warningSuppressions']))
    }

    $buildEnvironmentName = if ($BuildValidationEnabled) { [string]$BuildValidationEnvironmentName } else { '' }
    Update-BuildWorkflowInRepoClone `
        -RepoRoot $RepoRoot `
        -SharedWorkflowRepository $SharedWorkflowRepository `
        -SharedWorkflowReference $SharedWorkflowReference `
        -BuildEnvironmentName $buildEnvironmentName `
        -BuildValidationEnabled $BuildValidationEnabled `
        -BuildValidationEnvironments $BuildValidationEnvironments `
        -DataverseRuntimeSecretNames $DataverseRuntimeSecretNames | Out-Null

    Update-ExportWorkflowInRepoClone `
        -RepoRoot $RepoRoot `
        -SharedWorkflowRepository $SharedWorkflowRepository `
        -SharedWorkflowRef $SharedWorkflowReference `
        -DataverseRuntimeSecretNames $DataverseRuntimeSecretNames | Out-Null

    Update-ImportWorkflowInRepoClone `
        -RepoRoot $RepoRoot `
        -SharedWorkflowRepository $SharedWorkflowRepository `
        -SharedWorkflowRef $SharedWorkflowReference `
        -DataverseRuntimeSecretNames $DataverseRuntimeSecretNames | Out-Null

    Update-TestWorkflowInRepoClone `
        -RepoRoot $RepoRoot `
        -SharedWorkflowRepository $SharedWorkflowRepository `
        -SharedWorkflowRef $SharedWorkflowReference `
        -Playwright $Playwright `
        -DefaultBranch $ConfiguredBranch | Out-Null

    if (-not $SkipDeployWorkflow) {
        $effectiveDeployWorkflowDefinitions = @()
        if ($DeployWorkflowBranchDefinitions -and @($DeployWorkflowBranchDefinitions).Count -gt 0) {
            $effectiveDeployWorkflowDefinitions = @($DeployWorkflowBranchDefinitions)
        }
        else {
            $effectiveDeployWorkflowDefinitions = @(
                [pscustomobject]@{
                    BranchName             = $ConfiguredBranch
                    DeploymentEnvironments = @($DeploymentEnvironments)
                }
            )
        }

        foreach ($deployDefinition in @($effectiveDeployWorkflowDefinitions)) {
            $workflowBranchName = [string]$deployDefinition.BranchName
            $workflowDeploymentEnvironments = @($deployDefinition.DeploymentEnvironments)

            if ([string]::IsNullOrWhiteSpace($workflowBranchName)) {
                continue
            }

            Update-DeployWorkflowInRepoClone `
                -RepoRoot $RepoRoot `
                -Branch $workflowBranchName `
                -DeploymentEnvironments $workflowDeploymentEnvironments `
                -SharedWorkflowRepository $SharedWorkflowRepository `
                -SharedWorkflowRef $SharedWorkflowReference `
                -PromotionMode $PromotionMode `
                -DataverseRuntimeSecretNames $DataverseRuntimeSecretNames | Out-Null
        }

        Update-EnvironmentAnalysisWorkflowInRepoClone `
            -RepoRoot $RepoRoot `
            -BranchDefinitions $effectiveDeployWorkflowDefinitions `
            -SharedWorkflowRepository $SharedWorkflowRepository `
            -SharedWorkflowRef $SharedWorkflowReference `
            -DataverseRuntimeSecretNames $DataverseRuntimeSecretNames | Out-Null
    }
}

function Publish-GitHubBranchSetupChange {
    <#
    .SYNOPSIS
        Resets a disposable clone, generates one branch's files and publishes its plan.
    .DESCRIPTION
        Hard-resets and cleans RepoRoot, so it must not be a user's working checkout.
        Refreshes origin refs and seeds missing branches from the default when possible.
        PR mode creates a missing target branch on origin before preparing the PR head.
        DeployWorkflowBranchDefinitions overrides the single-branch deployment list;
        SkipDeployWorkflow leaves deploy files alone. Returns the publication result
        and restores caller location/error preference; remote changes are not rolled back.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$ConfiguredBranch,
        [Parameter(Mandatory)][object]$PublishPlan,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$SharedWorkflowRepository,
        [Parameter(Mandatory)][string]$SharedWorkflowReference,
        [Parameter(Mandatory)][string]$PromotionMode,
        [Parameter()][AllowNull()][array]$Solutions,
        [Parameter()][AllowNull()][array]$Data,
        [Parameter()][AllowNull()]$DataJobSettings,
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter()][AllowNull()][AllowEmptyCollection()][array]$ClassicPowerPagesSites,
        [Parameter()][array]$DeploymentEnvironments,
        [Parameter()][array]$DeployWorkflowBranchDefinitions,
        [Parameter()][bool]$BuildValidationEnabled = $false,
        [Parameter()][AllowEmptyString()][string]$BuildValidationEnvironmentName = '',
        [Parameter()][System.Collections.IDictionary]$BuildValidationEnvironments = @{},
        [Parameter()][AllowEmptyCollection()][string[]]$DataverseRuntimeSecretNames = @(),
        [Parameter()][System.Collections.IDictionary]$SetupSettings,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$SolutionCheckerSettings,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencies,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencyDefaults,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BuildExportTuning,
        [Parameter()][AllowNull()][pscustomobject]$Modules,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Playwright,
        [Parameter()][AllowEmptyCollection()][object[]]$BranchStates = @(),
        [Parameter()][switch]$SkipDeployWorkflow
    )

    Push-Location $RepoRoot
    $previousErrorActionPreference = $ErrorActionPreference
    $sourcePreservationRoot = $null
    try {
        $ErrorActionPreference = 'Continue'
        & git fetch origin '+refs/heads/*:refs/remotes/origin/*' --prune 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw 'Failed to refresh remote branches before publishing.'
        }

        # Snapshot mapped source folders before resetting so edits to tracked files
        # survive too, not only files added while setup was running.
        $sourcePreservationRoot = Save-SetupConfiguredSourcePath -RepositoryRoot $RepoRoot -Solutions @($Solutions) -ClassicPowerPagesSites @(Get-SetupClassicPowerPagesSiteForPreservation -RepositoryRoot $RepoRoot -Site $ClassicPowerPagesSites)
        & git reset --hard HEAD 2>&1 | Out-Null
        & git clean -fd 2>&1 | Out-Null
        Restore-SetupConfiguredSourcePath -RepositoryRoot $RepoRoot -PreservationRoot $sourcePreservationRoot

        & git ls-remote --exit-code --heads origin $ConfiguredBranch 2>&1 | Out-Null
        $targetBranchExistsOnOrigin = ($LASTEXITCODE -eq 0)

        & git ls-remote --exit-code --heads origin $DefaultBranch 2>&1 | Out-Null
        $defaultBranchExistsOnOrigin = ($LASTEXITCODE -eq 0)

        $seedRef = if ($targetBranchExistsOnOrigin) {
            "origin/$ConfiguredBranch"
        }
        elseif ($defaultBranchExistsOnOrigin) {
            "origin/$DefaultBranch"
        }
        else {
            $null
        }

        if ($PublishPlan.Mode -eq 'PullRequest' -and -not $targetBranchExistsOnOrigin) {
            Write-Host "Initializing target branch '$ConfiguredBranch' on origin before creating a pull request..." -ForegroundColor Yellow

            if ($seedRef) {
                & git checkout -B $ConfiguredBranch $seedRef 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to create local target branch '$ConfiguredBranch' from '$seedRef'."
                }
            }
            else {
                & git checkout --orphan $ConfiguredBranch 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to create orphan target branch '$ConfiguredBranch'."
                }
            }

            & git config user.name 'ALM4Dataverse Setup' 2>$null
            & git config user.email 'setup@alm4dataverse.local' 2>$null

            & git rev-parse --verify HEAD 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                & git commit --allow-empty -m "Initialize repository branch '$ConfiguredBranch' for ALM4Dataverse setup" 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to create initial commit for branch '$ConfiguredBranch'."
                }
            }

            $pushOutput = @(& git push -u origin $ConfiguredBranch 2>&1)
            $pushExitCode = $LASTEXITCODE
            $pushOutput | Out-Host
            if ($pushExitCode -ne 0) {
                Assert-GitHubPushSucceeded -Output $pushOutput -Target $ConfiguredBranch
            }

            $targetBranchExistsOnOrigin = $true
            $seedRef = $ConfiguredBranch
        }

        if ($PublishPlan.Mode -eq 'PullRequest') {
            $workingBaseRef = if ($targetBranchExistsOnOrigin) { "origin/$ConfiguredBranch" } elseif ($seedRef) { $seedRef } else { 'HEAD' }
            & git checkout -B $PublishPlan.BranchName $workingBaseRef 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to create or switch to working branch '$($PublishPlan.BranchName)'."
            }
        }
        else {
            $directBaseRef = if ($targetBranchExistsOnOrigin) { "origin/$ConfiguredBranch" } elseif ($seedRef) { $seedRef } else { $null }
            if ($directBaseRef) {
                & git checkout -B $ConfiguredBranch $directBaseRef 2>&1 | Out-Null
            }
            else {
                & git checkout --orphan $ConfiguredBranch 2>&1 | Out-Null
            }
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to create or switch to target branch '$ConfiguredBranch'."
            }
        }

        Invoke-GitHubSetupArtifactGeneration `
            -RepoRoot $RepoRoot `
            -ConfiguredBranch $ConfiguredBranch `
            -CopyRoot $CopyRoot `
            -SharedWorkflowRepository $SharedWorkflowRepository `
            -SharedWorkflowReference $SharedWorkflowReference `
            -PromotionMode $PromotionMode `
            -Solutions $Solutions `
            -Data $Data `
            -DataJobSettings $DataJobSettings `
            -AssetsAndHooks $AssetsAndHooks `
            -ClassicPowerPagesSites $ClassicPowerPagesSites `
            -DeploymentEnvironments $DeploymentEnvironments `
            -DeployWorkflowBranchDefinitions $DeployWorkflowBranchDefinitions `
            -BuildValidationEnabled $BuildValidationEnabled `
            -BuildValidationEnvironmentName $BuildValidationEnvironmentName `
            -BuildValidationEnvironments $BuildValidationEnvironments `
            -DataverseRuntimeSecretNames $DataverseRuntimeSecretNames `
            -SetupSettings $SetupSettings `
            -SolutionCheckerSettings $SolutionCheckerSettings `
            -RuntimeDependencies $RuntimeDependencies `
            -RuntimeDependencyDefaults $RuntimeDependencyDefaults `
            -BuildExportTuning $BuildExportTuning `
            -Modules $Modules `
            -Playwright $Playwright `
            -BranchStates $BranchStates `
            -SkipDeployWorkflow:$SkipDeployWorkflow

        return Publish-GitHubRepoChange -RepoRoot $RepoRoot -PublishPlan $PublishPlan
    }
    finally {
        Remove-SetupConfiguredSourcePreservation -PreservationRoot $sourcePreservationRoot
        $ErrorActionPreference = $previousErrorActionPreference
        Pop-Location
    }
}

function Get-GitHubPublishSummaryText {
    # Branch-creation pushes with HasChanges=false deliberately do not count as
    # content updates. Null/empty results produce the same no-changes display text.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][array]$PublishResults
    )

    $results = @($PublishResults | Where-Object { $null -ne $_ })
    if ($results.Count -eq 0) {
        return 'No repository changes were needed'
    }

    $changedResults = @($results | Where-Object { $_.HasChanges })
    if ($changedResults.Count -eq 0) {
        return 'No repository changes were needed'
    }

    $pullRequestResults = @($changedResults | Where-Object { $_.Mode -eq 'PullRequest' })
    $directResults = @($changedResults | Where-Object { $_.Mode -ne 'PullRequest' })

    $summaryParts = @()
    if ($directResults.Count -gt 0) {
        $summaryParts += "$($directResults.Count) direct branch update(s)"
    }
    if ($pullRequestResults.Count -gt 0) {
        $summaryParts += "$($pullRequestResults.Count) pull request branch update(s)"
    }

    return ($summaryParts -join ' - ')
}

function Get-GitHubSetupRemovedBranchName {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][array]$BranchStates,
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter(Mandatory)][string]$DefaultBranch
    )

    $selectedBranchNames = @($BranchStates | ForEach-Object { [string]$_.BranchName })
    $existingBranchNames = @($ExistingSetupState.DeploymentBranchMappings | ForEach-Object {
        if ($null -eq $_) {
            return $null
        }
        if ($_.PSObject.Properties.Name -contains 'BranchName') {
            return [string]$_.BranchName
        }
        return $null
    } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)

    return @($existingBranchNames | Where-Object { $_ -notin $selectedBranchNames -and $_ -ne $DefaultBranch })
}

function Get-GitHubSetupDeployWorkflowDefinition {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][array]$BranchStates,
        [Parameter()][array]$RemovedBranchNames = @()
    )

    $definitions = @(
        foreach ($branchState in $BranchStates) {
            [pscustomobject]@{
                BranchName             = [string]$branchState.BranchName
                DeploymentEnvironments = @($branchState.DeploymentEnvironments)
            }
        }
    )
    foreach ($removedBranchName in $RemovedBranchNames) {
        $definitions += [pscustomobject]@{
            BranchName             = [string]$removedBranchName
            DeploymentEnvironments = @()
        }
    }

    return $definitions
}

function Get-GitHubSetupArtifactsPreview {
    <#
    .SYNOPSIS
        Generates GitHub setup files and returns repository changes for review.
    .DESCRIPTION
        Uses the same artifact generator as publication inside an isolated temporary tree.
        The selected repository is never modified.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$Ref,
        [Parameter(Mandatory)][string]$PromotionMode,
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter(Mandatory)][array]$BranchStates,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter()][System.Collections.IDictionary]$ConfigurationSettings = @{},
        [Parameter()][AllowEmptyCollection()][string[]]$DataverseRuntimeSecretNames = @(),
        [Parameter()][AllowNull()][object]$SolutionResult,
        [Parameter()][AllowNull()][array]$Data,
        [Parameter()][AllowNull()]$DataJobSettings,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$SolutionCheckerSettings,
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter()][AllowNull()][AllowEmptyCollection()][array]$ClassicPowerPagesSites,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencies,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencyDefaults,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BuildExportTuning,
        [Parameter()][AllowNull()][pscustomobject]$Modules,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Playwright
    )

    $settings = Get-AlmSetupConfiguration `
        -Provider GitHub `
        -Repository $Repository `
        -Ref $Ref `
        -BranchStates $BranchStates `
        -ProviderOptions $ProviderOptions `
        -ConfigurationSettings $ConfigurationSettings `
        -ExistingConfiguration (Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $RepoRoot 'alm-config.psd1'))
    $buildValidationEnvironments = Get-AlmSetupBuildValidationEnvironmentMap -BranchStates $BranchStates
    $deployDefinitions = Get-GitHubSetupDeployWorkflowDefinition `
        -BranchStates $BranchStates `
        -RemovedBranchNames (Get-GitHubSetupRemovedBranchName -BranchStates $BranchStates -ExistingSetupState $ExistingSetupState -DefaultBranch $DefaultBranch)
    $solutions = if ($SolutionResult) { @($SolutionResult.Solutions) } else { $null }
    $previewRelativePaths = @(
        Get-ChildItem -LiteralPath $CopyRoot -Force -ErrorAction Stop |
            ForEach-Object { [string]$_.Name }
        Get-ChildItem -LiteralPath $RepoRoot -Force -ErrorAction Stop |
            Where-Object { $_.Name -notin @('.git', 'alm-config.psd1') } |
            ForEach-Object { [string]$_.Name }
    ) | Sort-Object -Unique
    if ('alm-config.psd1' -notin $previewRelativePaths) {
        $previewRelativePaths += 'alm-config.psd1'
    }
    $previewRoot = New-SetupPreviewRoot -BaseRoot $RepoRoot -RelativePaths $previewRelativePaths

    try {
        Invoke-GitHubSetupArtifactGeneration `
            -RepoRoot $previewRoot `
            -ConfiguredBranch $DefaultBranch `
            -CopyRoot $CopyRoot `
            -SharedWorkflowRepository $Repository `
            -SharedWorkflowReference $Ref `
            -PromotionMode $PromotionMode `
            -Solutions $solutions `
            -Data $Data `
            -DataJobSettings $DataJobSettings `
            -AssetsAndHooks $AssetsAndHooks `
            -ClassicPowerPagesSites $ClassicPowerPagesSites `
            -DeployWorkflowBranchDefinitions $deployDefinitions `
            -BuildValidationEnabled ($buildValidationEnvironments.Count -gt 0) `
            -BuildValidationEnvironments $buildValidationEnvironments `
            -DataverseRuntimeSecretNames $DataverseRuntimeSecretNames `
            -SetupSettings $settings `
            -SolutionCheckerSettings $SolutionCheckerSettings `
            -RuntimeDependencies $RuntimeDependencies `
            -RuntimeDependencyDefaults $RuntimeDependencyDefaults `
            -BuildExportTuning $BuildExportTuning `
            -Modules $Modules `
            -Playwright $Playwright `
            -BranchStates $BranchStates

        $configPath = Join-Path $previewRoot 'alm-config.psd1'
        if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
            throw 'The generated alm-config.psd1 preview was not created.'
        }

        $workflowRoot = Join-Path $previewRoot '.github/workflows'
        if (-not (Test-Path -LiteralPath $workflowRoot -PathType Container)) {
            throw 'The generated GitHub workflow preview directory was not created.'
        }

        return [pscustomobject]@{
            FileChanges = @(Get-SetupRepositoryFileChange -RepositoryRoot $RepoRoot -PreviewRoot $previewRoot -RelativePaths $previewRelativePaths)
        }
    }
    finally {
        Remove-Item -LiteralPath $previewRoot -Recurse -Force -ErrorAction Stop
    }
}

function Invoke-GitHubBranchAwareSetupApply {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'CopyRoot', Justification = 'Captured by the nested branch publication script block.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PromotionMode', Justification = 'Captured by the nested branch publication script block.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter(Mandatory)][string]$SharedWorkflowRepository,
        [Parameter(Mandatory)][string]$SharedWorkflowReference,
        [Parameter(Mandatory)][string]$PromotionMode,
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter()][System.Collections.IDictionary]$ConfigurationSettings = @{}
    )

    $pnpConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SharePointPnp'
    if ($null -ne $pnpConfiguration) {
        Assert-SetupSharePointPnpConfiguration -Configuration $pnpConfiguration -RepositoryRoot $CloneRoot
    }
    $cmrConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Cmr'
    if ($null -ne $cmrConfiguration) {
        Assert-SetupCmrConfiguration -Configuration $cmrConfiguration
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'CmrChanged')) {
            Set-SetupCmrConfigurationSetting -Settings $ConfigurationSettings -Configuration $cmrConfiguration
        }
    }
    $fabricConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Fabric'
    if ($null -ne $fabricConfiguration) {
        Assert-SetupFabricConfiguration -Configuration $fabricConfiguration -RepositoryRoot $CloneRoot
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'FabricChanged')) {
            Set-SetupFabricConfigurationSetting -Settings $ConfigurationSettings -Configuration $fabricConfiguration -PersistCliVersion
        }
    }
    $playwrightConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Playwright'
    $assuranceConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Assurance'
    if ($null -ne $assuranceConfiguration) {
        Assert-SetupDeploymentAssuranceConfiguration -Configuration $assuranceConfiguration -KnownEnvironments @(Get-SetupDeploymentAssuranceKnownEnvironmentName -BranchStates @($WizardState.BranchStates))
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'AssuranceChanged')) {
            Set-SetupDeploymentAssuranceConfigurationSetting -Settings $ConfigurationSettings -Configuration $assuranceConfiguration
        }
    }
    $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $WizardState.SolutionResult -CmrConfiguration $cmrConfiguration -FabricConfiguration $fabricConfiguration -RepositoryRoot $CloneRoot)
    $requiresDataverse = if ($null -ne $cmrConfiguration) {
        [bool](Get-OptionalObjectPropertyValue -InputObject $cmrConfiguration -PropertyName 'RequiresDataverse')
    }
    else {
        $true
    }

    Assert-SetupGitHubDeploymentStrategy -ProviderOptions $ProviderOptions

    $branchStates = @($WizardState.BranchStates)
    $removedBranchNames = @(Get-GitHubSetupRemovedBranchName `
            -BranchStates $branchStates `
            -ExistingSetupState $ExistingSetupState `
            -DefaultBranch $DefaultBranch)

    $buildValidationEnvironments = Get-AlmSetupBuildValidationEnvironmentMap -BranchStates $branchStates
    $buildValidationEnabled = $buildValidationEnvironments.Count -gt 0
    $useImmutableWifSubject = [bool]$WizardState.UseImmutableWifSubject
    $ProviderOptions['GitHubUseImmutableWifSubject'] = $useImmutableWifSubject

    $buildValidationEnvironmentName = if ($buildValidationEnvironments.Count -eq 1) {
        [string]@($buildValidationEnvironments.Values)[0]
    }
    else {
        ''
    }
    $setupSettings = Get-AlmSetupConfiguration `
        -Provider GitHub `
        -Repository $SharedWorkflowRepository `
        -Ref $SharedWorkflowReference `
        -BranchStates $branchStates `
        -ProviderOptions $ProviderOptions `
        -ConfigurationSettings $ConfigurationSettings `
        -ExistingConfiguration (Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
    $deployDefinitions = Get-GitHubSetupDeployWorkflowDefinition `
        -BranchStates $branchStates `
        -RemovedBranchNames $removedBranchNames
    $solutions = if ($WizardState.SolutionResult) { @($WizardState.SolutionResult.Solutions) } else { $null }
    $dataverseRuntimeSecretNames = @(@(Get-SetupDataverseSecretVariableName -Requirements $runtimeValueRequirements) + @(Get-SetupPlaywrightEnabledSecretVariableNames -Configuration $playwrightConfiguration) | Select-Object -Unique)
    $data = if ($WizardState.DataEntriesChanged) { @($WizardState.DataEntries) } else { $null }
    $dataJobSettings = if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataJobSettingsChanged')) {
        Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataJobSettings'
    }
    else {
        $null
    }
    $solutionCheckerSettings = if ($WizardState.SolutionCheckerSettingsConfigured) { $WizardState.SolutionCheckerSettings } else { $null }
    $assetsAndHooks = if ($WizardState.AssetsAndHooksChanged) { $WizardState.AssetsAndHooks } else { $null }
    $classicPowerPagesSites = if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'ClassicPowerPagesSitesChanged')) {
        ,@(Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'ClassicPowerPagesSites')
    }
    else {
        $null
    }
    # Apply must not publish a site definition that EXPORT, BUILD or DEPLOY rejects.
    if ($null -ne $classicPowerPagesSites) {
        $classicSiteErrors = @(Get-SetupClassicPowerPagesSiteIssue -RepositoryRoot $CloneRoot -Site $classicPowerPagesSites | Where-Object { $_.Severity -eq 'Error' })
        if ($classicSiteErrors.Count -gt 0) {
            throw "Classic Power Pages sites have $($classicSiteErrors.Count) error(s); fix them before applying: $($classicSiteErrors[0].Message)"
        }
    }
    $runtimeDependencyDefaults = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'RuntimeDependencyDefaults'
    $runtimeDependencies = if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'RuntimeDependenciesChanged')) {
        Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'RuntimeDependencies'
    }
    else {
        $null
    }
    # Validate the effective selection even when the user did not edit it: apply must not
    # publish a hand-edited value that dependent jobs reject.
    $runtimeDependencyConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'RuntimeDependencies'
    if ($null -ne $runtimeDependencyConfiguration) {
        [void](Assert-SetupRuntimeDependencyConfiguration -Configuration $runtimeDependencyConfiguration -Defaults $runtimeDependencyDefaults)
    }
    $moduleConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Modules'
    if ($null -ne $moduleConfiguration) {
        $moduleIssues = @(Get-SetupModuleConfigurationIssue -Configuration $moduleConfiguration | Where-Object Severity -eq 'Error')
        if ($moduleIssues.Count -gt 0) {
            throw "Module configuration is invalid: $($moduleIssues[0].Message)"
        }
    }
    $buildExportTuning = if ($WizardState.BuildExportTuningChanged) { $WizardState.BuildExportTuning } else { $null }
    # Validate the effective selection even when the user did not edit it: apply must not
    # publish a hand-edited value that BUILD, EXPORT or DEPLOY rejects.
    if ($null -ne $WizardState.BuildExportTuning) {
        [void](Test-SetupBuildExportTuningSettings -Settings $WizardState.BuildExportTuning)
    }
    if ($ConfigurationSettings.Contains('staticAnalysis')) {
        [void](Test-SetupStaticAnalysisConfiguration -Configuration $ConfigurationSettings['staticAnalysis'])
    }
    # Apply must not publish hand-edited dependency ordering that DEPLOY rejects.
    $deploymentOrderAssetsAndHooks = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'AssetsAndHooks'
    $deploymentOrderAssets = @(Get-OptionalObjectPropertyValue -InputObject $deploymentOrderAssetsAndHooks -PropertyName 'Assets' | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    $deploymentOrderDataPaths = @(@(Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataEntries') | Where-Object { $null -ne $_ } | ForEach-Object { Get-SetupDataEntryPath -Entry $_ })
    $deploymentOrderErrors = @(Get-SetupDeploymentOrderIssue `
            -WizardState $WizardState `
            -RepositoryRoot $CloneRoot `
            -Assets $deploymentOrderAssets `
            -DataPath $deploymentOrderDataPaths `
            -AssetsAndHooks $deploymentOrderAssetsAndHooks |
            Where-Object { $_.Severity -eq 'Error' })
    if ($deploymentOrderErrors.Count -gt 0) {
        throw "Deployment order has $($deploymentOrderErrors.Count) error(s); fix it before applying: $($deploymentOrderErrors[0].Message)"
    }
    if ($null -ne $assetsAndHooks) {
        $assetAndHookErrors = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $CloneRoot -Configuration $assetsAndHooks -DataPath @($WizardState.DataEntries | ForEach-Object { Get-SetupDataEntryPath -Entry $_ }) | Where-Object { $_.Severity -eq 'Error' })
        if ($assetAndHookErrors.Count -gt 0) {
            throw "Assets and hooks have $($assetAndHookErrors.Count) error(s); fix them before applying: $($assetAndHookErrors[0].Message)"
        }
    }
    $publishResults = @()
    $publishPlan = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'PublishPlan'
    if ($null -eq $publishPlan) {
        throw 'No repository publication plan was recorded. Revisit the publication method step before applying.'
    }

    $targetBranch = [string](Get-OptionalObjectPropertyValue -InputObject $publishPlan -PropertyName 'TargetBranch')
    if ([string]::IsNullOrWhiteSpace($targetBranch)) {
        throw 'The repository publication plan has no target branch. Revisit the publication method step before applying.'
    }

    $publishResult = Invoke-WithErrorHandling `
        -OperationName "Publishing repository changes for all branches on '$targetBranch'" `
        -StatusMessage "Publishing repository changes for all branches on '$targetBranch'..." `
        -CaptureOutputInPanel `
        -ScriptBlock {
            Publish-GitHubBranchSetupChange `
                -RepoRoot $CloneRoot `
                -ConfiguredBranch $targetBranch `
                -PublishPlan $publishPlan `
                -DefaultBranch $DefaultBranch `
                -CopyRoot $CopyRoot `
                -SharedWorkflowRepository $SharedWorkflowRepository `
                -SharedWorkflowReference $SharedWorkflowReference `
                -PromotionMode $PromotionMode `
                -Solutions $solutions `
                -Data $data `
                -DataJobSettings $dataJobSettings `
                -AssetsAndHooks $assetsAndHooks `
                -ClassicPowerPagesSites $classicPowerPagesSites `
                -DeploymentEnvironments @() `
                -DeployWorkflowBranchDefinitions $deployDefinitions `
                -BuildValidationEnabled $buildValidationEnabled `
                -BuildValidationEnvironmentName $buildValidationEnvironmentName `
                -BuildValidationEnvironments $buildValidationEnvironments `
                -DataverseRuntimeSecretNames $dataverseRuntimeSecretNames `
                -SetupSettings $setupSettings `
                -SolutionCheckerSettings $solutionCheckerSettings `
                -RuntimeDependencies $runtimeDependencies `
                -RuntimeDependencyDefaults $runtimeDependencyDefaults `
                -BuildExportTuning $buildExportTuning `
                -Modules $(if ($WizardState.ModulesChanged) { $moduleConfiguration } else { $null }) `
                -Playwright $playwrightConfiguration `
                -BranchStates $branchStates
        }

    $publishResults += [pscustomobject]@{
        ConfiguredBranch = $targetBranch
        BranchName       = $publishResult.BranchName
        TargetBranch     = $publishResult.TargetBranch
        PullRequestUrl   = $publishResult.PullRequestUrl
        Mode             = $publishResult.Mode
        HasChanges       = $publishResult.HasChanges
    }

    $enabledBuildBranches = @($branchStates | Where-Object { $_.BuildValidationEnabled -and $_.BuildValidationEnvironmentConfiguration })
    return [pscustomobject]@{
        BranchStates                              = $branchStates
        EnvironmentValueSources                   = $(if ($ConfigurationSettings.Contains('environmentValueSources')) { $ConfigurationSettings['environmentValueSources'] } else { [ordered]@{} })
        WarningSuppressions                       = @($ConfigurationSettings['warningSuppressions'])
        SolutionResult                            = $WizardState.SolutionResult
        RuntimeValueRequirements                  = @($runtimeValueRequirements)
        SolutionSourceBranch                      = $WizardState.SolutionSourceBranch
        BuildValidationEnabled                    = $buildValidationEnabled
        BuildValidationEnvironmentName            = $buildValidationEnvironmentName
        BuildValidationBaselineRelease            = $(if ($enabledBuildBranches.Count -eq 1) { [string]$enabledBuildBranches[0].BuildValidationBaselineRelease } else { '' })
        BuildValidationEnvironmentConfiguration   = $(if ($enabledBuildBranches.Count -eq 1) { $enabledBuildBranches[0].BuildValidationEnvironmentConfiguration } else { $null })
        BuildValidationEnvironmentConfigurations   = @($enabledBuildBranches | ForEach-Object { $_.BuildValidationEnvironmentConfiguration })
        UseImmutableWifSubject                    = $useImmutableWifSubject
        RequiresDataverse                         = $requiresDataverse
        Playwright                                = $playwrightConfiguration
        PublishResults                            = @($publishResults)
    }
}

function Get-GitHubSetupResourceChange {
    <#
    .SYNOPSIS
        Describes GitHub and Dataverse changes deferred until setup is applied.
    .DESCRIPTION
        The plan contains resource names and settings only; credential values are omitted.
        When SharedWorkflowRepositoryState is supplied, its check result and selected
        update strategy are disclosed as the repository reconciliation that Apply performs.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$BranchStates,
        [Parameter(Mandatory)][object]$RepoIdentity,
        [Parameter(Mandatory)][string]$RepoFullName,
        [Parameter(Mandatory)][bool]$UseImmutableWifSubject,
        [Parameter(Mandatory)][bool]$UseGitHubEnvironments,
        [Parameter(Mandatory)][bool]$UseRepositoryVariablePrefix,
        [Parameter(Mandatory)][bool]$EnableEnvironmentApprovals,
        [Parameter()][bool]$PullRequestCreationPolicyUpdatedDuringSetup = $false,
        [Parameter()][int[]]$RequiredReviewerIds = @(),
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$RuntimeValueRequirements,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$PlaywrightConfiguration,
        [Parameter()][AllowEmptyCollection()][string[]]$PlaywrightAccounts = @(),
        [Parameter()][bool]$IsNewRepository = $false,
        [Parameter()][System.Collections.IDictionary]$SharedWorkflowRepositoryState
    )

    $changes = [System.Collections.Generic.List[object]]::new()
    if ($IsNewRepository) {
        $changes.Add([pscustomobject]@{
                Action   = 'Already applied'
                Resource = 'GitHub application repository'
                Target   = $RepoFullName
                Details  = 'Created during repository selection before preview; the visibility selected at creation is shown in GitHub and is not changed by Apply.'
            })
    }
    if ($PullRequestCreationPolicyUpdatedDuringSetup) {
        $changes.Add([pscustomobject]@{
                Action   = 'Already applied'
                Resource = 'GitHub Actions pull-request creation permission'
                Target   = $RepoFullName
                Details  = 'Enabled before preview; this setting also allows GitHub Actions to approve pull-request reviews.'
            })
    }
    if ($SharedWorkflowRepositoryState) {
        $sharedRepository = [string](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'Repository')
        $sharedReference = [string](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'Reference')
        $updateStatus = [string](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'UpdateStatus')
        $pendingUpdate = [bool](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'PendingUpdate')
        $updateKind = [string](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'UpdateKind')
        $updateStrategy = [string](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'UpdateStrategy')

        if ($updateKind -eq 'Error') {
            $changes.Add([pscustomobject]@{
                    Action   = 'Review'
                    Resource = 'Shared workflow repository'
                    Target   = "$sharedRepository@$sharedReference"
                    Details  = $updateStatus
                })
        }
        elseif ($pendingUpdate) {
            $strategyDetails = switch ($updateStrategy) {
                'Seed' { [pscustomobject]@{ Action = 'Seed'; Details = "Seed the empty repository from '$sharedReference'." } }
                'FastForward' { [pscustomobject]@{ Action = 'Fast-forward'; Details = "Fast-forward the shared repository to '$sharedReference'." } }
                'Rebase' { [pscustomobject]@{ Action = 'Rebase'; Details = "Rebase the shared repository onto '$sharedReference'." } }
                'Reset' { [pscustomobject]@{ Action = 'Reset'; Details = "Reset the shared repository to '$sharedReference' (force push)." } }
                'LeaveUnchanged' { $null }
                'None' { $null }
                default {
                    if ($updateKind -eq 'Align') {
                        [pscustomobject]@{ Action = 'Review'; Details = "Reset to '$sharedReference' is required to align the repository. Choose an update strategy in the guided menu." }
                    }
                    else {
                        [pscustomobject]@{ Action = 'Review'; Details = "$updateStatus Choose the update strategy in the guided menu." }
                    }
                }
            }
            if ($strategyDetails) {
                $changes.Add([pscustomobject]@{
                        Action   = $strategyDetails.Action
                        Resource = 'Shared workflow repository history'
                        Target   = "$sharedRepository@$sharedReference"
                        Details  = $strategyDetails.Details
                    })
                if ($updateStrategy -in @('Rebase', 'Reset')) {
                        if ([bool](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'CreateBackupBeforeUpdate')) {
                            $changes.Add([pscustomobject]@{
                                    Action   = 'Create'
                                    Resource = 'Shared workflow repository backup branch'
                                    Target   = $sharedRepository
                                    Details  = "During Apply, create a backup branch from the current default branch before the $updateStrategy. The backup preserves only this shared repository's history."
                                })
                        }
                }
            }
        }
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'BackupBranchCreatedDuringSetup')) {
            $backupBranch = [string](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'BackupBranchName')
            $backupSourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'BackupSourceBranch')
            $changes.Add([pscustomobject]@{
                    Action   = 'Already applied'
                    Resource = 'Shared workflow repository backup branch'
                    Target   = "$sharedRepository/$backupBranch"
                    Details  = "Created during Apply from shared repository branch '$backupSourceBranch' before the history rewrite."
                })
        }
        if (
            -not [bool](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'IsUpstreamRepository') -and
            -not [string]::IsNullOrWhiteSpace($sharedRepository)
        ) {
            $policyChecked = [bool](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'ActionsAccessPolicyCheckedDuringSetup')
            $policyChanged = [bool](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'ActionsAccessPolicyChangedDuringSetup')
            if ($policyChanged) {
                $accessLevel = [string](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'ActionsAccessLevel')
                $changes.Add([pscustomobject]@{
                        Action   = 'Already applied'
                        Resource = 'GitHub shared-workflow Actions access policy'
                        Target   = $sharedRepository
                        Details  = "Changed the private repository access level to '$accessLevel' during setup. This policy is already applied."
                    })
            }
            elseif (
                $policyChecked -and
                [bool](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'ActionsAccessPolicyChangeRequired')
            ) {
                $accessLevel = [string](Get-OptionalObjectPropertyValue -InputObject $SharedWorkflowRepositoryState -PropertyName 'ActionsAccessLevel')
                $changes.Add([pscustomobject]@{
                        Action   = 'Update'
                        Resource = 'GitHub shared-workflow Actions access policy'
                        Target   = $sharedRepository
                        Details  = "Set the private repository access level to '$accessLevel' so its composite actions can be used by other repositories owned by the same account or organization."
                    })
            }
            elseif (-not $policyChecked) {
                $changes.Add([pscustomobject]@{
                        Action   = 'Review'
                        Resource = 'GitHub shared-workflow Actions access policy'
                        Target   = $sharedRepository
                        Details  = 'The current token could not verify the access policy. No change was made during setup.'
                    })
            }
        }
    }
    $currentImmutableSubject = Get-OptionalObjectPropertyValue -InputObject $RepoIdentity -PropertyName 'UseImmutableSubject'
    if ($UseImmutableWifSubject -and $null -ne $currentImmutableSubject -and -not [bool]$currentImmutableSubject) {
        $changes.Add([pscustomobject]@{
                Action   = 'Update'
                Resource = 'GitHub repository OIDC setting'
                Target   = $RepoFullName
                Details  = 'Enable immutable subject claims while preserving the existing claim-selection mode.'
            })
    }
    elseif ($UseImmutableWifSubject -and $null -eq $currentImmutableSubject) {
        $changes.Add([pscustomobject]@{
                Action   = 'Review'
                Resource = 'GitHub repository OIDC setting'
                Target   = $RepoFullName
                Details  = 'The current token cannot verify this admin-only setting. No change is planned; confirm that the repository setting matches alm-config.psd1.'
            })
    }

    $environmentTargets = [System.Collections.Generic.List[object]]::new()
    $configuredBuildEnvironmentNames = @()
    foreach ($branchState in $BranchStates) {
        $existingDevEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingDevEnvironment'
        if ($branchState.DevEnvironmentConfiguration) {
            $environmentTargets.Add([pscustomobject]@{
                    Role                       = 'DEV'
                    BranchName                 = [string]$branchState.BranchName
                    EnvironmentConfiguration   = $branchState.DevEnvironmentConfiguration
                    ExistingConfiguration      = $existingDevEnvironment
                    EnableApprovals            = $false
                })
        }

        if ($branchState.BuildValidationEnabled -and $branchState.BuildValidationEnvironmentConfiguration) {
            $buildEnvironment = $branchState.BuildValidationEnvironmentConfiguration
            $existingBuildEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingBuildValidationEnvironment'
            $buildEnvironmentName = [string]$buildEnvironment.ShortName
            if ($configuredBuildEnvironmentNames -notcontains $buildEnvironmentName) {
                $configuredBuildEnvironmentNames += $buildEnvironmentName
                $environmentTargets.Add([pscustomobject]@{
                        Role                     = 'BUILD'
                        BranchName               = [string]$branchState.BranchName
                        EnvironmentConfiguration = $buildEnvironment
                        ExistingConfiguration    = $existingBuildEnvironment
                        EnableApprovals          = $false
                    })
            }
        }

        foreach ($environment in @($branchState.DeploymentEnvironments)) {
            $existingDeploymentEnvironment = @(
                (Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingDeploymentEnvironments') |
                    Where-Object {
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ShortName') -ieq
                        [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
                    }
            ) | Select-Object -First 1
            $environmentTargets.Add([pscustomobject]@{
                    Role                     = 'Deployment'
                    BranchName               = [string]$branchState.BranchName
                    EnvironmentConfiguration = $environment
                    ExistingConfiguration    = $existingDeploymentEnvironment
                    EnableApprovals          = $EnableEnvironmentApprovals
                })
        }
    }

    $annotatedImmediateEntraWrites = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($environment in @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates $BranchStates)) {
        $credentials = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Credentials'
        if (-not $credentials) {
            continue
        }

        $applicationId = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ApplicationId')
        $applicationName = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'Name')
        $tenantId = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'TenantId')
        $credentialTarget = "$applicationName ($applicationId)"
        $identityKey = "$tenantId|$applicationId"
        if (
            [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'CreatedDuringSetup') -and
            $annotatedImmediateEntraWrites.Add("application|$identityKey")
        ) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Already applied'
                    Resource = 'Entra app registration'
                    Target   = $credentialTarget
                    Details  = "Created in tenant '$tenantId' during credential selection before preview; Apply reuses it."
                })
        }
        if (
            [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ServicePrincipalCreatedDuringSetup') -and
            $annotatedImmediateEntraWrites.Add("service-principal|$identityKey")
        ) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Already applied'
                    Resource = 'Entra service principal'
                    Target   = $credentialTarget
                    Details  = "Created in tenant '$tenantId' during credential selection before preview; it remains if setup is stopped."
                })
        }
        if (
            [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'SecretCreatedDuringSetup') -and
            $annotatedImmediateEntraWrites.Add("secret|$identityKey")
        ) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Already applied'
                    Resource = 'Entra client secret'
                    Target   = $credentialTarget
                    Details  = "Generated for this application in tenant '$tenantId' before preview. Its value cannot be read back or backed up; any previous secret remains."
                })
        }
    }

    foreach ($environmentTarget in $environmentTargets) {
        $environment = $environmentTarget.EnvironmentConfiguration
        $environmentName = [string]$environment.ShortName
        $credentials = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Credentials'
        if (-not $credentials) {
            throw "No credentials were captured for GitHub environment '$environmentName'."
        }

        $authType = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'AuthType')
        $applicationId = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ApplicationId')
        $applicationName = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'Name')
        $tenantId = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'TenantId')
        $serviceAccountUPN = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ServiceAccountUPN')
        $serviceAccountBusinessUnit = ([string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ServiceAccountBusinessUnit')).Trim()
        $powerPlatformEnvironmentId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'PowerPlatformEnvironmentId'))
        if (-not $RequiresDataverse -and -not (Test-SetupPowerPlatformEnvironmentId -EnvironmentId $powerPlatformEnvironmentId)) {
            throw "No valid Power Platform environment ID was captured for GitHub environment '$environmentName'."
        }
        $hasClientSecret = -not [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ClientSecret'))
        $rotateSecret = [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'RotateSecret')
        $runtimeValueWriteSetParameters = @{ EnvironmentConfiguration = $environment }
        if ($PSBoundParameters.ContainsKey('RuntimeValueRequirements')) {
            $runtimeValueWriteSetParameters.RuntimeValueRequirements = $RuntimeValueRequirements
        }
        if (@($PlaywrightAccounts).Count -gt 0 -and
            (Test-SetupPlaywrightEnvironmentSelected -Configuration $PlaywrightConfiguration -EnvironmentName $environmentName)) {
            $runtimeValueWriteSetParameters.PlaywrightAccounts = @($PlaywrightAccounts)
            $runtimeValueWriteSetParameters.PlaywrightAuthentication = Get-SetupPlaywrightAuthentication -Configuration $PlaywrightConfiguration
        }
        $runtimeValueWriteSet = Get-SetupDataverseRuntimeValueWriteSet @runtimeValueWriteSetParameters
        $existingCredentials = Get-OptionalObjectPropertyValue -InputObject $environmentTarget.ExistingConfiguration -PropertyName 'Credentials'
        $existingFederation = [string](Get-OptionalObjectPropertyValue -InputObject $existingCredentials -PropertyName 'AuthType') -eq 'WIF'
        if (
            $authType -eq 'WIF' -and
            -not [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ApplicationObjectId')) -and
            (Test-SetupFederationChanged -Configuration $environment -ExistingConfiguration $environmentTarget.ExistingConfiguration)
        ) {
            $changes.Add([pscustomobject]@{
                    Action   = if ($existingFederation) { 'Update' } else { 'Create' }
                    Resource = 'Entra federated identity credential'
                    Target   = "$RepoFullName/$environmentName"
                    Details  = "Configure application '$applicationName' (client ID $applicationId, tenant $tenantId) for GitHub environment '$environmentName'."
                })
        }

        $runtimeSecretNames = @($runtimeValueWriteSet.SecretVariables.Keys | ForEach-Object { [string]$_ } | Sort-Object -Unique)
        $runtimeSecretDeleteNames = @($runtimeValueWriteSet.SecretsToDelete | ForEach-Object { [string]$_ } | Sort-Object -Unique)
        $runtimeVariableNames = @($runtimeValueWriteSet.Variables.Keys | ForEach-Object { [string]$_ } | Sort-Object -Unique)

        $repoParts = $RepoFullName.Split('/', 2)
        if ($repoParts.Count -ne 2 -or [string]::IsNullOrWhiteSpace($repoParts[0]) -or [string]::IsNullOrWhiteSpace($repoParts[1])) {
            throw "GitHub repository '$RepoFullName' must use the owner/repository format to build a resource change plan."
        }
        $repoOwner = $repoParts[0]
        $repoName = $repoParts[1]

        $clientSecretWillBeWritten = $authType -eq 'Secret' -and ($hasClientSecret -or $rotateSecret)
        $environmentWillBeNeeded = $UseGitHubEnvironments -or
            $clientSecretWillBeWritten -or
            $runtimeSecretNames.Count -gt 0 -or
            $runtimeSecretDeleteNames.Count -gt 0
        $selectedReviewerIds = @()
        if ($environmentTarget.EnableApprovals) {
            $selectedReviewerIds = @($RequiredReviewerIds | Where-Object { $_ -gt 0 } | Sort-Object -Unique)
        }
        $githubEnvironmentState = $null
        if ($environmentWillBeNeeded) {
            $githubEnvironmentState = Get-GitHubEnvironmentState -Owner $repoOwner -Repo $repoName -EnvironmentName $environmentName
            if ($null -eq $githubEnvironmentState) {
                $environmentDetails = 'Create the GitHub environment'
                if ($selectedReviewerIds.Count -gt 0) {
                    $environmentDetails += " and require approval from reviewer ID(s) $($selectedReviewerIds -join ', ')"
                }
                $changes.Add([pscustomobject]@{
                        Action   = 'Create'
                        Resource = 'GitHub environment'
                        Target   = "$RepoFullName/$environmentName"
                        Details  = "$environmentDetails."
                    })
            }
            elseif (
                $selectedReviewerIds.Count -gt 0 -and
                -not (Test-GitHubEnvironmentReviewersMatch -EnvironmentState $githubEnvironmentState -ReviewerIds $selectedReviewerIds)
            ) {
                $changes.Add([pscustomobject]@{
                        Action   = 'Update'
                        Resource = 'GitHub environment reviewers'
                        Target   = "$RepoFullName/$environmentName"
                        Details  = "Set the required-reviewer list to reviewer ID(s) $($selectedReviewerIds -join ', ')."
                    })
            }
        }

        $desiredVariables = [ordered]@{}
        $variableEnvironmentName = ''
        $businessUnitVariableName = ''
        $environmentPrefix = Get-GitHubEnvironmentPrefix -EnvironmentName $environmentName
        if ($UseGitHubEnvironments) {
            $variableEnvironmentName = $environmentName
            $businessUnitVariableName = 'DATAVERSESERVICEACCOUNTBUSINESSUNIT'
            $desiredVariables['AZURE_CLIENT_ID'] = [string]$applicationId
            $desiredVariables['AZURE_TENANT_ID'] = [string]$tenantId
            if ($RequiresDataverse) {
                $desiredVariables['DATAVERSE_URL'] = [string]$environment.Url
                $desiredVariables['DATAVERSESERVICEACCOUNTUPN'] = [string]$serviceAccountUPN
                if (-not [string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
                    $desiredVariables[$businessUnitVariableName] = $serviceAccountBusinessUnit
                }
            }
            else {
                $desiredVariables['POWER_PLATFORM_ENVIRONMENT_ID'] = $powerPlatformEnvironmentId
            }
            foreach ($runtimeVariableName in $runtimeVariableNames) {
                $desiredVariables[$runtimeVariableName] = [string]$runtimeValueWriteSet.Variables[$runtimeVariableName]
            }
        }
        else {
            $prefix = if ($UseRepositoryVariablePrefix) {
                [string]$environmentPrefix
            }
            else {
                ''
            }
            $desiredVariables["${prefix}AZURE_CLIENT_ID"] = [string]$applicationId
            $desiredVariables["${prefix}AZURE_TENANT_ID"] = [string]$tenantId
            if ($RequiresDataverse) {
                $businessUnitVariableName = "${prefix}DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT"
                $desiredVariables["${prefix}DATAVERSE_URL"] = [string]$environment.Url
                $desiredVariables["${prefix}DATAVERSE_SERVICE_ACCOUNT_UPN"] = [string]$serviceAccountUPN
                if (-not [string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
                    $desiredVariables[$businessUnitVariableName] = $serviceAccountBusinessUnit
                }
            }
            else {
                $desiredVariables["${prefix}POWER_PLATFORM_ENVIRONMENT_ID"] = $powerPlatformEnvironmentId
            }
            foreach ($runtimeVariableName in $runtimeVariableNames) {
                $variableName = if ($UseRepositoryVariablePrefix) { "${prefix}$runtimeVariableName" } else { $runtimeVariableName }
                $desiredVariables[$variableName] = [string]$runtimeValueWriteSet.Variables[$runtimeVariableName]
            }
        }

        $variableResource = if ($UseGitHubEnvironments) { 'GitHub environment variable' } else { 'GitHub repository variable' }
        $variableTarget = if ($UseGitHubEnvironments) { "$RepoFullName/$environmentName" } else { $RepoFullName }
        foreach ($variableName in $desiredVariables.Keys) {
            $variableParameters = @{
                Owner        = $repoOwner
                Repo         = $repoName
                VariableName = [string]$variableName
            }
            if (-not [string]::IsNullOrWhiteSpace($variableEnvironmentName)) {
                $variableParameters.EnvironmentName = $variableEnvironmentName
            }
            $existingValue = Get-GitHubActionsVariableValue @variableParameters
            if ($null -eq $existingValue -or -not [string]::Equals([string]$existingValue, [string]$desiredVariables[$variableName], [System.StringComparison]::Ordinal)) {
                $valueDisplay = ConvertTo-Json -InputObject ([string]$desiredVariables[$variableName]) -Compress
                $changes.Add([pscustomobject]@{
                        Action   = if ($null -eq $existingValue) { 'Create' } else { 'Update' }
                        Resource = $variableResource
                        Target   = $variableTarget
                        Details  = "Set variable '$variableName' to $valueDisplay."
                    })
            }
        }

        # GitHub rejects empty variable values. An empty business unit means the root
        # business unit, so setup removes the active and fallback variables instead
        # of trying to store an empty value. Even for a non-empty value, remove stale
        # variables from inactive storage scopes so discovery cannot prefer an old
        # environment, prefixed or unprefixed override.
        if ($RequiresDataverse) {
            $businessUnitRemovalTargets = [System.Collections.Generic.List[object]]::new()
            if ($UseGitHubEnvironments) {
                if ([string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
                    $businessUnitRemovalTargets.Add([pscustomobject]@{ Scope = 'Environment'; Name = 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' })
                }
                $businessUnitRemovalTargets.Add([pscustomobject]@{ Scope = 'Repository'; Name = "${environmentPrefix}DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT" })
                $businessUnitRemovalTargets.Add([pscustomobject]@{ Scope = 'Repository'; Name = 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' })
                $businessUnitRemovalTargets.Add([pscustomobject]@{ Scope = 'Repository'; Name = 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' })
            }
            else {
                $businessUnitRemovalTargets.Add([pscustomobject]@{ Scope = 'Environment'; Name = 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' })
                if ($UseRepositoryVariablePrefix) {
                    if ([string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
                        $businessUnitRemovalTargets.Add([pscustomobject]@{ Scope = 'Repository'; Name = "${environmentPrefix}DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT" })
                    }
                    $businessUnitRemovalTargets.Add([pscustomobject]@{ Scope = 'Repository'; Name = 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' })
                }
                else {
                    if ([string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
                        $businessUnitRemovalTargets.Add([pscustomobject]@{ Scope = 'Repository'; Name = 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' })
                    }
                    $businessUnitRemovalTargets.Add([pscustomobject]@{ Scope = 'Repository'; Name = "${environmentPrefix}DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT" })
                }
                $businessUnitRemovalTargets.Add([pscustomobject]@{ Scope = 'Repository'; Name = 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' })
            }
            $plannedBusinessUnitRemovals = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($removalTarget in $businessUnitRemovalTargets) {
                if (-not $plannedBusinessUnitRemovals.Add("$($removalTarget.Scope)|$($removalTarget.Name)")) {
                    continue
                }
                $businessUnitRemovalParameters = @{
                    Owner        = $repoOwner
                    Repo         = $repoName
                    VariableName = [string]$removalTarget.Name
                }
                $isEnvironmentScope = $removalTarget.Scope -eq 'Environment'
                if ($isEnvironmentScope) {
                    $businessUnitRemovalParameters.EnvironmentName = $environmentName
                }
                $existingBusinessUnitValue = Get-GitHubActionsVariableValue @businessUnitRemovalParameters
                if ($null -ne $existingBusinessUnitValue) {
                    $changes.Add([pscustomobject]@{
                            Action   = 'Remove'
                            Resource = if ($isEnvironmentScope) { 'GitHub environment variable' } else { 'GitHub repository variable' }
                            Target   = if ($isEnvironmentScope) { "$RepoFullName/$environmentName" } else { $RepoFullName }
                            Details  = "Remove variable '$($removalTarget.Name)' so the service account uses the root business unit."
                        })
                }
            }
        }

        $variableRemovals = [System.Collections.Generic.List[object]]::new()
        foreach ($runtimeName in @($runtimeValueWriteSet.SensitiveVariableNames)) {
            $variableRemovals.Add([pscustomobject]@{ Name = [string]$runtimeName; Scope = 'Environment' })
            $variableRemovals.Add([pscustomobject]@{ Name = [string]$runtimeName; Scope = 'Repository' })
            $variableRemovals.Add([pscustomobject]@{
                    Name  = "$(Get-GitHubEnvironmentPrefix -EnvironmentName $environmentName)$runtimeName"
                    Scope = 'Repository'
                })
        }
        foreach ($runtimeName in $runtimeValueWriteSet.VariablesToDelete) {
            if ($runtimeValueWriteSet.SensitiveVariableNames -contains [string]$runtimeName) {
                continue
            }
            if ($UseGitHubEnvironments) {
                $variableRemovals.Add([pscustomobject]@{ Name = [string]$runtimeName; Scope = 'Environment' })
                $variableRemovals.Add([pscustomobject]@{ Name = [string]$runtimeName; Scope = 'Repository' })
            }
            else {
                $variableRemovals.Add([pscustomobject]@{
                        Name  = "$(Get-GitHubEnvironmentPrefix -EnvironmentName $environmentName)$runtimeName"
                        Scope = 'Repository'
                    })
                $variableRemovals.Add([pscustomobject]@{ Name = [string]$runtimeName; Scope = 'Repository' })
            }
        }
        $plannedVariableRemovals = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($removal in $variableRemovals) {
            $removalKey = "$($removal.Scope)|$($removal.Name)"
            if (-not $plannedVariableRemovals.Add($removalKey)) {
                continue
            }
            $variableParameters = @{
                Owner        = $repoOwner
                Repo         = $repoName
                VariableName = [string]$removal.Name
            }
            $removalTarget = $RepoFullName
            if ($removal.Scope -eq 'Environment') {
                $variableParameters.EnvironmentName = $environmentName
                $removalTarget = "$RepoFullName/$environmentName"
            }
            $existingValue = Get-GitHubActionsVariableValue @variableParameters
            if ($null -ne $existingValue) {
                $changes.Add([pscustomobject]@{
                        Action   = 'Remove'
                        Resource = if ($removal.Scope -eq 'Environment') { 'GitHub environment variable' } else { 'GitHub repository variable' }
                        Target   = $removalTarget
                        Details  = "Remove obsolete runtime variable '$($removal.Name)'."
                    })
            }
        }

        if ($clientSecretWillBeWritten) {
            $existingClientSecret = Test-GitHubActionSecretExistence `
                -Owner $repoOwner `
                -Repo $repoName `
                -EnvironmentName $environmentName `
                -SecretName 'AZURE_CLIENT_SECRET'
            $secretDetails = if ($rotateSecret -and -not $hasClientSecret) {
                "Generate and set a new secret 'AZURE_CLIENT_SECRET' for Entra application '$applicationId' in tenant '$tenantId' when you apply."
            }
            else {
                "Set secret 'AZURE_CLIENT_SECRET' for Entra application '$applicationId' in tenant '$tenantId'."
            }
            $changes.Add([pscustomobject]@{
                    Action   = if ($existingClientSecret) { 'Update' } else { 'Create' }
                    Resource = 'GitHub environment secret'
                    Target   = "$RepoFullName/$environmentName"
                    Details  = "$secretDetails Its value is hidden and cannot be compared with the existing value."
                })
        }
        foreach ($runtimeSecretName in $runtimeSecretNames) {
            $runtimeSecretExists = Test-GitHubActionSecretExistence `
                -Owner $repoOwner `
                -Repo $repoName `
                -EnvironmentName $environmentName `
                -SecretName $runtimeSecretName
            $changes.Add([pscustomobject]@{
                    Action   = if ($runtimeSecretExists) { 'Update' } else { 'Create' }
                    Resource = 'GitHub environment secret'
                    Target   = "$RepoFullName/$environmentName"
                    Details  = "Set Dataverse runtime secret '$runtimeSecretName'; its value is hidden and GitHub does not allow it to be compared with the existing value."
                })
        }
        foreach ($runtimeSecretName in $runtimeSecretDeleteNames) {
            $runtimeSecretExists = Test-GitHubActionSecretExistence `
                -Owner $repoOwner `
                -Repo $repoName `
                -EnvironmentName $environmentName `
                -SecretName $runtimeSecretName
            if ($runtimeSecretExists) {
                $changes.Add([pscustomobject]@{
                        Action   = 'Remove'
                        Resource = 'GitHub environment secret'
                        Target   = "$RepoFullName/$environmentName"
                        Details  = "Remove obsolete Dataverse runtime secret '$runtimeSecretName'; its value cannot be read back or backed up."
                    })
            }
        }

        if ($RequiresDataverse) {
            $principalChanges = @(Get-SetupDataversePrincipalChangePlan `
                    -EnvironmentUrl ([string]$environment.Url) `
                    -EnvironmentName $environmentName `
                    -ApplicationId $applicationId `
                    -ServiceAccountUPN $serviceAccountUPN `
                    -ServiceAccountBusinessUnit $serviceAccountBusinessUnit `
                    -TenantId $tenantId)
            foreach ($principalChange in $principalChanges) {
                $changes.Add($principalChange)
            }
        }
    }

    return @($changes.ToArray())
}

function Invoke-GitHubSetupPostApply {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TenantId', Justification = 'Captured by nested environment-configuration callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoOwner', Justification = 'Captured by nested environment-configuration callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoName', Justification = 'Captured by nested environment-configuration callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoOwnerId', Justification = 'Captured by nested environment-configuration callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoId', Justification = 'Captured by nested environment-configuration callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UseRepositoryVariablePrefix', Justification = 'Captured by nested environment-configuration callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'EnableEnvironmentApprovals', Justification = 'Captured by nested environment-configuration callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RequiredReviewerIds', Justification = 'Captured by nested environment-configuration callbacks.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$SetupResult,
        [Parameter(Mandatory)][object]$RepoIdentity,
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter(Mandatory)][string]$RepoOwner,
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$RepoFullName,
        [Parameter(Mandatory)][string]$RepoOwnerId,
        [Parameter(Mandatory)][string]$RepoId,
        [Parameter(Mandatory)][bool]$UseGitHubEnvironments,
        [Parameter(Mandatory)][bool]$UseRepositoryVariablePrefix,
        [Parameter(Mandatory)][bool]$EnableEnvironmentApprovals,
        [Parameter()][array]$RequiredReviewerIds = @()
    )

    $branchStates = @($SetupResult.BranchStates)
    $environmentValueSources = Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'EnvironmentValueSources'
    $warningSuppressions = @(Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'WarningSuppressions')
    $publishResults = @(Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'PublishResults')
    $publishBranch = if ($publishResults.Count -gt 0) { [string](Get-OptionalObjectPropertyValue -InputObject $publishResults[0] -PropertyName 'BranchName') } else { '' }
    if ([string]::IsNullOrWhiteSpace($publishBranch) -and $publishResults.Count -gt 0) {
        $publishBranch = [string](Get-OptionalObjectPropertyValue -InputObject $publishResults[0] -PropertyName 'ConfiguredBranch')
    }
    $preserveProviderValues = $publishResults.Count -gt 0 -and [string](Get-OptionalObjectPropertyValue -InputObject $publishResults[0] -PropertyName 'Mode') -eq 'PullRequest'
    $solutionResult = Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'SolutionResult'
    $runtimeValueRequirements = Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'RuntimeValueRequirements'
    if ($null -eq $runtimeValueRequirements) {
        $runtimeValueRequirements = Get-OptionalObjectPropertyValue -InputObject $solutionResult -PropertyName 'RuntimeValueRequirements'
    }
    $playwrightConfiguration = Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'Playwright'
    $playwrightAccounts = @(Get-OptionalObjectPropertyValue -InputObject $playwrightConfiguration -PropertyName 'accounts')
    $useImmutableWifSubject = [bool]$SetupResult.UseImmutableWifSubject
    $requiresDataverseValue = Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'RequiresDataverse'
    $requiresDataverse = if ($null -eq $requiresDataverseValue) { $true } else { [bool]$requiresDataverseValue }
    $currentImmutableSubject = Get-OptionalObjectPropertyValue -InputObject $RepoIdentity -PropertyName 'UseImmutableSubject'
    # A null value means the token could not read the admin-only setting, so it must
    # be left alone rather than treated as disabled.
    if ($useImmutableWifSubject -and $null -ne $currentImmutableSubject -and -not [bool]$currentImmutableSubject) {
        $updatedOidcCustomization = Invoke-WithErrorHandling `
            -OperationName "Enabling immutable GitHub OIDC subjects for '$RepoFullName'" `
            -StatusMessage "Enabling immutable GitHub OIDC subjects for '$RepoFullName'..." `
            -ScriptBlock {
                Set-GitHubRepositoryImmutableSubject `
                    -Owner $RepoOwner `
                    -Repo $RepoName `
                    -CurrentCustomization $RepoIdentity.OidcCustomization
            }
        if (-not $updatedOidcCustomization) {
            throw "GitHub did not return updated OIDC settings for '$RepoFullName'."
        }

        $RepoIdentity.OidcCustomization = $updatedOidcCustomization
        $RepoIdentity.UseImmutableSubject = [bool]$updatedOidcCustomization.use_immutable_subject
    }

    $devBranchStates = @($branchStates | Where-Object { $_.DevEnvironmentConfiguration })
    if ($devBranchStates.Count -eq 0) {
        Write-Host 'No DEV environment credentials were configured in the wizard, so this step will be skipped.' -ForegroundColor Yellow
    }
    else {
        foreach ($branchState in $devBranchStates) {
            $devEnvironmentConfiguration = $branchState.DevEnvironmentConfiguration
            Write-Section -Message "Apply DEV environment configuration for branch '$($branchState.BranchName)'"
            if ($UseGitHubEnvironments) {
                Write-Host "Setting up GitHub environment '$($devEnvironmentConfiguration.ShortName)' for branch '$($branchState.BranchName)'." -ForegroundColor Green
            }
            else {
                Write-Host "Setting up repo-level credentials for DEV environment '$($devEnvironmentConfiguration.ShortName)'." -ForegroundColor Green
            }
            Write-Host ''

            Invoke-WithErrorHandling `
                -OperationName "Setting up DEV credentials for branch '$($branchState.BranchName)'" `
                -StatusMessage "Applying DEV environment credentials for branch '$($branchState.BranchName)'..." `
                -CaptureOutputInPanel `
                -ScriptBlock {
                    Set-GitHubEnvironmentConfiguration `
                        -EnvironmentConfiguration $devEnvironmentConfiguration `
                        -TenantId $TenantId `
                        -RepoOwner $RepoOwner `
                        -RepoName $RepoName `
                        -RepoFullName $RepoFullName `
                        -RepoOwnerId $RepoOwnerId `
                        -RepoId $RepoId `
                        -UseImmutableWifSubject $useImmutableWifSubject `
                        -RequiresDataverse $requiresDataverse `
                        -RuntimeValueRequirements $runtimeValueRequirements `
                        -PlaywrightAccounts $(if (Test-SetupPlaywrightEnvironmentSelected -Configuration $playwrightConfiguration -EnvironmentName $devEnvironmentConfiguration.ShortName) { $playwrightAccounts } else { @() }) `
                        -PlaywrightAuthentication (Get-SetupPlaywrightAuthentication -Configuration $playwrightConfiguration) `
                        -UseGitHubEnvironments $UseGitHubEnvironments `
                        -UseRepositoryVariablePrefix $UseRepositoryVariablePrefix `
                        -EnableApprovals:$false `
                        -EnvironmentValueSources $environmentValueSources `
                        -Suppressions $warningSuppressions `
                        -PublishBranch $publishBranch `
                        -PreserveProviderValues:$preserveProviderValues
                } | Out-Null
        }
    }

    $enabledBuildBranchStates = @($branchStates | Where-Object { $_.BuildValidationEnabled })
    $buildBranchesWithoutEnvironment = @($enabledBuildBranchStates | Where-Object { -not $_.BuildValidationEnvironmentConfiguration })
    if ($buildBranchesWithoutEnvironment.Count -gt 0) {
        $branchNames = @($buildBranchesWithoutEnvironment | ForEach-Object { [string]$_.BranchName }) -join ', '
        throw "BUILD validation is enabled for branch(es) '$branchNames', but no environment configuration was returned."
    }
    if ($enabledBuildBranchStates.Count -eq 0) {
        Write-Host 'BUILD validation is disabled for every branch, so BUILD environment credentials will be skipped.' -ForegroundColor Yellow
    }
    else {
        $configuredBuildEnvironmentNames = @()
        foreach ($branchState in $enabledBuildBranchStates) {
            $environmentConfiguration = $branchState.BuildValidationEnvironmentConfiguration
            $environmentName = [string]$environmentConfiguration.ShortName
            if ($configuredBuildEnvironmentNames -contains $environmentName) {
                continue
            }
            $configuredBuildEnvironmentNames += $environmentName

            Write-Host "Applying BUILD validation environment '$environmentName' for branch '$($branchState.BranchName)'." -ForegroundColor Green
            Write-Host ''

            Invoke-WithErrorHandling `
                -OperationName "Applying BUILD validation environment configuration for branch '$($branchState.BranchName)'" `
                -AllowSkip `
                -ScriptBlock {
                    Set-GitHubEnvironmentConfiguration `
                        -EnvironmentConfiguration $environmentConfiguration `
                        -TenantId $TenantId `
                        -RepoOwner $RepoOwner `
                        -RepoName $RepoName `
                        -RepoFullName $RepoFullName `
                        -RepoOwnerId $RepoOwnerId `
                        -RepoId $RepoId `
                        -UseImmutableWifSubject $useImmutableWifSubject `
                        -RequiresDataverse $requiresDataverse `
                        -RuntimeValueRequirements $runtimeValueRequirements `
                        -PlaywrightAccounts $(if (Test-SetupPlaywrightEnvironmentSelected -Configuration $playwrightConfiguration -EnvironmentName $environmentConfiguration.ShortName) { $playwrightAccounts } else { @() }) `
                        -PlaywrightAuthentication (Get-SetupPlaywrightAuthentication -Configuration $playwrightConfiguration) `
                        -UseGitHubEnvironments $UseGitHubEnvironments `
                        -UseRepositoryVariablePrefix $UseRepositoryVariablePrefix `
                        -EnableApprovals:$false `
                        -EnvironmentValueSources $environmentValueSources `
                        -Suppressions $warningSuppressions `
                        -PublishBranch $publishBranch `
                        -PreserveProviderValues:$preserveProviderValues
                } `
                -StatusMessage "Applying BUILD validation environment '$environmentName'..." `
                -CaptureOutputInPanel | Out-Null
        }
    }

    $allDeploymentEnvironments = @($branchStates | ForEach-Object { @($_.DeploymentEnvironments) })
    if ($UseGitHubEnvironments) {
        Write-Host 'Configuring GitHub environment credentials for deployment stages.' -ForegroundColor Green
    }
    else {
        Write-Host 'Configuring repo-level credentials for deployment stages.' -ForegroundColor Green
    }
    Write-Host ''

    if ($allDeploymentEnvironments.Count -eq 0) {
        Write-Host 'No deployment environments selected. You can run this script again to add them later.' -ForegroundColor Yellow
    }
    else {
        foreach ($branchState in $branchStates) {
            foreach ($environment in @($branchState.DeploymentEnvironments)) {
                Write-Section -Message "Applying environment configuration '$($environment.ShortName)' for branch '$($branchState.BranchName)'"
                if ($requiresDataverse) {
                    Write-Host "Dataverse URL: $($environment.Url)" -ForegroundColor DarkGray
                }
                else {
                    Write-Host "Power Platform environment ID: $($environment.PowerPlatformEnvironmentId)" -ForegroundColor DarkGray
                }
                Write-Host ''

                Invoke-WithErrorHandling `
                    -OperationName "Applying environment configuration for $($environment.ShortName)" `
                    -AllowSkip `
                    -ScriptBlock {
                        Set-GitHubEnvironmentConfiguration `
                            -EnvironmentConfiguration $environment `
                            -TenantId $TenantId `
                            -RepoOwner $RepoOwner `
                            -RepoName $RepoName `
                            -RepoFullName $RepoFullName `
                            -RepoOwnerId $RepoOwnerId `
                            -RepoId $RepoId `
                            -UseImmutableWifSubject $useImmutableWifSubject `
                            -RequiresDataverse $requiresDataverse `
                            -RuntimeValueRequirements $runtimeValueRequirements `
                            -PlaywrightAccounts $(if (Test-SetupPlaywrightEnvironmentSelected -Configuration $playwrightConfiguration -EnvironmentName $environment.ShortName) { $playwrightAccounts } else { @() }) `
                            -PlaywrightAuthentication (Get-SetupPlaywrightAuthentication -Configuration $playwrightConfiguration) `
                            -UseGitHubEnvironments $UseGitHubEnvironments `
                            -UseRepositoryVariablePrefix $UseRepositoryVariablePrefix `
                            -EnableApprovals:$EnableEnvironmentApprovals `
                            -RequiredReviewerIds $RequiredReviewerIds `
                            -EnvironmentValueSources $environmentValueSources `
                        -Suppressions $warningSuppressions `
                            -PublishBranch $publishBranch `
                            -PreserveProviderValues:$preserveProviderValues
                    } `
                    -StatusMessage "Applying configuration for environment '$($environment.ShortName)'..." `
                    -CaptureOutputInPanel | Out-Null
            }
        }
    }
}
