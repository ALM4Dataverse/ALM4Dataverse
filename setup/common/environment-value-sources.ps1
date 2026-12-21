# Guided setup support for environmentValueSources configuration.
#
# Provider variables and secrets remain the recommended default. Global variables
# and secrets sources are selected separately and can be overridden per environment.

function Get-SetupEnvironmentVariablePrefix {
    <#
    .SYNOPSIS
        Returns normalized prefix forms for an environment name.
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

function Test-SetupEnvironmentValueNameIsReserved {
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
    foreach ($prefix in @('ALM_', 'AZURE_', 'ARM_', 'GITHUB_', 'RUNNER_', 'INPUT_', 'ACTIONS_', 'FAB_', 'TF_BUILD', 'SYSTEM_', 'AGENT_', 'BUILD_', 'ENDPOINT_')) {
        if ($Name.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Expand-SetupEnvironmentValueTemplate {
    <#
    .SYNOPSIS
        Expands {environment}, {environmentPrefix} and optional {name} placeholders.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Template,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter()][AllowEmptyString()][string]$RuntimeName = ''
    )

    if ($null -eq $Template) { return '' }
    $prefix = Get-SetupEnvironmentVariablePrefix -EnvironmentName $EnvironmentName
    $nameValue = if ([string]::IsNullOrWhiteSpace($RuntimeName)) { '' } else { $RuntimeName -replace '_', '-' }
    $allowed = @('{environment}', '{environmentPrefix}')
    if (-not [string]::IsNullOrWhiteSpace($RuntimeName)) { $allowed += '{name}' }
    foreach ($placeholder in @([regex]::Matches($Template, '\{[^{}]+\}') | ForEach-Object { $_.Value } | Select-Object -Unique)) {
        if ($placeholder -notin $allowed) {
            if ($placeholder -eq '{name}') { throw "Placeholder '{name}' is not allowed in '$Template' here." }
            throw "Unknown placeholder '$placeholder' in '$Template'."
        }
    }
    $expanded = $Template.Replace('{environment}', $EnvironmentName).Replace('{environmentPrefix}', $prefix.Name)
    if (-not [string]::IsNullOrWhiteSpace($RuntimeName)) {
        $expanded = $expanded.Replace('{name}', $nameValue)
    }
    return $expanded
}

function Get-SetupEnvironmentValueSources {
    <#
    .SYNOPSIS
        Reads environmentValueSources from an imported alm-config.psd1 as an ordered copy.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the configured environmentValueSources map as one collection.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    $result = [ordered]@{}
    if ($null -eq $Configuration -or -not $Configuration.Contains('environmentValueSources')) { return $result }
    $value = $Configuration['environmentValueSources']
    if ($null -eq $value) { return $result }
    if ($value -isnot [System.Collections.IDictionary]) { throw 'environmentValueSources must be a hashtable.' }
    foreach ($name in @($value.Keys)) {
        $result[[string]$name] = Copy-SetupDataValue -Value $value[$name]
    }
    return $result
}

function Get-SetupEnvironmentValueSourceIssue {
    <#
    .SYNOPSIS
        Returns validation issues for environmentValueSources.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns every validation issue for the environment value sources.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Sources,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $issues = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $Sources) { return @() }
    foreach ($property in @($Sources.Keys)) {
        if ([string]$property -notin @('variables', 'secrets', 'environments')) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Unknown environmentValueSources property '$property'." })
        }
    }
    $validateVariables = {
        param($block, [string]$context)
        if ($null -eq $block) { return }
        if ($block -isnot [System.Collections.IDictionary]) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context must be a hashtable." }); return }
        foreach ($property in @($block.Keys)) {
            if ([string]$property -notin @('mode', 'file')) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Unknown $context property '$property'." }) }
        }
        if ($block.Contains('mode') -and $null -ne $block['mode'] -and [string]$block['mode'] -notin @('provider', 'repository')) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.mode must be 'provider' or 'repository'." })
        }
        if ($block.Contains('file') -and $null -ne $block['file']) {
            $file = $block['file']
            if ($file -is [string]) { $file = @{ path = $file } }
            if ($file -isnot [System.Collections.IDictionary]) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.file must be a hashtable." }); return }
            foreach ($property in @($file.Keys)) {
                if ([string]$property -notin @('path', 'branch')) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Unknown $context.file property '$property'." }) }
            }
            if ($file.Contains('path') -and $null -ne $file['path'] -and $file['path'] -isnot [string]) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.file.path must be a string." })
            }
            if ($file.Contains('branch') -and $null -ne $file['branch'] -and $file['branch'] -isnot [string]) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.file.branch must be a string." })
            }
        }
    }
    $validateSecrets = {
        param($block, [string]$context)
        if ($null -eq $block) { return }
        if ($block -isnot [System.Collections.IDictionary]) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context must be a hashtable." }); return }
        foreach ($property in @($block.Keys)) {
            if ([string]$property -notin @('mode', 'keyVault')) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Unknown $context property '$property'." }) }
        }
        if ($block.Contains('mode') -and $null -ne $block['mode'] -and [string]$block['mode'] -notin @('provider', 'keyVault')) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.mode must be 'provider' or 'keyVault'." })
        }
        if ($block.Contains('keyVault') -and $null -ne $block['keyVault']) {
            $vault = $block['keyVault']
            if ($vault -is [string]) { $vault = @{ name = $vault } }
            if ($vault -isnot [System.Collections.IDictionary]) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.keyVault must be a hashtable." }); return }
            foreach ($property in @($vault.Keys)) {
                if ([string]$property -notin @('name', 'convention', 'secrets')) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Unknown $context.keyVault property '$property'." }) }
            }
            if ($vault.Contains('name') -and $null -ne $vault['name'] -and $vault['name'] -isnot [string]) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.keyVault.name must be a string." })
            }
            if ($vault.Contains('convention') -and $null -ne $vault['convention'] -and $vault['convention'] -isnot [bool]) {
                $convention = $vault['convention']
                if ($convention -isnot [System.Collections.IDictionary]) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.keyVault.convention must be a hashtable or boolean." }) }
                else {
                    if ($convention.Contains('enabled') -and $null -ne $convention['enabled'] -and $convention['enabled'] -isnot [bool]) {
                        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.keyVault.convention.enabled must be a boolean." })
                    }
                    if ($convention.Contains('template') -and $null -ne $convention['template']) {
                        if ($convention['template'] -isnot [string]) {
                            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.keyVault.convention.template must be a string." })
                        }
                        elseif (([regex]::Matches([string]$convention['template'], '\{name\}')).Count -ne 1) {
                            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.keyVault.convention.template must contain {name} exactly once." })
                        }
                    }
                    if ($convention.Contains('unprefixedFallback') -and $null -ne $convention['unprefixedFallback'] -and $convention['unprefixedFallback'] -isnot [bool]) {
                        $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.keyVault.convention.unprefixedFallback must be a boolean." })
                    }
                }
            }
            if ($vault.Contains('secrets') -and $null -ne $vault['secrets']) {
                if ($vault['secrets'] -isnot [System.Collections.IDictionary]) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "$context.keyVault.secrets must be a hashtable." }) }
                else {
                    foreach ($runtimeName in @($vault['secrets'].Keys)) {
                        if ([string]$runtimeName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Key Vault secret runtime name '$runtimeName' is not a valid environment variable name." }) }
                        elseif (Test-SetupEnvironmentValueNameIsReserved -Name ([string]$runtimeName)) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Key Vault secret runtime name '$runtimeName' is reserved for pipeline credentials or control variables." }) }
                        $mapping = $vault['secrets'][$runtimeName]
                        if ($mapping -is [bool]) { if ($mapping -ne $false) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Key Vault secret '$runtimeName' must map to a string or `$false." }) } }
                        elseif ($mapping -isnot [string] -or [string]::IsNullOrWhiteSpace($mapping)) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Key Vault secret '$runtimeName' must map to a non-empty string or `$false." }) }
                    }
                }
            }
        }
    }
    if ($Sources.Contains('variables')) { & $validateVariables $Sources['variables'] 'environmentValueSources.variables' }
    if ($Sources.Contains('secrets')) { & $validateSecrets $Sources['secrets'] 'environmentValueSources.secrets' }
    if ($Sources.Contains('environments') -and $null -ne $Sources['environments']) {
        if ($Sources['environments'] -isnot [System.Collections.IDictionary]) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = 'environmentValueSources.environments must be a hashtable.' })
        }
        else {
            foreach ($environmentName in @($Sources['environments'].Keys)) {
                $override = $Sources['environments'][$environmentName]
                if ($override -isnot [System.Collections.IDictionary]) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "environmentValueSources.environments.$environmentName must be a hashtable." }); continue }
                foreach ($property in @($override.Keys)) {
                    if ([string]$property -notin @('variables', 'secrets')) { $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = "Unknown environmentValueSources.environments.$environmentName property '$property'." }) }
                }
                if ($override.Contains('variables')) { & $validateVariables $override['variables'] "environmentValueSources.environments.$environmentName.variables" }
                if ($override.Contains('secrets')) { & $validateSecrets $override['secrets'] "environmentValueSources.environments.$environmentName.secrets" }
            }
        }
    }
    if (@($issues | Where-Object { $_.Severity -eq 'Error' }).Count -eq 0) {
        $validationEnvironments = [System.Collections.Generic.List[string]]::new()
        $validationEnvironments.Add('TEST')
        if ($Sources.Contains('environments') -and $Sources['environments'] -is [System.Collections.IDictionary]) {
            foreach ($environmentName in @($Sources['environments'].Keys)) {
                if (-not [string]::IsNullOrWhiteSpace([string]$environmentName) -and -not $validationEnvironments.Contains([string]$environmentName)) {
                    $validationEnvironments.Add([string]$environmentName)
                }
            }
        }
        foreach ($environmentName in $validationEnvironments) {
            try {
                [void](Get-SetupEffectiveEnvironmentValueSource -Sources $Sources -EnvironmentName $environmentName)
            }
            catch {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Message = [string]$_.Exception.Message })
            }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Sources)) {
        $diagnosticConfiguration = [ordered]@{
            environmentValueSources = $Sources
            warningSuppressions     = @($Suppressions)
        }
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $diagnosticConfiguration -RepositoryRoot '.' -Facts @{ ApplicationConfiguration = $diagnosticConfiguration } |
                Where-Object { $_.Code -eq 'ALM-030' })
        foreach ($finding in $findings) {
            $issues.Add([pscustomobject]@{
                    Severity = 'Warning'
                    Path     = 'environmentValueSources'
                    Message  = "[$($finding.Code)] $([string]$finding.Message)"
                    Code     = [string]$finding.Code
                })
        }
    }
    return @($issues.ToArray())
}

