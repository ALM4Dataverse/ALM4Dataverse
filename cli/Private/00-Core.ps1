function Stop-Alm4d {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Throws a typed CLI error; it does not change state.')]
    param(
        [Parameter(Mandatory)][int]$ExitCode,
        [Parameter(Mandatory)][string]$Code,
        [Parameter(Mandatory)][string]$Message,
        [string]$Hint = '',
        [object]$Details = $null
    )
    throw [Alm4dCliException]::new($ExitCode, $Code, $Message, $Hint, $Details)
}

function Get-Alm4dStateDirectory {
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$Explicit)

    if (-not [string]::IsNullOrWhiteSpace($Explicit)) { return [System.IO.Path]::GetFullPath($Explicit) }
    if (-not [string]::IsNullOrWhiteSpace($env:ALM_STATE_DIR)) { return [System.IO.Path]::GetFullPath($env:ALM_STATE_DIR) }
    if ($IsWindows) {
        return Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'alm4d'
    }
    if (-not [string]::IsNullOrWhiteSpace($env:XDG_STATE_HOME)) {
        return Join-Path $env:XDG_STATE_HOME 'alm4d'
    }
    return Join-Path (Join-Path $HOME '.local/state') 'alm4d'
}

function Initialize-Alm4dStateDirectory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$StateDir)

    foreach ($child in @('', 'changesets', 'plans', 'results', 'secrets', 'snapshots')) {
        $path = if ($child) { Join-Path $StateDir $child } else { $StateDir }
        if (-not (Test-Path -LiteralPath $path -PathType Container)) {
            $null = New-Item -ItemType Directory -Path $path -Force
        }
    }
}

function Write-Alm4dJsonFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][object]$Value
    )

    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        $null = New-Item -ItemType Directory -Path $parent -Force
    }
    $json = $Value | ConvertTo-Json -Depth 60
    $temporary = "$Path.$([guid]::NewGuid().ToString('n')).tmp"
    [System.IO.File]::WriteAllText($temporary, $json, [System.Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $temporary -Destination $Path -Force
}

function Read-Alm4dJsonFile {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try {
        return (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable -Depth 60)
    }
    catch {
        Stop-Alm4d -ExitCode 1 -Code 'state_corrupt' -Message "Could not read state file '$Path': $($_.Exception.Message)" -Hint 'Remove the corrupt state file or use a different --state-dir.'
    }
}

function New-Alm4dId {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Generates a local identifier string; the caller persists state under its own apply contract.')]
    param([Parameter(Mandatory)][ValidateSet('chs', 'pln', 'res')][string]$Prefix)

    return '{0}_{1}_{2}' -f $Prefix, [DateTime]::UtcNow.ToString('yyyyMMddHHmmss'), ([guid]::NewGuid().ToString('n').Substring(0, 8))
}

function Get-Alm4dStateFilePath {
    <#
    .SYNOPSIS
        Builds a validated state-file path from a state identifier.
    .DESCRIPTION
        Identifiers can come from positional arguments or imported bundles. Reject
        path separators and non-filename characters before joining the state folder
        so reads, writes and removals stay inside the selected state directory.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$StateDir,
        [Parameter(Mandatory)][string]$Folder,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Id,
        [string]$Label = 'state'
    )

    if ([string]::IsNullOrWhiteSpace($Id) -or $Id -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_state_id' -Message "The $Label identifier '$Id' is not valid." -Hint 'Use letters, digits, dots, underscores or hyphens, starting with a letter or digit, without path separators.'
    }
    return (Join-Path (Join-Path $StateDir $Folder) "$Id.json")
}

function Get-Alm4dStateItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StateDir,
        [Parameter(Mandatory)][ValidateSet('changeset', 'plan', 'result')][string]$Kind,
        [Parameter(Mandatory)][string]$Id
    )

    $folder = switch ($Kind) { 'changeset' { 'changesets' } 'plan' { 'plans' } default { 'results' } }
    $label = if ($Kind -eq 'changeset') { 'change set' } else { $Kind }
    $item = Read-Alm4dJsonFile -Path (Get-Alm4dStateFilePath -StateDir $StateDir -Folder $folder -Id $Id -Label $label)
    if ($null -eq $item) {
        Stop-Alm4d -ExitCode 4 -Code "$($Kind)_not_found" -Message "The $label '$Id' was not found in '$StateDir'." -Hint 'Run the list command in the same state directory to see available names.'
    }
    return $item
}

