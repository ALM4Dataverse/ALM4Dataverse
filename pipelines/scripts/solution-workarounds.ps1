<#
.SYNOPSIS
    Workarounds for current PAC CLI solution packaging defects.
.DESCRIPTION
    PAC CLI decodes percent-encoded file attachment names in botcomponent.xml when
    unpacking a solution. A name such as references%2FREFERENCE-doc.md becomes a
    references folder, and names containing spaces, commas, hashes or other encoded
    characters are decoded on disk. Packing that source again writes decoded names
    that Dataverse cannot resolve during solution import.

    These helpers use the expected <filedata> value from botcomponent.xml to restore
    the encoded file name in exported source trees and packed solution archives.
    See https://github.com/microsoft/powerplatform-build-tools/issues/1528 and
    https://github.com/microsoft/powerplatform-build-tools/issues/1253.
#>

function Get-AlmWorkaroundSetting {
    <#
    .SYNOPSIS
        Validates workaround settings while keeping enabled defaults.
    .DESCRIPTION
        Missing, null or empty entries use the shipped defaults. Currently
        agentFileAttachmentPaths defaults to true and may be set to false.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable.
    .OUTPUTS
        Hashtable with agentFileAttachmentPaths as a Boolean.
    #>
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][hashtable]$Config)

    $settings = @{ agentFileAttachmentPaths = $true }
    if ($Config.ContainsKey('workarounds') -and $null -ne $Config['workarounds']) {
        $workarounds = $Config['workarounds']
        if ($workarounds -isnot [hashtable]) {
            throw 'workarounds must be a hashtable.'
        }
        if ($workarounds.ContainsKey('agentFileAttachmentPaths')) {
            $value = $workarounds['agentFileAttachmentPaths']
            if ($null -ne $value -and -not ($value -is [string] -and $value -eq '')) {
                $settings['agentFileAttachmentPaths'] = $value
            }
        }
    }
    if ($settings['agentFileAttachmentPaths'] -isnot [bool]) {
        throw 'workarounds.agentFileAttachmentPaths must be $true or $false.'
    }
    return $settings
}

function Get-AlmBotComponentFileAttachmentName {
    <#
    .SYNOPSIS
        Reads the expected filedata name from botcomponent.xml.
    .DESCRIPTION
        The expected value is the encoded file name stored in the solution package
        entry path. Returns an empty string when the document has no filedata element.
        Invalid XML throws because silently skipping its repair would leave an
        unimportable package behind.
    .PARAMETER XmlText
        Contents of a botcomponent.xml document.
    .OUTPUTS
        Expected filedata filename or an empty string.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$XmlText)

    if ([string]::IsNullOrWhiteSpace($XmlText)) {
        return ''
    }
    try {
        [xml]$document = $XmlText
    }
    catch {
        throw "Cannot read botcomponent.xml while repairing agent file attachments: $($_.Exception.Message)"
    }
    $filedataNode = @($document.SelectNodes("//*[local-name()='filedata']")) | Select-Object -First 1
    if ($null -eq $filedataNode) {
        return ''
    }
    return [string]$filedataNode.InnerText
}

function Assert-AlmAgentFileAttachmentName {
    # The expected name must remain a single file directly under filedata so a
    # malformed metadata value cannot escape the solution folder or archive.
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) {
        throw 'Agent file attachment metadata has an empty filedata name.'
    }
    if ($Name -eq '.' -or $Name -eq '..' -or $Name -match '[/\\]') {
        throw "Agent file attachment metadata has an invalid filedata name '$Name'."
    }
}

function ConvertFrom-AlmAgentFileAttachmentName {
    # PAC CLI stores the decoded file name on disk. Uri unescaping maps %2F to
    # a path separator and decodes spaces, commas, hashes and other escapes.
    param([Parameter(Mandatory)][string]$Name)
    try {
        return [System.Uri]::UnescapeDataString($Name)
    }
    catch {
        return $Name
    }
}

