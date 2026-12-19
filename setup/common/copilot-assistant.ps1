# Optional Copilot assistant support for guided setup and the project dashboard.
# The browser never receives model or provider credentials. The setup host is the
# only component that can turn an assistant proposal into a registered action.

$script:SetupCopilotUiState = $null
$script:SetupCopilotContext = $null
$script:SetupCopilotRepositoryRoot = ''
$script:SetupCopilotPendingPlanData = @{}
$script:SetupCopilotSetupMode = ''
$script:SetupCopilotSetupOverview = $null
$script:SetupCopilotActivePromptChoiceState = $null
$script:SetupCopilotPromptPlanTokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
$script:SetupCopilotOperatorConfirmations = @()
$script:SetupCopilotOperatorConfirmationPrompts = @{}
$script:SetupCopilotAgentResumeAfterPrompt = $false
$script:SetupCopilotAgentTurnCount = 0
$script:SetupCopilotAgentMaxTurns = 100
$script:SetupCopilotAgentContinuationMessage = 'Continue working toward my objective using the updated setup context. Review the current screen, choose the next appropriate setup action, and call propose_plan when a setup choice or change is needed. If an operator confirmation, secret input, or other operator action is required, stop and wait for the operator. Do not repeat work that context shows is already complete.'

function Get-SetupCopilotHomePath {
    <#
    .SYNOPSIS
        Returns the per-user folder for the assistant preference and verified runtime.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if (-not [string]::IsNullOrWhiteSpace($env:ALM4DATAVERSE_COPILOT_HOME)) {
        return [System.IO.Path]::GetFullPath($env:ALM4DATAVERSE_COPILOT_HOME)
    }

    $userHome = if ($IsWindows -and -not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
        $env:USERPROFILE
    }
    elseif (-not [string]::IsNullOrWhiteSpace($env:HOME)) {
        $env:HOME
    }
    else {
        [Environment]::GetFolderPath('UserProfile')
    }
    return (Join-Path (Join-Path $userHome '.alm4dataverse') 'copilot')
}

function Set-SetupCopilotRepositoryRoot {
    <#
    .SYNOPSIS
        Records the application repository folder used for assistant file context and edits.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stores the current application repository path in memory for the setup session.')]
    [CmdletBinding()]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        $script:SetupCopilotRepositoryRoot = ''
    }
    else {
        try {
            $resolved = [System.IO.Path]::GetFullPath($Path)
            if (Test-Path -LiteralPath $resolved -PathType Container) {
                $script:SetupCopilotRepositoryRoot = $resolved.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
            }
            else {
                $script:SetupCopilotRepositoryRoot = ''
            }
        }
        catch {
            Write-Verbose "Could not resolve the assistant repository root: $($_.Exception.Message)"
            $script:SetupCopilotRepositoryRoot = ''
        }
    }
    if (Get-Command Get-SetupWebHost -ErrorAction SilentlyContinue) {
        $webHost = Get-SetupWebHost
        $server = if ($null -ne $webHost) { Get-OptionalObjectPropertyValue -InputObject $webHost -PropertyName 'Server' } else { $null }
        if ($null -ne $server -and @($server.PSObject.Methods.Name) -contains 'SetCopilotRepositoryRoot') {
            try { $server.SetCopilotRepositoryRoot([string]$script:SetupCopilotRepositoryRoot) }
            catch { Write-Verbose "Could not update the assistant repository root on the setup host: $($_.Exception.Message)" }
        }
    }
}

function Get-SetupCopilotRepositoryRoot {
    <#
    .SYNOPSIS
        Returns the application repository folder available to repository file tools and edits.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return [string]$script:SetupCopilotRepositoryRoot
}

function Test-SetupCopilotRepositoryPathHasReparsePoint {
    # Checks existing components below the repository root for links or junctions.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$RootFull,
        [Parameter(Mandatory)][string]$FullPath
    )

    $rootFull = $RootFull.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    if (-not $FullPath.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    $relative = $FullPath.Substring($rootFull.Length).TrimStart([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $current = $rootFull
    foreach ($part in @($relative.Split([char[]]@([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar), [System.StringSplitOptions]::RemoveEmptyEntries))) {
        $current = Join-Path $current $part
        try {
            $attributes = [System.IO.File]::GetAttributes($current)
        }
        catch [System.IO.FileNotFoundException] { break }
        catch [System.IO.DirectoryNotFoundException] { break }
        catch { return $true }
        if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { return $true }
    }
    return $false
}

function Get-SetupCopilotRepositoryFileList {
    # Lists repository-relative file paths while skipping internal, dependency and linked folders.
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][string]$Root = (Get-SetupCopilotRepositoryRoot))

    if ([string]::IsNullOrWhiteSpace($Root) -or -not (Test-Path -LiteralPath $Root -PathType Container)) { return @() }
    $rootPath = [System.IO.Path]::GetFullPath($Root).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $skipNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($name in @('.git', 'node_modules', '.alm4dataverse', 'TestResults')) { [void]$skipNames.Add($name) }
    $files = [System.Collections.Generic.List[string]]::new()
    $pending = [System.Collections.Generic.Stack[string]]::new()
    $pending.Push($rootPath)
    while ($pending.Count -gt 0) {
        $directory = $pending.Pop()
        try {
            foreach ($entry in [System.IO.Directory]::EnumerateFileSystemEntries($directory)) {
                $name = [System.IO.Path]::GetFileName($entry)
                if ($skipNames.Contains($name)) { continue }
                try {
                    $attributes = [System.IO.File]::GetAttributes($entry)
                }
                catch {
                    Write-Verbose "Skipping an unreadable repository entry: $($_.Exception.Message)"
                    continue
                }
                if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                if ([System.IO.Directory]::Exists($entry)) {
                    $pending.Push($entry)
                }
                elseif ([System.IO.File]::Exists($entry)) {
                    $relative = $entry.Substring($rootPath.Length).TrimStart([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
                    $files.Add($relative.Replace('\', '/'))
                }
            }
        }
        catch {
            Write-Verbose "Skipping an unreadable repository folder: $($_.Exception.Message)"
        }
    }
    $files.Sort([System.StringComparer]::OrdinalIgnoreCase)
    return $files.ToArray()
}

function Resolve-SetupCopilotRepositoryPath {
    # Validates a model-proposed repository-relative path and returns normalized path and full path.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter()][string]$Root = (Get-SetupCopilotRepositoryRoot)
    )

    if ([string]::IsNullOrWhiteSpace($Root) -or -not (Test-Path -LiteralPath $Root -PathType Container)) {
        throw 'Repository files are not available on this screen.'
    }
    $normalized = $RelativePath.Trim().Replace('\', '/')
    while ($normalized.StartsWith('./', [System.StringComparison]::Ordinal)) { $normalized = $normalized.Substring(2) }
    if ([string]::IsNullOrWhiteSpace($normalized) -or $normalized.StartsWith('/') -or $normalized.Contains("`0") -or $normalized.Length -gt 400 -or $normalized -match '^[A-Za-z]:') {
        throw "The repository path is invalid: '$RelativePath'."
    }
    $parts = @($normalized.Split('/'))
    $isWindowsHost = ($IsWindows -or $env:OS -eq 'Windows_NT')
    if ($parts.Count -eq 0 -or @($parts | Where-Object {
                [string]::IsNullOrWhiteSpace($_) -or $_ -eq '.' -or $_ -eq '..' -or $_ -ieq '.git' -or $_ -ieq '.alm4dataverse' -or
                ($isWindowsHost -and $_ -match '[\. ]$')
            }).Count -gt 0) {
        throw "The repository path must stay inside the repository: '$RelativePath'."
    }
    $rootFull = [System.IO.Path]::GetFullPath($Root).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $fullPath = [System.IO.Path]::GetFullPath((Join-Path $rootFull ($parts -join [System.IO.Path]::DirectorySeparatorChar)))
    if (-not $fullPath.StartsWith($rootFull + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "The repository path must stay inside the repository: '$RelativePath'."
    }
    if (Test-SetupCopilotRepositoryPathHasReparsePoint -RootFull $rootFull -FullPath $fullPath) {
        throw "The repository path cannot traverse a symbolic link or junction: '$RelativePath'."
    }
    return [ordered]@{ RelativePath = ($parts -join '/'); FullPath = $fullPath; Root = $rootFull }
}

function Get-SetupCopilotFileHash {
    # Returns a SHA-256 hash for stale edit detection, or an empty string when absent.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($Path)
        try {
            return ([BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '')).ToLowerInvariant()
        }
        finally { $stream.Dispose() }
    }
    finally { $sha.Dispose() }
}

function Test-SetupCopilotDisabled {
    <#
    .SYNOPSIS
        Reports whether policy prevents starting the optional assistant.
    .DESCRIPTION
        Only a local environment policy can disable the feature. Repository content
        never controls it, so a cloned application cannot opt the operator in.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    return ($env:ALM4DATAVERSE_COPILOT_DISABLED -in @('1', 'true', 'True'))
}

function Protect-SetupCopilotSecret {
    <#
    .SYNOPSIS
        Protects a user-entered BYOK API key with the operating system user protection.
    .DESCRIPTION
        Returns an opaque protected value, or an empty string when OS protection is
        unavailable. Plaintext secrets are never written to the preference file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Value)

    if ([string]::IsNullOrEmpty($Value)) { return '' }
    try {
        if ($null -eq ('System.Security.Cryptography.ProtectedData' -as [type])) {
            Add-Type -AssemblyName System.Security.Cryptography.ProtectedData -ErrorAction Stop
        }
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Value)
        $protected = [System.Security.Cryptography.ProtectedData]::Protect($bytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        return 'dpapi:' + [Convert]::ToBase64String($protected)
    }
    catch {
        Write-Verbose "The BYOK API key was not persisted because OS protection is unavailable: $($_.Exception.Message)"
        return ''
    }
}

function Unprotect-SetupCopilotSecret {
    <#
    .SYNOPSIS
        Decrypts a BYOK API key previously protected for the current operating system user.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value) -or -not $Value.StartsWith('dpapi:', [System.StringComparison]::Ordinal)) { return '' }
    try {
        if ($null -eq ('System.Security.Cryptography.ProtectedData' -as [type])) {
            Add-Type -AssemblyName System.Security.Cryptography.ProtectedData -ErrorAction Stop
        }
        $protected = [Convert]::FromBase64String($Value.Substring(6))
        $bytes = [System.Security.Cryptography.ProtectedData]::Unprotect($protected, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [System.Text.Encoding]::UTF8.GetString($bytes)
    }
    catch {
        Write-Verbose "The saved BYOK API key could not be read on this computer: $($_.Exception.Message)"
        return ''
    }
}

function Get-SetupCopilotPreference {
    <#
    .SYNOPSIS
        Reads the operator's local assistant preference, saved model choice and BYOK details.
    .OUTPUTS
        PSCustomObject with Enabled, McpEnabled, ConsentVersion, UpdatedAt, ModelSource,
        CopilotModel and Byok. API keys are decrypted only for the current OS user.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $result = [pscustomobject]@{
        Enabled = $false; McpEnabled = $false; ConsentVersion = 0; UpdatedAt = $null
        ModelSource = ''; CopilotModel = ''; Byok = $null
    }
    if (Test-SetupCopilotDisabled) {
        return $result
    }

    $path = Join-Path (Get-SetupCopilotHomePath) 'preference.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return $result
    }

    try {
        $stored = Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $enabled = [bool](Get-OptionalObjectPropertyValue -InputObject $stored -PropertyName 'enabled')
        $mcpEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $stored -PropertyName 'mcpEnabled')
        $consent = [int](Get-OptionalObjectPropertyValue -InputObject $stored -PropertyName 'consentVersion')
        if ($consent -ge 1 -and ($enabled -or $mcpEnabled)) {
            $result.Enabled = $enabled
            $result.McpEnabled = $mcpEnabled
            $result.ConsentVersion = $consent
            $result.UpdatedAt = [string](Get-OptionalObjectPropertyValue -InputObject $stored -PropertyName 'updatedAt')
        }
        $modelSource = [string](Get-OptionalObjectPropertyValue -InputObject $stored -PropertyName 'modelSource')
        if ($modelSource -in @('copilot', 'byok')) { $result.ModelSource = $modelSource }
        $result.CopilotModel = [string](Get-OptionalObjectPropertyValue -InputObject $stored -PropertyName 'copilotModel')
        $savedByok = Get-OptionalObjectPropertyValue -InputObject $stored -PropertyName 'byok'
        if ($null -ne $savedByok) {
            $baseUrl = [string](Get-OptionalObjectPropertyValue -InputObject $savedByok -PropertyName 'baseUrl')
            $model = [string](Get-OptionalObjectPropertyValue -InputObject $savedByok -PropertyName 'model')
            $type = [string](Get-OptionalObjectPropertyValue -InputObject $savedByok -PropertyName 'type')
            if (-not [string]::IsNullOrWhiteSpace($baseUrl) -or -not [string]::IsNullOrWhiteSpace($model)) {
                $result.Byok = [ordered]@{
                    BaseUrl         = $baseUrl
                    Model           = $model
                    Type            = if ([string]::IsNullOrWhiteSpace($type)) { 'openai' } else { $type }
                    Provider        = if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $savedByok -PropertyName 'provider'))) { 'byok' } else { [string](Get-OptionalObjectPropertyValue -InputObject $savedByok -PropertyName 'provider') }
                    WireApi         = [string](Get-OptionalObjectPropertyValue -InputObject $savedByok -PropertyName 'wireApi')
                    AzureApiVersion = [string](Get-OptionalObjectPropertyValue -InputObject $savedByok -PropertyName 'azureApiVersion')
                    ApiKey          = Unprotect-SetupCopilotSecret -Value ([string](Get-OptionalObjectPropertyValue -InputObject $savedByok -PropertyName 'apiKeyProtected'))
                }
            }
        }
    }
    catch {
        Write-Verbose "Ignoring unreadable Copilot preference: $($_.Exception.Message)"
    }

    return $result
}

function Initialize-SetupCopilotSavedPreference {
    # Loads saved model source, model choice and BYOK details once per setup process.
    [CmdletBinding()]
    param()

    if ($script:SetupCopilotSettingsLoaded) { return }
    $script:SetupCopilotSettingsLoaded = $true
    try {
        $saved = Get-SetupCopilotPreference
        if ($saved.ModelSource -eq 'copilot' -or ($saved.ModelSource -eq 'byok' -and $null -ne $saved.Byok)) {
            $script:SetupCopilotModelSource = [string]$saved.ModelSource
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$saved.CopilotModel)) {
            $script:SetupCopilotPreferredModel = [string]$saved.CopilotModel
        }
        if ($null -ne $saved.Byok) {
            $script:SetupCopilotByokOverride = [ordered]@{
                BaseUrl         = [string]$saved.Byok.BaseUrl
                Model           = [string]$saved.Byok.Model
                ApiKey          = [string]$saved.Byok.ApiKey
                ApiKeyCommand   = ''
                Type            = [string]$saved.Byok.Type
                Provider        = [string]$saved.Byok.Provider
                WireApi         = [string]$saved.Byok.WireApi
                AzureApiVersion = [string]$saved.Byok.AzureApiVersion
            }
        }
    }
    catch {
        Write-Verbose "Ignoring unreadable Copilot model settings: $($_.Exception.Message)"
    }
}

