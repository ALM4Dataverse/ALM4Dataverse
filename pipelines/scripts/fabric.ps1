<#
.SYNOPSIS
    Validates and deploys workspace-scoped Microsoft Fabric and Power BI items.

.DESCRIPTION
    Configured Fabric workspaces are source-controlled item folders in the
    Git-exported format used by Microsoft Fabric Git integration (for example
    Sales.SemanticModel and Sales.Report) plus an optional parameter.yml.
    BUILD packages each configured workspace folder into the artifact. DEPLOY
    generates a fabric-cicd configuration file from alm-config.psd1, resolves
    the target workspace ID from a provider environment variable and invokes
    the pinned Fabric CLI (fab deploy) authenticated as the existing pipeline
    identity.

    Target workspace IDs and values referenced by parameter.yml with $ENV:NAME
    belong in the provider environment configuration, not in alm-config.psd1.
    Fabric deployment moves item definitions, not lakehouse, warehouse or SQL
    data; connections, shortcuts and permissions remain separate concerns.
#>

. (Join-Path $PSScriptRoot 'rest.ps1')

function Resolve-AlmFabricCliVersion {
    <#
    .SYNOPSIS
        Validates the pinned Fabric CLI package selector.
    .DESCRIPTION
        Accepts an exact three-part semantic version, an empty string for the
        latest stable release, or 'prerelease'. Exact pins are recommended so
        artifacts remain reproducible.
    .OUTPUTS
        System.String Normalized selector.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Value)

    $trimmed = if ($null -eq $Value) { '' } else { $Value.Trim() }
    if ($trimmed -eq '' -or $trimmed -eq 'prerelease') {
        return $trimmed
    }
    if ($trimmed -match '^\d+\.\d+\.\d+(?:-[0-9A-Za-z][0-9A-Za-z.-]*)?$') {
        return $trimmed
    }
    throw "fabricCliVersion '$Value' is invalid. Use '', 'prerelease', or an exact version such as '1.9.0'."
}

function Get-AlmFabricCliPackageVersion {
    <#
    .SYNOPSIS
        Reads the installed ms-fabric-cli package version from a Python environment.
    .DESCRIPTION
        Runs the virtual environment's Python in isolated mode so site-packages
        cannot be influenced by the caller's environment. Returns an empty string
        when the package metadata cannot be read.
    .OUTPUTS
        System.String Installed package version, or empty when unavailable.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Python)

    try {
        $output = @(& $Python -I -c "import importlib.metadata as m; print(m.version('ms-fabric-cli'))" 2>$null)
        if ($LASTEXITCODE -ne 0 -or $output.Count -eq 0) { return '' }
        return ([string]$output[-1]).Trim()
    }
    catch {
        return ''
    }
}

function Get-AlmFabricCliInstalledVersion {
    <#
    .SYNOPSIS
        Resolves the concrete installed Fabric CLI package version for a selector.
    .DESCRIPTION
        Maps the configured selector to the same cache directory used by
        installdependencies.ps1 (empty selector uses 'latest', prerelease uses
        'prerelease', exact versions use the version) and reads the installed
        package version from its isolated Python environment. BUILD records this
        concrete version in scriptDependencies.lock.json so floating selectors
        resolve reproducibly during deployment.
    .OUTPUTS
        System.String Installed package version, or empty when the environment is absent.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][AllowEmptyString()][string]$Selector)

    $versionSelector = Resolve-AlmFabricCliVersion -Value $Selector
    $cacheKey = if ([string]::IsNullOrWhiteSpace($versionSelector)) { 'latest' } else { $versionSelector }
    $directory = Join-Path $HOME ".alm4dataverse/tools/fabric-cli/$cacheKey"
    $venvPython = Join-Path $directory $(if ($IsWindows) { 'Scripts/python.exe' } else { 'bin/python' })
    if (-not (Test-Path -LiteralPath $venvPython -PathType Leaf)) { return '' }
    return Get-AlmFabricCliPackageVersion -Python $venvPython
}

