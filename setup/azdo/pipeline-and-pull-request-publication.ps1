function Update-AzDoEnvironmentAnalysisPipelineInWorkingTree {
    <#
    .SYNOPSIS
        Generates the scheduled and manually selectable read-only analysis pipeline.
    .DESCRIPTION
        Generates one stage per configured branch/environment pair. Scheduled
        runs include only environments opted in through
        scheduledAnalysisEnvironments; manual runs include only the selected pair.
        Selected secretVariables lists are preserved by branch and environment
        when setup regenerates the caller. No configured targets removes the caller.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$BranchDefinitions,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter(Mandatory)][string]$SharedRepositoryRef,
        [Parameter(Mandatory)][string]$BuildPipelineName,
        [Parameter(Mandatory)][bool]$UseAlm4DataverseExtension,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][System.Collections.IDictionary]$SecretVariablesByTarget = @{}
    )

    if (-not $PSCmdlet.ShouldProcess($RepoRoot, 'Update Azure DevOps environment analysis pipeline')) { return $false }

    function ConvertFrom-AzDoYamlScalar {
        param([Parameter(Mandatory)][string]$Value)

        $scalar = $Value.Trim()
        if ($scalar.Length -ge 2 -and $scalar[0] -eq "'" -and $scalar[$scalar.Length - 1] -eq "'") {
            return $scalar.Substring(1, $scalar.Length - 2).Replace("''", "'")
        }
        return $scalar.Trim("'", '"')
    }

    $analysisPath = Join-Path $RepoRoot 'pipelines\COMPARE.yml'
    $targets = [System.Collections.Generic.List[object]]::new()
    $targetIdSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($definition in @($BranchDefinitions)) {
        $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'BranchName')
        if ([string]::IsNullOrWhiteSpace($branchName)) { continue }
        foreach ($environment in @(Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'DeploymentEnvironments')) {
            $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
            if ([string]::IsNullOrWhiteSpace($environmentName)) { continue }
            if ($environmentName -notmatch '^[A-Za-z0-9._-]+$') {
                throw "Environment '$environmentName' contains characters that cannot be used for a deployment-pointer tag."
            }
            $key = "$branchName|$environmentName"
            if (@($targets | Where-Object { $_.Key -ieq $key }).Count -gt 0) { continue }
            $targetBaseId = (("$branchName`_$environmentName" -replace '[^A-Za-z0-9]+', '_').Trim('_'))
            if ([string]::IsNullOrWhiteSpace($targetBaseId)) { $targetBaseId = "target_$($targets.Count + 1)" }
            $targetId = Get-BoundedSetupIdentifier -Value $targetBaseId -MaxLength 56 -HashSource $key -Separator '_'
            $suffix = 2
            while (-not $targetIdSet.Add($targetId)) {
                $targetId = Get-BoundedSetupIdentifier -Value $targetBaseId -MaxLength 56 -HashSource $key -Disambiguator "_$suffix" -Separator '_'
                $suffix++
            }
            $targets.Add([pscustomobject]@{
                    BranchName      = $branchName
                    EnvironmentName = $environmentName
                    Key             = $key
                    TargetId        = $targetId
                    ScheduledAnalysisEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ScheduledAnalysisEnabled')
                })
        }
    }

    if ($targets.Count -eq 0) {
        if (Test-Path -LiteralPath $analysisPath) {
            Remove-Item -LiteralPath $analysisPath -Force
            Write-Host 'Removed COMPARE.yml because no deployment environments are configured.' -ForegroundColor Yellow
            return $true
        }
        return $false
    }

    $scheduledTargets = @($targets | Where-Object { $_.ScheduledAnalysisEnabled })
    if ($scheduledTargets.Count -gt 0 -and [string]::IsNullOrWhiteSpace($DefaultBranch)) {
        throw 'The repository default branch is required to schedule environment analysis.'
    }
    $directory = Split-Path -Parent $analysisPath
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }
    $sharedName = ([string]$SharedRepositoryName).Replace("'", "''")
    $sharedRef = (ConvertTo-AzDoRepositoryResourceRef -Ref $SharedRepositoryRef).Replace("'", "''")
    $buildName = ([string]$BuildPipelineName).Replace("'", "''")
    $defaultBranchYaml = ([string]$DefaultBranch).Replace("'", "''")
    $pipelineRunner = ConvertTo-Json -InputObject (Get-SetupEffectiveRunner -Provider azDO -Scope deployment -Configuration (Get-SetupActiveRunnerConfiguration)) -Depth 10 -Compress
    $templateVersion = Get-AlmSharedTemplateVersion
    $preservedSecretsByTarget = [System.Collections.Generic.Dictionary[string, string[]]]::new([System.StringComparer]::Ordinal)
    if (Test-Path -LiteralPath $analysisPath -PathType Leaf) {
        $existingLines = @(Get-Content -LiteralPath $analysisPath)
        for ($index = 0; $index -lt $existingLines.Count; $index++) {
            if ($existingLines[$index] -notmatch '^\s*-\s*template:\s*pipelines/templates/stages/analyze-environment\.yml@ALM4Dataverse\s*$') {
                continue
            }

            $branchName = ''
            $environmentName = ''
            $secretNames = [System.Collections.Generic.List[string]]::new()
            $readingSecrets = $false
            $index++
            while ($index -lt $existingLines.Count) {
                $parameterLine = $existingLines[$index]
                if ($parameterLine -match '^\s*$' -or $parameterLine -match '^\s*#') {
                    $index++
                    continue
                }
                if ($parameterLine -notmatch '^\s{6,}\S') { break }
                if ($parameterLine -match '^\s{8}targetBranch:\s*(.*?)\s*$') {
                    $branchName = ConvertFrom-AzDoYamlScalar -Value $Matches[1]
                    $readingSecrets = $false
                }
                elseif ($parameterLine -match '^\s{8}environmentName:\s*(.*?)\s*$') {
                    $environmentName = ConvertFrom-AzDoYamlScalar -Value $Matches[1]
                    $readingSecrets = $false
                }
                elseif ($parameterLine -match '^\s{8}secretVariables:\s*$') {
                    $readingSecrets = $true
                }
                elseif ($readingSecrets -and $parameterLine -match '^\s{10}-\s*(?<name>.*?)\s*$') {
                    $secretName = $Matches['name'].Trim("'", '"')
                    if ($secretName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
                        throw "Analysis secret variable name '$secretName' is not a valid environment variable name."
                    }
                    $secretNames.Add($secretName)
                }
                elseif ($parameterLine -match '^\s{8}\S') {
                    $readingSecrets = $false
                }
                $index++
            }
            if ($branchName -and $environmentName -and $secretNames.Count -gt 0) {
                $preservedSecretsByTarget["$branchName|$environmentName"] = @($secretNames.ToArray() | Select-Object -Unique)
            }
        }
    }
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('# Setup generates this file from alm-config.psd1: direct edits are not supported, except that per-target secretVariables lists are preserved.')
    $lines.Add('# Change deploymentEnvironments or scheduledAnalysisEnvironments, commit alm-config.psd1, and apply it again to regenerate.')
    $lines.Add('')
    $lines.Add('trigger: none')
    $lines.Add('pr: none')
    $lines.Add('')
    if ($scheduledTargets.Count -gt 0) {
        $lines.Add('schedules:')
        $lines.Add("  - cron: '17 3 * * *'")
        $lines.Add("    displayName: 'Daily environment comparison'")
        $lines.Add('    branches:')
        $lines.Add('      include:')
        $lines.Add("        - '$defaultBranchYaml'")
        $lines.Add('    always: true')
        $lines.Add('')
    }
    $lines.Add('parameters:')
    $lines.Add("  - name: analysisTarget")
    $lines.Add('    displayName: Branch and environment')
    $lines.Add('    type: string')
    $lines.Add("    default: '$($targets[0].Key.Replace("'", "''"))'")
    $lines.Add('    values:')
    foreach ($target in $targets) {
        $escapedKey = ([string]$target.Key).Replace("'", "''")
        $lines.Add("      - '$escapedKey'")
    }
    $lines.Add('')
    $lines.Add('resources:')
    $lines.Add('  repositories:')
    $lines.Add('    - repository: ALM4Dataverse')
    $lines.Add('      type: git')
    $lines.Add("      name: '$sharedName'")
    $lines.Add("      ref: '$sharedRef'")
    $lines.Add('')
    $lines.Add('stages:')
    foreach ($target in $targets) {
        $branchYaml = ([string]$target.BranchName).Replace("'", "''")
        $environmentYaml = ([string]$target.EnvironmentName).Replace("'", "''")
        $keyYaml = ([string]$target.Key).Replace("'", "''")
        $scheduledAnalysisEnabled = $target.ScheduledAnalysisEnabled.ToString().ToLowerInvariant()
        $lines.Add("  - `${{ if or(and(eq(variables['Build.Reason'], 'Schedule'), eq($scheduledAnalysisEnabled, true)), and(eq(variables['Build.Reason'], 'Manual'), eq(parameters.analysisTarget, '$keyYaml'))) }}:")
        $lines.Add('    - template: pipelines/templates/stages/analyze-environment.yml@ALM4Dataverse')
        $lines.Add('      parameters:')
        $lines.Add("        targetId: '$($target.TargetId)'")
        $lines.Add("        targetBranch: '$branchYaml'")
        $lines.Add("        environmentName: '$environmentYaml'")
        $lines.Add("        buildPipelineName: '$buildName'")
        $lines.Add("        useAlm4DataverseExtension: $($UseAlm4DataverseExtension.ToString().ToLowerInvariant())")
        $lines.Add("        requiresDataverse: $($RequiresDataverse.ToString().ToLowerInvariant())")
        $lines.Add("        sharedTemplateVersion: '$templateVersion'")
        $secretNames = [System.Collections.Generic.List[string]]::new()
        if ($preservedSecretsByTarget.ContainsKey([string]$target.Key)) {
            $secretNames.AddRange([string[]]$preservedSecretsByTarget[[string]$target.Key])
        }
        if ($SecretVariablesByTarget.Contains([string]$target.Key)) {
            $secretNames.AddRange([string[]]@($SecretVariablesByTarget[[string]$target.Key]))
        }
        $uniqueSecretNames = @($secretNames | Sort-Object -Unique)
        if ($uniqueSecretNames.Count -gt 0) {
            $lines.Add('        secretVariables:')
            foreach ($secretName in $uniqueSecretNames) {
                if ($secretName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
                    throw "Secret variable name '$secretName' cannot be exposed to an Azure DevOps analysis pipeline."
                }
                $lines.Add("          - '$secretName'")
            }
        }
        $lines.Add("        runner: $pipelineRunner")
    }
    $content = ($lines -join [Environment]::NewLine) + [Environment]::NewLine
    $oldContent = if (Test-Path -LiteralPath $analysisPath -PathType Leaf) { Get-Content -LiteralPath $analysisPath -Raw } else { '' }
    if ($oldContent -ceq $content) {
        Write-Host 'COMPARE.yml already matches the configured deployment environments.' -ForegroundColor Green
        return $false
    }
    $written = Set-SetupGeneratedTextFile -Path $analysisPath -Content $content
    if ($written) {
        Write-Host 'COMPARE.yml updated in the working tree.' -ForegroundColor Green
    }
    else {
        Write-Host 'COMPARE.yml already matches the configured deployment environments.' -ForegroundColor Green
    }
    return $written
}

