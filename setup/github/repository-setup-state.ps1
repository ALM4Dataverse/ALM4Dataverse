function Get-GitHubRepoList {
    <#
    .SYNOPSIS
        Returns up to 100 repositories accessible to the authenticated GitHub account.
    .DESCRIPTION
        Includes repositories owned by the account, shared by its organizations, or
        accessible through collaborator access. Maps the REST response to
        nameWithOwner, name, owner and defaultBranchRef metadata. Does not request or
        validate write permissions. API failures throw.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param()

    $repos = Invoke-GhApi -Endpoint 'user/repos?affiliation=owner,collaborator,organization_member&sort=updated&per_page=100'
    if (-not $repos) {
        return @()
    }

    return @(
        foreach ($repo in @($repos)) {
            [pscustomobject]@{
                nameWithOwner = [string]$repo.full_name
                name          = [string]$repo.name
                owner         = $repo.owner
                defaultBranchRef = if ($repo.default_branch) {
                    [pscustomobject]@{ name = [string]$repo.default_branch }
                }
                else {
                    $null
                }
            }
        }
    )
}

function Invoke-GitHubCloneBaseBranchCheckout {
    <#
    .SYNOPSIS
        Checks out the selected repository's base branch in a clone.
    .DESCRIPTION
        Tries the local branch, then the fetched remote branch. When neither exists
        and the repository has no commit, points HEAD at an unborn branch with the
        requested name so setup can publish the repository's initial files. Other
        checkout failures throw.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$DefaultBranch
    )

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $checkoutOutput = @(& git -C $RepoRoot checkout -f $DefaultBranch 2>&1)
        $checkoutExitCode = $LASTEXITCODE

        if ($checkoutExitCode -ne 0) {
            $checkoutOutput = @(& git -C $RepoRoot checkout -B $DefaultBranch "origin/$DefaultBranch" 2>&1)
            $checkoutExitCode = $LASTEXITCODE
        }

        if ($checkoutExitCode -ne 0) {
            [void](& git -C $RepoRoot rev-parse --verify HEAD 2>&1)
            $headExitCode = $LASTEXITCODE

            if ($headExitCode -ne 0) {
                $checkoutOutput = @(& git -C $RepoRoot symbolic-ref HEAD "refs/heads/$DefaultBranch" 2>&1)
                $checkoutExitCode = $LASTEXITCODE
            }
        }
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    if ($checkoutExitCode -ne 0) {
        $checkoutErrorDetails = @($checkoutOutput | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $checkoutErrorMessage = if ($checkoutErrorDetails.Count -gt 0) { $checkoutErrorDetails[-1] } else { "Exit code: $checkoutExitCode" }
        throw "Failed to check out repository base branch '$DefaultBranch'. $checkoutErrorMessage"
    }
}

function Get-GitHubRepo {
    <#
    .SYNOPSIS
        Returns repository details for a single GitHub repository.
    .DESCRIPTION
        Returns gh's nameWithOwner, name, owner and defaultBranchRef JSON object.
        Missing or inaccessible repositories cause a terminating CLI error.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo
    )

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $result = @(& gh repo view "$Owner/$Repo" --json nameWithOwner,name,owner,defaultBranchRef 2>&1)
        $viewExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    if ($viewExitCode -ne 0) {
        throw "Failed to get repository '$Owner/$Repo': $($result -join "`n")"
    }
    return (@($result) -join [Environment]::NewLine) | ConvertFrom-Json
}

function Wait-GitHubRepositoryReady {
    <#
    .SYNOPSIS
        Waits until a newly created or forked GitHub repository is visible through gh.
    .DESCRIPTION
        GitHub fork and repository creation can return before the new repository is
        readable through the API used by gh repo view. Polls Get-GitHubRepo a bounded
        number of times and returns its repository details when visible. Throws after
        the final attempt with the last lookup error so callers can tell the user the
        repository may already exist.
    .PARAMETER Owner
        Repository owner login or organization.
    .PARAMETER Repo
        Repository name.
    .PARAMETER Attempts
        Maximum number of lookups, defaulting to the same 15 attempts as the CLI create flow.
    .PARAMETER DelaySeconds
        Delay between failed lookups.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo,
        [Parameter()][ValidateRange(1, 100)][int]$Attempts = 15,
        [Parameter()][ValidateRange(0, 60)][int]$DelaySeconds = 2
    )

    $lastError = $null
    for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
        try {
            return Get-GitHubRepo -Owner $Owner -Repo $Repo
        }
        catch {
            $lastError = $_
            if ($attempt -lt $Attempts -and $DelaySeconds -gt 0) {
                Start-Sleep -Seconds $DelaySeconds
            }
        }
    }
    throw "GitHub did not report repository '$Owner/$Repo' as ready after $Attempts attempts: $($lastError.Exception.Message)"
}

function Get-GitHubRepositoryIdentity {
    <#
    .SYNOPSIS
        Returns the repository IDs and OIDC subject format used by GitHub.
    .DESCRIPTION
        Requires numeric owner/repository IDs and an explicit use_immutable_subject
        setting; missing metadata throws rather than guessing an Entra trust subject.
        AllowUnavailableOidcSettings reports that setting as null instead of throwing
        when the token cannot read it, which is how workflow installation tokens
        behave; callers must then leave the repository setting unchanged.
        Returns IDs as Int64, OidcSettingsAvailable, and the original OidcCustomization
        for later updates.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo,
        [Parameter()][switch]$AllowUnavailableOidcSettings
    )

    $repository = Invoke-GhApi -Endpoint "repos/$Owner/$Repo"
    if (-not $repository) {
        throw "Could not retrieve repository metadata for '$Owner/$Repo'."
    }

    $repositoryPropertyNames = @($repository.PSObject.Properties.Name)
    $ownerObject = if ($repositoryPropertyNames -contains 'owner') { $repository.owner } else { $null }
    $ownerPropertyNames = if ($ownerObject) { @($ownerObject.PSObject.Properties.Name) } else { @() }
    $ownerId = if ($ownerPropertyNames -contains 'id') { [string]$ownerObject.id } else { $null }
    $repositoryId = if ($repositoryPropertyNames -contains 'id') { [string]$repository.id } else { $null }

    if ([string]::IsNullOrWhiteSpace($ownerId) -or $ownerId -notmatch '^\d+$') {
        throw "GitHub did not return a numeric owner ID for repository '$Owner/$Repo'."
    }
    if ([string]::IsNullOrWhiteSpace($repositoryId) -or $repositoryId -notmatch '^\d+$') {
        throw "GitHub did not return a numeric repository ID for '$Owner/$Repo'."
    }

    # Existing repositories remain on the legacy subject format unless they opt in.
    # Read GitHub's effective repository setting instead of inferring the format from age.
    $oidcCustomization = Invoke-GhApi -Endpoint "repos/$Owner/$Repo/actions/oidc/customization/sub" -AllowNotFound -AllowForbidden
    $oidcCustomizationPropertyNames = if ($oidcCustomization) { @($oidcCustomization.PSObject.Properties.Name) } else { @() }
    $oidcSettingsAvailable = [bool]($oidcCustomization -and $oidcCustomizationPropertyNames -contains 'use_immutable_subject')
    if (-not $oidcSettingsAvailable -and -not $AllowUnavailableOidcSettings) {
        throw "GitHub did not report the OIDC subject format for repository '$Owner/$Repo'. Sign in with an account that has admin permission on the repository."
    }

    return [pscustomobject]@{
        OwnerId               = [long]$ownerId
        RepositoryId          = [long]$repositoryId
        UseImmutableSubject   = $(if ($oidcSettingsAvailable) { [bool]$oidcCustomization.use_immutable_subject } else { $null })
        OidcSettingsAvailable = $oidcSettingsAvailable
        OidcCustomization     = $oidcCustomization
    }
}

function Set-GitHubRepositoryImmutableSubject {
    <#
    .SYNOPSIS
        Enables immutable OIDC subjects without replacing the current claim-selection mode.
    .DESCRIPTION
        CurrentCustomization must include use_default and, for custom mode,
        include_claim_keys. Throws if those settings cannot be preserved or GitHub
        does not confirm the change. Returns the confirmed customization object;
        ShouldProcess can skip the mutation and return no object.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo,
        [Parameter(Mandatory)][object]$CurrentCustomization
    )

    if (-not $PSCmdlet.ShouldProcess("$Owner/$Repo", 'Enable immutable GitHub OIDC subject')) { return }

    $customizationPropertyNames = @($CurrentCustomization.PSObject.Properties.Name)
    if ($customizationPropertyNames -notcontains 'use_default') {
        throw "GitHub did not return the current OIDC customization mode for '$Owner/$Repo'."
    }

    $body = @{
        use_default           = [bool]$CurrentCustomization.use_default
        use_immutable_subject = $true
    }

    if (-not $body.use_default) {
        if ($customizationPropertyNames -notcontains 'include_claim_keys') {
            throw "Cannot preserve the existing custom OIDC claims for '$Owner/$Repo'."
        }

        $body.include_claim_keys = @($CurrentCustomization.include_claim_keys)
    }

    Write-Host "Enabling immutable GitHub OIDC subjects for '$Owner/$Repo'..." -ForegroundColor Yellow
    $updated = Invoke-GhApi `
        -Endpoint "repos/$Owner/$Repo/actions/oidc/customization/sub" `
        -Method 'PUT' `
        -Body $body

    # GitHub may return an empty 201 response; re-read the effective setting in that case.
    if (-not $updated) {
        $updated = Invoke-GhApi -Endpoint "repos/$Owner/$Repo/actions/oidc/customization/sub"
    }

    if (-not $updated -or $updated.PSObject.Properties.Name -notcontains 'use_immutable_subject' -or -not [bool]$updated.use_immutable_subject) {
        throw "GitHub did not confirm immutable OIDC subjects for '$Owner/$Repo'."
    }

    Write-Host "Immutable GitHub OIDC subjects enabled for '$Owner/$Repo'." -ForegroundColor Green
    return $updated
}

