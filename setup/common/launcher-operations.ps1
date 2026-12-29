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

    $fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $directory = [System.IO.Path]::GetDirectoryName($fullPath)
    if ([string]::IsNullOrWhiteSpace($directory)) {
        throw 'The launcher result path must name a file.'
    }
    $tempPath = "$fullPath.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        $json = ConvertTo-Json -InputObject $Payload -Depth 8
        $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($json)
        $stream = New-SetupPrivateFile -Path $tempPath
        try {
            $stream.Write($bytes, 0, $bytes.Length)
        }
        finally {
            $stream.Dispose()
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
    catch {
        Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
        throw
    }
}

function New-SetupLauncherOperationResult {
    # Creates the common result envelope used by sign-in and repository-list requests.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Returns an in-memory result object; it does not change provider or repository state.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][ValidateSet('SignIn', 'ListRepositories')][string]$Operation,
        [Parameter(Mandatory)][ValidateSet('github', 'azdo', 'gitlab')][string]$Provider,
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

function Get-SetupLauncherPrerequisite {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][ValidateSet('github', 'azdo', 'gitlab')][string]$Provider
    )

    $isWindowsHost = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
    $portableGitAvailable = $false
    if ($Provider -in @('azdo', 'gitlab') -and $isWindowsHost) {
        $portableGitPath = Join-Path `
            (Join-Path ([System.IO.Path]::GetTempPath()) 'ALM4Dataverse\Modules') `
            'Git\bin\git.exe'
        $portableGitAvailable = Test-Path -LiteralPath $portableGitPath -PathType Leaf
    }
    $portableGitHubCliAvailable = $false
    if ($Provider -eq 'github' -and $isWindowsHost) {
        $portableGitHubCliPath = Join-Path `
            (Join-Path ([System.IO.Path]::GetTempPath()) 'ALM4Dataverse\Modules') `
            'GitHubCLI\bin\gh.exe'
        $portableGitHubCliAvailable = Test-Path -LiteralPath $portableGitHubCliPath -PathType Leaf
    }
    $requirements = if ($Provider -eq 'github') {
        @(
            [ordered]@{ id = 'git'; name = 'Git'; command = 'git'; installableOnWindows = $false }
            [ordered]@{ id = 'gh'; name = 'GitHub CLI'; command = 'gh'; installableOnWindows = $true }
        )
    }
    elseif ($Provider -eq 'gitlab') {
        @(
            [ordered]@{ id = 'git'; name = 'Git'; command = 'git'; installableOnWindows = $true }
            [ordered]@{ id = 'glab'; name = 'GitLab CLI'; command = 'glab'; installableOnWindows = $false }
        )
    }
    else {
        @(
            [ordered]@{ id = 'git'; name = 'Git'; command = 'git'; installableOnWindows = $true }
        )
    }

    $prerequisites = @(
        foreach ($requirement in $requirements) {
            $application = Get-Command -Name $requirement.command -CommandType Application -ErrorAction SilentlyContinue |
                Select-Object -First 1
            $cachedApplicationAvailable = if ($requirement.id -eq 'git') {
                $portableGitAvailable
            }
            elseif ($requirement.id -eq 'gh') {
                $portableGitHubCliAvailable
            }
            else {
                $false
            }
            $prerequisiteAvailable = $null -ne $application -or $cachedApplicationAvailable
            $setupWillInstall = $isWindowsHost -and $requirement.installableOnWindows
            if ($Provider -in @('azdo', 'gitlab') -and $requirement.id -eq 'git') {
                $setupWillInstall = $setupWillInstall -and -not $portableGitAvailable
            }
            else {
                $setupWillInstall = $setupWillInstall -and -not $prerequisiteAvailable
            }
            [ordered]@{
                id                 = $requirement.id
                name               = $requirement.name
                command            = $requirement.command
                present            = $prerequisiteAvailable
                setupWillInstall   = $setupWillInstall
            }
        }
    )

    return [ordered]@{
        schemaVersion = 1
        product       = 'ALM4Dataverse'
        operation     = 'CheckPrerequisites'
        provider      = $Provider
        prerequisites = $prerequisites
    }
}

