function ConvertTo-SharedRepositoryUpstreamRepositoryName {
    <#
    .SYNOPSIS
        Normalizes an upstream GitHub repository setting to owner/repository form.
    .DESCRIPTION
        Accepts owner/repository names and github.com HTTPS, SSH or shorthand URLs.
        Blank input returns Default so callers can pass an optional override or a
        fallback discovered from tracking configuration. Throws for other input.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyString()][AllowNull()][string]$Value,
        [Parameter()][string]$Default = 'ALM4Dataverse/ALM4Dataverse'
    )

    $trimmed = if ($null -eq $Value) { '' } else { $Value.Trim() }
    if ([string]::IsNullOrWhiteSpace($trimmed)) {
        $trimmed = $Default.Trim()
    }
    if ($trimmed -match '^(?<owner>[A-Za-z0-9_.-]{1,100})/(?<repository>[A-Za-z0-9_.-]{1,100})$') {
        # A Git clone URL shorthand such as owner/repository.git is accepted so callers can
        # paste either form; the .git suffix is not part of the repository name.
        $repositoryName = $Matches['repository'] -replace '\.git$', ''
        if (-not [string]::IsNullOrWhiteSpace($repositoryName)) {
            return "$($Matches['owner'])/$repositoryName"
        }
    }
    if ($trimmed -match 'github\.com[:/]+([A-Za-z0-9_.-]{1,100})/([A-Za-z0-9_.-]{1,100}?)(?:\.git)?/?$') {
        return "$($Matches[1])/$($Matches[2])"
    }
    throw "Upstream repository '$Value' must be a GitHub owner/repository name or github.com URL."
}

function ConvertTo-SharedRepositoryUpstreamGitSource {
    <#
    .SYNOPSIS
        Returns the HTTPS Git URL used to fetch an upstream GitHub repository.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryFullName
    )

    $normalized = ConvertTo-SharedRepositoryUpstreamRepositoryName -Value $RepositoryFullName
    return "https://github.com/$normalized.git"
}

function ConvertTo-SharedRepositoryReleaseVersion {
    <#
    .SYNOPSIS
        Parses an upstream release tag into an ordered version value.
    .DESCRIPTION
        Mirrors the version ordering used by upstream release tracking: two to four
        numeric parts with an optional leading v, optional SemVer prerelease label and
        optional build metadata. Returns $null for tags that are not versions, including
        numeric parts too large for a .NET version.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Tag
    )

    $pattern = '^v?(?<numbers>\d+(\.\d+){1,3})(-(?<label>[0-9A-Za-z.-]+))?(\+[0-9A-Za-z.-]+)?$'
    $match = [regex]::Match($Tag, $pattern)
    if (-not $match.Success) {
        return $null
    }

    # Parse as long first: a tag with an oversized component must be rejected like any other
    # unreadable tag instead of throwing from the version constructor or the int cast.
    $numbers = [System.Collections.Generic.List[long]]::new()
    foreach ($part in $match.Groups['numbers'].Value.Split('.')) {
        [long]$number = 0
        if (-not [long]::TryParse($part, [ref]$number) -or $number -gt [int]::MaxValue) {
            return $null
        }
        $numbers.Add($number)
    }
    $paddedNumbers = @($numbers) + @(0L, 0L, 0L) | Select-Object -First 4
    return [pscustomobject]@{
        Version         = [version]::new([int]$paddedNumbers[0], [int]$paddedNumbers[1], [int]$paddedNumbers[2], [int]$paddedNumbers[3])
        PreReleaseLabel = $match.Groups['label'].Value
    }
}

function Compare-SharedRepositoryPreReleaseLabel {
    <#
    .SYNOPSIS
        Orders two SemVer prerelease labels using dot-separated identifier rules.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][string]$Left,
        [Parameter(Mandatory)][string]$Right
    )

    $leftIdentifiers = $Left.Split('.')
    $rightIdentifiers = $Right.Split('.')
    $sharedCount = [Math]::Min($leftIdentifiers.Count, $rightIdentifiers.Count)
    for ($index = 0; $index -lt $sharedCount; $index++) {
        $leftIdentifier = $leftIdentifiers[$index]
        $rightIdentifier = $rightIdentifiers[$index]
        $leftIsNumeric = $leftIdentifier -match '^\d+$'
        $rightIsNumeric = $rightIdentifier -match '^\d+$'
        if ($leftIsNumeric -and $rightIsNumeric) {
            $order = ([bigint]$leftIdentifier).CompareTo([bigint]$rightIdentifier)
        }
        elseif ($leftIsNumeric) {
            return -1
        }
        elseif ($rightIsNumeric) {
            return 1
        }
        else {
            $order = [string]::CompareOrdinal($leftIdentifier, $rightIdentifier)
        }
        if ($order -ne 0) {
            return [Math]::Sign($order)
        }
    }
    return $leftIdentifiers.Count.CompareTo($rightIdentifiers.Count)
}

