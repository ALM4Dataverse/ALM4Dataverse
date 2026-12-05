function Write-SetupLauncherOperationResult {
    <#
    .SYNOPSIS
        Writes a launcher-only setup operation result as JSON.
    .DESCRIPTION
        Launcher operation results are separate from the browser setup handshake. They
        let a launcher ask setup for sign-in state or an accessible repository list
        without keeping a wizard host alive. The file is written atomically and uses
        user-only permissions where the platform supports them.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Payload
    )

    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $directory = [System.IO.Path]::GetDirectoryName($fullPath)
    if ([string]::IsNullOrWhiteSpace($directory)) {
        throw 'The launcher result path must name a file.'
    }
    [System.IO.Directory]::CreateDirectory($directory) | Out-Null
    $tempPath = "$fullPath.tmp"
    $json = ConvertTo-Json -InputObject $Payload -Depth 8
    [System.IO.File]::WriteAllText($tempPath, $json, [System.Text.UTF8Encoding]::new($false))

    if ($PSVersionTable.PSEdition -eq 'Desktop' -or $IsWindows) {
        try {
            $acl = New-Object System.Security.AccessControl.FileSecurity
            $acl.SetAccessRuleProtection($true, $false)
            $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
                [System.Security.Principal.WindowsIdentity]::GetCurrent().Name,
                'FullControl',
                'Allow')
            $acl.AddAccessRule($rule)
            Set-Acl -LiteralPath $tempPath -AclObject $acl
        }
        catch {
            Write-Verbose "Could not tighten the launcher result ACL: $($_.Exception.Message)"
        }
    }
    else {
        [System.IO.File]::SetUnixFileMode(
            $tempPath,
            [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite)
    }

    if (Test-Path -LiteralPath $fullPath) {
        if ($PSVersionTable.PSEdition -eq 'Desktop') {
            [System.IO.File]::Replace($tempPath, $fullPath, $null)
        }
        else {
            [System.IO.File]::Move($tempPath, $fullPath, $true)
        }
    }
    else {
        [System.IO.File]::Move($tempPath, $fullPath)
    }
}

function New-SetupLauncherOperationResult {
    # Creates the common result envelope used by sign-in and repository-list requests.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Returns an in-memory result object; it does not change provider or repository state.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][ValidateSet('SignIn', 'ListRepositories')][string]$Operation,
        [Parameter(Mandatory)][ValidateSet('github', 'azdo')][string]$Provider,
        [Parameter()][bool]$SignedIn,
        [Parameter()][AllowEmptyString()][string]$Account = '',
        [Parameter()][object[]]$Repositories = @(),
        [Parameter()][AllowEmptyString()][string]$ErrorMessage = ''
    )

    return [ordered]@{
        schemaVersion = 1
        product       = 'ALM4Dataverse'
        operation     = $Operation
        provider      = $Provider
        signedIn      = $SignedIn
        account       = if ([string]::IsNullOrWhiteSpace($Account)) { $null } else { $Account }
        repositories  = @($Repositories)
        error         = if ([string]::IsNullOrWhiteSpace($ErrorMessage)) { $null } else { $ErrorMessage }
    }
}

function Get-GitHubLauncherAccount {
    # Returns the authenticated GitHub login without prompting, or an empty string.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $status = Invoke-GitHubCliCapture -Arguments @('auth', 'status', '--hostname', 'github.com')
    if ($status.ExitCode -ne 0) {
        return ''
    }

    $user = Invoke-GitHubCliCapture -Arguments @('api', 'user', '--jq', '.login')
    if ($user.ExitCode -ne 0) {
        return ''
    }
    return (@($user.Output) -join [Environment]::NewLine).Trim()
}

function Get-GitHubLauncherRepositories {
    <#
    .SYNOPSIS
        Returns an authentication snapshot and the repositories visible to GitHub CLI.
    .DESCRIPTION
        Never starts an interactive login. A missing or incomplete GitHub CLI login
        returns SignedIn false so the launcher can offer a sign-in action. Repository
        metadata includes the full name and default branch.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The operation returns a repository collection; the launcher contract names the operation ListRepositories.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    $account = Get-GitHubLauncherAccount
    if ([string]::IsNullOrWhiteSpace($account)) {
        return New-SetupLauncherOperationResult -Operation ListRepositories -Provider github -SignedIn:$false
    }

    $repositories = @(
        Get-GitHubRepoList | ForEach-Object {
            [ordered]@{
                id            = [string]$_.nameWithOwner
                name          = [string]$_.nameWithOwner
                organization  = $null
                project       = $null
                repository    = [string]$_.name
                defaultBranch = if ($_.defaultBranchRef) { [string]$_.defaultBranchRef.name } else { $null }
            }
        }
    )

    return New-SetupLauncherOperationResult `
        -Operation ListRepositories `
        -Provider github `
        -SignedIn:$true `
        -Account $account `
        -Repositories $repositories
}

function Connect-GitHubLauncherAccount {
    # Signs in through GitHub CLI with the workflow scope needed by setup.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $account = Get-GitHubLauncherAccount
    if (-not [string]::IsNullOrWhiteSpace($account)) {
        return $account
    }

    $exitCode = Invoke-GitHubCliAuthenticationCommand `
        -Arguments @('auth', 'login', '--web', '--hostname', 'github.com', '--scopes', 'workflow') `
        -Status 'Waiting for GitHub sign-in in your browser...' `
        -ShowDeviceMessages
    if ($exitCode -ne 0) {
        throw 'GitHub authentication failed.'
    }

    $account = Get-GitHubLauncherAccount
    if ([string]::IsNullOrWhiteSpace($account)) {
        throw 'GitHub authentication succeeded but the account could not be read.'
    }
    return $account
}