function Save-SetupCopilotModelPreference {
    # Persists the current model source, Copilot model choice and BYOK details for this user.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes the operator-selected model and BYOK settings to the per-user preference file.')]
    [CmdletBinding()]
    param()

    $current = Get-SetupCopilotPreference
    $modelSource = if ($script:SetupCopilotModelSource -in @('copilot', 'byok')) { [string]$script:SetupCopilotModelSource } else { '' }
    Write-SetupCopilotPreferenceFile -BuiltInEnabled ([bool]$current.Enabled) -McpEnabled ([bool]$current.McpEnabled) -ModelSource $modelSource -CopilotModel ([string]$script:SetupCopilotPreferredModel) -Byok $script:SetupCopilotByokOverride
}

function Set-SetupCopilotPreference {
    <#
    .SYNOPSIS
        Stores the operator's local opt-in or opt-out for the built-in assistant.
    .PARAMETER Enabled
        True after consent; false leaves any MCP-only preference in place.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes the per-user consent preference requested by the operator.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][bool]$Enabled
    )

    if ((Test-SetupCopilotDisabled) -and $Enabled) {
        throw 'The Copilot assistant is disabled by local policy on this computer.'
    }
    $current = Get-SetupCopilotPreference
    Write-SetupCopilotPreferenceFile -BuiltInEnabled $Enabled -McpEnabled ([bool]$current.McpEnabled) -ModelSource ([string]$current.ModelSource) -CopilotModel ([string]$current.CopilotModel) -Byok $current.Byok
}

function Set-SetupCopilotMcpPreference {
    <#
    .SYNOPSIS
        Stores the operator's consent for exposing setup context to their own MCP client.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes the per-user MCP consent preference requested by the operator.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][bool]$Enabled)

    if ((Test-SetupCopilotDisabled) -and $Enabled) {
        throw 'The Copilot assistant is disabled by local policy on this computer.'
    }
    $current = Get-SetupCopilotPreference
    Write-SetupCopilotPreferenceFile -BuiltInEnabled ([bool]$current.Enabled) -McpEnabled $Enabled -ModelSource ([string]$current.ModelSource) -CopilotModel ([string]$current.CopilotModel) -Byok $current.Byok
}

function Write-SetupCopilotPreferenceFile {
    # Writes consent flags, model choice and protected BYOK settings atomically.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][bool]$BuiltInEnabled,
        [Parameter(Mandatory)][bool]$McpEnabled,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$ModelSource = '',
        [Parameter()][AllowNull()][AllowEmptyString()][string]$CopilotModel = '',
        [Parameter()][AllowNull()][object]$Byok = $null
    )

    $hasByok = $false
    $byokPayload = $null
    if ($null -ne $Byok) {
        $byokBaseUrl = [string](Get-OptionalObjectPropertyValue -InputObject $Byok -PropertyName 'BaseUrl')
        $byokModel = [string](Get-OptionalObjectPropertyValue -InputObject $Byok -PropertyName 'Model')
        if (-not [string]::IsNullOrWhiteSpace($byokBaseUrl) -or -not [string]::IsNullOrWhiteSpace($byokModel)) {
            $hasByok = $true
            $byokType = [string](Get-OptionalObjectPropertyValue -InputObject $Byok -PropertyName 'Type')
            $byokProvider = [string](Get-OptionalObjectPropertyValue -InputObject $Byok -PropertyName 'Provider')
            $byokPayload = [ordered]@{
                baseUrl         = $byokBaseUrl
                model           = $byokModel
                type            = if ([string]::IsNullOrWhiteSpace($byokType)) { 'openai' } else { $byokType }
                provider        = if ([string]::IsNullOrWhiteSpace($byokProvider)) { 'byok' } else { $byokProvider }
                wireApi         = [string](Get-OptionalObjectPropertyValue -InputObject $Byok -PropertyName 'WireApi')
                azureApiVersion = [string](Get-OptionalObjectPropertyValue -InputObject $Byok -PropertyName 'AzureApiVersion')
                apiKeyProtected = Protect-SetupCopilotSecret -Value ([string](Get-OptionalObjectPropertyValue -InputObject $Byok -PropertyName 'ApiKey'))
            }
        }
    }
    $hasModelSettings = (-not [string]::IsNullOrWhiteSpace($ModelSource)) -or (-not [string]::IsNullOrWhiteSpace($CopilotModel)) -or $hasByok

    $homePath = Get-SetupCopilotHomePath
    $path = Join-Path $homePath 'preference.json'
    if (-not $BuiltInEnabled -and -not $McpEnabled -and -not $hasModelSettings) {
        if (Test-Path -LiteralPath $path) {
            Remove-Item -LiteralPath $path -Force
        }
        return
    }

    [void][System.IO.Directory]::CreateDirectory($homePath)
    $payload = [ordered]@{
        schemaVersion  = 2
        enabled        = $BuiltInEnabled
        mcpEnabled     = $McpEnabled
        consentVersion = 1
        updatedAt      = [DateTime]::UtcNow.ToString('o')
        modelSource    = $ModelSource
        copilotModel   = $CopilotModel
        byok           = $byokPayload
    }
    $temporary = Join-Path $homePath ('preference.' + [guid]::NewGuid().ToString('n') + '.tmp')
    try {
        $json = ConvertTo-Json -InputObject $payload -Compress
        $utf8 = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllText($temporary, $json, $utf8)
        if (Get-Command Set-SetupPrivateFilePermission -CommandType Function -ErrorAction SilentlyContinue) {
            Set-SetupPrivateFilePermission -Path $temporary
        }
        Move-Item -LiteralPath $temporary -Destination $path -Force
    }
    finally {
        if (Test-Path -LiteralPath $temporary) {
            Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
        }
    }
}

function ConvertTo-SetupCopilotSafeContext {
    <#
    .SYNOPSIS
        Builds the small, non-secret context sent to the Copilot service.
    .DESCRIPTION
        Projects only allowlisted setup fields. Any property whose name looks like a
        secret, token, credential, password or connection string is dropped, as are
        free-form activity messages and URLs with embedded credentials. Values are
        truncated so long repository content cannot smuggle large payloads into a prompt.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter()][int]$MaxDepth = 8,
        [Parameter()][int]$MaxStringLength = 600
    )

    return (ConvertTo-SetupCopilotSafeValue -Value $Value -Depth 0 -MaxDepth $MaxDepth -MaxStringLength $MaxStringLength)
}

function ConvertTo-SetupCopilotSafeValue {
    # Recursive worker for ConvertTo-SetupCopilotSafeContext. Untrusted values become JSON-
    # friendly primitives; property names are filtered before any value is read.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Recursive sanitizer with intentionally polymorphic JSON-friendly output.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Recursive sanitizer with intentionally polymorphic JSON-friendly output.')]
    [OutputType([object])]
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter(Mandatory)][int]$Depth,
        [Parameter(Mandatory)][int]$MaxDepth,
        [Parameter(Mandatory)][int]$MaxStringLength
    )

    if ($null -eq $Value) { return $null }
    if ($Depth -ge $MaxDepth) { return '[omitted]' }

    if ($Value -is [string]) {
        $text = [string]$Value
        if ($text -match '(?i)(bearer\s+[a-z0-9._~+/=-]{12,}|(?:token|secret|password|pwd|api[_-]?key|client[_-]?secret|connection[_-]?string)\s*[:=]\s*\S+|https?://[^/\s:@]+:[^/\s@]+@)') {
            return '[redacted]'
        }
        if ($text.Length -gt $MaxStringLength) {
            return $text.Substring(0, $MaxStringLength) + '…'
        }
        return $text
    }
    if ($Value -is [bool] -or $Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal] -or $Value -is [DateTime]) {
        return $Value
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $result = [ordered]@{}
        foreach ($key in @($Value.Keys)) {
            $name = [string]$key
            if ($name -match '(?i)(secret|token|password|passwd|pwd|credential|private[_-]?key|api[_-]?key|connection[_-]?string|authorization)') {
                continue
            }
            $result[$name] = ConvertTo-SetupCopilotSafeValue -Value $Value[$key] -Depth ($Depth + 1) -MaxDepth $MaxDepth -MaxStringLength $MaxStringLength
        }
        return $result
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $Value) {
            if ($items.Count -ge 200) { break }
            $items.Add((ConvertTo-SetupCopilotSafeValue -Value $item -Depth ($Depth + 1) -MaxDepth $MaxDepth -MaxStringLength $MaxStringLength))
        }
        return ,$items.ToArray()
    }

    $properties = @($Value.PSObject.Properties | Where-Object { $_.MemberType -in @('NoteProperty', 'Property') })
    if ($properties.Count -gt 0) {
        $result = [ordered]@{}
        foreach ($property in $properties) {
            if ($property.Name -match '(?i)(secret|token|password|passwd|pwd|credential|private[_-]?key|api[_-]?key|connection[_-]?string|authorization)') {
                continue
            }
            $result[$property.Name] = ConvertTo-SetupCopilotSafeValue -Value $property.Value -Depth ($Depth + 1) -MaxDepth $MaxDepth -MaxStringLength $MaxStringLength
        }
        return $result
    }

    return ([string]$Value)
}

function New-SetupCopilotDashboardAction {
    <#
    .SYNOPSIS
        Builds the registered, resolved dashboard actions the assistant may propose.
    .DESCRIPTION
        Action identifiers are derived from the snapshot identity and the exact operation
        target. If the dashboard state changes, the identifiers change, so an approval
        prepared for an earlier state can no longer match the current catalogue.
    .OUTPUTS
        PSCustomObject[] with Id, Title, Summary, Risk, RequiresConfirmation and Payload.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory action catalogue; it does not change resources.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][object]$Snapshot,
        [Parameter()][string]$SessionKey = ([guid]::NewGuid().ToString('n'))
    )

    $actions = [System.Collections.Generic.List[object]]::new()
    $provider = [string](Get-OptionalObjectPropertyValue -InputObject $Snapshot -PropertyName 'Provider')
    $repository = [string](Get-OptionalObjectPropertyValue -InputObject $Snapshot -PropertyName 'Repository')
    $retrievedAt = [string](Get-OptionalObjectPropertyValue -InputObject $Snapshot -PropertyName 'RetrievedAt')
    $branches = @(Get-OptionalObjectPropertyValue -InputObject $Snapshot -PropertyName 'Branches')
    $sessionKeyText = [string]$SessionKey
    $fingerprintText = { param($parts) ($sessionKeyText + '|' + ($parts -join '|')) }

    foreach ($branch in $branches) {
        $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'Name')
        if ([string]::IsNullOrWhiteSpace($branchName)) { continue }
        $commits = @(Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'Commits')
        $headCommit = if ($commits.Count -gt 0) { [string](Get-OptionalObjectPropertyValue -InputObject $commits[0] -PropertyName 'Id') } else { '' }
        $development = @(Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'Environments' | Where-Object {
                [bool](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'IsDevelopment')
            }) | Select-Object -First 1
        if ($null -ne $development) {
            $id = 'export-' + (Get-SetupCopilotActionHash -Value (& $fingerprintText @('export', $provider, $repository, $branchName, $headCommit, $retrievedAt)))
            $actions.Add([pscustomobject]@{
                    Id                   = $id
                    Kind                 = 'export'
                    Title                = "Start EXPORT on $branchName"
                    Summary              = "Starts an export from $branchName in $(Get-OptionalObjectPropertyValue -InputObject $development -PropertyName 'Name') at commit $headCommit."
                    Risk                 = 'normal'
                    RequiresConfirmation = $false
                    Payload              = [ordered]@{
                        operation   = 'export'
                        branch      = $branchName
                        environment = [string](Get-OptionalObjectPropertyValue -InputObject $development -PropertyName 'Name')
                        parameter   = "Dashboard export for $branchName"
                    }
                })
        }

        foreach ($environment in @(Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'Environments')) {
            if (-not [bool](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'PendingApproval')) { continue }
            $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Name')
            $pending = @(Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'PendingDeployments')
            if ($pending.Count -ne 1) { continue }

            $hashInput = @('approve', $provider, $repository, $branchName, $environmentName,
                [string](Get-OptionalObjectPropertyValue -InputObject $pending[0] -PropertyName 'RunId'),
                [string](Get-OptionalObjectPropertyValue -InputObject $pending[0] -PropertyName 'EnvironmentId'),
                [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ApprovalId'))
            $id = 'approve-' + (Get-SetupCopilotActionHash -Value (& $fingerprintText $hashInput))
            $summary = "Approves the single pending deployment in $environmentName on $branchName for $repository."
            $actions.Add([pscustomobject]@{
                    Id                   = $id
                    Kind                 = 'approve'
                    Title                = "Approve deployment in $environmentName on $branchName"
                    Summary              = $summary
                    Risk                 = 'high'
                    RequiresConfirmation = $true
                    Payload              = [ordered]@{
                        operation     = 'approve'
                        branch        = $branchName
                        environment   = $environmentName
                        approvalId    = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ApprovalId')
                        runId         = [string](Get-OptionalObjectPropertyValue -InputObject $pending[0] -PropertyName 'RunId')
                        environmentId = [string](Get-OptionalObjectPropertyValue -InputObject $pending[0] -PropertyName 'EnvironmentId')
                    }
                })
        }
    }

    return $actions.ToArray()
}

function Get-SetupCopilotActionHash {
    # Stable non-secret identifier for a resolved action. It is not an authorization
    # token; execution still validates the current action catalogue and confirmations.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Value)

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = [BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Value))).Replace('-', '')
    }
    finally {
        $sha.Dispose()
    }
    return $hash.Substring(0, 16).ToLowerInvariant()
}

function ConvertTo-SetupCopilotActionCatalogForModel {
    <#
    .SYNOPSIS
        Projects registered actions to the fields the model may choose between.
    .DESCRIPTION
        Payloads and host paths never leave the computer. The model can only choose
        one of these identifiers; the host keeps the executable payload itself.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowEmptyCollection()][object[]]$Actions = @())

    return @($Actions | ForEach-Object {
            [ordered]@{
                id                   = [string]$_.Id
                title                = [string]$_.Title
                summary              = [string]$_.Summary
                risk                 = [string]$_.Risk
                requiresConfirmation = [bool]$_.RequiresConfirmation
            }
        })
}

