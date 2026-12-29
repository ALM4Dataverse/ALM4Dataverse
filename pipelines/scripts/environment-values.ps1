<#
.SYNOPSIS
    Loads per-environment variables from a repository file and secrets from Azure Key Vault.
.DESCRIPTION
    Optional environmentValueSources configuration separates where non-sensitive
    variables come from (provider variables or a repository JSON file) from where
    secrets come from (provider secrets or Azure Key Vault). Global defaults apply to
    every environment and optional environments.<name> blocks override them. Values
    are never logged.
#>

. (Join-Path $PSScriptRoot 'ci-output.ps1')
. (Join-Path $PSScriptRoot 'rest.ps1')

function Get-AlmEnvironmentVariablePrefix {
    <#
    .SYNOPSIS
        Returns normalized prefix forms for an environment name.
    .DESCRIPTION
        Matches setup and GitHub mapper conventions: environment name uppercased with
        runs of non-alphanumeric characters replaced by underscores. Underscore has a
        trailing underscore; Hyphen is vault-safe with hyphens and no trailing separator;
        Name is the normalized token without a trailing separator.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowEmptyString()][string]$EnvironmentName = '')

    if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
        return [pscustomobject]@{ Underscore = ''; Hyphen = ''; Name = '' }
    }
    $normalized = ($EnvironmentName.Trim().ToUpperInvariant() -replace '[^A-Z0-9]+', '_').Trim('_')
    if ([string]::IsNullOrWhiteSpace($normalized)) {
        return [pscustomobject]@{ Underscore = ''; Hyphen = ''; Name = '' }
    }
    return [pscustomobject]@{
        Underscore = "$normalized`_"
        Hyphen     = ($normalized -replace '_', '-') + '-'
        Name       = ($normalized -replace '_', '-')
    }
}

function Expand-AlmEnvironmentValueTemplate {
    <#
    .SYNOPSIS
        Expands environment placeholders in a configured path, vault name, or secret name.
    .DESCRIPTION
        Supported placeholders: {environment}, {environmentPrefix}, and (when a runtime
        variable name is supplied) {name}. {name} uses hyphens instead of underscores to
        stay valid as an Azure Key Vault secret name segment.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Template,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter()][AllowEmptyString()][string]$RuntimeName = ''
    )

    if ($null -eq $Template) { return '' }
    $prefix = Get-AlmEnvironmentVariablePrefix -EnvironmentName $EnvironmentName
    $nameValue = if ([string]::IsNullOrWhiteSpace($RuntimeName)) { '' } else { $RuntimeName -replace '_', '-' }
    $allowed = @('{environment}', '{environmentPrefix}')
    if (-not [string]::IsNullOrWhiteSpace($RuntimeName)) { $allowed += '{name}' }

    $expanded = $Template
    foreach ($placeholder in @([regex]::Matches($Template, '\{[^{}]+\}') | ForEach-Object { $_.Value } | Select-Object -Unique)) {
        if ($placeholder -notin $allowed) {
            if ($placeholder -eq '{name}') {
                throw "Placeholder '{name}' is not allowed in '$Template' here."
            }
            throw "Unknown placeholder '$placeholder' in '$Template'."
        }
    }
    $expanded = $expanded.Replace('{environment}', $EnvironmentName)
    $expanded = $expanded.Replace('{environmentPrefix}', $prefix.Name)
    if (-not [string]::IsNullOrWhiteSpace($RuntimeName)) {
        $expanded = $expanded.Replace('{name}', $nameValue)
    }
    return $expanded
}

function ConvertFrom-AlmEnvironmentSecretNamePattern {
    <#
    .SYNOPSIS
        Builds a regular expression that reverses a Key Vault secret name template.
    .DESCRIPTION
        Expands environment placeholders and replaces the single {name} placeholder with
        a named capture group. Matching a vault secret name returns the captured runtime
        variable name (hyphens converted back to underscores).
    #>
    [CmdletBinding()]
    [OutputType([regex])]
    param(
        [Parameter(Mandatory)][string]$Template,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    $nameToken = '{name}'
    $first = $Template.IndexOf($nameToken, [System.StringComparison]::Ordinal)
    if ($first -lt 0) {
        throw "Key Vault secret template '$Template' must contain {name}."
    }
    $second = $Template.IndexOf($nameToken, $first + $nameToken.Length, [System.StringComparison]::Ordinal)
    if ($second -ge 0) {
        throw "Key Vault secret template '$Template' must contain {name} exactly once."
    }
    $before = Expand-AlmEnvironmentValueTemplate -Template $Template.Substring(0, $first) -EnvironmentName $EnvironmentName
    $after = Expand-AlmEnvironmentValueTemplate -Template $Template.Substring($first + $nameToken.Length) -EnvironmentName $EnvironmentName
    return [regex]::new(
        '^' + [regex]::Escape($before) + '(?<name>.+)' + [regex]::Escape($after) + '$',
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
}

function ConvertFrom-AlmEnvironmentSecretNameMatch {
    <#
    .SYNOPSIS
        Returns the runtime variable name for a vault secret name template match.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$SecretName,
        [Parameter(Mandatory)][string]$Template,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    $pattern = ConvertFrom-AlmEnvironmentSecretNamePattern -Template $Template -EnvironmentName $EnvironmentName
    $match = $pattern.Match($SecretName)
    if (-not $match.Success) { return '' }
    return ([string]$match.Groups['name'].Value) -replace '-', '_'
}

function Get-AlmVariableSourceConfig {
    <#
    .SYNOPSIS
        Normalizes one variables source block over defaults.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Base,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Override
    )

    $result = [ordered]@{
        mode = 'provider'
        file = [ordered]@{
            path   = 'environments/{environment}.values.json'
            branch = ''
        }
    }
    foreach ($source in @($Base, $Override)) {
        if ($null -eq $source) { continue }
        if ($source.Contains('mode') -and $null -ne $source['mode']) { $result['mode'] = [string]$source['mode'] }
        if ($source.Contains('file') -and $null -ne $source['file']) {
            $file = $source['file']
            if ($file -is [string]) { $file = @{ path = $file } }
            if ($file -is [System.Collections.IDictionary]) {
                if ($file.Contains('path') -and $null -ne $file['path']) { $result.file['path'] = [string]$file['path'] }
                if ($file.Contains('branch') -and $null -ne $file['branch']) { $result.file['branch'] = [string]$file['branch'] }
            }
        }
    }
    return $result
}

function Get-AlmSecretsSourceConfig {
    <#
    .SYNOPSIS
        Normalizes one secrets source block over defaults.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Base,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Override
    )

    $result = [ordered]@{
        mode     = 'provider'
        keyVault = [ordered]@{
            name       = ''
            convention = [ordered]@{
                enabled             = $true
                template            = '{environmentPrefix}-{name}'
                unprefixedFallback  = $true
            }
            secrets    = [ordered]@{}
        }
    }
    foreach ($source in @($Base, $Override)) {
        if ($null -eq $source) { continue }
        if ($source.Contains('mode') -and $null -ne $source['mode']) { $result['mode'] = [string]$source['mode'] }
        if (-not $source.Contains('keyVault') -or $null -eq $source['keyVault']) { continue }
        $vault = $source['keyVault']
        if ($vault -is [string]) { $vault = @{ name = $vault } }
        if ($vault -isnot [System.Collections.IDictionary]) { continue }
        if ($vault.Contains('name') -and $null -ne $vault['name']) { $result.keyVault['name'] = [string]$vault['name'] }
        if ($vault.Contains('convention') -and $null -ne $vault['convention']) {
            $convention = $vault['convention']
            if ($convention -is [bool]) {
                $result.keyVault.convention['enabled'] = $convention
            }
            elseif ($convention -is [System.Collections.IDictionary]) {
                if ($convention.Contains('enabled') -and $null -ne $convention['enabled']) { $result.keyVault.convention['enabled'] = [bool]$convention['enabled'] }
                if ($convention.Contains('template') -and $null -ne $convention['template']) { $result.keyVault.convention['template'] = [string]$convention['template'] }
                if ($convention.Contains('unprefixedFallback') -and $null -ne $convention['unprefixedFallback']) { $result.keyVault.convention['unprefixedFallback'] = [bool]$convention['unprefixedFallback'] }
            }
        }
        if ($vault.Contains('secrets') -and $null -ne $vault['secrets']) {
            $secrets = $vault['secrets']
            if ($secrets -is [System.Collections.IDictionary]) {
                foreach ($runtimeName in @($secrets.Keys)) {
                    $result.keyVault.secrets[[string]$runtimeName] = $secrets[$runtimeName]
                }
            }
        }
    }
    return $result
}

