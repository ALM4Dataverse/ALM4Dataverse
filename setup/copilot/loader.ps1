param(
    [string]$HelperSource = '',
    [string]$EntryType = '',
    [string]$EntryMethod = '',
    [string]$DependencyDirectory = '',
    [string]$ReferenceDirectory = '',
    [string]$CompiledDirectory = '',
    [string[]]$DefineConstants = @()
)

# Loads or compiles one optional Copilot helper source file into an isolated
# AssemblyLoadContext. The script body runs the helper entry point when invoked as a
# child process; setup dot-sources it for the embedded PowerShell SDK fallback.

$ErrorActionPreference = 'Stop'

function Get-SetupCopilotLoaderSha256 {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([System.BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text)))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
}

function Get-SetupCopilotLoaderDirectoryFingerprint {
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyString()][string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Container)) {
        return 'none'
    }
    $marker = Join-Path $Path '.managed-sdk.sha256'
    if (Test-Path -LiteralPath $marker -PathType Leaf) {
        return 'marker:' + ([System.IO.File]::ReadAllText($marker)).Trim()
    }
    $builder = [System.Text.StringBuilder]::new()
    foreach ($file in @(Get-ChildItem -LiteralPath $Path -Filter '*.dll' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
        [void]$builder.Append($file.Name).Append(':').Append($file.Length).Append(':').Append($file.LastWriteTimeUtc.Ticks).Append("`n")
    }
    return (Get-SetupCopilotLoaderSha256 -Text $builder.ToString())
}

function Initialize-SetupCopilotLoaderRoslyn {
    # Finds the Roslyn compiler bundled with PowerShell 7 or the embedded PowerShell SDK host.
    [CmdletBinding()]
    param()

    if (('Microsoft.CodeAnalysis.CSharp.CSharpCompilation' -as [type]) -and ('Microsoft.CodeAnalysis.SyntaxTree' -as [type])) {
        return
    }
    $directories = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $addDirectory = {
        param([string]$Directory)
        if ([string]::IsNullOrWhiteSpace($Directory)) { return }
        if ($seen.Add($Directory)) { $directories.Add($Directory) }
    }
    try { & $addDirectory ([string]$PSHOME) } catch { Write-Verbose 'PSHOME was unavailable while locating Roslyn.' }
    try {
        $automationPath = [System.Management.Automation.PSObject].Assembly.Location
        if (-not [string]::IsNullOrWhiteSpace($automationPath)) { & $addDirectory (Split-Path -Parent $automationPath) }
    }
    catch { Write-Verbose 'The PowerShell assembly folder was unavailable while locating Roslyn.' }
    try { & $addDirectory ([System.AppContext]::BaseDirectory) } catch { Write-Verbose 'AppContext.BaseDirectory was unavailable while locating Roslyn.' }
    try {
        $processPath = [System.Environment]::ProcessPath
        if (-not [string]::IsNullOrWhiteSpace($processPath)) { & $addDirectory (Split-Path -Parent $processPath) }
    }
    catch { Write-Verbose 'ProcessPath was unavailable while locating Roslyn.' }

    foreach ($directory in $directories) {
        $corePath = Join-Path $directory 'Microsoft.CodeAnalysis.dll'
        $csharpPath = Join-Path $directory 'Microsoft.CodeAnalysis.CSharp.dll'
        if (-not (Test-Path -LiteralPath $corePath -PathType Leaf) -or -not (Test-Path -LiteralPath $csharpPath -PathType Leaf)) {
            continue
        }
        try {
            [void][System.Reflection.Assembly]::LoadFrom($corePath)
            [void][System.Reflection.Assembly]::LoadFrom($csharpPath)
        }
        catch {
            Write-Verbose "Could not load Roslyn from '$directory': $($_.Exception.Message)"
        }
        if (('Microsoft.CodeAnalysis.CSharp.CSharpCompilation' -as [type]) -and ('Microsoft.CodeAnalysis.SyntaxTree' -as [type])) {
            return
        }
    }
    try {
        [void][System.Reflection.Assembly]::Load('Microsoft.CodeAnalysis')
        [void][System.Reflection.Assembly]::Load('Microsoft.CodeAnalysis.CSharp')
    }
    catch {
        Write-Verbose "Roslyn was not available through the default assembly loader: $($_.Exception.Message)"
    }
    if (('Microsoft.CodeAnalysis.CSharp.CSharpCompilation' -as [type]) -and ('Microsoft.CodeAnalysis.SyntaxTree' -as [type])) {
        return
    }
    throw 'The optional Copilot helper needs PowerShell 7 with Roslyn, or an embedded PowerShell 7 SDK host, to compile its C# source. Windows PowerShell 5.1 does not include the required compiler.'
}

