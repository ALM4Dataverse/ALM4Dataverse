function Get-AzDoDefaultAgentQueueId {
    # Prefer hosted Azure Pipelines, then Default, then the first queue; no usable ID throws.
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][string]$Project
    )

    $queues = @(Get-VSTeamQueue -ProjectName $Project)
    if ($queues.Count -eq 0) {
        throw "No agent queues found in project '$Project'."
    }

    $preferred = $queues | Where-Object { $_.name -eq 'Azure Pipelines' } | Select-Object -First 1
    if (-not $preferred) {
        $preferred = $queues | Where-Object { $_.name -eq 'Default' } | Select-Object -First 1
    }
    if (-not $preferred) {
        $preferred = $queues | Select-Object -First 1
    }

    if (-not $preferred -or -not $preferred.id) {
        throw "Unable to resolve an agent queue id."
    }

    return [int]$preferred.id
}

function Get-AzDoSecurityNamespaceByName {
    # Resolve either API name or display name; callers require a namespace with an ID.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name
    )

    $allNamespaces = Get-VSTeamSecurityNamespace
    $ns = $allNamespaces | Where-Object { $_.Name -eq $Name -or $_.DisplayName -eq $Name } | Select-Object -First 1
    if (-not $ns -or -not $ns.Id) {
        throw "Unable to resolve security namespace '$Name'."
    }
    return $ns
}

function Get-AzDoSecurityNamespaceActionBit {
    # Return a long mask bit by action name/display name; missing bit metadata is an error.
    [CmdletBinding()]
    [OutputType([long])]
    param(
        [Parameter(Mandatory)][object]$Namespace,
        [Parameter(Mandatory)][string]$ActionName
    )

    $actions = @()
    if ($Namespace -and $Namespace.actions) {
        $actions = @($Namespace.actions)
    }

    $action = $actions | Where-Object {
        ($_.name -eq $ActionName) -or ($_.displayName -eq $ActionName)
    } | Select-Object -First 1

    if (-not $action -or -not ($action.PSObject.Properties.Name -contains 'bit')) {
        throw "Unable to resolve action '$ActionName' in security namespace '$($Namespace.name)'."
    }

    return [long]$action.bit
}

function Get-AzDoBuildServiceIdentity {
    <#
    .SYNOPSIS
    Returns the ACL identity descriptor for the project's Build Service, not its Graph descriptor.
    .NOTES
    Decodes svc. descriptors to match the Build:ProjectId suffix, avoiding display-name
    ambiguity. Malformed descriptors are skipped; no matching identity throws.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectId,
        [Parameter()][string]$ProjectName
    )

    # Use VSTeam command to search for Build Service identity
    $serviceIdentities = @(Get-VSTeamUser -SubjectTypes svc)

    $buildServicePattern = "Build:$ProjectId"
    $buildIdentity = $null

    foreach ($identity in $serviceIdentities) {
        if ($identity.descriptor -and $identity.descriptor.StartsWith('svc.')) {
            try {
                # Remove "svc." prefix and base64 decode
                $encodedPart = $identity.descriptor.Substring(4)

                # Add padding if needed for proper base64 decoding
                $padding = (4 - ($encodedPart.Length % 4)) % 4
                if ($padding -gt 0) {
                    $encodedPart += '=' * $padding
                }

                $decodedBytes = [Convert]::FromBase64String($encodedPart)
                $decodedString = [Text.Encoding]::UTF8.GetString($decodedBytes)

                # Check if decoded string ends with "Build:$ProjectId"
                if ($decodedString.EndsWith($buildServicePattern)) {
                    $buildIdentity = $identity
                    $correctDescriptor = "Microsoft.TeamFoundation.ServiceIdentity;$decodedString"
                    break
                }
            }
            catch {
                # Skip if base64 decode fails
                continue
            }
        }
    }

    if (-not $buildIdentity) {
        throw "Unable to find Build Service identity with descriptor ending 'Build:$ProjectId' for project '$ProjectName'."
    }

    if (-not $correctDescriptor) {
        throw "Build Service identity found but correct descriptor could not be constructed."
    }

    Write-Host "Found Build Service identity: $($buildIdentity.displayName)"
    return $correctDescriptor
}