function Test-AlmFabricEnvironmentNameReserved {
    <#
    .SYNOPSIS
        Reports whether an environment variable name is reserved for pipeline control.
    .DESCRIPTION
        Mirrors Test-AlmEnvironmentValueNameIsReserved in environment-values.ps1 so
        Fabric workspace and parameter variables cannot overwrite pipeline
        authentication, tool discovery or control variables.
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

function Get-AlmFabricConfiguration {
    <#
    .SYNOPSIS
        Reads and validates configured Fabric workspaces.
    .DESCRIPTION
        Supports fabric.workspaces entries with a unique name, a repository-relative
        path, the name of an environment variable containing the target workspace
        GUID, optional itemTypes, an optional parameter.yml path relative to the
        workspace folder, and unpublish (default false). When -RequireWorkspaceIds is
        set, each environment variable must contain a non-empty workspace GUID.
        -RequirePaths requires the workspace folder and any configured parameter file
        to exist and requires at least one item folder matching the configured types.
    .OUTPUTS
        Workspace configuration objects with Name, Path, FullPath,
        WorkspaceIdEnvironmentVariable, WorkspaceId, ItemTypes, ParameterFile,
        ParameterFilePath and Unpublish.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter()][string]$BaseDirectory = '.',
        [Parameter()][switch]$RequirePaths,
        [Parameter()][switch]$RequireWorkspaceIds,
        [Parameter()][switch]$RequireParameterFiles
    )

    if (-not $Config.Contains('fabric') -or $null -eq $Config['fabric']) {
        return @()
    }
    $fabric = $Config['fabric']
    if ($fabric -isnot [System.Collections.IDictionary]) {
        throw 'fabric must be a hashtable.'
    }
    if (-not $fabric.Contains('workspaces') -or $null -eq $fabric['workspaces']) {
        return @()
    }
    $configured = $fabric['workspaces']
    if ($configured -is [string] -or $configured -is [System.Collections.IDictionary] -or $configured -isnot [System.Collections.IEnumerable]) {
        throw 'fabric.workspaces must be an array of workspace hashtables.'
    }

    $baseFull = [System.IO.Path]::GetFullPath($BaseDirectory)
    $names = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $pathComparer = if ($IsWindows) { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }
    $pathComparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
    $paths = [System.Collections.Generic.HashSet[string]]::new($pathComparer)
    $result = [System.Collections.Generic.List[object]]::new()
    $index = 0
    foreach ($workspace in @($configured)) {
        $index++
        if ($workspace -isnot [System.Collections.IDictionary]) {
            throw "fabric.workspaces[$index] must be a hashtable."
        }
        $name = [string]$workspace['name']
        if ([string]::IsNullOrWhiteSpace($name) -or $name -in @('.', '..') -or $name -match '[\\/:*?"<>|]') {
            throw "fabric.workspaces[$index] must have a unique, safe label in name."
        }
        if (-not $names.Add($name)) {
            throw "fabric.workspaces[$index] has duplicate name '$name'."
        }

        $path = ([string]$workspace['path']) -replace '\\', '/'
        if ([string]::IsNullOrWhiteSpace($path) -or [System.IO.Path]::IsPathRooted($path)) {
            throw "Fabric workspace '$name' path must be a non-empty repository-relative path."
        }
        $fullPath = [System.IO.Path]::GetFullPath((Join-Path $baseFull $path))
        $relativePath = [System.IO.Path]::GetRelativePath($baseFull, $fullPath)
        if ([System.IO.Path]::IsPathRooted($relativePath) -or
            $relativePath -eq '..' -or
            $relativePath.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal)) {
            throw "Fabric workspace '$name' path must remain inside the repository."
        }
        $normalizedFull = [System.IO.Path]::TrimEndingDirectorySeparator($fullPath)
        if ($paths.Contains($normalizedFull)) {
            throw "Fabric workspace '$name' shares path '$path' with another workspace."
        }
        foreach ($existingPath in $paths) {
            if ($normalizedFull.StartsWith("$existingPath$([System.IO.Path]::DirectorySeparatorChar)", $pathComparison) -or
                $existingPath.StartsWith("$normalizedFull$([System.IO.Path]::DirectorySeparatorChar)", $pathComparison)) {
                throw "Fabric workspace '$name' path '$path' overlaps another configured workspace path."
            }
        }
        $null = $paths.Add($normalizedFull)

        $variable = [string]$workspace['workspaceIdEnvironmentVariable']
        if ($variable -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
            throw "Fabric workspace '$name' must set workspaceIdEnvironmentVariable to a valid process environment variable name."
        }
        if (Test-AlmFabricEnvironmentNameReserved -Name $variable) {
            throw "Fabric workspace '$name' workspaceIdEnvironmentVariable '$variable' is reserved for pipeline credentials or control."
        }

        $itemTypes = @()
        if ($workspace.Contains('itemTypes') -and $null -ne $workspace['itemTypes']) {
            $rawTypes = $workspace['itemTypes']
            if ($rawTypes -is [string] -or $rawTypes -is [System.Collections.IDictionary] -or $rawTypes -isnot [System.Collections.IEnumerable]) {
                throw "Fabric workspace '$name' itemTypes must be an array of Fabric item type names."
            }
            $seenTypes = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            $typeList = [System.Collections.Generic.List[string]]::new()
            foreach ($rawType in @($rawTypes)) {
                if ($rawType -isnot [string] -or [string]::IsNullOrWhiteSpace($rawType)) {
                    throw "Fabric workspace '$name' itemTypes entries must be non-empty strings."
                }
                $typeName = $rawType.Trim()
                if ($typeName -notmatch '^[A-Za-z][A-Za-z0-9]*$') {
                    throw "Fabric workspace '$name' item type '$rawType' is invalid. Use the Fabric item type name, for example SemanticModel or Report."
                }
                if ($seenTypes.Add($typeName)) {
                    $typeList.Add($typeName)
                }
            }
            if ($typeList.Count -eq 0) {
                throw "Fabric workspace '$name' itemTypes must not be empty when specified."
            }
            $itemTypes = @($typeList.ToArray())
        }

        $parameterFile = ''
        $parameterFilePath = ''
        $configuredParameterFile = if ($workspace.Contains('parameterFile') -and $null -ne $workspace['parameterFile']) { ([string]$workspace['parameterFile']) -replace '\\', '/' } else { '' }
        if (-not [string]::IsNullOrWhiteSpace($configuredParameterFile)) {
            $parameterFile = $configuredParameterFile.Trim()
            if ([System.IO.Path]::IsPathRooted($parameterFile)) {
                throw "Fabric workspace '$name' parameterFile must be a non-empty path relative to the workspace folder."
            }
            $parameterFilePath = [System.IO.Path]::GetFullPath((Join-Path $fullPath $parameterFile))
            $parameterRelative = [System.IO.Path]::GetRelativePath($fullPath, $parameterFilePath)
            if ([System.IO.Path]::IsPathRooted($parameterRelative) -or
                $parameterRelative -eq '..' -or
                $parameterRelative.StartsWith("..$([System.IO.Path]::DirectorySeparatorChar)", [StringComparison]::Ordinal)) {
                throw "Fabric workspace '$name' parameterFile must remain inside the workspace folder."
            }
            if ($RequirePaths -or $RequireParameterFiles) {
                if (-not (Test-Path -LiteralPath $parameterFilePath -PathType Leaf)) {
                    throw "Fabric workspace '$name' parameterFile was not found: $parameterFilePath"
                }
            }
            if (Test-Path -LiteralPath $parameterFilePath -PathType Leaf) {
                $parameterContent = Get-Content -LiteralPath $parameterFilePath -Raw -ErrorAction Stop
                foreach ($parameterVariable in @(Get-AlmFabricParameterEnvironmentVariables -Content $parameterContent)) {
                    if (Test-AlmFabricEnvironmentNameReserved -Name $parameterVariable) {
                        throw "Fabric workspace '$name' parameter file references reserved environment variable '$parameterVariable'."
                    }
                }
            }
        }

        $unpublish = $false
        if ($workspace.Contains('unpublish') -and $null -ne $workspace['unpublish']) {
            if ($workspace['unpublish'] -isnot [bool]) {
                throw "Fabric workspace '$name' unpublish must be `$true or `$false."
            }
            $unpublish = [bool]$workspace['unpublish']
        }
        if ($unpublish -and $itemTypes.Count -eq 0) {
            throw "Fabric workspace '$name' must specify itemTypes when unpublish is `$true so deployment cannot remove unrelated workspace items."
        }

        $workspaceId = ''
        if ($RequireWorkspaceIds) {
            $value = [Environment]::GetEnvironmentVariable($variable)
            if ([string]::IsNullOrWhiteSpace($value)) {
                throw "Fabric workspace '$name' requires non-empty environment variable '$variable' containing the target workspace GUID."
            }
            $parsedGuid = [guid]::Empty
            if (-not [guid]::TryParse($value.Trim(), [ref]$parsedGuid)) {
                throw "Fabric workspace '$name' environment variable '$variable' must contain a workspace GUID."
            }
            $workspaceId = $parsedGuid.ToString()
        }

        if ($RequirePaths) {
            if (-not (Test-Path -LiteralPath $fullPath -PathType Container)) {
                throw "Fabric workspace '$name' path was not found: $fullPath"
            }
            $itemFolders = @(Get-ChildItem -LiteralPath $fullPath -Directory -ErrorAction Stop | Where-Object {
                    if ($itemTypes.Count -gt 0) {
                        $folderName = $_.Name
                        @($itemTypes | Where-Object { $folderName -match ('^.+\.' + [regex]::Escape($_) + '$') }).Count -gt 0
                    }
                    else {
                        $_.Name -match '^.+\.[A-Za-z][A-Za-z0-9]*$'
                    }
                })
            if ($itemFolders.Count -eq 0) {
                $typeText = if ($itemTypes.Count -gt 0) { " matching configured item types ($($itemTypes -join ', '))" } else { '' }
                throw "Fabric workspace '$name' contains no <item>.<Type> folders$typeText at '$fullPath'."
            }
        }

        $result.Add([pscustomobject]@{
                Name                           = $name
                Path                           = ($path -replace '\\', '/')
                FullPath                       = $normalizedFull
                WorkspaceIdEnvironmentVariable = $variable
                WorkspaceId                    = $workspaceId
                ItemTypes                      = @($itemTypes)
                ParameterFile                  = ($parameterFile -replace '\\', '/')
                ParameterFilePath              = $parameterFilePath
                Unpublish                      = $unpublish
            })
    }
    return @($result.ToArray())
}