function New-GitHubEnvironmentWifSubject {
    <#
    .SYNOPSIS
        Formats the environment-scoped subject expected by the selected GitHub OIDC mode.
    .DESCRIPTION
        Immutable mode includes owner and repository numeric IDs alongside names;
        legacy mode uses RepoFullName. EnvironmentName is inserted verbatim, so the
        caller must supply the same name used by the workflow environment.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepoOwner,
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$RepoFullName,
        [Parameter(Mandatory)][long]$RepoOwnerId,
        [Parameter(Mandatory)][long]$RepoId,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter(Mandatory)][bool]$UseImmutableSubject
    )

    $repositorySubject = if ($UseImmutableSubject) {
        "${RepoOwner}@${RepoOwnerId}/${RepoName}@${RepoId}"
    }
    else {
        $RepoFullName
    }

    return "repo:${repositorySubject}:environment:${EnvironmentName}"
}

function Test-GitHubEnvironmentConfigurationUsesWif {
    # Partial discovery records have no Credentials/AuthType; treat them as non-WIF
    # rather than dereferencing missing properties under StrictMode.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][object]$EnvironmentConfiguration
    )

    if ($null -eq $EnvironmentConfiguration) {
        return $false
    }

    $configurationPropertyNames = @($EnvironmentConfiguration.PSObject.Properties.Name)
    if ($configurationPropertyNames -notcontains 'Credentials' -or $null -eq $EnvironmentConfiguration.Credentials) {
        return $false
    }

    $credentialPropertyNames = @($EnvironmentConfiguration.Credentials.PSObject.Properties.Name)
    return ($credentialPropertyNames -contains 'AuthType' -and [string]$EnvironmentConfiguration.Credentials.AuthType -eq 'WIF')
}

function Test-GitHubBranchRequiresPullRequest {
    <#
    .SYNOPSIS
        Detects whether a GitHub branch requires pull requests.
    .DESCRIPTION
        Checks rulesets that apply to the branch (a pull_request rule) and classic branch
        protection (required pull request reviews). Returns $true when either requires
        pull requests, $false when neither does, and $null when it cannot tell, for
        example when the signed-in account may not read protection settings.
    #>
    [CmdletBinding()]
    [OutputType([bool], [object])]
    param(
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo,
        [Parameter(Mandatory)][string]$Branch
    )

    $branchSegment = [Uri]::EscapeDataString($Branch)
    try {
        $rules = @(Invoke-GhApi -Endpoint "repos/$Owner/$Repo/rules/branches/$branchSegment" -AllowNotFound -AllowForbidden)
        if (@($rules | Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'type') -eq 'pull_request' }).Count -gt 0) {
            return $true
        }

        $protection = Invoke-GhApi -Endpoint "repos/$Owner/$Repo/branches/$branchSegment/protection/required_pull_request_reviews" -AllowNotFound -AllowForbidden
        if ($null -ne $protection) {
            return $true
        }
        return $false
    }
    catch {
        Write-SetupDebug -Message "Could not read pull request requirements for '$Owner/$Repo' branch '$Branch': $($_.Exception.Message)"
        return $null
    }
}

function Get-GitHubSharedWorkflowAccessPolicyState {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo
    )

    $repository = Invoke-GhApi -Endpoint "repos/$Owner/$Repo"
    if (-not $repository) {
        throw "Could not retrieve shared workflow repository '$Owner/$Repo' to inspect its Actions access policy."
    }
    if (-not [bool](Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'private')) {
        return [pscustomobject]@{
            IsPrivate = $false
            DesiredAccessLevel = 'public'
            CurrentAccessLevel = 'public'
            ChangeRequired = $false
        }
    }

    $ownerType = [string](Get-OptionalObjectPropertyValue `
            -InputObject (Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'owner') `
            -PropertyName 'type')
    if ([string]::IsNullOrWhiteSpace($ownerType)) {
        throw "Could not determine whether owner '$Owner' is a GitHub user or organization."
    }
    $desiredAccessLevel = if ($ownerType -eq 'Organization') { 'organization' } else { 'user' }
    $currentPolicy = Invoke-GhApi -Endpoint "repos/$Owner/$Repo/actions/permissions/access" -AllowNotFound
    $currentAccessLevel = [string](Get-OptionalObjectPropertyValue -InputObject $currentPolicy -PropertyName 'access_level')
    return [pscustomobject]@{
        IsPrivate = $true
        DesiredAccessLevel = $desiredAccessLevel
        CurrentAccessLevel = $currentAccessLevel
        ChangeRequired = $currentAccessLevel -ne $desiredAccessLevel
    }
}

function Initialize-GitHubSharedWorkflowAccessPolicy {
    <#
    .SYNOPSIS
        Ensures a private shared action repository has its Actions access policy configured
        to allow other repositories owned by the same user or organization to use its composite actions.
    .DESCRIPTION
        Public repositories need no update. Private repositories use organization
        or user access according to owner type, writing only when the policy differs.
        Missing repository details warn and return; other API failures propagate.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo
    )

    $repoDetails = Invoke-GhApi -Endpoint "repos/$Owner/$Repo"
    if (-not $repoDetails) {
        Write-Warning "Could not retrieve repository details for '$Owner/$Repo'; skipping Actions access policy check."
        return [pscustomobject]@{ Verified = $false; Changed = $false; AccessLevel = $null }
    }

    if (-not $repoDetails.private) {
        Write-Host "Shared action repository '$Owner/$Repo' is public; no Actions access policy configuration required." -ForegroundColor DarkGray
        return [pscustomobject]@{ Verified = $true; Changed = $false; AccessLevel = 'public' }
    }

    # Private repo: set access_level so other repos owned by the same user/org can use its composite actions.
    # See: https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository#allowing-access-to-components-in-a-private-repository
    $ownerType = $repoDetails.owner.type
    $accessLevel = if ($ownerType -eq 'Organization') { 'organization' } else { 'user' }

    $currentPolicy = Invoke-GhApi -Endpoint "repos/$Owner/$Repo/actions/permissions/access" -AllowNotFound
    if ($currentPolicy -and $currentPolicy.access_level -eq $accessLevel) {
        Write-Host "Shared action repository '$Owner/$Repo' Actions access policy is already set to '$accessLevel'." -ForegroundColor DarkGray
        return [pscustomobject]@{ Verified = $true; Changed = $false; AccessLevel = $accessLevel }
    }

    Write-Host "Setting Actions access policy on '$Owner/$Repo' to '$accessLevel' so its composite actions are accessible from other private repositories..." -ForegroundColor Yellow
    Invoke-GhApi -Endpoint "repos/$Owner/$Repo/actions/permissions/access" -Method 'PUT' -Body @{ access_level = $accessLevel } | Out-Null
    Write-Host "Actions access policy set to '$accessLevel' on '$Owner/$Repo'." -ForegroundColor Green
    return [pscustomobject]@{ Verified = $true; Changed = $true; AccessLevel = $accessLevel }
}

function Initialize-GitHubPullRequestCreationPolicy {
    <#
    .SYNOPSIS
        Enables "Allow GitHub Actions to create and approve pull requests" on a repository.
    .DESCRIPTION
        Apply-config publishes through a pull request opened with the run's GITHUB_TOKEN,
        which GitHub rejects unless this repository setting is on. The current default
        workflow permissions are kept; only can_approve_pull_request_reviews changes.
        Changing repository Actions settings needs admin rights, so a 403 warns and
        returns instead of failing setup. Other API failures propagate.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo
    )

    $currentPolicy = Invoke-GhApi -Endpoint "repos/$Owner/$Repo/actions/permissions/workflow" -AllowForbidden
    if (-not $currentPolicy) {
        Write-Warning "Could not read the workflow permissions of '$Owner/$Repo' (the token may lack admin rights). Enable 'Allow GitHub Actions to create and approve pull requests' in the repository's Actions settings so apply-config can open pull requests."
        return $false
    }
    if ($currentPolicy.can_approve_pull_request_reviews) {
        Write-Host "GitHub Actions can already create pull requests in '$Owner/$Repo'." -ForegroundColor DarkGray
        return $false
    }

    if (-not (Read-YesNo `
                -Prompt "Allow GitHub Actions to create and approve pull requests in '$Owner/$Repo' now?" `
                -PromptGuidanceLines @(
                    'This immediately changes the repository Actions permission before Preview.',
                    'The existing default workflow-token permissions are preserved; the new setting also allows Actions to approve pull-request reviews.',
                    'The permission remains enabled if setup is later stopped.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/github-manual-setup.md#permissions-and-timeouts' `
                -PromptGuidanceRef $ALM4DataverseRef `
                -DefaultNo)) {
        Write-Warning "GitHub Actions pull-request creation permission was not changed for '$Owner/$Repo'."
        return $false
    }

    Write-Host "Allowing GitHub Actions to create and approve pull requests in '$Owner/$Repo'..." -ForegroundColor Yellow
    try {
        # A 204 response has no body, so success and "forbidden" are told apart by the
        # error text rather than by a null result.
        Invoke-GhApi -Endpoint "repos/$Owner/$Repo/actions/permissions/workflow" -Method 'PUT' -Body @{
            default_workflow_permissions     = $currentPolicy.default_workflow_permissions
            can_approve_pull_request_reviews = $true
        } | Out-Null
    }
    catch {
        if ($_.Exception.Message -notmatch '403') {
            throw
        }
        Write-Warning "Could not change the workflow permissions of '$Owner/$Repo' (the token may lack admin rights). Enable 'Allow GitHub Actions to create and approve pull requests' in the repository's Actions settings so apply-config can open pull requests."
        return $false
    }
    Write-Host "GitHub Actions can now create pull requests in '$Owner/$Repo'." -ForegroundColor Green
    return $true
}