function Assert-AlmVariablesSourceBlock {
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$Block,
        [Parameter()][string]$Context = 'variables'
    )
    if ($null -eq $Block) { return }
    if ($Block -isnot [System.Collections.IDictionary]) { throw "$Context must be a hashtable." }
    foreach ($property in @($Block.Keys)) {
        if ([string]$property -notin @('mode', 'file')) { throw "Unknown $Context property '$property'." }
    }
    if ($Block.Contains('mode') -and $null -ne $Block['mode']) {
        if ([string]$Block['mode'] -notin @('provider', 'repository')) {
            throw "$Context.mode must be 'provider' or 'repository'."
        }
    }
    if ($Block.Contains('file') -and $null -ne $Block['file']) {
        $file = $Block['file']
        if ($file -is [string]) { $file = @{ path = $file } }
        if ($file -isnot [System.Collections.IDictionary]) { throw "$Context.file must be a hashtable with path and branch." }
        foreach ($property in @($file.Keys)) {
            if ([string]$property -notin @('path', 'branch')) { throw "Unknown $Context.file property '$property'." }
        }
        if ($file.Contains('path') -and $null -ne $file['path'] -and $file['path'] -isnot [string]) { throw "$Context.file.path must be a string." }
        if ($file.Contains('branch') -and $null -ne $file['branch'] -and $file['branch'] -isnot [string]) { throw "$Context.file.branch must be a string." }
    }
}

function Assert-AlmSecretsSourceBlock {
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][object]$Block,
        [Parameter()][string]$Context = 'secrets'
    )
    if ($null -eq $Block) { return }
    if ($Block -isnot [System.Collections.IDictionary]) { throw "$Context must be a hashtable." }
    foreach ($property in @($Block.Keys)) {
        if ([string]$property -notin @('mode', 'keyVault')) { throw "Unknown $Context property '$property'." }
    }
    if ($Block.Contains('mode') -and $null -ne $Block['mode']) {
        if ([string]$Block['mode'] -notin @('provider', 'keyVault')) {
            throw "$Context.mode must be 'provider' or 'keyVault'."
        }
    }
    if ($Block.Contains('keyVault') -and $null -ne $Block['keyVault']) {
        $vault = $Block['keyVault']
        if ($vault -is [string]) { $vault = @{ name = $vault } }
        if ($vault -isnot [System.Collections.IDictionary]) { throw "$Context.keyVault must be a hashtable with name, convention and secrets." }
        foreach ($property in @($vault.Keys)) {
            if ([string]$property -notin @('name', 'convention', 'secrets')) { throw "Unknown $Context.keyVault property '$property'." }
        }
        if ($vault.Contains('name') -and $null -ne $vault['name'] -and $vault['name'] -isnot [string]) { throw "$Context.keyVault.name must be a string." }
        if ($vault.Contains('convention') -and $null -ne $vault['convention']) {
            $convention = $vault['convention']
            if ($convention -isnot [bool]) {
                if ($convention -isnot [System.Collections.IDictionary]) { throw "$Context.keyVault.convention must be a hashtable or boolean." }
                foreach ($property in @($convention.Keys)) {
                    if ([string]$property -notin @('enabled', 'template', 'unprefixedFallback')) { throw "Unknown $Context.keyVault.convention property '$property'." }
                }
                if ($convention.Contains('enabled') -and $null -ne $convention['enabled'] -and $convention['enabled'] -isnot [bool]) { throw "$Context.keyVault.convention.enabled must be a boolean." }
                if ($convention.Contains('template') -and $null -ne $convention['template']) {
                    if ($convention['template'] -isnot [string]) { throw "$Context.keyVault.convention.template must be a string." }
                    if (([regex]::Matches([string]$convention['template'], '\{name\}')).Count -ne 1) { throw "$Context.keyVault.convention.template must contain {name} exactly once." }
                }
                if ($convention.Contains('unprefixedFallback') -and $null -ne $convention['unprefixedFallback'] -and $convention['unprefixedFallback'] -isnot [bool]) { throw "$Context.keyVault.convention.unprefixedFallback must be a boolean." }
            }
        }
        if ($vault.Contains('secrets') -and $null -ne $vault['secrets']) {
            if ($vault['secrets'] -isnot [System.Collections.IDictionary]) { throw "$Context.keyVault.secrets must be a hashtable." }
            foreach ($runtimeName in @($vault['secrets'].Keys)) {
                $runtimeNameText = [string]$runtimeName
                if ($runtimeNameText -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { throw "Key Vault secret runtime name '$runtimeNameText' is not a valid environment variable name." }
                $secretValue = $vault['secrets'][$runtimeName]
                if ($secretValue -is [bool]) {
                    if ($secretValue -ne $false) { throw "Key Vault secret '$runtimeNameText' must map to a string template or `$false." }
                    continue
                }
                if ($secretValue -isnot [string] -or [string]::IsNullOrWhiteSpace($secretValue)) { throw "Key Vault secret '$runtimeNameText' must map to a non-empty string template or `$false." }
            }
        }
    }
}