function Assert-AlmFabricPrerequisite {
    <#
    .SYNOPSIS
        Verifies that the pinned Fabric CLI is available in the current process.
    .DESCRIPTION
        INSTALLDEPENDENCIES installs ms-fabric-cli when fabric workspaces are configured.
        A BUILD artifact created before Fabric support, or a local run without the
        dependency install, fails here with a rebuild/install instruction.
    #>
    [CmdletBinding()]
    param()
    $command = Get-Command -Name 'fab' -CommandType Application, ExternalScript -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $command) {
        throw 'Fabric CLI (fab) is required for configured Fabric workspaces. Add a pinned fabricCliVersion to alm-config.psd1 and rebuild the artifact, or run pipelines/scripts/installdependencies.ps1.'
    }
    return $command
}

function Get-AlmFabricParameterEnvironmentVariables {
    <#
    .SYNOPSIS
        Lists environment variable names referenced by a Fabric parameter file.
    .DESCRIPTION
        Finds fabric-cicd $ENV:NAME tokens in the raw parameter.yml content. The
        names are used to validate that provider-supplied values exist before
        deployment and to request them as per-environment setup values.
    .OUTPUTS
        System.String[] Unique environment variable names in first-seen order.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all environment variable names referenced by a parameter file.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter()][AllowEmptyString()][string]$Content = '')

    $names = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($match in [regex]::Matches($Content, '\$ENV:(?<name>[A-Za-z_][A-Za-z0-9_]*)')) {
        $name = $match.Groups['name'].Value
        if ($seen.Add($name)) { $names.Add($name) }
    }
    return [string[]]@($names.ToArray())
}

