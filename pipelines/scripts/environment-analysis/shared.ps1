function Get-AnalysisRecordField {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Record,
        [Parameter(Mandatory)][string]$Name
    )

    if ($Record -is [System.Collections.IDictionary] -and $Record.Contains($Name)) {
        return [pscustomobject]@{ Found = $true; Value = $Record[$Name] }
    }

    $attributes = $Record.PSObject.Properties['Attributes']
    if ($null -ne $attributes -and $attributes.Value -is [System.Collections.IDictionary] -and $attributes.Value.Contains($Name)) {
        return [pscustomobject]@{ Found = $true; Value = $attributes.Value[$Name] }
    }

    $property = $Record.PSObject.Properties[$Name]
    if ($null -ne $property) {
        return [pscustomobject]@{ Found = $true; Value = $property.Value }
    }

    return [pscustomobject]@{ Found = $false; Value = $null }
}

function Get-AnalysisDataverseRecordUrl {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyString()][string]$EnvironmentUrl = '',
        [Parameter()][AllowEmptyString()][string]$TableName = '',
        [Parameter()][AllowNull()][object]$RecordId
    )

    $recordGuid = [guid]::Empty
    if ([string]::IsNullOrWhiteSpace($EnvironmentUrl) -or
        $TableName -notmatch '^[A-Za-z][A-Za-z0-9_]*$' -or
        -not [guid]::TryParse([string]$RecordId, [ref]$recordGuid)) {
        return ''
    }

    $environmentUri = $null
    if (-not [uri]::TryCreate($EnvironmentUrl, [System.UriKind]::Absolute, [ref]$environmentUri) -or
        $environmentUri.Scheme -ne 'https') {
        throw 'A valid HTTPS Dataverse URL is required to create record links.'
    }

    $uriBuilder = [System.UriBuilder]::new($environmentUri)
    $uriBuilder.Path = '/main.aspx'
    $uriBuilder.Query = "pagetype=entityrecord&etn=$([uri]::EscapeDataString($TableName))&id=$($recordGuid.ToString('D'))"
    return $uriBuilder.Uri.AbsoluteUri
}

function Get-AnalysisRecordFieldName {
    [OutputType([object[]])]
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Record)

    if ($Record -is [System.Collections.IDictionary]) {
        return @($Record.Keys | ForEach-Object { [string]$_ })
    }

    $attributes = $Record.PSObject.Properties['Attributes']
    if ($null -ne $attributes -and $attributes.Value -is [System.Collections.IDictionary]) {
        $names = [System.Collections.Generic.List[string]]::new()
        foreach ($name in $attributes.Value.Keys) { $names.Add([string]$name) }
        $id = $Record.PSObject.Properties['Id']
        if ($null -ne $id) { $names.Add('Id') }
        return @($names.ToArray() | Sort-Object -Unique)
    }

    return @(
        $Record.PSObject.Properties |
            Where-Object { $_.MemberType -in @('NoteProperty', 'Property', 'AliasProperty') } |
            ForEach-Object { [string]$_.Name }
    )
}

function Get-AnalysisObjectValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowNull()]$InputObject,
        [Parameter(Mandatory)][string]$Name
    )

    if ($null -eq $InputObject) {
        return [pscustomobject]@{ Found = $false; Value = $null }
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in $InputObject.Keys) {
            if ([string]$key -ieq $Name) {
                return [pscustomobject]@{ Found = $true; Value = $InputObject[$key] }
            }
        }
    }
    foreach ($property in @($InputObject.PSObject.Properties)) {
        if ([string]$property.Name -ieq $Name) {
            return [pscustomobject]@{ Found = $true; Value = $property.Value }
        }
    }
    return [pscustomobject]@{ Found = $false; Value = $null }
}

function ConvertTo-AnalysisComparableValue {
    [CmdletBinding()]
    param([AllowNull()]$Value)

    return ConvertTo-Json -InputObject $Value -Depth 20 -Compress
}

function Get-AnalysisDirectoryHashMap {
    [CmdletBinding()]
    [OutputType([System.Collections.Generic.Dictionary[string, string]])]
    param([Parameter(Mandatory)][string]$Path, [switch]$ClassicPowerPagesContent)

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "Content directory was not found: $Path"
    }
    $root = [System.IO.Path]::GetFullPath($Path)
    $hashes = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($file in Get-ChildItem -LiteralPath $root -File -Recurse -Force) {
        if (($file.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Content directory contains a linked or reparse file: $($file.FullName)"
        }
        $relativePath = [System.IO.Path]::GetRelativePath($root, $file.FullName).Replace('\', '/')
        $segments = @($relativePath -split '/')
        if ($segments -contains '.git' -or
            ($ClassicPowerPagesContent -and $segments -contains 'deployment-profiles') -or
            ($ClassicPowerPagesContent -and $relativePath -match '^\.portalconfig/(?:manifest\.yml|.*-manifest\.yml)$')) {
            continue
        }
        $stream = [System.IO.File]::OpenRead($file.FullName)
        $sha256 = [System.Security.Cryptography.SHA256]::Create()
        try {
            $hashes.Add($relativePath, [Convert]::ToHexString($sha256.ComputeHash($stream)))
        }
        finally {
            $sha256.Dispose()
            $stream.Dispose()
        }
    }
    return $hashes
}