function Get-AzDoAccessControlEntry {
    # Null means absent OR unreadable ACL/ACE data; callers must not infer successful authorization.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$NamespaceId,
        [Parameter(Mandatory)][string]$Token,
        [Parameter(Mandatory)][string]$Descriptor
    )

    try {
        # Use VSTeam command to get access control list
        $acls = Get-VSTeamAccessControlList -SecurityNamespaceId $NamespaceId -Token $Token -Descriptors $Descriptor

        if (-not $acls -or $acls.Count -eq 0) {
            return $null
        }

        $acl = $acls | Select-Object -First 1
        if (-not $acl -or -not $acl.acesDictionary) {
            return $null
        }

        # Extract the ACE for the requested descriptor
        $ace = $null
        try {
            if ($acl.acesDictionary.PSObject.Properties.Name -contains $Descriptor) {
                $ace = $acl.acesDictionary.$Descriptor
            }
            elseif ($acl.acesDictionary.ContainsKey -and $acl.acesDictionary.ContainsKey($Descriptor)) {
                $ace = $acl.acesDictionary[$Descriptor]
            }
        }
        catch {
            $ace = $null
        }

        return $ace
    }
    catch {
        # Lookup failures share the absent-entry sentinel used by the provisioning caller.
        return $null
    }
}

function Set-AzDoAccessControlEntry {
    <#
    .SYNOPSIS
    Overwrites the descriptor's allow/deny masks for a security namespace token.
    .NOTES
    Callers must merge any bits they intend to retain before invoking this helper.
    Resolves the namespace object required by VSTeam; honors ShouldProcess.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][string]$NamespaceId,
        [Parameter(Mandatory)][string]$Token,
        [Parameter(Mandatory)][string]$Descriptor,
        [Parameter(Mandatory)][long]$Allow,
        [Parameter(Mandatory)][long]$Deny
    )

    # Use VSTeam command to set access control entry
    # Note: Add-VSTeamAccessControlEntry requires a SecurityNamespace object, so we need to get it first
    if (-not $PSCmdlet.ShouldProcess($Descriptor, 'Update Azure DevOps access control entry')) { return }

    $ns = Get-VSTeamSecurityNamespace -Id $NamespaceId
    Add-VSTeamAccessControlEntry -SecurityNamespace $ns -Token $Token -Descriptor $Descriptor -AllowMask $Allow -DenyMask $Deny -OverwriteMask
}

function Initialize-AzDoBuildServiceRepositoryPermission {
    <#
    .SYNOPSIS
    Grants project Build Service the repository actions needed to push a branch and open a pull request.
    .NOTES
    Grants Contribute (push), CreateBranch (push a new branch) and PullRequestContribute
    (create pull requests). Preserves observed unrelated mask bits and clears only the
    deny bits of the granted actions. An unreadable ACE is treated as zero masks by the
    lookup helper; this is not effective/inherited-permission evaluation.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$ProjectId,
        [Parameter(Mandatory)][string]$RepositoryId
    )

    $descriptor = Get-AzDoBuildServiceIdentity  -ProjectId $ProjectId -ProjectName $ProjectName
    $descriptor = $descriptor.Trim()  # Clean any whitespace
    Write-Host "Found Build Service descriptor: $descriptor" -ForegroundColor DarkGray

    $ns = Get-AzDoSecurityNamespaceByName  -Name 'Git Repositories'
    $actionNames = @('Contribute', 'CreateBranch', 'PullRequestContribute')
    $requiredBits = @($actionNames | ForEach-Object {
            Get-AzDoSecurityNamespaceActionBit -Namespace $ns -ActionName $_
        })
    $requiredMask = [long]0
    foreach ($bit in $requiredBits) { $requiredMask = $requiredMask -bor $bit }

    # Repo token format for Git Repositories namespace:
    #   repoV2/<projectId>/<repoId>
    $token = "repoV2/$ProjectId/$RepositoryId"

    $existing = Get-AzDoAccessControlEntry  -NamespaceId $ns.Id -Token $token -Descriptor $descriptor
    $existingAllow = 0L
    $existingDeny = 0L

    if ($existing) {
        if ($existing.PSObject.Properties.Name -contains 'allow') { $existingAllow = [long]$existing.allow }
        if ($existing.PSObject.Properties.Name -contains 'deny') { $existingDeny = [long]$existing.deny }
    }

    $missingAllow = (($existingAllow -band $requiredMask) -ne $requiredMask)
    $hasDeny = (($existingDeny -band $requiredMask) -ne 0)

    if (-not $missingAllow -and -not $hasDeny) {
        Write-Host "Build Service already has $($actionNames -join ', ') on repo."
        return
    }

    $desiredAllow = ($existingAllow -bor $requiredMask)
    $desiredDeny = ($existingDeny -band (-bnot $requiredMask))

    Write-Host "Granting Build Service $($actionNames -join ', ') on repo..." -ForegroundColor Yellow
    Set-AzDoAccessControlEntry  -NamespaceId $ns.Id -Token $token -Descriptor $descriptor -Allow $desiredAllow -Deny $desiredDeny | out-null
    Write-Host "Granted $($actionNames -join ', ') to Build Service on repository."
}