function Get-AlmFabricActiveParameterEnvironmentVariables {
    <#
    .SYNOPSIS
        Lists parameter.yml environment variable names required for a target environment.
    .DESCRIPTION
        fabric-cicd selects replace_value and connection_id mappings for the target
        environment, or an _ALL_ mapping. This preflight walks YAML mapping
        indentation so missing values in inactive environment entries do not block a
        deployment to another environment. Tokens outside environment mappings stay
        required because fabric-cicd replaces them globally.
    .OUTPUTS
        System.String[] Unique active environment variable names in first-seen order.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all active environment variable names referenced by a parameter file.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter()][AllowEmptyString()][string]$Content = '',
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    $environmentMappingKeys = @('replace_value', 'connection_id')
    $names = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $blockStack = [System.Collections.Generic.List[object]]::new()
    $flowStack = [System.Collections.Generic.List[object]]::new()
    foreach ($line in @($Content -split '\r?\n')) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $blockLineEnvironmentKey = ''
        if ($flowStack.Count -eq 0) {
            if ($line -match '^\s*#') { continue }
            $indent = ([regex]::Match($line, '^\s*')).Length
            $trimmed = $line.Trim()
            $lineIndent = $indent
            if ($trimmed.StartsWith('- ')) {
                $trimmed = $trimmed.Substring(2).TrimStart()
                $lineIndent += 2
            }
            while ($blockStack.Count -gt 0 -and $blockStack[$blockStack.Count - 1].Indent -ge $lineIndent) {
                $blockStack.RemoveAt($blockStack.Count - 1)
            }

            $key = ''
            $hasKey = $false
            if (-not $trimmed.StartsWith('{') -and -not $trimmed.StartsWith('[') -and
                $trimmed -match '^(?<key>"[^"]*"|''[^'']*''|[^:#][^:]*?)\s*:\s*(?<value>.*)$') {
                $hasKey = $true
                $key = $Matches['key'].Trim().Trim('"').Trim("'")
            }
            $parentKey = if ($blockStack.Count -gt 0) { [string]$blockStack[$blockStack.Count - 1].Key } else { '' }
            $isEnvironmentMapping = $hasKey -and ($parentKey -in $environmentMappingKeys)
            if ($isEnvironmentMapping) {
                $blockLineEnvironmentKey = $key
            }
            else {
                for ($blockIndex = $blockStack.Count - 1; $blockIndex -ge 0; $blockIndex--) {
                    if ([bool]$blockStack[$blockIndex].IsEnvironmentMapping) {
                        $blockLineEnvironmentKey = [string]$blockStack[$blockIndex].Key
                        break
                    }
                }
            }
            if ($hasKey) {
                $blockStack.Add([pscustomobject]@{
                        Indent                = $lineIndent
                        Key                   = $key
                        IsEnvironmentMapping  = $isEnvironmentMapping
                    })
            }
        }

        $charIndex = 0
        $quoteCharacter = [char]0
        while ($charIndex -lt $line.Length) {
            $character = $line[$charIndex]
            if ($quoteCharacter -ne [char]0) {
                if ($quoteCharacter -eq [char]'"' -and $character -eq [char]'\') {
                    if ($flowStack.Count -gt 0) {
                        $topFlow = $flowStack[$flowStack.Count - 1]
                        if ($topFlow.Kind -eq 'Map' -and $topFlow.InKey) {
                            $null = $topFlow.KeyBuffer.Append($character)
                            if ($charIndex + 1 -lt $line.Length) { $null = $topFlow.KeyBuffer.Append($line[$charIndex + 1]) }
                        }
                    }
                    $charIndex += 2
                    continue
                }
                if ($quoteCharacter -eq [char]'"' -and $character -eq [char]'"') {
                    $quoteCharacter = [char]0
                    $charIndex++
                    continue
                }
                if ($quoteCharacter -eq [char]"'" -and $character -eq [char]"'") {
                    if ($charIndex + 1 -lt $line.Length -and $line[$charIndex + 1] -eq [char]"'") {
                        if ($flowStack.Count -gt 0) {
                            $topFlow = $flowStack[$flowStack.Count - 1]
                            if ($topFlow.Kind -eq 'Map' -and $topFlow.InKey) { $null = $topFlow.KeyBuffer.Append([char]"'") }
                        }
                        $charIndex += 2
                        continue
                    }
                    $quoteCharacter = [char]0
                    $charIndex++
                    continue
                }
                if ($flowStack.Count -gt 0) {
                    $topFlow = $flowStack[$flowStack.Count - 1]
                    if ($topFlow.Kind -eq 'Map' -and $topFlow.InKey) { $null = $topFlow.KeyBuffer.Append($character) }
                }
            }
            else {
                if ($character -eq [char]'"' -or $character -eq [char]"'") {
                    $quoteCharacter = $character
                    $charIndex++
                    continue
                }
                if ($character -eq [char]'#' -and ($charIndex -eq 0 -or [char]::IsWhiteSpace($line[$charIndex - 1]))) {
                    break
                }
                if ($character -eq [char]'{' -or $character -eq [char]'[') {
                    $parentFlow = if ($flowStack.Count -gt 0) { $flowStack[$flowStack.Count - 1] } else { $null }
                    $inheritedEnvironmentKey = $blockLineEnvironmentKey
                    if ($character -eq [char]'{') {
                        $isEnvironmentMappingCollection = $false
                        if ($null -ne $parentFlow) {
                            if ($parentFlow.Kind -eq 'Map') {
                                if ($parentFlow.IsEnvironmentMapping) {
                                    $inheritedEnvironmentKey = if ($parentFlow.InKey) { '' } else { [string]$parentFlow.CurrentKey }
                                }
                                else {
                                    $inheritedEnvironmentKey = [string]$parentFlow.InheritedEnvironmentKey
                                    if (-not $parentFlow.InKey -and $parentFlow.CurrentKey -in $environmentMappingKeys) {
                                        $isEnvironmentMappingCollection = $true
                                    }
                                }
                            }
                            else {
                                $inheritedEnvironmentKey = [string]$parentFlow.InheritedEnvironmentKey
                            }
                        }
                        elseif ($blockStack.Count -gt 0 -and [string]$blockStack[$blockStack.Count - 1].Key -in $environmentMappingKeys) {
                            $isEnvironmentMappingCollection = $true
                        }
                        $flowStack.Add([pscustomobject]@{
                                Kind                  = 'Map'
                                IsEnvironmentMapping = $isEnvironmentMappingCollection
                                InheritedEnvironmentKey = $inheritedEnvironmentKey
                                InKey                 = $true
                                KeyBuffer             = [System.Text.StringBuilder]::new()
                                CurrentKey            = ''
                            })
                    }
                    else {
                        if ($null -ne $parentFlow) {
                            if ($parentFlow.Kind -eq 'Map') {
                                if ($parentFlow.IsEnvironmentMapping) {
                                    $inheritedEnvironmentKey = if ($parentFlow.InKey) { '' } else { [string]$parentFlow.CurrentKey }
                                }
                                else {
                                    $inheritedEnvironmentKey = [string]$parentFlow.InheritedEnvironmentKey
                                }
                            }
                            else {
                                $inheritedEnvironmentKey = [string]$parentFlow.InheritedEnvironmentKey
                            }
                        }
                        $flowStack.Add([pscustomobject]@{
                                Kind                  = 'Seq'
                                InheritedEnvironmentKey = $inheritedEnvironmentKey
                            })
                    }
                    $charIndex++
                    continue
                }
                if (($character -eq [char]'}' -or $character -eq [char]']') -and $flowStack.Count -gt 0) {
                    $flowStack.RemoveAt($flowStack.Count - 1)
                    $charIndex++
                    continue
                }
                if ($flowStack.Count -gt 0) {
                    $topFlow = $flowStack[$flowStack.Count - 1]
                    if ($topFlow.Kind -eq 'Map') {
                        if ($character -eq [char]',') {
                            $topFlow.InKey = $true
                            $topFlow.CurrentKey = ''
                            $null = $topFlow.KeyBuffer.Clear()
                            $charIndex++
                            continue
                        }
                        if ($topFlow.InKey -and $character -eq [char]':') {
                            $topFlow.CurrentKey = ($topFlow.KeyBuffer.ToString()).Trim().Trim('"').Trim("'")
                            $topFlow.InKey = $false
                            $charIndex++
                            continue
                        }
                        if ($topFlow.InKey) {
                            $null = $topFlow.KeyBuffer.Append($character)
                        }
                    }
                }
            }

            if ($character -eq [char]'$' -and $charIndex + 5 -le $line.Length -and
                $line.Substring($charIndex, 5) -ceq '$ENV:') {
                $match = [regex]::Match($line.Substring($charIndex), '^\$ENV:(?<name>[A-Za-z_][A-Za-z0-9_]*)')
                if ($match.Success) {
                    $environmentKey = $blockLineEnvironmentKey
                    if ($flowStack.Count -gt 0) {
                        $topFlow = $flowStack[$flowStack.Count - 1]
                        if ($topFlow.Kind -eq 'Map') {
                            if ($topFlow.IsEnvironmentMapping) {
                                $environmentKey = if ($topFlow.InKey) { '' } else { [string]$topFlow.CurrentKey }
                            }
                            else {
                                $environmentKey = [string]$topFlow.InheritedEnvironmentKey
                            }
                        }
                        else {
                            $environmentKey = [string]$topFlow.InheritedEnvironmentKey
                        }
                    }
                    $isActive = ($environmentKey -eq '') -or
                        ($environmentKey -ieq '_ALL_') -or
                        [string]::Equals($environmentKey, $EnvironmentName, [System.StringComparison]::Ordinal)
                    if ($isActive) {
                        $name = $match.Groups['name'].Value
                        if ($seen.Add($name)) { $names.Add($name) }
                    }
                    $charIndex += $match.Length
                    continue
                }
            }
            $charIndex++
        }
    }
    return [string[]]@($names.ToArray())
}