function Assert-SetupEnvironmentValueSources {
    <#
    .SYNOPSIS
        Throws when environmentValueSources has invalid entries.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Validates the configured environmentValueSources map as one collection.')]
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Sources,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $issues = @(Get-SetupEnvironmentValueSourceIssue -Sources $Sources -Suppressions $Suppressions | Where-Object { $_.Severity -eq 'Error' })
    if ($issues.Count -gt 0) { throw $issues[0].Message }
}

function Get-SetupNormalizedEnvironmentValueSources {
    <#
    .SYNOPSIS
        Copies environmentValueSources and removes empty optional blocks.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the normalized environmentValueSources map as one collection.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Sources)

    Assert-SetupEnvironmentValueSources -Sources $Sources
    $result = [ordered]@{}
    if ($null -eq $Sources) { return $result }
    foreach ($name in @($Sources.Keys)) {
        $copy = Copy-SetupDataValue -Value $Sources[$name]
        if ($copy -is [System.Collections.IDictionary] -and [string]$name -eq 'variables' -and $copy.Contains('file') -and $copy['file'] -is [System.Collections.IDictionary]) {
            $file = $copy['file']
            if ($file.Contains('branch') -and [string]::IsNullOrWhiteSpace([string]$file['branch'])) { $file['branch'] = '' }
        }
        if ($copy -is [System.Collections.IDictionary] -and [string]$name -eq 'environments') {
            foreach ($envName in @($copy.Keys)) {
                $override = $copy[$envName]
                if ($override -is [System.Collections.IDictionary]) {
                    foreach ($blockName in @('variables', 'secrets')) {
                        if ($override.Contains($blockName) -and $override[$blockName] -is [System.Collections.IDictionary] -and $override[$blockName].Count -eq 0) {
                            $override.Remove($blockName)
                        }
                    }
                    if ($override.Count -eq 0) { $copy.Remove($envName) }
                }
            }
        }
        $result[[string]$name] = $copy
    }
    if ($result.Contains('environments') -and $result['environments'] -is [System.Collections.IDictionary] -and $result['environments'].Count -eq 0) {
        $result.Remove('environments')
    }
    return $result
}

function Get-SetupEffectiveEnvironmentValueSource {
    <#
    .SYNOPSIS
        Returns the effective normalized variables and secrets source for one environment.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Sources,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    $variables = [ordered]@{ mode = 'provider'; file = [ordered]@{ path = 'environments/{environment}.values.json'; branch = '' } }
    $secrets = [ordered]@{
        mode     = 'provider'
        keyVault = [ordered]@{
            name       = ''
            convention = [ordered]@{ enabled = $true; template = '{environmentPrefix}-{name}'; unprefixedFallback = $true }
            secrets    = [ordered]@{}
        }
    }
    $blocks = @()
    if ($null -ne $Sources) {
        if ($Sources.Contains('variables')) { $blocks += [pscustomobject]@{ Kind = 'Variables'; Block = $Sources['variables'] } }
        if ($Sources.Contains('secrets')) { $blocks += [pscustomobject]@{ Kind = 'Secrets'; Block = $Sources['secrets'] } }
        if ($Sources.Contains('environments') -and $Sources['environments'] -is [System.Collections.IDictionary]) {
            foreach ($envName in @($Sources['environments'].Keys)) {
                if ([string]$envName -ine $EnvironmentName) { continue }
                $override = $Sources['environments'][$envName]
                if ($override -is [System.Collections.IDictionary]) {
                    if ($override.Contains('variables')) { $blocks += [pscustomobject]@{ Kind = 'Variables'; Block = $override['variables'] } }
                    if ($override.Contains('secrets')) { $blocks += [pscustomobject]@{ Kind = 'Secrets'; Block = $override['secrets'] } }
                }
            }
        }
    }
    foreach ($entry in $blocks) {
        $block = $entry.Block
        if ($block -isnot [System.Collections.IDictionary]) { continue }
        if ($entry.Kind -eq 'Variables') {
            if ($block.Contains('mode') -and $null -ne $block['mode']) { $variables['mode'] = [string]$block['mode'] }
            if ($block.Contains('file') -and $null -ne $block['file']) {
                $file = $block['file']
                if ($file -is [string]) { $file = @{ path = $file } }
                if ($file -is [System.Collections.IDictionary]) {
                    if ($file.Contains('path') -and $null -ne $file['path']) { $variables.file['path'] = [string]$file['path'] }
                    if ($file.Contains('branch') -and $null -ne $file['branch']) { $variables.file['branch'] = [string]$file['branch'] }
                }
            }
        }
        else {
            if ($block.Contains('mode') -and $null -ne $block['mode']) { $secrets['mode'] = [string]$block['mode'] }
            if ($block.Contains('keyVault') -and $null -ne $block['keyVault']) {
                $vault = $block['keyVault']
                if ($vault -is [string]) { $vault = @{ name = $vault } }
                if ($vault -is [System.Collections.IDictionary]) {
                    if ($vault.Contains('name') -and $null -ne $vault['name']) { $secrets.keyVault['name'] = [string]$vault['name'] }
                    if ($vault.Contains('convention') -and $null -ne $vault['convention']) {
                        $convention = $vault['convention']
                        if ($convention -is [bool]) { $secrets.keyVault.convention['enabled'] = $convention }
                        elseif ($convention -is [System.Collections.IDictionary]) {
                            foreach ($key in @('enabled', 'template', 'unprefixedFallback')) {
                                if ($convention.Contains($key) -and $null -ne $convention[$key]) { $secrets.keyVault.convention[$key] = $convention[$key] }
                            }
                        }
                    }
                    if ($vault.Contains('secrets') -and $vault['secrets'] -is [System.Collections.IDictionary]) {
                        foreach ($secretName in @($vault['secrets'].Keys)) {
                            $secrets.keyVault.secrets[[string]$secretName] = Copy-SetupDataValue -Value $vault['secrets'][$secretName]
                        }
                    }
                }
            }
        }
    }
    $variablesFile = $null
    if ([string]$variables.mode -eq 'repository') {
        $pathTemplate = [string]$variables.file.path
        if ([string]::IsNullOrWhiteSpace($pathTemplate)) { throw "environmentValueSources variables repository mode requires file.path for environment '$EnvironmentName'." }
        $path = Expand-SetupEnvironmentValueTemplate -Template $pathTemplate -EnvironmentName $EnvironmentName
        $normalizedPath = $path.Replace('\', '/')
        if ([string]::IsNullOrWhiteSpace($normalizedPath) -or [System.IO.Path]::IsPathRooted($normalizedPath) -or $normalizedPath -match '(^|/)\.\.?(/|$)') {
            throw "Expanded variables file path '$normalizedPath' must be relative to the repository root without '..' segments."
        }
        $branch = Expand-SetupEnvironmentValueTemplate -Template ([string]$variables.file.branch) -EnvironmentName $EnvironmentName
        if (-not [string]::IsNullOrWhiteSpace($branch) -and $branch -notmatch '^[^\s~^:?*\[\\]+$') {
            throw "Expanded variables file branch '$branch' is not a valid branch name."
        }
        $variablesFile = [pscustomobject]@{ PathTemplate = $pathTemplate; BranchTemplate = [string]$variables.file.branch; Path = $normalizedPath; Branch = $branch.Trim() }
    }
    $keyVault = $null
    if ([string]$secrets.mode -eq 'keyVault') {
        $nameTemplate = [string]$secrets.keyVault.name
        if ([string]::IsNullOrWhiteSpace($nameTemplate)) { throw "environmentValueSources secrets keyVault mode requires keyVault.name for environment '$EnvironmentName'." }
        $vaultName = Expand-SetupEnvironmentValueTemplate -Template $nameTemplate -EnvironmentName $EnvironmentName
        if ($vaultName -notmatch '^[A-Za-z][A-Za-z0-9-]{1,22}[A-Za-z0-9]$') { throw "Expanded Azure Key Vault name '$vaultName' is invalid." }
        $convention = [pscustomobject]@{
            Enabled            = [bool]$secrets.keyVault.convention.enabled
            Template           = [string]$secrets.keyVault.convention.template
            UnprefixedFallback = [bool]$secrets.keyVault.convention.unprefixedFallback
        }
        if ($convention.Enabled) {
            if (([regex]::Matches($convention.Template, '\{name\}')).Count -ne 1) {
                throw 'environmentValueSources keyVault.convention.template must contain {name} exactly once.'
            }
            $sampleSecretName = Expand-SetupEnvironmentValueTemplate -Template $convention.Template -EnvironmentName $EnvironmentName -RuntimeName 'Sample'
            if ($sampleSecretName -notmatch '^[A-Za-z0-9-]{1,127}$') {
                throw "Expanded Key Vault convention template sample '$sampleSecretName' is invalid."
            }
        }
        $secretMap = [ordered]@{}
        foreach ($runtimeName in @($secrets.keyVault.secrets.Keys | Sort-Object)) {
            $mapping = $secrets.keyVault.secrets[$runtimeName]
            if ($mapping -is [bool]) { $secretMap[[string]$runtimeName] = $false; continue }
            $expanded = Expand-SetupEnvironmentValueTemplate -Template ([string]$mapping) -EnvironmentName $EnvironmentName -RuntimeName ([string]$runtimeName)
            if ($expanded -notmatch '^[A-Za-z0-9-]{1,127}$') { throw "Expanded Key Vault secret name '$expanded' for runtime variable '$runtimeName' is invalid." }
            $secretMap[[string]$runtimeName] = $expanded
        }
        $keyVault = [pscustomobject]@{ NameTemplate = $nameTemplate; Name = $vaultName; Convention = $convention; Secrets = $secretMap }
    }
    return [pscustomobject]@{
        EnvironmentName = $EnvironmentName
        Variables       = [pscustomobject]@{ Mode = [string]$variables.mode; File = $variablesFile }
        Secrets         = [pscustomobject]@{ Mode = [string]$secrets.mode; KeyVault = $keyVault }
    }
}

function Get-SetupEnvironmentValueSourceDefinition {
    <#
    .SYNOPSIS
        Returns the effective source configuration for one environment.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Sources,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    return Get-SetupEffectiveEnvironmentValueSource -Sources $Sources -EnvironmentName $EnvironmentName
}

function Get-SetupKeyVaultSecretNameForVariable {
    <#
    .SYNOPSIS
        Returns the environment-prefixed conventional Key Vault secret name.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RuntimeName,
        [Parameter()][AllowEmptyString()][string]$EnvironmentName = ''
    )

    if ($RuntimeName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { throw "Runtime variable name '$RuntimeName' cannot be mapped to a Key Vault secret name." }
    $prefix = Get-SetupEnvironmentVariablePrefix -EnvironmentName $EnvironmentName
    $secretName = if ([string]::IsNullOrWhiteSpace($prefix.Hyphen)) { $RuntimeName -replace '_', '-' } else { "$($prefix.Hyphen)$($RuntimeName -replace '_', '-')" }
    if ($secretName.Length -gt 127) { throw "Runtime variable name '$RuntimeName' is too long for a Key Vault secret name." }
    return $secretName
}

function Get-SetupEnvironmentValueSourceVariablesSummary {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Source)
    if ($null -eq $Source -or $Source.Variables.Mode -eq 'provider') { return 'provider variables' }
    $branch = if ([string]::IsNullOrWhiteSpace($Source.Variables.File.Branch)) { 'current branch - not recommended' } else { "branch $($Source.Variables.File.Branch)" }
    return "repository file '$($Source.Variables.File.Path)' ($branch)"
}