function Get-AlmEnvironmentValueSource {
    <#
    .SYNOPSIS
        Returns the normalized effective value source for one environment, or null.
    .DESCRIPTION
        Applies global variable and secret source defaults, then merges an optional
        environments.<name> override. Validates placeholders, file paths, vault names and
        secret templates. Returns null when environmentValueSources is absent.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    if (-not $Configuration.Contains('environmentValueSources') -or $null -eq $Configuration['environmentValueSources']) {
        return $null
    }
    $root = $Configuration['environmentValueSources']
    if ($root -isnot [System.Collections.IDictionary]) { throw 'environmentValueSources must be a hashtable.' }
    foreach ($property in @($root.Keys)) {
        if ([string]$property -notin @('variables', 'secrets', 'environments')) {
            throw "Unknown environmentValueSources property '$property'."
        }
    }
    $globalVariables = if ($root.Contains('variables')) { $root['variables'] } else { $null }
    $globalSecrets = if ($root.Contains('secrets')) { $root['secrets'] } else { $null }
    Assert-AlmVariablesSourceBlock -Block $globalVariables -Context 'environmentValueSources.variables'
    Assert-AlmSecretsSourceBlock -Block $globalSecrets -Context 'environmentValueSources.secrets'

    $overrideVariables = $null
    $overrideSecrets = $null
    if ($root.Contains('environments') -and $null -ne $root['environments']) {
        if ($root['environments'] -isnot [System.Collections.IDictionary]) { throw 'environmentValueSources.environments must be a hashtable keyed by environment name.' }
        foreach ($overrideName in @($root['environments'].Keys)) {
            $override = $root['environments'][$overrideName]
            if ([string]::IsNullOrWhiteSpace([string]$overrideName)) { throw 'environmentValueSources.environments keys cannot be empty.' }
            if ($override -isnot [System.Collections.IDictionary]) { throw "environmentValueSources.environments.$overrideName must be a hashtable." }
            foreach ($property in @($override.Keys)) {
                if ([string]$property -notin @('variables', 'secrets')) { throw "Unknown environmentValueSources.environments.$overrideName property '$property'." }
            }
            Assert-AlmVariablesSourceBlock -Block $(if ($override.Contains('variables')) { $override['variables'] } else { $null }) -Context "environmentValueSources.environments.$overrideName.variables"
            Assert-AlmSecretsSourceBlock -Block $(if ($override.Contains('secrets')) { $override['secrets'] } else { $null }) -Context "environmentValueSources.environments.$overrideName.secrets"
            if ([string]$overrideName -ieq $EnvironmentName) {
                if ($override.Contains('variables')) { $overrideVariables = $override['variables'] }
                if ($override.Contains('secrets')) { $overrideSecrets = $override['secrets'] }
            }
        }
    }

    $variables = Get-AlmVariableSourceConfig -Base $globalVariables -Override $overrideVariables
    if ($variables.mode -notin @('provider', 'repository')) { throw "environmentValueSources variables mode '$($variables.mode)' is invalid." }
    $variablesFile = $null
    if ($variables.mode -eq 'repository') {
        $pathTemplate = [string]$variables.file.path
        if ([string]::IsNullOrWhiteSpace($pathTemplate)) { throw "environmentValueSources variables repository mode requires file.path." }
        $path = Expand-AlmEnvironmentValueTemplate -Template $pathTemplate -EnvironmentName $EnvironmentName
        $normalizedPath = $path.Replace('\', '/')
        if ([string]::IsNullOrWhiteSpace($normalizedPath) -or [System.IO.Path]::IsPathRooted($normalizedPath) -or $normalizedPath -match '(^|/)\.\.?(/|$)') {
            throw "Expanded variables file path '$normalizedPath' must be relative to the repository root without '..' segments."
        }
        $branchTemplate = [string]$variables.file.branch
        $branch = Expand-AlmEnvironmentValueTemplate -Template $branchTemplate -EnvironmentName $EnvironmentName
        if (-not [string]::IsNullOrWhiteSpace($branch) -and $branch -notmatch '^[^\s~^:?*\[\\]+$') {
            throw "Expanded variables file branch '$branch' is not a valid branch name."
        }
        $variablesFile = [pscustomobject]@{
            PathTemplate   = $pathTemplate
            BranchTemplate = $branchTemplate
            Path           = $normalizedPath
            Branch         = $branch.Trim()
        }
    }

    $secrets = Get-AlmSecretsSourceConfig -Base $globalSecrets -Override $overrideSecrets
    if ($secrets.mode -notin @('provider', 'keyVault')) { throw "environmentValueSources secrets mode '$($secrets.mode)' is invalid." }
    $keyVault = $null
    if ($secrets.mode -eq 'keyVault') {
        $nameTemplate = [string]$secrets.keyVault.name
        if ([string]::IsNullOrWhiteSpace($nameTemplate)) { throw 'environmentValueSources secrets keyVault mode requires keyVault.name.' }
        $vaultName = Expand-AlmEnvironmentValueTemplate -Template $nameTemplate -EnvironmentName $EnvironmentName
        if ($vaultName -notmatch '^[A-Za-z][A-Za-z0-9-]{1,22}[A-Za-z0-9]$') {
            throw "Expanded Azure Key Vault name '$vaultName' is invalid."
        }
        $convention = [pscustomobject]@{
            Enabled            = [bool]$secrets.keyVault.convention.enabled
            Template           = [string]$secrets.keyVault.convention.template
            UnprefixedFallback = [bool]$secrets.keyVault.convention.unprefixedFallback
        }
        if ($convention.Enabled) {
            if (([regex]::Matches($convention.Template, '\{name\}')).Count -ne 1) {
                throw 'environmentValueSources keyVault.convention.template must contain {name} exactly once.'
            }
            [void](ConvertFrom-AlmEnvironmentSecretNamePattern -Template $convention.Template -EnvironmentName $EnvironmentName)
        }
        $secretMap = [ordered]@{}
        foreach ($runtimeName in @($secrets.keyVault.secrets.Keys | Sort-Object)) {
            $mapping = $secrets.keyVault.secrets[$runtimeName]
            if ($mapping -is [bool]) {
                $secretMap[[string]$runtimeName] = $false
                continue
            }
            $expandedSecretName = Expand-AlmEnvironmentValueTemplate -Template ([string]$mapping) -EnvironmentName $EnvironmentName -RuntimeName ([string]$runtimeName)
            if ($expandedSecretName -notmatch '^[A-Za-z0-9-]{1,127}$') {
                throw "Expanded Key Vault secret name '$expandedSecretName' for runtime variable '$runtimeName' is invalid."
            }
            $secretMap[[string]$runtimeName] = $expandedSecretName
        }
        $keyVault = [pscustomobject]@{
            NameTemplate = $nameTemplate
            Name         = $vaultName
            Convention   = $convention
            Secrets      = $secretMap
        }
    }

    return [pscustomobject]@{
        EnvironmentName = $EnvironmentName
        Variables       = [pscustomobject]@{
            Mode = $variables.mode
            File = $variablesFile
        }
        Secrets         = [pscustomobject]@{
            Mode     = $secrets.mode
            KeyVault = $keyVault
        }
    }
}

function Assert-AlmEnvironmentValueSourceConfiguration {
    <#
    .SYNOPSIS
        Validates environmentValueSources and returns the effective source for an environment.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    return Get-AlmEnvironmentValueSource -Configuration $Configuration -EnvironmentName $EnvironmentName
}

function Get-AlmKeyVaultSecretNameForVariable {
    <#
    .SYNOPSIS
        Returns the default environment-prefixed Key Vault secret name for a runtime variable.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RuntimeName,
        [Parameter()][AllowEmptyString()][string]$EnvironmentName = ''
    )

    if ($RuntimeName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
        throw "Runtime variable name '$RuntimeName' cannot be mapped to a Key Vault secret name."
    }
    $prefix = Get-AlmEnvironmentVariablePrefix -EnvironmentName $EnvironmentName
    $secretName = if ([string]::IsNullOrWhiteSpace($prefix.Hyphen)) { $RuntimeName -replace '_', '-' } else { "$($prefix.Hyphen)$($RuntimeName -replace '_', '-')" }
    if ($secretName.Length -gt 127) {
        throw "Runtime variable name '$RuntimeName' is too long for a Key Vault secret name."
    }
    return $secretName
}