function Get-AlmFabricDeploymentConfig {
    <#
    .SYNOPSIS
        Generates fabric-cicd configuration YAML for one workspace and environment.
    .DESCRIPTION
        The generated configuration uses the resolved workspace GUID, the absolute
        workspace path inside the artifact, the configured item types, optional
        parameter file, target-environment publish/unpublish settings and the
        environment-variable replacement feature used by $ENV: tokens in
        parameter.yml. Paths and values are single-quoted with YAML quote escaping.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]$Workspace,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    $quote = {
        param([string]$Value)
        "'" + $Value.Replace("'", "''") + "'"
    }
    if ($Workspace.Unpublish -and @($Workspace.ItemTypes).Count -eq 0) {
        throw "Fabric workspace '$($Workspace.Name)' must specify itemTypes when unpublish is `$true so deployment cannot remove unrelated workspace items."
    }
    $quotedEnvironment = & $quote $EnvironmentName
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('core:')
    $lines.Add("  workspace_id: $(& $quote ([string]$Workspace.WorkspaceId))")
    $lines.Add("  repository_directory: $(& $quote ([string]$Workspace.FullPath))")
    if (@($Workspace.ItemTypes).Count -gt 0) {
        $lines.Add('  item_types_in_scope:')
        foreach ($itemType in @($Workspace.ItemTypes)) {
            $lines.Add("    - $(& $quote ([string]$itemType))")
        }
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Workspace.ParameterFilePath)) {
        $lines.Add("  parameter: $(& $quote ([string]$Workspace.ParameterFilePath))")
    }
    $lines.Add('publish:')
    $lines.Add('  skip:')
    $lines.Add("    ${quotedEnvironment}: false")
    # fabric-cicd bounds unpublish_all_orphan_items by core.item_types_in_scope.
    # Do not emit unpublish.items_to_include from repository folders: orphaned
    # deployed items are absent from the repository, so that allowlist would
    # disable the configured item-type-scoped orphan cleanup.
    $lines.Add('unpublish:')
    $lines.Add('  skip:')
    $lines.Add("    ${quotedEnvironment}: $(if ($Workspace.Unpublish) { 'false' } else { 'true' })")
    if (-not [string]::IsNullOrWhiteSpace([string]$Workspace.ParameterFilePath)) {
        $lines.Add('features:')
        $lines.Add('  - enable_environment_variable_replacement')
    }
    return ($lines -join "`n") + "`n"
}