function Save-Alm4dStateItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StateDir,
        [Parameter(Mandatory)][ValidateSet('changeset', 'plan', 'result')][string]$Kind,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Item
    )

    $folder = switch ($Kind) { 'changeset' { 'changesets' } 'plan' { 'plans' } default { 'results' } }
    $label = if ($Kind -eq 'changeset') { 'change set' } else { $Kind }
    $path = Get-Alm4dStateFilePath -StateDir $StateDir -Folder $folder -Id ([string]$Item['id']) -Label $label
    Write-Alm4dJsonFile -Path $path -Value $Item
}

function Get-Alm4dStateItems {
    [CmdletBinding()]
    [OutputType([object[]])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns a collection of stored items as one pipeline value.')]
    param(
        [Parameter(Mandatory)][string]$StateDir,
        [Parameter(Mandatory)][ValidateSet('changeset', 'plan', 'result')][string]$Kind
    )

    $folder = switch ($Kind) { 'changeset' { 'changesets' } 'plan' { 'plans' } default { 'results' } }
    $path = Join-Path $StateDir $folder
    if (-not (Test-Path -LiteralPath $path -PathType Container)) { return @() }
    $items = foreach ($file in @(Get-ChildItem -LiteralPath $path -Filter '*.json' -File | Sort-Object LastWriteTimeUtc -Descending)) {
        Read-Alm4dJsonFile -Path $file.FullName
    }
    return @($items | Where-Object { $null -ne $_ })
}

function Get-Alm4dContextsPath {
    param([Parameter(Mandatory)][string]$StateDir)
    return Join-Path $StateDir 'contexts.json'
}

function Get-Alm4dContexts {
    [CmdletBinding()]
    [OutputType([hashtable])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the saved target map as one hashtable.')]
    param([Parameter(Mandatory)][string]$StateDir)
    $contexts = Read-Alm4dJsonFile -Path (Get-Alm4dContextsPath -StateDir $StateDir)
    if ($null -eq $contexts) { return @{} }
    return $contexts
}

function Save-Alm4dContexts {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Persists the complete saved target map.')]
    param(
        [Parameter(Mandatory)][string]$StateDir,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Contexts
    )
    Write-Alm4dJsonFile -Path (Get-Alm4dContextsPath -StateDir $StateDir) -Value $Contexts
}

function Resolve-Alm4dProcessFilePath {
    <#
    .SYNOPSIS
        Resolves a provider CLI name to the full executable or shim path.
    .DESCRIPTION
        Process.Start with UseShellExecute disabled does not resolve Windows command
        shims such as az.cmd from PATH, so callers would otherwise miss Azure CLI
        tokens and commands installed as .cmd files. Bare command names are resolved
        through Get-Command; paths and already-rooted values are returned unchanged.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$FilePath)

    if ([string]::IsNullOrWhiteSpace($FilePath)) { return $FilePath }
    if ([System.IO.Path]::IsPathRooted($FilePath) -or $FilePath.IndexOfAny([char[]]@('/', '\')) -ge 0) {
        return $FilePath
    }
    $command = Get-Command -Name $FilePath -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $command -and -not [string]::IsNullOrWhiteSpace([string]$command.Source)) {
        return [string]$command.Source
    }
    return $FilePath
}

function Invoke-Alm4dProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$Arguments = @(),
        [string]$WorkingDirectory = '',
        [string]$InputText = '',
        [int]$TimeoutMilliseconds = 0
    )

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = Resolve-Alm4dProcessFilePath -FilePath $FilePath
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.CreateNoWindow = $true
    if ($WorkingDirectory) { $startInfo.WorkingDirectory = $WorkingDirectory }
    foreach ($argument in @($Arguments)) { $startInfo.ArgumentList.Add([string]$argument) }

    try {
        $process = [System.Diagnostics.Process]::Start($startInfo)
    }
    catch {
        return [pscustomobject]@{ ExitCode = 127; StdOut = ''; StdErr = $_.Exception.Message; Available = $false }
    }

    if ($InputText) {
        $process.StandardInput.Write($InputText)
    }
    $process.StandardInput.Close()
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    if ($TimeoutMilliseconds -gt 0) {
        if (-not $process.WaitForExit($TimeoutMilliseconds)) {
            try { $process.Kill($true) } catch { Write-Verbose "Could not terminate timed-out process: $($_.Exception.Message)" }
            return [pscustomobject]@{ ExitCode = 124; StdOut = ''; StdErr = 'The command timed out.'; Available = $true }
        }
    }
    else {
        $process.WaitForExit()
    }
    return [pscustomobject]@{
        ExitCode  = $process.ExitCode
        StdOut    = $stdoutTask.GetAwaiter().GetResult()
        StdErr    = $stderrTask.GetAwaiter().GetResult()
        Available = $true
    }
}