function Test-AlmEnvironmentVariablesFileFromGitHubApi {
    <#
    .SYNOPSIS
        Reads a repository file at an optional branch through the GitHub contents API.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter()][string]$Branch = ''
    )

    if ([string]::IsNullOrWhiteSpace($env:GITHUB_REPOSITORY) -or [string]::IsNullOrWhiteSpace($env:GITHUB_TOKEN)) {
        return $null
    }
    $encodedPath = (($Path -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
    $uri = "https://api.github.com/repos/$($env:GITHUB_REPOSITORY)/contents/$encodedPath"
    if (-not [string]::IsNullOrWhiteSpace($Branch)) {
        $uri += "?ref=$([Uri]::EscapeDataString($Branch))"
    }
    $headers = @{
        Authorization          = "Bearer $($env:GITHUB_TOKEN)"
        Accept                 = 'application/vnd.github+json'
        'X-GitHub-Api-Version' = '2022-11-28'
    }
    $response = Invoke-AlmRestMethod -Uri $uri -Headers $headers -Method Get -TimeoutSec 30
    if ([string]$response.encoding -ne 'base64' -or [string]::IsNullOrWhiteSpace([string]$response.content)) {
        throw "GitHub did not return file content for environment variables file '$Path'."
    }
    return [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String((([string]$response.content) -replace '\s', '')))
}

function Test-AlmEnvironmentVariablesFileFromGitLabApi {
    <#
    .SYNOPSIS
        Reads a repository file at an optional branch through the GitLab repository files API.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter()][string]$Branch = ''
    )

    $apiUrl = [Environment]::GetEnvironmentVariable('CI_API_V4_URL')
    $projectId = [Environment]::GetEnvironmentVariable('CI_PROJECT_ID')
    $token = [Environment]::GetEnvironmentVariable('GITLAB_TOKEN')
    if ([string]::IsNullOrWhiteSpace($token)) { $token = [Environment]::GetEnvironmentVariable('GL_TOKEN') }
    $tokenHeader = 'Authorization'
    if ([string]::IsNullOrWhiteSpace($token)) {
        $token = [Environment]::GetEnvironmentVariable('CI_JOB_TOKEN')
        $tokenHeader = 'JOB-TOKEN'
    }
    if ([string]::IsNullOrWhiteSpace($apiUrl) -or [string]::IsNullOrWhiteSpace($projectId) -or [string]::IsNullOrWhiteSpace($token)) {
        return $null
    }
    $encodedPath = [Uri]::EscapeDataString($Path)
    $ref = if ([string]::IsNullOrWhiteSpace($Branch)) { [Environment]::GetEnvironmentVariable('CI_COMMIT_REF_NAME') } else { $Branch }
    $uri = "$($apiUrl.TrimEnd('/'))/projects/$([Uri]::EscapeDataString($projectId))/repository/files/$encodedPath/raw"
    if (-not [string]::IsNullOrWhiteSpace($ref)) {
        $uri += "?ref=$([Uri]::EscapeDataString($ref))"
    }
    $headers = if ($tokenHeader -eq 'Authorization') { @{ Authorization = "Bearer $token" } } else { @{ $tokenHeader = $token } }
    $response = Invoke-AlmRestMethod -Uri $uri -Headers $headers -Method Get -TimeoutSec 30
    if ($null -eq $response) {
        throw "GitLab did not return file content for environment variables file '$Path'."
    }
    return [string]$response
}