function Initialize-AzDoYamlPipelineDefinition {
    <#
    .SYNOPSIS
    Creates or retargets a named YAML build definition in the specified folder.
    .NOTES
    DefinitionBranch accepts a branch name or refs/heads ref and must be nonempty.
    Creates CI triggers sourced from YAML; existing definitions are checked for
    YAML path, repository and default branch, not reconciled for every setting.
    Uses the current VSTeam REST project context for writes. Returns no definition.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][object]$Repository,
        [Parameter(Mandatory)][string]$DefinitionName,
        [Parameter(Mandatory)][string]$YamlPath,
        [Parameter(Mandatory)][string]$DefinitionBranch,
        [Parameter(Mandatory)][int]$QueueId,
        [Parameter()][string]$FolderPath = '\',
        [Parameter()][string]$LegacyDefinitionName = ''
    )

    $YamlPath = $YamlPath.TrimStart('/')

    $normalizedDefinitionBranch = [string]$DefinitionBranch
    if ([string]::IsNullOrWhiteSpace($normalizedDefinitionBranch)) {
        throw "DefinitionBranch cannot be empty for pipeline '$DefinitionName'."
    }

    $normalizedDefinitionBranch = $normalizedDefinitionBranch.Trim()
    if ($normalizedDefinitionBranch -match '^refs/heads/(.+)$') {
        $normalizedDefinitionBranch = [string]$Matches[1]
    }

    if ([string]::IsNullOrWhiteSpace($normalizedDefinitionBranch)) {
        throw "DefinitionBranch cannot be empty for pipeline '$DefinitionName'."
    }

    $definitionBranchRef = "refs/heads/$normalizedDefinitionBranch"

    $allDefinitions = @(Get-VSTeamBuildDefinition -ProjectName $Project)
    $existing = @($allDefinitions | Where-Object { $_.name -eq $DefinitionName -and $_.path -eq $FolderPath })
    $def = $existing | Select-Object -First 1
    if (-not $def -and -not [string]::IsNullOrWhiteSpace($LegacyDefinitionName) -and $LegacyDefinitionName -ne $DefinitionName) {
        # Adopt a pipeline created before names were qualified with the repository
        # name, so multi-application projects do not accumulate duplicate BUILD and
        # EXPORT definitions that make pipeline resource references ambiguous.
        $def = $allDefinitions |
            Where-Object {
                $_.name -eq $LegacyDefinitionName -and
                $_.path -eq $FolderPath -and
                $_.repository -and
                [string]$_.repository.id -eq [string]$Repository.Id
            } |
            Select-Object -First 1
        if ($def) {
            Write-Host "Renaming pipeline '$LegacyDefinitionName' to '$DefinitionName'..." -ForegroundColor Yellow
        }
    }

    if (-not $def) {
        Write-Host "Creating pipeline '$DefinitionName' (YAML: $YamlPath)..." -ForegroundColor Yellow

        # Use Invoke-VSTeamRequest since VSTeam build definition commands require JSON files
        $body = @{
            name        = $DefinitionName
            path        = $FolderPath
            type        = 'build'
            queueStatus = 'enabled'
            queue       = @{ id = $QueueId }
            repository  = @{
                id            = $Repository.Id
                name          = $Repository.Name
                type          = 'TfsGit'
                defaultBranch = $definitionBranchRef
            }
            process     = @{
                type         = 2
                yamlFilename = $YamlPath
            }
            triggers    = @(
                @{
                    settingsSourceType = 2
                    triggerType        = 'continuousIntegration'
                }
            )
        }

        $resource = "build/definitions"
        [void](Invoke-VSTeamRequest -Method POST -Resource $resource -Body ($body | ConvertTo-Json -Depth 10) -ContentType 'application/json' -Version '7.1')
        Write-Host "Created pipeline '$DefinitionName'."
        return
    }

    # Ensure existing points at expected YAML + repo
    $full = Get-VSTeamBuildDefinition -ProjectName $Project -Id $def.id

    $needsUpdate = $false
    if (-not $full.process -or -not $full.process.type -or [int]$full.process.type -ne 2) {
        $needsUpdate = $true
    }
    elseif ($full.process.PSObject.Properties.Name -contains 'yamlFilename') {
        if ($full.process.yamlFilename -ne $YamlPath) { $needsUpdate = $true }
    }
    else {
        # If yamlFilename isn't present, treat as needs update.
        $needsUpdate = $true
    }

    if ($full.repository -and $full.repository.id -and ($full.repository.id -ne $Repository.Id)) {
        $needsUpdate = $true
    }

    if ($full.repository -and $full.repository.PSObject.Properties.Name -contains 'defaultBranch') {
        if ($full.repository.defaultBranch -ne $definitionBranchRef) {
            $needsUpdate = $true
        }
    }
    else {
        $needsUpdate = $true
    }

    if (-not $needsUpdate) {
        Write-Host "Pipeline '$DefinitionName' already exists and points at '$YamlPath'."
        return
    }

    Write-Host "Updating pipeline '$DefinitionName' to point at '$YamlPath'..." -ForegroundColor Yellow

    $def.name = $DefinitionName
    $def.repository.name = $Repository.Name
    $def.repository.id = $Repository.Id
    $def.repository.defaultBranch = $definitionBranchRef
    $def.process.yamlFilename = $YamlPath

    # Use Invoke-VSTeamRequest since VSTeam update commands require JSON files
    $resource = "build/definitions/$($def.id)"
    [void](Invoke-VSTeamRequest -Method PUT -Resource $resource -Body ($def | ConvertTo-Json -Depth 50) -ContentType 'application/json' -Version '7.1')
    Write-Host "Updated pipeline '$DefinitionName'."
}