function Compare-SharedRepositoryRelease {
    <#
    .SYNOPSIS
        Orders two parsed release records by version, with stable releases above prereleases.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Left,
        [Parameter(Mandatory)][pscustomobject]$Right
    )

    $versionOrder = $Left.Version.CompareTo($Right.Version)
    if ($versionOrder -ne 0) {
        return [Math]::Sign($versionOrder)
    }
    $leftIsStable = [string]::IsNullOrEmpty($Left.PreReleaseLabel)
    $rightIsStable = [string]::IsNullOrEmpty($Right.PreReleaseLabel)
    if ($leftIsStable -and $rightIsStable) { return 0 }
    if ($leftIsStable) { return 1 }
    if ($rightIsStable) { return -1 }
    return Compare-SharedRepositoryPreReleaseLabel -Left $Left.PreReleaseLabel -Right $Right.PreReleaseLabel
}

function New-SharedRepositoryReleaseRecord {
    <#
    .SYNOPSIS
        Builds the release object used by setup's upstream version picker.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Constructs an in-memory release record only.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$UpstreamRepository,
        [Parameter(Mandatory)][string]$Tag,
        [Parameter()][bool]$IsPrerelease = $false
    )

    $parsed = ConvertTo-SharedRepositoryReleaseVersion -Tag $Tag
    if ($null -eq $parsed) {
        return $null
    }
    return [pscustomobject]@{
        Tag             = $Tag
        Version         = $parsed.Version
        PreReleaseLabel = $parsed.PreReleaseLabel
        IsPrerelease    = $IsPrerelease -or -not [string]::IsNullOrEmpty($parsed.PreReleaseLabel)
        NotesUrl        = 'https://github.com/{0}/releases/tag/{1}' -f $UpstreamRepository, [uri]::EscapeDataString($Tag)
    }
}

function Get-SharedRepositoryUpstreamRelease {
    <#
    .SYNOPSIS
        Lists published GitHub releases of an upstream repository, oldest first.
    .DESCRIPTION
        Uses the GitHub REST API directly so GitHub and Azure DevOps setup can share
        the same release discovery. Token is optional and is sent only to GitHub's API.
        Draft releases and tags that are not version-like are skipped.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$UpstreamRepository,
        [Parameter()][string]$Token = ''
    )

    $headers = @{
        Accept                 = 'application/vnd.github+json'
        'X-GitHub-Api-Version' = '2022-11-28'
    }
    if (-not [string]::IsNullOrWhiteSpace($Token)) {
        $headers.Authorization = "Bearer $Token"
    }
    try {
        $published = @(
            foreach ($page in Invoke-RestMethod -Uri "https://api.github.com/repos/$UpstreamRepository/releases?per_page=100" -Headers $headers -FollowRelLink) {
                foreach ($item in @($page)) { $item }
            }
        )
    }
    catch {
        throw "Could not list the releases of upstream repository '$UpstreamRepository'. $($_.Exception.Message)"
    }

    $releases = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($item in $published | Where-Object { $null -ne $_ -and -not $_.draft }) {
        $release = New-SharedRepositoryReleaseRecord -UpstreamRepository $UpstreamRepository -Tag ([string]$item.tag_name) -IsPrerelease ([bool]$item.prerelease)
        if ($null -eq $release) {
            Write-Warning "Skipping upstream release '$($item.tag_name)': its tag is not a recognised version."
            continue
        }
        $releases.Add($release)
    }
    $releases.Sort([Comparison[pscustomobject]] { param($left, $right) Compare-SharedRepositoryRelease -Left $left -Right $right })
    return $releases.ToArray()
}

function Get-SharedRepositoryUpstreamReadToken {
    <#
    .SYNOPSIS
        Returns a GitHub login token that setup may try for a private upstream API call.
    .DESCRIPTION
        Checks GH_TOKEN and GITHUB_TOKEN, then asks the GitHub CLI for its token when
        allowed. It does not read UPSTREAM_READ_TOKEN; callers apply that explicit
        upstream read token first so an anonymous public lookup remains possible.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][switch]$AllowGhCli
    )

    foreach ($name in @('GH_TOKEN', 'GITHUB_TOKEN')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($value)) {
            return $value.Trim()
        }
    }
    if ($AllowGhCli -and (Get-Command -Name gh -CommandType Application -ErrorAction SilentlyContinue)) {
        try {
            $token = (& gh auth token 2>$null | Select-Object -First 1)
            if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($token)) {
                return ([string]$token).Trim()
            }
        }
        catch {
            Write-Verbose 'Could not read the GitHub CLI token for the upstream API lookup.'
        }
    }
    return ''
}

function Invoke-SharedRepositoryGitHubCliCapture {
    <#
    .SYNOPSIS
        Captures gh output and exit code with optional temporary environment overrides.
    .DESCRIPTION
        Applies EnvironmentOverrides only for the native call and restores every
        variable afterwards. A null override removes the variable, which lets
        isolated GitHub CLI sign-in ignore GH_TOKEN or GITHUB_TOKEN from the main
        setup process.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter()][hashtable]$EnvironmentOverrides = @{}
    )

    $savedEnvironment = @{}
    foreach ($name in @($EnvironmentOverrides.Keys)) {
        $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        [Environment]::SetEnvironmentVariable($name, $EnvironmentOverrides[$name], 'Process')
    }
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = @(& gh @Arguments 2>&1)
        $exitCode = [int]$LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
        foreach ($name in $savedEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
        }
    }

    return [pscustomobject]@{
        Output   = $output
        ExitCode = $exitCode
    }
}