function Get-AzDoLauncherAuthentication {
    # Returns cached Azure DevOps authentication without opening an interactive prompt.
    [CmdletBinding()]
    param([Parameter()][string]$TenantId)

    return Get-AuthToken `
        -ResourceUrl '499b84ac-1321-427f-aa17-267ca6975798' `
        -TenantId $TenantId `
        -SilentOnly
}

function Get-AzDoLauncherRepositories {
    <#
    .SYNOPSIS
        Returns cached Azure DevOps sign-in state and accessible repositories.
    .DESCRIPTION
        Uses only a silent token from the MSAL cache. When no cached token can be
        acquired, SignedIn is false and no provider calls are made. Each accessible
        organization is queried for projects and repositories; a failed organization
        is reported in Error while other organizations still return repositories.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The operation returns a repository collection; the launcher contract names the operation ListRepositories.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter()][string]$TenantId)

    $authentication = Get-AzDoLauncherAuthentication -TenantId $TenantId
    if (-not $authentication -or [string]::IsNullOrWhiteSpace([string]$authentication.AccessToken)) {
        return New-SetupLauncherOperationResult -Operation ListRepositories -Provider azdo -SignedIn:$false
    }

    $account = ''
    if ($authentication.Account -and -not [string]::IsNullOrWhiteSpace([string]$authentication.Account.Username)) {
        $account = [string]$authentication.Account.Username
    }

    try {
        $organizationData = Get-AzDoOrganizationList -AccessToken $authentication.AccessToken
    }
    catch {
        return New-SetupLauncherOperationResult `
            -Operation ListRepositories `
            -Provider azdo `
            -SignedIn:$true `
            -Account $account `
            -ErrorMessage $_.Exception.Message
    }

    $repositories = @()
    $errors = [System.Collections.Generic.List[string]]::new()
    $secureToken = [System.Net.NetworkCredential]::new('', $authentication.AccessToken).SecurePassword

    foreach ($organization in @($organizationData.Orgs)) {
        $organizationName = [string]$organization.accountName
        if ([string]::IsNullOrWhiteSpace($organizationName)) {
            continue
        }

        try {
            Set-VSTeamAccount -Account $organizationName -SecurePersonalAccessToken $secureToken -UseBearerToken -Force | Out-Null
            foreach ($project in @(Get-VSTeamProject | Sort-Object -Property name)) {
                $projectName = [string]$project.Name
                if ([string]::IsNullOrWhiteSpace($projectName)) {
                    continue
                }

                foreach ($repository in @(Get-VSTeamGitRepository -ProjectName $projectName | Sort-Object -Property name)) {
                    $repositoryName = [string]$repository.Name
                    if ([string]::IsNullOrWhiteSpace($repositoryName)) {
                        continue
                    }
                    $defaultBranch = [string](Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'defaultBranch')
                    $webUrl = [string](Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'webUrl')
                    $repositories += [ordered]@{
                        id            = "$organizationName/$projectName/$repositoryName"
                        name          = "$organizationName / $projectName / $repositoryName"
                        organization  = $organizationName
                        project       = $projectName
                        repository    = $repositoryName
                        defaultBranch = if ([string]::IsNullOrWhiteSpace($defaultBranch)) { $null } else { $defaultBranch }
                        webUrl        = if ([string]::IsNullOrWhiteSpace($webUrl)) { $null } else { $webUrl }
                    }
                }
            }
        }
        catch {
            $errors.Add("$organizationName`: $($_.Exception.Message)")
        }
    }

    return New-SetupLauncherOperationResult `
        -Operation ListRepositories `
        -Provider azdo `
        -SignedIn:$true `
        -Account $account `
        -Repositories $repositories `
        -ErrorMessage ($errors -join '; ')
}

function Connect-AzDoLauncherAccount {
    # Runs the normal Azure DevOps browser or device-code sign-in without setup changes.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][string]$TenantId)

    $authentication = Initialize-AzDoAuthentication -TenantId $TenantId
    $account = ''
    if ($authentication.AuthResult -and $authentication.AuthResult.Account) {
        $account = [string]$authentication.AuthResult.Account.Username
    }
    return $account
}