function ConvertTo-Alm4dBool {
    param([AllowNull()][object]$Value, [bool]$Default = $false)
    if ($null -eq $Value) { return $Default }
    if ($Value -is [bool]) { return $Value }
    $text = ([string]$Value).Trim().ToLowerInvariant()
    if ($text -in @('true', 'on', 'yes', '1')) { return $true }
    if ($text -in @('false', 'off', 'no', '0')) { return $false }
    Stop-Alm4d -ExitCode 2 -Code 'invalid_boolean' -Message "'$Value' is not a boolean value." -Hint 'Use on or off (or true or false).'
}

function ConvertTo-Alm4dJsonCompatible {
    param([Parameter()][AllowNull()][object]$Value, [int]$Depth = 0)
    if ($Depth -gt 40) { return $null }
    if ($null -eq $Value) { return $null }
    if ($Value -is [scriptblock]) {
        $text = $Value.ToString().Trim()
        if (-not $text.StartsWith('{')) { $text = "{$text}" }
        return $text
    }
    if ($Value -is [string] -or $Value -is [ValueType]) { return $Value }
    if ($Value -is [System.Collections.IDictionary]) {
        $map = [ordered]@{}
        foreach ($key in @($Value.Keys | Sort-Object)) {
            $map[[string]$key] = ConvertTo-Alm4dJsonCompatible -Value $Value[$key] -Depth ($Depth + 1)
        }
        return $map
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        # Preserve an empty array as an array instead of collapsing to null when
        # the property is assigned or serialized to JSON.
        $items = @($Value | ForEach-Object { ConvertTo-Alm4dJsonCompatible -Value $_ -Depth ($Depth + 1) })
        return , $items
    }
    return [string]$Value
}