function Get-SharedRepositoryUpstreamGitHubAccountList {
    <#
    .SYNOPSIS
        Lists stored GitHub CLI logins without changing the active account.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The function returns the list of stored GitHub logins.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    if (-not (Get-Command -Name gh -CommandType Application -ErrorAction SilentlyContinue)) {
        return [string[]]@()
    }
    $cleanEnvironment = @{ GH_TOKEN = $null; GITHUB_TOKEN = $null; GH_ENTERPRISE_TOKEN = $null }
    $result = Invoke-SharedRepositoryGitHubCliCapture `
        -Arguments @('auth', 'status', '--hostname', 'github.com', '--json', 'hosts', '--jq', '.hosts["github.com"] | map(.login) | .[]') `
        -EnvironmentOverrides $cleanEnvironment
    if ($result.ExitCode -ne 0) {
        return [string[]]@()
    }
    return [string[]]@(
        $result.Output |
            ForEach-Object { ([string]$_).Trim() } |
            Where-Object { $_ -match '^[A-Za-z0-9](?:[A-Za-z0-9_]|-(?=[A-Za-z0-9])){0,38}$' } |
            Select-Object -Unique
    )
}

function Get-SharedRepositoryUpstreamGitHubTokenForAccount {
    <#
    .SYNOPSIS
        Returns a stored GitHub CLI token for one account without switching the active login.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Account)

    if (-not (Get-Command -Name gh -CommandType Application -ErrorAction SilentlyContinue)) {
        return ''
    }
    $cleanEnvironment = @{ GH_TOKEN = $null; GITHUB_TOKEN = $null; GH_ENTERPRISE_TOKEN = $null }
    $result = Invoke-SharedRepositoryGitHubCliCapture `
        -Arguments @('auth', 'token', '--hostname', 'github.com', '--user', $Account) `
        -EnvironmentOverrides $cleanEnvironment
    if ($result.ExitCode -ne 0) {
        return ''
    }
    return (@($result.Output) -join [Environment]::NewLine).Trim()
}

function Invoke-SharedRepositoryUpstreamGitHubLoginProcess {
    <#
    .SYNOPSIS
        Runs a GitHub CLI sign-in command with isolated environment and browser device messages.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter()][hashtable]$EnvironmentOverrides = @{},
        [Parameter(Mandatory)][string]$Status
    )

    $savedEnvironment = @{}
    foreach ($name in @($EnvironmentOverrides.Keys)) {
        $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        [Environment]::SetEnvironmentVariable($name, $EnvironmentOverrides[$name], 'Process')
    }
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $webHost = $null
        if (Get-Command -Name Get-SetupWebHost -ErrorAction SilentlyContinue) {
            $webHost = Get-SetupWebHost
        }
        if ($null -eq $webHost) {
            & gh @Arguments 2>&1 | ForEach-Object { Microsoft.PowerShell.Utility\Write-Host ([string]$_) }
            return [int]$LASTEXITCODE
        }

        Publish-SetupWebBusy -Message $Status
        $deviceLines = [System.Collections.Generic.List[string]]::new()
        Publish-SetupWebDeviceCode -Message ''
        try {
            & gh @Arguments 2>&1 | ForEach-Object {
                $line = [string]$_
                Write-Host $line
                $cleanLine = ([regex]::Replace($line, '\x1b\[[0-9;?]*[ -/]*[@-~]', '')).Trim()
                if ([string]::IsNullOrWhiteSpace($cleanLine)) {
                    return
                }
                if ($cleanLine -match 'one-time code|verification code|open this url|continue in your web browser|github\.com/login/device') {
                    $deviceLines.Add($cleanLine)
                    if ($deviceLines.Count -gt 6) {
                        $deviceLines.RemoveAt(0)
                    }
                    Publish-SetupWebDeviceCode -Message ($deviceLines -join [Environment]::NewLine)
                }
            }
            return [int]$LASTEXITCODE
        }
        finally {
            Publish-SetupWebDeviceCode -Message ''
            Publish-SetupWebBusy -Message 'Completing GitHub sign-in...'
        }
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
        foreach ($name in $savedEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
        }
    }
}