function Get-SetupEnvironmentValueSourceSecretsSummary {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Source)
    if ($null -eq $Source -or $Source.Secrets.Mode -eq 'provider') { return 'provider secrets' }
    $vault = $Source.Secrets.KeyVault
    $convention = if ($vault.Convention.Enabled) { "convention '$($vault.Convention.Template)'" } else { 'explicit mappings only' }
    return "Azure Key Vault '$($vault.Name)' ($convention)"
}

function Get-SetupEnvironmentValueSourcesSummary {
    <#
    .SYNOPSIS
        Formats a friendly summary of environment variable and secret sources.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Sources)

    $sampleEnvironment = if ($Sources -and $Sources.Contains('environments') -and $Sources['environments'] -is [System.Collections.IDictionary] -and $Sources['environments'].Count -gt 0) {
        [string]@($Sources['environments'].Keys)[0]
    }
    else { 'TEST' }
    $effective = Get-SetupEffectiveEnvironmentValueSource -Sources $Sources -EnvironmentName $sampleEnvironment
    $variablesText = Get-SetupEnvironmentValueSourceVariablesSummary -Source $effective
    $secretsText = Get-SetupEnvironmentValueSourceSecretsSummary -Source $effective
    $overrideCount = if ($Sources -and $Sources.Contains('environments') -and $Sources['environments'] -is [System.Collections.IDictionary]) { $Sources['environments'].Count } else { 0 }
    $summary = "Variables: $variablesText; Secrets: $secretsText"
    if ($overrideCount -gt 0) { $summary += " ($overrideCount environment override(s))" }
    return $summary
}

function Get-SetupEnvironmentValueSourceMenuItems {
    <#
    .SYNOPSIS
        Lists configured environment source overrides for the setup menu.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the configured override rows for the editor.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Sources)

    if ($null -eq $Sources -or -not $Sources.Contains('environments') -or $Sources['environments'] -isnot [System.Collections.IDictionary]) { return @() }
    return @(
        foreach ($name in @($Sources['environments'].Keys | Sort-Object)) {
            $effective = Get-SetupEffectiveEnvironmentValueSource -Sources $Sources -EnvironmentName ([string]$name)
            [pscustomobject]@{
                Label  = "$name`: $(Get-SetupEnvironmentValueSourceVariablesSummary -Source $effective); $(Get-SetupEnvironmentValueSourceSecretsSummary -Source $effective)"
                Depth  = 1
                Icon   = 'settings'
                Target = [pscustomobject]@{ Kind = 'EnvironmentValueSource'; EnvironmentName = [string]$name }
            }
        }
    )
}

function Get-SetupKeyVaultNameList {
    <#
    .SYNOPSIS
        Lists Azure Key Vault names available to the signed-in setup/Azure CLI identity.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all available Key Vault names.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][string]$TenantId = '',
        [Parameter()][scriptblock]$CommandRunner
    )

    if ($null -eq $CommandRunner) {
        $commandRunner = {
            param([string]$Name, [string[]]$Arguments)
            $command = Get-Command -Name $Name -ErrorAction Stop
            return @(& $command @Arguments)
        }
        $null = $TenantId
    }
    $output = @(& $commandRunner 'az' @('keyvault', 'list', '--query', '[].name', '--output', 'json', '--only-show-errors'))
    if ($LASTEXITCODE -ne 0) { throw 'Azure CLI could not list Key Vaults.' }
    $parsed = ($output -join "`n") | ConvertFrom-Json -ErrorAction Stop
    $names = @(foreach ($item in @($parsed)) { if (-not [string]::IsNullOrWhiteSpace([string]$item)) { ([string]$item).Trim() } })
    return [string[]]@($names | Sort-Object -Unique)
}

function Get-SetupKeyVaultSecretNameList {
    <#
    .SYNOPSIS
        Lists secret names in one Azure Key Vault.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all secret names from one Key Vault.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][string]$VaultName,
        [Parameter()][string]$TenantId = '',
        [Parameter()][scriptblock]$CommandRunner
    )

    if ($null -eq $CommandRunner) {
        $commandRunner = {
            param([string]$Name, [string[]]$Arguments)
            $command = Get-Command -Name $Name -ErrorAction Stop
            return @(& $command @Arguments)
        }
        $null = $TenantId
    }
    $output = @(& $commandRunner 'az' @('keyvault', 'secret', 'list', '--vault-name', $VaultName, '--query', '[].name', '--output', 'json', '--only-show-errors'))
    if ($LASTEXITCODE -ne 0) { throw "Azure CLI could not list secrets from Key Vault '$VaultName'." }
    $parsed = ($output -join "`n") | ConvertFrom-Json -ErrorAction Stop
    $names = @(foreach ($item in @($parsed)) { if (-not [string]::IsNullOrWhiteSpace([string]$item)) { ([string]$item).Trim() } })
    return [string[]]@($names | Sort-Object -Unique)
}