function ConvertFrom-Alm4dGlobalArguments {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Parses the complete command-line argument list.')]
    param([AllowEmptyCollection()][string[]]$Arguments = @())

    $global = @{
        Output = $null; StateDir = $null; Local = $null; GitHub = $null; AzDo = $null; GitLab = $null; Context = $null
        Ref = $null; ChangeSet = $null; Publish = $null; ConfigSource = $null; SourceLocal = $null; SourceGitHub = $null
        SourceAzDo = $null; SourceGitLab = $null; SourceRef = $null; Yes = $false; NoInput = $false; Verbose = $false
        Quiet = $false; Help = $false
    }
    $remaining = [System.Collections.Generic.List[string]]::new()
    $valueOptions = @(
        'output', 'state-dir', 'local', 'github', 'azdo', 'gitlab', 'context', 'ref', 'change-set', 'publish', 'config-source',
        'source-local', 'source-github', 'source-azdo', 'source-gitlab', 'source-ref'
    )
    $flagOptions = @('yes', 'no-input', 'verbose', 'quiet', 'json', 'ndjson', 'help')

    for ($i = 0; $i -lt @($Arguments).Count; $i++) {
        $token = [string]$Arguments[$i]
        if ($token -in @('-h', '--help')) { $global.Help = $true; continue }
        if ($token -eq '-o') {
            if ($i + 1 -ge @($Arguments).Count) { Stop-Alm4d -ExitCode 2 -Code 'missing_option_value' -Message 'Option -o requires a value.' }
            $global.Output = [string]$Arguments[++$i]
            continue
        }
        if (-not $token.StartsWith('--')) { $remaining.Add($token); continue }
        $name = $token.Substring(2)
        $inlineValue = $null
        $equals = $name.IndexOf('=')
        if ($equals -ge 0) {
            $inlineValue = $name.Substring($equals + 1)
            $name = $name.Substring(0, $equals)
        }
        $lowerName = $name.ToLowerInvariant()
        if ($lowerName -in $flagOptions) {
            switch ($lowerName) {
                'yes' { $global.Yes = $true }
                'no-input' { $global.NoInput = $true }
                'verbose' { $global.Verbose = $true }
                'quiet' { $global.Quiet = $true }
                'json' { $global.Output = 'json' }
                'ndjson' { $global.Output = 'ndjson' }
                'help' { $global.Help = $true }
            }
            continue
        }
        if ($lowerName -notin $valueOptions) { $remaining.Add($token); continue }
        $value = $inlineValue
        if ($null -eq $value) {
            if ($i + 1 -ge @($Arguments).Count) {
                Stop-Alm4d -ExitCode 2 -Code 'missing_option_value' -Message "Option --$name requires a value."
            }
            $value = [string]$Arguments[++$i]
        }
        switch ($lowerName) {
            'output' { $global.Output = $value }
            'state-dir' { $global.StateDir = $value }
            'local' { $global.Local = $value }
            'github' { $global.GitHub = $value }
            'azdo' { $global.AzDo = $value }
            'gitlab' { $global.GitLab = $value }
            'context' { $global.Context = $value }
            'ref' { $global.Ref = $value }
            'change-set' { $global.ChangeSet = $value }
            'publish' { $global.Publish = $value }
            'config-source' { $global.ConfigSource = $value }
            'source-local' { $global.SourceLocal = $value }
            'source-github' { $global.SourceGitHub = $value }
            'source-azdo' { $global.SourceAzDo = $value }
            'source-gitlab' { $global.SourceGitLab = $value }
            'source-ref' { $global.SourceRef = $value }
        }
    }

    if ($global.Output) { $global.Output = ([string]$global.Output).ToLowerInvariant() }
    $validOutputs = @('human', 'json', 'ndjson')
    if (-not $global.Output) { $global.Output = 'human' }
    if ($global.Output -notin $validOutputs) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_output' -Message "Unsupported output format '$($global.Output)'." -Hint 'Use human, json or ndjson.'
    }
    if ($global.Output -ne 'human') { $global.NoInput = $true }
    return [pscustomobject]@{ Global = $global; Remaining = @($remaining) }
}

function ConvertTo-Alm4dCommandName {
    param([Parameter(Mandatory)][object]$Spec)
    return (@($Spec['Command']) -join ' ')
}

function Find-Alm4dCommand {
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Tokens = @())

    $words = [System.Collections.Generic.List[string]]::new()
    foreach ($token in $Tokens) {
        if ($token.StartsWith('-')) { break }
        $words.Add($token)
    }
    $best = $null
    $bestLength = 0
    foreach ($spec in $script:Alm4dCommands) {
        $commandWords = @($spec['Command'])
        if ($commandWords.Count -gt $words.Count -or $commandWords.Count -lt $bestLength) { continue }
        $matched = $true
        for ($i = 0; $i -lt $commandWords.Count; $i++) {
            if ($commandWords[$i] -ine $words[$i]) { $matched = $false; break }
        }
        if ($matched) {
            $best = $spec
            $bestLength = $commandWords.Count
        }
    }
    return [pscustomobject]@{ Spec = $best; Consumed = $bestLength }
}