function Get-GitHubActionsVariableValue {
    <#
    .SYNOPSIS
        Reads one Actions variable from repository scope or a named environment.
    .DESCRIPTION
        Blank EnvironmentName selects repository scope; no cross-scope fallback is
        performed here. Returns the string value, or null for a missing response/value.
        API failures other than allowed not-found errors propagate.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo,
        [Parameter(Mandatory)][string]$VariableName,
        [Parameter()][string]$EnvironmentName
    )

    $encodedVariableName = [Uri]::EscapeDataString($VariableName)
    $endpoint = if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
        "repos/$Owner/$Repo/actions/variables/$encodedVariableName"
    }
    else {
        $encodedEnvironmentName = [Uri]::EscapeDataString($EnvironmentName)
        "repos/$Owner/$Repo/environments/$encodedEnvironmentName/variables/$encodedVariableName"
    }

    $result = Invoke-GhApi -Endpoint $endpoint -AllowNotFound
    if ($null -eq $result) {
        return $null
    }

    if ($result.PSObject.Properties.Name -contains 'value') {
        return [string]$result.value
    }

    return $null
}

function Initialize-GitHubDataverseRuntimeValueState {
    <#
    .SYNOPSIS
        Seeds Dataverse runtime value state from existing GitHub variables and secrets.
    .DESCRIPTION
        Sensitive requirements are checked as environment secrets. Non-sensitive
        requirements are read from the location that Apply writes: an unprefixed
        environment variable when GitHub environments are enabled, or a repository
        variable whose environment prefix is applied only when environments are
        disabled. In unprefixed repository-variable mode, a missing value falls back
        to the environment-prefixed repository variable for legacy storage.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$EnvironmentConfiguration,
        [Parameter()][AllowEmptyCollection()][object[]]$Requirements = @(),
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo,
        [Parameter()][bool]$UseGitHubEnvironments = $true,
        [Parameter()][bool]$UseRepositoryVariablePrefix = $true
    )

    foreach ($requirement in @($Requirements)) {
        $runtimeName = [string](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'RuntimeName')
        if ([string]::IsNullOrWhiteSpace($runtimeName)) {
            continue
        }
        $existingState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName $runtimeName
        if ($null -ne $existingState) {
            continue
        }

        if ([bool](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'IsSensitive')) {
            $isConfigured = Test-GitHubActionSecretExistence `
                -Owner $Owner `
                -Repo $Repo `
                -EnvironmentName ([string]$EnvironmentConfiguration.ShortName) `
                -SecretName $runtimeName
            Update-SetupDataverseRuntimeValueState `
                -EnvironmentConfiguration $EnvironmentConfiguration `
                -RuntimeName $runtimeName `
                -IsConfigured:$isConfigured `
                -IsSensitive:$true
            continue
        }

        $environmentPrefixedVariableName = "$(Get-GitHubEnvironmentPrefix -EnvironmentName ([string]$EnvironmentConfiguration.ShortName))$runtimeName"
        # Repository-variable prefixes never apply to environment-scoped variables.
        $usePrefixedRepositoryVariable = -not $UseGitHubEnvironments -and $UseRepositoryVariablePrefix
        $variableName = if ($usePrefixedRepositoryVariable) { $environmentPrefixedVariableName } else { $runtimeName }
        $environmentName = if ($UseGitHubEnvironments) { [string]$EnvironmentConfiguration.ShortName } else { '' }
        $value = Get-GitHubActionsVariableValue `
            -Owner $Owner `
            -Repo $Repo `
            -VariableName $variableName `
            -EnvironmentName $environmentName
        if (
            [string]::IsNullOrWhiteSpace([string]$value) -and
            -not $UseGitHubEnvironments -and
            -not $UseRepositoryVariablePrefix
        ) {
            # Preserve discovery of legacy prefixed repository values when setup
            # writes unprefixed repository variables.
            $value = Get-GitHubActionsVariableValue `
                -Owner $Owner `
                -Repo $Repo `
                -VariableName $environmentPrefixedVariableName
        }
        if ([string]::IsNullOrWhiteSpace([string]$value) -and
            [bool](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'AllowSecret')) {
            $secretExists = Test-GitHubActionSecretExistence `
                -Owner $Owner `
                -Repo $Repo `
                -EnvironmentName ([string]$EnvironmentConfiguration.ShortName) `
                -SecretName $runtimeName
            if (-not $secretExists) {
                $secretExists = Test-GitHubActionSecretExistence `
                    -Owner $Owner `
                    -Repo $Repo `
                    -SecretName $runtimeName
            }
            if ($secretExists) {
                Update-SetupDataverseRuntimeValueState `
                    -EnvironmentConfiguration $EnvironmentConfiguration `
                    -RuntimeName $runtimeName `
                    -IsConfigured:$true `
                    -IsSensitive:$true
                continue
            }
        }
        Update-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $EnvironmentConfiguration `
            -RuntimeName $runtimeName `
            -Value $value `
            -IsConfigured:(-not [string]::IsNullOrWhiteSpace([string]$value)) `
            -IsSensitive:$false
    }
}

function Test-GitHubActionSecretExistence {
    # Query metadata only: GitHub cannot return a secret's value. A blank environment
    # selects repository scope; not-found is false while other API failures propagate.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo,
        [Parameter(Mandatory)][string]$SecretName,
        [Parameter()][string]$EnvironmentName
    )

    $encodedSecretName = [Uri]::EscapeDataString($SecretName)
    $endpoint = if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
        "repos/$Owner/$Repo/actions/secrets/$encodedSecretName"
    }
    else {
        $encodedEnvironmentName = [Uri]::EscapeDataString($EnvironmentName)
        "repos/$Owner/$Repo/environments/$encodedEnvironmentName/secrets/$encodedSecretName"
    }

    $result = Invoke-GhApi -Endpoint $endpoint -AllowNotFound
    return ($null -ne $result)
}

function Get-GitRepoFileContentFromRemoteBranch {
    <#
    .SYNOPSIS
        Reads committed file content, preferring origin/Branch over the local Branch.
    .DESCRIPTION
        Does not fetch or switch branches. Returns nonblank git-show output as text,
        or null when neither candidate succeeds with content.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter(Mandatory)][string]$RelativePath
    )

    $normalizedPath = $RelativePath.Replace('\\', '/')
    $candidateRefs = @("origin/$Branch", $Branch)
    foreach ($candidateRef in $candidateRefs) {
        $content = (& git -C $RepoRoot show "${candidateRef}:${normalizedPath}" 2>$null | Out-String)
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($content)) {
            return $content
        }
    }

    return $null
}