function Select-SetupKeyVaultName {
    <#
    .SYNOPSIS
        Prompts for a Key Vault name, offering the accessible vaults list first.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$CurrentValue = '',
        [Parameter()][string]$TenantId = '',
        [Parameter()][scriptblock]$KeyVaultNameProvider,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/environment-value-sources.md',
        [Parameter()][string]$HelpRef
    )

    $names = @()
    try {
        if ($null -ne $KeyVaultNameProvider) {
            $names = @(& $KeyVaultNameProvider | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { [string]$_ } | Sort-Object -Unique)
        }
        else {
            $names = @(Get-SetupKeyVaultNameList -TenantId $TenantId)
        }
    }
    catch {
        Write-Host "Could not list Azure Key Vaults automatically: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    $manualLabel = 'Enter a Key Vault name manually'
    if ($names.Count -eq 0) {
        $manualLabel = 'Enter a Key Vault name'
    }
    $items = @($names) + @($manualLabel)
    $selection = Select-FromMenu `
        -Title 'Select an Azure Key Vault' `
        -Items $items `
        -PromptGuidanceLines @(
            'Select a vault from the accessible list or enter a name manually (placeholders {environment} and {environmentPrefix} are supported).',
            'The pipeline identity needs Key Vault Secrets User access to read secrets.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection) { return $null }
    if ($selection -lt $names.Count) { return [string]$names[$selection] }
    return Read-TextWithDefault `
        -Prompt 'Azure Key Vault name' `
        -DefaultValue $(if ([string]::IsNullOrWhiteSpace($CurrentValue)) { 'contoso-alm-kv' } else { $CurrentValue }) `
        -PromptGuidanceLines @('Enter a vault name, or a template using {environment} or {environmentPrefix}.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
}

function Invoke-SetupEnvironmentKeyVaultSecretEditor {
    <#
    .SYNOPSIS
        Edits explicit Azure Key Vault mappings for one runtime variable.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RuntimeName,
        [Parameter()][AllowNull()][object]$CurrentMapping,
        [Parameter()][string]$VaultNameTemplate = '',
        [Parameter()][string]$EnvironmentName = 'TEST',
        [Parameter()][string]$TenantId = '',
        [Parameter()][scriptblock]$KeyVaultSecretNameProvider,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/environment-value-sources.md',
        [Parameter()][string]$HelpRef
    )

    $currentLabel = if ($CurrentMapping -is [bool] -and $CurrentMapping -eq $false) { 'Disabled' } elseif ($CurrentMapping -is [string] -and -not [string]::IsNullOrWhiteSpace($CurrentMapping)) { "Vault secret '$CurrentMapping'" } else { 'Convention' }
    $items = @(
        'Use convention'
        'Pick a Key Vault secret from the list'
        'Enter a secret name or template manually'
        'Disable this variable'
        'Cancel'
    )
    $selection = Select-FromMenu `
        -Title "Key Vault mapping for '$RuntimeName' (current: $currentLabel)" `
        -Items $items `
        -PromptGuidanceLines @(
            'Convention maps the runtime name using the configured template, for example {environmentPrefix}-{name}.',
            'Pick from the vault when the secret exists; templates support {environment}, {environmentPrefix} and {name} in manual entry.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection -or $selection -eq 4) { return [pscustomobject]@{ Changed = $false; Mapping = $CurrentMapping } }
    if ($selection -eq 0) { return [pscustomobject]@{ Changed = $true; Mapping = $null } }
    if ($selection -eq 3) { return [pscustomobject]@{ Changed = $true; Mapping = $false } }
    if ($selection -eq 1) {
        $vaultName = if ([string]::IsNullOrWhiteSpace($VaultNameTemplate)) { '' } else {
            try { Expand-SetupEnvironmentValueTemplate -Template $VaultNameTemplate -EnvironmentName $EnvironmentName } catch { '' }
        }
        $secretNames = @()
        if (-not [string]::IsNullOrWhiteSpace($vaultName) -and $vaultName -notmatch '\{') {
            try {
                if ($null -ne $KeyVaultSecretNameProvider) {
                    $secretNames = @(& $KeyVaultSecretNameProvider $vaultName | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { [string]$_ } | Sort-Object -Unique)
                }
                else {
                    $secretNames = @(Get-SetupKeyVaultSecretNameList -VaultName $vaultName -TenantId $TenantId)
                }
            }
            catch {
                Write-Host "Could not list secrets from vault '$vaultName': $($_.Exception.Message)" -ForegroundColor Yellow
            }
        }
        if ($secretNames.Count -gt 0) {
            $pick = Select-FromMenu `
                -Title "Select a Key Vault secret for '$RuntimeName'" `
                -Items $secretNames `
                -PromptGuidanceLines @('The selected secret name is stored as an explicit mapping for this runtime variable.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            if ($null -ne $pick) { return [pscustomobject]@{ Changed = $true; Mapping = [string]$secretNames[$pick] } }
        }
        else {
            Write-Host 'No Key Vault secrets could be listed. Enter the secret name manually.' -ForegroundColor Yellow
        }
    }
    $defaultValue = if ($CurrentMapping -is [string] -and -not [string]::IsNullOrWhiteSpace($CurrentMapping)) { $CurrentMapping } else { '{environmentPrefix}-{name}' }
    $manual = Read-TextWithDefault `
        -Prompt "Secret name or template for '$RuntimeName'" `
        -DefaultValue $defaultValue `
        -PromptGuidanceLines @('Supported placeholders: {environment}, {environmentPrefix}, {name}.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $manual) { return [pscustomobject]@{ Changed = $false; Mapping = $CurrentMapping } }
    $manual = ([string]$manual).Trim()
    try {
        $expanded = Expand-SetupEnvironmentValueTemplate -Template $manual -EnvironmentName $EnvironmentName -RuntimeName $RuntimeName
        if ($expanded -notmatch '^[A-Za-z0-9-]{1,127}$') { throw "Expanded secret name '$expanded' is not a valid Key Vault secret name." }
    }
    catch {
        Write-Host $_.Exception.Message -ForegroundColor Yellow
        return [pscustomobject]@{ Changed = $false; Mapping = $CurrentMapping }
    }
    return [pscustomobject]@{ Changed = $true; Mapping = $manual }
}

function Invoke-SetupEnvironmentKeyVaultMappingsEditor {
    <#
    .SYNOPSIS
        Manages per-variable Key Vault mappings using convention, list picker or manual entries.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$InitialMappings,
        [Parameter()][AllowEmptyCollection()][string[]]$SecretVariableNames = @(),
        [Parameter()][string]$VaultNameTemplate = '',
        [Parameter()][string]$ConventionTemplate = '{environmentPrefix}-{name}',
        [Parameter()][string]$EnvironmentName = 'TEST',
        [Parameter()][string]$TenantId = '',
        [Parameter()][scriptblock]$KeyVaultSecretNameProvider,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/environment-value-sources.md',
        [Parameter()][string]$HelpRef
    )

    $mappings = [ordered]@{}
    if ($null -ne $InitialMappings) {
        foreach ($key in @($InitialMappings.Keys)) { $mappings[[string]$key] = $InitialMappings[$key] }
    }
    while ($true) {
        $runtimeNames = @(
            @($SecretVariableNames) + @($mappings.Keys) |
                Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
                ForEach-Object { [string]$_ } |
                Sort-Object -Unique
        )
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $rows = [System.Collections.Generic.List[object]]::new()
        foreach ($runtimeName in $runtimeNames) {
            $mapping = if ($mappings.Contains($runtimeName)) { $mappings[$runtimeName] } else { $null }
            $mappingText = if ($mapping -is [bool] -and $mapping -eq $false) { 'Disabled' } elseif ($mapping -is [string] -and -not [string]::IsNullOrWhiteSpace($mapping)) { "Vault secret '$mapping'" } else { "Convention: $ConventionTemplate" }
            $rowLabel = "$runtimeName`: $mappingText"
            $items.Add($rowLabel)
            $rows.Add([pscustomobject]@{ Cells = @($runtimeName, $mappingText) })
            $actions.Add([pscustomobject]@{ Kind = 'Variable'; Name = $runtimeName; Label = $rowLabel })
        }
        $insertStart = $items.Count
        $items.Add('Add another runtime variable'); $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections = @()
        if ($rows.Count -gt 0) {
            $sections += [pscustomobject]@{ Title = 'Secret mappings'; StartIndex = 0; ItemCount = $rows.Count; IsAction = $false; Columns = @('Runtime variable', 'Mapping'); Rows = @($rows.ToArray()) }
        }
        $sections += [pscustomobject]@{ Title = 'Actions'; StartIndex = $insertStart; ItemCount = 2; IsAction = $true }
        $selection = Select-FromMenu `
            -Title 'Map Key Vault secrets to runtime variables' `
            -Items $items.ToArray() `
            -MenuSections $sections `
            -PromptGuidanceLines @(
                'Unmapped variables use the configured convention template.',
                'Explicit mappings support placeholders and can disable a secret from convention loading.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) { return $mappings }
        $action = $actions[$selection]
        if ($action.Kind -eq 'Done') { return $mappings }
        if ($action.Kind -eq 'Add') {
            $runtimeName = Read-TextWithDefault `
                -Prompt 'Runtime variable name to map' `
                -DefaultValue 'DataverseEnvVar_contoso_ApiKey' `
                -PromptGuidanceLines @('Enter the runtime environment variable name, for example DataverseEnvVar_contoso_ApiKey.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            if ($null -eq $runtimeName) { continue }
            $runtimeName = ([string]$runtimeName).Trim()
            if ($runtimeName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
                Write-Host "Runtime variable name '$runtimeName' is invalid." -ForegroundColor Yellow
                continue
            }
            if (Test-SetupEnvironmentValueNameIsReserved -Name $runtimeName) {
                Write-Host "Runtime variable name '$runtimeName' is reserved for pipeline credentials or control variables." -ForegroundColor Yellow
                continue
            }
        }
        else {
            $runtimeName = [string]$action.Name
        }
        $current = if ($mappings.Contains($runtimeName)) { $mappings[$runtimeName] } else { $null }
        $result = Invoke-SetupEnvironmentKeyVaultSecretEditor `
            -RuntimeName $runtimeName `
            -CurrentMapping $current `
            -VaultNameTemplate $VaultNameTemplate `
            -EnvironmentName $EnvironmentName `
            -TenantId $TenantId `
            -KeyVaultSecretNameProvider $KeyVaultSecretNameProvider `
            -HelpDocRelativePath $HelpDocRelativePath `
            -HelpRef $HelpRef
        if ($result.Changed) {
            if ($null -eq $result.Mapping) {
                if ($mappings.Contains($runtimeName)) { $mappings.Remove($runtimeName) }
            }
            else {
                $mappings[$runtimeName] = $result.Mapping
            }
        }
    }
}

function Invoke-SetupEnvironmentVariablesSourceEditor {
    <#
    .SYNOPSIS
        Edits a variables source block with form navigation.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$InitialBlock,
        [Parameter()][AllowEmptyString()][string]$EnvironmentName = 'TEST',
        [Parameter()][string]$DefaultBranch = 'main',
        [Parameter()][switch]$AllowUseDefault,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/environment-value-sources.md',
        [Parameter()][string]$HelpRef
    )

    $defaultBranchName = if ([string]::IsNullOrWhiteSpace($DefaultBranch)) { 'main' } else { $DefaultBranch.Trim() }
    $block = if ($null -ne $InitialBlock) { Copy-SetupDataValue -Value $InitialBlock } else { [ordered]@{ mode = 'provider' } }
    if ($block -isnot [System.Collections.IDictionary]) { $block = [ordered]@{ mode = 'provider' } }
    if ($AllowUseDefault -and $block.Count -eq 0) { $block['mode'] = '' }
    while ($true) {
        $mode = if ([string]::IsNullOrWhiteSpace([string]$block['mode'])) { 'inherit' } elseif ([string]$block['mode'] -eq 'repository') { 'repository' } else { 'provider' }
        $file = if ($block.Contains('file')) { $block['file'] } else { @{} }
        if ($file -is [string]) { $file = @{ path = $file } }
        $path = if ($file.Contains('path')) { [string]$file['path'] } else { 'environments/{environment}.values.json' }
        $branch = if ($file.Contains('branch')) { [string]$file['branch'] } else { $defaultBranchName }
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $rows = [System.Collections.Generic.List[object]]::new()
        $modeText = switch ($mode) { 'inherit' { 'Use global default' } 'repository' { 'Repository file' } default { 'Provider variables (recommended)' } }
        $items.Add("Source: $modeText"); $actions.Add([pscustomobject]@{ Kind = 'Mode' }); $rows.Add([pscustomobject]@{ Cells = @('Source', $modeText) })
        if ($mode -eq 'repository') {
            $items.Add("File path: $path"); $actions.Add([pscustomobject]@{ Kind = 'Path' }); $rows.Add([pscustomobject]@{ Cells = @('File path', $path) })
            $branchText = if ([string]::IsNullOrWhiteSpace($branch)) { 'Current branch (not recommended)' } else { $branch }
            $items.Add("Branch: $branchText"); $actions.Add([pscustomobject]@{ Kind = 'Branch' }); $rows.Add([pscustomobject]@{ Cells = @('Branch', $branchText) })
        }
        $actionStart = $items.Count
        if ($AllowUseDefault) { $items.Add('Use global default'); $actions.Add([pscustomobject]@{ Kind = 'UseDefault' }) }
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections = @([pscustomobject]@{ Title = 'Variables source'; StartIndex = 0; ItemCount = $rows.Count; IsAction = $false; Layout = 'Form'; Columns = @('Setting', 'Value'); Rows = @($rows.ToArray()) })
        $sections += [pscustomobject]@{ Title = 'Actions'; StartIndex = $actionStart; ItemCount = ($items.Count - $actionStart); IsAction = $true }
        $selection = Select-FromMenu `
            -Title $(if ($AllowUseDefault) { "Override variables source for '$EnvironmentName'" } else { 'Default variables source' }) `
            -Items $items.ToArray() `
            -MenuSections $sections `
            -PromptGuidanceLines @(
                'Provider variables are recommended and stay in Azure DevOps variable groups or GitHub variables.',
                'Repository file mode reads non-sensitive values from a JSON file and supports {environment} and {environmentPrefix} placeholders.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) { return [pscustomobject]@{ Block = $InitialBlock; Cancelled = $true } }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'UseDefault' { return [pscustomobject]@{ Block = $null; Cancelled = $false } }
            'Done' {
                if ($mode -eq 'inherit') { return [pscustomobject]@{ Block = $null; Cancelled = $false } }
                $block['mode'] = $mode
                if ($mode -eq 'repository') {
                    if ([string]::IsNullOrWhiteSpace($path)) { Write-Host 'A repository variables file path is required.' -ForegroundColor Yellow; break }
                    if ([string]::IsNullOrWhiteSpace($branch)) {
                        Write-Warning "Variables source for '$EnvironmentName' uses the current branch, which is not recommended. Store deployment values on a branch separate from the artifact branches so changing a value does not invalidate artifact versions or labels."
                    }
                    $block['file'] = [ordered]@{ path = $path; branch = $branch }
                }
                return [pscustomobject]@{ Block = $block; Cancelled = $false }
            }
            'Mode' {
                $options = @()
                if ($AllowUseDefault) { $options += 'Use global default' }
                $options += @('Provider variables (recommended)', 'Repository file')
                $modeSelection = Select-FromMenu -Title 'Where do non-sensitive environment variables come from?' -Items $options -PromptGuidanceLines @('Provider storage is the recommended default. Repository file mode reads variables from a JSON file in this repository.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -ne $modeSelection) {
                    $selectedMode = $options[$modeSelection]
                    if ($selectedMode -eq 'Use global default') { $block = [ordered]@{ mode = '' } }
                    elseif ($selectedMode -eq 'Repository file') { $block['mode'] = 'repository'; if (-not $block.Contains('file')) { $block['file'] = [ordered]@{ path = 'environments/{environment}.values.json'; branch = $defaultBranchName } } }
                    else { $block['mode'] = 'provider' }
                }
            }
            'Path' {
                $newPath = Read-TextWithDefault -Prompt 'Repository-relative variables JSON file path' -DefaultValue $path -PromptGuidanceLines @('Use {environment} or {environmentPrefix} placeholders for per-environment files.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -ne $newPath) { if (-not $block.Contains('file')) { $block['file'] = [ordered]@{ path = $newPath; branch = $defaultBranchName } } else { if ($block['file'] -is [string]) { $block['file'] = [ordered]@{ path = $block['file'] } }; $block['file']['path'] = ([string]$newPath).Trim() } }
            }
            'Branch' {
                $branchChoice = Select-FromMenu `
                    -Title 'Where should the per-environment values file live?' `
                    -Items @('Store values on another branch (recommended)', 'Use the current branch (not recommended)') `
                    -PromptGuidanceLines @(
                        'Recommended: keep deployment values on a branch separate from the branches that build artifacts so changing a value does not invalidate artifact versions or labels.',
                        'Using the current branch mixes deployment values with source artifacts and is not recommended.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $branchChoice) {
                    $newBranch = $null
                    if ($branchChoice -eq 0) {
                        $existingBranch = if ([string]::IsNullOrWhiteSpace($branch)) { $defaultBranchName } else { $branch }
                        $newBranch = Read-TextWithDefault `
                            -Prompt 'Repository branch holding the variables file' `
                            -DefaultValue $existingBranch `
                            -PromptGuidanceLines @('Use a branch separate from the artifact build branches; a dedicated values branch keeps artifact versions and labels stable when deployment values change.') `
                            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                            -PromptGuidanceRef $HelpRef
                    }
                    else {
                        Write-Warning "Using the current branch for deployment values is not recommended. Store per-environment values on a separate branch so changing a value does not invalidate artifact versions or labels."
                        if (Read-YesNo -Prompt 'Use the current branch for deployment values anyway?' -DefaultNo -PromptGuidanceLines @('The current branch ties deployment values to the artifact source branch and can invalidate artifact versions or labels when a value changes.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef) {
                            $newBranch = ''
                        }
                    }
                    if ($null -ne $newBranch) {
                        if (-not $block.Contains('file')) { $block['file'] = [ordered]@{ path = $path; branch = ([string]$newBranch).Trim() } }
                        else { if ($block['file'] -is [string]) { $block['file'] = [ordered]@{ path = $block['file'] } }; $block['file']['branch'] = ([string]$newBranch).Trim() }
                    }
                }
            }
        }
    }
}