function Assert-AlmFabricParameterEnvironmentVariables {
    <#
    .SYNOPSIS
        Ensures active $ENV:NAME tokens in configured parameter files have values.
    .DESCRIPTION
        fabric-cicd leaves unresolved $ENV: tokens unchanged, which could deploy
        literal placeholders. Only tokens active for the target environment or an
        _ALL_ mapping are required. Failing before any workspace is deployed makes
        the missing provider value explicit and prevents partial deployment.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Validates all environment variable names across configured parameter files.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Workspaces,
        [Parameter()][AllowEmptyString()][string]$EnvironmentName = ''
    )

    if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
        $EnvironmentName = [string]$env:ALM_ENVIRONMENT_NAME
    }
    foreach ($workspace in @($Workspaces)) {
        if ([string]::IsNullOrWhiteSpace([string]$workspace.ParameterFilePath)) { continue }
        $content = Get-Content -LiteralPath $workspace.ParameterFilePath -Raw -ErrorAction Stop
        $variableNames = if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
            @(Get-AlmFabricParameterEnvironmentVariables -Content $content)
        }
        else {
            @(Get-AlmFabricActiveParameterEnvironmentVariables -Content $content -EnvironmentName $EnvironmentName)
        }
        foreach ($variableName in $variableNames) {
            if (Test-AlmFabricEnvironmentNameReserved -Name $variableName) {
                throw "Fabric workspace '$($workspace.Name)' parameter file references reserved environment variable '$variableName'."
            }
            $value = [Environment]::GetEnvironmentVariable($variableName)
            if ([string]::IsNullOrWhiteSpace($value)) {
                throw "Fabric workspace '$($workspace.Name)' parameter file references environment variable '$variableName', which is not set or is empty. Configure it in the provider environment or environment value source."
            }
        }
    }
}

function Resolve-AlmFabricAuthentication {
    <#
    .SYNOPSIS
        Selects how the child Fabric CLI authenticates as the pipeline identity.
    .DESCRIPTION
        Derives Fabric CLI service-principal variables from the configured pipeline
        identity: AZURE_CLIENT_SECRET, a federated token read from
        AZURE_FEDERATED_TOKEN_FILE, or a fresh token from the GitHub Actions OIDC
        request endpoint. When none is available, the Fabric CLI uses its Azure CLI
        sign-in mode so a local developer login still works. Credentials are returned
        only for the child process environment and are never logged or written to
        configuration files.
    #>
    [CmdletBinding()]
    param()

    $clientId = [Environment]::GetEnvironmentVariable('AZURE_CLIENT_ID')
    $tenantId = [Environment]::GetEnvironmentVariable('AZURE_TENANT_ID')
    $clientSecret = [Environment]::GetEnvironmentVariable('AZURE_CLIENT_SECRET')
    if ($clientSecret -match '^\$\(.+\)$') {
        $clientSecret = $null
    }

    if (-not [string]::IsNullOrWhiteSpace($clientSecret)) {
        if ([string]::IsNullOrWhiteSpace($clientId) -or [string]::IsNullOrWhiteSpace($tenantId)) {
            throw 'AZURE_CLIENT_ID and AZURE_TENANT_ID are required when AZURE_CLIENT_SECRET is set.'
        }
        return [pscustomobject]@{
            Mode      = 'ServicePrincipal'
            Variables = [ordered]@{
                FAB_SPN_CLIENT_ID     = $clientId
                FAB_TENANT_ID         = $tenantId
                FAB_SPN_CLIENT_SECRET = $clientSecret
            }
        }
    }

    $null = Initialize-AlmGitLabFederatedTokenFile
    $federatedTokenFile = [Environment]::GetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE')
    if ($federatedTokenFile -match '^\$\(.+\)$') {
        $federatedTokenFile = $null
    }
    if (-not [string]::IsNullOrWhiteSpace($federatedTokenFile)) {
        if ([string]::IsNullOrWhiteSpace($clientId) -or [string]::IsNullOrWhiteSpace($tenantId)) {
            throw 'AZURE_CLIENT_ID and AZURE_TENANT_ID are required when AZURE_FEDERATED_TOKEN_FILE is set.'
        }
        if (-not (Test-Path -LiteralPath $federatedTokenFile -PathType Leaf)) {
            throw "AZURE_FEDERATED_TOKEN_FILE '$federatedTokenFile' was not found."
        }
        $federatedToken = (Get-Content -LiteralPath $federatedTokenFile -Raw).Trim()
        if ([string]::IsNullOrWhiteSpace($federatedToken)) {
            throw "AZURE_FEDERATED_TOKEN_FILE '$federatedTokenFile' is empty."
        }
        return [pscustomobject]@{
            Mode      = 'ServicePrincipal'
            Variables = [ordered]@{
                FAB_SPN_CLIENT_ID          = $clientId
                FAB_TENANT_ID              = $tenantId
                FAB_SPN_FEDERATED_TOKEN    = $federatedToken
            }
        }
    }

    $actionsRequestUrl = [Environment]::GetEnvironmentVariable('ACTIONS_ID_TOKEN_REQUEST_URL')
    $actionsRequestToken = [Environment]::GetEnvironmentVariable('ACTIONS_ID_TOKEN_REQUEST_TOKEN')
    if (-not [string]::IsNullOrWhiteSpace($actionsRequestUrl) -and -not [string]::IsNullOrWhiteSpace($actionsRequestToken)) {
        if ([string]::IsNullOrWhiteSpace($clientId) -or [string]::IsNullOrWhiteSpace($tenantId)) {
            throw 'AZURE_CLIENT_ID and AZURE_TENANT_ID are required for GitHub Actions workload identity federation.'
        }
        $separator = if ($actionsRequestUrl.Contains('?')) { '&' } else { '?' }
        $tokenUri = "$actionsRequestUrl$separator" + 'audience=' + [System.Uri]::EscapeDataString('api://AzureADTokenExchange')
        try {
            $response = Invoke-AlmRestMethod -Uri $tokenUri -Headers @{ Authorization = "Bearer $actionsRequestToken"; Accept = 'application/json' } -Method Get -TimeoutSec 30
        }
        catch {
            throw "Could not request a GitHub Actions federated token for Fabric CLI: $($_.Exception.Message)"
        }
        $federatedToken = [string]$response.value
        if ([string]::IsNullOrWhiteSpace($federatedToken)) {
            throw 'The GitHub Actions OIDC endpoint returned no federated token for Fabric CLI.'
        }
        return [pscustomobject]@{
            Mode      = 'ServicePrincipal'
            Variables = [ordered]@{
                FAB_SPN_CLIENT_ID       = $clientId
                FAB_TENANT_ID           = $tenantId
                FAB_SPN_FEDERATED_TOKEN = $federatedToken
            }
        }
    }

    return [pscustomobject]@{
        Mode      = 'AzureCli'
        Variables = [ordered]@{}
    }
}