function Get-AzDoPipelineDefinitionName {
    <#
    .SYNOPSIS
    Returns the repository-qualified pipeline definition name.
    .DESCRIPTION
    Several application repositories can share one Azure DevOps project. Pipeline
    resource triggers resolve a resource by definition name, so BUILD, EXPORT and
    DEPLOY names must be unique per repository.
    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyString()][string]$RepositoryName = '',
        [Parameter(Mandatory)][string]$PipelineName
    )

    if ([string]::IsNullOrWhiteSpace($RepositoryName)) {
        return $PipelineName
    }

    return "$RepositoryName-$PipelineName"
}

function Initialize-AzDoMainRepositoryPipeline {
    # Qualifies filenames with the repository name so pipeline resources stay unique
    # across applications; only DEPLOY-<branch>.yml uses its suffix as the definition
    # branch. Other YAML uses the repository default (or main).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][object]$Repository,
        [Parameter(Mandatory)][string[]]$YamlFiles,
        [Parameter()][string]$FolderPath = '\\'
    )

    Write-Section `
        -Message "Ensuring Azure DevOps pipeline definitions exist"

    $queueId = Get-AzDoDefaultAgentQueueId  -Project $Project
    Write-Host "Using agent queue id: $queueId" -ForegroundColor DarkGray

    $defaultBranchName = 'main'
    if ($Repository.defaultBranch) {
        $defaultBranchName = ConvertFrom-GitRefToBranchName -Ref $Repository.defaultBranch
    }

    foreach ($yaml in $YamlFiles) {
        $name = [System.IO.Path]::GetFileNameWithoutExtension($yaml)
        $definitionBranchName = $defaultBranchName
        if ($yaml -match '^pipelines/DEPLOY-(.+)\.yml$') {
            $definitionBranchName = [string]$Matches[1]
        }

        # Qualify pipeline names with the repository because a project can host
        # several application repositories; duplicate BUILD names make the DEPLOY
        # pipeline resource reference ambiguous and stop completion triggers firing.
        $definitionName = Get-AzDoPipelineDefinitionName -RepositoryName $Repository.Name -PipelineName $name
        Initialize-AzDoYamlPipelineDefinition -Project $Project -Repository $Repository -DefinitionName $definitionName -LegacyDefinitionName $name -YamlPath $yaml -DefinitionBranch $definitionBranchName -QueueId $queueId -FolderPath $FolderPath
    }
}

function Initialize-AzDoDeploymentApproverTeam {
    <#
    .SYNOPSIS
    Returns the environment's deployment-approver team, creating it and adding the current user.
    .NOTES
    Membership requires resolving both profile email to a user and team name to a
    group descriptor; failure throws. This does not remove any existing members.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    $teamName = "$EnvironmentName deployment approvers"
    Write-Host "Ensuring team '$teamName' exists..." -ForegroundColor DarkGray

    $team = Get-VSTeam -ProjectName $ProjectName -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq $teamName } | Select-Object -First 1

    if (-not $team) {
        Write-Host "Creating team '$teamName'..." -ForegroundColor Yellow
        Add-VSTeam -ProjectName $ProjectName -Name $teamName -Description "Approvers for $EnvironmentName deployment" | Out-Null
        $team = Get-VSTeam -ProjectName $ProjectName | Where-Object { $_.Name -eq $teamName } | Select-Object -First 1
    }

    # Add current user to the team

    $me = Invoke-VSTeamRequest -NoProject -Method GET -Url "https://app.vssps.visualstudio.com/_apis/profile/profiles/me" -Version "7.1"
    Write-Host "Adding current user ($($me.emailAddress)) to team '$teamName'..." -ForegroundColor Yellow

    $user = Get-VSTeamUser | Where-Object { $_.UniqueName -eq $me.emailAddress } | Select-Object -First 1
    $group = Get-VSTeamGroup -ProjectName $ProjectName | Where-Object { $_.DisplayName -eq $teamName } | Select-Object -First 1

    if ($user -and $group) {
        Add-VSTeamMembership -MemberDescriptor $user.Descriptor -ContainerDescriptor $group.Descriptor | Out-Null
    }
    else {
        throw "Could not resolve user or group to add membership."
    }


    return $team
}

function Initialize-AzDoVariableGroupApproval {
    # An existing Approval check is retained without reconciling its approvers/settings.
    # Otherwise resolve the team Graph identity and add a check; REST failures propagate.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$VariableGroupId,
        [Parameter(Mandatory)][string]$VariableGroupName,
        [Parameter(Mandatory)][object]$ApproverTeam
    )

    Write-Host "Ensuring Approval check on variable group '$VariableGroupName'..." -ForegroundColor DarkGray

    $existingChecks = @(Get-AzDoVariableGroupChecks -Organization $Organization -Project $Project -VariableGroupId $VariableGroupId)
    $hasApproval = $false
    foreach ($check in $existingChecks) {
        if ($check.resource.type -eq 'variablegroup' -and [string]$check.resource.id -eq [string]$VariableGroupId -and $check.type -and $check.type.name -eq 'Approval') {
            $hasApproval = $true
            break
        }
    }

    if ($hasApproval) {
        Write-Host "Approval check already exists on variable group '$VariableGroupName'."
        return
    }

    Write-Host "Adding Approval check to variable group '$VariableGroupName'..." -ForegroundColor Yellow

    # We need the descriptor for the team. Get-VSTeamTeam doesn't return it directly.
    # We can find the group identity using Get-VSTeamGroup.
    $teamIdentity = Get-VSTeamGroup -ProjectName $Project | Where-Object { $_.principalName -eq $ApproverTeam.name -or $_.displayName -eq $ApproverTeam.name } | Select-Object -First 1

    if (-not $teamIdentity) {
        throw "Could not resolve identity for team '$($ApproverTeam.name)' for approval check creation."
    }

    $body = @{
        type = @{
            id = "8C6F20A7-A545-4486-9777-F762FAFE0D4D"
            name = "Approval"
        }
        settings = @{
            approvers = @(
                @{
                    id = $teamIdentity.originId
                    descriptor = $teamIdentity.descriptor
                    displayName = $teamIdentity.displayName
                }
            )
            executionOrder = 1
            minRequiredApprovers = 0
            requesterCannotBeApprover = $false
        }
        resource = @{
            type = "variablegroup"
            id = [string]$VariableGroupId
            name = $VariableGroupName
        }
        timeout = 43200
    }

    $resource = "pipelines/checks/configurations"
    [void](Invoke-VSTeamRequest -Method POST -Resource $resource -Body ($body | ConvertTo-Json -Depth 10) -ContentType 'application/json' -Version '7.1-preview.1')
    Write-Host "Approval check added."
}

function Initialize-AzDoVariableGroupExclusiveLock {
    # Add the variable-group lock only if none is reported; existing checks are not rewritten.
    # The shared resource serializes consumers independently of branch-specific YAML names.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$VariableGroupId,
        [Parameter(Mandatory)][string]$VariableGroupName
    )

    Write-Host "Ensuring ExclusiveLock check on variable group '$VariableGroupName'..." -ForegroundColor DarkGray

    $existingChecks = @(Get-AzDoVariableGroupChecks -Organization $Organization -Project $Project -VariableGroupId $VariableGroupId)
    $hasExclusiveLock = $false
    foreach ($check in $existingChecks) {
        if ($check.resource.type -eq 'variablegroup' -and [string]$check.resource.id -eq [string]$VariableGroupId -and $check.type -and $check.type.name -eq 'ExclusiveLock') {
            $hasExclusiveLock = $true
            break
        }
    }

    if ($hasExclusiveLock) {
        Write-Host "ExclusiveLock check already exists on variable group '$VariableGroupName'."
        return
    }

    Write-Host "Adding ExclusiveLock check to variable group '$VariableGroupName'..." -ForegroundColor Yellow

    $body = @{
        type = @{
            id = "2EF31AD6-BAA0-403A-8B45-2CBC9B4E5563"
            name = "ExclusiveLock"
        }
        settings = @{}
        resource = @{
            type = "variablegroup"
            id = [string]$VariableGroupId
            name = $VariableGroupName
        }
        timeout = 43200
    }

    $resource = "pipelines/checks/configurations"
    [void](Invoke-VSTeamRequest -Method POST -Resource $resource -Body ($body | ConvertTo-Json -Depth 10) -ContentType 'application/json' -Version '7.1-preview.1')
    Write-Host "ExclusiveLock check added."
}

function Get-AzDoEnvironmentByName {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    $headers = @{ Authorization = "Bearer $($adoAccessToken.Token)" }
    $encodedEnvironmentName = [Uri]::EscapeDataString($EnvironmentName)
    $uri = "https://dev.azure.com/$Organization/$Project/_apis/pipelines/environments?name=$encodedEnvironmentName&api-version=7.2-preview.1"
    $response = Invoke-RestMethod -Uri $uri -Method Get -Headers $headers
    return @($response.value | Where-Object { $_.name -eq $EnvironmentName } | Select-Object -First 1)
}

function Initialize-AzDoEnvironment {
    # Return the named Azure Pipelines environment, creating it if absent.
    # Existing descriptions are preserved; lookup/create failures terminate provisioning.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter(Mandatory)][string]$Description
    )

    Write-Host "Ensuring Environment '$EnvironmentName'..." -ForegroundColor DarkGray

    $headers = @{ Authorization = "Bearer $($adoAccessToken.Token)" }

    try {
        $env = @(Get-AzDoEnvironmentByName -Organization $Organization -Project $Project -EnvironmentName $EnvironmentName | Select-Object -First 1)
        if ($env.Count -eq 0) {
            $env = $null
        }
        else {
            $env = $env[0]
        }

        if ($env) {
            Write-Host "Environment '$EnvironmentName' already exists (id: $($env.id))."
            return $env
        }

        Write-Host "Creating Environment '$EnvironmentName'..." -ForegroundColor Yellow

        $body = @{
            name = $EnvironmentName
            description = $Description
        }

        $createUri = "https://dev.azure.com/$Organization/$Project/_apis/pipelines/environments?api-version=7.2-preview.1"
        $created = Invoke-RestMethod -Uri $createUri -Method Post -Headers $headers -Body ($body | ConvertTo-Json) -ContentType "application/json"

        Write-Host "Created Environment '$EnvironmentName' (id: $($created.id))."
        return $created
    }
    catch {
        Write-Host "Failed to ensure environment: $($_.Exception.Message)" -ForegroundColor Red
        throw
    }
}

function Test-AzDoPipelinePermissionAuthorized {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$ResourceType,
        [Parameter(Mandatory)][string]$ResourceId,
        [Parameter(Mandatory)][int]$PipelineId
    )

    $headers = @{ Authorization = "Bearer $($adoAccessToken.Token)" }
    $uri = "https://dev.azure.com/$Organization/$Project/_apis/pipelines/pipelinePermissions/$ResourceType/$ResourceId`?api-version=7.1-preview.1"
    try {
        $response = Invoke-RestMethod -Uri $uri -Method Get -Headers $headers -ErrorAction Stop
    }
    catch {
        throw "Could not inspect whether pipeline '$PipelineId' is authorized for $ResourceType '$ResourceId' in '$Organization/$Project'. $($_.Exception.Message)"
    }

    foreach ($pipeline in @(Get-OptionalObjectPropertyValue -InputObject $response -PropertyName 'pipelines')) {
        if (
            [string](Get-OptionalObjectPropertyValue -InputObject $pipeline -PropertyName 'id') -eq [string]$PipelineId -and
            [bool](Get-OptionalObjectPropertyValue -InputObject $pipeline -PropertyName 'authorized')
        ) {
            return $true
        }
    }

    return $false
}