function Get-AlmEnvironmentVariablesFileContent {
    <#
    .SYNOPSIS
        Reads the environment variables JSON file from the working tree or a branch.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$Path,
        [Parameter()][string]$Branch = ''
    )

    $normalizedPath = $Path.Replace('\', '/')
    $localPath = Join-Path $RepositoryRoot ($normalizedPath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
    if ([string]::IsNullOrWhiteSpace($Branch)) {
        if (Test-Path -LiteralPath $localPath -PathType Leaf) {
            return [System.IO.File]::ReadAllText($localPath)
        }
        $apiContent = Test-AlmEnvironmentVariablesFileFromGitHubApi -Path $normalizedPath
        if ($null -ne $apiContent) {
            return $apiContent
        }
        $apiContent = Test-AlmEnvironmentVariablesFileFromGitLabApi -Path $normalizedPath
        if ($null -ne $apiContent) {
            return $apiContent
        }
        throw "Environment variables file '$normalizedPath' was not found in '$RepositoryRoot'."
    }

    $gitDirectory = Join-Path $RepositoryRoot '.git'
    if (Test-Path -LiteralPath $gitDirectory) {
        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $localContent = @(& git -C $RepositoryRoot show "${Branch}:$normalizedPath" 2>$null)
            if ($LASTEXITCODE -eq 0) {
                return ($localContent -join "`n")
            }
            $extraHeader = @()
            if (-not [string]::IsNullOrWhiteSpace($env:SYSTEM_ACCESSTOKEN)) {
                $extraHeader = @('-c', "http.extraheader=AUTHORIZATION: bearer $($env:SYSTEM_ACCESSTOKEN)")
            }
            else {
                $gitLabToken = [Environment]::GetEnvironmentVariable('GITLAB_TOKEN')
                if ([string]::IsNullOrWhiteSpace($gitLabToken)) { $gitLabToken = [Environment]::GetEnvironmentVariable('GL_TOKEN') }
                if ([string]::IsNullOrWhiteSpace($gitLabToken)) { $gitLabToken = [Environment]::GetEnvironmentVariable('GITLAB_PAT') }
                if ([string]::IsNullOrWhiteSpace($gitLabToken)) { $gitLabToken = [Environment]::GetEnvironmentVariable('GITLAB_PUSH_TOKEN') }
                $gitLabUserName = if (-not [string]::IsNullOrWhiteSpace($gitLabToken)) { 'oauth2' } else { 'gitlab-ci-token' }
                if ([string]::IsNullOrWhiteSpace($gitLabToken)) { $gitLabToken = [Environment]::GetEnvironmentVariable('CI_JOB_TOKEN') }
                if (-not [string]::IsNullOrWhiteSpace($gitLabToken)) {
                    $gitLabBasic = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes("${gitLabUserName}:$gitLabToken"))
                    $extraHeader = @('-c', "http.extraheader=AUTHORIZATION: basic $gitLabBasic")
                }
            }
            & git -C $RepositoryRoot @extraHeader fetch --depth 1 origin "refs/heads/$Branch" 2>&1 | Out-Null
            $fetchExitCode = $LASTEXITCODE
            if ($fetchExitCode -eq 0) {
                $content = @(& git -C $RepositoryRoot show "FETCH_HEAD:$normalizedPath" 2>$null)
                if ($LASTEXITCODE -eq 0) {
                    return ($content -join "`n")
                }
            }
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
    }

    $apiContent = Test-AlmEnvironmentVariablesFileFromGitHubApi -Path $normalizedPath -Branch $Branch
    if ($null -ne $apiContent) {
        return $apiContent
    }
    $apiContent = Test-AlmEnvironmentVariablesFileFromGitLabApi -Path $normalizedPath -Branch $Branch
    if ($null -ne $apiContent) {
        return $apiContent
    }
    throw "Environment variables file '$normalizedPath' could not be read from branch '$Branch'."
}

function ConvertFrom-AlmEnvironmentVariablesFileContent {
    <#
    .SYNOPSIS
        Parses an environment variables JSON object into runtime name/value pairs.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Content,
        [Parameter()][string]$SourceDescription = 'environment variables file'
    )

    if ([string]::IsNullOrWhiteSpace($Content)) {
        throw "The $SourceDescription is empty."
    }
    try {
        $parsed = ConvertFrom-Json -InputObject $Content -AsHashtable -ErrorAction Stop
    }
    catch {
        throw "The $SourceDescription is not valid JSON: $($_.Exception.Message)"
    }
    if ($parsed -isnot [System.Collections.IDictionary]) {
        throw "The $SourceDescription must contain a JSON object of variable names to values."
    }
    $values = @{}
    foreach ($name in $parsed.Keys) {
        $variableName = [string]$name
        if ($variableName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
            throw "Variable name '$variableName' in the $SourceDescription is invalid."
        }
        $value = $parsed[$name]
        if ($null -eq $value -or $value -is [System.Collections.IDictionary] -or $value -is [System.Collections.IEnumerable] -and $value -isnot [string]) {
            throw "Variable '$variableName' in the $SourceDescription must be a string, number, or boolean."
        }
        $values[$variableName] = [string]$value
    }
    return $values
}