function Update-DeployPipelineInWorkingTree {
    <#
    .SYNOPSIS
    Writes or updates DEPLOY-{branch}.yml with the selected environment sequence.
    .NOTES
    An empty target list removes the branch DEPLOY file. A missing file is created
    from the shared-repository scaffold first. Nonempty targets regenerate the
    deployment entries; the line scanner recognizes the exact template and six-space
    parameter layout, not arbitrary YAML. Preserves other lines and appends entries
    in promotion order. Parameters other than environmentName,
    useAlm4DataverseExtension and sharedTemplateVersion (for example secretVariables
    or timeoutInMinutes), including their nested lines, are carried over to the
    regenerated entry for the same environment name; entries for removed
    environments are dropped. The generated file starts with a notice that direct
    edits are unsupported, points at alm-config.psd1 plus setup, and passes the
    current shared template version.
    Returns whether content changed (false under WhatIf).
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$Environments,
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter()][string]$SharedRepositoryRef = 'main',
        [Parameter()][bool]$UseAlm4DataverseExtension = $true,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][string]$BuildPipelineName = 'BUILD',
        [Parameter()][System.Collections.IDictionary]$SecretVariablesByEnvironment = @{},
        [Parameter()][switch]$PreserveBuildPipelineSource
    )

    if (-not $PSCmdlet.ShouldProcess($RepoRoot, 'Update Azure DevOps DEPLOY pipeline')) { return $false }

    $deployYamlName = "DEPLOY-$Branch.yml"
    $deployYamlPath = Join-Path $RepoRoot "pipelines\$deployYamlName"

    if (-not $Environments -or $Environments.Count -eq 0) {
        if (Test-Path -LiteralPath $deployYamlPath) {
            Remove-Item -LiteralPath $deployYamlPath -Force
            Write-Host "$deployYamlName removed because branch '$Branch' has no deployment environments configured." -ForegroundColor Yellow
            return $true
        }

        Write-Host "$deployYamlName is not required because branch '$Branch' has no deployment environments configured." -ForegroundColor Yellow
        return $false
    }

    $escapedSharedRepositoryName = ([string]$SharedRepositoryName).Replace("'", "''")
    $escapedSharedRepositoryRef = (ConvertTo-AzDoRepositoryResourceRef -Ref $SharedRepositoryRef).Replace("'", "''")
    $escapedBuildPipelineName = ([string]$BuildPipelineName).Replace("'", "''")
    $templateVersion = Get-AlmSharedTemplateVersion
    $runnerJson = ConvertTo-Json -InputObject (Get-SetupEffectiveRunner -Provider azDO -Scope deployment -Configuration (Get-SetupActiveRunnerConfiguration)) -Depth 10 -Compress
    if (-not (Test-Path -LiteralPath $deployYamlPath)) {
        $deployDirectory = Split-Path -Parent $deployYamlPath
        if (-not (Test-Path -LiteralPath $deployDirectory)) {
            New-Item -ItemType Directory -Path $deployDirectory -Force | Out-Null
        }

        $deployScaffold = @"
# Setup generates this file from alm-config.psd1: direct edits are not supported.
# Change alm-config.psd1, commit it, and apply it again (the APPLY-CONFIG pipeline
# or setup-azdo.ps1 -ApplyConfig) to regenerate this pipeline.

trigger: none # Triggered by build completion or manually

resources:
  pipelines:
    - pipeline: build
      source: '$escapedBuildPipelineName'
      trigger:
        branches:
          include:
          - $Branch
  repositories:
    - repository: ALM4Dataverse
      type: git
      name: $SharedRepositoryName
      ref: '$escapedSharedRepositoryRef'


name: 'Deploy `$(resources.pipeline.build.runName)'
appendCommitMessageToRunName: false

stages:
  # Deployment entries are generated by setup from alm-config.psd1.
"@
        [void](Set-SetupGeneratedTextFile -Path $deployYamlPath -Content $deployScaffold)
    }

    $originalContent = Get-Content -LiteralPath $deployYamlPath -Raw
    # An existing caller can predate a shared repository rename or ref change.
    # Rewrite its ALM4Dataverse resource block so ApplyConfig updates the source
    # along with BUILD, EXPORT and IMPORT callers.
    $sharedRepositoryPattern = '(?m)^(?<prefix>[ \t]*- repository:[ \t]*ALM4Dataverse[ \t]*\r?\n[ \t]*type:[ \t]*git[ \t]*\r?\n[ \t]*name:[ \t]*)[^\r\n]+(?<middle>\r?\n[ \t]*ref:[ \t]*)[^\r\n]+(?<suffix>[ \t]*)(?=\r?$)'
    $updatedContent = [regex]::Replace($originalContent, $sharedRepositoryPattern, {
        param($match)
        $match.Groups['prefix'].Value + $escapedSharedRepositoryName +
            $match.Groups['middle'].Value + "'$escapedSharedRepositoryRef'" +
            $match.Groups['suffix'].Value
    })
    if ($updatedContent -cne $originalContent) {
        [void](Set-SetupGeneratedTextFile -Path $deployYamlPath -Content $updatedContent)
        $originalContent = $updatedContent
    }

    # Pipeline resource triggers resolve BUILD by name. New callers use the
    # repository-qualified pipeline name; ApplyConfig preserves an existing reference
    # because it does not rename pipeline definitions.
    if (-not $PreserveBuildPipelineSource) {
        $sourcePattern = '(?m)^(\s*source:\s*)([''"]?)[^''"\r\n]+\2(\s*)$'
        $updatedContent = [regex]::Replace($originalContent, $sourcePattern, { param($match) $match.Groups[1].Value + "'" + $escapedBuildPipelineName + "'" + $match.Groups[3].Value })
        if ($updatedContent -cne $originalContent) {
            [void](Set-SetupGeneratedTextFile -Path $deployYamlPath -Content $updatedContent)
        }
    }

    $contentLines = Get-Content -LiteralPath $deployYamlPath
    $cleanedContent = @()
    $preservedParameterLines = @{}
    $preservedSecretVariables = @{}
    $i = 0
    while ($i -lt $contentLines.Count) {
        $line = $contentLines[$i]
        if ($line.Trim() -eq '- template: pipelines/templates/stages/deploy-environment.yml@ALM4Dataverse') {
            $i++
            if ($i -lt $contentLines.Count -and $contentLines[$i].Trim() -eq 'parameters:') {
                $i++
                $existingEnvironmentName = $null
                $extraLines = [System.Collections.Generic.List[string]]::new()
                $secretNames = [System.Collections.Generic.List[string]]::new()
                $inExtraParameter = $false
                $inSecretVariables = $false
                # Deeper lines belong to the preceding parameter, such as list items.
                while ($i -lt $contentLines.Count -and $contentLines[$i] -match '^\s{6,}\S') {
                    $parameterLine = $contentLines[$i]
                    if ($parameterLine -match '^\s{6}environmentName:\s*(.*?)\s*$') {
                        $existingEnvironmentName = $Matches[1].Trim("'", '"')
                        $inExtraParameter = $false
                        $inSecretVariables = $false
                    }
                    elseif ($parameterLine -match '^\s{6}(useAlm4DataverseExtension|requiresDataverse):') {
                        $inExtraParameter = $false
                        $inSecretVariables = $false
                    }
                    elseif ($parameterLine -match '^\s{6}(runner|sharedTemplateVersion):') {
                        $inExtraParameter = $false
                        $inSecretVariables = $false
                    }
                    elseif ($parameterLine -match '^\s{6}secretVariables:\s*$') {
                        $inExtraParameter = $false
                        $inSecretVariables = $true
                    }
                    elseif ($inSecretVariables -and $parameterLine -match '^\s{8,}-\s*[''"]?(?<name>[A-Za-z_][A-Za-z0-9_]*)[''"]?\s*$') {
                        $secretNames.Add($Matches['name'])
                    }
                    elseif ($parameterLine -match '^\s{6}\S') {
                        $inExtraParameter = $true
                        $inSecretVariables = $false
                        $extraLines.Add($parameterLine)
                    }
                    elseif ($inExtraParameter) {
                        $extraLines.Add($parameterLine)
                    }
                    $i++
                }
                if (-not [string]::IsNullOrWhiteSpace($existingEnvironmentName) -and $extraLines.Count -gt 0) {
                    $preservedParameterLines[$existingEnvironmentName] = @($extraLines)
                }
                if (-not [string]::IsNullOrWhiteSpace($existingEnvironmentName) -and $secretNames.Count -gt 0) {
                    $preservedSecretVariables[$existingEnvironmentName] = @($secretNames.ToArray() | Select-Object -Unique)
                }
            }
        }
        else {
            $cleanedContent += $line
            $i++
        }
    }

    $newStages = "`n"
    foreach ($env in $Environments) {
        $newStages += "  - template: pipelines/templates/stages/deploy-environment.yml@ALM4Dataverse`n"
        $newStages += "    parameters:`n"
        $newStages += "      environmentName: $($env.ShortName)`n"
        $newStages += "      useAlm4DataverseExtension: $($UseAlm4DataverseExtension.ToString().ToLowerInvariant())`n"
        $newStages += "      requiresDataverse: $($RequiresDataverse.ToString().ToLowerInvariant())`n"
        $newStages += "      runner: $runnerJson`n"
        $newStages += "      sharedTemplateVersion: '$templateVersion'`n"
        $secretNames = [System.Collections.Generic.List[string]]::new()
        if ($preservedSecretVariables.ContainsKey([string]$env.ShortName)) {
            $secretNames.AddRange([string[]]$preservedSecretVariables[[string]$env.ShortName])
        }
        if ($SecretVariablesByEnvironment.Contains([string]$env.ShortName)) {
            $secretNames.AddRange([string[]]@($SecretVariablesByEnvironment[[string]$env.ShortName]))
        }
        $uniqueSecretNames = @($secretNames | Sort-Object -Unique)
        if ($uniqueSecretNames.Count -gt 0) {
            $newStages += "      secretVariables:`n"
            foreach ($secretName in $uniqueSecretNames) {
                if ($secretName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
                    throw "Secret variable name '$secretName' cannot be exposed to an Azure DevOps deployment pipeline."
                }
                $newStages += "        - '$secretName'`n"
            }
        }
        if ($preservedParameterLines.ContainsKey([string]$env.ShortName)) {
            foreach ($preservedLine in $preservedParameterLines[[string]$env.ShortName]) {
                $newStages += "$preservedLine`n"
            }
        }
    }

    $updatedContent = (($cleanedContent -join [Environment]::NewLine).TrimEnd() + $newStages).TrimEnd() + [Environment]::NewLine
    if ($updatedContent -eq $originalContent) {
        Write-Host "$deployYamlName already matches the selected deployment environments." -ForegroundColor Green
        return $false
    }

    $written = Set-SetupGeneratedTextFile -Path $deployYamlPath -Content $updatedContent
    if ($written) {
        Write-Host "$deployYamlName updated in the working tree." -ForegroundColor Green
    }
    else {
        Write-Host "$deployYamlName already matches the selected deployment environments." -ForegroundColor Green
    }
    return $written
}