function Initialize-AzDoPipelinePermission {
    # Authorize one pipeline for the named resource, not all pipelines.
    # Failures warn and continue so the user can authorize the resource on first run.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$ResourceType, # endpoint, variablegroup, environment or repository
        [Parameter(Mandatory)][string]$ResourceId,
        [Parameter(Mandatory)][int]$PipelineId
    )

    Write-Host "Ensuring pipeline $PipelineId has permission on $ResourceType $ResourceId..." -ForegroundColor DarkGray

    $headers = @{ Authorization = "Bearer $($adoAccessToken.Token)" }

    # Check existing permissions
    $uri = "https://dev.azure.com/$Organization/$Project/_apis/pipelines/pipelinePermissions/$ResourceType/$ResourceId`?api-version=7.1-preview.1"

    try {
        $response = Invoke-RestMethod -Uri $uri -Method Get -Headers $headers

        $isAuthorized = $false
        if ($response.pipelines) {
            foreach ($p in $response.pipelines) {
                if ($p.id -eq $PipelineId -and $p.authorized -eq $true) {
                    $isAuthorized = $true
                    break
                }
            }
        }

        if ($isAuthorized) {
            Write-Host "Pipeline $PipelineId is already authorized."
            return
        }

        Write-Host "Authorizing pipeline $PipelineId..." -ForegroundColor Yellow

        $body = @{
            pipelines = @(
                @{
                    id = $PipelineId
                    authorized = $true
                }
            )
        }

        $patchUri = "https://dev.azure.com/$Organization/$Project/_apis/pipelines/pipelinePermissions/$ResourceType/$ResourceId`?api-version=7.1-preview.1"
        [void](Invoke-RestMethod -Uri $patchUri -Method Patch -Headers $headers -Body ($body | ConvertTo-Json) -ContentType "application/json")

        Write-Host "Pipeline authorized successfully."
    }
    catch {
        Write-Host "Failed to authorize pipeline: $($_.Exception.Message)" -ForegroundColor Red
        Write-Warning "Could not authorize pipeline. You may need to authorize it manually when running the pipeline."
    }
}