function ConvertTo-SetupCopilotPlan {
    <#
    .SYNOPSIS
        Validates a model or browser proposal against the registered action catalogue.
    .DESCRIPTION
        Rejects unknown or duplicate action identifiers, limits plan size, validates one
        optional screen choice against the active prompt, and creates a display plan
        from host action metadata rather than model-written text. High-risk steps are
        always marked as requiring their own confirmation.
    .OUTPUTS
        OrderedDictionary with Id, Steps and display metadata.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][object]$Proposal,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Actions
    )

    $byId = @{}
    foreach ($action in $Actions) { $byId[[string]$action.Id] = $action }
    $inputSteps = @(Get-OptionalObjectPropertyValue -InputObject $Proposal -PropertyName 'steps' | Where-Object { $null -ne $_ })
    $inputFileEdits = @(Get-OptionalObjectPropertyValue -InputObject $Proposal -PropertyName 'fileEdits' | Where-Object { $null -ne $_ })
    $inputPromptChoices = @(Get-OptionalObjectPropertyValue -InputObject $Proposal -PropertyName 'promptChoices' | Where-Object { $null -ne $_ })
    if ($inputPromptChoices.Count -gt 1) {
        throw 'A plan can include at most one setup screen choice.'
    }
    $totalItems = $inputSteps.Count + $inputFileEdits.Count + $inputPromptChoices.Count
    if ($inputSteps.Count -gt 12 -or $inputFileEdits.Count -gt 12 -or $totalItems -lt 1 -or $totalItems -gt 12) {
        throw 'A plan must contain between 1 and 12 steps, file edits or screen choices.'
    }

    $seen = @{}
    $steps = [System.Collections.Generic.List[object]]::new()
    foreach ($inputStep in $inputSteps) {
        $actionId = [string](Get-OptionalObjectPropertyValue -InputObject $inputStep -PropertyName 'actionId')
        if ([string]::IsNullOrWhiteSpace($actionId) -or -not $byId.ContainsKey($actionId)) {
            throw "The proposed plan references an action that is not available in the current screen: '$actionId'."
        }
        if ($seen.ContainsKey($actionId)) {
            throw "The proposed plan repeats action '$actionId'. Each step must be unique."
        }
        $seen[$actionId] = $true
        $action = $byId[$actionId]
        $steps.Add([ordered]@{
                actionId             = $actionId
                title                = [string]$action.Title
                summary              = [string]$action.Summary
                risk                 = [string]$action.Risk
                requiresConfirmation = [bool]$action.RequiresConfirmation
                reason               = [string](Get-OptionalObjectPropertyValue -InputObject $inputStep -PropertyName 'reason')
            })
    }

    $fileEdits = [System.Collections.Generic.List[object]]::new()
    $pendingEdits = [System.Collections.Generic.List[object]]::new()
    $seenPaths = @{}
    foreach ($inputEdit in $inputFileEdits) {
        $rawPath = [string](Get-OptionalObjectPropertyValue -InputObject $inputEdit -PropertyName 'path')
        $contentValue = Get-OptionalObjectPropertyValue -InputObject $inputEdit -PropertyName 'content'
        if ($contentValue -isnot [string]) { throw "The file edit for '$rawPath' needs complete string content." }
        $content = [string]$contentValue
        if ($content.Length -gt 2000000) { throw "The proposed content for '$rawPath' is too large." }
        $reason = [string](Get-OptionalObjectPropertyValue -InputObject $inputEdit -PropertyName 'reason')
        if ([string]::IsNullOrWhiteSpace($reason)) { throw "The file edit for '$rawPath' needs a reason." }
        $resolved = Resolve-SetupCopilotRepositoryPath -RelativePath $rawPath
        $relative = [string]$resolved.RelativePath
        if ($seenPaths.ContainsKey($relative)) { throw "The proposed plan repeats file '$relative'. Each file must be unique." }
        $seenPaths[$relative] = $true
        $exists = Test-Path -LiteralPath $resolved.FullPath -PathType Leaf
        $beforeHash = if ($exists) { Get-SetupCopilotFileHash -Path $resolved.FullPath } else { '' }
        $change = if ($exists) { 'update' } else { 'create' }
        $lineCount = if ($content.Length -eq 0) { 0 } else { @($content -split "`r?`n").Count }
        $title = if ($exists) { "Update repository file $relative" } else { "Create repository file $relative" }
        $summary = if ($exists) { "Replaces the full content of $relative ($lineCount lines)." } else { "Creates $relative ($lineCount lines)." }
        $fileEdits.Add([ordered]@{
                path                 = $relative
                change               = $change
                title                = $title
                summary              = $summary
                reason               = $reason.Trim()
                requiresConfirmation = $true
                bytes                = [System.Text.Encoding]::UTF8.GetByteCount($content)
            })
        $pendingEdits.Add([ordered]@{
                Path           = $relative
                FullPath       = [string]$resolved.FullPath
                RepositoryRoot = [string]$resolved.Root
                Exists         = $exists
                BeforeHash     = $beforeHash
                Content        = $content
                Reason         = $reason.Trim()
            })
    }

    $displayPromptChoice = $null
    $pendingPromptChoice = $null
    foreach ($inputChoice in $inputPromptChoices) {
        $resolvedChoice = Resolve-SetupCopilotPromptChoice -Choice $inputChoice -State $script:SetupCopilotActivePromptChoiceState
        $displayPromptChoice = $resolvedChoice.Display
        $pendingPromptChoice = $resolvedChoice.Pending
    }

    $planId = [guid]::NewGuid().ToString('n')
    $script:SetupCopilotPendingPlanData[$planId] = [pscustomobject]@{
        ActionIds    = @($steps | ForEach-Object { [string]$_.actionId })
        FileEdits    = $pendingEdits.ToArray()
        PromptChoice = $pendingPromptChoice
    }
    return [ordered]@{
        id            = $planId
        summary       = [string](Get-OptionalObjectPropertyValue -InputObject $Proposal -PropertyName 'summary')
        steps         = $steps.ToArray()
        promptChoice  = $displayPromptChoice
        fileEdits     = $fileEdits.ToArray()
    }
}

function Invoke-SetupCopilotApprovedPlan {
    <#
    .SYNOPSIS
        Executes an approved plan through the current surface's registered action handler.
    .DESCRIPTION
        The browser sends only action identifiers and which high-risk steps the operator
        explicitly confirmed. The current catalogue supplies every payload. A plan token
        is single-use, every action must still exist, an optional screen choice must
        still match the active prompt, and high-risk actions cannot run without their
        own confirmation. Execution stops at the first failure.
    .PARAMETER Plan
        Browser action containing planToken, steps and confirmedRiskStepIds.
    .PARAMETER Actions
        Current host action catalogue for the active screen.
    .PARAMETER ExecuteAction
        Callback that receives each registered action payload, usually the existing
        dashboard action handler.
    .PARAMETER ExecutedPlanTokens
        Session-scoped set of plan tokens already consumed.
    .OUTPUTS
        PSCustomObject[] describing each completed step.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][object]$Plan,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Actions,
        [Parameter(Mandatory)][scriptblock]$ExecuteAction,
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.HashSet[string]]$ExecutedPlanTokens
    )

    $token = [string](Get-OptionalObjectPropertyValue -InputObject $Plan -PropertyName 'planToken')
    if ([string]::IsNullOrWhiteSpace($token) -or $token.Length -gt 100) {
        throw 'The assistant plan is missing its one-time token. Prepare a new plan.'
    }
    if (-not $ExecutedPlanTokens.Add($token)) {
        throw 'This assistant plan has already been used. Prepare a new plan.'
    }

    $pendingPlan = if ($script:SetupCopilotPendingPlanData.ContainsKey($token)) {
        $script:SetupCopilotPendingPlanData[$token]
    }
    else { $null }
    $script:SetupCopilotPendingPlanData.Remove($token)
    if ($null -eq $pendingPlan) {
        throw 'The approved plan is no longer available. Prepare a new plan.'
    }
    $pendingFileEdits = @($pendingPlan.FileEdits)
    $pendingPromptChoice = Get-OptionalObjectPropertyValue -InputObject $pendingPlan -PropertyName 'PromptChoice'
    $requestedSteps = @(Get-OptionalObjectPropertyValue -InputObject $Plan -PropertyName 'steps' | Where-Object { $null -ne $_ })
    $pendingCount = $requestedSteps.Count + $pendingFileEdits.Count + $(if ($null -ne $pendingPromptChoice) { 1 } else { 0 })
    if ($pendingCount -lt 1 -or $pendingCount -gt 12) {
        throw 'The assistant plan has no valid steps. Prepare a new plan.'
    }
    $confirmed = @{}
    foreach ($id in @(Get-OptionalObjectPropertyValue -InputObject $Plan -PropertyName 'confirmedRiskStepIds')) {
        $confirmed[[string]$id] = $true
    }
    $confirmedFilePaths = @{}
    foreach ($path in @(Get-OptionalObjectPropertyValue -InputObject $Plan -PropertyName 'confirmedFileEditPaths')) {
        if (-not [string]::IsNullOrWhiteSpace([string]$path)) { $confirmedFilePaths[[string]$path] = $true }
    }
    $byId = @{}
    foreach ($action in $Actions) { $byId[[string]$action.Id] = $action }

    $validated = [System.Collections.Generic.List[object]]::new()
    $seen = @{}
    foreach ($requested in $requestedSteps) {
        $id = [string](Get-OptionalObjectPropertyValue -InputObject $requested -PropertyName 'actionId')
        if ([string]::IsNullOrWhiteSpace($id) -or -not $byId.ContainsKey($id)) {
            throw "The approved plan refers to '$id', which is no longer available. Refresh or reopen the screen and prepare a new plan."
        }
        if ($seen.ContainsKey($id)) {
            throw "The approved plan repeats action '$id'."
        }
        $seen[$id] = $true
        $action = $byId[$id]
        if ([bool]$action.RequiresConfirmation -and -not $confirmed.ContainsKey($id)) {
            throw "The high-risk step '$($action.Title)' needs its own confirmation before it can run."
        }
        $validated.Add($action)
    }
    if ($null -ne $pendingPromptChoice) {
        $currentPromptChoice = $script:SetupCopilotActivePromptChoiceState
        if ($null -eq $currentPromptChoice -or
            [string]$currentPromptChoice.PromptId -ne [string]$pendingPromptChoice.PromptId -or
            [string]$currentPromptChoice.Kind -ne [string]$pendingPromptChoice.Kind) {
            throw 'The setup screen changed after the plan was prepared. Prepare a new plan.'
        }
    }
    if ($null -ne $pendingPlan) {
        $expectedActionIds = @($pendingPlan.ActionIds | ForEach-Object { [string]$_ })
        if (($expectedActionIds -join '|') -ne (@($validated | ForEach-Object { [string]$_.Id }) -join '|')) {
            throw 'The approved plan no longer matches the plan that was prepared. Prepare a new plan.'
        }
    }
    $validatedFileEdits = [System.Collections.Generic.List[object]]::new()
    foreach ($edit in $pendingFileEdits) {
        if (-not $confirmedFilePaths.ContainsKey([string]$edit.Path)) {
            throw "The repository file edit '$($edit.Path)' needs its own confirmation before it can run."
        }
        try {
            $resolved = Resolve-SetupCopilotRepositoryPath -RelativePath ([string]$edit.Path) -Root ([string]$edit.RepositoryRoot)
        }
        catch {
            throw "The repository file edit '$($edit.Path)' is no longer valid. Prepare a new plan."
        }
        $existsNow = Test-Path -LiteralPath $resolved.FullPath -PathType Leaf
        if ([bool]$edit.Exists) {
            if (-not $existsNow) {
                throw "The repository file '$($edit.Path)' changed after the plan was prepared. Prepare a new plan."
            }
            if ((Get-SetupCopilotFileHash -Path $resolved.FullPath) -ne [string]$edit.BeforeHash) {
                throw "The repository file '$($edit.Path)' changed after the plan was prepared. Prepare a new plan."
            }
        }
        elseif ($existsNow) {
            throw "The repository file '$($edit.Path)' was created after the plan was prepared. Prepare a new plan."
        }
        $validatedFileEdits.Add($edit)
    }

    $completed = [System.Collections.Generic.List[object]]::new()
    foreach ($action in $validated) {
        $null = & $ExecuteAction $action.Payload
        $completed.Add([pscustomobject]@{ ActionId = [string]$action.Id; Title = [string]$action.Title })
    }
    if ($null -ne $pendingPromptChoice) {
        $null = & $ExecuteAction $pendingPromptChoice.Payload
        $completed.Add([pscustomobject]@{ ActionId = 'prompt-choice'; Title = [string]$pendingPromptChoice.Title })
    }
    foreach ($edit in $validatedFileEdits) {
        # Revalidate immediately before writing so a link swapped in after approval cannot escape the repository.
        $resolvedWrite = Resolve-SetupCopilotRepositoryPath -RelativePath ([string]$edit.Path) -Root ([string]$edit.RepositoryRoot)
        if ([string]$resolvedWrite.FullPath -ne [string]$edit.FullPath) {
            throw "The repository file '$($edit.Path)' changed after the plan was prepared. Prepare a new plan."
        }
        $parent = [System.IO.Path]::GetDirectoryName([string]$edit.FullPath)
        if (-not [string]::IsNullOrWhiteSpace($parent)) { [void][System.IO.Directory]::CreateDirectory($parent) }
        if (Test-SetupCopilotRepositoryPathHasReparsePoint -RootFull ([string]$edit.RepositoryRoot) -FullPath ([string]$edit.FullPath)) {
            throw "The repository path cannot traverse a symbolic link or junction: '$($edit.Path)'."
        }
        [System.IO.File]::WriteAllText([string]$edit.FullPath, [string]$edit.Content, [System.Text.UTF8Encoding]::new($false))
        $title = if ([bool]$edit.Exists) { "Updated repository file $($edit.Path)" } else { "Created repository file $($edit.Path)" }
        $completed.Add([pscustomobject]@{ ActionId = ('file:' + [string]$edit.Path); Title = $title })
    }
    return $completed.ToArray()
}