function ConvertFrom-Alm4dCommandArguments {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Parses all positional and option arguments for one command.')]
    param(
        [Parameter(Mandatory)][object]$Spec,
        [AllowEmptyCollection()][string[]]$Tokens = @()
    )

    $options = @{}
    $positionals = [System.Collections.Generic.List[string]]::new()
    $definitions = $Spec['Options']
    for ($i = 0; $i -lt @($Tokens).Count; $i++) {
        $token = [string]$Tokens[$i]
        if (-not $token.StartsWith('--')) { $positionals.Add($token); continue }
        $name = $token.Substring(2)
        $inlineValue = $null
        $equals = $name.IndexOf('=')
        if ($equals -ge 0) {
            $inlineValue = $name.Substring($equals + 1)
            $name = $name.Substring(0, $equals)
        }
        $key = $name.ToLowerInvariant()
        if (-not $definitions.ContainsKey($key)) {
            Stop-Alm4d -ExitCode 2 -Code 'unknown_option' -Message "Option --$name is not valid for '$(ConvertTo-Alm4dCommandName -Spec $Spec)'." -Hint "Run 'alm4d help $(ConvertTo-Alm4dCommandName -Spec $Spec)' to see supported options."
        }
        $type = [string]$definitions[$key]
        if ($type -eq 'Switch') {
            $options[$key] = if ($null -ne $inlineValue) { ConvertTo-Alm4dBool -Value $inlineValue } else { $true }
            continue
        }
        if ($type -eq 'Bool') {
            if ($null -ne $inlineValue) {
                $options[$key] = ConvertTo-Alm4dBool -Value $inlineValue
            }
            elseif ($i + 1 -lt @($Tokens).Count -and ([string]$Tokens[$i + 1]) -match '^(?i:on|off|true|false|yes|no|1|0)$') {
                $options[$key] = ConvertTo-Alm4dBool -Value ([string]$Tokens[++$i])
            }
            else {
                $options[$key] = $true
            }
            continue
        }
        $value = $inlineValue
        if ($null -eq $value) {
            if ($i + 1 -ge @($Tokens).Count -or [string]$Tokens[$i + 1] -match '^--') {
                Stop-Alm4d -ExitCode 2 -Code 'missing_option_value' -Message "Option --$name requires a value." -Hint "Run 'alm4d help $(ConvertTo-Alm4dCommandName -Spec $Spec)' for usage."
            }
            $value = [string]$Tokens[++$i]
        }
        if ($type -eq 'StringArray') {
            if (-not $options.ContainsKey($key)) { $options[$key] = @() }
            $options[$key] = @($options[$key]) + @($value)
        }
        elseif ($type -eq 'Int') {
            $parsed = 0
            if (-not [int]::TryParse($value, [ref]$parsed)) {
                Stop-Alm4d -ExitCode 2 -Code 'invalid_number' -Message "Option --$name requires an integer, not '$value'."
            }
            $options[$key] = $parsed
        }
        else {
            $options[$key] = $value
        }
    }

    $min = if ($Spec.ContainsKey('MinPositionals')) { [int]$Spec['MinPositionals'] } else { 0 }
    $max = if ($Spec.ContainsKey('MaxPositionals')) { [int]$Spec['MaxPositionals'] } else { 99 }
    if ($positionals.Count -lt $min) {
        Stop-Alm4d -ExitCode 2 -Code 'missing_argument' -Message "'$(ConvertTo-Alm4dCommandName -Spec $Spec)' requires at least $min positional argument(s); received $($positionals.Count)." -Hint "Run 'alm4d help $(ConvertTo-Alm4dCommandName -Spec $Spec)' for usage."
    }
    if ($positionals.Count -gt $max) {
        Stop-Alm4d -ExitCode 2 -Code 'unexpected_argument' -Message "'$(ConvertTo-Alm4dCommandName -Spec $Spec)' does not accept positional argument '$($positionals[$max])'."
    }
    return [pscustomobject]@{ Options = $options; Positionals = @($positionals) }
}

function Get-Alm4dOption {
    param([Parameter(Mandatory)][object]$Context, [Parameter(Mandatory)][string]$Name, [object]$Default = $null)
    $key = $Name.ToLowerInvariant()
    if ($Context.Options.ContainsKey($key)) { return $Context.Options[$key] }
    return $Default
}

function Test-Alm4dOption {
    param([Parameter(Mandatory)][object]$Context, [Parameter(Mandatory)][string]$Name)
    return $Context.Options.ContainsKey($Name.ToLowerInvariant())
}

function Get-Alm4dOptionArray {
    param([Parameter(Mandatory)][object]$Context, [Parameter(Mandatory)][string]$Name)
    $value = Get-Alm4dOption -Context $Context -Name $Name
    if ($null -eq $value) { return @() }
    return @($value)
}