function Initialize-AzDoServiceEndpoint {
    <#
    .SYNOPSIS
    Returns a named Power Platform service connection, recreating it when its binding changes.
    .NOTES
    Compares normalized URL, application ID and auth type. Supplying a new secret
    forces recreation; an unchanged secret connection can be reused without its secret.
    Recreation removes the old endpoint before creating the replacement and is not
    transactional. Refetches after creation to obtain Azure DevOps WIF issuer/subject.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$ServiceEndpointName,
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter(Mandatory)][string]$ApplicationId,
        [Parameter()][string]$ClientSecret,
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter()][string]$AuthType = 'Secret',
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    Write-Host "Ensuring Service Endpoint '$ServiceEndpointName'..." -ForegroundColor DarkGray

    # Get-VSTeamServiceEndpoint does not support -Name, so we filter client-side.
    # Do not treat a permission failure as an absent endpoint and create a duplicate.
    $endpoints = @()
    try {
        $endpoints = @(Get-VSTeamServiceEndpoint -ProjectName $ProjectName -ErrorAction Stop)
    }
    catch {
        if (Test-SetupResourceNotFound -ErrorRecord $_) {
            Write-Verbose "No service connection was found while checking '$ServiceEndpointName'."
        }
        elseif (Test-SetupPermissionDenied -ErrorRecord $_) {
            throw "Cannot inspect service connection '$ServiceEndpointName' in Azure DevOps. Grant service-connection read access before creating or updating it. $($_.Exception.Message)"
        }
        else {
            throw
        }
    }
    $existing = $endpoints |
        Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -eq $ServiceEndpointName } |
        Select-Object -First 1

    if ($existing) {
        $existingAuthParameters = $existing.authorization.parameters
        $existingApplicationId = $null
        if ($existingAuthParameters) {
            if ($existingAuthParameters.PSObject.Properties.Name -contains 'applicationId') {
                $existingApplicationId = $existingAuthParameters.applicationId
            }
            elseif ($existingAuthParameters.PSObject.Properties.Name -contains 'serviceprincipalid') {
                $existingApplicationId = $existingAuthParameters.serviceprincipalid
            }
        }

        $existingAuthType = 'Secret'
        if ($existing.authorization -and $existing.authorization.scheme -eq 'WorkloadIdentityFederation') {
            $existingAuthType = 'WIF'
        }

        $normalizedExistingUrl = ConvertTo-NormalizedEnvironmentUrl -Url $existing.url
        $normalizedTargetUrl = ConvertTo-NormalizedEnvironmentUrl -Url $EnvironmentUrl
        $requiresUpdate = ($normalizedExistingUrl -ne $normalizedTargetUrl) -or ($existingApplicationId -ne $ApplicationId) -or ($existingAuthType -ne $AuthType)

        if ($AuthType -eq 'Secret' -and -not [string]::IsNullOrWhiteSpace($ClientSecret)) {
            $requiresUpdate = $true
        }

        if (-not $requiresUpdate) {
            Write-Host "Service Endpoint '$ServiceEndpointName' already exists."
            return $existing
        }

        Write-Host "Service Endpoint '$ServiceEndpointName' already exists but needs to be refreshed. Recreating it..." -ForegroundColor Yellow
        Remove-VSTeamServiceEndpoint -ProjectName $ProjectName -Id $existing.id -Force | Out-Null
    }

    Write-Host "Creating Service Endpoint '$ServiceEndpointName'..." -ForegroundColor Yellow

    try {
        $payload = @{
            url = $EnvironmentUrl
            data = @{}
        }

        if ($AuthType -eq 'WIF') {
            # Workload Identity Federation
            $payload.authorization = @{
                parameters = @{
                    "serviceprincipalid" = $ApplicationId
                    "tenantid" = $TenantId
                }
                scheme = "WorkloadIdentityFederation"
            }
        }
        else {
            # Traditional Service Principal with Secret
            if ([string]::IsNullOrWhiteSpace($ClientSecret)) {
                throw "ClientSecret is required when AuthType is 'Secret'."
            }

            $payload.authorization = @{
                parameters = @{
                    "tenantId" = $TenantId
                    "applicationId" = $ApplicationId
                    "clientSecret" = $ClientSecret
                }
                scheme = "None"
            }
        }

        $response = Add-VSTeamServiceEndpoint -ProjectName $ProjectName `
            -EndpointName $ServiceEndpointName `
            -EndpointType "powerplatform-spn" `
            -Object $payload

        Write-Host "Service Endpoint '$ServiceEndpointName' created successfully."
        Start-Sleep -Seconds 5 # Wait a bit for SE to be fully available
        # Re-fetch to ensure we have all properties including WIF issuer/subject assigned by Azure DevOps
        $fetched = $null
        try {
            $fetched = @(Get-VSTeamServiceEndpoint -ProjectName $ProjectName -ErrorAction Stop) |
                Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -eq $ServiceEndpointName } |
                Select-Object -First 1
        }
        catch {
            if (Test-SetupPermissionDenied -ErrorRecord $_) {
                if ($AuthType -eq 'WIF') {
                    foreach ($warning in @(Get-SetupFederatedCredentialSetupWarning -Message "Created service connection '$ServiceEndpointName', but could not read back its WIF details. Add the federated credential in Entra ID manually if setup cannot retrieve the issuer and subject." -Suppressions $Suppressions)) { Write-Warning $warning }
                }
                else {
                    Write-Warning "Created service connection '$ServiceEndpointName', but could not read it back. Confirm it is available in Azure DevOps."
                }
            }
            elseif (-not (Test-SetupResourceNotFound -ErrorRecord $_)) {
                throw
            }
        }
        if ($fetched) { return $fetched }
        return $response
    }
    catch {
        Write-Host "Failed to create Service Endpoint '$ServiceEndpointName': $($_.Exception.Message)" -ForegroundColor Red
        throw
    }
}