function Repair-AlmAgentFileAttachmentSource {
    <#
    .SYNOPSIS
        Restores encoded agent file attachment names in an unpacked solution.
    .DESCRIPTION
        Reads botcomponent.xml to find the expected encoded filedata name and moves
        the decoded file or nested folder back to that name under filedata. Names
        decoded from %2F, %20, %2C, %23 and other escapes are restored, including
        already-flat decoded names. Without metadata, nested files are encoded with
        Uri escaping as a fallback. Already correct layouts are left unchanged.
        Throws instead of overwriting an existing target file.
    .PARAMETER SolutionPath
        Root folder of an unpacked solution.
    .OUTPUTS
        Objects with OldPath and NewPath relative to SolutionPath, one per moved file.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][string]$SolutionPath)

    $root = [System.IO.Path]::GetFullPath($SolutionPath)
    $botcomponentsPath = Join-Path $root 'botcomponents'
    $changes = [System.Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $botcomponentsPath -PathType Container)) {
        return @($changes.ToArray())
    }

    foreach ($componentDirectory in @(Get-ChildItem -LiteralPath $botcomponentsPath -Directory -Force)) {
        $filedataPath = Join-Path $componentDirectory.FullName 'filedata'
        if (-not (Test-Path -LiteralPath $filedataPath -PathType Container)) {
            continue
        }
        $files = @(Get-ChildItem -LiteralPath $filedataPath -File -Recurse -Force)
        $expectedName = ''
        $metadataFile = @(Get-ChildItem -LiteralPath $componentDirectory.FullName -File -Force | Where-Object { $_.Name -ieq 'botcomponent.xml' }) | Select-Object -First 1
        if ($null -ne $metadataFile) {
            $expectedName = Get-AlmBotComponentFileAttachmentName -XmlText (Get-Content -LiteralPath $metadataFile.FullName -Raw)
        }
        if (-not [string]::IsNullOrWhiteSpace($expectedName)) {
            Assert-AlmAgentFileAttachmentName -Name $expectedName
            $decodedExpected = (ConvertFrom-AlmAgentFileAttachmentName -Name $expectedName) -replace '\\', '/'
            $sourceFile = $null
            if ($files.Count -eq 1) {
                $sourceFile = $files[0]
            }
            else {
                $matchingFiles = @($files | Where-Object {
                        $relative = [System.IO.Path]::GetRelativePath($filedataPath, $_.FullName) -replace '\\', '/'
                        $relative -ceq $expectedName -or $relative -ieq $expectedName -or $relative -ceq $decodedExpected -or $relative -ieq $decodedExpected
                    })
                if ($matchingFiles.Count -gt 1) {
                    $matchedPaths = @($matchingFiles | ForEach-Object { [System.IO.Path]::GetRelativePath($filedataPath, $_.FullName) -replace '\\', '/' } | Sort-Object) -join ', '
                    throw "Cannot repair agent file attachment for component '$($componentDirectory.Name)' in solution folder '$root': multiple files match expected filedata name '$expectedName': $matchedPaths."
                }
                $sourceFile = if ($matchingFiles.Count -eq 1) { $matchingFiles[0] } else { $null }
            }
            if ($null -eq $sourceFile) {
                if ($files.Count -gt 0) {
                    throw "Cannot match agent file attachment file for '$expectedName' in solution folder '$root': found $($files.Count) files beneath '$filedataPath'."
                }
                continue
            }
            $relativePath = [System.IO.Path]::GetRelativePath($filedataPath, $sourceFile.FullName) -replace '\\', '/'
            if ($relativePath -ceq $expectedName -or $relativePath -ieq $expectedName) {
                continue
            }
            $destinationPath = Join-Path $filedataPath $expectedName
            if (Test-Path -LiteralPath $destinationPath) {
                throw "Cannot repair agent file attachment '$relativePath' in solution folder '$root': destination '$expectedName' already exists."
            }
            if (-not $PSCmdlet.ShouldProcess($sourceFile.FullName, "Move to $expectedName")) {
                continue
            }
            [System.IO.File]::Move($sourceFile.FullName, $destinationPath)
            $changes.Add([pscustomobject]@{
                    OldPath = "botcomponents/$($componentDirectory.Name)/filedata/$relativePath"
                    NewPath = "botcomponents/$($componentDirectory.Name)/filedata/$expectedName"
                })
        }
        else {
            foreach ($file in $files) {
                $relativePath = ([System.IO.Path]::GetRelativePath($filedataPath, $file.FullName) -replace '\\', '/')
                if (-not $relativePath.Contains('/')) {
                    continue
                }
                $encodedName = [System.Uri]::EscapeDataString($relativePath)
                $destinationPath = Join-Path $filedataPath $encodedName
                if (Test-Path -LiteralPath $destinationPath) {
                    throw "Cannot repair agent file attachment '$relativePath' in solution folder '$root': destination '$encodedName' already exists."
                }
                if (-not $PSCmdlet.ShouldProcess($file.FullName, "Move to $encodedName")) {
                    continue
                }
                [System.IO.File]::Move($file.FullName, $destinationPath)
                $changes.Add([pscustomobject]@{
                        OldPath = "botcomponents/$($componentDirectory.Name)/filedata/$relativePath"
                        NewPath = "botcomponents/$($componentDirectory.Name)/filedata/$encodedName"
                    })
            }
        }
        if (-not $WhatIfPreference) {
            $directories = @(Get-ChildItem -LiteralPath $filedataPath -Directory -Recurse -Force | Sort-Object { $_.FullName.Length } -Descending)
            foreach ($directory in $directories) {
                if (@(Get-ChildItem -LiteralPath $directory.FullName -Force).Count -eq 0) {
                    [System.IO.Directory]::Delete($directory.FullName, $false)
                }
            }
        }
    }
    return @($changes.ToArray())
}