function Invoke-SharedRepositoryUpstreamGitHubBrowserSignIn {
    <#
    .SYNOPSIS
        Signs in to GitHub in an isolated configuration directory for upstream access.
    .DESCRIPTION
        Runs the same browser-based GitHub CLI sign-in used for setup, but stores the
        token only in a temporary GH_CONFIG_DIR with insecure storage enabled. The
        main setup GitHub login and credential store are left unchanged. The temporary
        directory is removed after the token has been read.
    .OUTPUTS
        PSCustomObject with Account and Token.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if (-not (Get-Command -Name gh -CommandType Application -ErrorAction SilentlyContinue)) {
        throw 'GitHub CLI (gh) is required to sign in to a private upstream repository. Install GitHub CLI from https://cli.github.com/ and rerun setup.'
    }
    $configDirectory = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-UpstreamGitHub-" + [guid]::NewGuid().ToString('n'))
    New-DirectoryIfMissing -Path $configDirectory
    $isolatedEnvironment = @{
        GH_CONFIG_DIR         = $configDirectory
        GH_TOKEN              = $null
        GITHUB_TOKEN          = $null
        GH_ENTERPRISE_TOKEN   = $null
    }
    try {
        Write-Host 'Opening GitHub sign-in for upstream access...' -ForegroundColor Yellow
        $loginExitCode = Invoke-SharedRepositoryUpstreamGitHubLoginProcess `
            -Arguments @('auth', 'login', '--web', '--hostname', 'github.com', '--git-protocol', 'https', '--scopes', 'workflow', '--insecure-storage') `
            -EnvironmentOverrides $isolatedEnvironment `
            -Status 'Waiting for GitHub sign-in for upstream access in your browser...'
        if ($loginExitCode -ne 0) {
            throw 'GitHub authentication failed.'
        }
        $accountResult = Invoke-SharedRepositoryGitHubCliCapture -Arguments @('api', 'user', '--jq', '.login') -EnvironmentOverrides $isolatedEnvironment
        $account = ''
        if ($accountResult.ExitCode -eq 0) {
            $account = (@($accountResult.Output) -join [Environment]::NewLine).Trim()
        }
        $tokenResult = Invoke-SharedRepositoryGitHubCliCapture -Arguments @('auth', 'token', '--hostname', 'github.com') -EnvironmentOverrides $isolatedEnvironment
        $token = if ($tokenResult.ExitCode -eq 0) { (@($tokenResult.Output) -join [Environment]::NewLine).Trim() } else { '' }
        if ([string]::IsNullOrWhiteSpace($token)) {
            throw 'GitHub authentication failed: the signed-in token could not be read.'
        }
        return [pscustomobject]@{ Account = $account; Token = $token }
    }
    finally {
        if (Test-Path -LiteralPath $configDirectory) {
            try { Remove-Item -LiteralPath $configDirectory -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the temporary GitHub sign-in configuration; continuing cleanup.' }
        }
    }
}

function Read-SharedRepositoryUpstreamGitHubAuthentication {
    <#
    .SYNOPSIS
        Prompts to reuse an existing GitHub login or sign in for upstream access.
    .DESCRIPTION
        Lists stored GitHub CLI logins and offers to reuse one or sign in with a
        different account. The selected login is used only for upstream access.
    .OUTPUTS
        PSCustomObject with Kind Account or SignIn and optional Account.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$UpstreamRepository,
        [Parameter()][string]$ErrorMessage = '',
        [Parameter()][string]$Notice = '',
        [Parameter()][string]$PromptGuidanceDocRelativePath = 'docs/usage/shared-repository.md#update-from-an-older-fork-or-a-private-upstream',
        [Parameter()][string]$PromptGuidanceRef = ''
    )

    $accounts = @(Get-SharedRepositoryUpstreamGitHubAccountList)
    $guidanceLines = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($Notice)) { $guidanceLines.Add($Notice) }
    if (-not [string]::IsNullOrWhiteSpace($ErrorMessage)) { $guidanceLines.Add($ErrorMessage) }
    $guidanceLines.Add("Choose an existing GitHub login that can read '$UpstreamRepository', or sign in with a different account.")
    $guidanceLines.Add('This login is used only for the upstream repository; the GitHub login used for the rest of setup is not changed.')

    if ($accounts.Count -eq 0) {
        Write-Host 'Not logged in to GitHub for upstream access. Opening browser for authentication...' -ForegroundColor Yellow
        return [pscustomobject]@{ Kind = 'SignIn'; Account = '' }
    }

    $menuItems = @($accounts | ForEach-Object { "Use existing GitHub login: $_" })
    $menuItems += 'Sign in with a different GitHub account'
    $selection = Select-FromMenu `
        -Title "GitHub authentication for upstream repository '$UpstreamRepository'" `
        -Items $menuItems `
        -PromptGuidanceLines $guidanceLines.ToArray() `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef
    if ($null -eq $selection) {
        Request-SetupWizardBack
    }
    if ([int]$selection -lt $accounts.Count) {
        return [pscustomobject]@{ Kind = 'Account'; Account = [string]$accounts[[int]$selection] }
    }
    return [pscustomobject]@{ Kind = 'SignIn'; Account = '' }
}

function Resolve-SharedRepositoryUpstreamRelease {
    <#
    .SYNOPSIS
        Lists upstream releases, using an existing or isolated GitHub login for private upstreams.
    .DESCRIPTION
        An explicit UPSTREAM_READ_TOKEN is tried first. Otherwise setup tries the
        public GitHub API anonymously, then the current GitHub login when allowed,
        and finally offers to reuse another stored GitHub login or sign in with a
        different GitHub account without changing the main setup login. The returned
        Token is empty when anonymous access worked, so callers can reuse it for Git
        fetches only when the upstream required authentication.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$UpstreamRepository,
        [Parameter()][string]$ExistingToken = '',
        [Parameter()][switch]$AllowLoginToken,
        [Parameter()][string]$PromptGuidanceDocRelativePath = 'docs/usage/shared-repository.md#update-from-an-older-fork-or-a-private-upstream',
        [Parameter()][string]$PromptGuidanceRef = ''
    )

    if (-not [string]::IsNullOrWhiteSpace($ExistingToken)) {
        $releases = Get-SharedRepositoryUpstreamRelease -UpstreamRepository $UpstreamRepository -Token $ExistingToken
        return [pscustomobject]@{ Releases = @($releases); Token = $ExistingToken.Trim(); PromptedToken = $false; Account = '' }
    }

    $environmentToken = [Environment]::GetEnvironmentVariable('UPSTREAM_READ_TOKEN')
    if (-not [string]::IsNullOrWhiteSpace($environmentToken)) {
        $releases = Get-SharedRepositoryUpstreamRelease -UpstreamRepository $UpstreamRepository -Token $environmentToken.Trim()
        return [pscustomobject]@{ Releases = @($releases); Token = $environmentToken.Trim(); PromptedToken = $false; Account = '' }
    }

    try {
        $releases = Get-SharedRepositoryUpstreamRelease -UpstreamRepository $UpstreamRepository
        return [pscustomobject]@{ Releases = @($releases); Token = ''; PromptedToken = $false; Account = '' }
    }
    catch {
        $anonymousError = $_.Exception.Message
    }

    $loginToken = Get-SharedRepositoryUpstreamReadToken -AllowGhCli:$AllowLoginToken
    if (-not [string]::IsNullOrWhiteSpace($loginToken)) {
        try {
            $releases = Get-SharedRepositoryUpstreamRelease -UpstreamRepository $UpstreamRepository -Token $loginToken
            return [pscustomobject]@{ Releases = @($releases); Token = $loginToken; PromptedToken = $false; Account = '' }
        }
        catch {
            Write-Verbose "The GitHub login could not read upstream repository '$UpstreamRepository': $($_.Exception.Message)"
        }
    }

    $notice = ''
    while ($true) {
        $selection = Read-SharedRepositoryUpstreamGitHubAuthentication `
            -UpstreamRepository $UpstreamRepository `
            -ErrorMessage $anonymousError `
            -Notice $notice `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef
        $account = ''
        $token = ''
        if ($selection.Kind -eq 'Account') {
            $account = [string]$selection.Account
            $token = Get-SharedRepositoryUpstreamGitHubTokenForAccount -Account $account
            if ([string]::IsNullOrWhiteSpace($token)) {
                $notice = "GitHub login '$account' has no reusable token. Choose another login or sign in again."
                continue
            }
        }
        else {
            $signedIn = Invoke-SharedRepositoryUpstreamGitHubBrowserSignIn
            $account = [string]$signedIn.Account
            $token = [string]$signedIn.Token
        }
        try {
            $releases = Get-SharedRepositoryUpstreamRelease -UpstreamRepository $UpstreamRepository -Token $token
            return [pscustomobject]@{ Releases = @($releases); Token = $token; PromptedToken = $true; Account = $account }
        }
        catch {
            $accountLabel = if ([string]::IsNullOrWhiteSpace($account)) { 'The signed-in GitHub account' } else { "GitHub login '$account'" }
            $notice = "$accountLabel could not read upstream repository '$UpstreamRepository'. $($_.Exception.Message)"
        }
    }
}

function ConvertFrom-SharedRepositoryTrackingMetadataJson {
    <#
    .SYNOPSIS
        Parses the committed upstream tracking state file content.
    .DESCRIPTION
        Returns the upstream repository and tag when the JSON has both string fields;
        unreadable or incomplete content returns $null so setup can fall back to other
        discovery or prompt the user.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowEmptyString()][AllowNull()][string]$JsonContent
    )

    if ([string]::IsNullOrWhiteSpace($JsonContent)) {
        return $null
    }
    try {
        $state = $JsonContent | ConvertFrom-Json
    }
    catch {
        return $null
    }
    $upstreamRepository = [string](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'upstreamRepository')
    $tag = [string](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'tag')
    if ([string]::IsNullOrWhiteSpace($upstreamRepository) -and [string]::IsNullOrWhiteSpace($tag)) {
        return $null
    }
    return [pscustomobject]@{
        UpstreamRepository = $upstreamRepository.Trim()
        Tag                = $tag.Trim()
    }
}

function Read-SharedRepositoryTrackingMetadataFile {
    <#
    .SYNOPSIS
        Reads .github/upstream-release.json from a local repository checkout, if present.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowEmptyString()][string]$RepositoryRoot = ''
    )

    if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
        return $null
    }
    $path = Join-Path (Join-Path $RepositoryRoot '.github') 'upstream-release.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return $null
    }
    try {
        return ConvertFrom-SharedRepositoryTrackingMetadataJson -JsonContent ([System.IO.File]::ReadAllText($path))
    }
    catch {
        Write-Verbose "Could not read '$path': $($_.Exception.Message)"
        return $null
    }
}

function Get-SharedRepositoryCurrentReleaseSourceText {
    <#
    .SYNOPSIS
        Formats the source that identified the shared copy's current upstream release.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][string]$Source = '')

    switch ($Source) {
        'StateFile' { return 'the .github/upstream-release.json tracking metadata' }
        'History' { return "upstream release tags in the shared copy's history" }
        'RunningSetup' { return 'the running setup version' }
        default { return 'the shared copy metadata' }
    }
}

function Get-SharedRepositoryCurrentUpstreamRelease {
    <#
    .SYNOPSIS
        Determines which upstream release a shared copy already contains.
    .DESCRIPTION
        Prefers the tag recorded in tracking metadata that names the selected upstream.
        Otherwise calls FindHistoryTag, which inspects upstream tag commits in the copy's
        history. When neither finds a version, the running setup ref is used as a
        fallback baseline. The returned Tag and Release are empty when no baseline can be
        parsed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowEmptyCollection()][pscustomobject[]]$Releases = @(),
        [Parameter()][string]$UpstreamRepository = '',
        [Parameter()][string]$StateFileUpstreamRepository = '',
        [Parameter()][string]$StateFileTag = '',
        [Parameter()][string]$FallbackTag = '',
        [Parameter()][AllowEmptyString()][string]$UpstreamAccessToken = '',
        [Parameter()][AllowNull()][scriptblock]$FindHistoryTag = $null
    )

    $stateMatchesUpstream = [string]::IsNullOrWhiteSpace($StateFileUpstreamRepository) -or
        [string]::IsNullOrWhiteSpace($UpstreamRepository) -or
        $StateFileUpstreamRepository -ieq $UpstreamRepository
    if ($stateMatchesUpstream -and -not [string]::IsNullOrWhiteSpace($StateFileTag)) {
        $release = $Releases | Where-Object Tag -CEQ $StateFileTag | Select-Object -First 1
        if ($null -eq $release) {
            $release = New-SharedRepositoryReleaseRecord -UpstreamRepository $UpstreamRepository -Tag $StateFileTag
        }
        if ($null -ne $release) {
            return [pscustomobject]@{ Tag = $StateFileTag; Release = $release; Source = 'StateFile' }
        }
    }
    if ($null -ne $FindHistoryTag -and @($Releases).Count -gt 0) {
        $historyTag = [string](& $FindHistoryTag $Releases $UpstreamAccessToken $UpstreamRepository)
        if (-not [string]::IsNullOrWhiteSpace($historyTag)) {
            $release = $Releases | Where-Object Tag -CEQ $historyTag | Select-Object -First 1
            if ($null -eq $release) {
                $release = New-SharedRepositoryReleaseRecord -UpstreamRepository $UpstreamRepository -Tag $historyTag
            }
            if ($null -ne $release) {
                return [pscustomobject]@{ Tag = $historyTag; Release = $release; Source = 'History' }
            }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($FallbackTag)) {
        $fallbackRelease = New-SharedRepositoryReleaseRecord -UpstreamRepository $UpstreamRepository -Tag $FallbackTag
        if ($null -ne $fallbackRelease) {
            return [pscustomobject]@{ Tag = $FallbackTag; Release = $fallbackRelease; Source = 'RunningSetup' }
        }
    }
    return [pscustomobject]@{ Tag = ''; Release = $null; Source = 'None' }
}

function Get-SharedRepositorySelectableRelease {
    <#
    .SYNOPSIS
        Orders upstream releases for the version picker with the latest stable release first.
    .DESCRIPTION
        Releases after CurrentTag are returned when CurrentTag parses as a version.
        Prereleases are always included, marked through IsPrerelease, and the latest
        stable release is placed first so selecting the default returns it. Remaining
        releases follow newest first. IncludeAll ignores CurrentTag, which create mode
        uses to seed a new repository from any published upstream release.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][pscustomobject[]]$Releases = @(),
        [Parameter()][string]$CurrentTag = '',
        [Parameter()][switch]$IncludeAll
    )

    $currentRelease = if (-not [string]::IsNullOrWhiteSpace($CurrentTag)) {
        New-SharedRepositoryReleaseRecord -UpstreamRepository 'upstream' -Tag $CurrentTag
    }
    else {
        $null
    }
    $eligible = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($release in @($Releases)) {
        if (-not $IncludeAll -and $null -ne $currentRelease -and (Compare-SharedRepositoryRelease -Left $release -Right $currentRelease) -le 0) {
            continue
        }
        $eligible.Add($release)
    }
    if ($eligible.Count -eq 0) {
        return @()
    }

    $eligible.Sort([Comparison[pscustomobject]] { param($left, $right) Compare-SharedRepositoryRelease -Left $right -Right $left })
    $default = $eligible | Where-Object { -not $_.IsPrerelease } | Select-Object -First 1
    if ($null -eq $default) {
        $default = $eligible[0]
    }
    $ordered = [System.Collections.Generic.List[pscustomobject]]::new()
    $ordered.Add($default)
    foreach ($release in $eligible) {
        if ($release.Tag -cne $default.Tag) {
            $ordered.Add($release)
        }
    }
    return $ordered.ToArray()
}

function Select-SharedRepositoryUpstreamRelease {
    <#
    .SYNOPSIS
        Shows the available upstream releases and returns the chosen tag.
    .DESCRIPTION
        Returns the only tag without a menu when one release is available. Otherwise
        renders a table with Version and Type columns; the first row is the default
        latest stable release. Escape or Back navigates to the previous setup menu.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][pscustomobject[]]$Releases,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][string[]]$PromptGuidanceLines = @(),
        [Parameter()][string]$PromptGuidanceDocRelativePath = 'docs/usage/shared-repository.md#update-from-an-older-fork-or-a-private-upstream',
        [Parameter()][string]$PromptGuidanceRef = ''
    )

    if ($Releases.Count -eq 0) {
        return ''
    }
    if ($Releases.Count -eq 1) {
        return [string]$Releases[0].Tag
    }
    $items = [System.Collections.Generic.List[string]]::new()
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($release in $Releases) {
        $type = if ($release.IsPrerelease) { 'Prerelease' } else { 'Stable' }
        $items.Add("$($release.Tag) ($type)")
        $rows.Add([pscustomobject]@{ Cells = @([string]$release.Tag, $type); CanEdit = $false })
    }
    $selection = Select-FromMenu `
        -Title $Title `
        -Items $items.ToArray() `
        -MenuSections @(
            [pscustomobject]@{
                Title      = 'Upstream releases'
                StartIndex = 0
                ItemCount  = $items.Count
                Columns    = @('Version', 'Type')
                Rows       = $rows.ToArray()
            }
        ) `
        -PromptGuidanceLines $PromptGuidanceLines `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef
    if ($null -eq $selection) {
        Request-SetupWizardBack
    }
    return [string]$Releases[[int]$selection].Tag
}

function Find-SharedRepositoryUpstreamHistoryTag {
    <#
    .SYNOPSIS
        Returns the newest release tag whose commit is in a repository branch's history.
    .DESCRIPTION
        Expects the caller to fetch upstream tags under TagRefRoot in RepositoryPath
        without adding them to the fork's own tags. Checks releases newest first and
        returns the first tag that resolves to a commit reachable from HEAD.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryPath,
        [Parameter()][AllowEmptyCollection()][pscustomobject[]]$Releases = @(),
        [Parameter()][string]$TagRefRoot = 'refs/setup-upstream-tags'
    )

    $ordered = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($release in @($Releases)) { $ordered.Add($release) }
    $ordered.Sort([Comparison[pscustomobject]] { param($left, $right) Compare-SharedRepositoryRelease -Left $right -Right $left })
    foreach ($release in $ordered) {
        $ref = "$TagRefRoot/$($release.Tag)"
        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $commit = (& git -C $RepositoryPath rev-parse --verify --quiet "$ref^{commit}" 2>$null | Select-Object -First 1)
            if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($commit)) {
                continue
            }
            & git -C $RepositoryPath merge-base --is-ancestor ([string]$commit).Trim() HEAD 2>$null | Out-Null
            if ($LASTEXITCODE -eq 0) {
                return [string]$release.Tag
            }
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
    }
    return ''
}