function Get-AlmKeyVaultSecretList {
    <#
    .SYNOPSIS
        Lists secret names in one Azure Key Vault with the signed-in Azure CLI session.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all secret names from the configured vault.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][string]$VaultName,
        [Parameter()][scriptblock]$CommandRunner
    )

    if ($null -eq $CommandRunner) {
        $Runner = {
            param([string]$Name, [string[]]$Arguments)
            $command = Get-Command -Name $Name -ErrorAction Stop
            return @(& $command @Arguments)
        }
        $commandRunner = $Runner
    }
    $output = @(& $CommandRunner 'az' @('keyvault', 'secret', 'list', '--vault-name', $VaultName, '--query', '[].name', '--output', 'json', '--only-show-errors'))
    if ($LASTEXITCODE -ne 0) {
        throw "Could not list Key Vault secrets from vault '$VaultName'."
    }
    try {
        $parsed = ($output -join "`n") | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Azure CLI returned an invalid secret list for vault '$VaultName'."
    }
    return [string[]]@(
        foreach ($entry in @($parsed)) {
            $name = [string]$entry
            if (-not [string]::IsNullOrWhiteSpace($name)) { $name.Trim() }
        }
    )
}

function Get-AlmKeyVaultSecretValue {
    <#
    .SYNOPSIS
        Reads one Azure Key Vault secret with the signed-in Azure CLI session.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$VaultName,
        [Parameter(Mandatory)][string]$SecretName,
        [Parameter()][scriptblock]$CommandRunner
    )

    if ($null -eq $CommandRunner) {
        $Runner = {
            param([string]$Name, [string[]]$Arguments)
            $command = Get-Command -Name $Name -ErrorAction Stop
            return @(& $command @Arguments)
        }
        $commandRunner = $Runner
    }
    $output = @(& $CommandRunner 'az' @('keyvault', 'secret', 'show', '--vault-name', $VaultName, '--name', $SecretName, '--output', 'json', '--only-show-errors'))
    if ($LASTEXITCODE -ne 0) {
        throw "Could not read Key Vault secret '$SecretName' from vault '$VaultName'."
    }
    try {
        $parsed = ($output -join "`n") | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Azure CLI returned an invalid response for Key Vault secret '$SecretName' in vault '$VaultName'."
    }
    if ($null -eq $parsed.PSObject.Properties['value'] -or [string]::IsNullOrWhiteSpace([string]$parsed.value)) {
        throw "Key Vault secret '$SecretName' in vault '$VaultName' has no value."
    }
    return [string]$parsed.value
}

function Test-AlmAzureCliSession {
    <#
    .SYNOPSIS
        Reports whether the Azure CLI has an active signed-in account.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][scriptblock]$CommandRunner)

    if ($null -eq $CommandRunner) {
        $Runner = {
            param([string]$Name, [string[]]$Arguments)
            $command = Get-Command -Name $Name -ErrorAction Stop
            return @(& $command @Arguments)
        }
        $commandRunner = $Runner
    }
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $null = @(& $CommandRunner 'az' @('account', 'show', '--output', 'none', '--only-show-errors'))
        return ($LASTEXITCODE -eq 0)
    }
    catch {
        return $false
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
}

function Test-AlmEnvironmentValueNameIsReserved {
    <#
    .SYNOPSIS
        Reports whether a runtime environment variable name is owned by pipeline authentication or control.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) { return $true }
    $reservedNames = @(
        'PATH', 'PATHEXT', 'HOME', 'USERPROFILE', 'SYSTEMROOT', 'WINDIR', 'COMSPEC', 'TEMP', 'TMP', 'PSModulePath'
    )
    if ($reservedNames -icontains $Name) { return $true }
    foreach ($prefix in @('ALM_', 'AZURE_', 'ARM_', 'GITHUB_', 'RUNNER_', 'INPUT_', 'ACTIONS_', 'FAB_', 'TF_BUILD', 'SYSTEM_', 'AGENT_', 'BUILD_', 'ENDPOINT_', 'CI_', 'GITLAB_', 'KUBERNETES_')) {
        if ($Name.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Assert-AlmEnvironmentValueNameAllowed {
    <#
    .SYNOPSIS
        Rejects reserved pipeline credential and control variable names from value sources.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Source
    )

    if (Test-AlmEnvironmentValueNameIsReserved -Name $Name) {
        throw "Environment variable '$Name' from $Source is reserved for pipeline credentials or control and cannot be loaded from environment value sources."
    }
}

function Set-AlmEnvironmentValue {
    <#
    .SYNOPSIS
        Applies one resolved value to the process, to GITHUB_ENV on GitHub and, when a
        caller sets GITLAB_ENV, to that GitLab dotenv file. The generated GitLab job
        runs later scripts in the same PowerShell process, so the process value alone
        is enough for those jobs.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates process environment variables and the CI job environment file for the current job only.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Value,
        [Parameter()][switch]$IsSecret
    )

    if ($IsSecret) {
        if ($Value -match '[\r\n]') {
            throw "Secret values loaded from environment value sources must be single-line; the value for '$Name' contains a line break."
        }
        # Host output is not swallowed when the composite wrapper sends the
        # resolver's return object to Out-Null; masking commands must reach the runner.
        Set-AlmCiSecret -Value $Value
    }
    [System.Environment]::SetEnvironmentVariable($Name, $Value)
    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_ENV)) {
        $delimiter = "EOF_$([Guid]::NewGuid().ToString('N'))"
        Add-Content -Path $env:GITHUB_ENV -Value "$Name<<$delimiter"
        Add-Content -Path $env:GITHUB_ENV -Value $Value
        Add-Content -Path $env:GITHUB_ENV -Value $delimiter
    }
    if (-not [string]::IsNullOrWhiteSpace($env:GITLAB_ENV) -and $Value -notmatch '[\r\n]') {
        Add-Content -Path $env:GITLAB_ENV -Value "$Name=$Value" -Encoding utf8
    }
}