function Set-AlmFabricAuthenticationEnvironment {
    <#
    .SYNOPSIS
        Applies Fabric CLI authentication variables for child processes.
    .DESCRIPTION
        Removes inherited Fabric CLI authentication variables, applies the resolved
        service-principal values and an isolated Fabric CLI home directory, and
        records previous process values so the caller can restore them. Azure CLI
        mode keeps the real home directory and local Azure CLI session.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Applies process-scoped environment variables that are restored immediately after deployment.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)]$Authentication)

    $fabricVariables = @(
        'FAB_TOKEN', 'FAB_TOKEN_ONELAKE', 'FAB_TOKEN_AZURE',
        'FAB_SPN_CLIENT_ID', 'FAB_SPN_CLIENT_SECRET', 'FAB_SPN_CERT_PATH',
        'FAB_SPN_CERT_PASSWORD', 'FAB_SPN_FEDERATED_TOKEN', 'FAB_MANAGED_IDENTITY',
        'FAB_TENANT_ID'
    )
    $saved = @{}
    foreach ($name in $fabricVariables + @('HOME', 'USERPROFILE')) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name)
    }
    $tempHome = $null
    try {
        foreach ($name in $fabricVariables) {
            [Environment]::SetEnvironmentVariable($name, [NullString]::Value, 'Process')
        }
        if ($Authentication.Mode -eq 'ServicePrincipal') {
            foreach ($name in $Authentication.Variables.Keys) {
                [Environment]::SetEnvironmentVariable($name, [string]$Authentication.Variables[$name], 'Process')
            }
            $tempHome = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-fabric-home-" + [guid]::NewGuid().ToString('N'))
            $null = New-Item -ItemType Directory -Path $tempHome -Force
            [Environment]::SetEnvironmentVariable('HOME', $tempHome, 'Process')
            [Environment]::SetEnvironmentVariable('USERPROFILE', $tempHome, 'Process')
        }
    }
    catch {
        foreach ($name in $saved.Keys) {
            $value = if ($null -eq $saved[$name]) { [NullString]::Value } else { $saved[$name] }
            [Environment]::SetEnvironmentVariable($name, $value, 'Process')
        }
        if ($null -ne $tempHome -and (Test-Path -LiteralPath $tempHome)) {
            Remove-Item -LiteralPath $tempHome -Recurse -Force -ErrorAction SilentlyContinue
        }
        throw
    }
    return [pscustomobject]@{
        Mode          = $Authentication.Mode
        Saved         = $saved
        TempHome      = $tempHome
        VariableNames = $fabricVariables
    }
}

function Update-AlmFabricAuthenticationEnvironment {
    <#
    .SYNOPSIS
        Refreshes Fabric CLI service-principal variables before a CLI invocation.
    .DESCRIPTION
        Fabric CLI environment-token authentication does not refresh tokens itself,
        so federated assertions and GitHub Actions OIDC tokens are resolved again
        before each workspace deployment. The existing isolated home directory and
        saved process values remain in place until the final restore.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Refreshes process-scoped environment variables that are restored after deployment.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Context)

    if ($Context.Mode -ne 'ServicePrincipal') { return }
    $authentication = Resolve-AlmFabricAuthentication
    if ($authentication.Mode -ne 'ServicePrincipal') {
        throw 'Fabric CLI service-principal credentials are no longer available.'
    }
    foreach ($name in $Context.VariableNames) {
        [Environment]::SetEnvironmentVariable($name, [NullString]::Value, 'Process')
    }
    foreach ($name in $authentication.Variables.Keys) {
        [Environment]::SetEnvironmentVariable($name, [string]$authentication.Variables[$name], 'Process')
    }
}