function New-AzDoPullRequest {
    # SourceBranch/TargetBranch are short names: refs/heads/ is added to the REST payload.
    # Return the API response, or nothing if ShouldProcess declines; API failures propagate.
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][string]$RepositoryId,
        [Parameter(Mandatory)][string]$SourceBranch,
        [Parameter(Mandatory)][string]$TargetBranch,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][string]$Description
    )

    if (-not $PSCmdlet.ShouldProcess($RepositoryId, 'Create Azure DevOps pull request')) { return }

    $body = @{
        sourceRefName = "refs/heads/$SourceBranch"
        targetRefName = "refs/heads/$TargetBranch"
        title         = $Title
        description   = $Description
    }

    return Invoke-VSTeamRequest -Method POST -Resource "git/repositories/$RepositoryId/pullrequests" -Body ($body | ConvertTo-Json -Depth 10) -ContentType 'application/json' -Version '7.1'
}

function Publish-AzDoRepoChange {
    <#
    .SYNOPSIS
    Stages all clone changes, commits/pushes the planned branch and optionally creates a pull request.
    .OUTPUTS
    System.Management.Automation.PSCustomObject. HasChanges, BranchName, TargetBranch,
    PullRequestUrl and Mode. Native Git output can also appear on the success stream.
    .NOTES
    Assumes the planned branch is already checked out. Even a clean index is pushed
    to ensure the branch exists, but no PR is created for that no-change path.
    Writes clone-local author config; location/error preference are restored on failure.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][object]$PublishPlan,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][object]$Repository
    )

    Push-Location $RepoRoot
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        Assert-SetupUploadedRepositoryFilesPublishable -RepositoryRoot $RepoRoot
        & git add -A
        if ($LASTEXITCODE -ne 0) {
            throw 'Git add failed.'
        }

        & git diff --cached --quiet
        $hasChanges = ($LASTEXITCODE -ne 0)
        if (-not $hasChanges) {
            Write-Host "No content changes detected, but ensuring branch '$($PublishPlan.BranchName)' exists on origin..." -ForegroundColor Yellow
            & git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" push -u origin $PublishPlan.BranchName 2>&1
            if ($LASTEXITCODE -ne 0) {
                throw 'Git push failed.'
            }

            Write-Host 'No changes to commit; main repo already contains the required files.' -ForegroundColor Green
            return [pscustomobject]@{
                HasChanges     = $false
                BranchName     = $PublishPlan.BranchName
                TargetBranch   = $PublishPlan.TargetBranch
                PullRequestUrl = $null
                Mode           = $PublishPlan.Mode
            }
        }

        & git config user.name 'ALM4Dataverse Setup' 2>$null
        & git config user.email 'setup@alm4dataverse.local' 2>$null

        & git commit -m $PublishPlan.CommitMessage 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw 'Git commit failed.'
        }

        Write-Host "Pushing to origin/$($PublishPlan.BranchName)..." -ForegroundColor Yellow
        & git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" push -u origin $PublishPlan.BranchName 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw 'Git push failed.'
        }

        $pullRequestUrl = $null
        if ($PublishPlan.Mode -eq 'PullRequest') {
            Write-Host "Creating pull request into '$($PublishPlan.TargetBranch)'..." -ForegroundColor Yellow
            try {
                $pullRequest = New-AzDoPullRequest `
                    -RepositoryId $Repository.Id `
                    -SourceBranch $PublishPlan.BranchName `
                    -TargetBranch $PublishPlan.TargetBranch `
                    -Title $PublishPlan.PullRequestTitle `
                    -Description $PublishPlan.PullRequestDescription
            }
            catch {
                # Pipelines set APPLY_CONFIG_ARTIFACT_DIR. Keep the pushed branch as the
                # source of truth and hand the changed files to the user as an artifact.
                $pullRequestError = $_.Exception.Message
                if ([string]::IsNullOrWhiteSpace($env:APPLY_CONFIG_ARTIFACT_DIR)) {
                    throw
                }

                $committedPaths = @(& git diff-tree --root --no-commit-id --name-only -r --diff-filter=d HEAD)
                $artifactDirectory = Copy-ApplyConfigArtifactFile -RepoRoot $RepoRoot -RelativePaths $committedPaths
                throw "Pull request creation failed: $pullRequestError The changes were pushed to '$($PublishPlan.BranchName)'. Open a pull request from that branch into '$($PublishPlan.TargetBranch)', or apply the changed files from the 'apply-config-files' artifact ($artifactDirectory) and commit them."
            }

            if ($pullRequest) {
                $webLinks = Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $pullRequest -PropertyName '_links') -PropertyName 'web'
                $pullRequestUrl = [string](Get-OptionalObjectPropertyValue -InputObject $webLinks -PropertyName 'href')
                if ([string]::IsNullOrWhiteSpace($pullRequestUrl)) {
                    $pullRequestUrl = [string](Get-OptionalObjectPropertyValue -InputObject $pullRequest -PropertyName 'url')
                }
            }
        }

        Write-Host 'Main repository updated successfully.' -ForegroundColor Green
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

function Invoke-AzDoSetupArtifactGeneration {
    <#
    .SYNOPSIS
    Generates configuration and pipeline YAML for one Azure DevOps setup publication.
    .DESCRIPTION
    Shared by publication and preview so both paths use the same generators. This
    function only writes files below RepoRoot; it does not contact Azure DevOps.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'MainRepo', Justification = 'The caller identity is part of the generation contract even though the current generators read it only through CopyRoot.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][object]$MainRepo,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter(Mandatory)][string]$SharedRepositoryRef,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter()][AllowEmptyString()][string]$DefaultBranch = '',
        [Parameter(Mandatory)][bool]$UseAlm4DataverseExtension,
        [Parameter()][bool]$RequiresDataverse = $true,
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
        [Parameter()][switch]$PreserveDeployBuildPipelineSource
    )

    $script:SetupRunnerConfiguration = if ($SetupSettings -and $SetupSettings.Contains('runner')) {
        Get-SetupRunnerConfiguration -Configuration @{ runner = $SetupSettings.runner }
    }
    else {
        @{}
    }

    Sync-CopyToYourRepoIntoGitRepo `
        -SourceRoot $CopyRoot `
        -TargetRoot $RepoRoot `
        -SharedRepositoryName $SharedRepositoryName `
        -SharedRepositoryRef $SharedRepositoryRef | Out-Null

    if ($BranchStates.Count -gt 0 -and $SetupSettings -and $SetupSettings.Contains('environmentValueSources')) {
        [void](Write-SetupEnvironmentVariablesFiles `
                -RepositoryRoot $RepoRoot `
                -BranchStates $BranchStates `
                -Sources $SetupSettings['environmentValueSources'] `
                -PublishBranch $Branch `
                -Suppressions @($SetupSettings['warningSuppressions']))
    }

    $runtimeSecretVariablesByEnvironment = @{}
    $runtimeSecretVariablesByTarget = @{}
    $deployBranchDefinitions = @($DeployWorkflowBranchDefinitions)
    if ($deployBranchDefinitions.Count -eq 0) {
        $deployBranchDefinitions = @([pscustomobject]@{
                BranchName             = $Branch
                DeploymentEnvironments = @($DeploymentEnvironments)
            })
    }
    foreach ($definition in $deployBranchDefinitions) {
        $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'BranchName')
        foreach ($environment in @(Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'DeploymentEnvironments')) {
            $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
            if ([string]::IsNullOrWhiteSpace($environmentName)) {
                continue
            }
            $runtimeSecretVariablesByEnvironment[$environmentName] = @($DataverseRuntimeSecretNames)
            if (-not [string]::IsNullOrWhiteSpace($branchName)) {
                $runtimeSecretVariablesByTarget["$branchName|$environmentName"] = @($DataverseRuntimeSecretNames)
            }
        }
    }

    Update-AlmConfigInWorkingTree `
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

    Update-AzDoBuildPipelineInWorkingTree `
        -RepoRoot $RepoRoot `
        -SharedRepositoryName $SharedRepositoryName `
        -SharedRepositoryRef $SharedRepositoryRef `
        -BuildEnvironmentName $(if ($BuildValidationEnabled) { $BuildValidationEnvironmentName } else { '' }) `
        -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
        -RequiresDataverse $RequiresDataverse `
        -BuildValidationEnvironments $BuildValidationEnvironments `
        -DataverseRuntimeSecretNames $DataverseRuntimeSecretNames | Out-Null

    Update-AzDoExportPipelineInWorkingTree `
        -RepoRoot $RepoRoot `
        -SharedRepositoryName $SharedRepositoryName `
        -SharedRepositoryRef $SharedRepositoryRef `
        -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
        -RequiresDataverse $RequiresDataverse `
        -DataverseRuntimeSecretNames $DataverseRuntimeSecretNames | Out-Null

    Update-AzDoImportPipelineInWorkingTree `
        -RepoRoot $RepoRoot `
        -SharedRepositoryName $SharedRepositoryName `
        -SharedRepositoryRef $SharedRepositoryRef `
        -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
        -RequiresDataverse $RequiresDataverse `
        -DataverseRuntimeSecretNames $DataverseRuntimeSecretNames | Out-Null

    Update-AzDoTestPipelineInWorkingTree `
        -RepoRoot $RepoRoot `
        -SharedRepositoryName $SharedRepositoryName `
        -SharedRepositoryRef $SharedRepositoryRef `
        -Playwright $Playwright `
        -DefaultBranch $DefaultBranch | Out-Null

    foreach ($deployDefinition in $deployBranchDefinitions) {
        Update-DeployPipelineInWorkingTree `
            -Environments @($deployDefinition.DeploymentEnvironments) `
            -RepoRoot $RepoRoot `
            -Branch ([string]$deployDefinition.BranchName) `
            -SharedRepositoryName $SharedRepositoryName `
            -SharedRepositoryRef $SharedRepositoryRef `
            -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
            -RequiresDataverse $RequiresDataverse `
            -BuildPipelineName (Get-AzDoPipelineDefinitionName -RepositoryName ([string](Get-OptionalObjectPropertyValue -InputObject $MainRepo -PropertyName 'Name')) -PipelineName 'BUILD') `
            -SecretVariablesByEnvironment $runtimeSecretVariablesByEnvironment `
            -PreserveBuildPipelineSource:$PreserveDeployBuildPipelineSource | Out-Null
    }

    $analysisDefaultBranch = $DefaultBranch
    if ([string]::IsNullOrWhiteSpace($analysisDefaultBranch)) {
        $defaultBranchRef = [string](Get-OptionalObjectPropertyValue -InputObject $MainRepo -PropertyName 'defaultBranch')
        if (-not [string]::IsNullOrWhiteSpace($defaultBranchRef)) {
            $analysisDefaultBranch = ConvertFrom-GitRefToBranchName -Ref $defaultBranchRef
        }
        else {
            $analysisDefaultBranch = $Branch
        }
    }
    Update-AzDoEnvironmentAnalysisPipelineInWorkingTree `
        -RepoRoot $RepoRoot `
        -BranchDefinitions $deployBranchDefinitions `
        -DefaultBranch $analysisDefaultBranch `
        -SharedRepositoryName $SharedRepositoryName `
        -SharedRepositoryRef $SharedRepositoryRef `
        -BuildPipelineName (Get-AzDoPipelineDefinitionName -RepositoryName ([string](Get-OptionalObjectPropertyValue -InputObject $MainRepo -PropertyName 'Name')) -PipelineName 'BUILD') `
        -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
        -RequiresDataverse $RequiresDataverse `
        -SecretVariablesByTarget $runtimeSecretVariablesByTarget | Out-Null
}