function Get-GitHubExistingEnvironmentState {
    <#
    .SYNOPSIS
        Reconstructs reusable configuration from GitHub variable and secret metadata.
    .DESCRIPTION
        Resolves each value from environment, prefixed repository, then unprefixed
        repository scope. StorageScope reflects discovered values, not necessarily
        the source of every field. Returns null when no storage scope is detected.
        Any matching secret metadata implies Secret auth, but ClientSecret remains
        null because existing values cannot be read; otherwise an app implies WIF.
        TenantId fills a missing stored tenant and app lookup enriches the record.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Repo,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter()][string]$TenantId
    )

    $environmentClientId = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -EnvironmentName $EnvironmentName -VariableName 'AZURE_CLIENT_ID'
    $environmentTenantId = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -EnvironmentName $EnvironmentName -VariableName 'AZURE_TENANT_ID'
    $environmentUrl = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -EnvironmentName $EnvironmentName -VariableName 'DATAVERSE_URL'
    $environmentPowerPlatformId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string](Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -EnvironmentName $EnvironmentName -VariableName 'POWER_PLATFORM_ENVIRONMENT_ID'))
    $environmentServiceAccount = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -EnvironmentName $EnvironmentName -VariableName 'DATAVERSESERVICEACCOUNTUPN'
    $environmentServiceAccountBusinessUnit = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -EnvironmentName $EnvironmentName -VariableName 'DATAVERSESERVICEACCOUNTBUSINESSUNIT'
    $environmentSecretExists = Test-GitHubActionSecretExistence -Owner $Owner -Repo $Repo -EnvironmentName $EnvironmentName -SecretName 'AZURE_CLIENT_SECRET'

    $prefix = Get-GitHubEnvironmentPrefix -EnvironmentName $EnvironmentName
    $prefixedClientId = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName "${prefix}AZURE_CLIENT_ID"
    $prefixedTenantId = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName "${prefix}AZURE_TENANT_ID"
    $prefixedUrl = ConvertTo-NormalizedEnvironmentUrl -Url (Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName "${prefix}DATAVERSE_URL")
    $prefixedPowerPlatformId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string](Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName "${prefix}POWER_PLATFORM_ENVIRONMENT_ID"))
    $prefixedServiceAccount = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName "${prefix}DATAVERSE_SERVICE_ACCOUNT_UPN"
    $prefixedServiceAccountBusinessUnit = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName "${prefix}DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT"
    $prefixedSecretExists = Test-GitHubActionSecretExistence -Owner $Owner -Repo $Repo -SecretName "${prefix}AZURE_CLIENT_SECRET"

    $repositoryClientId = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName 'AZURE_CLIENT_ID'
    $repositoryTenantId = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName 'AZURE_TENANT_ID'
    $repositoryUrl = ConvertTo-NormalizedEnvironmentUrl -Url (Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName 'DATAVERSE_URL')
    $repositoryPowerPlatformId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string](Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName 'POWER_PLATFORM_ENVIRONMENT_ID'))
    $repositoryServiceAccount = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName 'DATAVERSESERVICEACCOUNTUPN'
    if ([string]::IsNullOrWhiteSpace($repositoryServiceAccount)) {
        $repositoryServiceAccount = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName 'DATAVERSE_SERVICE_ACCOUNT_UPN'
    }
    $repositoryServiceAccountBusinessUnit = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName 'DATAVERSESERVICEACCOUNTBUSINESSUNIT'
    if ($null -eq $repositoryServiceAccountBusinessUnit) {
        $repositoryServiceAccountBusinessUnit = Get-GitHubActionsVariableValue -Owner $Owner -Repo $Repo -VariableName 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT'
    }
    $repositorySecretExists = Test-GitHubActionSecretExistence -Owner $Owner -Repo $Repo -SecretName 'AZURE_CLIENT_SECRET'

    $hasEnvironmentValues = -not [string]::IsNullOrWhiteSpace($environmentClientId) -or
        -not [string]::IsNullOrWhiteSpace($environmentUrl) -or
        -not [string]::IsNullOrWhiteSpace($environmentPowerPlatformId) -or
        -not [string]::IsNullOrWhiteSpace($environmentServiceAccount) -or
        $null -ne $environmentServiceAccountBusinessUnit

    $applicationId = if (-not [string]::IsNullOrWhiteSpace($environmentClientId)) { $environmentClientId } elseif (-not [string]::IsNullOrWhiteSpace($prefixedClientId)) { $prefixedClientId } else { $repositoryClientId }
    $resolvedTenantId = if (-not [string]::IsNullOrWhiteSpace($environmentTenantId)) { $environmentTenantId } elseif (-not [string]::IsNullOrWhiteSpace($prefixedTenantId)) { $prefixedTenantId } else { $repositoryTenantId }
    $environmentUrl = ConvertTo-NormalizedEnvironmentUrl -Url $(if (-not [string]::IsNullOrWhiteSpace($environmentUrl)) { $environmentUrl } elseif (-not [string]::IsNullOrWhiteSpace($prefixedUrl)) { $prefixedUrl } else { $repositoryUrl })
    $powerPlatformEnvironmentId = if (-not [string]::IsNullOrWhiteSpace($environmentPowerPlatformId)) { $environmentPowerPlatformId } elseif (-not [string]::IsNullOrWhiteSpace($prefixedPowerPlatformId)) { $prefixedPowerPlatformId } else { $repositoryPowerPlatformId }
    $serviceAccountUPN = if (-not [string]::IsNullOrWhiteSpace($environmentServiceAccount)) { $environmentServiceAccount } elseif (-not [string]::IsNullOrWhiteSpace($prefixedServiceAccount)) { $prefixedServiceAccount } else { $repositoryServiceAccount }
    $serviceAccountBusinessUnit = if ($null -ne $environmentServiceAccountBusinessUnit) { $environmentServiceAccountBusinessUnit } elseif ($null -ne $prefixedServiceAccountBusinessUnit) { $prefixedServiceAccountBusinessUnit } else { $repositoryServiceAccountBusinessUnit }
    $hasExistingSecret = $environmentSecretExists -or $prefixedSecretExists -or $repositorySecretExists

    $hasPrefixedRepositoryValues = -not [string]::IsNullOrWhiteSpace($prefixedClientId) -or
        -not [string]::IsNullOrWhiteSpace($prefixedUrl) -or
        -not [string]::IsNullOrWhiteSpace($prefixedPowerPlatformId) -or
        -not [string]::IsNullOrWhiteSpace($prefixedServiceAccount) -or
        $null -ne $prefixedServiceAccountBusinessUnit
    $hasUnprefixedRepositoryValues = -not [string]::IsNullOrWhiteSpace($repositoryClientId) -or
        -not [string]::IsNullOrWhiteSpace($repositoryUrl) -or
        -not [string]::IsNullOrWhiteSpace($repositoryPowerPlatformId) -or
        -not [string]::IsNullOrWhiteSpace($repositoryServiceAccount) -or
        $null -ne $repositoryServiceAccountBusinessUnit

    $storageScope = if ($hasEnvironmentValues) {
        'Environment'
    }
    elseif ($hasPrefixedRepositoryValues -or $prefixedSecretExists) {
        'RepositoryPrefix'
    }
    elseif ($hasUnprefixedRepositoryValues -or $repositorySecretExists) {
        'RepositoryUnprefixed'
    }
    elseif ($environmentSecretExists) {
        'Environment'
    }
    else {
        $null
    }

    if (-not $storageScope) {
        return $null
    }

    if ([string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $resolvedTenantId = $TenantId
    }

    $existingCredential = $null
    if (-not [string]::IsNullOrWhiteSpace($applicationId)) {
        $application = Resolve-EntraIdApplicationByAppId -ApplicationId $applicationId -TenantId $resolvedTenantId
        $existingCredential = [pscustomobject]@{
            Name                = $(if ($application -and -not [string]::IsNullOrWhiteSpace($application.displayName)) { $application.displayName } else { "Existing-$EnvironmentName" })
            ApplicationId       = $applicationId
            ApplicationObjectId = $(if ($application) { $application.id } else { $null })
            ClientSecret        = $null
            TenantId            = $resolvedTenantId
            AuthType            = $(if ($hasExistingSecret) { 'Secret' } else { 'WIF' })
            HasExistingSecret   = $hasExistingSecret
            IsExistingCredential = $true
        }
    }

    $friendlyName = if (-not [string]::IsNullOrWhiteSpace($environmentUrl)) {
        Resolve-DataverseEnvironmentFriendlyName -EnvironmentUrl $environmentUrl -FallbackName $EnvironmentName
    }
    else {
        $EnvironmentName
    }

    return [pscustomobject]@{
        ShortName                      = $EnvironmentName
        FriendlyName                   = $friendlyName
        Url                            = $environmentUrl
        PowerPlatformEnvironmentId     = $powerPlatformEnvironmentId
        Credentials                    = $existingCredential
        ServiceAccountUPN              = $serviceAccountUPN
        ServiceAccountBusinessUnit     = $serviceAccountBusinessUnit
        StorageScope                   = $storageScope
    }
}

function Get-GitHubDeploymentEnvironmentNamesFromWorkflowContent {
    # Recognize generated environment-name input lines, not general YAML. Duplicate names
    # are removed in encounter order; blank content yields no names.
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][string]$WorkflowContent
    )

    if ([string]::IsNullOrWhiteSpace($WorkflowContent)) {
        return @()
    }

    $names = @()
    foreach ($match in [regex]::Matches($WorkflowContent, '(?m)^\s*environment-name:\s*["'']?([^"''\r\n]+)["'']?\s*$')) {
        $name = $match.Groups[1].Value.Trim()
        if (-not [string]::IsNullOrWhiteSpace($name) -and $names -notcontains $name) {
            $names += $name
        }
    }

    return @($names)
}

function Get-GitHubBuildEnvironmentNameFromWorkflowContent {
    # The first environment-name input is the BUILD association; a job environment
    # declaration alone is not enough. Blank or unrecognized content returns null.
    [CmdletBinding()]
    param(
        [Parameter()][string]$WorkflowContent
    )

    if ([string]::IsNullOrWhiteSpace($WorkflowContent)) {
        return $null
    }

    $match = [regex]::Match($WorkflowContent, '(?mi)^\s*environment-name\s*:\s*[''\"]?(?<name>[^''\"\r\n]*)[''\"]?\s*$')
    if (-not $match.Success) {
        return $null
    }

    $value = [string]$match.Groups['name'].Value
    if ([string]::IsNullOrWhiteSpace($value)) {
        return $null
    }

    return $value.Trim()
}

function Get-GitHubSharedWorkflowReferenceFromWorkflowContent {
    # Recognizes the installer's uses: line for a shared workflow or action, which carries
    # the repository and ref needed for repository/ref in alm-config.psd1.
    [CmdletBinding()]
    param(
        [Parameter()][string]$WorkflowContent
    )

    if ([string]::IsNullOrWhiteSpace($WorkflowContent)) {
        return $null
    }

    $match = [regex]::Match($WorkflowContent, 'uses:\s*([^/\s]+/[^/\s]+)/\.github/(?:workflows/[A-Za-z0-9._-]+|actions/[A-Za-z0-9._-]+)@([^\s''"`]+)')
    if (-not $match.Success) {
        return $null
    }

    return [pscustomobject]@{
        Repository = $match.Groups[1].Value
        Reference  = $match.Groups[2].Value
    }
}