function Get-Alm4dRequiredOption {
    param([Parameter(Mandatory)][object]$Context, [Parameter(Mandatory)][string]$Name)
    $value = Get-Alm4dOption -Context $Context -Name $Name
    if ($null -eq $value -or ([string]$value).Length -eq 0) {
        Stop-Alm4d -ExitCode 2 -Code 'missing_option' -Message "Option --$Name is required." -Hint "Run 'alm4d help $($Context.Command)' for usage."
    }
    return $value
}

function Format-Alm4dTable {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [AllowEmptyCollection()][object[]]$Rows = @(),
        [Parameter(Mandatory)][string[]]$Properties,
        [string]$EmptyText = 'No items.'
    )
    if (@($Rows).Count -eq 0) { return @($EmptyText) }
    $normalized = @($Rows | ForEach-Object {
            $row = if ($_ -is [System.Collections.IDictionary]) { $_ } else { $_ }
            $cells = foreach ($property in $Properties) {
                $value = $null
                if ($row -is [System.Collections.IDictionary]) {
                    foreach ($key in $row.Keys) {
                        if ([string]$key -ieq $property) { $value = $row[$key]; break }
                    }
                }
                else {
                    $propertyInfo = $row.PSObject.Properties[$property]
                    if ($propertyInfo) { $value = $propertyInfo.Value }
                }
                if ($value -is [bool]) { if ($value) { 'true' } else { 'false' } }
                elseif ($value -is [array]) { ($value | ForEach-Object { [string]$_ }) -join ', ' }
                elseif ($null -eq $value) { '' }
                else { [string]$value }
            }
            ,@($cells)
        })
    $widths = @()
    for ($column = 0; $column -lt $Properties.Count; $column++) {
        $width = $Properties[$column].Length
        foreach ($row in $normalized) {
            if ($row[$column].Length -gt $width) { $width = $row[$column].Length }
        }
        $widths += $width
    }
    $lines = [System.Collections.Generic.List[string]]::new()
    $header = for ($column = 0; $column -lt $Properties.Count; $column++) { $Properties[$column].PadRight($widths[$column]) }
    $lines.Add((($header -join '  ').TrimEnd()))
    $separator = for ($column = 0; $column -lt $Properties.Count; $column++) { ('-' * $widths[$column]) }
    $lines.Add((($separator -join '  ').TrimEnd()))
    foreach ($row in $normalized) {
        $cells = for ($column = 0; $column -lt $Properties.Count; $column++) { $row[$column].PadRight($widths[$column]) }
        $lines.Add((($cells -join '  ').TrimEnd()))
    }
    return @($lines)
}

function New-Alm4dResult {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory result object; no external state changes.')]
    param(
        [string]$Status = 'succeeded',
        [object]$Data = $null,
        [AllowEmptyCollection()][string[]]$Human = @(),
        [AllowEmptyCollection()][string[]]$Warnings = @(),
        [AllowEmptyCollection()][object[]]$Errors = @(),
        [int]$ExitCode = 0
    )
    return [pscustomobject]@{
        Status   = $Status
        Data     = $Data
        Human    = @($Human)
        Warnings = @($Warnings)
        Errors   = @($Errors)
        ExitCode = $ExitCode
    }
}

function Get-Alm4dTextDiff {
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][string]$Old = '', [AllowEmptyString()][string]$New = '', [Parameter(Mandatory)][string]$Path)

    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "alm4d-diff-$([guid]::NewGuid().ToString('n'))"
    $null = New-Item -ItemType Directory -Path $tempRoot -Force
    try {
        $oldFile = Join-Path $tempRoot 'old'
        $newFile = Join-Path $tempRoot 'new'
        [System.IO.File]::WriteAllText($oldFile, $Old)
        [System.IO.File]::WriteAllText($newFile, $New)
        $result = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('diff', '--no-index', '--no-color', '--unified=3', '--', $oldFile, $newFile)
        if ($result.ExitCode -in @(0, 1)) {
            return (($result.StdOut -split "`r?`n") | ForEach-Object { $_ -replace [regex]::Escape($oldFile), "a/$Path" -replace [regex]::Escape($newFile), "b/$Path" }) -join "`n"
        }
        return ''
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