function Get-SetupCopilotLoaderReferencePaths {
    # Builds metadata references for Roslyn from the helper dependencies and the host
    # runtime, preferring pinned netstandard compile references when supplied.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The function returns all metadata reference paths for compilation.')]
    [cmdletbinding()]
    [OutputType([string[]])]
    param(
        [AllowEmptyString()][string]$DependencyDirectory = '',
        [AllowEmptyString()][string]$ReferenceDirectory = ''
    )

    $references = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $addDirectoryReferences = {
        param([string]$Directory)
        foreach ($file in @(Get-ChildItem -LiteralPath $Directory -Filter '*.dll' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            $references[$file.Name] = $file.FullName
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($ReferenceDirectory)) {
        if (-not (Test-Path -LiteralPath $ReferenceDirectory -PathType Container)) {
            throw "The Copilot helper reference folder was not found: '$ReferenceDirectory'."
        }
        & $addDirectoryReferences $ReferenceDirectory
        if (-not [string]::IsNullOrWhiteSpace($DependencyDirectory) -and (Test-Path -LiteralPath $DependencyDirectory -PathType Container)) {
            & $addDirectoryReferences $DependencyDirectory
        }
        return [string[]]@($references.Values)
    }

    # Host compilation uses the PowerShell runtime reference set. On modern .NET,
    # those framework facades already provide the types carried by netstandard shim
    # packages, so skip those package DLLs to avoid duplicate type errors.
    $shimNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($name in @('Microsoft.Bcl.AsyncInterfaces.dll', 'System.Buffers.dll', 'System.Memory.dll', 'System.Numerics.Vectors.dll', 'System.Runtime.CompilerServices.Unsafe.dll', 'System.Threading.Tasks.Extensions.dll')) {
        [void]$shimNames.Add($name)
    }
    if (-not [string]::IsNullOrWhiteSpace($DependencyDirectory) -and (Test-Path -LiteralPath $DependencyDirectory -PathType Container)) {
        foreach ($file in @(Get-ChildItem -LiteralPath $DependencyDirectory -Filter '*.dll' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            if (-not $shimNames.Contains($file.Name)) { $references[$file.Name] = $file.FullName }
        }
    }

    $referenceCandidates = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($PSHOME)) { $referenceCandidates.Add((Join-Path $PSHOME 'ref')) }
    try {
        $automationPath = [System.Management.Automation.PSObject].Assembly.Location
        if (-not [string]::IsNullOrWhiteSpace($automationPath)) {
            $referenceCandidates.Add((Join-Path (Split-Path -Parent $automationPath) 'ref'))
        }
    }
    catch { Write-Verbose 'The PowerShell assembly folder was unavailable while locating reference assemblies.' }
    try {
        $referenceCandidates.Add((Join-Path ([System.AppContext]::BaseDirectory) 'ref'))
    }
    catch { Write-Verbose 'AppContext.BaseDirectory was unavailable while locating reference assemblies.' }

    $referenceDirectoryFound = ''
    foreach ($candidate in $referenceCandidates) {
        if ((Test-Path -LiteralPath (Join-Path $candidate 'System.Runtime.dll') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $candidate 'netstandard.dll') -PathType Leaf)) {
            $referenceDirectoryFound = $candidate
            break
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($referenceDirectoryFound)) {
        & $addDirectoryReferences $referenceDirectoryFound
    }
    else {
        $trustedAssemblies = ''
        try { $trustedAssemblies = [string][System.AppContext]::GetData('TRUSTED_PLATFORM_ASSEMBLIES') } catch { $trustedAssemblies = '' }
        if (-not [string]::IsNullOrWhiteSpace($trustedAssemblies)) {
            foreach ($path in @($trustedAssemblies.Split([System.IO.Path]::PathSeparator))) {
                if ([string]::IsNullOrWhiteSpace($path) -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
                $name = [System.IO.Path]::GetFileName($path)
                if (-not $references.ContainsKey($name)) { $references[$name] = $path }
            }
        }
        else {
            try {
                $runtimeDirectory = [System.Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()
                if (-not [string]::IsNullOrWhiteSpace($runtimeDirectory)) { & $addDirectoryReferences $runtimeDirectory }
            }
            catch { Write-Verbose 'The .NET runtime directory was unavailable for compile references.' }
        }
    }
    return [string[]]@($references.Values)
}

function Compile-SetupCopilotLoaderHelper {
    # Compiles one helper source into a content-addressed DLL in the user cache.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseApprovedVerbs', '', Justification = 'The loader keeps the compile name beside Load-SetupCopilotLoaderAssembly.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][string]$CompiledDirectory,
        [AllowEmptyString()][string]$DependencyDirectory = '',
        [AllowEmptyString()][string]$ReferenceDirectory = '',
        [string[]]$DefineConstants = @()
    )

    if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) {
        throw "The Copilot helper source file was not found: '$SourcePath'."
    }
    if (-not [string]::IsNullOrWhiteSpace($ReferenceDirectory) -and -not (Test-Path -LiteralPath $ReferenceDirectory -PathType Container)) {
        throw "The Copilot helper reference folder was not found: '$ReferenceDirectory'."
    }
    $resolvedSource = (Resolve-Path -LiteralPath $SourcePath).Path
    $sourceText = [System.IO.File]::ReadAllText($resolvedSource)
    if ([string]::IsNullOrWhiteSpace($sourceText)) {
        throw "The Copilot helper source file is empty: '$SourcePath'."
    }
    Initialize-SetupCopilotLoaderRoslyn

    $defines = @($DefineConstants | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.Trim() } | Sort-Object -Unique)
    $dependencyFingerprint = Get-SetupCopilotLoaderDirectoryFingerprint -Path $DependencyDirectory
    $referenceFingerprint = Get-SetupCopilotLoaderDirectoryFingerprint -Path $ReferenceDirectory
    $roslynVersion = [string]([Microsoft.CodeAnalysis.CSharp.CSharpCompilation].Assembly.GetName().Version)
    $hashInput = "source:$sourceText`ndefines:$($defines -join ',')`ndependencies:$dependencyFingerprint`nreferences:$referenceFingerprint`nroslyn:$roslynVersion"
    $hash = Get-SetupCopilotLoaderSha256 -Text $hashInput
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($resolvedSource)
    $outputPath = Join-Path $CompiledDirectory ($baseName + '.' + $hash + '.dll')
    if (Test-Path -LiteralPath $outputPath -PathType Leaf) {
        return $outputPath
    }
    [void][System.IO.Directory]::CreateDirectory($CompiledDirectory)

    $parseOptions = [Microsoft.CodeAnalysis.CSharp.CSharpParseOptions]::Default.WithLanguageVersion([Microsoft.CodeAnalysis.CSharp.LanguageVersion]::Latest)
    if ($defines.Count -gt 0) {
        $parseOptions = $parseOptions.WithPreprocessorSymbols([string[]]$defines)
    }
    $syntaxTree = [Microsoft.CodeAnalysis.CSharp.CSharpSyntaxTree]::ParseText($sourceText, $parseOptions, $resolvedSource)
    $referencePaths = @(Get-SetupCopilotLoaderReferencePaths -DependencyDirectory $DependencyDirectory -ReferenceDirectory $ReferenceDirectory)
    if ($referencePaths.Count -eq 0) {
        throw 'The Copilot helper compile references are unavailable.'
    }
    $metadataReferences = [System.Collections.Generic.List[Microsoft.CodeAnalysis.MetadataReference]]::new()
    foreach ($referencePath in $referencePaths) {
        try {
            $metadataReferences.Add([Microsoft.CodeAnalysis.MetadataReference]::CreateFromFile($referencePath))
        }
        catch {
            Write-Verbose "Skipping unable compile reference '$referencePath': $($_.Exception.Message)"
        }
    }
    if ($metadataReferences.Count -eq 0) {
        throw 'No valid compile references were found for the Copilot helper.'
    }
    $diagnosticOptions = [System.Collections.Generic.Dictionary[string, Microsoft.CodeAnalysis.ReportDiagnostic]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $diagnosticOptions['MCPSDK001'] = [Microsoft.CodeAnalysis.ReportDiagnostic]::Suppress
    $compilationOptions = [Microsoft.CodeAnalysis.CSharp.CSharpCompilationOptions]::new([Microsoft.CodeAnalysis.OutputKind]::DynamicallyLinkedLibrary).
        WithOptimizationLevel([Microsoft.CodeAnalysis.OptimizationLevel]::Release).
        WithSpecificDiagnosticOptions($diagnosticOptions)
    $compilation = [Microsoft.CodeAnalysis.CSharp.CSharpCompilation]::Create(
        $baseName,
        [Microsoft.CodeAnalysis.SyntaxTree[]]@($syntaxTree),
        [Microsoft.CodeAnalysis.MetadataReference[]]$metadataReferences.ToArray(),
        $compilationOptions)

    $temporaryPath = Join-Path $CompiledDirectory ('.compile-' + [guid]::NewGuid().ToString('n') + '.dll')
    try {
        $stream = [System.IO.File]::Open($temporaryPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        try {
            $emitResult = $compilation.Emit($stream)
        }
        finally {
            $stream.Dispose()
        }
        if (-not $emitResult.Success) {
            $errors = @($emitResult.Diagnostics | Where-Object { $_.Severity -eq [Microsoft.CodeAnalysis.DiagnosticSeverity]::Error } | Select-Object -First 4)
            $messages = @($errors | ForEach-Object {
                    $line = $_.Location.GetLineSpan().StartLinePosition.Line + 1
                    "$($_.Id): $($_.GetMessage()) (line $line)"
                })
            throw ('The optional Copilot helper source could not be compiled. ' + ($messages -join ' '))
        }
        try {
            [System.IO.File]::Move($temporaryPath, $outputPath)
        }
        catch {
            if (Test-Path -LiteralPath $outputPath -PathType Leaf) {
                [System.IO.File]::Delete($temporaryPath)
            }
            else {
                throw
            }
        }
    }
    finally {
        if (Test-Path -LiteralPath $temporaryPath -PathType Leaf) {
            try { [System.IO.File]::Delete($temporaryPath) } catch { Write-Verbose 'Could not remove a temporary helper compile output.' }
        }
    }
    if (-not (Test-Path -LiteralPath $outputPath -PathType Leaf)) {
        throw 'The optional Copilot helper did not produce a compiled assembly.'
    }
    return $outputPath
}

function Load-SetupCopilotLoaderAssembly {
    # Loads a compiled helper and its dependency folder into an isolated collectible
    # AssemblyLoadContext when available, otherwise into the default loader on legacy hosts.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseApprovedVerbs', '', Justification = 'The loader keeps the load name beside Compile-SetupCopilotLoaderHelper.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$HelperPath,
        [AllowEmptyString()][string]$DependencyDirectory = ''
    )

    $resolvedHelper = (Resolve-Path -LiteralPath $HelperPath).Path
    $dependencyPaths = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($DependencyDirectory) -and (Test-Path -LiteralPath $DependencyDirectory -PathType Container)) {
        foreach ($file in @(Get-ChildItem -LiteralPath $DependencyDirectory -Filter '*.dll' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            if ($file.FullName -ieq $resolvedHelper) { continue }
            $dependencyPaths.Add($file.FullName)
        }
    }
    $loadContextType = 'System.Runtime.Loader.AssemblyLoadContext' -as [type]
    if ($null -ne $loadContextType) {
        $contextName = 'alm4d-copilot-' + [guid]::NewGuid().ToString('n')
        $constructor = $loadContextType.GetConstructor([Type[]]@([string], [bool]))
        $context = $constructor.Invoke([object[]]@($contextName, $true))
        foreach ($dependencyPath in $dependencyPaths) {
            try {
                [void]$context.LoadFromAssemblyPath($dependencyPath)
            }
            catch {
                Write-Verbose "Could not preload helper dependency '$dependencyPath': $($_.Exception.Message)"
            }
        }
        $assembly = $context.LoadFromAssemblyPath($resolvedHelper)
        return [pscustomobject]@{
            HelperPath   = $resolvedHelper
            LoadContext  = $context
            Assembly     = $assembly
            Collectible  = $true
        }
    }
    $loadedAssembly = [System.Reflection.Assembly]::LoadFrom($resolvedHelper)
    return [pscustomobject]@{
        HelperPath   = $resolvedHelper
        LoadContext  = $null
        Assembly     = $loadedAssembly
        Collectible  = $false
    }
}

function Get-SetupCopilotLoaderAssembly {
    # Compiles the helper source when needed and returns the isolated loaded assembly.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$HelperSource,
        [Parameter(Mandatory)][string]$CompiledDirectory,
        [AllowEmptyString()][string]$DependencyDirectory = '',
        [AllowEmptyString()][string]$ReferenceDirectory = '',
        [string[]]$DefineConstants = @()
    )

    $compiledPath = Compile-SetupCopilotLoaderHelper -SourcePath $HelperSource -CompiledDirectory $CompiledDirectory -DependencyDirectory $DependencyDirectory -ReferenceDirectory $ReferenceDirectory -DefineConstants $DefineConstants
    return (Load-SetupCopilotLoaderAssembly -HelperPath $compiledPath -DependencyDirectory $DependencyDirectory)
}

function Invoke-SetupCopilotLoaderEntryPoint {
    # Runs one helper entry point for the child-process transport and returns its exit code.
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [AllowEmptyString()][string]$HelperSource = '',
        [AllowEmptyString()][string]$EntryType = '',
        [AllowEmptyString()][string]$EntryMethod = '',
        [AllowEmptyString()][string]$DependencyDirectory = '',
        [AllowEmptyString()][string]$ReferenceDirectory = '',
        [AllowEmptyString()][string]$CompiledDirectory = '',
        [string[]]$DefineConstants = @()
    )

    try {
        if ([string]::IsNullOrWhiteSpace($HelperSource) -or [string]::IsNullOrWhiteSpace($EntryType) -or [string]::IsNullOrWhiteSpace($EntryMethod)) {
            throw 'The helper source, entry type and entry method are required.'
        }
        if ([string]::IsNullOrWhiteSpace($CompiledDirectory)) {
            $CompiledDirectory = Join-Path (Split-Path -Parent (Resolve-Path -LiteralPath $HelperSource).Path) 'compiled'
        }
        $loaded = Get-SetupCopilotLoaderAssembly -HelperSource $HelperSource -CompiledDirectory $CompiledDirectory -DependencyDirectory $DependencyDirectory -ReferenceDirectory $ReferenceDirectory -DefineConstants $DefineConstants
        $assembly = $loaded.Assembly
        $type = $assembly.GetType($EntryType, $true)
        $method = $type.GetMethod($EntryMethod, [System.Reflection.BindingFlags]'Public,Static')
        if ($null -eq $method) {
            throw "The helper entry point '$EntryType.$EntryMethod' was not found."
        }
        $helperArgs = @()
        if (-not [string]::IsNullOrWhiteSpace($env:ALM4DATAVERSE_COPILOT_HELPER_ARGS)) {
            $helperArgs = @($env:ALM4DATAVERSE_COPILOT_HELPER_ARGS | ConvertFrom-Json | ForEach-Object { [string]$_ })
        }
        if ($method.GetParameters().Count -eq 0) {
            $result = $method.Invoke($null, $null)
        }
        else {
            $invokeParameters = [object[]]::new(1)
            $invokeParameters[0] = [string[]]$helperArgs
            $result = $method.Invoke($null, $invokeParameters)
        }
        if ($result -is [int]) {
            return [int]$result
        }
        return 0
    }
    catch {
        [Console]::Error.WriteLine($_.Exception.Message)
        return 1
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $exitCode = Invoke-SetupCopilotLoaderEntryPoint -HelperSource $HelperSource -EntryType $EntryType -EntryMethod $EntryMethod -DependencyDirectory $DependencyDirectory -ReferenceDirectory $ReferenceDirectory -CompiledDirectory $CompiledDirectory -DefineConstants $DefineConstants
    exit $exitCode
}