function Initialize-SetupCopilotSidecarHandshake {
    # Waits for the sidecar's startup authentication status. The sidecar always emits a
    # status event after creating its SDK client; an error without a request id means
    # the runtime could not start.
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][object]$Process)

    $deadline = [DateTime]::UtcNow.AddSeconds(75)
    while ($true) {
        $remaining = [int][Math]::Max(1000, ($deadline - [DateTime]::UtcNow).TotalMilliseconds)
        if ([DateTime]::UtcNow -ge $deadline) { throw 'The Copilot assistant did not become ready in time.' }
        $message = Read-SetupCopilotSidecarMessage -Process $Process -TimeoutMilliseconds $remaining
        if ($null -eq $message) { continue }
        $type = [string](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'type')
        if ($type -eq 'status') {
            Set-SetupCopilotSidecarStatus -Message $message
            return [bool](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'authenticated')
        }
        if ($type -eq 'error') {
            throw [string](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'message')
        }
    }
}

function Invoke-SetupCopilotSidecarConfigure {
    # Starts the sidecar if necessary and sends the sanitized context and action metadata.
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $process = Start-SetupCopilotSidecar
    if ($script:SetupCopilotSidecarNeedsHandshake) {
        $authenticated = Initialize-SetupCopilotSidecarHandshake -Process $process
        $script:SetupCopilotSidecarNeedsHandshake = $false
        if (-not $authenticated) { return $false }
    }

    $contextState = $script:SetupCopilotContext
    if ($null -eq $contextState) {
        $contextState = [ordered]@{ surface = 'Setup'; context = [ordered]@{}; actions = @() }
    }
    $config = [ordered]@{
        type    = 'configure'
        context = [ordered]@{
            surface = [string]$contextState.surface
            data    = $contextState.context
        }
        actions = @(ConvertTo-SetupCopilotActionCatalogForModel -Actions @($contextState.actions))
    }
    if ((Get-SetupCopilotModelSource) -eq 'copilot') {
        $selectedModel = if (-not [string]::IsNullOrWhiteSpace([string]$script:SetupCopilotPreferredModel)) {
            [string]$script:SetupCopilotPreferredModel
        }
        else {
            [string]$env:ALM4DATAVERSE_COPILOT_MODEL
        }
        if (-not [string]::IsNullOrWhiteSpace($selectedModel)) {
            $config.model = $selectedModel
        }
    }
    $repositoryRoot = Get-SetupCopilotRepositoryRoot
    if (-not [string]::IsNullOrWhiteSpace($repositoryRoot)) {
        $config.repositoryRoot = $repositoryRoot
    }
    Write-SetupCopilotSidecarObject -Transport $process -Message $config
    return $true
}

function Invoke-SetupCopilotSidecarChat {
    <#
    .SYNOPSIS
        Sends one chat request and waits for the sidecar reply.
    .OUTPUTS
        OrderedDictionary with Success, Text, Plan, ErrorCode and ErrorMessage.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)][string]$Message)

    $result = [ordered]@{ Success = $false; Text = ''; Plan = $null; ErrorCode = ''; ErrorMessage = '' }
    try {
        $authenticated = Invoke-SetupCopilotSidecarConfigure
        if (-not $authenticated) {
            $result.ErrorCode = 'not-authenticated'
            $result.ErrorMessage = if ($script:SetupCopilotSidecarStatus) { [string]$script:SetupCopilotSidecarStatus.message } else { 'GitHub Copilot is not signed in.' }
            return $result
        }
        $process = $script:SetupCopilotSidecarProcess
        $requestId = [guid]::NewGuid().ToString('n')
        $request = [ordered]@{ type = 'chat'; requestId = $requestId; message = $Message }
        Write-SetupCopilotSidecarObject -Transport $process -Message $request
        $deadline = [DateTime]::UtcNow.AddMinutes(4)
        while ($true) {
            if ([DateTime]::UtcNow -ge $deadline) { throw 'The Copilot assistant did not answer in time.' }
            $remaining = [int][Math]::Max(1000, ($deadline - [DateTime]::UtcNow).TotalMilliseconds)
            $sidecarEvent = Read-SetupCopilotSidecarMessage -Process $process -TimeoutMilliseconds $remaining
            if ($null -eq $sidecarEvent) { continue }
            $type = [string](Get-OptionalObjectPropertyValue -InputObject $sidecarEvent -PropertyName 'type')
            if ($type -eq 'status') {
                Set-SetupCopilotSidecarStatus -Message $sidecarEvent
                continue
            }
            $eventRequestId = [string](Get-OptionalObjectPropertyValue -InputObject $sidecarEvent -PropertyName 'requestId')
            if ($eventRequestId -ne $requestId) { continue }
            if ($type -eq 'reply') {
                $result.Success = $true
                $result.Text = [string](Get-OptionalObjectPropertyValue -InputObject $sidecarEvent -PropertyName 'text')
                $result.Plan = Get-OptionalObjectPropertyValue -InputObject $sidecarEvent -PropertyName 'plan'
                return $result
            }
            if ($type -eq 'error') {
                $result.ErrorCode = [string](Get-OptionalObjectPropertyValue -InputObject $sidecarEvent -PropertyName 'code')
                $result.ErrorMessage = [string](Get-OptionalObjectPropertyValue -InputObject $sidecarEvent -PropertyName 'message')
                return $result
            }
        }
    }
    catch {
        $result.ErrorCode = 'unavailable'
        $result.ErrorMessage = $_.Exception.Message
        Stop-SetupCopilotSidecar
        return $result
    }
}

function Update-SetupCopilotModelList {
    # Requests the authenticated Copilot account's model list and stores it for the picker.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Refreshes in-memory model choices for the current setup session.')]
    [CmdletBinding()]
    param()

    if ((Get-SetupCopilotModelSource) -ne 'copilot') { return }
    $process = $script:SetupCopilotSidecarProcess
    if ($null -eq $process -or $process.HasExited) { return }
    try {
        $requestId = [guid]::NewGuid().ToString('n')
        $request = [ordered]@{ type = 'models'; requestId = $requestId }
        Write-SetupCopilotSidecarObject -Transport $process -Message $request
        $deadline = [DateTime]::UtcNow.AddSeconds(30)
        while ([DateTime]::UtcNow -lt $deadline) {
            $remaining = [int][Math]::Max(1000, ($deadline - [DateTime]::UtcNow).TotalMilliseconds)
            $message = Read-SetupCopilotSidecarMessage -Process $process -TimeoutMilliseconds $remaining
            if ($null -eq $message) { continue }
            $messageType = [string](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'type')
            if ($messageType -eq 'status') { Set-SetupCopilotSidecarStatus -Message $message; continue }
            $eventRequestId = [string](Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'requestId')
            if ($eventRequestId -ne $requestId) { continue }
            if ($messageType -eq 'error') { return }
            if ($messageType -eq 'models') {
                $models = [System.Collections.Generic.List[object]]::new()
                foreach ($model in @(Get-OptionalObjectPropertyValue -InputObject $message -PropertyName 'models')) {
                    $id = [string](Get-OptionalObjectPropertyValue -InputObject $model -PropertyName 'id')
                    if ([string]::IsNullOrWhiteSpace($id)) { continue }
                    $name = [string](Get-OptionalObjectPropertyValue -InputObject $model -PropertyName 'name')
                    if ([string]::IsNullOrWhiteSpace($name)) { $name = $id }
                    $models.Add([ordered]@{ id = $id; name = $name })
                }
                $ids = @($models | ForEach-Object { [string]$_.id })
                $preferred = [string]$script:SetupCopilotPreferredModel
                if ([string]::IsNullOrWhiteSpace($preferred)) { $preferred = [string]$env:ALM4DATAVERSE_COPILOT_MODEL }
                $selected = ''
                if (-not [string]::IsNullOrWhiteSpace($preferred) -and $preferred -in $ids) {
                    $selected = $preferred
                }
                elseif ('auto' -in $ids) {
                    $selected = 'auto'
                }
                elseif ($ids.Count -gt 0) {
                    $selected = [string]$ids[0]
                }
                if (-not [string]::IsNullOrWhiteSpace($selected)) {
                    $script:SetupCopilotPreferredModel = $selected
                }
                Set-SetupCopilotUiState -Models $models.ToArray() -SelectedModel $selected
                return
            }
        }
    }
    catch {
        Write-Verbose "Could not load the Copilot model list: $($_.Exception.Message)"
    }
}

function Test-SetupCopilotSidecarAuthentication {
    # Restarts the sidecar and reads a fresh authentication status. Used by Check again
    # after the operator signs in through another tool.
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    Stop-SetupCopilotSidecar
    $process = Start-SetupCopilotSidecar
    $authenticated = Initialize-SetupCopilotSidecarHandshake -Process $process
    $script:SetupCopilotSidecarNeedsHandshake = $false
    if ($authenticated) {
        $null = Invoke-SetupCopilotSidecarConfigure
        Update-SetupCopilotModelList
    }
    return $authenticated
}

function Set-SetupCopilotAgentContinuationReady {
    # Marks the active agent run ready for the browser loop to request its next turn.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates in-memory browser agent state for the current setup session.')]
    [CmdletBinding()]
    param()

    $null = Get-SetupCopilotUiState
    if (-not [bool]$script:SetupCopilotUiState.agentActive) { return }
    $script:SetupCopilotUiState.agentWaiting = $true
    $script:SetupCopilotUiState.agentPaused = $false
    $script:SetupCopilotUiState.agentPausedReason = ''
    $script:SetupCopilotUiState.agentWakeId = [int]$script:SetupCopilotUiState.agentWakeId + 1
}

function Set-SetupCopilotAgentPaused {
    # Pauses the active agent loop until the operator finishes an operator-only screen.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates in-memory browser agent state for the current setup session.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Reason)

    $null = Get-SetupCopilotUiState
    $script:SetupCopilotUiState.agentWaiting = $false
    $script:SetupCopilotUiState.agentPaused = $true
    $script:SetupCopilotUiState.agentPausedReason = $Reason
}

function Resume-SetupCopilotAgentAfterOperator {
    # Resumes an active agent after the operator has answered a protected prompt.
    [CmdletBinding()]
    param()

    if (-not [bool]$script:SetupCopilotAgentResumeAfterPrompt) { return }
    $script:SetupCopilotAgentResumeAfterPrompt = $false
    Set-SetupCopilotAgentContinuationReady
}

function Stop-SetupCopilotAgentRun {
    # Ends agent control for the current run and clears any pending continuation.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates in-memory browser agent state for the current setup session.')]
    [CmdletBinding()]
    param([Parameter()][AllowEmptyString()][string]$Message = '')

    $null = Get-SetupCopilotUiState
    $wasActive = [bool]$script:SetupCopilotUiState.agentActive
    $script:SetupCopilotUiState.agentActive = $false
    $script:SetupCopilotUiState.agentWaiting = $false
    $script:SetupCopilotUiState.agentPaused = $false
    $script:SetupCopilotUiState.agentPausedReason = ''
    $script:SetupCopilotAgentResumeAfterPrompt = $false
    $script:SetupCopilotAgentTurnCount = 0
    if ($wasActive -and -not [string]::IsNullOrWhiteSpace($Message)) {
        Add-SetupCopilotMessage -Role 'assistant' -Text $Message -Kind 'warning'
    }
}

function Invoke-SetupCopilotChatTurn {
    # Runs one sidecar chat turn for either a user message or an agent continuation.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][switch]$AgentContinuation
    )

    if (-not (Get-SetupCopilotPreference).Enabled) {
        if (-not $AgentContinuation) {
            Set-SetupCopilotUiState -Status 'off' -Notice 'Turn on Copilot before sending a message.'
            Publish-SetupWebState -Force
        }
        return
    }

    if ($AgentContinuation) {
        Set-SetupCopilotUiState -Status 'busy' -Notice '' -AgentWaiting $false -AgentPaused $false -AgentPausedReason ''
    }
    else {
        Add-SetupCopilotMessage -Role 'user' -Text $Message
        $script:SetupCopilotAgentTurnCount = 0
        $script:SetupCopilotAgentResumeAfterPrompt = $false
        Set-SetupCopilotUiState -Status 'busy' -Notice '' -AgentActive $true -AgentWaiting $false -AgentPaused $false -AgentPausedReason ''
    }
    Publish-SetupWebState -Force

    $response = Invoke-SetupCopilotSidecarChat -Message $Message
    if ($response.Success) {
        if (-not [string]::IsNullOrWhiteSpace([string]$response.Text)) {
            Add-SetupCopilotMessage -Role 'assistant' -Text ([string]$response.Text)
        }
        if ((Get-SetupCopilotModelSource) -eq 'copilot' -and @($script:SetupCopilotUiState.models).Count -eq 0) {
            Update-SetupCopilotModelList
        }
        $contextActions = @()
        if ($script:SetupCopilotContext) { $contextActions = @($script:SetupCopilotContext.actions) }
        $plan = $null
        $planFailed = $false
        if ($null -ne $response.Plan) {
            try {
                $plan = ConvertTo-SetupCopilotPlan -Proposal $response.Plan -Actions $contextActions
            }
            catch {
                $planFailed = $true
                Add-SetupCopilotMessage -Role 'assistant' -Text ('I could not prepare that plan. ' + $_.Exception.Message)
            }
        }
        if ($planFailed) {
            Stop-SetupCopilotAgentRun
            Set-SetupCopilotUiState -Status 'ready' -ClearPlan -Notice ''
        }
        elseif ($null -ne $plan) {
            $hasHighRisk = @($plan.steps | Where-Object { [bool]$_.requiresConfirmation -or [string]$_.risk -eq 'high' }).Count -gt 0
            $hasFileEdits = @($plan.fileEdits).Count -gt 0
            $plan['autoRun'] = (-not $hasHighRisk -and -not $hasFileEdits)
            $pauseForPlan = ([bool]$script:SetupCopilotUiState.agentActive -and -not [bool]$plan['autoRun'])
            Set-SetupCopilotUiState -Status 'ready' -Plan $plan -PlanNote '' -Notice '' -AgentWaiting $false -AgentPaused $pauseForPlan -AgentPausedReason $(if ($pauseForPlan) { 'Waiting for you to approve the proposed plan.' } else { '' })
        }
        else {
            Stop-SetupCopilotAgentRun
            Set-SetupCopilotUiState -Status 'ready' -ClearPlan -Notice ''
        }
    }
    elseif ($response.ErrorCode -eq 'not-authenticated') {
        Stop-SetupCopilotAgentRun
        $flow = Start-SetupCopilotDeviceFlow
        if ($flow.state -eq 'device-code') {
            Set-SetupCopilotUiState -Status 'device-code' -DeviceCode $flow.userCode -VerificationUri $flow.verificationUri -Notice '' -RuntimeReady $true -ClearPlan
        }
        else {
            $authMessage = if ([string]::IsNullOrWhiteSpace([string]$response.ErrorMessage)) { 'GitHub Copilot is not signed in. Choose Sign in with GitHub to continue.' } else { [string]$response.ErrorMessage + ' Choose Sign in with GitHub to continue.' }
            Set-SetupCopilotUiState -Status 'needs-sign-in' -Notice $authMessage -ClearPlan -ClearDeviceCode
        }
    }
    else {
        Stop-SetupCopilotAgentRun
        $errorMessage = if ([string]::IsNullOrWhiteSpace([string]$response.ErrorMessage)) { 'The Copilot assistant is unavailable.' } else { [string]$response.ErrorMessage }
        Add-SetupCopilotMessage -Role 'assistant' -Text ('I could not complete that request. ' + $errorMessage)
        Set-SetupCopilotUiState -Status 'ready' -Notice '' -ClearPlan
    }
    Publish-SetupWebState -Force
}