function Get-GitHubLauncherAccount {
    # Returns the authenticated GitHub login without prompting, or an empty string.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $user = Invoke-GitHubCliCapture -Arguments @('api', 'user', '--jq', '.login')
    if ($user.ExitCode -ne 0) {
        return ''
    }
    return (@($user.Output) -join [Environment]::NewLine).Trim()
}

function Get-GitHubLauncherAccountList {
    # Returns authenticated GitHub.com logins without exposing tokens.
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    $result = Invoke-GitHubCliCapture -Arguments @(
        'auth', 'status', '--hostname', 'github.com', '--json', 'hosts',
        '--jq', '.hosts["github.com"] | map(.login) | .[]'
    )
    $accounts = [string[]]@(
        $result.Output |
            ForEach-Object { ([string]$_).Trim() } |
            Where-Object { $_ -match '^[A-Za-z0-9](?:[A-Za-z0-9_]|-(?=[A-Za-z0-9])){0,38}$' } |
            Select-Object -Unique
    )
    if ($accounts.Count -gt 0 -or $result.ExitCode -eq 0) {
        return $accounts
    }

    $message = @($result.Output) -join [Environment]::NewLine
    if ($message -match '(?i)not logged into any GitHub hosts|no authentication token found') {
        return [string[]]@()
    }

    throw ("GitHub CLI could not list authenticated accounts. $message".Trim())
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
    param([Parameter()][switch]$SwitchAccount)

    if ($SwitchAccount) {
        $accounts = @(Get-GitHubLauncherAccountList)
        $account = ''
        if ($accounts.Count -gt 0) {
            $account = Get-GitHubLauncherAccount
            $menuItems = @($accounts | ForEach-Object { "Use existing GitHub account: $_" })
            $menuItems += 'Sign in with a different GitHub account'
            $choice = Select-FromMenu `
                -Title 'GitHub authentication' `
                -Items $menuItems `
                -PromptGuidanceLines @(
                    'Choose an authenticated GitHub account or sign in with a different account.',
                    'The selected account will be used to browse repositories and launch setup.'
                )
            if ($null -eq $choice) {
                throw 'No GitHub account option was selected.'
            }

            if ($choice -lt $accounts.Count) {
                $selectedAccount = $accounts[$choice]
                if ($selectedAccount -ine $account) {
                    $switchResult = Invoke-GitHubCliCapture -Arguments @(
                        'auth', 'switch', '--hostname', 'github.com', '--user', $selectedAccount
                    )
                    if ($switchResult.ExitCode -ne 0) {
                        $message = @($switchResult.Output) -join [Environment]::NewLine
                        throw ("GitHub account switch failed. $message".Trim())
                    }
                }

                $account = Get-GitHubLauncherAccount
                if ($account -ine $selectedAccount) {
                    throw 'GitHub CLI did not activate the selected account.'
                }
                return $account
            }

            $account = ''
        }
    }
    else {
        $account = Get-GitHubLauncherAccount
    }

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
    param(
        [Parameter()][string]$TenantId,
        [Parameter()][string]$PreferredUsername
    )

    if (-not [string]::IsNullOrWhiteSpace($PreferredUsername)) {
        $cachedAccounts = @(Get-AuthToken `
                -ResourceUrl '499b84ac-1321-427f-aa17-267ca6975798' `
                -TenantId $TenantId `
                -ListAccountsOnly)
        if (-not ($cachedAccounts | Where-Object { $_ -ieq $PreferredUsername })) {
            throw "The selected Azure account '$PreferredUsername' is no longer available. Switch accounts and try again."
        }
    }

    return Get-AuthToken `
        -ResourceUrl '499b84ac-1321-427f-aa17-267ca6975798' `
        -TenantId $TenantId `
        -PreferredUsername $PreferredUsername `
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
    param(
        [Parameter()][string]$TenantId,
        [Parameter()][string]$PreferredUsername
    )

    $authentication = Get-AzDoLauncherAuthentication -TenantId $TenantId -PreferredUsername $PreferredUsername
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

function Get-AzDoLauncherRepositoryRefs {
    <#
    .SYNOPSIS
        Lists branch and tag refs for one Azure DevOps repository using cached sign-in.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The operation returns a collection of refs for one repository.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][string]$TenantId,
        [Parameter()][string]$PreferredUsername,
        [Parameter(Mandatory)][string]$OrganizationName,
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$SharedRepository
    )

    try {
        $authentication = Get-AzDoLauncherAuthentication `
            -TenantId $TenantId `
            -PreferredUsername $PreferredUsername
    }
    catch {
        return [ordered]@{
            schemaVersion = 1
            product       = 'ALM4Dataverse'
            operation     = 'ListSharedRefs'
            provider      = 'azdo'
            signedIn      = $false
            account       = $null
            refs          = @()
            error         = $_.Exception.Message
        }
    }
    if (-not $authentication -or [string]::IsNullOrWhiteSpace([string]$authentication.AccessToken)) {
        return [ordered]@{
            schemaVersion = 1
            product       = 'ALM4Dataverse'
            operation     = 'ListSharedRefs'
            provider      = 'azdo'
            signedIn      = $false
            account       = $null
            refs          = @()
            error         = $null
        }
    }

    $secureToken = [System.Net.NetworkCredential]::new('', $authentication.AccessToken).SecurePassword
    Set-VSTeamAccount -Account $OrganizationName -SecurePersonalAccessToken $secureToken -UseBearerToken -Force | Out-Null
    $repository = @(Get-VSTeamGitRepository -ProjectName $ProjectName) |
        Where-Object { $_.Name -ieq $SharedRepository } |
        Select-Object -First 1
    if (-not $repository -or [string]::IsNullOrWhiteSpace([string]$repository.Id)) {
        throw "Shared repository '$SharedRepository' was not found or accessible in project '$ProjectName'."
    }

    $organizationSegment = [Uri]::EscapeDataString($OrganizationName)
    $projectSegment = [Uri]::EscapeDataString($ProjectName)
    $repositorySegment = [Uri]::EscapeDataString([string]$repository.Id)
    $url = "https://dev.azure.com/$organizationSegment/$projectSegment/_apis/git/repositories/$repositorySegment/refs?`$top=1000&api-version=7.1"
    $repositoryReferences = [System.Collections.Generic.List[object]]::new()
    $continuationToken = ''
    do {
        $pageUrl = $url
        if (-not [string]::IsNullOrWhiteSpace($continuationToken)) {
            $pageUrl += "&continuationToken=$([Uri]::EscapeDataString($continuationToken))"
        }

        $response = Invoke-WebRequest -Method Get -Uri $pageUrl -Headers @{
            Authorization = "Bearer $($authentication.AccessToken)"
        } -UseBasicParsing
        $page = ConvertFrom-Json -InputObject $response.Content
        foreach ($reference in @($page.value)) {
            $repositoryReferences.Add($reference)
        }
        $continuationToken = [string]$response.Headers['x-ms-continuationtoken']
    } while (-not [string]::IsNullOrWhiteSpace($continuationToken))

    $refs = @(
        foreach ($reference in $repositoryReferences) {
            $fullName = [string]$reference.name
            if ($fullName.StartsWith('refs/heads/', [StringComparison]::OrdinalIgnoreCase)) {
                $kind = 'branch'
                $name = $fullName.Substring('refs/heads/'.Length)
            }
            elseif ($fullName.StartsWith('refs/tags/', [StringComparison]::OrdinalIgnoreCase)) {
                $kind = 'tag'
                $name = $fullName.Substring('refs/tags/'.Length)
            }
            else {
                continue
            }

            if ([string]::IsNullOrWhiteSpace($name)) {
                continue
            }
            $isPrerelease = $kind -eq 'tag' -and $name -match '(?i)(^|/)[v]?\d+\.\d+\.\d+-[0-9a-z]'
            $version = if ($kind -eq 'tag' -and $name -match '^v\d') { $name.Substring(1) } else { $name }
            [ordered]@{
                version      = $version
                tag          = $fullName
                kind         = $kind
                isPrerelease = $isPrerelease
                publishedAt  = $null
            }
        }
    )

    return [ordered]@{
        schemaVersion = 1
        product       = 'ALM4Dataverse'
        operation     = 'ListSharedRefs'
        provider      = 'azdo'
        signedIn      = $true
        account       = if ($authentication.Account -and -not [string]::IsNullOrWhiteSpace([string]$authentication.Account.Username)) {
            [string]$authentication.Account.Username
        } else {
            $null
        }
        refs          = $refs
        error         = $null
    }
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