function Get-GitHubDeployWorkflowBranchMappingsFromRepoClone {
    # DEPLOY-<branch>.yml files on fetched origin refs define legacy branches. The name in
    # the filename is authoritative; SourceBranch only records where it was found.
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot
    )

    $branches = @(& git -C $RepoRoot for-each-ref --format='%(refname:short)' refs/remotes/origin/* 2>$null | ForEach-Object {
        ([string]$_) -replace '^origin/', ''
    } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and $_ -ne 'HEAD' } | Select-Object -Unique)

    $mappings = @()
    foreach ($branch in $branches) {
        $workflowFiles = @(& git -C $RepoRoot ls-tree -r --name-only "origin/$branch" '.github/workflows' 2>$null)
        foreach ($workflowFile in $workflowFiles) {
            if ($workflowFile -notmatch '^\.github/workflows/DEPLOY-(.+)\.yml$') {
                continue
            }

            $workflowContent = Get-GitRepoFileContentFromRemoteBranch -RepoRoot $RepoRoot -Branch $branch -RelativePath $workflowFile
            $mappings += [pscustomobject]@{
                BranchName       = [string]$Matches[1]
                SourceBranch     = $branch
                WorkflowPath     = $workflowFile
                EnvironmentNames = @(Get-GitHubDeploymentEnvironmentNamesFromWorkflowContent -WorkflowContent $workflowContent)
            }
        }
    }

    return @($mappings | Sort-Object BranchName -Unique)
}

function Get-GitHubLegacyConfigurationConversion {
    # Derives branches from committed workflows for repositories whose alm-config.psd1 has
    # no branches map. Without legacy evidence the repository is treated as new. Failures
    # return Status Failed so setup can continue with empty state and re-entered values.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$RepoOwner,
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$LegacyBaselineRelease = ''
    )

    try {
        $deployMappings = @(Get-GitHubDeployWorkflowBranchMappingsFromRepoClone -RepoRoot $RepoRoot)
        $defaultBuildContent = Get-GitRepoFileContentFromRemoteBranch -RepoRoot $RepoRoot -Branch $DefaultBranch -RelativePath '.github/workflows/BUILD.yml'
        $defaultBuildEnvironmentName = Get-GitHubBuildEnvironmentNameFromWorkflowContent -WorkflowContent $defaultBuildContent

        if ($deployMappings.Count -eq 0 -and [string]::IsNullOrWhiteSpace($defaultBuildEnvironmentName)) {
            return [pscustomobject]@{ Status = 'NotRequired'; BranchNames = @(); ErrorMessage = ''; Branches = @{}; SharedWorkflowRepository = ''; SharedWorkflowReference = '' }
        }

        $branchNames = @($DefaultBranch) + @($deployMappings | ForEach-Object { $_.BranchName }) | Select-Object -Unique
        $branchFacts = @()
        foreach ($branchName in $branchNames) {
            $deployMapping = $deployMappings | Where-Object { $_.BranchName -ieq $branchName } | Select-Object -First 1

            $buildEnvironmentName = $defaultBuildEnvironmentName
            if ($branchName -ine $DefaultBranch) {
                $buildContent = Get-GitRepoFileContentFromRemoteBranch -RepoRoot $RepoRoot -Branch $branchName -RelativePath '.github/workflows/BUILD.yml'
                $buildEnvironmentName = Get-GitHubBuildEnvironmentNameFromWorkflowContent -WorkflowContent $buildContent
            }

            # The default branch always receives Dev-<default>; other branches only count if
            # that environment exists, so an unused name is not reintroduced.
            $devEnvironmentName = "Dev-$DefaultBranch"
            if ($branchName -ine $DefaultBranch) {
                $devEnvironmentName = ''
                if (Get-GitHubExistingEnvironmentState -Owner $RepoOwner -Repo $RepoName -EnvironmentName "Dev-$branchName" -TenantId $TenantId) {
                    $devEnvironmentName = "Dev-$branchName"
                }
            }

            $branchFacts += [pscustomobject]@{
                BranchName                 = $branchName
                DevEnvironmentName         = $devEnvironmentName
                DeploymentEnvironmentNames = @(if ($deployMapping) { $deployMapping.EnvironmentNames } else { @() })
                BuildEnvironmentName       = $(if ($null -eq $buildEnvironmentName) { '' } else { [string]$buildEnvironmentName })
            }
        }

        $reference = $null
        foreach ($workflowPath in @('.github/workflows/BUILD.yml', ".github/workflows/DEPLOY-$DefaultBranch.yml", '.github/workflows/EXPORT.yml', '.github/workflows/IMPORT.yml')) {
            $reference = Get-GitHubSharedWorkflowReferenceFromWorkflowContent -WorkflowContent (Get-GitRepoFileContentFromRemoteBranch -RepoRoot $RepoRoot -Branch $DefaultBranch -RelativePath $workflowPath)
            if ($reference) {
                break
            }
        }

        $branches = ConvertTo-AlmLegacyBranchConfiguration -BranchFacts $branchFacts -LegacyBaselineRelease $LegacyBaselineRelease
        return [pscustomobject]@{
            Status                   = 'Converted'
            BranchNames              = @($branches.Keys | Sort-Object)
            ErrorMessage             = ''
            Branches                 = $branches
            SharedWorkflowRepository = $(if ($reference) { $reference.Repository } else { '' })
            SharedWorkflowReference  = $(if ($reference) { $reference.Reference } else { '' })
        }
    }
    catch {
        return [pscustomobject]@{ Status = 'Failed'; BranchNames = @(); ErrorMessage = $_.Exception.Message; Branches = @{}; SharedWorkflowRepository = ''; SharedWorkflowReference = '' }
    }
}

function Get-GitHubRepositoryExistingSetupState {
    <#
    .SYNOPSIS
        Builds the wizard's initial state from alm-config.psd1 and optional remote credentials.
    .DESCRIPTION
        Branch mappings and shared workflow settings come only from alm-config.psd1.
        Keeps configured stages with missing credentials as placeholder records so
        interactive setup can repair them. ApplyConfig skips remote credential lookup.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$RepoOwner,
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter()][string]$TenantId,
        [Parameter()][switch]$SkipProviderState
    )

    $committedConfigContent = Get-GitRepoFileContentFromRemoteBranch -RepoRoot $RepoRoot -Branch $DefaultBranch -RelativePath 'alm-config.psd1'
    $existingConfiguration = ConvertFrom-AlmConfigContentForSetup -ConfigContent ([string]$committedConfigContent)
    $configuredProvider = [string](Get-OptionalObjectPropertyValue -InputObject $existingConfiguration -PropertyName 'provider')
    if (-not [string]::IsNullOrWhiteSpace($configuredProvider) -and $configuredProvider -ine 'GitHub') {
        throw "alm-config.psd1 specifies provider '$configuredProvider'; use the matching setup script."
    }

    # Interactive setup converts legacy branch settings from committed workflows once;
    # ApplyConfig never reads provider or workflow state.
    $legacyConfigurationConversion = [pscustomobject]@{ Status = 'NotRequired'; BranchNames = @(); ErrorMessage = '' }
    $needsLegacyConversion = -not $SkipProviderState -and (-not $existingConfiguration.Contains('branches') -or ($existingConfiguration.branches -is [System.Collections.IDictionary] -and $existingConfiguration.branches.Count -eq 0))
    if ($needsLegacyConversion) {
        $legacyBaselineRelease = [string](Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $existingConfiguration -PropertyName 'buildValidation') -PropertyName 'baselineRelease')
        $legacyConfigurationConversion = Get-GitHubLegacyConfigurationConversion -RepoRoot $RepoRoot -RepoOwner $RepoOwner -RepoName $RepoName -DefaultBranch $DefaultBranch -TenantId $TenantId -LegacyBaselineRelease $legacyBaselineRelease
        if ($legacyConfigurationConversion.Status -eq 'Converted') {
            $existingConfiguration['branches'] = $legacyConfigurationConversion.Branches
            if (-not $existingConfiguration.Contains('repository') -and $legacyConfigurationConversion.SharedWorkflowRepository) {
                $existingConfiguration['repository'] = $legacyConfigurationConversion.SharedWorkflowRepository
            }
            if (-not $existingConfiguration.Contains('ref') -and $legacyConfigurationConversion.SharedWorkflowReference) {
                $existingConfiguration['ref'] = $legacyConfigurationConversion.SharedWorkflowReference
            }
        }
    }

    $hasConfiguredBranches = $existingConfiguration.Contains('branches')
    if ($hasConfiguredBranches) {
        if ($existingConfiguration.branches -isnot [System.Collections.IDictionary]) {
            throw 'The branches setting in alm-config.psd1 must be a hashtable keyed by branch name.'
        }
    }

    if ($hasConfiguredBranches -and $existingConfiguration.branches.Count -gt 0) {
        $branchStates = @()
        $deploymentBranchMappings = @()
        $deploymentEnvironments = @()
        $storageScope = $null
        $defaultBranchState = $null

        foreach ($branchName in @($existingConfiguration.branches.Keys | Sort-Object)) {
            $branchConfiguration = Get-AlmSetupBranchConfiguration -Config $existingConfiguration -BranchName ([string]$branchName)
            $devEnvironmentName = ''
            if ($branchConfiguration.Contains('developmentEnvironment')) {
                if ($branchConfiguration.developmentEnvironment -isnot [string]) {
                    throw "The developmentEnvironment setting for branch '$branchName' must be a string."
                }
                $devEnvironmentName = [string]$branchConfiguration.developmentEnvironment
            }

            $devEnvironment = $null
            if (-not [string]::IsNullOrWhiteSpace($devEnvironmentName)) {
                if (-not $SkipProviderState) {
                    $devEnvironment = Get-GitHubExistingEnvironmentState -Owner $RepoOwner -Repo $RepoName -EnvironmentName $devEnvironmentName -TenantId $TenantId
                }
                if (-not $devEnvironment) {
                    $devEnvironment = [pscustomobject]@{
                        ShortName                  = $devEnvironmentName
                        FriendlyName               = $devEnvironmentName
                        Url                        = $null
                        Credentials                = $null
                        ServiceAccountUPN          = $null
                        ServiceAccountBusinessUnit = $null
                        StorageScope               = $null
                    }
                }
            }

            $deploymentEnvironmentNames = @()
            if ($branchConfiguration.Contains('deploymentEnvironments') -and $null -ne $branchConfiguration.deploymentEnvironments) {
                if ($branchConfiguration.deploymentEnvironments -isnot [array]) {
                    throw "The deploymentEnvironments setting for branch '$branchName' must be an array of environment names."
                }
                $deploymentEnvironmentNames = @($branchConfiguration.deploymentEnvironments)
            }
            $scheduledAnalysisNames = @(Get-AlmSetupScheduledAnalysisEnvironmentName `
                    -BranchConfiguration $branchConfiguration `
                    -BranchName ([string]$branchName) `
                    -DeploymentEnvironmentNames @($deploymentEnvironmentNames))
            $scheduledAnalysisNameSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($scheduledName in $scheduledAnalysisNames) {
                [void]$scheduledAnalysisNameSet.Add($scheduledName)
            }

            $mappedDeploymentEnvironments = @()
            foreach ($environmentName in $deploymentEnvironmentNames) {
                if ($environmentName -isnot [string] -or [string]::IsNullOrWhiteSpace($environmentName)) {
                    throw "The deploymentEnvironments setting for branch '$branchName' must contain non-empty environment names."
                }

                $environmentState = $deploymentEnvironments | Where-Object { $_.ShortName -ieq $environmentName } | Select-Object -First 1
                if (-not $environmentState) {
                    if (-not $SkipProviderState) {
                        $environmentState = Get-GitHubExistingEnvironmentState -Owner $RepoOwner -Repo $RepoName -EnvironmentName $environmentName -TenantId $TenantId
                    }
                    if (-not $environmentState) {
                        $environmentState = [pscustomobject]@{
                            ShortName                  = $environmentName
                            FriendlyName               = $environmentName
                            Url                        = $null
                            Credentials                = $null
                            ServiceAccountUPN          = $null
                            ServiceAccountBusinessUnit = $null
                            StorageScope               = $null
                        }
                    }
                    $deploymentEnvironments += $environmentState
                    if (-not $storageScope -and $environmentState.StorageScope) {
                        $storageScope = $environmentState.StorageScope
                    }
                }
                $mappedDeploymentEnvironments += (Copy-DeploymentEnvironmentWithScheduledAnalysis `
                        -Environment $environmentState `
                        -ScheduledAnalysisEnabled $scheduledAnalysisNameSet.Contains($environmentName))
            }

            $buildValidationConfiguration = @{}
            if ($branchConfiguration.Contains('buildValidation') -and $null -ne $branchConfiguration.buildValidation) {
                if ($branchConfiguration.buildValidation -isnot [System.Collections.IDictionary]) {
                    throw "The buildValidation setting for branch '$branchName' must be a hashtable."
                }
                $buildValidationConfiguration = $branchConfiguration.buildValidation
            }

            $buildEnvironmentName = ''
            if ($buildValidationConfiguration.Contains('environmentName')) {
                if ($buildValidationConfiguration.environmentName -isnot [string]) {
                    throw "The buildValidation.environmentName setting for branch '$branchName' must be a string."
                }
                $buildEnvironmentName = [string]$buildValidationConfiguration.environmentName
            }
            $buildValidationBaselineRelease = ''
            if ($buildValidationConfiguration.Contains('baselineRelease')) {
                $buildValidationBaselineRelease = [string]$buildValidationConfiguration.baselineRelease
            }
            $buildValidationEnvironment = $null
            if (-not [string]::IsNullOrWhiteSpace($buildEnvironmentName)) {
                if (-not $SkipProviderState) {
                    $buildValidationEnvironment = Get-GitHubExistingEnvironmentState -Owner $RepoOwner -Repo $RepoName -EnvironmentName $buildEnvironmentName -TenantId $TenantId
                }
                if (-not $buildValidationEnvironment) {
                    $buildValidationEnvironment = [pscustomobject]@{
                        ShortName                  = $buildEnvironmentName
                        FriendlyName               = $buildEnvironmentName
                        Url                        = $null
                        Credentials                = $null
                        ServiceAccountUPN          = $null
                        ServiceAccountBusinessUnit = $null
                        StorageScope               = $null
                    }
                }
                if (-not $storageScope -and $buildValidationEnvironment.StorageScope) {
                    $storageScope = $buildValidationEnvironment.StorageScope
                }
            }

            $branchState = [pscustomobject]@{
                BranchName                           = [string]$branchName
                ExistingDevEnvironment               = $devEnvironment
                DeploymentEnvironments               = @($mappedDeploymentEnvironments)
                ExistingBuildValidationEnvironment   = $buildValidationEnvironment
                BuildValidationEnvironmentName       = $buildEnvironmentName
                BuildValidationBaselineRelease       = $buildValidationBaselineRelease
            }
            $branchStates += $branchState
            $deploymentBranchMappings += [pscustomobject]@{
                BranchName                           = [string]$branchName
                Environments                         = @($mappedDeploymentEnvironments)
                ExistingDevEnvironment               = $devEnvironment
                ExistingBuildValidationEnvironment   = $buildValidationEnvironment
                BuildValidationEnvironmentName       = $buildEnvironmentName
                BuildValidationBaselineRelease       = $buildValidationBaselineRelease
            }
            if ($branchName -ieq $DefaultBranch) {
                $defaultBranchState = $branchState
            }
            if (-not $storageScope -and $devEnvironment -and $devEnvironment.StorageScope) {
                $storageScope = $devEnvironment.StorageScope
            }
        }

        return [pscustomobject]@{
            SharedWorkflowRepository = [string](Get-OptionalObjectPropertyValue -InputObject $existingConfiguration -PropertyName 'repository')
            SharedWorkflowReference  = [string](Get-OptionalObjectPropertyValue -InputObject $existingConfiguration -PropertyName 'ref')
            DefaultBranchBuildValidationEnabled = [bool]($defaultBranchState -and -not [string]::IsNullOrWhiteSpace($defaultBranchState.BuildValidationEnvironmentName))
            BuildValidationEnabled   = [bool](@($branchStates | Where-Object { -not [string]::IsNullOrWhiteSpace($_.BuildValidationEnvironmentName) }).Count -gt 0)
            BuildValidationEnvironmentName = $(if ($defaultBranchState) { [string]$defaultBranchState.BuildValidationEnvironmentName } else { '' })
            ExistingBuildValidationEnvironment = $(if ($defaultBranchState) { $defaultBranchState.ExistingBuildValidationEnvironment } else { $null })
            ExistingConfiguration    = $existingConfiguration
            LegacyConfigurationConversion = $legacyConfigurationConversion
            BranchStates             = @($branchStates)
            CredentialStorageScope   = $storageScope
            DevEnvironment           = $(if ($defaultBranchState) { $defaultBranchState.ExistingDevEnvironment } else { $null })
            DeploymentEnvironments   = @($deploymentEnvironments)
            DeploymentBranchMappings = @($deploymentBranchMappings)
        }
    }

    $devEnvironment = $null
    if (-not $SkipProviderState) {
        $devEnvironment = Get-GitHubExistingEnvironmentState -Owner $RepoOwner -Repo $RepoName -EnvironmentName "Dev-$DefaultBranch" -TenantId $TenantId
    }

    return [pscustomobject]@{
        SharedWorkflowRepository = [string](Get-OptionalObjectPropertyValue -InputObject $existingConfiguration -PropertyName 'repository')
        SharedWorkflowReference  = [string](Get-OptionalObjectPropertyValue -InputObject $existingConfiguration -PropertyName 'ref')
        DefaultBranchBuildValidationEnabled = $false
        BuildValidationEnabled   = $false
        BuildValidationEnvironmentName = ''
        ExistingBuildValidationEnvironment = $null
        ExistingConfiguration    = $existingConfiguration
        LegacyConfigurationConversion = $legacyConfigurationConversion
        CredentialStorageScope   = [string](Get-OptionalObjectPropertyValue -InputObject $devEnvironment -PropertyName 'StorageScope')
        DevEnvironment           = $devEnvironment
        DeploymentEnvironments   = @()
        DeploymentBranchMappings = @()
        BranchStates             = @()
    }
}

function Get-GitHubInitialBranchMapping {
    # Adapt config-backed branch state to the editor contract. An empty config starts
    # with DefaultBranch for an existing repository. A new repository starts empty so
    # the guided menu does not show a branch before the branching strategy is chosen.
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param(
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter()][switch]$NewRepository
    )

    $branchMappings = @()
    foreach ($mapping in @($ExistingSetupState.DeploymentBranchMappings)) {
        if ($null -eq $mapping -or [string]::IsNullOrWhiteSpace([string]$mapping.BranchName)) {
            continue
        }

        $mappingProperties = @($mapping.PSObject.Properties.Name)
        $validationEnvironmentName = if ($mappingProperties -contains 'BuildValidationEnvironmentName') {
            [string]$mapping.BuildValidationEnvironmentName
        }
        else {
            [string](Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'BuildValidationEnvironmentName')
        }
        $validationEnvironment = if ($mappingProperties -contains 'ExistingBuildValidationEnvironment') {
            $mapping.ExistingBuildValidationEnvironment
        }
        else {
            Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'ExistingBuildValidationEnvironment'
        }
        $baselineRelease = if ($mappingProperties -contains 'BuildValidationBaselineRelease') {
            [string]$mapping.BuildValidationBaselineRelease
        }
        else {
            $legacyBuildValidation = Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'ExistingConfiguration') -PropertyName 'buildValidation'
            [string](Get-OptionalObjectPropertyValue -InputObject $legacyBuildValidation -PropertyName 'baselineRelease')
        }

        $branchMappings += [pscustomobject]@{
            BranchName                         = [string]$mapping.BranchName
            Environments                       = @($mapping.Environments | Where-Object { $null -ne $_ })
            ExistingDevEnvironment             = Get-OptionalObjectPropertyValue -InputObject $mapping -PropertyName 'ExistingDevEnvironment'
            ExistingBuildValidationEnvironment = $validationEnvironment
            BuildValidationEnvironmentName     = $validationEnvironmentName
            BuildValidationBaselineRelease     = $baselineRelease
        }
    }

    if ($branchMappings.Count -eq 0) {
        if (-not $NewRepository) {
            $defaultEnvironments = @($ExistingSetupState.DeploymentEnvironments | Where-Object { $null -ne $_ })
            $branchMappings = @(
                [pscustomobject]@{
                    BranchName                         = $DefaultBranch
                    Environments                       = $defaultEnvironments
                    ExistingDevEnvironment             = $ExistingSetupState.DevEnvironment
                    ExistingBuildValidationEnvironment = Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'ExistingBuildValidationEnvironment'
                    BuildValidationEnvironmentName     = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'BuildValidationEnvironmentName')
                    BuildValidationBaselineRelease     = ''
                }
            )
        }
    }
    elseif (
        -not ($branchMappings | Where-Object { $_.BranchName -ieq $DefaultBranch }) -and
        ($ExistingSetupState.DevEnvironment -or $ExistingSetupState.ExistingBuildValidationEnvironment -or $ExistingSetupState.BuildValidationEnabled)
    ) {
        $branchMappings += [pscustomobject]@{
            BranchName                         = $DefaultBranch
            Environments                       = @()
            ExistingDevEnvironment             = $ExistingSetupState.DevEnvironment
            ExistingBuildValidationEnvironment = Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'ExistingBuildValidationEnvironment'
            BuildValidationEnvironmentName     = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'BuildValidationEnvironmentName')
            BuildValidationBaselineRelease     = ''
        }
    }

    return @($branchMappings | Sort-Object BranchName -Unique)
}

function New-GitHubBranchSetupState {
    # Mutable wizard record: discovered DEV starts as the current configuration so
    # revisit prompts retain known values. An empty DeploymentEnvironments array is
    # a valid DEV-only branch and a null PublishPlan means no choice yet.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$BranchName,
        [Parameter()][object]$ExistingDevEnvironment,
        [Parameter()][array]$DeploymentEnvironments,
        [Parameter()][object]$PublishPlan,
        [Parameter()][object]$ExistingBuildValidationEnvironment,
        [Parameter()][AllowEmptyString()][string]$BuildValidationEnvironmentName = '',
        [Parameter()][AllowEmptyString()][string]$BuildValidationBaselineRelease = ''
    )

    $normalizedDeploymentEnvironments = @($DeploymentEnvironments | Where-Object { $null -ne $_ })
    $existingDeploymentEnvironments = @($normalizedDeploymentEnvironments | ForEach-Object { Copy-SetupEnvironmentConfiguration -Configuration $_ })
    $existingDevEnvironment = Copy-SetupEnvironmentConfiguration -Configuration $ExistingDevEnvironment
    $existingBuildEnvironment = Copy-SetupEnvironmentConfiguration -Configuration $ExistingBuildValidationEnvironment

    return [pscustomobject]@{
        BranchName                  = $BranchName
        ExistingDevEnvironment      = $existingDevEnvironment
        DevEnvironmentConfiguration = Copy-SetupEnvironmentConfiguration -Configuration $existingDevEnvironment
        ExistingDeploymentEnvironments = $existingDeploymentEnvironments
        DeploymentEnvironments      = @($normalizedDeploymentEnvironments | ForEach-Object { Copy-SetupEnvironmentConfiguration -Configuration $_ })
        ExistingBuildValidationEnvironment = $existingBuildEnvironment
        BuildValidationEnvironmentName = $BuildValidationEnvironmentName
        BuildValidationEnvironmentConfiguration = Copy-SetupEnvironmentConfiguration -Configuration $existingBuildEnvironment
        BuildValidationBaselineRelease = $BuildValidationBaselineRelease
        BuildValidationEnabled = -not [string]::IsNullOrWhiteSpace($BuildValidationEnvironmentName)
        PublishPlan                 = $PublishPlan
    }
}

function Set-GitHubCloneCredentialHelper {
    <#
    .SYNOPSIS
        Configures a fresh GitHub clone to reuse the authenticated GitHub CLI for git.
    .DESCRIPTION
        Replaces any machine-level credential helpers in the clone with the
        authenticated GitHub CLI helper, preventing later fetches or pushes from
        prompting through another credential manager.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][string]$RepoRoot
    )

    if (-not $PSCmdlet.ShouldProcess($RepoRoot, 'Configure GitHub CLI git credentials')) {
        return
    }

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        [void](& git -C $RepoRoot config --local --replace-all credential.helper '' 2>&1)
        if ($LASTEXITCODE -ne 0) {
            throw "Could not reset the git credential helpers in '$RepoRoot'."
        }
        [void](& git -C $RepoRoot config --local --add credential.helper '!gh auth git-credential' 2>&1)
        if ($LASTEXITCODE -ne 0) {
            throw "Could not configure the GitHub CLI credential helper in '$RepoRoot'."
        }
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
}

function Initialize-GitHubApplicationRepositoryContext {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TenantId', Justification = 'Captured by the nested repository-state status callback.')]
    [CmdletBinding()]
    param(
        [Parameter()][string]$TenantId,
        [Parameter()][switch]$ApplyConfig,
        [Parameter()][switch]$ExistingSetupMode,
        [Parameter()][switch]$NewSetupMode,
        [Parameter()][switch]$Dashboard,
        [Parameter()][string]$RepoFullName
    )

    if ($NewSetupMode -and ($ApplyConfig -or $ExistingSetupMode -or -not [string]::IsNullOrWhiteSpace($RepoFullName))) {
        throw 'NewSetupMode cannot be combined with ApplyConfig, ExistingSetupMode or RepoFullName.'
    }

    Write-Section -Message $(if ($NewSetupMode) { 'Create GitHub Repository' } else { 'Select GitHub Repository' })

    $repos = @()
    if (-not $NewSetupMode) {
        if (-not [string]::IsNullOrWhiteSpace($RepoFullName)) {
            # A caller can supply the repository. Fetch it directly so an
            # installation token, which cannot list /user/repos, still works.
            $repoParts = $RepoFullName.Split('/', 2)
            if ($repoParts.Count -ne 2 -or [string]::IsNullOrWhiteSpace($repoParts[0]) -or [string]::IsNullOrWhiteSpace($repoParts[1])) {
                throw "Repository '$RepoFullName' must use the owner/name format."
            }
            $repos = @(Invoke-WithSpectreStatus -Status "Loading GitHub repository '$RepoFullName'..." -ScriptBlock {
                Get-GitHubRepo -Owner $repoParts[0] -Repo $repoParts[1]
            })
        }
        else {
            $repos = @(Invoke-WithSpectreStatus -Status 'Fetching repositories you have write access to...' -ScriptBlock {
                Get-GitHubRepoList
            })
        }
        $repos = @($repos | Sort-Object -Property nameWithOwner)
    }
    $repoMenuItems = @()
    $repoMenuActions = @()

    if ($ApplyConfig -and $repos.Count -eq 0) {
        throw 'ApplyConfig requires an existing GitHub repository containing alm-config.psd1.'
    }
    if ($ExistingSetupMode -and $repos.Count -eq 0) {
        throw 'Existing-repository setup requires an existing GitHub repository.'
    }
    if (-not $ApplyConfig -and -not $ExistingSetupMode -and -not $NewSetupMode) {
        $repoMenuItems += 'Create a new repository'
        $repoMenuActions += @{ Type = 'CreateNew' }
    }

    foreach ($repo in $repos) {
        $repoMenuItems += "Use existing repository: $($repo.nameWithOwner)"
        $repoMenuActions += @{ Type = 'UseExisting'; Repo = $repo }
    }

    $repoSelection = $null
    if ($NewSetupMode) {
        # The upfront new/existing choice already selected creation, so do not
        # repeat it as an item in a menu of existing repositories.
        $repoAction = @{ Type = 'CreateNew' }
    }
    elseif (-not [string]::IsNullOrWhiteSpace($RepoFullName)) {
        # A supplied repository skips the guided selection menu.
        $matchingRepos = @($repos | Where-Object { $_.nameWithOwner -ieq $RepoFullName })
        if ($matchingRepos.Count -eq 0) {
            throw "Repository '$RepoFullName' is not accessible with the authenticated account or does not exist."
        }
        $selectedRepo = $matchingRepos | Select-Object -First 1
        $repoAction = @{ Type = 'UseExisting'; Repo = $selectedRepo }
    }
    else {
        $repoSelection = Select-FromMenu -Title 'Select the repository to set up ALM4Dataverse in' -Items $repoMenuItems -PromptGuidanceLines @(
            'Choose the application repository that will store your solutions, ALM configuration, and caller workflows.'
            'You do not need a separate repository for the shared workflow templates unless you maintain a fork.'
        ) -ActionItems @($repoMenuItems | Where-Object { $_ -eq 'Create a new repository' }) -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories' -PromptGuidanceRef $ALM4DataverseRef
        if ($null -eq $repoSelection) {
            Request-SetupWizardBack
        }

        $repoAction = $repoMenuActions[$repoSelection]
    }
    $isNewRepository = $repoAction.Type -eq 'CreateNew'
    if ($repoAction.Type -eq 'UseExisting') {
        $selectedRepo = $repoAction.Repo
    }
    else {
        $selectedRepo = Invoke-WithErrorHandling -OperationName 'Creating GitHub repository' -ScriptBlock {
            New-GitHubRepositoryInteractive -DefaultOwner $script:ghUser
        }
    }

    $repoOwner = $selectedRepo.owner.login
    $repoName = $selectedRepo.name
    $repoFullName = $selectedRepo.nameWithOwner

    Write-Host "Selected: $repoFullName" -ForegroundColor Cyan

    $repoIdentity = Invoke-WithSpectreStatus -Status "Loading GitHub owner and repository IDs for '$repoFullName'..." -ScriptBlock {
        Get-GitHubRepositoryIdentity -Owner $repoOwner -Repo $repoName -AllowUnavailableOidcSettings:($ApplyConfig -or $Dashboard)
    }
    $repoOwnerId = [long]$repoIdentity.OwnerId
    $repoId = [long]$repoIdentity.RepositoryId
    $useImmutableWifSubject = [bool]$repoIdentity.UseImmutableSubject
    if (-not [bool](Get-OptionalObjectPropertyValue -InputObject $repoIdentity -PropertyName 'OidcSettingsAvailable')) {
        # ApplyConfig usually runs from a workflow whose token has no repository admin
        # rights, so report the gap instead of failing or changing the setting.
        Write-Host 'The current token cannot read the repository OIDC subject setting; applying configuration will not change it.' -ForegroundColor Yellow
        $wifSubjectFormat = 'unknown'
    }
    else {
        $wifSubjectFormat = if ($useImmutableWifSubject) { 'immutable owner/repository ID' } else { 'legacy owner/repository name' }
    }
    Write-Host "GitHub OIDC identity: owner ID $repoOwnerId, repository ID $repoId ($wifSubjectFormat subject format)" -ForegroundColor DarkGray

    $defaultBranch = 'main'
    if ($selectedRepo.defaultBranchRef -and $selectedRepo.defaultBranchRef.name) {
        $defaultBranch = $selectedRepo.defaultBranchRef.name
    }
    Write-Host "Default branch: $defaultBranch"

    if ($Dashboard) {
        $dashboardRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('ALM4Dataverse-GH-dashboard-' + [guid]::NewGuid().ToString('n'))
        try {
            New-Item -ItemType Directory -Path $dashboardRoot -Force | Out-Null
            $configResponse = Invoke-GhApi `
                -Endpoint "repos/$repoFullName/contents/alm-config.psd1?ref=$([uri]::EscapeDataString($defaultBranch))" `
                -AllowNotFound
            if ($null -eq $configResponse -or [string]::IsNullOrWhiteSpace([string]$configResponse.content)) {
                throw "Could not read alm-config.psd1 from '$repoFullName' on branch '$defaultBranch'."
            }
            $configContent = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(([string]$configResponse.content -replace '\s', '')))
            Set-Content -LiteralPath (Join-Path $dashboardRoot 'alm-config.psd1') -Value $configContent -NoNewline
            $dashboardConfiguration = Get-AlmConfigForSetup -ConfigPath (Join-Path $dashboardRoot 'alm-config.psd1')
            return [pscustomobject]@{
                SelectedRepo = $selectedRepo
                RepoOwner = $repoOwner
                RepoName = $repoName
                RepoFullName = $repoFullName
                RepoIdentity = $repoIdentity
                RepoOwnerId = $repoOwnerId
                RepoId = $repoId
                UseImmutableWifSubject = $useImmutableWifSubject
                DefaultBranch = $defaultBranch
                CloneRoot = $dashboardRoot
                ExistingSetupState = [pscustomobject]@{
                    ExistingConfiguration = $dashboardConfiguration
                    DeploymentBranchMappings = @()
                }
                IsNewRepository = $false
            }
        }
        catch {
            if (Test-Path -LiteralPath $dashboardRoot) {
                try { Remove-Item -LiteralPath $dashboardRoot -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the failed dashboard configuration directory; continuing cleanup.' }
            }
            throw
        }
    }

    Write-Section -Message 'Cloning Repository'
    $cloneRoot = Invoke-WithErrorHandling -OperationName 'Cloning repository' -ScriptBlock {
        $attemptCloneRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('ALM4Dataverse-GH-' + [guid]::NewGuid().ToString('n'))
        Write-Host "Cloning $repoFullName to $attemptCloneRoot..." -ForegroundColor Yellow

        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $cloneOutput = @(& gh repo clone $repoFullName $attemptCloneRoot -- --depth 1 2>&1)
            $cloneExitCode = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }

        if ($cloneExitCode -ne 0) {
            $cloneErrorDetails = @($cloneOutput | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $cloneErrorMessage = if ($cloneErrorDetails.Count -gt 0) { $cloneErrorDetails[-1] } else { "Exit code: $cloneExitCode" }
            throw "gh repo clone failed. $cloneErrorMessage"
        }

        if (-not $Dashboard) {
            Set-GitHubCloneCredentialHelper -RepoRoot $attemptCloneRoot

            $previousErrorActionPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                $fetchOutput = @(& git -c credential.interactive=never -C $attemptCloneRoot fetch origin '+refs/heads/*:refs/remotes/origin/*' --prune 2>&1)
                $fetchExitCode = $LASTEXITCODE
            }
            finally {
                $ErrorActionPreference = $previousErrorActionPreference
            }

            if ($fetchExitCode -ne 0) {
                $fetchErrorDetails = @($fetchOutput | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                $fetchErrorMessage = if ($fetchErrorDetails.Count -gt 0) { $fetchErrorDetails[-1] } else { "Exit code: $fetchExitCode" }
                throw "git fetch failed while retrieving remote branches. $fetchErrorMessage"
            }

            $previousErrorActionPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                [void](& git -C $attemptCloneRoot reset --hard HEAD 2>&1)
                [void](& git -C $attemptCloneRoot clean -fd 2>&1)
            }
            finally {
                $ErrorActionPreference = $previousErrorActionPreference
            }

            Invoke-GitHubCloneBaseBranchCheckout -RepoRoot $attemptCloneRoot -DefaultBranch $defaultBranch
        }

        return [pscustomobject]@{
            CloneRoot = $attemptCloneRoot
        }
    } -StatusMessage 'Cloning the selected repository...' -CaptureOutputInPanel

    $cloneRoot = if ($cloneRoot -and $cloneRoot.PSObject.Properties.Name -contains 'CloneRoot') { [string]$cloneRoot.CloneRoot } else { [string]$cloneRoot }
    if ([string]::IsNullOrWhiteSpace($cloneRoot)) {
        throw 'Clone operation did not produce a working directory path.'
    }

    $existingSetupState = if ($Dashboard) {
        [pscustomobject]@{
            ExistingConfiguration = Get-AlmConfigForSetup -ConfigPath (Join-Path $cloneRoot 'alm-config.psd1')
            DeploymentBranchMappings = @()
        }
    }
    else {
        Invoke-WithSpectreStatus -Status 'Inspecting the existing repository configuration...' -ScriptBlock {
            Get-GitHubRepositoryExistingSetupState `
                -RepoRoot $cloneRoot `
                -RepoOwner $repoOwner `
                -RepoName $repoName `
                -DefaultBranch $defaultBranch `
                -TenantId $TenantId `
                -SkipProviderState:$ApplyConfig
        }
    }

    return [pscustomobject]@{
        SelectedRepo = $selectedRepo
        RepoOwner = $repoOwner
        RepoName = $repoName
        RepoFullName = $repoFullName
        RepoIdentity = $repoIdentity
        RepoOwnerId = $repoOwnerId
        RepoId = $repoId
        UseImmutableWifSubject = $useImmutableWifSubject
        DefaultBranch = $defaultBranch
        CloneRoot = $cloneRoot
        ExistingSetupState = $existingSetupState
        IsNewRepository = $isNewRepository
    }
}