function Invoke-SetupCopilotUiAction {
    <#
    .SYNOPSIS
        Handles browser assistant actions that are not approved plan execution.
    .DESCRIPTION
        Called synchronously from Read-SetupWebAction on the setup thread. Enabling may
        install the pinned runtime; chat calls the sidecar and publishes the result.
        Plan execution is deliberately excluded so the active surface can validate and
        execute it against its own registered action handler.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Action)

    $operation = [string](Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'operation')
    if ($operation -eq 'execute') { return }

    if (Test-SetupCopilotDisabled) {
        Set-SetupCopilotUiState -Status 'disabled' -Notice 'The Copilot assistant is disabled by policy on this computer.'
        Publish-SetupWebState -Force
        return
    }

    switch ($operation) {
        'enable' {
            Set-SetupCopilotPreference -Enabled $true
            Set-SetupCopilotUiState -Status 'busy' -Notice 'Preparing the pinned assistant runtime…' -RuntimeReady $false
            Publish-SetupWebState -Force
            try {
                $authenticated = Test-SetupCopilotSidecarAuthentication
                if ($authenticated) {
                    Set-SetupCopilotUiState -Status 'ready' -Notice '' -RuntimeReady $true -ClearDeviceCode
                }
                else {
                    $flow = Start-SetupCopilotDeviceFlow
                    if ($flow.state -eq 'device-code') {
                        Set-SetupCopilotUiState -Status 'device-code' -DeviceCode $flow.userCode -VerificationUri $flow.verificationUri -Notice '' -RuntimeReady $true -ClearPlan
                    }
                    elseif ($flow.state -eq 'authenticated') {
                        Set-SetupCopilotUiState -Status 'ready' -Notice '' -RuntimeReady $true -ClearDeviceCode
                    }
                    else {
                        $message = if ([string]::IsNullOrWhiteSpace([string]$flow.message)) { 'GitHub Copilot is not signed in.' } else { [string]$flow.message }
                        Set-SetupCopilotUiState -Status 'needs-sign-in' -Notice $message -RuntimeReady $true -ClearDeviceCode
                    }
                }
            }
            catch {
                Set-SetupCopilotUiState -Status 'unavailable' -RuntimeReady $false -Notice $_.Exception.Message
            }
            Publish-SetupWebState -Force
        }
        'check' {
            Set-SetupCopilotUiState -Status 'busy' -Notice 'Checking the existing Copilot sign-in on this computer…'
            Publish-SetupWebState -Force
            try {
                $authenticated = Test-SetupCopilotSidecarAuthentication
                if ($authenticated) {
                    Set-SetupCopilotUiState -Status 'ready' -RuntimeReady $true -Notice '' -ClearDeviceCode
                }
                else {
                    $flow = Start-SetupCopilotDeviceFlow
                    if ($flow.state -eq 'device-code') {
                        Set-SetupCopilotUiState -Status 'device-code' -DeviceCode $flow.userCode -VerificationUri $flow.verificationUri -Notice '' -RuntimeReady $true -ClearPlan
                    }
                    elseif ($flow.state -eq 'authenticated') {
                        Set-SetupCopilotUiState -Status 'ready' -RuntimeReady $true -Notice '' -ClearDeviceCode
                    }
                    else {
                        $message = if ([string]::IsNullOrWhiteSpace([string]$flow.message)) { [string]$script:SetupCopilotSidecarStatus.message } else { [string]$flow.message }
                        if ([string]::IsNullOrWhiteSpace($message)) { $message = 'GitHub Copilot is not signed in.' }
                        Set-SetupCopilotUiState -Status 'needs-sign-in' -RuntimeReady $true -Notice $message -ClearDeviceCode
                    }
                }
            }
            catch {
                Set-SetupCopilotUiState -Status 'unavailable' -RuntimeReady $false -Notice $_.Exception.Message
            }
            Publish-SetupWebState -Force
        }
        'select-model' {
            $model = [string](Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'model')
            if ($model.Length -gt 200) { return }
            $model = $model.Trim()
            $null = Get-SetupCopilotUiState
            if ((Get-SetupCopilotModelSource) -ne 'copilot') { return }
            $modelIds = @($script:SetupCopilotUiState.models | ForEach-Object { [string]$_.id })
            if ([string]::IsNullOrWhiteSpace($model) -or $model -notin $modelIds) { return }
            $script:SetupCopilotPreferredModel = $model
            Set-SetupCopilotUiState -SelectedModel $model -Notice ''
            Save-SetupCopilotModelPreference
            if ((Get-SetupCopilotPreference).Enabled -and [string]$script:SetupCopilotUiState.status -eq 'ready') {
                $null = Invoke-SetupCopilotSidecarConfigure
            }
            Publish-SetupWebState -Force
        }
        'set-byok-model' {
            $model = [string](Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'model')
            if ($model.Length -gt 200) { return }
            $model = $model.Trim()
            if ((Get-SetupCopilotModelSource) -ne 'byok') { return }
            $null = Get-SetupCopilotUiState
            if ([string]::IsNullOrWhiteSpace($model)) {
                Set-SetupCopilotUiState -Notice 'Enter a model name for the BYOK endpoint.'
                Publish-SetupWebState -Force
                return
            }
            $effective = Get-SetupCopilotByokEffectiveConfig
            if ([string]$effective.Model -eq $model) {
                Set-SetupCopilotUiState -Notice ''
                Publish-SetupWebState -Force
                return
            }
            $previousOverride = $script:SetupCopilotByokOverride
            $persistedKey = [string](Get-OptionalObjectPropertyValue -InputObject $previousOverride -PropertyName 'ApiKey')
            $script:SetupCopilotByokOverride = [ordered]@{
                BaseUrl         = [string]$effective.BaseUrl
                Model           = $model
                ApiKey          = $persistedKey
                ApiKeyCommand   = ''
                Type            = [string]$effective.Type
                Provider        = [string]$effective.Provider
                WireApi         = [string]$effective.WireApi
                AzureApiVersion = [string]$effective.AzureApiVersion
            }
            Stop-SetupCopilotSidecar
            Set-SetupCopilotUiState -Status 'busy' -Notice 'Switching the BYOK model…' -RuntimeReady $false -ClearDeviceCode -ClearPlan
            Publish-SetupWebState -Force
            try {
                $authenticated = Test-SetupCopilotSidecarAuthentication
                if (-not $authenticated) { throw 'The BYOK endpoint could not be started.' }
                Set-SetupCopilotUiState -Status 'ready' -Notice '' -RuntimeReady $true -ClearDeviceCode
                Save-SetupCopilotModelPreference
            }
            catch {
                Stop-SetupCopilotSidecar
                $script:SetupCopilotByokOverride = $previousOverride
                Set-SetupCopilotUiState -Status 'ready' -RuntimeReady $false -Notice ('Could not switch model. ' + $_.Exception.Message)
            }
            Publish-SetupWebState -Force
        }
        'use-byok' {
            Stop-SetupCopilotDeviceFlow
            $baseUrl = ([string](Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'baseUrl')).Trim()
            $model = ([string](Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'model')).Trim()
            $typeRaw = ([string](Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'type')).Trim()
            $type = if ([string]::IsNullOrWhiteSpace($typeRaw)) { 'openai' } else { $typeRaw.ToLowerInvariant() }
            $uri = $null
            $draftBaseUrl = $baseUrl
            if (-not [string]::IsNullOrWhiteSpace($baseUrl) -and [uri]::TryCreate($baseUrl, [UriKind]::Absolute, [ref]$uri) -and -not [string]::IsNullOrWhiteSpace($uri.UserInfo)) {
                $draftBaseUrl = ''
            }
            $script:SetupCopilotByokDraft = [ordered]@{ BaseUrl = $draftBaseUrl; Model = $model; Type = $type }
            $previousSource = Get-SetupCopilotModelSource
            $previousOverride = $script:SetupCopilotByokOverride
            $previousPersistedKey = [string](Get-OptionalObjectPropertyValue -InputObject $previousOverride -PropertyName 'ApiKey')
            $startedByok = $false
            try {
                $apiKey = ([string](Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'apiKey')).Trim()
                if ([string]::IsNullOrWhiteSpace($baseUrl) -or $baseUrl.Length -gt 2048 -or -not [uri]::TryCreate($baseUrl, [UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -notin @('http', 'https') -or [string]::IsNullOrWhiteSpace($uri.Host)) {
                    throw 'Enter an http or https endpoint URL for BYOK.'
                }
                if (-not [string]::IsNullOrWhiteSpace($uri.UserInfo)) {
                    throw 'The BYOK endpoint URL must not include a username or password. Use the API key field instead.'
                }
                if ([string]::IsNullOrWhiteSpace($model)) { throw 'Enter a model name for BYOK.' }
                if ($apiKey.Length -gt 8192) { throw 'The BYOK API key is too long.' }
                if ($type -notin @('openai', 'azure', 'anthropic', 'google')) { throw 'BYOK type must be openai, azure, anthropic, or google.' }
                $effectiveApiKey = if (-not [string]::IsNullOrWhiteSpace($apiKey)) { $apiKey } else { $previousPersistedKey }
                $script:SetupCopilotByokOverride = [ordered]@{
                    BaseUrl         = $baseUrl
                    Model           = $model
                    ApiKey          = $effectiveApiKey
                    ApiKeyCommand   = ''
                    Type            = $type
                    Provider        = 'byok'
                    WireApi         = ''
                    AzureApiVersion = ''
                }
                $script:SetupCopilotModelSource = 'byok'
                $startedByok = $true
                Stop-SetupCopilotSidecar
                $pref = Get-SetupCopilotPreference
                if (-not $pref.Enabled) {
                    $script:SetupCopilotByokDraft = $null
                    Save-SetupCopilotModelPreference
                    Set-SetupCopilotUiState -Status 'off' -Notice '' -RuntimeReady $false -ClearDeviceCode -ClearPlan -Models @() -SelectedModel ''
                    Publish-SetupWebState -Force
                    return
                }
                Set-SetupCopilotUiState -Status 'busy' -Notice 'Connecting to your BYOK endpoint…' -RuntimeReady $false -ClearDeviceCode -ClearPlan -Models @() -SelectedModel ''
                Publish-SetupWebState -Force
                $authenticated = Test-SetupCopilotSidecarAuthentication
                if (-not $authenticated) { throw 'The BYOK endpoint could not be started.' }
                $script:SetupCopilotByokDraft = $null
                Save-SetupCopilotModelPreference
                Set-SetupCopilotUiState -Status 'ready' -Notice '' -RuntimeReady $true -ClearDeviceCode -ClearPlan -Models @() -SelectedModel ''
            }
            catch {
                if ($startedByok) {
                    Stop-SetupCopilotSidecar
                    $script:SetupCopilotModelSource = $previousSource
                    $script:SetupCopilotByokOverride = $previousOverride
                }
                Set-SetupCopilotUiState -Status 'needs-sign-in' -Notice $_.Exception.Message -RuntimeReady $false -ClearDeviceCode -ClearPlan
            }
            Publish-SetupWebState -Force
        }
        'auth-begin' {
            if ((Get-SetupCopilotModelSource) -ne 'copilot') {
                $script:SetupCopilotModelSource = 'copilot'
                Stop-SetupCopilotSidecar
                Save-SetupCopilotModelPreference
                Set-SetupCopilotUiState -Notice '' -RuntimeReady $false -Models @() -SelectedModel ''
            }
            Set-SetupCopilotUiState -Status 'busy' -Notice 'Starting GitHub device sign-in.'
            Publish-SetupWebState -Force
            try {
                $flow = Start-SetupCopilotDeviceFlow
                if ($flow.state -eq 'device-code') {
                    Set-SetupCopilotUiState -Status 'device-code' -DeviceCode $flow.userCode -VerificationUri $flow.verificationUri -Notice '' -RuntimeReady $true
                }
                elseif ($flow.state -eq 'authenticated') {
                    Set-SetupCopilotUiState -Status 'ready' -Notice '' -RuntimeReady $true -ClearDeviceCode
                }
                else {
                    $message = if ([string]::IsNullOrWhiteSpace([string]$flow.message)) { 'GitHub sign-in could not start.' } else { [string]$flow.message }
                    Set-SetupCopilotUiState -Status 'needs-sign-in' -Notice $message -ClearDeviceCode
                }
            }
            catch {
                Set-SetupCopilotUiState -Status 'needs-sign-in' -Notice $_.Exception.Message -ClearDeviceCode
            }
            Publish-SetupWebState -Force
        }
        'auth-cancel' {
            Stop-SetupCopilotDeviceFlow
            Set-SetupCopilotUiState -Status 'needs-sign-in' -Notice '' -ClearDeviceCode
            Publish-SetupWebState -Force
        }
        'dismiss-plan' {
            $null = Get-SetupCopilotUiState
            $dismissedPlan = $script:SetupCopilotUiState.plan
            $lastPlan = if ($null -ne $dismissedPlan) {
                [ordered]@{ id = [string]$dismissedPlan.id; status = 'rejected'; message = 'The user dismissed the plan. Nothing ran.' }
            } else { $null }
            if ([bool]$script:SetupCopilotUiState.agentActive) {
                Stop-SetupCopilotAgentRun -Message 'Agent stopped because the plan was dismissed.'
            }
            Set-SetupCopilotUiState -Status (Get-SetupCopilotIdleStatus) -ClearPlan -Notice '' -LastPlan $lastPlan
            Publish-SetupWebState -Force
        }
        'enable-mcp' {
            try {
                $mcpRuntime = Get-SetupCopilotMcpRuntime
                Set-SetupCopilotMcpPreference -Enabled $true
                $script:SetupCopilotMcpInfo = $mcpRuntime
                $script:SetupCopilotMcpHttpError = ''
                try {
                    $null = Start-SetupCopilotMcpHttpServer -Runtime $mcpRuntime
                }
                catch {
                    Stop-SetupCopilotMcpHttpServer
                    $script:SetupCopilotMcpHttpError = $_.Exception.Message
                }
                Publish-SetupWebState -Force
            }
            catch {
                Set-SetupCopilotUiState -Status 'error' -Notice $_.Exception.Message
                Publish-SetupWebState -Force
            }
        }
        'disable-mcp' {
            Set-SetupCopilotMcpPreference -Enabled $false
            $script:SetupCopilotMcpInfo = $null
            $script:SetupCopilotMcpHttpError = ''
            Stop-SetupCopilotMcpHttpServer
            Publish-SetupWebState -Force
        }
        'propose-external' {
            $requestId = [string](Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'requestId')
            $setExternalError = {
                param($message)
                Set-SetupCopilotUiState -McpResult ([ordered]@{ requestId = $requestId; status = 'error'; message = $message })
                Publish-SetupWebState -Force
            }
            if (-not (Get-SetupCopilotPreference).McpEnabled) {
                & $setExternalError 'MCP access is not enabled in this setup session.'
                return
            }
            $expiresAtRaw = [string](Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'expiresAt')
            if (-not [string]::IsNullOrWhiteSpace($expiresAtRaw)) {
                $expiresAt = [DateTimeOffset]::MinValue
                $parsedExpiresAt = [DateTimeOffset]::TryParse($expiresAtRaw, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref]$expiresAt)
                if (-not $parsedExpiresAt -or $expiresAt.UtcDateTime -le [DateTime]::UtcNow) {
                    & $setExternalError 'The plan proposal expired before setup could show it. Wait for the current setup step to finish, then propose it again.'
                    return
                }
            }
            $null = Get-SetupCopilotUiState
            if ($script:SetupCopilotUiState.Contains('plan') -and $null -ne $script:SetupCopilotUiState.plan) {
                & $setExternalError 'A plan is already waiting for approval in setup. Resolve that plan first.'
                return
            }
            try {
                $proposal = [pscustomobject]@{
                    summary       = [string](Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'summary')
                    steps         = @(Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'steps')
                    fileEdits     = @(Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'fileEdits')
                    promptChoices = @(Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'promptChoices')
                }
                $contextActions = @()
                if ($script:SetupCopilotContext) { $contextActions = @($script:SetupCopilotContext.actions) }
                $plan = ConvertTo-SetupCopilotPlan -Proposal $proposal -Actions $contextActions
            }
            catch {
                & $setExternalError $_.Exception.Message
                return
            }
            Add-SetupCopilotMessage -Role 'assistant' -Text 'Your own AI assistant proposed a plan. Review it here before anything runs.'
            Set-SetupCopilotUiState -Plan $plan -PlanNote '' -McpResult ([ordered]@{ requestId = $requestId; status = 'pending'; planId = [string]$plan.id })
            Publish-SetupWebState -Force
        }
        'stop-agent' {
            $state = Get-SetupCopilotUiState
            if (-not $state.agentActive -and -not $state.agentWaiting -and -not $state.agentPaused) { return }
            Stop-SetupCopilotAgentRun -Message 'Agent stopped by operator.'
            Set-SetupCopilotUiState -Status (Get-SetupCopilotIdleStatus) -ClearPlan -Notice ''
            Publish-SetupWebState -Force
        }
        'agent-continue' {
            $state = Get-SetupCopilotUiState
            if (-not $state.agentActive -or -not $state.agentWaiting) { return }
            if (-not (Get-SetupCopilotPreference).Enabled) {
                Stop-SetupCopilotAgentRun -Message 'Agent stopped because the built-in assistant is not enabled.'
                Publish-SetupWebState -Force
                return
            }
            $setupFinished = [bool](Get-Variable -Name 'SetupWebFinished' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
            $currentPrompt = Get-Variable -Name 'SetupWebPrompt' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
            $promptKind = if ($null -ne $currentPrompt) { [string](Get-OptionalObjectPropertyValue -InputObject $currentPrompt -PropertyName 'kind') } else { '' }
            if ($setupFinished -or $promptKind -in @('complete', 'stopped', 'error')) {
                Stop-SetupCopilotAgentRun -Message 'Agent finished because setup reached a terminal screen.'
                Publish-SetupWebState -Force
                return
            }
            $choiceState = $script:SetupCopilotActivePromptChoiceState
            if ($null -ne $choiceState) {
                if ([bool]$choiceState.OperatorOnly) {
                    $reason = if ([string]$choiceState.OperatorOnlyKind -eq 'final') {
                        'Waiting for you to confirm applying changes.'
                    }
                    else {
                        'Waiting for you to confirm an immediate action.'
                    }
                    Set-SetupCopilotAgentPaused -Reason $reason
                    Publish-SetupWebState -Force
                    return
                }
                if ([string]$choiceState.Kind -eq 'secret') {
                    Set-SetupCopilotAgentPaused -Reason 'Waiting for you to enter a secret value.'
                    Publish-SetupWebState -Force
                    return
                }
                if (-not [bool]$choiceState.Supported) {
                    Stop-SetupCopilotAgentRun -Message 'Agent stopped because this setup screen needs operator input.'
                    Publish-SetupWebState -Force
                    return
                }
            }
            if ($script:SetupCopilotAgentTurnCount -ge $script:SetupCopilotAgentMaxTurns) {
                Stop-SetupCopilotAgentRun -Message 'Agent stopped after reaching the action limit.'
                Publish-SetupWebState -Force
                return
            }
            $script:SetupCopilotAgentTurnCount++
            Invoke-SetupCopilotChatTurn -Message $script:SetupCopilotAgentContinuationMessage -AgentContinuation
        }
        'chat' {
            $message = [string](Get-OptionalObjectPropertyValue -InputObject $Action -PropertyName 'message')
            if ([string]::IsNullOrWhiteSpace($message)) { return }
            if ($message.Length -gt 8000) { $message = $message.Substring(0, 8000) }
            Invoke-SetupCopilotChatTurn -Message $message
        }
    }
}

function Get-SetupCopilotIdleStatus {
    <#
    .SYNOPSIS
        Returns the assistant status to show after a plan finishes or is dismissed.
    .DESCRIPTION
        An MCP-only session must stay in its MCP panel instead of switching to the
        built-in chat composer.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if ((Get-SetupCopilotPreference).Enabled) { return 'ready' }
    return 'off'
}

function Initialize-SetupCopilotMcpHttpEndpoint {
    # Starts the loopback HTTP MCP endpoint when MCP access is already enabled.
    [CmdletBinding()]
    param()

    if (-not (Get-SetupCopilotPreference).McpEnabled) { return }
    if (-not [string]::IsNullOrWhiteSpace($script:SetupCopilotMcpHttpError)) { return }
    if ($null -ne $script:SetupCopilotMcpHttpProcess) {
        if (-not $script:SetupCopilotMcpHttpProcess.HasExited) { return }
        Stop-SetupCopilotMcpHttpServer
        $script:SetupCopilotMcpHttpError = 'The HTTP MCP endpoint stopped. Turn MCP access off and on to restart it.'
        return
    }
    try {
        $runtime = if ($null -ne $script:SetupCopilotMcpInfo) { $script:SetupCopilotMcpInfo } else { Get-SetupCopilotMcpRuntime }
        $null = Start-SetupCopilotMcpHttpServer -Runtime $runtime
    }
    catch {
        Stop-SetupCopilotMcpHttpServer
        $script:SetupCopilotMcpHttpError = $_.Exception.Message
    }
}

function Get-SetupCopilotUiState {
    <#
    .SYNOPSIS
        Returns the session-only browser assistant state.
    .DESCRIPTION
        The returned object is published in the browser state snapshot. It never
        contains action payloads, tokens or provider credentials. The browser uses it
        to render consent, messages, notices and the current pending plan.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    Initialize-SetupCopilotSavedPreference
    $modelSource = Get-SetupCopilotModelSource
    if ($null -eq $script:SetupCopilotUiState) {
        $status = if (Test-SetupCopilotDisabled) {
            'disabled'
        }
        elseif ((Get-SetupCopilotPreference).Enabled) {
            if ($modelSource -eq 'byok' -and -not (Get-SetupCopilotByokStatus).Configured) { 'needs-sign-in' } else { 'ready' }
        }
        else { 'off' }
        $initialModel = if ($modelSource -eq 'copilot' -and -not [string]::IsNullOrWhiteSpace([string]$script:SetupCopilotPreferredModel)) { [string]$script:SetupCopilotPreferredModel } else { '' }
        $script:SetupCopilotUiState = [ordered]@{
            status         = $status
            policyDisabled = (Test-SetupCopilotDisabled)
            runtimeReady   = $false
            notice         = ''
            messages       = @()
            plan           = $null
            planNote       = ''
            lastPlan       = $null
            mcpResult      = $null
            deviceCode     = ''
            verificationUri = ''
            models         = @()
            selectedModel  = $initialModel
            agentActive    = $false
            agentWaiting   = $false
            agentPaused    = $false
            agentPausedReason = ''
            agentWakeId    = 0
        }
    }

    $state = [ordered]@{
        status         = [string]$script:SetupCopilotUiState.status
        policyDisabled = (Test-SetupCopilotDisabled)
        runtimeReady   = [bool]$script:SetupCopilotUiState.runtimeReady
        notice         = [string]$script:SetupCopilotUiState.notice
        messages       = @($script:SetupCopilotUiState.messages)
        plan           = $script:SetupCopilotUiState.plan
        mcpEnabled     = [bool](Get-SetupCopilotPreference).McpEnabled
        agentActive    = [bool]$script:SetupCopilotUiState.agentActive
        agentWaiting   = [bool]$script:SetupCopilotUiState.agentWaiting
        agentPaused    = [bool]$script:SetupCopilotUiState.agentPaused
        agentPausedReason = [string]$script:SetupCopilotUiState.agentPausedReason
        agentWakeId    = [int]$script:SetupCopilotUiState.agentWakeId
    }
    $byokState = Get-SetupCopilotByokStatus
    $state['byok'] = [bool]$byokState.Configured
    if ($byokState.Configured) {
        $state['byokHost'] = [string]$byokState.Host
    }
    if ($state.mcpEnabled) {
        Initialize-SetupCopilotMcpHttpEndpoint
        if (-not [string]::IsNullOrWhiteSpace($script:SetupCopilotMcpHttpUrl)) {
            $state['mcpHttpUrl'] = [string]$script:SetupCopilotMcpHttpUrl
            $state['mcpHttpToken'] = [string]$script:SetupCopilotMcpHttpToken
        }
        if (-not [string]::IsNullOrWhiteSpace($script:SetupCopilotMcpHttpError)) {
            $state['mcpHttpError'] = [string]$script:SetupCopilotMcpHttpError
        }
    }
    if ($script:SetupCopilotUiState.Contains('planNote') -and -not [string]::IsNullOrEmpty([string]$script:SetupCopilotUiState.planNote)) {
        $state['planNote'] = [string]$script:SetupCopilotUiState.planNote
    }
    if ($script:SetupCopilotUiState.Contains('lastPlan') -and $null -ne $script:SetupCopilotUiState.lastPlan) {
        $state['lastPlan'] = $script:SetupCopilotUiState.lastPlan
    }
    if ($script:SetupCopilotUiState.Contains('mcpResult') -and $null -ne $script:SetupCopilotUiState.mcpResult) {
        $state['mcpResult'] = $script:SetupCopilotUiState.mcpResult
    }
    if ($script:SetupCopilotUiState.Contains('deviceCode') -and -not [string]::IsNullOrEmpty([string]$script:SetupCopilotUiState.deviceCode)) {
        $state['deviceCode'] = [string]$script:SetupCopilotUiState.deviceCode
        $state['verificationUri'] = [string]$script:SetupCopilotUiState.verificationUri
    }
    $state['modelSource'] = $modelSource
    $state['models'] = @($script:SetupCopilotUiState.models)
    $state['selectedModel'] = [string]$script:SetupCopilotUiState.selectedModel
    $state['byokBaseUrl'] = [string]$byokState.BaseUrl
    $state['byokModel'] = [string]$byokState.Model
    $state['byokType'] = [string]$byokState.Type
    $state['byokHasKey'] = [bool]$byokState.HasKey
    $savedPreference = Get-SetupCopilotPreference
    $state['byokKeyStored'] = ($null -ne $savedPreference.Byok -and -not [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $savedPreference.Byok -PropertyName 'ApiKey')))
    $draft = $script:SetupCopilotByokDraft
    $state['byokEntryBaseUrl'] = if ($null -ne $draft) { [string]$draft.BaseUrl } else { [string]$byokState.BaseUrl }
    $state['byokEntryModel'] = if ($null -ne $draft) { [string]$draft.Model } else { [string]$byokState.Model }
    $state['byokEntryType'] = if ($null -ne $draft) { [string]$draft.Type } else { [string]$byokState.Type }
    return $state
}