function Invoke-SetupEnvironmentSecretsSourceEditor {
    <#
    .SYNOPSIS
        Edits a secrets source block with form navigation, vault picker and mapping editor.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$InitialBlock,
        [Parameter()][AllowEmptyString()][string]$EnvironmentName = 'TEST',
        [Parameter()][AllowEmptyCollection()][string[]]$SecretVariableNames = @(),
        [Parameter()][switch]$AllowUseDefault,
        [Parameter()][string]$TenantId = '',
        [Parameter()][scriptblock]$KeyVaultNameProvider,
        [Parameter()][scriptblock]$KeyVaultSecretNameProvider,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/environment-value-sources.md',
        [Parameter()][string]$HelpRef
    )

    $block = if ($null -ne $InitialBlock) { Copy-SetupDataValue -Value $InitialBlock } else { [ordered]@{ mode = 'provider' } }
    if ($block -isnot [System.Collections.IDictionary]) { $block = [ordered]@{ mode = 'provider' } }
    while ($true) {
        $mode = if ([string]::IsNullOrWhiteSpace([string]$block['mode'])) { 'inherit' } elseif ([string]$block['mode'] -eq 'keyVault') { 'keyVault' } else { 'provider' }
        $vault = if ($block.Contains('keyVault') -and $block['keyVault'] -is [System.Collections.IDictionary]) { $block['keyVault'] } else { [ordered]@{ name = 'contoso-alm-kv'; convention = [ordered]@{ enabled = $true; template = '{environmentPrefix}-{name}'; unprefixedFallback = $true }; secrets = [ordered]@{} } }
        if ($block.Contains('keyVault') -and $block['keyVault'] -is [string]) { $vault = [ordered]@{ name = $block['keyVault']; convention = [ordered]@{ enabled = $true; template = '{environmentPrefix}-{name}'; unprefixedFallback = $true }; secrets = [ordered]@{} } }
        $convention = if ($vault.Contains('convention') -and $vault['convention'] -is [System.Collections.IDictionary]) { $vault['convention'] } elseif ($vault.Contains('convention') -and $vault['convention'] -is [bool]) { [ordered]@{ enabled = $vault['convention']; template = '{environmentPrefix}-{name}'; unprefixedFallback = $true } } else { [ordered]@{ enabled = $true; template = '{environmentPrefix}-{name}'; unprefixedFallback = $true } }
        $conventionEnabled = if ($convention.Contains('enabled')) { [bool]$convention['enabled'] } else { $true }
        $template = if ($convention.Contains('template')) { [string]$convention['template'] } else { '{environmentPrefix}-{name}' }
        $fallback = if ($convention.Contains('unprefixedFallback')) { [bool]$convention['unprefixedFallback'] } else { $true }
        $mappingCount = if ($vault.Contains('secrets') -and $vault['secrets'] -is [System.Collections.IDictionary]) { $vault['secrets'].Count } else { 0 }
        $items = [System.Collections.Generic.List[string]]::new(); $actions = [System.Collections.Generic.List[object]]::new(); $rows = [System.Collections.Generic.List[object]]::new()
        $modeText = switch ($mode) { 'inherit' { 'Use global default' } 'keyVault' { 'Azure Key Vault' } default { 'Provider secrets (recommended)' } }
        $items.Add("Source: $modeText"); $actions.Add([pscustomobject]@{ Kind = 'Mode' }); $rows.Add([pscustomobject]@{ Cells = @('Source', $modeText) })
        if ($mode -eq 'keyVault') {
            $items.Add("Vault: $([string]$vault['name'])"); $actions.Add([pscustomobject]@{ Kind = 'Vault' }); $rows.Add([pscustomobject]@{ Cells = @('Key Vault', [string]$vault['name']) })
            $items.Add("Convention: $(if ($conventionEnabled) { $template } else { 'disabled' })"); $actions.Add([pscustomobject]@{ Kind = 'ConventionEnabled' }); $rows.Add([pscustomobject]@{ Cells = @('Convention template', $(if ($conventionEnabled) { $template } else { 'Disabled (explicit mappings only)' }) ) })
            $items.Add("Unprefixed fallback: $(if ($fallback) { 'Yes' } else { 'No' })"); $actions.Add([pscustomobject]@{ Kind = 'Fallback' }); $rows.Add([pscustomobject]@{ Cells = @('Unprefixed fallback', $(if ($fallback) { 'Yes' } else { 'No' }) ) })
            $items.Add("Secret mappings: $mappingCount explicit"); $actions.Add([pscustomobject]@{ Kind = 'Mappings' }); $rows.Add([pscustomobject]@{ Cells = @('Secret mappings', "$mappingCount explicit") })
        }
        $actionStart = $items.Count
        if ($AllowUseDefault) { $items.Add('Use global default'); $actions.Add([pscustomobject]@{ Kind = 'UseDefault' }) }
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections = @([pscustomobject]@{ Title = 'Secrets source'; StartIndex = 0; ItemCount = $rows.Count; IsAction = $false; Layout = 'Form'; Columns = @('Setting', 'Value'); Rows = @($rows.ToArray()) })
        $sections += [pscustomobject]@{ Title = 'Actions'; StartIndex = $actionStart; ItemCount = ($items.Count - $actionStart); IsAction = $true }
        $selection = Select-FromMenu `
            -Title $(if ($AllowUseDefault) { "Override secrets source for '$EnvironmentName'" } else { 'Default secrets source' }) `
            -Items $items.ToArray() `
            -MenuSections $sections `
            -PromptGuidanceLines @(
                'Provider secrets are recommended and stay in Azure DevOps variable groups or GitHub secrets.',
                'Azure Key Vault loads secrets by convention or per-variable mappings; templates support {environment}, {environmentPrefix} and {name}.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) { return [pscustomobject]@{ Block = $InitialBlock; Cancelled = $true } }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'UseDefault' { return [pscustomobject]@{ Block = $null; Cancelled = $false } }
            'Done' {
                if ($mode -eq 'inherit') { return [pscustomobject]@{ Block = $null; Cancelled = $false } }
                $block['mode'] = $mode
                if ($mode -eq 'keyVault') {
                    if ([string]::IsNullOrWhiteSpace([string]$vault['name'])) { Write-Host 'A Key Vault name is required.' -ForegroundColor Yellow; break }
                    $conventionOut = [ordered]@{ enabled = $conventionEnabled; template = $template; unprefixedFallback = $fallback }
                    $vault['convention'] = $conventionOut
                    $block['keyVault'] = $vault
                }
                return [pscustomobject]@{ Block = $block; Cancelled = $false }
            }
            'Mode' {
                $options = @(); if ($AllowUseDefault) { $options += 'Use global default' }; $options += @('Provider secrets (recommended)', 'Azure Key Vault')
                $modeSelection = Select-FromMenu -Title 'Where are environment secrets stored?' -Items $options -PromptGuidanceLines @('Provider secrets are the recommended default. Azure Key Vault is optional for environments whose secrets live in a vault.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -ne $modeSelection) {
                    $selectedMode = $options[$modeSelection]
                    if ($selectedMode -eq 'Use global default') { $block = [ordered]@{ mode = '' } }
                    elseif ($selectedMode -eq 'Azure Key Vault') { $block['mode'] = 'keyVault'; if (-not $block.Contains('keyVault')) { $block['keyVault'] = [ordered]@{ name = 'contoso-alm-kv'; convention = [ordered]@{ enabled = $true; template = '{environmentPrefix}-{name}'; unprefixedFallback = $true }; secrets = [ordered]@{} } } }
                    else { $block['mode'] = 'provider' }
                }
            }
            'Vault' {
                $selectedVault = Select-SetupKeyVaultName -CurrentValue ([string]$vault['name']) -TenantId $TenantId -KeyVaultNameProvider $KeyVaultNameProvider -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $selectedVault) {
                    $vault['name'] = ([string]$selectedVault).Trim()
                    if ($block['mode'] -eq 'keyVault') { $block['keyVault'] = $vault }
                }
            }
            'ConventionEnabled' {
                $toggle = Select-FromMenu -Title "Use the convention template for '$($vault['name'])'?" -Items @('Use the configured secret name template by convention', 'Disable convention; only explicit mappings are loaded') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -ne $toggle) { $conventionEnabled = ($toggle -eq 0); if (-not $vault.Contains('convention') -or $vault['convention'] -isnot [System.Collections.IDictionary]) { $vault['convention'] = [ordered]@{} }; $vault['convention']['enabled'] = $conventionEnabled }
                if ($conventionEnabled) {
                    $newTemplate = Read-TextWithDefault -Prompt 'Key Vault secret name template' -DefaultValue $template -PromptGuidanceLines @('Must contain {name} exactly once. Also supports {environment} and {environmentPrefix}.') -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                    if ($null -ne $newTemplate) {
                        $candidate = ([string]$newTemplate).Trim()
                        if (([regex]::Matches($candidate, '\{name\}')).Count -ne 1) { Write-Host 'Template must contain {name} exactly once.' -ForegroundColor Yellow }
                        else { $template = $candidate; if (-not $vault.Contains('convention') -or $vault['convention'] -isnot [System.Collections.IDictionary]) { $vault['convention'] = [ordered]@{} }; $vault['convention']['template'] = $template }
                    }
                }
            }
            'Fallback' {
                $newFallback = Read-YesNo -Prompt 'Also load unprefixed Key Vault secret names as fallback?' -DefaultNo:(-not $fallback) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $fallback = [bool]$newFallback
                if (-not $vault.Contains('convention') -or $vault['convention'] -isnot [System.Collections.IDictionary]) { $vault['convention'] = [ordered]@{} }
                $vault['convention']['unprefixedFallback'] = $fallback
            }
            'Mappings' {
                $initialMappings = if ($vault.Contains('secrets') -and $vault['secrets'] -is [System.Collections.IDictionary]) { $vault['secrets'] } else { [ordered]@{} }
                $updated = Invoke-SetupEnvironmentKeyVaultMappingsEditor -InitialMappings $initialMappings -SecretVariableNames $SecretVariableNames -VaultNameTemplate ([string]$vault['name']) -ConventionTemplate $template -EnvironmentName $EnvironmentName -TenantId $TenantId -KeyVaultSecretNameProvider $KeyVaultSecretNameProvider -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                $vault['secrets'] = $updated
                if ($block['mode'] -eq 'keyVault') { $block['keyVault'] = $vault }
            }
        }
    }
}