function Get-SharedRepositoryUpstreamGitAuthArguments {
    <#
    .SYNOPSIS
        Builds per-command Git arguments that authenticate only GitHub upstream fetches.
    .DESCRIPTION
        Returns -c arguments with a host-scoped extraheader for https://github.com so
        the upstream read token never enters a remote URL, Git configuration file or
        command output. Empty token or non-GitHub sources return no arguments.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The function returns the list of arguments for one Git command.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowEmptyString()][string]$UpstreamGitSource = '',
        [Parameter()][AllowEmptyString()][string]$AccessToken = ''
    )

    if ([string]::IsNullOrWhiteSpace($AccessToken) -or [string]::IsNullOrWhiteSpace($UpstreamGitSource)) {
        return [string[]]@()
    }
    $source = $UpstreamGitSource.Trim()
    if ($source -notmatch 'github\.com' -and $source -notmatch '^[^/\s]+/[^/\s]+$') {
        return [string[]]@()
    }
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes("x-access-token:$($AccessToken.Trim())"))
    return [string[]]@('-c', "http.https://github.com/.extraheader=AUTHORIZATION: basic $encoded")
}

function Read-SharedRepositoryUpstreamRepositoryName {
    <#
    .SYNOPSIS
        Prompts for the upstream repository with a detected default and validates it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$DetectedRepository = '',
        [Parameter()][string]$PreferredRepository = '',
        [Parameter()][string]$FallbackRepository = 'ALM4Dataverse/ALM4Dataverse',
        [Parameter()][string]$PromptGuidanceDocRelativePath = 'docs/usage/shared-repository.md#update-from-an-older-fork-or-a-private-upstream',
        [Parameter()][string]$PromptGuidanceRef = ''
    )

    $fallback = ConvertTo-SharedRepositoryUpstreamRepositoryName -Value $FallbackRepository
    $hasDetectedRepository = -not [string]::IsNullOrWhiteSpace($DetectedRepository)
    $default = $fallback
    if ($hasDetectedRepository) {
        try {
            $default = ConvertTo-SharedRepositoryUpstreamRepositoryName -Value $DetectedRepository -Default $fallback
        }
        catch {
            Write-Warning "Ignoring invalid detected upstream repository '$DetectedRepository': $($_.Exception.Message)"
            $default = $fallback
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($PreferredRepository)) {
        return ConvertTo-SharedRepositoryUpstreamRepositoryName -Value $PreferredRepository -Default $default
    }
    $guidanceLines = if ($hasDetectedRepository) {
        @(
            "Upstream repository '$default' was detected from tracking metadata for this shared copy.",
            'Enter owner/repository or a github.com URL, or accept the detected upstream.'
        )
    }
    else {
        @(
            'Confirm or change the GitHub repository setup compares the shared copy with.',
            'Enter owner/repository or a github.com URL.'
        )
    }
    while ($true) {
        $value = ([string](Read-TextWithDefault `
                    -Prompt 'Upstream GitHub repository (owner/repository)' `
                    -DefaultValue $default `
                    -PromptGuidanceLines $guidanceLines `
                    -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
                    -PromptGuidanceRef $PromptGuidanceRef)).Trim()
        try {
            return ConvertTo-SharedRepositoryUpstreamRepositoryName -Value $value -Default $default
        }
        catch {
            Write-Warning $_.Exception.Message
        }
    }
}