function Add-SetupCopilotMessage {
    <#
    .SYNOPSIS
        Appends one session-only message to the assistant transcript.
    .DESCRIPTION
        Kind marks agent action rows and status notices so the browser can render
        them differently from conversational messages. Default 'message' keeps
        ordinary user and assistant chat entries.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('user', 'assistant')][string]$Role,
        [Parameter(Mandatory)][string]$Text,
        [Parameter()][ValidateSet('message', 'action', 'warning', 'error')][string]$Kind = 'message'
    )

    $null = Get-SetupCopilotUiState
    $list = [System.Collections.Generic.List[object]]::new()
    foreach ($message in @($script:SetupCopilotUiState.messages)) { $list.Add($message) }
    $list.Add([ordered]@{ role = $Role; text = $Text; kind = $Kind })
    while ($list.Count -gt 24) { $list.RemoveAt(0) }
    $script:SetupCopilotUiState.messages = $list.ToArray()
}

function Add-SetupCopilotOperatorConfirmationResult {
    <#
    .SYNOPSIS
        Records the operator's response to an operator-only confirmation prompt.
    .DESCRIPTION
        Adds the prompt title, kind, guidance and response to the session-only
        confirmation history so later assistant turns, including a turn after a
        rejection, know what was shown and answered. Secret values are never recorded.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stores the operator response in the current in-memory setup session.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PromptId,
        [Parameter(Mandatory)][ValidateSet('Yes', 'No', 'Back', 'Cancelled')][string]$Response
    )

    $pending = if ($script:SetupCopilotOperatorConfirmationPrompts.ContainsKey($PromptId)) {
        $script:SetupCopilotOperatorConfirmationPrompts[$PromptId]
    }
    else { $null }
    if ($null -eq $pending) { return }
    $script:SetupCopilotOperatorConfirmationPrompts.Remove($PromptId)
    $list = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in @($script:SetupCopilotOperatorConfirmations)) { $list.Add($entry) }
    $list.Add([ordered]@{
            prompt           = [string]$pending.Prompt
            kind             = [string]$pending.Kind
            confirmationType = [string]$pending.ConfirmationType
            guidance         = @($pending.Guidance)
            response         = $Response
        })
    while ($list.Count -gt 20) { $list.RemoveAt(0) }
    $script:SetupCopilotOperatorConfirmations = $list.ToArray()
}