function Invoke-SetupEnvironmentOverrideEditor {
    <#
    .SYNOPSIS
        Edits variables and secrets source overrides for one environment.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$InitialOverride,
        [Parameter()][AllowEmptyCollection()][string[]]$SecretVariableNames = @(),
        [Parameter()][string]$DefaultBranch = 'main',
        [Parameter()][string]$TenantId = '',
        [Parameter()][scriptblock]$KeyVaultNameProvider,
        [Parameter()][scriptblock]$KeyVaultSecretNameProvider,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/environment-value-sources.md',
        [Parameter()][string]$HelpRef
    )

    $override = if ($null -ne $InitialOverride) { Copy-SetupDataValue -Value $InitialOverride } else { [ordered]@{} }
    if ($override -isnot [System.Collections.IDictionary]) { $override = [ordered]@{} }
    while ($true) {
        $items = [System.Collections.Generic.List[string]]::new(); $actions = [System.Collections.Generic.List[object]]::new(); $rows = [System.Collections.Generic.List[object]]::new()
        $varSummary = if ($override.Contains('variables')) { Get-SetupEnvironmentValueSourceVariablesSummary -Source ([pscustomobject]@{ Variables = (Get-SetupEffectiveEnvironmentValueSource -Sources @{ variables = $override['variables'] } -EnvironmentName $EnvironmentName).Variables }) } else { 'Using default' }
        $secSummary = if ($override.Contains('secrets')) { Get-SetupEnvironmentValueSourceSecretsSummary -Source ([pscustomobject]@{ Secrets = (Get-SetupEffectiveEnvironmentValueSource -Sources @{ secrets = $override['secrets'] } -EnvironmentName $EnvironmentName).Secrets }) } else { 'Using default' }
        $items.Add("Variables source: $varSummary"); $actions.Add([pscustomobject]@{ Kind = 'Variables' }); $rows.Add([pscustomobject]@{ Cells = @('Variables source', $varSummary) })
        $items.Add("Secrets source: $secSummary"); $actions.Add([pscustomobject]@{ Kind = 'Secrets' }); $rows.Add([pscustomobject]@{ Cells = @('Secrets source', $secSummary) })
        $actionStart = $items.Count
        $items.Add('Clear environment override'); $actions.Add([pscustomobject]@{ Kind = 'Clear' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections = @(
            [pscustomobject]@{ Title = "Override for '$EnvironmentName'"; StartIndex = 0; ItemCount = $rows.Count; IsAction = $false; Layout = 'Form'; Columns = @('Setting', 'Value'); Rows = @($rows.ToArray()) }
            [pscustomobject]@{ Title = 'Actions'; StartIndex = $actionStart; ItemCount = 2; IsAction = $true }
        )
        $selection = Select-FromMenu `
            -Title "Environment value source override for '$EnvironmentName'" `
            -Items $items.ToArray() `
            -MenuSections $sections `
            -PromptGuidanceLines @('Override only the source you need. Unset values inherit the global default.') `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) { return $InitialOverride }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'Clear' { return [ordered]@{} }
            'Done' {
                if (-not $override.Contains('variables')) { $override.Remove('variables') }
                if (-not $override.Contains('secrets')) { $override.Remove('secrets') }
                return $override
            }
            'Variables' {
                $initialBlock = if ($override.Contains('variables')) { $override['variables'] } else { $null }
                $edit = Invoke-SetupEnvironmentVariablesSourceEditor -InitialBlock $initialBlock -EnvironmentName $EnvironmentName -DefaultBranch $DefaultBranch -AllowUseDefault -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if (-not $edit.Cancelled) {
                    if ($null -eq $edit.Block) { if ($override.Contains('variables')) { $override.Remove('variables') } }
                    else { $override['variables'] = $edit.Block }
                }
            }
            'Secrets' {
                $initialBlock = if ($override.Contains('secrets')) { $override['secrets'] } else { $null }
                $edit = Invoke-SetupEnvironmentSecretsSourceEditor -InitialBlock $initialBlock -EnvironmentName $EnvironmentName -SecretVariableNames $SecretVariableNames -AllowUseDefault -TenantId $TenantId -KeyVaultNameProvider $KeyVaultNameProvider -KeyVaultSecretNameProvider $KeyVaultSecretNameProvider -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if (-not $edit.Cancelled) {
                    if ($null -eq $edit.Block) { if ($override.Contains('secrets')) { $override.Remove('secrets') } }
                    else { $override['secrets'] = $edit.Block }
                }
            }
        }
    }
}

function Invoke-SetupEnvironmentValueSourceEditor {
    <#
    .SYNOPSIS
        Edits global and per-environment variable and secret sources for guided setup.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$InitialSources,
        [Parameter()][AllowEmptyCollection()][string[]]$EnvironmentNames = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$SecretVariableNames = @(),
        [Parameter()][string]$TenantId = '',
        [Parameter()][AllowNull()][object]$InitialEditTarget,
        [Parameter()][string]$DefaultBranch = 'main',
        [Parameter()][scriptblock]$KeyVaultNameProvider,
        [Parameter()][scriptblock]$KeyVaultSecretNameProvider,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/environment-value-sources.md',
        [Parameter()][string]$HelpRef
    )

    $sources = if ($null -ne $InitialSources) { Copy-SetupDataValue -Value $InitialSources } else { [ordered]@{} }
    if ($sources -isnot [System.Collections.IDictionary]) { $sources = [ordered]@{} }
    if ($null -ne $InitialEditTarget) {
        $kind = [string](Get-OptionalObjectPropertyValue -InputObject $InitialEditTarget -PropertyName 'Kind')
        $targetEnvironment = [string](Get-OptionalObjectPropertyValue -InputObject $InitialEditTarget -PropertyName 'EnvironmentName')
        if ($kind -eq 'VariablesSource') {
            $initialBlock = if ($sources.Contains('variables')) { $sources['variables'] } else { $null }
            $edit = Invoke-SetupEnvironmentVariablesSourceEditor -InitialBlock $initialBlock -EnvironmentName $(if ([string]::IsNullOrWhiteSpace($targetEnvironment)) { 'TEST' } else { $targetEnvironment }) -DefaultBranch $DefaultBranch -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
            if (-not $edit.Cancelled -and $null -ne $edit.Block) { $sources['variables'] = $edit.Block }
            return $sources
        }
        if ($kind -eq 'SecretsSource') {
            $initialBlock = if ($sources.Contains('secrets')) { $sources['secrets'] } else { $null }
            $edit = Invoke-SetupEnvironmentSecretsSourceEditor -InitialBlock $initialBlock -EnvironmentName $(if ([string]::IsNullOrWhiteSpace($targetEnvironment)) { 'TEST' } else { $targetEnvironment }) -SecretVariableNames $SecretVariableNames -TenantId $TenantId -KeyVaultNameProvider $KeyVaultNameProvider -KeyVaultSecretNameProvider $KeyVaultSecretNameProvider -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
            if (-not $edit.Cancelled -and $null -ne $edit.Block) { $sources['secrets'] = $edit.Block }
            return $sources
        }
        if ($kind -eq 'KeyVaultMappings') {
            $effective = Get-SetupEffectiveEnvironmentValueSource -Sources $sources -EnvironmentName $(if ([string]::IsNullOrWhiteSpace($targetEnvironment)) { 'TEST' } else { $targetEnvironment })
            $existing = if ($sources.Contains('secrets') -and $sources['secrets'] -is [System.Collections.IDictionary] -and $sources['secrets'].Contains('keyVault') -and $sources['secrets']['keyVault'] -is [System.Collections.IDictionary] -and $sources['secrets']['keyVault'].Contains('secrets') -and $sources['secrets']['keyVault']['secrets'] -is [System.Collections.IDictionary]) { $sources['secrets']['keyVault']['secrets'] } else { [ordered]@{} }
            $updated = Invoke-SetupEnvironmentKeyVaultMappingsEditor -InitialMappings $existing -SecretVariableNames $SecretVariableNames -VaultNameTemplate $effective.Secrets.KeyVault.NameTemplate -ConventionTemplate $effective.Secrets.KeyVault.Convention.Template -EnvironmentName $(if ([string]::IsNullOrWhiteSpace($targetEnvironment)) { 'TEST' } else { $targetEnvironment }) -TenantId $TenantId -KeyVaultSecretNameProvider $KeyVaultSecretNameProvider -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
            if ($sources.Contains('secrets') -and $sources['secrets'] -is [System.Collections.IDictionary]) {
                if (-not $sources['secrets'].Contains('keyVault') -or $sources['secrets']['keyVault'] -isnot [System.Collections.IDictionary]) { $sources['secrets']['keyVault'] = [ordered]@{} }
                $sources['secrets']['keyVault']['secrets'] = $updated
            }
            return $sources
        }
    }

    while ($true) {
        $effective = Get-SetupEffectiveEnvironmentValueSource -Sources $sources -EnvironmentName 'TEST'
        $items = [System.Collections.Generic.List[string]]::new(); $actions = [System.Collections.Generic.List[object]]::new(); $rows = [System.Collections.Generic.List[object]]::new()
        $varSummary = Get-SetupEnvironmentValueSourceVariablesSummary -Source $effective
        $secSummary = Get-SetupEnvironmentValueSourceSecretsSummary -Source $effective
        $items.Add("Default variables: $varSummary"); $actions.Add([pscustomobject]@{ Kind = 'Variables' }); $rows.Add([pscustomobject]@{ Cells = @('Default variables', $varSummary) })
        $items.Add("Default secrets: $secSummary"); $actions.Add([pscustomobject]@{ Kind = 'Secrets' }); $rows.Add([pscustomobject]@{ Cells = @('Default secrets', $secSummary) })
        $defaultRowCount = 2
        $envRowsStart = $items.Count
        $overrideNames = @(if ($sources.Contains('environments') -and $sources['environments'] -is [System.Collections.IDictionary]) { $sources['environments'].Keys | Sort-Object } else { @() })
        foreach ($envName in $overrideNames) {
            $envEffective = Get-SetupEffectiveEnvironmentValueSource -Sources $sources -EnvironmentName ([string]$envName)
            $envVar = Get-SetupEnvironmentValueSourceVariablesSummary -Source $envEffective
            $envSec = Get-SetupEnvironmentValueSourceSecretsSummary -Source $envEffective
            $items.Add("$envName`: variables=$envVar; secrets=$envSec"); $actions.Add([pscustomobject]@{ Kind = 'Environment'; EnvironmentName = [string]$envName }); $rows.Add([pscustomobject]@{ Cells = @([string]$envName, $envVar, $envSec); Actions = @([pscustomobject]@{ Name = 'Remove' }) })
        }
        $actionStart = $items.Count
        $items.Add('Add environment override'); $actions.Add([pscustomobject]@{ Kind = 'AddEnvironment' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections = @(
            [pscustomobject]@{ Title = 'Default storage'; StartIndex = 0; ItemCount = $defaultRowCount; IsAction = $false; Layout = 'Form'; Columns = @('Setting', 'Value'); Rows = @($rows.GetRange(0, $defaultRowCount).ToArray()) }
        )
        if ($overrideNames.Count -gt 0) {
            $sections += [pscustomobject]@{ Title = 'Environment overrides'; StartIndex = $envRowsStart; ItemCount = $overrideNames.Count; IsAction = $false; Columns = @('Environment', 'Variables', 'Secrets'); Rows = @($rows.GetRange($defaultRowCount, $overrideNames.Count).ToArray()) }
        }
        $sections += [pscustomobject]@{ Title = 'Actions'; StartIndex = $actionStart; ItemCount = 2; IsAction = $true }
        $selection = Select-FromMenu `
            -Title 'Environment variables and secrets storage' `
            -Items $items.ToArray() `
            -MenuSections $sections `
            -PromptGuidanceLines @(
                'Recommended default: variables and secrets stay securely stored in Azure DevOps variable groups or GitHub environments and secrets.',
                'Variables and secrets can be configured separately: repository JSON file for non-sensitive variables and Azure Key Vault for secrets.',
                'Per-environment overrides replace the selected default only for that environment.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent
        if ($null -eq $selection) { return $sources }
        $rowAction = if (Get-Command Get-SetupMenuRowAction -ErrorAction SilentlyContinue) { Get-SetupMenuRowAction -Selection $selection } else { $null }
        if ($null -ne $rowAction) {
            $action = $actions[$rowAction.Index]
            if ($action.Kind -eq 'Environment' -and $rowAction.Action -eq 'Remove') {
                if (Read-YesNo -Prompt "Remove the environment override for '$($action.EnvironmentName)'?" -DefaultNo) {
                    $sources['environments'].Remove([string]$action.EnvironmentName)
                    if ($sources['environments'].Count -eq 0) { $sources.Remove('environments') }
                }
                continue
            }
        }
        $action = $actions[[int]$selection]
        switch ($action.Kind) {
            'Variables' {
                $initialBlock = if ($sources.Contains('variables')) { $sources['variables'] } else { $null }
                $edit = Invoke-SetupEnvironmentVariablesSourceEditor -InitialBlock $initialBlock -EnvironmentName 'TEST' -DefaultBranch $DefaultBranch -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if (-not $edit.Cancelled -and $null -ne $edit.Block) { $sources['variables'] = $edit.Block }
            }
            'Secrets' {
                $initialBlock = if ($sources.Contains('secrets')) { $sources['secrets'] } else { $null }
                $edit = Invoke-SetupEnvironmentSecretsSourceEditor -InitialBlock $initialBlock -EnvironmentName 'TEST' -SecretVariableNames $SecretVariableNames -TenantId $TenantId -KeyVaultNameProvider $KeyVaultNameProvider -KeyVaultSecretNameProvider $KeyVaultSecretNameProvider -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if (-not $edit.Cancelled -and $null -ne $edit.Block) { $sources['secrets'] = $edit.Block }
            }
            'Environment' {
                if (-not $sources.Contains('environments') -or $sources['environments'] -isnot [System.Collections.IDictionary]) { $sources['environments'] = [ordered]@{} }
                $initialOverride = if ($sources['environments'].Contains($action.EnvironmentName)) { $sources['environments'][$action.EnvironmentName] } else { $null }
                $updated = Invoke-SetupEnvironmentOverrideEditor -EnvironmentName ([string]$action.EnvironmentName) -InitialOverride $initialOverride -SecretVariableNames $SecretVariableNames -DefaultBranch $DefaultBranch -TenantId $TenantId -KeyVaultNameProvider $KeyVaultNameProvider -KeyVaultSecretNameProvider $KeyVaultSecretNameProvider -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -eq $updated -or $updated.Count -eq 0) { $sources['environments'].Remove([string]$action.EnvironmentName); if ($sources['environments'].Count -eq 0) { $sources.Remove('environments') } }
                else { $sources['environments'][[string]$action.EnvironmentName] = $updated }
            }
            'AddEnvironment' {
                $candidates = @(@($EnvironmentNames) + @('Enter another environment name') | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
                $selection = Select-FromMenu -Title 'Which environment gets an override?' -Items $candidates -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -eq $selection) { continue }
                $envName = if ($selection -eq $candidates.Count - 1) {
                    $entered = Read-TextWithDefault -Prompt 'Environment name' -DefaultValue '' -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                    if ($null -ne $entered) { ([string]$entered).Trim() } else { '' }
                }
                else { [string]$candidates[$selection] }
                if ([string]::IsNullOrWhiteSpace($envName)) { continue }
                $existingOverride = if ($sources.Contains('environments') -and $sources['environments'].Contains($envName)) { $sources['environments'][$envName] } else { @{} }
                $updated = Invoke-SetupEnvironmentOverrideEditor -EnvironmentName $envName -InitialOverride $existingOverride -SecretVariableNames $SecretVariableNames -DefaultBranch $DefaultBranch -TenantId $TenantId -KeyVaultNameProvider $KeyVaultNameProvider -KeyVaultSecretNameProvider $KeyVaultSecretNameProvider -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -eq $updated -or $updated.Count -eq 0) { continue }
                if (-not $sources.Contains('environments') -or $sources['environments'] -isnot [System.Collections.IDictionary]) { $sources['environments'] = [ordered]@{} }
                $sources['environments'][$envName] = $updated
            }
            'Done' {
                Assert-SetupEnvironmentValueSources -Sources $sources
                return $sources
            }
        }
    }
}

function Write-SetupEnvironmentVariablesFiles {
    <#
    .SYNOPSIS
        Writes repository environment variable files for environments using repository mode.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes the repository configuration file selected by setup.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Writes the configured environment variables files as one collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][object[]]$BranchStates = @(),
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Sources,
        [Parameter()][string]$PublishBranch = '',
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $written = [System.Collections.Generic.List[object]]::new()
    $environments = @{}
    foreach ($branchState in @($BranchStates)) {
        foreach ($environment in @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($branchState))) {
            $shortName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
            if ([string]::IsNullOrWhiteSpace($shortName)) { continue }
            if (-not $environments.ContainsKey($shortName)) { $environments[$shortName] = $environment }
        }
    }
    $pathComparer = if ($IsWindows) { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }
    $pathGroups = [System.Collections.Generic.Dictionary[string, object]]::new($pathComparer)
    foreach ($sourceName in @($environments.Keys | Sort-Object)) {
        $effective = Get-SetupEffectiveEnvironmentValueSource -Sources $Sources -EnvironmentName ([string]$sourceName)
        if ($effective.Variables.Mode -ne 'repository' -or $null -eq $effective.Variables.File) { continue }
        $path = $effective.Variables.File.Path
        $groupKey = $path
        if (-not $pathGroups.ContainsKey($groupKey)) { $pathGroups[$groupKey] = [System.Collections.Generic.List[object]]::new() }
        $pathGroups[$groupKey].Add([pscustomobject]@{
                EnvironmentName = [string]$sourceName
                Environment     = $environments[$sourceName]
                File            = $effective.Variables.File
            })
    }
    foreach ($groupKey in @($pathGroups.Keys | Sort-Object)) {
        $groupEntries = @($pathGroups[$groupKey])
        $shared = $groupEntries.Count -gt 1
        $activeEntries = [System.Collections.Generic.List[object]]::new()
        foreach ($entry in $groupEntries) {
            $file = $entry.File
            $path = [string]$file.Path
            if ([string]::IsNullOrWhiteSpace($file.Branch)) {
                $diagnosticConfiguration = [ordered]@{
                    environmentValueSources = $Sources
                    warningSuppressions     = @($Suppressions)
                }
                $branchFindings = @(Get-AlmConfigurationDiagnostic -Configuration $diagnosticConfiguration -RepositoryRoot '.' -Facts @{ ApplicationConfiguration = $diagnosticConfiguration } |
                        Where-Object { $_.Code -eq 'ALM-030' })
                $branchFinding = @($branchFindings | Where-Object { [string]$_.ComponentName -ieq [string]$entry.EnvironmentName } | Select-Object -First 1)
                if ($branchFinding.Count -eq 0) {
                    $branchFinding = @($branchFindings | Where-Object { [string]$_.ComponentName -eq 'variables' } | Select-Object -First 1)
                }
                foreach ($finding in $branchFinding) { Write-Warning "[$($finding.Code)] $([string]$finding.Message)" }
            }
            if (-not [string]::IsNullOrWhiteSpace($file.Branch) -and -not [string]::IsNullOrWhiteSpace($PublishBranch) -and $file.Branch -ine $PublishBranch) {
                $diagnosticConfiguration = [ordered]@{ warningSuppressions = @($Suppressions) }
                $facts = @{
                    EnvironmentValuePublicationBranchState = @(
                        @{
                            Path            = $path
                            EnvironmentName = [string]$entry.EnvironmentName
                            Branch          = [string]$file.Branch
                            PublishBranch   = $PublishBranch
                        }
                    )
                }
                $findings = @(Get-AlmConfigurationDiagnostic -Configuration $diagnosticConfiguration -RepositoryRoot '.' -Facts $facts |
                        Where-Object { $_.Code -eq 'ALM-031' })
                foreach ($finding in $findings) { Write-Warning "[$($finding.Code)] $([string]$finding.Message)" }
                continue
            }
            $activeEntries.Add($entry)
        }
        if ($activeEntries.Count -eq 0) { continue }

        $path = [string]$activeEntries[0].File.Path
        $fullPath = Join-Path $RepositoryRoot ($path -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        $values = [ordered]@{}
        if (Test-Path -LiteralPath $fullPath -PathType Leaf) {
            try {
                $existingContent = [System.IO.File]::ReadAllText($fullPath)
                if (-not [string]::IsNullOrWhiteSpace($existingContent)) {
                    $parsed = $existingContent | ConvertFrom-Json -AsHashtable -ErrorAction Stop
                    if (-not $existingContent.Trim().TrimStart([char]0xFEFF).StartsWith('{') -or $parsed -isnot [System.Collections.IDictionary]) { throw 'The file content must be a JSON object.' }
                    foreach ($key in @($parsed.Keys | Sort-Object)) {
                        $keyText = [string]$key
                        if ($keyText -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { throw "Variable name '$keyText' is invalid." }
                        $value = $parsed[$key]
                        if ($null -eq $value -or $value -is [System.Collections.IDictionary] -or ($value -is [System.Collections.IEnumerable] -and $value -isnot [string])) {
                            throw "Variable '$keyText' must be a string, number, or boolean."
                        }
                        $values[$keyText] = [string]$value
                    }
                }
            }
            catch { throw "Existing environment variables file '$path' is not valid JSON: $($_.Exception.Message)" }
        }
        foreach ($entry in @($activeEntries | Sort-Object { $_.EnvironmentName })) {
            $prefix = Get-SetupEnvironmentVariablePrefix -EnvironmentName $entry.EnvironmentName
            $runtimeValues = Get-OptionalObjectPropertyValue -InputObject $entry.Environment -PropertyName 'DataverseRuntimeValues'
            if ($runtimeValues -isnot [System.Collections.IDictionary]) { continue }
            foreach ($runtimeName in @($runtimeValues.Keys | Sort-Object)) {
                $state = $runtimeValues[$runtimeName]
                $isSensitive = [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsSensitive')
                $isConfigured = [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsConfigured')
                $runtimeNameText = [string]$runtimeName
                $prefixedKey = if (-not [string]::IsNullOrWhiteSpace($prefix.Underscore)) { "$($prefix.Underscore)$runtimeNameText" } else { $runtimeNameText }
                $unprefixedKey = $runtimeNameText
                $key = if ($shared) { $prefixedKey } else { $unprefixedKey }
                $staleKey = if ($key -ieq $prefixedKey -and $key -ine $unprefixedKey) { $unprefixedKey } elseif ($key -ieq $unprefixedKey -and $key -ine $prefixedKey) { $prefixedKey } else { $null }
                if ($isSensitive -or -not $isConfigured) {
                    if ($values.Contains($key)) { $values.Remove($key) }
                    if ($values.Contains($prefixedKey)) { $values.Remove($prefixedKey) }
                    if ($values.Contains($unprefixedKey)) { $values.Remove($unprefixedKey) }
                    continue
                }
                $value = Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'Value'
                if ($null -eq $value) {
                    if ($values.Contains($key)) { $values.Remove($key) }
                    if ($values.Contains($prefixedKey)) { $values.Remove($prefixedKey) }
                    if ($values.Contains($unprefixedKey)) { $values.Remove($unprefixedKey) }
                    continue
                }
                if ($null -ne $staleKey -and $values.Contains($staleKey)) { $values.Remove($staleKey) }
                $values[$key] = [string]$value
            }
        }
        $directory = Split-Path -Parent $fullPath
        if (-not (Test-Path -LiteralPath $directory -PathType Container)) { New-Item -ItemType Directory -Path $directory -Force | Out-Null }
        $content = ($values | ConvertTo-Json -Depth 5) + [Environment]::NewLine
        $original = if (Test-Path -LiteralPath $fullPath -PathType Leaf) { [System.IO.File]::ReadAllText($fullPath) } else { $null }
        if ($original -cne $content) { [System.IO.File]::WriteAllText($fullPath, $content) }
        foreach ($entry in $activeEntries) {
            $written.Add([pscustomobject]@{ EnvironmentName = [string]$entry.EnvironmentName; Path = $path; Shared = $shared })
        }
    }
    return @($written.ToArray())
}

function Set-SetupKeyVaultSecret {
    <#
    .SYNOPSIS
        Writes one secret value to Azure Key Vault for setup.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][string]$VaultName,
        [Parameter(Mandatory)][string]$SecretName,
        [Parameter(Mandatory)][string]$Value,
        [Parameter()][string]$TenantId = '',
        [Parameter()][scriptblock]$TokenCallback
    )

    if (-not $PSCmdlet.ShouldProcess("$VaultName/$SecretName", 'Set Azure Key Vault secret')) { return }
    $cloud = Get-SetupCloudConfiguration
    $dnsSuffix = if ($cloud.PSObject.Properties['KeyVaultDnsSuffix'] -and -not [string]::IsNullOrWhiteSpace([string]$cloud.KeyVaultDnsSuffix)) { [string]$cloud.KeyVaultDnsSuffix } else { 'vault.azure.net' }
    $vaultResourceUrl = "https://$VaultName.$dnsSuffix"
    $keyVaultResourceUrl = "https://$dnsSuffix"
    if ($null -eq $TokenCallback) { $token = Get-SetupAccessToken -ResourceUrl $keyVaultResourceUrl -TenantId $TenantId } else { $token = [string](& $TokenCallback $keyVaultResourceUrl) }
    if ([string]::IsNullOrWhiteSpace($token)) { throw "Could not acquire an access token for Azure Key Vault '$VaultName'." }
    $body = @{ value = $Value; contentType = 'text/plain' } | ConvertTo-Json -Compress
    try {
        Invoke-RestMethod -Uri "$vaultResourceUrl/secrets/$SecretName`?api-version=7.4" -Method Put -Headers @{ Authorization = "Bearer $token" } -ContentType 'application/json' -Body $body -ErrorAction Stop | Out-Null
    }
    catch { throw "Could not write secret '$SecretName' to Azure Key Vault '$VaultName': $($_.Exception.Message)" }
}

function Get-SetupEnvironmentKeyVaultDisabledRuntimeName {
    <#
    .SYNOPSIS
        Returns runtime variable names explicitly disabled from Key Vault loading.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter()][AllowNull()][object]$KeyVault)

    if ($null -eq $KeyVault) { return [string[]]@() }
    $secrets = Get-OptionalObjectPropertyValue -InputObject $KeyVault -PropertyName 'Secrets'
    if ($secrets -isnot [System.Collections.IDictionary]) { return [string[]]@() }
    return [string[]]@(
        foreach ($runtimeName in @($secrets.Keys)) {
            if ($secrets[$runtimeName] -is [bool] -and $secrets[$runtimeName] -eq $false) { [string]$runtimeName }
        }
    )
}