function Resolve-SharedRepositoryUpstreamTarget {
    <#
    .SYNOPSIS
        Resolves the upstream repository, release list and selected target version for setup.
    .DESCRIPTION
        Prompts for the upstream repository with the detected value as the default,
        lists its releases (offering GitHub sign-in for a private upstream when needed), finds
        the shared copy's current upstream release from metadata, history or the running
        setup tag, and lets the user choose the target release. Prereleases are included;
        the latest stable release is the default first option.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][string]$DetectedRepository = '',
        [Parameter()][string]$PreferredRepository = '',
        [Parameter()][string]$FallbackRepository = 'ALM4Dataverse/ALM4Dataverse',
        [Parameter()][string]$PreferredRef = '',
        [Parameter()][string]$FallbackCurrentTag = '',
        [Parameter()][string]$StateFileUpstreamRepository = '',
        [Parameter()][string]$StateFileTag = '',
        [Parameter()][AllowNull()][scriptblock]$FindHistoryTag = $null,
        [Parameter()][AllowEmptyString()][string]$ExistingToken = '',
        [Parameter()][switch]$AllowLoginToken,
        [Parameter()][switch]$IncludeAllReleases,
        [Parameter()][string]$SelectionTitle = 'Select the upstream release',
        [Parameter()][string]$PromptGuidanceDocRelativePath = 'docs/usage/shared-repository.md#update-from-an-older-fork-or-a-private-upstream',
        [Parameter()][string]$PromptGuidanceRef = ''
    )

    $upstreamRepository = Read-SharedRepositoryUpstreamRepositoryName `
        -DetectedRepository $DetectedRepository `
        -PreferredRepository $PreferredRepository `
        -FallbackRepository $FallbackRepository `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef
    $releaseResolution = Resolve-SharedRepositoryUpstreamRelease `
        -UpstreamRepository $upstreamRepository `
        -ExistingToken $ExistingToken `
        -AllowLoginToken:$AllowLoginToken `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef
    $releases = @($releaseResolution.Releases)
    $currentRelease = Get-SharedRepositoryCurrentUpstreamRelease `
        -Releases $releases `
        -UpstreamRepository $upstreamRepository `
        -StateFileUpstreamRepository $StateFileUpstreamRepository `
        -StateFileTag $StateFileTag `
        -FallbackTag $FallbackCurrentTag `
        -UpstreamAccessToken ([string]$releaseResolution.Token) `
        -FindHistoryTag $FindHistoryTag
    $options = if ($IncludeAllReleases) {
        @(Get-SharedRepositorySelectableRelease -Releases $releases -IncludeAll)
    }
    else {
        @(Get-SharedRepositorySelectableRelease -Releases $releases -CurrentTag $currentRelease.Tag)
    }

    $targetReference = if (-not [string]::IsNullOrWhiteSpace($PreferredRef)) {
        $PreferredRef.Trim()
    }
    elseif ($options.Count -gt 0) {
        $currentSourceText = Get-SharedRepositoryCurrentReleaseSourceText -Source ([string]$currentRelease.Source)
        $currentText = if ([string]::IsNullOrWhiteSpace($currentRelease.Tag)) {
            'No current upstream release was detected; all published upstream releases are listed.'
        }
        else {
            "Current upstream release '$($currentRelease.Tag)' was taken from $currentSourceText."
        }
        $guidanceLines = if ($IncludeAllReleases) {
            @(
                $currentText,
                'Published upstream releases are listed, including prereleases; the latest stable release is first.'
            )
        }
        else {
            @(
                $currentText,
                'Upstream releases after the current release are listed, including prereleases; the latest stable release is first.'
            )
        }
        Select-SharedRepositoryUpstreamRelease `
            -Releases $options `
            -Title $SelectionTitle `
            -PromptGuidanceLines $guidanceLines `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef
    }
    elseif (-not [string]::IsNullOrWhiteSpace($currentRelease.Tag)) {
        $currentRelease.Tag
    }
    else {
        $FallbackCurrentTag
    }
    if ([string]::IsNullOrWhiteSpace($targetReference)) {
        $targetReference = $FallbackCurrentTag
    }
    if ([string]::IsNullOrWhiteSpace($targetReference)) {
        throw "No upstream release target could be resolved for '$upstreamRepository'. Pass -UpstreamRef with a branch, tag or commit."
    }

    return [pscustomobject]@{
        UpstreamRepository   = $upstreamRepository
        UpstreamGitSource    = ConvertTo-SharedRepositoryUpstreamGitSource -RepositoryFullName $upstreamRepository
        TargetReference      = $targetReference
        CurrentRelease       = [string]$currentRelease.Tag
        CurrentReleaseSource = [string]$currentRelease.Source
        Releases             = $releases
        AvailableReleases    = $options
        UpstreamAccessToken  = [string]$releaseResolution.Token
    }
}