function Set-SetupCopilotUiState {
    <#
    .SYNOPSIS
        Updates the session-only assistant status shown in the browser.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates in-memory browser state for the current setup session.')]
    [CmdletBinding()]
    param(
        [Parameter()][string]$Status,
        [Parameter()][AllowNull()][object]$Notice,
        [Parameter()][AllowNull()][object]$RuntimeReady,
        [Parameter()][AllowNull()][object]$Plan,
        [Parameter()][AllowNull()][string]$PlanNote,
        [Parameter()][AllowNull()][object]$LastPlan,
        [Parameter()][AllowNull()][object]$McpResult,
        [Parameter()][AllowNull()][string]$DeviceCode,
        [Parameter()][AllowNull()][string]$VerificationUri,
        [Parameter()][AllowNull()][object]$Models,
        [Parameter()][AllowNull()][string]$SelectedModel,
        [Parameter()][AllowNull()][object]$AgentActive,
        [Parameter()][AllowNull()][object]$AgentWaiting,
        [Parameter()][AllowNull()][object]$AgentPaused,
        [Parameter()][AllowNull()][string]$AgentPausedReason,
        [Parameter()][AllowNull()][object]$AgentWakeId,
        [Parameter()][switch]$ClearDeviceCode,
        [Parameter()][switch]$ClearPlan
    )

    $null = Get-SetupCopilotUiState
    if ($PSBoundParameters.ContainsKey('Status')) { $script:SetupCopilotUiState.status = $Status }
    if ($PSBoundParameters.ContainsKey('Notice')) { $script:SetupCopilotUiState.notice = if ($null -eq $Notice) { '' } else { [string]$Notice } }
    if ($PSBoundParameters.ContainsKey('RuntimeReady')) { $script:SetupCopilotUiState.runtimeReady = [bool]$RuntimeReady }
    if ($PSBoundParameters.ContainsKey('LastPlan')) { $script:SetupCopilotUiState.lastPlan = $LastPlan }
    if ($PSBoundParameters.ContainsKey('McpResult')) { $script:SetupCopilotUiState.mcpResult = $McpResult }
    if ($ClearDeviceCode.IsPresent) {
        $script:SetupCopilotUiState.deviceCode = ''
        $script:SetupCopilotUiState.verificationUri = ''
    }
    elseif ($PSBoundParameters.ContainsKey('DeviceCode')) {
        $script:SetupCopilotUiState.deviceCode = if ($null -eq $DeviceCode) { '' } else { [string]$DeviceCode }
        $script:SetupCopilotUiState.verificationUri = if ($null -eq $VerificationUri) { '' } else { [string]$VerificationUri }
    }
    if ($PSBoundParameters.ContainsKey('Models')) { $script:SetupCopilotUiState.models = @($Models) }
    if ($PSBoundParameters.ContainsKey('SelectedModel')) { $script:SetupCopilotUiState.selectedModel = if ($null -eq $SelectedModel) { '' } else { [string]$SelectedModel } }
    if ($PSBoundParameters.ContainsKey('AgentActive')) { $script:SetupCopilotUiState.agentActive = [bool]$AgentActive }
    if ($PSBoundParameters.ContainsKey('AgentWaiting')) { $script:SetupCopilotUiState.agentWaiting = [bool]$AgentWaiting }
    if ($PSBoundParameters.ContainsKey('AgentPaused')) { $script:SetupCopilotUiState.agentPaused = [bool]$AgentPaused }
    if ($PSBoundParameters.ContainsKey('AgentPausedReason')) { $script:SetupCopilotUiState.agentPausedReason = if ($null -eq $AgentPausedReason) { '' } else { [string]$AgentPausedReason } }
    if ($PSBoundParameters.ContainsKey('AgentWakeId')) { $script:SetupCopilotUiState.agentWakeId = [int]$AgentWakeId }
    if ($ClearPlan.IsPresent) {
        if ($null -ne $script:SetupCopilotUiState.plan) {
            $clearedPlanId = [string](Get-OptionalObjectPropertyValue -InputObject $script:SetupCopilotUiState.plan -PropertyName 'id')
            if (-not [string]::IsNullOrWhiteSpace($clearedPlanId)) {
                $script:SetupCopilotPendingPlanData.Remove($clearedPlanId)
            }
        }
        $script:SetupCopilotUiState.plan = $null
        $script:SetupCopilotUiState.planNote = ''
    }
    elseif ($PSBoundParameters.ContainsKey('Plan')) {
        $previousPlanId = if ($null -ne $script:SetupCopilotUiState.plan) { [string](Get-OptionalObjectPropertyValue -InputObject $script:SetupCopilotUiState.plan -PropertyName 'id') } else { '' }
        $nextPlanId = if ($null -ne $Plan) { [string](Get-OptionalObjectPropertyValue -InputObject $Plan -PropertyName 'id') } else { '' }
        if (-not [string]::IsNullOrWhiteSpace($previousPlanId) -and $previousPlanId -ne $nextPlanId) {
            $script:SetupCopilotPendingPlanData.Remove($previousPlanId)
        }
        $script:SetupCopilotUiState.plan = $Plan
        $script:SetupCopilotUiState.planNote = if ($null -eq $PlanNote) { '' } else { [string]$PlanNote }
    }
}

function Set-SetupCopilotSetupMode {
    <#
    .SYNOPSIS
        Records whether setup is creating a new repository or modifying an existing one.
    .PARAMETER Mode
        New or modify. An empty value clears the recorded mode.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stores the setup mode in memory for assistant context.')]
    [CmdletBinding()]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Mode)

    $normalized = ([string]$Mode).Trim().ToLowerInvariant()
    $script:SetupCopilotSetupMode = if ($normalized -in @('new', 'modify')) { $normalized } else { '' }
    $overviewIsNested = $false
    if ($script:SetupCopilotSetupOverview -is [System.Collections.IDictionary] -and $script:SetupCopilotSetupOverview.Contains('returnToCaller')) {
        $overviewIsNested = [bool]$script:SetupCopilotSetupOverview['returnToCaller']
    }
    if ($null -ne $script:SetupCopilotSetupOverview -and -not $overviewIsNested -and -not [string]::IsNullOrWhiteSpace($script:SetupCopilotSetupMode)) {
        $script:SetupCopilotSetupOverview['mode'] = $script:SetupCopilotSetupMode
    }
}

function Clear-SetupCopilotPromptChoiceState {
    # Clears the current prompt choice model when a prompt is answered or replaced.
    [CmdletBinding()]
    param()

    $script:SetupCopilotActivePromptChoiceState = $null
}

function New-SetupCopilotPromptChoiceModel {
    <#
    .SYNOPSIS
        Builds the model-safe choice description and host validation state for a setup prompt.
    .DESCRIPTION
        Builds the model-safe options for menu, yes/no, multi-select, text, multi-line,
        repository browse, notice, review, action-detail and diff prompts. Text fields
        expose only whether a value may be empty and the current default. Secret
        prompts, the final apply confirmation and immediate-action confirmations never
        expose or accept assistant-proposed values.
    .OUTPUTS
        PSCustomObject with Context (published to the model) and State (kept by the host).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory prompt choice model without changing setup state.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Prompt)

    $promptId = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'id')
    $kind = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'kind')
    $title = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'title')
    $options = [System.Collections.Generic.List[string]]::new()
    $optionIndexes = [System.Collections.Generic.List[int]]::new()
    $selected = [System.Collections.Generic.List[string]]::new()
    $supported = $false
    $allowEmpty = $false
    $hasDefault = $false
    $defaultValue = ''
    $hint = 'No assistant choice is available on this screen.'
    $operatorOnly = [bool](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'operatorConfirmation')
    $operatorOnlyKind = 'immediate'
    if ($kind -eq 'review' -and [bool](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'confirmation')) {
        $operatorOnly = $true
        $operatorOnlyKind = 'final'
    }
    $browseEntries = [System.Collections.Generic.List[object]]::new()
    $continueLabel = ''
    $doneLabel = ''
    $currentPath = ''
    $allowFiles = $false

    switch ($kind) {
        'menu' {
            $itemIndex = 0
            foreach ($item in @(Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'items')) {
                if ([bool](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'dimmed')) { $itemIndex++; continue }
                $label = [string](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'label')
                if (-not [string]::IsNullOrWhiteSpace($label)) {
                    $options.Add($label)
                    $optionIndexes.Add($itemIndex)
                }
                $itemIndex++
            }
            $supported = $options.Count -gt 0
            $hint = if ($supported) { 'Use promptChoices with value set to one exact option label from options.' } else { 'This menu has no enabled choices.' }
        }
        'yesno' {
            $options.Add('Yes')
            $options.Add('No')
            $supported = $true
            $defaultValue = if ([bool](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'defaultYes')) { 'Yes' } else { 'No' }
            $hint = "Use promptChoices with boolean value true for Yes or false for No. The default is $defaultValue."
        }
        'multiselect' {
            $itemIndex = 0
            foreach ($item in @(Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'items')) {
                $label = [string](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'label')
                if (-not [string]::IsNullOrWhiteSpace($label)) {
                    $options.Add($label)
                    $optionIndexes.Add($itemIndex)
                    if ([bool](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'selected')) {
                        $selected.Add($label)
                    }
                }
                $itemIndex++
            }
            $supported = $options.Count -gt 0
            $hint = if ($supported) { 'Use promptChoices with value set to an array of exact option labels from options (use an empty array for none).' } else { 'This selection has no choices.' }
        }
        { $_ -in @('text', 'multiline') } {
            $defaultValue = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'default')
            $hasDefault = -not [string]::IsNullOrWhiteSpace($defaultValue)
            $allowEmpty = [bool](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'allowEmpty')
            $supported = $true
            $hint = 'Use promptChoices with the complete string value to submit.'
        }
        'secret' {
            $hint = 'Secret values must be entered by the user; promptChoices is not available.'
        }
        'notice' {
            $continueLabel = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'continueLabel')
            if ([string]::IsNullOrWhiteSpace($continueLabel)) { $continueLabel = 'Continue' }
            $options.Add($continueLabel)
            $supported = $true
            $hint = 'Use promptChoices with value set to one exact option label from options to acknowledge the notice.'
        }
        'review' {
            $doneLabel = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'doneLabel')
            if ([string]::IsNullOrWhiteSpace($doneLabel)) { $doneLabel = 'Done reviewing' }
            $options.Add($doneLabel)
            $supported = $true
            $hint = 'Use promptChoices with value set to one exact option label from options after reviewing.'
        }
        'reviewItem' {
            $options.Add('Close details')
            $supported = $true
            $hint = 'Use promptChoices with value set to one exact option label from options to close the details view.'
        }
        'diff' {
            $options.Add('Close diff')
            $supported = $true
            $hint = 'Use promptChoices with value set to one exact option label from options to close the file diff.'
        }
        'browse' {
            $currentPath = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'path')
            $allowFiles = [bool](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'allowFiles')
            foreach ($entry in @(Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'entries')) {
                $entryPath = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'path')
                if ([string]::IsNullOrWhiteSpace($entryPath)) { continue }
                $isDirectory = [bool](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'directory')
                $browseEntries.Add([pscustomobject]@{ Path = $entryPath; Directory = $isDirectory })
                $options.Add($entryPath)
            }
            if (-not [string]::IsNullOrWhiteSpace($currentPath)) { $options.Add('@up') }
            $options.Add('@current')
            $supported = $true
            $hint = "Use promptChoices with value set to one exact path from entries; '@current' selects the current folder and '@up' moves to its parent folder."
        }
        default {
            if ([string]::IsNullOrWhiteSpace($title)) { $hint = 'No assistant choice is available on this screen.' }
        }
    }

    if ($operatorOnly) {
        $options.Clear()
        $optionIndexes.Clear()
        $supported = $false
        $hint = if ($operatorOnlyKind -eq 'final') {
            'The final apply confirmation must be completed by the operator; promptChoices is not available.'
        }
        else {
            'This immediate-action confirmation must be answered by the operator; promptChoices is not available.'
        }
    }

    $context = [ordered]@{
        kind         = $kind
        supported    = $supported
        operatorOnly = $operatorOnly
        options      = @($options.ToArray())
        allowEmpty   = [bool]$allowEmpty
        hint         = $hint
    }
    if ($kind -eq 'multiselect') {
        $context['selected'] = @($selected.ToArray())
    }
    if ($kind -eq 'browse') {
        $context['currentPath'] = $currentPath
        $context['allowFiles'] = [bool]$allowFiles
        $context['entries'] = @($browseEntries.ToArray() | ForEach-Object { [ordered]@{ path = [string]$_.Path; directory = [bool]$_.Directory } })
    }
    if ($hasDefault) {
        $context['defaultValue'] = $defaultValue
    }
    if ($defaultValue -and -not $hasDefault -and $kind -eq 'yesno') {
        $context['defaultValue'] = $defaultValue
    }
    $state = [pscustomobject]@{
        PromptId           = $promptId
        Kind               = $kind
        Title              = $title
        Supported          = $supported
        OperatorOnly       = $operatorOnly
        OperatorOnlyKind   = $operatorOnlyKind
        Options            = @($options.ToArray())
        OptionIndexes      = @($optionIndexes.ToArray())
        AllowEmpty         = [bool]$allowEmpty
        HasDefault         = [bool]$hasDefault
        DefaultValue       = $defaultValue
        BrowseEntries      = @($browseEntries.ToArray())
        CurrentPath        = $currentPath
        AllowFiles         = [bool]$allowFiles
        ContinueLabel      = $continueLabel
        DoneLabel          = $doneLabel
    }
    return [pscustomobject]@{ Context = $context; State = $state }
}