function Set-SetupEnvironmentKeyVaultSecrets {
    <#
    .SYNOPSIS
        Writes setup-managed sensitive runtime values for one environment to Key Vault.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Writes the configured collection of Key Vault secrets for one environment.')]
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][object]$KeyVault,
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.IDictionary]$Secrets,
        [Parameter()][AllowEmptyString()][string]$EnvironmentName = '',
        [Parameter()][string]$TenantId = '',
        [Parameter()][scriptblock]$TokenCallback
    )

    if ($null -eq $KeyVault) { return }
    foreach ($runtimeName in @($Secrets.Keys | Sort-Object)) {
        $runtimeNameText = [string]$runtimeName
        $secretName = $null
        if ($KeyVault.Secrets -is [System.Collections.IDictionary]) {
            $existing = @($KeyVault.Secrets.Keys | Where-Object { [string]$_ -ieq $runtimeNameText } | Select-Object -First 1)
            if ($existing.Count -gt 0) {
                $mapped = $KeyVault.Secrets[$existing[0]]
                if ($mapped -is [bool] -and $mapped -eq $false) { continue }
                if ($mapped -is [string] -and -not [string]::IsNullOrWhiteSpace($mapped)) {
                    $secretName = Expand-SetupEnvironmentValueTemplate -Template $mapped -EnvironmentName $EnvironmentName -RuntimeName $runtimeNameText
                }
            }
        }
        if ([string]::IsNullOrWhiteSpace($secretName)) {
            $convention = Get-OptionalObjectPropertyValue -InputObject $KeyVault -PropertyName 'Convention'
            $conventionEnabled = if ($null -eq $convention) { $true } else { [bool](Get-OptionalObjectPropertyValue -InputObject $convention -PropertyName 'Enabled') }
            if (-not $conventionEnabled) {
                throw "Key Vault convention is disabled for '$EnvironmentName'; add an explicit secret mapping for runtime variable '$runtimeNameText'."
            }
            $template = if ($null -ne $convention) { [string](Get-OptionalObjectPropertyValue -InputObject $convention -PropertyName 'Template') } else { '' }
            $secretName = if ([string]::IsNullOrWhiteSpace($template)) { Get-SetupKeyVaultSecretNameForVariable -RuntimeName $runtimeNameText -EnvironmentName $EnvironmentName } else { Expand-SetupEnvironmentValueTemplate -Template $template -EnvironmentName $EnvironmentName -RuntimeName $runtimeNameText }
        }
        if ($secretName -notmatch '^[A-Za-z0-9-]{1,127}$') { throw "Key Vault secret name '$secretName' for runtime variable '$runtimeNameText' is invalid." }
        Set-SetupKeyVaultSecret -VaultName $KeyVault.Name -SecretName $secretName -Value ([string]$Secrets[$runtimeName]) -TenantId $TenantId -TokenCallback $TokenCallback -Confirm:$false
    }
}