function Publish-AzDoBranchSetupChange {
    <#
    .SYNOPSIS
    Rebuilds one branch's setup files in the disposable clone and publishes its plan.
    .NOTES
    Destructively resets tracked changes and cleans untracked files before switching
    branches; RepoRoot must not be a user's working checkout. Existing target history
    wins, then default-branch history, then an orphan/available HEAD path.
    PR mode first creates a missing target branch (with an empty commit if needed)
    so Azure DevOps has a target. Null Solutions preserves that branch's list.
    Direct commits to a non-default branch also seed a missing default branch with
    the same commit so its generated pipeline callers exist before definitions are
    created. Returns the publication result; failures do not roll back prior remote
    pushes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$ConfiguredBranch,
        [Parameter(Mandatory)][object]$PublishPlan,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][object]$Repository,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter()][string]$SharedRepositoryRef = 'main',
        [Parameter(Mandatory)][bool]$UseAlm4DataverseExtension,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][AllowNull()][array]$Solutions,
        [Parameter()][AllowNull()][array]$Data,
        [Parameter()][AllowNull()]$DataJobSettings,
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter()][AllowNull()][AllowEmptyCollection()][array]$ClassicPowerPagesSites,
        [Parameter()][array]$DeploymentEnvironments,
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
        [Parameter()][switch]$PreserveDeployBuildPipelineSource
    )

    Push-Location $RepoRoot
    $previousErrorActionPreference = $ErrorActionPreference
    $sourcePreservationRoot = $null
    try {
        $ErrorActionPreference = 'Continue'
        & git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" fetch origin '+refs/heads/*:refs/remotes/origin/*' --prune 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw 'Failed to refresh remote branches before publishing.'
        }

        # Snapshot mapped source folders before resetting so edits to tracked files
        # survive too, not only files added while setup was running.
        $sourcePreservationRoot = Save-SetupConfiguredSourcePath -RepositoryRoot $RepoRoot -Solutions @($Solutions) -ClassicPowerPagesSites @(Get-SetupClassicPowerPagesSiteForPreservation -RepositoryRoot $RepoRoot -Site $ClassicPowerPagesSites)
        & git reset --hard HEAD 2>&1 | Out-Null
        & git clean -fd 2>&1 | Out-Null
        Restore-SetupConfiguredSourcePath -RepositoryRoot $RepoRoot -PreservationRoot $sourcePreservationRoot

        & git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" -c credential.interactive=never ls-remote --exit-code --heads origin $ConfiguredBranch 2>&1 | Out-Null
        $targetBranchExistsOnOrigin = ($LASTEXITCODE -eq 0)

        & git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" -c credential.interactive=never ls-remote --exit-code --heads origin $DefaultBranch 2>&1 | Out-Null
        $defaultBranchExistsOnOrigin = ($LASTEXITCODE -eq 0)

        $publishBranchExistsOnOrigin = $false
        if ($PublishPlan.Mode -eq 'PullRequest') {
            & git show-ref --verify --quiet "refs/remotes/origin/$($PublishPlan.BranchName)" 2>$null
            $publishBranchExistsOnOrigin = ($LASTEXITCODE -eq 0)
        }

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

            & git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" push -u origin $ConfiguredBranch 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to push target branch '$ConfiguredBranch' to origin."
            }

            $targetBranchExistsOnOrigin = $true
            $seedRef = $ConfiguredBranch
        }

        & git rev-parse --verify HEAD 2>&1 | Out-Null
        $hasLocalHeadCommit = ($LASTEXITCODE -eq 0)

        if ($PublishPlan.Mode -eq 'PullRequest') {
            # A prior Apply can push this branch before a later step fails; continue it rather than resetting its history.
            $workingBaseRef = if ($publishBranchExistsOnOrigin) {
                "origin/$($PublishPlan.BranchName)"
            }
            elseif ($targetBranchExistsOnOrigin) {
                "origin/$ConfiguredBranch"
            }
            elseif ($seedRef) {
                $seedRef
            }
            else {
                'HEAD'
            }
            & git checkout -B $PublishPlan.BranchName $workingBaseRef 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to create or switch to working branch '$($PublishPlan.BranchName)'."
            }
        }
        else {
            $directBaseRef = if ($targetBranchExistsOnOrigin) { "origin/$ConfiguredBranch" } elseif ($seedRef) { $seedRef } elseif ($hasLocalHeadCommit) { 'HEAD' } else { $null }
            if ($directBaseRef) {
                $checkoutOutput = @(& git checkout -B $ConfiguredBranch $directBaseRef 2>&1)
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to create or switch to target branch '$ConfiguredBranch' from '$directBaseRef': $($checkoutOutput -join ' ')"
                }
            }
            else {
                $checkoutOutput = @(& git checkout --orphan $ConfiguredBranch 2>&1)
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to create orphan target branch '$ConfiguredBranch': $($checkoutOutput -join ' ')"
                }
            }
        }

        Invoke-AzDoSetupArtifactGeneration `
            -RepoRoot $RepoRoot `
            -CopyRoot $CopyRoot `
            -MainRepo $Repository `
            -SharedRepositoryName $SharedRepositoryName `
            -SharedRepositoryRef $SharedRepositoryRef `
            -Branch $ConfiguredBranch `
            -DefaultBranch $DefaultBranch `
            -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
            -RequiresDataverse $RequiresDataverse `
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
            -PreserveDeployBuildPipelineSource:$PreserveDeployBuildPipelineSource

        $publishResult = Publish-AzDoRepoChange -RepoRoot $RepoRoot -PublishPlan $PublishPlan -AccessToken $AccessToken -Repository $Repository

        # A newly created repository has no default branch until something is pushed.
        # Seed it with this first direct-commit publication so main's generated
        # callers exist before setup creates pipeline definitions for that branch;
        # otherwise Azure DevOps cannot register their pipeline completion triggers.
        if (
            $PublishPlan.Mode -ne 'PullRequest' -and
            $ConfiguredBranch -ine $DefaultBranch -and
            -not $defaultBranchExistsOnOrigin
        ) {
            Write-Host "Initializing default branch '$DefaultBranch' from the published commit..." -ForegroundColor Yellow
            & git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" push origin "HEAD:refs/heads/$DefaultBranch" 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to initialize default branch '$DefaultBranch' from the published commit."
            }
        }

        return $publishResult
    }
    finally {
        Remove-SetupConfiguredSourcePreservation -PreservationRoot $sourcePreservationRoot
        $ErrorActionPreference = $previousErrorActionPreference
        Pop-Location
    }
}

function Get-AzDoPublishSummaryText {
    # Count content-changing results only; no-change pushes are intentionally not
    # described as updates, and PullRequest mode does not guarantee a returned PR URL.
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