function Resolve-SetupCopilotPromptChoice {
    <#
    .SYNOPSIS
        Validates one model-proposed screen choice and converts it to a normal prompt action.
    .OUTPUTS
        OrderedDictionary with Display (browser-safe plan metadata) and Pending (host payload).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory prompt choice plan entry without submitting it.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][object]$Choice,
        [Parameter()][AllowNull()][object]$State
    )

    if ($null -eq $State) {
        throw 'No setup screen choice is available on this screen.'
    }
    if ($State.Kind -eq 'secret') {
        throw 'The assistant cannot enter secret values. Enter this value yourself on the setup screen.'
    }
    if ([bool]$State.OperatorOnly) {
        if ([string]$State.OperatorOnlyKind -eq 'final') {
            throw 'The final apply confirmation must be completed by the operator and cannot be included in an assistant plan.'
        }
        throw 'This immediate-action confirmation must be completed by the operator and cannot be included in an assistant plan.'
    }
    if (-not [bool]$State.Supported) {
        throw 'No setup screen choice is available on this screen.'
    }
    if ([string]::IsNullOrWhiteSpace([string]$State.PromptId)) {
        throw 'The setup screen is no longer available. Prepare a new plan.'
    }
    $reason = [string](Get-OptionalObjectPropertyValue -InputObject $Choice -PropertyName 'reason')
    if ([string]::IsNullOrWhiteSpace($reason)) {
        throw 'A setup screen choice needs a reason.'
    }
    $hasValue = $false
    if ($Choice -is [System.Collections.IDictionary]) {
        $hasValue = $Choice.Contains('value')
        $value = if ($hasValue) { $Choice['value'] } else { $null }
    }
    else {
        $hasValue = @($Choice.PSObject.Properties.Name) -contains 'value'
        $value = if ($hasValue) { $Choice.value } else { $null }
    }
    if (-not $hasValue) { throw 'A setup screen choice needs a value.' }

    $options = @($State.Options)
    $optionIndexes = @($State.OptionIndexes)
    $findIndex = {
        param([string]$Label)
        $labelMatches = @(for ($index = 0; $index -lt $options.Count; $index++) {
                if ([string]$options[$index] -ceq $Label) { $index }
            })
        if ($labelMatches.Count -eq 0) { throw "The choice '$Label' is not available on this setup screen." }
        if ($labelMatches.Count -gt 1) { throw "The choice '$Label' is ambiguous on this setup screen." }
        return [int]$labelMatches[0]
    }

    switch ([string]$State.Kind) {
        'menu' {
            if ($value -isnot [string]) { throw 'A menu choice must be one option label string.' }
            $label = [string]$value
            $matchIndex = & $findIndex $label
            $title = "Choose $label"
            $summary = "Answers '$([string]$State.Title)' with '$label'."
            $payload = [ordered]@{ action = 'choose'; value = [string]$optionIndexes[$matchIndex]; id = [string]$State.PromptId }
        }
        'yesno' {
            if ($value -isnot [bool]) { throw 'A yes/no choice must be boolean true (Yes) or false (No).' }
            $label = if ([bool]$value) { 'Yes' } else { 'No' }
            $title = "Answer $label"
            $summary = "Answers '$([string]$State.Title)' with $label."
            $payload = [ordered]@{ action = if ([bool]$value) { 'yes' } else { 'no' }; id = [string]$State.PromptId }
        }
        'multiselect' {
            if ($value -is [string] -or $value -is [bool] -or $null -eq $value) {
                throw 'A multi-selection choice must be an array of option label strings.'
            }
            $labels = @($value)
            $chosenIndexes = [System.Collections.Generic.List[int]]::new()
            $chosenLabels = [System.Collections.Generic.List[string]]::new()
            foreach ($labelValue in $labels) {
                if ($labelValue -isnot [string]) { throw 'A multi-selection choice must be an array of option label strings.' }
                $label = [string]$labelValue
                $matchIndex = & $findIndex $label
                $normalIndex = [int]$optionIndexes[$matchIndex]
                if ($chosenIndexes.Contains($normalIndex)) { throw "The choice '$label' is repeated." }
                $chosenIndexes.Add($normalIndex)
                $chosenLabels.Add($label)
            }
            $chosenIndexes.Sort()
            $title = 'Choose setup options'
            $summary = if ($chosenLabels.Count -eq 0) { 'Selects no items.' } else { 'Selects: ' + ($chosenLabels -join ', ') + '.' }
            $payload = [ordered]@{ action = 'submit'; values = @($chosenIndexes.ToArray()); id = [string]$State.PromptId }
        }
        { $_ -in @('text', 'multiline') } {
            if ($value -isnot [string]) { throw 'A text choice must be a string value.' }
            $text = [string]$value
            if ($text.Contains("`0")) { throw 'A text choice cannot contain a null character.' }
            if ($text.Length -gt 100000) { throw 'A text choice is too long.' }
            if ([string]::IsNullOrWhiteSpace($text) -and -not [bool]$State.AllowEmpty -and -not [bool]$State.HasDefault) {
                throw 'A value is required for this setup screen.'
            }
            $previewText = ($text -replace '\s+', ' ').Trim()
            if ($previewText.Length -gt 300) { $previewText = $previewText.Substring(0, 300) + '...' }
            $kindLabel = if ([string]$State.Kind -eq 'multiline') { 'Enter text' } else { 'Enter value' }
            $title = "$kindLabel for '$([string]$State.Title)'"
            $summary = if ([string]::IsNullOrWhiteSpace($text)) {
                if ([bool]$State.HasDefault) { "Uses the default value '$([string]$State.DefaultValue)'." } else { 'Uses an empty value.' }
            }
            else { "Uses '$previewText'." }
            $payload = [ordered]@{ action = 'submit'; value = $text; id = [string]$State.PromptId }
        }
        'notice' {
            if ($value -isnot [string] -or [string]$value -cne [string]$State.ContinueLabel) {
                throw "The choice must be '$([string]$State.ContinueLabel)' on this setup screen."
            }
            $title = 'Acknowledge notice'
            $summary = "Continues past the notice '$([string]$State.Title)'."
            $payload = [ordered]@{ action = 'continue'; id = [string]$State.PromptId }
        }
        'review' {
            if ($value -isnot [string] -or [string]$value -cne [string]$State.DoneLabel) {
                throw "The choice must be '$([string]$State.DoneLabel)' on this setup screen."
            }
            $title = "Finish review: $([string]$State.DoneLabel)"
            $summary = "Closes the review screen '$([string]$State.Title)' so setup can continue."
            $payload = [ordered]@{ action = 'review'; operation = 'done'; id = [string]$State.PromptId }
        }
        'reviewItem' {
            if ($value -isnot [string] -or [string]$value -cne 'Close details') {
                throw "The choice must be 'Close details' on this setup screen."
            }
            $title = 'Close action details'
            $summary = 'Returns from the action details view to the setup review.'
            $payload = [ordered]@{ action = 'reviewItem'; operation = 'close'; id = [string]$State.PromptId }
        }
        'diff' {
            if ($value -isnot [string] -or [string]$value -cne 'Close diff') {
                throw "The choice must be 'Close diff' on this setup screen."
            }
            $title = 'Close file diff'
            $summary = 'Returns from the file diff view to the setup review.'
            $payload = [ordered]@{ action = 'diff'; operation = 'close'; id = [string]$State.PromptId }
        }
        'browse' {
            if ($value -isnot [string]) { throw 'A repository browser choice must be a path string.' }
            $target = [string]$value
            if ($target -ceq '@current') {
                $title = 'Use current folder'
                $summary = if ([string]::IsNullOrWhiteSpace([string]$State.CurrentPath)) { 'Selects the repository root folder.' } else { "Selects folder '$([string]$State.CurrentPath)'." }
                $payload = [ordered]@{ action = 'use-current'; id = [string]$State.PromptId }
            }
            elseif ($target -ceq '@up') {
                if ([string]::IsNullOrWhiteSpace([string]$State.CurrentPath)) { throw "The choice '@up' is not available at the repository root." }
                $title = 'Go up one folder'
                $summary = "Moves from '$([string]$State.CurrentPath)' to its parent folder."
                $payload = [ordered]@{ action = 'up'; id = [string]$State.PromptId }
            }
            else {
                $browseEntry = @($State.BrowseEntries | Where-Object { [string]$_.Path -ceq $target } | Select-Object -First 1)
                if ($browseEntry.Count -eq 0) { throw "The repository entry '$target' is not available on this screen." }
                $entry = $browseEntry[0]
                if ([bool]$entry.Directory) {
                    $title = "Open folder '$target'"
                    $summary = "Opens repository folder '$target' in the setup browser."
                    $payload = [ordered]@{ action = 'enter'; value = $target; id = [string]$State.PromptId }
                }
                else {
                    if (-not [bool]$State.AllowFiles) { throw "Repository file '$target' cannot be selected on this screen." }
                    $title = "Select file '$target'"
                    $summary = "Selects repository file '$target'."
                    $payload = [ordered]@{ action = 'select'; value = $target; id = [string]$State.PromptId }
                }
            }
        }
        default {
            throw 'No setup screen choice is available on this screen.'
        }
    }

    $display = [ordered]@{
        kind                 = [string]$State.Kind
        title                = $title
        summary              = $summary
        reason               = $reason.Trim()
        requiresConfirmation = $false
    }
    $pending = [pscustomobject]@{
        PromptId = [string]$State.PromptId
        Kind     = [string]$State.Kind
        Title    = $title
        Payload  = $payload
    }
    return [ordered]@{ Display = $display; Pending = $pending }
}

function Set-SetupCopilotContext {
    <#
    .SYNOPSIS
        Sets the sanitized screen context and registered action catalogue for chat.
    .DESCRIPTION
        Called on the setup thread immediately before the browser can ask the
        assistant about the active screen. Only the sanitized projection and action
        metadata are kept in memory; executable action payloads remain in the host
        catalogue used at approval time. The current whole-setup overview (new or
        modify) is attached as context.setup, and any active prompt choice state is
        cleared until a prompt publishes its own choice model.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stores the current in-memory context and action catalogue for this session.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Surface,
        [Parameter()][AllowNull()][object]$Context,
        [Parameter()][AllowEmptyCollection()][object[]]$Actions = @()
    )

    $safeContext = ConvertTo-SetupCopilotSafeContext -Value $Context -MaxStringLength 8000
    if ($safeContext -isnot [System.Collections.IDictionary]) {
        $safeContext = [ordered]@{}
    }
    if ($null -ne $script:SetupCopilotSetupOverview) {
        $safeContext['setup'] = ConvertTo-SetupCopilotSafeContext -Value $script:SetupCopilotSetupOverview -MaxStringLength 8000
    }
    elseif (-not [string]::IsNullOrWhiteSpace([string]$script:SetupCopilotSetupMode)) {
        $safeContext['setup'] = [ordered]@{ mode = [string]$script:SetupCopilotSetupMode }
    }
    $repositoryRoot = Get-SetupCopilotRepositoryRoot
    if (-not [string]::IsNullOrWhiteSpace($repositoryRoot)) {
        # Attach repository paths after generic context sanitization so the complete,
        # already-confined file listing is not cut off by the generic enumerable cap.
        $safeContext['repository'] = [ordered]@{
            files = @(Get-SetupCopilotRepositoryFileList -Root $repositoryRoot)
            note  = 'Use read_repository_file with a path from files to read complete existing content. Use propose_plan fileEdits to propose create or update changes.'
        }
    }
    if (@($script:SetupCopilotOperatorConfirmations).Count -gt 0) {
        $safeContext['operatorConfirmations'] = @(ConvertTo-SetupCopilotSafeContext -Value @($script:SetupCopilotOperatorConfirmations) -MaxStringLength 1200)
    }
    $script:SetupCopilotActivePromptChoiceState = $null
    $script:SetupCopilotContext = [ordered]@{
        surface = $Surface
        context = $safeContext
        actions = @($Actions)
    }
}

function Get-SetupCopilotAssistantBridgeState {
    <#
    .SYNOPSIS
        Returns the read-only state exposed to an external MCP client.
    .DESCRIPTION
        Only available after the operator enables MCP access. The context is the same
        sanitized projection used for the built-in assistant and the actions are
        metadata without executable payloads.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    $mcpEnabled = (Get-SetupCopilotPreference).McpEnabled
    if (-not $mcpEnabled -or $null -eq $script:SetupCopilotContext) {
        return [ordered]@{ enabled = [bool]$mcpEnabled; surface = ''; context = [ordered]@{}; actions = @() }
    }
    return [ordered]@{
        enabled = $true
        surface = [string]$script:SetupCopilotContext.surface
        context = $script:SetupCopilotContext.context
        actions = @(ConvertTo-SetupCopilotActionCatalogForModel -Actions @($script:SetupCopilotContext.actions))
    }
}

function Set-SetupCopilotPromptContext {
    <#
    .SYNOPSIS
        Derives a minimal assistant context from the current setup prompt.
    .DESCRIPTION
        Uses only allowlisted presentation fields: the prompt kind, heading, help text,
        full guidance and help URL, visible item labels, action labels, navigation
        state and a model-safe promptChoice description for the active screen choice.
        File previews, raw payloads and prompt internals never enter the assistant
        context; secret prompt values are never exposed or accepted as choices.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Derives and stores the current in-memory prompt context.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Prompt)

    $items = @()
    foreach ($item in @(Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'items')) {
        if ($items.Count -ge 80) { break }
        $label = [string](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'label')
        if (-not [string]::IsNullOrWhiteSpace($label)) { $items += $label }
    }
    $actions = @()
    foreach ($action in @(Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'actions')) {
        $label = [string](Get-OptionalObjectPropertyValue -InputObject $action -PropertyName 'label')
        if (-not [string]::IsNullOrWhiteSpace($label)) { $actions += $label }
    }
    $guidance = @(Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'guidance' | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { [string]$_ })
    $helpUrl = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'helpUrl')
    $helpHint = if (-not [string]::IsNullOrWhiteSpace($helpUrl)) {
        'Offer this setup guide link (the same page F1 opens in setup) when the user needs more help: ' + $helpUrl
    } else { '' }
    $choiceModel = New-SetupCopilotPromptChoiceModel -Prompt $Prompt
    $promptId = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'id')
    $promptTitle = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'title')
    $promptKind = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'kind')
    if ([bool]$choiceModel.Context.operatorOnly -and -not [string]::IsNullOrWhiteSpace($promptId)) {
        $script:SetupCopilotOperatorConfirmationPrompts[$promptId] = [pscustomobject]@{
            Prompt           = $promptTitle
            Kind             = $promptKind
            ConfirmationType = if ([string]$choiceModel.State.OperatorOnlyKind -eq 'final') { 'final-apply' } else { 'immediate-action' }
            Guidance         = @($guidance | Select-Object -First 8)
        }
    }
    $context = [ordered]@{
        kind         = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'kind')
        title        = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'title')
        eyebrow      = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'eyebrow')
        message      = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'message')
        context      = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'context')
        guidance     = @($guidance)
        helpUrl      = $helpUrl
        helpHint     = $helpHint
        items        = @($items)
        actions      = @($actions)
        promptChoice = $choiceModel.Context
    }
    $promptError = [string](Get-OptionalObjectPropertyValue -InputObject $Prompt -PropertyName 'error')
    if (-not [string]::IsNullOrWhiteSpace($promptError)) { $context['error'] = $promptError }
    Set-SetupCopilotContext -Surface ('Setup: ' + [string]$context.title) -Context $context -Actions @()
    $script:SetupCopilotActivePromptChoiceState = $choiceModel.State
}