function Restore-AlmFabricAuthenticationEnvironment {
    <#
    .SYNOPSIS
        Restores process environment values changed for the Fabric CLI.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Restores process-scoped environment variables after deployment.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Context)

    foreach ($name in $Context.Saved.Keys) {
        $value = if ($null -eq $Context.Saved[$name]) { [NullString]::Value } else { $Context.Saved[$name] }
        [Environment]::SetEnvironmentVariable($name, $value, 'Process')
    }
    if ($null -ne $Context.TempHome -and (Test-Path -LiteralPath $Context.TempHome)) {
        Remove-Item -LiteralPath $Context.TempHome -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-AlmFabricDeploy {
    <#
    .SYNOPSIS
        Deploys configured Fabric workspaces to the current target environment.
    .DESCRIPTION
        Validates all workspace configuration, environment variables and parameter
        replacement values before deploying the first workspace. Authenticates the
        child Fabric CLI with the existing pipeline identity, refreshes service-principal
        assertions before each workspace deployment, runs fab deploy with a generated
        fabric-cicd configuration file, and restores all changed process environment
        values afterward. Service-principal credentials use an isolated
        Fabric CLI home directory so they do not disturb a developer's Fabric CLI
        session; when no service-principal credential is available the CLI uses its
        Azure CLI sign-in mode. Deployment is not transactional: workspaces processed
        before a failure remain changed. Deletes only the temporary generated
        configuration file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$BaseDirectory
    )

    $workspaces = @(Get-AlmFabricConfiguration -Config $Config -BaseDirectory $BaseDirectory -RequirePaths -RequireWorkspaceIds -RequireParameterFiles)
    if ($workspaces.Count -eq 0) {
        return
    }
    $environmentName = [string]$env:ALM_ENVIRONMENT_NAME
    if ([string]::IsNullOrWhiteSpace($environmentName)) {
        throw 'ALM_ENVIRONMENT_NAME is required to deploy Fabric workspaces so parameter.yml and fabric-cicd can select the target environment.'
    }
    $fabricCommand = Assert-AlmFabricPrerequisite
    Assert-AlmFabricParameterEnvironmentVariables -Workspaces $workspaces -EnvironmentName $environmentName

    $cloud = if ($null -ne $script:AlmCloudConfiguration) { $script:AlmCloudConfiguration } else { Get-AlmCloudConfiguration }
    $scopeProperty = $cloud.PSObject.Properties['FabricApiScope']
    if ($null -eq $scopeProperty -or [string]::IsNullOrWhiteSpace([string]$scopeProperty.Value)) {
        throw "Fabric workspace deployment is not supported for cloud '$($cloud.Name)' yet. Use the public cloud or add the verified Fabric endpoint and scope to cloud-configuration.ps1."
    }

    $authentication = Resolve-AlmFabricAuthentication
    $authenticationContext = Set-AlmFabricAuthenticationEnvironment -Authentication $authentication
    try {
        if ($authenticationContext.Mode -eq 'ServicePrincipal') {
            # Linux runners have no OS keyring for fabric_cli's encrypted token
            # cache. The home directory is isolated and deleted after deployment,
            # so permit its private plaintext cache for this short-lived process.
            $configOutput = @(& $fabricCommand.Source config set encryption_fallback_enabled true 2>&1)
            $configExitCode = $LASTEXITCODE
            if ($configExitCode -ne 0) {
                $configText = ($configOutput | ForEach-Object { [string]$_ }) -join "`n"
                throw "Fabric CLI configuration failed with exit code $configExitCode.`n$configText"
            }
        }
        if ($authenticationContext.Mode -eq 'AzureCli') {
            $loginOutput = @(& $fabricCommand.Source auth login --azure-cli 2>&1)
            $loginExitCode = $LASTEXITCODE
            if ($loginExitCode -ne 0) {
                $loginText = ($loginOutput | ForEach-Object { [string]$_ }) -join "`n"
                throw "Fabric CLI authentication failed with exit code $loginExitCode. Ensure the Azure CLI is signed in as the pipeline identity.`n$loginText"
            }
        }
        foreach ($workspace in $workspaces) {
            $configPath = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-fabric-$($workspace.Name)-$([guid]::NewGuid().ToString('N')).yml")
            try {
                Set-Content -LiteralPath $configPath -Value (Get-AlmFabricDeploymentConfig -Workspace $workspace -EnvironmentName $environmentName) -Encoding utf8
                Update-AlmFabricAuthenticationEnvironment -Context $authenticationContext
                Start-AlmCiGroup "Deploying Fabric workspace '$($workspace.Name)' to target environment '$environmentName'"
                $arguments = @('deploy', '--config', $configPath, '--target_env', $environmentName, '--force')
                $output = @(& $fabricCommand.Source @arguments 2>&1)
                $exitCode = $LASTEXITCODE
                foreach ($line in $output) { Write-Host ([string]$line) }
                if ($exitCode -ne 0) {
                    $outputText = ($output | ForEach-Object { [string]$_ }) -join "`n"
                    throw "Fabric deployment failed for workspace '$($workspace.Name)' with exit code $exitCode.`n$outputText"
                }
                Stop-AlmCiGroup
            }
            finally {
                if (Test-Path -LiteralPath $configPath) {
                    Remove-Item -LiteralPath $configPath -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
    finally {
        Restore-AlmFabricAuthenticationEnvironment -Context $authenticationContext
    }
}