function Resolve-AlmEnvironmentValues {
    <#
    .SYNOPSIS
        Loads configured repository variables and Key Vault secrets for one environment.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Loads the configured value sources for one environment as a collection.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][string]$ConfigRoot = '.',
        [Parameter()][string]$RepositoryRoot = '',
        [Parameter()][AllowEmptyString()][string]$EnvironmentName = '',
        [Parameter()][AllowEmptyString()][string]$BranchName = '',
        [Parameter()][switch]$SkipVariables,
        [Parameter()][switch]$SkipSecrets,
        [Parameter()][scriptblock]$KeyVaultCommandRunner
    )

    $result = [pscustomobject]@{
        EnvironmentName = $EnvironmentName
        VariableNames   = @()
        SecretNames     = @()
    }
    if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
        return $result
    }
    if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
        $RepositoryRoot = $ConfigRoot
    }
    $configPath = Join-Path $ConfigRoot 'alm-config.psd1'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw "alm-config.psd1 was not found under '$ConfigRoot'."
    }
    $configuration = Import-PowerShellDataFile -LiteralPath $configPath -ErrorAction Stop
    $source = Get-AlmEnvironmentValueSource -Configuration $configuration -EnvironmentName $EnvironmentName
    if ($null -eq $source) {
        return $result
    }

    $environmentPrefix = Get-AlmEnvironmentVariablePrefix -EnvironmentName $EnvironmentName
    $knownEnvironmentNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if (-not [string]::IsNullOrWhiteSpace($EnvironmentName)) { [void]$knownEnvironmentNames.Add($EnvironmentName.Trim()) }
    if ($configuration.Contains('environmentValueSources') -and $configuration['environmentValueSources'] -is [System.Collections.IDictionary]) {
        $valueSourceRoot = $configuration['environmentValueSources']
        if ($valueSourceRoot.Contains('environments') -and $valueSourceRoot['environments'] -is [System.Collections.IDictionary]) {
            foreach ($environmentOverrideName in @($valueSourceRoot['environments'].Keys)) {
                $overrideNameText = [string]$environmentOverrideName
                if (-not [string]::IsNullOrWhiteSpace($overrideNameText)) { [void]$knownEnvironmentNames.Add($overrideNameText.Trim()) }
            }
        }
    }
    if ($configuration.Contains('branches') -and $configuration['branches'] -is [System.Collections.IDictionary]) {
        foreach ($branchConfiguration in @($configuration['branches'].Values)) {
            if ($branchConfiguration -isnot [System.Collections.IDictionary]) { continue }
            foreach ($nameProperty in @('developmentEnvironment', 'deploymentEnvironment')) {
                if ($branchConfiguration.Contains($nameProperty) -and $branchConfiguration[$nameProperty] -is [string] -and -not [string]::IsNullOrWhiteSpace($branchConfiguration[$nameProperty])) {
                    [void]$knownEnvironmentNames.Add(([string]$branchConfiguration[$nameProperty]).Trim())
                }
            }
            if ($branchConfiguration.Contains('deploymentEnvironments')) {
                foreach ($deploymentEnvironment in @($branchConfiguration['deploymentEnvironments'])) {
                    if ($deploymentEnvironment -is [string] -and -not [string]::IsNullOrWhiteSpace($deploymentEnvironment)) {
                        [void]$knownEnvironmentNames.Add(([string]$deploymentEnvironment).Trim())
                    }
                }
            }
            if ($branchConfiguration.Contains('buildValidation') -and $branchConfiguration['buildValidation'] -is [System.Collections.IDictionary]) {
                $buildValidationConfiguration = $branchConfiguration['buildValidation']
                if ($buildValidationConfiguration.Contains('environmentName') -and $buildValidationConfiguration['environmentName'] -is [string] -and -not [string]::IsNullOrWhiteSpace($buildValidationConfiguration['environmentName'])) {
                    [void]$knownEnvironmentNames.Add(([string]$buildValidationConfiguration['environmentName']).Trim())
                }
            }
        }
    }
    $knownEnvironmentPrefixes = @(
        foreach ($knownEnvironmentName in $knownEnvironmentNames) {
            $knownPrefix = Get-AlmEnvironmentVariablePrefix -EnvironmentName $knownEnvironmentName
            if (-not [string]::IsNullOrWhiteSpace($knownPrefix.Underscore) -or -not [string]::IsNullOrWhiteSpace($knownPrefix.Hyphen)) {
                [pscustomobject]@{ Underscore = $knownPrefix.Underscore; Hyphen = $knownPrefix.Hyphen }
            }
        }
    )

    $variableNames = [System.Collections.Generic.List[string]]::new()
    if (-not $SkipVariables -and $source.Variables.Mode -eq 'repository') {
        $file = $source.Variables.File
        if ([string]::IsNullOrWhiteSpace($file.Branch)) {
            Write-AlmCiWarning "Environment variables file '$($file.Path)' for '$EnvironmentName' uses the current branch, which is not recommended. Store deployment values on a branch separate from the artifact branches so changing a value does not invalidate artifact versions or labels."
        }
        $effectiveBranch = if ([string]::IsNullOrWhiteSpace($file.Branch) -and -not [string]::IsNullOrWhiteSpace($BranchName)) { $BranchName } else { $file.Branch }
        $content = Get-AlmEnvironmentVariablesFileContent `
            -RepositoryRoot $RepositoryRoot `
            -Path $file.Path `
            -Branch $effectiveBranch
        $values = ConvertFrom-AlmEnvironmentVariablesFileContent `
            -Content $content `
            -SourceDescription "environment variables file '$($file.Path)'"
        $prefixedValues = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $unprefixedValues = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($name in @($values.Keys | Sort-Object)) {
            $variableName = [string]$name
            $matchedPrefix = $null
            foreach ($candidatePrefix in @($knownEnvironmentPrefixes | Where-Object {
                        -not [string]::IsNullOrWhiteSpace($_.Underscore) -and
                        $variableName.StartsWith($_.Underscore, [System.StringComparison]::OrdinalIgnoreCase) -and
                        $variableName.Length -gt $_.Underscore.Length
                    })) {
                if (
                    $null -eq $matchedPrefix -or
                    $candidatePrefix.Underscore.Length -gt $matchedPrefix.Underscore.Length -or
                    ($candidatePrefix.Underscore.Length -eq $matchedPrefix.Underscore.Length -and $candidatePrefix.Underscore -ieq $environmentPrefix.Underscore)
                ) {
                    $matchedPrefix = $candidatePrefix
                }
            }
            if ($null -ne $matchedPrefix) {
                if ($matchedPrefix.Underscore -ieq $environmentPrefix.Underscore) {
                    $targetName = $variableName.Substring($environmentPrefix.Underscore.Length)
                    if ($targetName -match '^[A-Za-z_][A-Za-z0-9_]*$') {
                        $prefixedValues[$targetName] = [string]$values[$name]
                    }
                }
                continue
            }
            $unprefixedValues[$variableName] = [string]$values[$name]
        }
        foreach ($targetName in @($prefixedValues.Keys | Sort-Object)) {
            Assert-AlmEnvironmentValueNameAllowed -Name $targetName -Source "environment variables file '$($file.Path)'"
            Set-AlmEnvironmentValue -Name $targetName -Value $prefixedValues[$targetName]
            $variableNames.Add($targetName)
        }
        foreach ($targetName in @($unprefixedValues.Keys | Sort-Object)) {
            if ($prefixedValues.ContainsKey($targetName)) { continue }
            Assert-AlmEnvironmentValueNameAllowed -Name $targetName -Source "environment variables file '$($file.Path)'"
            Set-AlmEnvironmentValue -Name $targetName -Value $unprefixedValues[$targetName]
            $variableNames.Add($targetName)
        }
    }

    $secretNames = [System.Collections.Generic.List[string]]::new()
    if (-not $SkipSecrets -and $source.Secrets.Mode -eq 'keyVault') {
        if (-not (Test-AlmAzureCliSession -CommandRunner $KeyVaultCommandRunner)) {
            $connectAzScript = Join-Path $PSScriptRoot 'connect-az.ps1'
            if (Test-Path -LiteralPath $connectAzScript -PathType Leaf) {
                & $connectAzScript
            }
            else {
                throw "Azure CLI sign-in is required to read Key Vault secrets for environment '$EnvironmentName'."
            }
        }
        $vault = $source.Secrets.KeyVault
        $explicitMappings = [ordered]@{}
        $explicitSecretNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $excludedNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($runtimeName in @($vault.Secrets.Keys | Sort-Object)) {
            $mapping = $vault.Secrets[$runtimeName]
            if ($mapping -is [bool]) {
                [void]$excludedNames.Add([string]$runtimeName)
                continue
            }
            $explicitMappings[[string]$runtimeName] = [string]$mapping
            [void]$explicitSecretNames.Add([string]$mapping)
        }
        $secretMappings = [ordered]@{}
        foreach ($runtimeName in @($explicitMappings.Keys | Sort-Object)) {
            $secretMappings[[string]$runtimeName] = [string]$explicitMappings[$runtimeName]
        }
        if ($vault.Convention.Enabled) {
            $prefixedSecretNames = @{}
            $unprefixedSecretNames = @{}
            $primaryPattern = ConvertFrom-AlmEnvironmentSecretNamePattern -Template $vault.Convention.Template -EnvironmentName $EnvironmentName
            $fallbackPattern = ConvertFrom-AlmEnvironmentSecretNamePattern -Template '{name}' -EnvironmentName $EnvironmentName
            $otherEnvironmentHyphenPrefixes = @(
                foreach ($knownEnvironmentPrefix in $knownEnvironmentPrefixes) {
                    if ($knownEnvironmentPrefix.Underscore -ine $environmentPrefix.Underscore -and -not [string]::IsNullOrWhiteSpace($knownEnvironmentPrefix.Hyphen)) {
                        $knownEnvironmentPrefix.Hyphen
                    }
                }
            ) | Sort-Object -Unique
            foreach ($vaultSecretName in @(Get-AlmKeyVaultSecretList -VaultName $vault.Name -CommandRunner $KeyVaultCommandRunner)) {
                if ($explicitSecretNames.Contains($vaultSecretName)) { continue }
                $runtimeName = ''
                $primaryMatch = $primaryPattern.Match($vaultSecretName)
                if ($primaryMatch.Success) {
                    $runtimeName = ([string]$primaryMatch.Groups['name'].Value) -replace '-', '_'
                    if ($runtimeName -match '^[A-Za-z_][A-Za-z0-9_]*$') {
                        $prefixedSecretNames[$runtimeName] = $vaultSecretName
                        continue
                    }
                }
                if ($vault.Convention.UnprefixedFallback) {
                    $matchesOtherEnvironmentPrefix = $false
                    foreach ($otherHyphenPrefix in $otherEnvironmentHyphenPrefixes) {
                        if ($vaultSecretName.StartsWith($otherHyphenPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                            $matchesOtherEnvironmentPrefix = $true
                            break
                        }
                    }
                    if (-not $matchesOtherEnvironmentPrefix) {
                        $fallbackMatch = $fallbackPattern.Match($vaultSecretName)
                        if ($fallbackMatch.Success) {
                            $runtimeName = ([string]$fallbackMatch.Groups['name'].Value) -replace '-', '_'
                            if ($runtimeName -match '^[A-Za-z_][A-Za-z0-9_]*$') {
                                $unprefixedSecretNames[$runtimeName] = $vaultSecretName
                                continue
                            }
                        }
                    }
                }
            }
            foreach ($runtimeName in @($prefixedSecretNames.Keys | Sort-Object)) {
                if ($excludedNames.Contains($runtimeName) -or $secretMappings.Contains($runtimeName)) { continue }
                $secretMappings[$runtimeName] = $prefixedSecretNames[$runtimeName]
            }
            foreach ($runtimeName in @($unprefixedSecretNames.Keys | Sort-Object)) {
                if ($excludedNames.Contains($runtimeName) -or $secretMappings.Contains($runtimeName)) { continue }
                if ($prefixedSecretNames.ContainsKey($runtimeName)) { continue }
                $secretMappings[$runtimeName] = $unprefixedSecretNames[$runtimeName]
            }
        }
        foreach ($runtimeName in @($secretMappings.Keys | Sort-Object)) {
            Assert-AlmEnvironmentValueNameAllowed -Name ([string]$runtimeName) -Source "Key Vault secret mappings for '$($vault.Name)'"
            $value = Get-AlmKeyVaultSecretValue `
                -VaultName $vault.Name `
                -SecretName ([string]$secretMappings[$runtimeName]) `
                -CommandRunner $KeyVaultCommandRunner
            Set-AlmEnvironmentValue -Name ([string]$runtimeName) -Value $value -IsSecret
            $secretNames.Add([string]$runtimeName)
        }
    }

    Write-Host "Environment value sources for '$EnvironmentName': loaded $($variableNames.Count) variables file value(s) and $($secretNames.Count) Key Vault secret(s)."
    return [pscustomobject]@{
        EnvironmentName = $source.EnvironmentName
        VariableNames   = @($variableNames.ToArray() | Sort-Object)
        SecretNames     = @($secretNames.ToArray() | Sort-Object)
    }
}