function Repair-AlmAgentFileAttachmentPackage {
    <#
    .SYNOPSIS
        Restores encoded agent file attachment entry names in a solution package.
    .DESCRIPTION
        Reads each botcomponents/<component>/botcomponent.xml entry to find the
        expected encoded filedata name and renames the decoded package entry to that
        name. This repairs nested %2F folders and decoded spaces, commas, hashes and
        other escaped characters. Other entries are copied unchanged to a replacement
        archive that replaces the original only after it has been written successfully.
        Throws when the target entry name already exists so no content is overwritten.
    .PARAMETER PackagePath
        Path to a managed or unmanaged solution ZIP.
    .OUTPUTS
        Objects with OldPath and NewPath for each renamed archive entry.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][string]$PackagePath)

    $fullPath = [System.IO.Path]::GetFullPath($PackagePath)
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        throw "Solution package '$fullPath' was not found."
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    if (-not $PSCmdlet.ShouldProcess($fullPath, 'Repair agent file attachment entry names')) {
        return @()
    }

    $sourceArchive = [System.IO.Compression.ZipFile]::OpenRead($fullPath)
    $temporaryArchivePath = Join-Path (Split-Path -Parent $fullPath) ".$([guid]::NewGuid().ToString('N')).agentfileattachments.zip"
    $outputArchive = $null
    $outputStream = $null
    try {
        $existingNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $filedataByComponent = @{}
        $metadataByComponent = @{}
        foreach ($entry in $sourceArchive.Entries) {
            $normalizedName = $entry.FullName -replace '\\', '/'
            [void]$existingNames.Add($normalizedName)
            $metadataMatch = [regex]::Match($normalizedName, '^botcomponents/(?<component>[^/]+)/botcomponent\.xml$', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            if ($metadataMatch.Success) {
                $reader = [System.IO.StreamReader]::new($entry.Open())
                try {
                    $xmlText = $reader.ReadToEnd()
                }
                finally {
                    $reader.Dispose()
                }
                $expectedName = Get-AlmBotComponentFileAttachmentName -XmlText $xmlText
                if (-not [string]::IsNullOrWhiteSpace($expectedName)) {
                    $metadataByComponent[$metadataMatch.Groups['component'].Value] = $expectedName
                }
                continue
            }
            $filedataMatch = [regex]::Match($normalizedName, '^botcomponents/(?<component>[^/]+)/filedata/(?<relative>.+)$', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            if ($filedataMatch.Success -and -not $normalizedName.EndsWith('/')) {
                $component = $filedataMatch.Groups['component'].Value
                if (-not $filedataByComponent.ContainsKey($component)) {
                    $filedataByComponent[$component] = [System.Collections.Generic.List[object]]::new()
                }
                $filedataByComponent[$component].Add([pscustomobject]@{
                        EntryName = $entry.FullName
                        NormalizedName = $normalizedName
                        RelativePath = $filedataMatch.Groups['relative'].Value
                    })
            }
        }

        $renames = @{}
        $changes = [System.Collections.Generic.List[object]]::new()
        foreach ($component in $filedataByComponent.Keys) {
            $componentEntries = @($filedataByComponent[$component])
            $expectedName = if ($metadataByComponent.ContainsKey($component)) { [string]$metadataByComponent[$component] } else { '' }
            if (-not [string]::IsNullOrWhiteSpace($expectedName)) {
                Assert-AlmAgentFileAttachmentName -Name $expectedName
                $decodedExpected = (ConvertFrom-AlmAgentFileAttachmentName -Name $expectedName) -replace '\\', '/'
                $matched = $false
                if ($componentEntries.Count -eq 1) {
                    $entryPlan = $componentEntries[0]
                    if ($entryPlan.RelativePath -cne $expectedName -and $entryPlan.RelativePath -ine $expectedName) {
                        $newName = $entryPlan.NormalizedName.Substring(0, $entryPlan.NormalizedName.Length - $entryPlan.RelativePath.Length) + $expectedName
                        $renames[$entryPlan.EntryName] = $newName
                        $changes.Add([pscustomobject]@{
                                OldPath = $entryPlan.NormalizedName
                                NewPath = $newName
                            })
                    }
                    $matched = $true
                }
                else {
                    foreach ($entryPlan in $componentEntries) {
                        if ($entryPlan.RelativePath -ceq $expectedName -or $entryPlan.RelativePath -ieq $expectedName) {
                            $matched = $true
                            continue
                        }
                        if ($entryPlan.RelativePath -ceq $decodedExpected -or $entryPlan.RelativePath -ieq $decodedExpected) {
                            $newName = $entryPlan.NormalizedName.Substring(0, $entryPlan.NormalizedName.Length - $entryPlan.RelativePath.Length) + $expectedName
                            $renames[$entryPlan.EntryName] = $newName
                            $changes.Add([pscustomobject]@{
                                    OldPath = $entryPlan.NormalizedName
                                    NewPath = $newName
                                })
                            $matched = $true
                        }
                    }
                }
                if (-not $matched) {
                    throw "Cannot match agent file attachment entries for component '$component' in '$fullPath' to expected filedata name '$expectedName'."
                }
            }
            else {
                foreach ($entryPlan in $componentEntries) {
                    if (-not $entryPlan.RelativePath.Contains('/')) {
                        continue
                    }
                    $encodedName = [System.Uri]::EscapeDataString($entryPlan.RelativePath)
                    $newName = $entryPlan.NormalizedName.Substring(0, $entryPlan.NormalizedName.Length - $entryPlan.RelativePath.Length) + $encodedName
                    $renames[$entryPlan.EntryName] = $newName
                    $changes.Add([pscustomobject]@{
                            OldPath = $entryPlan.NormalizedName
                            NewPath = $newName
                        })
                }
            }
        }
        if ($changes.Count -eq 0) {
            return @()
        }

        $targetNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($change in $changes) {
            if ($existingNames.Contains($change.NewPath)) {
                throw "Cannot repair agent file attachment '$($change.OldPath)' in '$fullPath': entry '$($change.NewPath)' already exists."
            }
            if (-not $targetNames.Add($change.NewPath)) {
                throw "Cannot repair agent file attachment '$($change.OldPath)' in '$fullPath': another entry also maps to '$($change.NewPath)'."
            }
        }

        $outputStream = [System.IO.File]::Open(
            $temporaryArchivePath,
            [System.IO.FileMode]::CreateNew,
            [System.IO.FileAccess]::ReadWrite,
            [System.IO.FileShare]::None
        )
        $outputArchive = [System.IO.Compression.ZipArchive]::new(
            $outputStream,
            [System.IO.Compression.ZipArchiveMode]::Create,
            $false
        )
        foreach ($entry in $sourceArchive.Entries) {
            $targetName = if ($renames.ContainsKey($entry.FullName)) { [string]$renames[$entry.FullName] } else { $entry.FullName }
            $newEntry = $outputArchive.CreateEntry($targetName, [System.IO.Compression.CompressionLevel]::Optimal)
            $newEntry.LastWriteTime = $entry.LastWriteTime
            $newEntry.ExternalAttributes = $entry.ExternalAttributes
            if (-not $entry.FullName.EndsWith('/')) {
                $sourceStream = $entry.Open()
                try {
                    $destinationStream = $newEntry.Open()
                    try {
                        $sourceStream.CopyTo($destinationStream)
                    }
                    finally {
                        $destinationStream.Dispose()
                    }
                }
                finally {
                    $sourceStream.Dispose()
                }
            }
        }

        $outputArchive.Dispose()
        $outputArchive = $null
        $outputStream.Dispose()
        $outputStream = $null
        $sourceArchive.Dispose()
        $sourceArchive = $null
        [System.IO.File]::Move($temporaryArchivePath, $fullPath, $true)
        return @($changes.ToArray())
    }
    finally {
        if ($null -ne $outputArchive) {
            $outputArchive.Dispose()
        }
        if ($null -ne $outputStream) {
            $outputStream.Dispose()
        }
        if ($null -ne $sourceArchive) {
            $sourceArchive.Dispose()
        }
        if (Test-Path -LiteralPath $temporaryArchivePath -PathType Leaf) {
            Remove-Item -LiteralPath $temporaryArchivePath -Force
        }
    }
}
