<#
.SYNOPSIS
    Helpers for deploying Dataverse plug-in managed identities.
.DESCRIPTION
    Validates the optional solutions.managedIdentities configuration, inspects and
    patches the managed identity component inside packed solution archives, computes
    the Power Platform federated identity credential values, and verifies the
    deployed record and component binding.

    The feature treats the managed identity as a solution component. It never creates
    or updates the record through the Web API after import, so downstream environments
    keep a managed layer instead of gaining an unmanaged one.
#>

function Test-AlmManagedIdentityIdentifierShape {
    <#
    .SYNOPSIS
        Returns whether a configured identifier is a GUID or one environment placeholder.
    .DESCRIPTION
        Application and tenant IDs may be literal GUIDs or a single $(NAME) token.
        Filtered Liquid placeholders are rejected so the deployment value is always a
        plain GUID after expansion. BUILD validates the shape without requiring the
        target environment variables.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Value
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $false
    }

    $parsedGuid = [guid]::Empty
    if ([guid]::TryParse($Value, [ref]$parsedGuid)) {
        return $true
    }

    return $Value -match '^\$\([A-Za-z_][A-Za-z0-9_]*\)$'
}

function Get-AlmManagedIdentityObjectValue {
    <#
    .SYNOPSIS
        Reads an optional property from an object or dictionary.
    .DESCRIPTION
        Dataverse records are PSCustomObjects while deployment descriptors can be
        hashtables. A missing property returns $null under StrictMode instead of
        throwing, so verification can fail with its own message.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowNull()]$InputObject,
        [Parameter(Mandatory)][string]$Name
    )

    if ($null -eq $InputObject) {
        return $null
    }
    if ($InputObject -is [System.Collections.IDictionary]) {
        if ($InputObject.Contains($Name)) {
            return $InputObject[$Name]
        }
        return $null
    }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($null -eq $property) {
        return $null
    }
    return $property.Value
}

function Get-AlmManagedIdentityConfiguration {
    <#
    .SYNOPSIS
        Validates and normalizes the optional managedIdentities settings.
    .DESCRIPTION
        A missing or null solutions.managedIdentities value disables the feature for
        that solution. A present array opts in: every managed identity component in
        the solution must have one entry, and every entry must match a component.
        Returns a flat entry list plus the solutions that opted in.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable.
    .OUTPUTS
        Object with Entries, ConfiguredSolutions and HasConfiguration.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the normalized managed identity configuration as one collection.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config
    )

    $entries = [System.Collections.Generic.List[object]]::new()
    $configuredSolutions = [System.Collections.Generic.List[string]]::new()
    $names = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $hasConfiguration = $false

    if (-not $Config.Contains('solutions') -or $null -eq $Config['solutions']) {
        return [pscustomobject]@{
            Entries             = @()
            ConfiguredSolutions = @()
            HasConfiguration    = $false
        }
    }
    if ($Config['solutions'] -isnot [array]) {
        throw 'The solutions setting must be an array.'
    }

    $allowedKeys = @(
        'name', 'applicationId', 'tenantId', 'certificatePath', 'certificateType',
        'component', 'version', 'federatedCredentialCheck'
    )
    $allowedComponentKeys = @('type', 'name')
    $allowedCheckModes = @('off', 'warn', 'error')

    foreach ($solution in $Config['solutions']) {
        if ($solution -isnot [System.Collections.IDictionary]) {
            throw 'Each solutions entry must be a hashtable.'
        }
        if (-not $solution.Contains('managedIdentities') -or $null -eq $solution['managedIdentities']) {
            continue
        }

        $hasConfiguration = $true
        $solutionName = [string]$solution['name']
        if ([string]::IsNullOrWhiteSpace($solutionName)) {
            throw 'A solution with managedIdentities must have a non-empty name.'
        }
        $configuredSolutions.Add($solutionName)

        if ($solution['managedIdentities'] -isnot [array]) {
            throw "managedIdentities for solution '$solutionName' must be an array; wrap a single entry in @()."
        }

        $index = 0
        foreach ($item in $solution['managedIdentities']) {
            $index++
            $entryLabel = "managedIdentities entry $index for solution '$solutionName'"
            if ($item -isnot [System.Collections.IDictionary]) {
                throw "$entryLabel must be a hashtable."
            }

            $unknownKeys = @($item.Keys | Where-Object { [string]$_ -notin $allowedKeys })
            if ($unknownKeys.Count -gt 0) {
                throw "$entryLabel has unknown properties: $($unknownKeys -join ', '). Supported properties: $($allowedKeys -join ', ')."
            }

            $name = ([string]$item['name']).Trim()
            if ([string]::IsNullOrWhiteSpace($name)) {
                throw "$entryLabel must have a non-empty name matching the managedidentity record."
            }
            if ($name.Length -gt 100) {
                throw "$entryLabel name '$name' exceeds the 100-character managedidentity name limit."
            }
            if (-not $names.Add($name)) {
                throw "Managed identity name '$name' is configured more than once. Each managedidentity record must have one deployment entry."
            }

            $applicationId = [string]$item['applicationId']
            if (-not (Test-AlmManagedIdentityIdentifierShape -Value $applicationId)) {
                throw "$entryLabel property 'applicationId' must be a GUID or a single `$(ENV_VAR) placeholder."
            }

            $tenantId = ''
            if ($item.Contains('tenantId') -and $null -ne $item['tenantId']) {
                $tenantId = [string]$item['tenantId']
                if (-not (Test-AlmManagedIdentityIdentifierShape -Value $tenantId)) {
                    throw "$entryLabel property 'tenantId' must be a GUID or a single `$(ENV_VAR) placeholder."
                }
            }

            $certificatePath = ''
            if ($item.Contains('certificatePath') -and $null -ne $item['certificatePath']) {
                $certificatePath = ([string]$item['certificatePath']).Trim()
                if ([string]::IsNullOrWhiteSpace($certificatePath)) {
                    throw "$entryLabel property 'certificatePath' must be a non-empty path when supplied."
                }
                $extension = [System.IO.Path]::GetExtension($certificatePath)
                if ($extension -in @('.pfx', '.p12')) {
                    throw "$entryLabel property 'certificatePath' must point to a public certificate (.cer, .crt or .der), not a private-key container. Keep the .pfx outside the repository."
                }
            }

            $certificateType = 'TrustedIssuer'
            if ($item.Contains('certificateType') -and -not [string]::IsNullOrWhiteSpace([string]$item['certificateType'])) {
                $configuredCertificateType = [string]$item['certificateType']
                if ($configuredCertificateType -ieq 'TrustedIssuer') {
                    $certificateType = 'TrustedIssuer'
                }
                elseif ($configuredCertificateType -ieq 'SelfSigned') {
                    $certificateType = 'SelfSigned'
                }
                else {
                    throw "$entryLabel property 'certificateType' must be 'TrustedIssuer' or 'SelfSigned'; received '$configuredCertificateType'."
                }
            }

            $version = $null
            if ($item.Contains('version') -and $null -ne $item['version']) {
                $versionValue = 0
                if (-not [int]::TryParse([string]$item['version'], [ref]$versionValue) -or $versionValue -lt 0 -or $versionValue -gt 2) {
                    throw "$entryLabel property 'version' must be 0, 1 or 2."
                }
                $version = $versionValue
            }

            $componentType = ''
            $componentName = ''
            if ($item.Contains('component') -and $null -ne $item['component']) {
                $component = $item['component']
                if ($component -isnot [System.Collections.IDictionary]) {
                    throw "$entryLabel property 'component' must be a hashtable with type and name."
                }
                $unknownComponentKeys = @($component.Keys | Where-Object { [string]$_ -notin $allowedComponentKeys })
                if ($unknownComponentKeys.Count -gt 0) {
                    throw "$entryLabel property 'component' has unknown properties: $($unknownComponentKeys -join ', ')."
                }
                $configuredComponentType = [string]$component['type']
                if ($configuredComponentType -ieq 'PluginPackage') {
                    $componentType = 'PluginPackage'
                }
                elseif ($configuredComponentType -ieq 'PluginAssembly') {
                    $componentType = 'PluginAssembly'
                }
                else {
                    throw "$entryLabel property 'component.type' must be 'PluginPackage' or 'PluginAssembly'."
                }
                $componentName = ([string]$component['name']).Trim()
                if ([string]::IsNullOrWhiteSpace($componentName)) {
                    throw "$entryLabel property 'component.name' must be the package unique name or assembly name."
                }
            }

            $checkMode = 'warn'
            if ($item.Contains('federatedCredentialCheck') -and -not [string]::IsNullOrWhiteSpace([string]$item['federatedCredentialCheck'])) {
                $configuredCheckMode = [string]$item['federatedCredentialCheck']
                if ($configuredCheckMode -notin $allowedCheckModes) {
                    throw "$entryLabel property 'federatedCredentialCheck' must be 'off', 'warn' or 'error'; received '$configuredCheckMode'."
                }
                $checkMode = $configuredCheckMode
            }

            $entries.Add([pscustomobject]@{
                    SolutionName             = $solutionName
                    Name                     = $name
                    ApplicationId            = $applicationId
                    TenantId                 = $tenantId
                    CertificatePath          = $certificatePath
                    CertificateType          = $certificateType
                    Version                  = $version
                    ComponentType            = $componentType
                    ComponentName            = $componentName
                    FederatedCredentialCheck = $checkMode
                })
        }
    }

    return [pscustomobject]@{
        Entries             = @($entries.ToArray())
        ConfiguredSolutions = @($configuredSolutions.ToArray())
        HasConfiguration    = $hasConfiguration
    }
}

function Test-AlmManagedIdentitySolutionConfigured {
    <#
    .SYNOPSIS
        Returns whether a solution opted into managed identity validation.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable.
    .PARAMETER SolutionName
        Solution unique name.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$SolutionName
    )

    $configuration = Get-AlmManagedIdentityConfiguration -Config $Config
    return @($configuration.ConfiguredSolutions | Where-Object { $_ -ieq $SolutionName }).Count -gt 0
}

function Get-AlmManagedIdentityEntriesForSolution {
    <#
    .SYNOPSIS
        Returns the managed identity entries configured for one solution.
    .PARAMETER Configuration
        Output of Get-AlmManagedIdentityConfiguration.
    .PARAMETER SolutionName
        Solution unique name.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]$Configuration,
        [Parameter(Mandatory)][string]$SolutionName
    )

    return @($Configuration.Entries | Where-Object { $_.SolutionName -ieq $SolutionName })
}

function Resolve-AlmManagedIdentityValue {
    <#
    .SYNOPSIS
        Expands environment placeholders in one managed identity setting.
    .PARAMETER Value
        Configured literal or $(ENV_VAR) value.
    .PARAMETER SettingName
        Setting path used in error messages.
    .PARAMETER Config
        Merged configuration used to resolve the optional DotLiquid version.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Value,
        [Parameter(Mandatory)][string]$SettingName,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config
    )

    $liquidVersion = '2.3.260'
    if ($Config.Contains('nugetDependencies') -and $Config['nugetDependencies'] -is [System.Collections.IDictionary]) {
        $dependencies = $Config['nugetDependencies']
        if ($dependencies.Contains('DotLiquid') -and -not [string]::IsNullOrWhiteSpace([string]$dependencies['DotLiquid'])) {
            $liquidVersion = [string]$dependencies['DotLiquid']
        }
    }

    return [string](Resolve-ConfiguredSettingValue -Value $Value -SettingMapName 'managedIdentities' -SettingName $SettingName -LiquidVersion $liquidVersion)
}

function Resolve-AlmManagedIdentityGuid {
    <#
    .SYNOPSIS
        Resolves and validates one GUID-valued managed identity setting.
    .DESCRIPTION
        Expands the placeholder and requires a GUID. A missing variable fails with
        the setting path so the target environment can supply the value.
    #>
    [CmdletBinding()]
    [OutputType([guid])]
    param(
        [Parameter(Mandatory)][string]$Value,
        [Parameter(Mandatory)][string]$SettingName,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config
    )

    $resolved = Resolve-AlmManagedIdentityValue -Value $Value -SettingName $SettingName -Config $Config
    $parsedGuid = [guid]::Empty
    if (-not [guid]::TryParse($resolved, [ref]$parsedGuid)) {
        throw "Managed identity setting '$SettingName' resolved to '$resolved', which is not a GUID. Supply the target environment's application or tenant ID."
    }

    return $parsedGuid
}

function Get-AlmManagedIdentityCertificateInfo {
    <#
    .SYNOPSIS
        Loads a public signing certificate and computes its FIC hash material.
    .DESCRIPTION
        Version 2 trusted-issuer credentials hash the exact X509Certificate2 issuer
        and subject DN strings. Self-signed credentials use the lowercase hexadecimal
        SHA-256 of the certificate DER bytes. No private key is read or logged.
    .PARAMETER CertificatePath
        Path to a public certificate file.
    .PARAMETER CertificateType
        TrustedIssuer or SelfSigned.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$CertificatePath,
        [Parameter(Mandatory)][ValidateSet('TrustedIssuer', 'SelfSigned')][string]$CertificateType
    )

    $fullPath = [System.IO.Path]::GetFullPath($CertificatePath)
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        throw "Managed identity signing certificate '$fullPath' was not found."
    }

    $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($fullPath)
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try {
        $issuerHash = $null
        $subjectHash = $null
        $certificateHash = $null
        if ($CertificateType -eq 'TrustedIssuer') {
            $issuerHash = ConvertTo-AlmBase64Url -Bytes $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($certificate.Issuer))
            $subjectHash = ConvertTo-AlmBase64Url -Bytes $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($certificate.Subject))
        }
        else {
            $certificateHash = [Convert]::ToHexString($sha256.ComputeHash($certificate.RawData)).ToLowerInvariant()
        }

        return [pscustomobject]@{
            Thumbprint      = $certificate.Thumbprint
            Subject         = $certificate.Subject
            Issuer          = $certificate.Issuer
            CertificateType = $CertificateType
            IssuerHash      = $issuerHash
            SubjectHash     = $subjectHash
            CertificateHash = $certificateHash
            NotAfter        = $certificate.NotAfter
        }
    }
    finally {
        $sha256.Dispose()
        $certificate.Dispose()
    }
}

function ConvertTo-AlmBase64Url {
    <#
    .SYNOPSIS
        Converts bytes to unpadded URL-safe Base64.
    .PARAMETER Bytes
        Bytes to encode.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][byte[]]$Bytes
    )

    return [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

function Get-AlmFederatedIdentityDescriptor {
    <#
    .SYNOPSIS
        Builds the federated identity credential values for one environment.
    .DESCRIPTION
        The environment ID is the Power Platform environment GUID, not the Dataverse
        organization ID. The tenant is encoded from its GUID bytes, matching the
        platform's subject format.
    .PARAMETER TenantId
        Entra tenant GUID.
    .PARAMETER EnvironmentId
        Power Platform environment GUID.
    .PARAMETER CertificateType
        TrustedIssuer or SelfSigned.
    .PARAMETER IssuerHash
        Base64URL SHA-256 of the certificate issuer DN for trusted issuers.
    .PARAMETER SubjectHash
        Base64URL SHA-256 of the certificate subject DN for trusted issuers.
    .PARAMETER CertificateHash
        Lowercase hexadecimal SHA-256 of the certificate DER bytes for self-signed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter(Mandatory)][string]$EnvironmentId,
        [Parameter(Mandatory)][ValidateSet('TrustedIssuer', 'SelfSigned')][string]$CertificateType,
        [Parameter()][AllowNull()][string]$IssuerHash,
        [Parameter()][AllowNull()][string]$SubjectHash,
        [Parameter()][AllowNull()][string]$CertificateHash
    )

    $tenantGuid = [guid]::Empty
    if (-not [guid]::TryParse($TenantId, [ref]$tenantGuid)) {
        throw "Managed identity tenant ID '$TenantId' is not a GUID."
    }
    $environmentGuid = [guid]::Empty
    if (-not [guid]::TryParse($EnvironmentId, [ref]$environmentGuid)) {
        throw "Managed identity environment ID '$EnvironmentId' is not a GUID."
    }

    $encodedTenantId = ConvertTo-AlmBase64Url -Bytes $tenantGuid.ToByteArray()
    $prefix = "/eid1/c/pub/t/$encodedTenantId/a/qzXoWDkuqUa3l6zM5mM0Rw/n/plugin/e/$($environmentGuid.ToString())"
    $subject = if ($CertificateType -eq 'TrustedIssuer') {
        if ([string]::IsNullOrWhiteSpace($IssuerHash) -or [string]::IsNullOrWhiteSpace($SubjectHash)) {
            throw 'Trusted-issuer federated identity credentials require both issuer and subject hashes.'
        }
        "$prefix/i/$IssuerHash/s/$SubjectHash"
    }
    else {
        if ([string]::IsNullOrWhiteSpace($CertificateHash)) {
            throw 'Self-signed federated identity credentials require the certificate hash.'
        }
        "$prefix/h/$CertificateHash"
    }

    return [pscustomobject]@{
        Issuer          = "https://login.microsoftonline.com/$($tenantGuid.ToString())/v2.0"
        Audience        = 'api://AzureADTokenExchange'
        Subject         = $subject
        EncodedTenantId = $encodedTenantId
        EnvironmentId   = $environmentGuid.ToString()
    }
}

function Read-AlmSolutionCustomizationsDocument {
    <#
    .SYNOPSIS
        Reads customizations.xml from a packed solution archive.
    .PARAMETER PackagePath
        Solution ZIP path.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$PackagePath
    )

    $fullPath = [System.IO.Path]::GetFullPath($PackagePath)
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        throw "Solution package '$fullPath' was not found."
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    $archive = [System.IO.Compression.ZipFile]::OpenRead($fullPath)
    try {
        $entry = @($archive.Entries | Where-Object { $_.FullName -ieq 'customizations.xml' }) | Select-Object -First 1
        if ($null -eq $entry) {
            throw "Solution package '$fullPath' does not contain customizations.xml."
        }
        $entryName = $entry.FullName
        $reader = [System.IO.StreamReader]::new($entry.Open())
        try {
            $text = $reader.ReadToEnd()
        }
        finally {
            $reader.Dispose()
        }
    }
    finally {
        $archive.Dispose()
    }

    $document = [System.Xml.XmlDocument]::new()
    $document.PreserveWhitespace = $true
    $document.LoadXml($text)

    return [pscustomobject]@{
        Document  = $document
        EntryName = $entryName
        Text      = $text
    }
}

function Get-AlmManagedIdentityElementValue {
    <#
    .SYNOPSIS
        Returns a direct child element's trimmed text.
    .PARAMETER Element
        Parent XML element.
    .PARAMETER LocalName
        Case-insensitive child element name.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Xml.XmlNode]$Element,
        [Parameter(Mandatory)][string]$LocalName
    )

    foreach ($child in @($Element.ChildNodes)) {
        if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element -and $child.LocalName -ieq $LocalName) {
            return ([string]$child.InnerText).Trim()
        }
    }

    return ''
}

function Get-AlmManagedIdentityNodes {
    <#
    .SYNOPSIS
        Returns managedidentity records from a parsed customizations document.
    .PARAMETER Document
        Parsed customizations.xml document.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the managedidentity collection from one document.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Xml.XmlDocument]$Document
    )

    $nodes = @($Document.SelectNodes("//*[local-name()='managedidentities' or local-name()='ManagedIdentities']/*[local-name()='managedidentity' or local-name()='ManagedIdentity']"))
    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($node in $nodes) {
        $idAttribute = $node.GetAttribute('managedidentityid')
        if ([string]::IsNullOrWhiteSpace($idAttribute)) {
            $idAttribute = Get-AlmManagedIdentityElementValue -Element $node -LocalName 'managedidentityid'
        }
        $versionText = Get-AlmManagedIdentityElementValue -Element $node -LocalName 'version'
        $versionValue = $null
        if (-not [string]::IsNullOrWhiteSpace($versionText)) {
            $parsedVersion = 0
            if ([int]::TryParse($versionText, [ref]$parsedVersion)) {
                $versionValue = $parsedVersion
            }
        }
        # A missing or malformed option must not look like a valid zero. The checks
        # below reject the sentinel so an incomplete exported record fails BUILD.
        $credentialSource = -1
        $parsedOption = 0
        if ([int]::TryParse((Get-AlmManagedIdentityElementValue -Element $node -LocalName 'credentialsource'), [ref]$parsedOption)) {
            $credentialSource = $parsedOption
        }
        $subjectScope = -1
        $parsedOption = 0
        if ([int]::TryParse((Get-AlmManagedIdentityElementValue -Element $node -LocalName 'subjectscope'), [ref]$parsedOption)) {
            $subjectScope = $parsedOption
        }
        $identityType = -1
        $parsedOption = 0
        if ([int]::TryParse((Get-AlmManagedIdentityElementValue -Element $node -LocalName 'identitytype'), [ref]$parsedOption)) {
            $identityType = $parsedOption
        }
        $stateCode = -1
        $parsedOption = 0
        if ([int]::TryParse((Get-AlmManagedIdentityElementValue -Element $node -LocalName 'statecode'), [ref]$parsedOption)) {
            $stateCode = $parsedOption
        }

        $results.Add([pscustomobject]@{
                Name              = Get-AlmManagedIdentityElementValue -Element $node -LocalName 'name'
                ManagedIdentityId = $idAttribute
                ApplicationId     = Get-AlmManagedIdentityElementValue -Element $node -LocalName 'applicationid'
                TenantId          = Get-AlmManagedIdentityElementValue -Element $node -LocalName 'tenantid'
                CredentialSource  = $credentialSource
                SubjectScope      = $subjectScope
                IdentityType      = $identityType
                StateCode         = $stateCode
                Version           = $versionValue
                Node              = $node
            })
    }

    return @($results.ToArray())
}

function Get-AlmManagedIdentityComponentNodes {
    <#
    .SYNOPSIS
        Returns plug-in package and assembly bindings from a customizations document.
    .PARAMETER Document
        Parsed customizations.xml document.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the component binding collection from one document.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Xml.XmlDocument]$Document
    )

    $results = [System.Collections.Generic.List[object]]::new()

    foreach ($node in @($Document.SelectNodes("//*[local-name()='pluginpackage' or local-name()='PluginPackage']"))) {
        $name = $node.GetAttribute('uniquename')
        if ([string]::IsNullOrWhiteSpace($name)) {
            $name = Get-AlmManagedIdentityElementValue -Element $node -LocalName 'uniquename'
        }
        if ([string]::IsNullOrWhiteSpace($name)) {
            $name = Get-AlmManagedIdentityElementValue -Element $node -LocalName 'name'
        }
        $identityNode = $node.SelectSingleNode(".//*[local-name()='managedidentityid']")
        $identityId = if ($null -ne $identityNode) { ([string]$identityNode.InnerText).Trim() } else { '' }
        $results.Add([pscustomobject]@{
                Type       = 'PluginPackage'
                Name       = $name
                SimpleName = $name
                IdentityId = $identityId
            })
    }

    foreach ($node in @($Document.SelectNodes("//*[local-name()='PluginAssembly' or local-name()='pluginassembly']"))) {
        $fullName = $node.GetAttribute('FullName')
        if ([string]::IsNullOrWhiteSpace($fullName)) {
            $fullName = Get-AlmManagedIdentityElementValue -Element $node -LocalName 'FullName'
        }
        $simpleName = if ([string]::IsNullOrWhiteSpace($fullName)) { '' } else { ($fullName -split ',')[0].Trim() }
        if ([string]::IsNullOrWhiteSpace($simpleName)) {
            $fileName = Get-AlmManagedIdentityElementValue -Element $node -LocalName 'FileName'
            if (-not [string]::IsNullOrWhiteSpace($fileName)) {
                $simpleName = [System.IO.Path]::GetFileNameWithoutExtension($fileName)
            }
        }
        $results.Add([pscustomobject]@{
                Type       = 'PluginAssembly'
                Name       = $fullName
                SimpleName = $simpleName
                IdentityId = Get-AlmManagedIdentityElementValue -Element $node -LocalName 'ManagedIdentityId'
            })
    }

    return @($results.ToArray())
}

function Test-AlmManagedIdentityPackage {
    <#
    .SYNOPSIS
        Validates one solution package against the configured managed identities.
    .DESCRIPTION
        Requires a matching managedidentity for every configured entry and a binding
        for every record. A present configuration with no entries asserts that the
        package contains no managed identity components. The function does not patch
        the package.
    .PARAMETER PackagePath
        Solution ZIP path.
    .PARAMETER SolutionName
        Solution unique name used in error messages.
    .PARAMETER Entries
        Normalized entries for this solution.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Validates the managed identity components of one solution package.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$PackagePath,
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter()][AllowEmptyCollection()][object[]]$Entries = @()
    )

    $customizations = Read-AlmSolutionCustomizationsDocument -PackagePath $PackagePath
    $identities = @(Get-AlmManagedIdentityNodes -Document $customizations.Document)
    $components = @(Get-AlmManagedIdentityComponentNodes -Document $customizations.Document)
    foreach ($component in $components) {
        if ([string]::IsNullOrWhiteSpace((ConvertTo-AlmGuidString -Value $component.IdentityId))) {
            throw "Solution '$SolutionName' has a $($component.Type) component '$($component.Name)' with no valid managedidentityid binding. Re-export the solution with the binding."
        }
    }

    if ($Entries.Count -eq 0) {
        if ($identities.Count -gt 0) {
            throw "Solution '$SolutionName' contains managed identity '$($identities[0].Name)' but has no managedIdentities entries. Add one so deployment cannot use the development application ID."
        }
        return [pscustomobject]@{
            PackagePath  = $PackagePath
            SolutionName = $SolutionName
            Identities   = @()
            Components   = @()
            Entries      = @()
        }
    }

    $matchedNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $Entries) {
        $identityMatches = @($identities | Where-Object { $_.Name -ieq $entry.Name })
        if ($identityMatches.Count -eq 0) {
            throw "Managed identity '$($entry.Name)' from managedIdentities is not in solution '$SolutionName'. Add the record to the solution in DEV and export again."
        }
        if ($identityMatches.Count -gt 1) {
            throw "Solution '$SolutionName' contains $($identityMatches.Count) managed identity records named '$($entry.Name)'. Names must be unique for deployment."
        }
        $identity = $identityMatches[0]
        [void]$matchedNames.Add($entry.Name)

        if ($identity.CredentialSource -ne 2) {
            throw "Managed identity '$($entry.Name)' in solution '$SolutionName' uses credentialsource $($identity.CredentialSource). Managed deployment supports only 2 (IsManaged)."
        }
        if ($identity.SubjectScope -ne 1) {
            throw "Managed identity '$($entry.Name)' in solution '$SolutionName' uses subjectscope $($identity.SubjectScope). Use 1 (EnvironmentScope) for per-environment federated credentials."
        }
        if ($identity.IdentityType -ne 0) {
            throw "Managed identity '$($entry.Name)' in solution '$SolutionName' uses identitytype $($identity.IdentityType). This feature supports App Registration (0); agent identities are not supported."
        }
        if ($identity.StateCode -ne 0) {
            throw "Managed identity '$($entry.Name)' in solution '$SolutionName' is inactive or has no valid statecode. Activate the record in DEV and export again."
        }
        $clientSecret = Get-AlmManagedIdentityElementValue -Element $identity.Node -LocalName 'clientsecret'
        if (-not [string]::IsNullOrWhiteSpace($clientSecret)) {
            throw "Managed identity '$($entry.Name)' in solution '$SolutionName' contains a client secret. Remove it and use credentialsource 2 (IsManaged) so no secret is packaged."
        }
        if ($null -ne $entry.Version -and $null -ne $identity.Version -and $entry.Version -ne $identity.Version) {
            Write-Host "##[debug]Managed identity '$($entry.Name)' in '$SolutionName' will change version $($identity.Version) -> $($entry.Version). Update the federated credential before running the plug-in." -ForegroundColor Yellow
        }
        if ($null -ne $entry.Version -and $null -eq $identity.Version) {
            throw "Managed identity '$($entry.Name)' in solution '$SolutionName' has no <version> element. Re-export the record with the current Dataverse schema."
        }
        if ($null -eq $entry.Version -and $null -ne $identity.Version -and $identity.Version -lt 2) {
            Write-Host "##[warning]Managed identity '$($entry.Name)' in '$SolutionName' uses version $($identity.Version). Version 2 is recommended and avoids AADSTS70050 for non-ASCII or comma-containing certificate names." -ForegroundColor Yellow
        }

        $identityGuid = ConvertTo-AlmGuidString -Value $identity.ManagedIdentityId
        if ([string]::IsNullOrWhiteSpace($identityGuid)) {
            throw "Managed identity '$($entry.Name)' in solution '$SolutionName' has no valid managedidentityid. Re-export the record from DEV."
        }
        $bound = @($components | Where-Object { (ConvertTo-AlmGuidString -Value $_.IdentityId) -eq $identityGuid })
        if ([string]::IsNullOrWhiteSpace($entry.ComponentType)) {
            if ($bound.Count -eq 0) {
                throw "Managed identity '$($entry.Name)' in solution '$SolutionName' is not bound to a plug-in package or assembly. Bind it in DEV and export again."
            }
        }
        else {
            $componentMatches = @($bound | Where-Object {
                    $_.Type -eq $entry.ComponentType -and
                    ($_.Name -ieq $entry.ComponentName -or $_.SimpleName -ieq $entry.ComponentName)
                })
            if ($componentMatches.Count -eq 0) {
                throw "Managed identity '$($entry.Name)' in solution '$SolutionName' is not bound to $($entry.ComponentType) '$($entry.ComponentName)'. Bind it in DEV and export again."
            }
            if ($entry.ComponentType -eq 'PluginPackage') {
                $assemblyMatches = @($components | Where-Object {
                        $_.Type -eq 'PluginAssembly' -and
                        $_.SimpleName -ieq $entry.ComponentName -and
                        (ConvertTo-AlmGuidString -Value $_.IdentityId) -eq $identityGuid
                    })
                if ($assemblyMatches.Count -gt 0) {
                    Write-Host "##[warning]Managed identity '$($entry.Name)' is also bound to plug-in assembly '$($entry.ComponentName)'. Keep the binding on the package when the assembly is packaged, because the link does not carry between component types." -ForegroundColor Yellow
                }
            }
        }
    }

    $unmatched = @($identities | Where-Object { -not $matchedNames.Contains($_.Name) })
    if ($unmatched.Count -gt 0) {
        throw "Solution '$SolutionName' contains managed identity '$($unmatched[0].Name)' with no managedIdentities entry. Add an entry so deployment cannot use the development application ID."
    }

    return [pscustomobject]@{
        PackagePath  = $PackagePath
        SolutionName = $SolutionName
        Identities   = $identities
        Components   = $components
        Entries      = $Entries
    }
}

function Set-AlmSolutionManagedIdentityValues {
    <#
    .SYNOPSIS
        Patches managed identity values in a packed solution archive.
    .DESCRIPTION
        Changes only existing applicationid, tenantid and version elements. A missing
        element fails instead of inserting arbitrary schema-order content. All values
        are validated before the archive entry is rewritten.
    .PARAMETER PackagePath
        Solution ZIP path to update in place.
    .PARAMETER SolutionName
        Solution unique name used in error messages.
    .PARAMETER Values
        Hashtable keyed by managed identity name. Each value may contain
        ApplicationId, TenantId and Version.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Applies the environment values for all managed identities in one package.')]
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$PackagePath,
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Values
    )

    $fullPath = [System.IO.Path]::GetFullPath($PackagePath)
    $customizations = Read-AlmSolutionCustomizationsDocument -PackagePath $fullPath
    $identities = @(Get-AlmManagedIdentityNodes -Document $customizations.Document)
    $changes = [System.Collections.Generic.List[object]]::new()

    foreach ($name in $Values.Keys) {
        $identityMatches = @($identities | Where-Object { $_.Name -ieq $name })
        if ($identityMatches.Count -ne 1) {
            throw "Expected one managed identity named '$name' in solution '$SolutionName'; found $($identityMatches.Count)."
        }
        $identity = $identityMatches[0]
        $node = $identity.Node
        $value = $Values[$name]

        $updates = [ordered]@{}
        if ($value.Contains('ApplicationId')) {
            $updates['applicationid'] = ([guid]$value['ApplicationId']).ToString('B')
        }
        if ($value.Contains('TenantId')) {
            $updates['tenantid'] = ([guid]$value['TenantId']).ToString('B')
        }
        if ($value.Contains('Version') -and $null -ne $value['Version']) {
            $updates['version'] = [string][int]$value['Version']
        }

        foreach ($elementName in $updates.Keys) {
            $element = $null
            foreach ($child in @($node.ChildNodes)) {
                if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element -and $child.LocalName -ieq $elementName) {
                    $element = $child
                    break
                }
            }
            if ($null -eq $element) {
                throw "Managed identity '$name' in solution '$SolutionName' has no <$elementName> element. Re-export the record with the current Dataverse schema."
            }
            $oldValue = ([string]$element.InnerText).Trim()
            $newValue = [string]$updates[$elementName]
            if ($oldValue -ne $newValue) {
                if (-not $PSCmdlet.ShouldProcess("$SolutionName/$name.$elementName", "Set $oldValue -> $newValue")) {
                    continue
                }
                $element.InnerText = $newValue
                $changes.Add([pscustomobject]@{
                        SolutionName = $SolutionName
                        Name         = $name
                        Element      = $elementName
                        OldValue     = $oldValue
                        NewValue     = $newValue
                    })
            }
        }
    }

    if ($changes.Count -eq 0) {
        return @()
    }

    $settings = [System.Xml.XmlWriterSettings]::new()
    $settings.OmitXmlDeclaration = $false
    $settings.Indent = $false
    $settings.NewLineHandling = [System.Xml.NewLineHandling]::None
    $settings.Encoding = [System.Text.UTF8Encoding]::new($false)
    $memory = [System.IO.MemoryStream]::new()
    $writer = [System.Xml.XmlWriter]::Create($memory, $settings)
    try {
        $customizations.Document.Save($writer)
        $writer.Flush()
    }
    finally {
        $writer.Dispose()
    }
    $bytes = $memory.ToArray()

    $archive = [System.IO.Compression.ZipFile]::Open($fullPath, [System.IO.Compression.ZipArchiveMode]::Update)
    try {
        $entry = @($archive.Entries | Where-Object { $_.FullName -ieq $customizations.EntryName }) | Select-Object -First 1
        if ($null -eq $entry) {
            throw "Solution package '$fullPath' lost its customizations.xml entry before it could be updated."
        }
        $stream = $entry.Open()
        try {
            $stream.SetLength(0)
            $stream.Write($bytes, 0, $bytes.Length)
        }
        finally {
            $stream.Dispose()
        }
    }
    finally {
        $archive.Dispose()
        $memory.Dispose()
    }

    return @($changes.ToArray())
}

function Get-AlmManagedIdentityManifestPath {
    <#
    .SYNOPSIS
        Returns the generated managed identity manifest path in an artifact.
    .PARAMETER ArtifactsPath
        Artifact or artifact staging root.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath
    )

    return Join-Path $ArtifactsPath 'managed-identities.json'
}

function Read-AlmManagedIdentityManifest {
    <#
    .SYNOPSIS
        Reads the BUILD-generated managed identity manifest.
    .PARAMETER ArtifactsPath
        Artifact root.
    .OUTPUTS
        Case-insensitive hashtable keyed by solution|name.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath
    )

    $manifestPath = Get-AlmManagedIdentityManifestPath -ArtifactsPath $ArtifactsPath
    $result = [hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        return $result
    }

    try {
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
    }
    catch {
        Write-Host "##[warning]Managed identity manifest '$manifestPath' is invalid and FIC values will not be reported: $($_.Exception.Message)" -ForegroundColor Yellow
        return $result
    }

    foreach ($identity in @($manifest['identities'])) {
        if ($null -eq $identity) { continue }
        $key = "$($identity['solution'])|$($identity['name'])"
        $result[$key] = $identity
    }
    return $result
}

function Write-AlmManagedIdentityManifest {
    <#
    .SYNOPSIS
        Writes the BUILD-generated managed identity manifest.
    .PARAMETER ArtifactsPath
        Artifact staging root.
    .PARAMETER Identities
        Manifest identity objects.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter()][AllowEmptyCollection()][object[]]$Identities = @()
    )

    $manifestPath = Get-AlmManagedIdentityManifestPath -ArtifactsPath $ArtifactsPath
    $payload = [ordered]@{
        identities = @($Identities)
    }
    $json = ConvertTo-Json -InputObject $payload -Depth 10
    Set-Content -LiteralPath $manifestPath -Value $json -Encoding utf8
    return $manifestPath
}

function Assert-AlmManagedIdentityBuild {
    <#
    .SYNOPSIS
        Validates packed solutions and writes the managed identity manifest during BUILD.
    .DESCRIPTION
        Both managed and unmanaged packages are checked because IMPORT deploys the
        unmanaged package. Certificate hash material is computed from committed public
        certificates and stored in the artifact so deployment does not need the
        certificate or the private key.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable.
    .PARAMETER SourceDirectory
        Repository root used to resolve certificate paths.
    .PARAMETER ArtifactStagingDirectory
        BUILD output root.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$SourceDirectory,
        [Parameter(Mandatory)][string]$ArtifactStagingDirectory
    )

    $configuration = Get-AlmManagedIdentityConfiguration -Config $Config
    if (-not $configuration.HasConfiguration) {
        return @()
    }

    $manifestIdentities = [System.Collections.Generic.List[object]]::new()
    foreach ($solutionName in $configuration.ConfiguredSolutions) {
        $entries = @(Get-AlmManagedIdentityEntriesForSolution -Configuration $configuration -SolutionName $solutionName)
        $packagePaths = @(
            (Join-Path $ArtifactStagingDirectory "solutions/$solutionName.zip")
            (Join-Path $ArtifactStagingDirectory "solutions/${solutionName}_managed.zip")
        ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }

        if (@($packagePaths).Count -eq 0) {
            throw "BUILD produced no solution package for '$solutionName'; managed identity validation cannot continue."
        }
        foreach ($packagePath in @($packagePaths)) {
            $null = Test-AlmManagedIdentityPackage -PackagePath $packagePath -SolutionName $solutionName -Entries $entries
        }

        foreach ($entry in $entries) {
            $certificateInfo = $null
            if (-not [string]::IsNullOrWhiteSpace($entry.CertificatePath)) {
                $certificatePath = if ([System.IO.Path]::IsPathRooted($entry.CertificatePath)) {
                    $entry.CertificatePath
                }
                else {
                    Join-Path $SourceDirectory $entry.CertificatePath
                }
                $certificateInfo = Get-AlmManagedIdentityCertificateInfo -CertificatePath $certificatePath -CertificateType $entry.CertificateType
            }

            $manifestIdentities.Add([ordered]@{
                    solution              = $solutionName
                    name                  = $entry.Name
                    componentType         = $entry.ComponentType
                    componentName         = $entry.ComponentName
                    version               = $entry.Version
                    certificateType       = if ($null -ne $certificateInfo) { $entry.CertificateType } else { $null }
                    certificateThumbprint = if ($null -ne $certificateInfo) { $certificateInfo.Thumbprint } else { $null }
                    certificateSubject    = if ($null -ne $certificateInfo) { $certificateInfo.Subject } else { $null }
                    issuerHash            = if ($null -ne $certificateInfo) { $certificateInfo.IssuerHash } else { $null }
                    subjectHash           = if ($null -ne $certificateInfo) { $certificateInfo.SubjectHash } else { $null }
                    certificateHash       = if ($null -ne $certificateInfo) { $certificateInfo.CertificateHash } else { $null }
                })
        }
    }

    $manifestPath = Write-AlmManagedIdentityManifest -ArtifactsPath $ArtifactStagingDirectory -Identities @($manifestIdentities.ToArray())
    Write-Host "##[debug]Managed identity manifest written to $manifestPath"
    return @($manifestIdentities.ToArray())
}

function Invoke-AlmManagedIdentityDeployment {
    <#
    .SYNOPSIS
        Validates and patches managed identity values before solution import.
    .DESCRIPTION
        Resolves application and tenant IDs in the target environment, validates the
        package and binding, then updates customizations.xml in place. The solution
        stays in the managed layer because the record is imported as part of the
        package; no post-import Web API write is used.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable.
    .PARAMETER ArtifactsPath
        Deployment artifact root.
    .PARAMETER Solutions
        Deployment solution descriptors with Name and File. An empty list is
        accepted so a branch with no solutions still returns the normal state, or
        null when no solution configures managed identities.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Applies the managed identity deployment plan for all configured solutions.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$Solutions
    )

    $configuration = Get-AlmManagedIdentityConfiguration -Config $Config
    if (-not $configuration.HasConfiguration) {
        return $null
    }

    $stateSolutions = [System.Collections.Generic.List[object]]::new()
    foreach ($solution in $Solutions) {
        $solutionName = [string]$solution.Name
        if (-not (Test-AlmManagedIdentitySolutionConfigured -Config $Config -SolutionName $solutionName)) {
            continue
        }

        $entries = @(Get-AlmManagedIdentityEntriesForSolution -Configuration $configuration -SolutionName $solutionName)
        $packagePath = [string]$solution.File
        $null = Test-AlmManagedIdentityPackage -PackagePath $packagePath -SolutionName $solutionName -Entries $entries

        $values = @{}
        $resolvedEntries = [System.Collections.Generic.List[object]]::new()
        foreach ($entry in $entries) {
            $applicationId = Resolve-AlmManagedIdentityGuid -Value $entry.ApplicationId -SettingName "solutions[$solutionName].managedIdentities[$($entry.Name)].applicationId" -Config $Config
            $tenantValue = if ([string]::IsNullOrWhiteSpace($entry.TenantId)) { '$(AZURE_TENANT_ID)' } else { $entry.TenantId }
            $tenantId = Resolve-AlmManagedIdentityGuid -Value $tenantValue -SettingName "solutions[$solutionName].managedIdentities[$($entry.Name)].tenantId" -Config $Config

            $value = @{
                ApplicationId = $applicationId
                TenantId      = $tenantId
            }
            if ($null -ne $entry.Version) {
                $value['Version'] = $entry.Version
            }
            $values[$entry.Name] = $value
            $resolvedEntries.Add([pscustomobject]@{
                    Entry         = $entry
                    ApplicationId = $applicationId
                    TenantId      = $tenantId
                    Version       = $entry.Version
                })
        }

        if ($values.Count -gt 0) {
            $changes = @(Set-AlmSolutionManagedIdentityValues -PackagePath $packagePath -SolutionName $solutionName -Values $values -Confirm:$false)
            foreach ($change in $changes) {
                Write-Host "##[debug]Managed identity '$($change.Name)' in '$solutionName': $($change.Element) $($change.OldValue) -> $($change.NewValue)"
            }
        }

        $stateSolutions.Add([pscustomobject]@{
                Name            = $solutionName
                File            = $packagePath
                DeployUnmanaged = [bool](Get-AlmManagedIdentityObjectValue -InputObject $solution -Name 'DeployUnmanaged')
                Entries         = @($resolvedEntries.ToArray())
            })
    }

    return [pscustomobject]@{
        ArtifactsPath = $ArtifactsPath
        Solutions     = @($stateSolutions.ToArray())
        Manifest      = Read-AlmManagedIdentityManifest -ArtifactsPath $ArtifactsPath
    }
}

function Get-AlmManagedIdentityEnvironmentId {
    <#
    .SYNOPSIS
        Resolves the Power Platform environment ID for FIC reporting.
    .DESCRIPTION
        Accepts ALM_DATAVERSE_ENVIRONMENT_ID to avoid tenant-scoped Power Platform API
        permissions. Otherwise resolves the environment from the connected Dataverse
        organization and caches the result for the deployment.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if (-not [string]::IsNullOrWhiteSpace($env:ALM_DATAVERSE_ENVIRONMENT_ID)) {
        $configuredEnvironmentId = [guid]::Empty
        if (-not [guid]::TryParse($env:ALM_DATAVERSE_ENVIRONMENT_ID, [ref]$configuredEnvironmentId)) {
            throw "ALM_DATAVERSE_ENVIRONMENT_ID '$($env:ALM_DATAVERSE_ENVIRONMENT_ID)' is not a GUID."
        }
        return $configuredEnvironmentId.ToString()
    }

    if (-not [string]::IsNullOrWhiteSpace([string]$script:AlmManagedIdentityEnvironmentIdCache)) {
        return [string]$script:AlmManagedIdentityEnvironmentIdCache
    }

    $accessToken = Get-PowerPlatformApiAccessToken
    $whoAmI = Get-DataverseWhoAmI
    $organizationId = [string]$whoAmI.OrganizationId
    if ([string]::IsNullOrWhiteSpace($organizationId)) {
        throw 'Dataverse WhoAmI returned no organization ID; the Power Platform environment ID cannot be resolved.'
    }
    $environmentId = Resolve-PowerPlatformEnvironmentId -OrganizationId $organizationId -AccessToken $accessToken -DataverseUrl $env:DATAVERSE_URL
    $script:AlmManagedIdentityEnvironmentIdCache = $environmentId
    return $environmentId
}

function Invoke-AlmManagedIdentityFederatedCredentialCheck {
    <#
    .SYNOPSIS
        Checks whether the expected federated identity credential exists with PAC.
    .DESCRIPTION
        PAC managed-identity commands are preview and are unavailable on some
        platforms and identity types. The caller decides whether an unavailable or
        failed check is fatal. The function never prints tokens.
    .PARAMETER ComponentType
        PluginPackage or PluginAssembly.
    .PARAMETER ComponentId
        Dataverse component record ID.
    .PARAMETER EnvironmentUrl
        Target Dataverse URL.
    .PARAMETER CheckMode
        warn or error.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ComponentType,
        [Parameter(Mandatory)][string]$ComponentId,
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter(Mandatory)][ValidateSet('warn', 'error')][string]$CheckMode
    )

    $pacCommand = Get-Command -Name pac -ErrorAction SilentlyContinue
    if ($null -eq $pacCommand) {
        $message = 'PAC CLI was not found, so the federated identity credential could not be verified.'
        if ($CheckMode -eq 'error') { throw $message }
        Write-Host "##[warning]$message" -ForegroundColor Yellow
        return $false
    }

    $pacArguments = @(
        'managed-identity', 'verify-fic',
        '--component-id', $ComponentId,
        '--component-type', $ComponentType,
        '--environment', $EnvironmentUrl
    )
    $output = @(& $pacCommand.Source @pacArguments 2>&1)
    $exitCode = $LASTEXITCODE
    # The preview command may fail without failing the deployment. Clear the native
    # exit code so a best-effort warning cannot become the step's exit status.
    $global:LASTEXITCODE = 0
    $text = (@($output) | ForEach-Object { [string]$_ }) -join "`n"
    $unavailable = $text -match '(?im)unrecognized|unknown command|not supported|not available|does not support'
    $failed = $exitCode -ne 0 -or $text -match '(?im)not found|does not exist|no matching|failed to|error:'

    if ($unavailable) {
        $message = "PAC CLI cannot verify managed identity federated credentials in this environment: $text"
        if ($CheckMode -eq 'error') { throw $message }
        Write-Host "##[warning]$message" -ForegroundColor Yellow
        return $false
    }
    if ($failed) {
        $message = "Federated identity credential verification failed for $ComponentType '$ComponentId': $text"
        if ($CheckMode -eq 'error') { throw $message }
        Write-Host "##[warning]$message" -ForegroundColor Yellow
        return $false
    }

    Write-Host "##[debug]Federated identity credential verified for $ComponentType '$ComponentId'."
    return $true
}

function ConvertTo-AlmGuidString {
    <#
    .SYNOPSIS
        Normalizes a GUID value returned by Dataverse for comparison.
    .PARAMETER Value
        GUID object, braced string or plain string.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()]$Value
    )

    if ($null -eq $Value) {
        return ''
    }
    if ($Value -isnot [string] -and $null -ne $Value.PSObject -and $null -ne $Value.PSObject.Properties['Id']) {
        $idValue = $Value.Id
        if ($null -ne $idValue -and -not [string]::IsNullOrWhiteSpace([string]$idValue)) {
            return ConvertTo-AlmGuidString -Value $idValue
        }
    }
    $parsedGuid = [guid]::Empty
    if ([guid]::TryParse([string]$Value, [ref]$parsedGuid)) {
        return $parsedGuid.ToString()
    }
    return ([string]$Value).Trim()
}

function Get-AlmOptionSetNumber {
    <#
    .SYNOPSIS
        Returns the numeric value of an option set label or number.
    .PARAMETER Value
        Dataverse option set value.
    .PARAMETER Labels
        Optional label-to-number map.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter()][AllowNull()]$Value,
        [Parameter()][hashtable]$Labels = @{}
    )

    $rawValue = Get-AlmManagedIdentityObjectValue -InputObject $Value -Name 'Value'
    if ($null -eq $rawValue) {
        $rawValue = $Value
    }
    if ($null -eq $rawValue -or [string]::IsNullOrWhiteSpace([string]$rawValue)) {
        return -1
    }
    $number = 0
    if ([int]::TryParse([string]$rawValue, [ref]$number)) {
        return $number
    }
    if ($Labels.ContainsKey([string]$rawValue)) {
        return [int]$Labels[[string]$rawValue]
    }
    return -1
}

function Assert-AlmManagedIdentityDeployment {
    <#
    .SYNOPSIS
        Verifies imported managed identity records, bindings and FIC readiness.
    .DESCRIPTION
        Runs after solution import and publishing. A mismatch stops managed
        deployments because the plug-in would fail at runtime. FIC verification is
        best effort unless the entry uses federatedCredentialCheck = 'error'.
    .PARAMETER State
        Output of Invoke-AlmManagedIdentityDeployment.
    .PARAMETER UseUnmanagedSolutions
        True for IMPORT and BUILD validation, where an unmanaged layer is expected.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Verifies the managed identity deployment as one unit.')]
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter()][AllowNull()]$State,
        [Parameter()][switch]$UseUnmanagedSolutions
    )

    if ($null -eq $State) {
        return
    }

    foreach ($solutionState in @($State.Solutions)) {
        $solutionUsesUnmanaged = [bool]$UseUnmanagedSolutions -or
            [bool](Get-AlmManagedIdentityObjectValue -InputObject $solutionState -Name 'DeployUnmanaged')
        foreach ($resolved in @($solutionState.Entries)) {
            $entry = $resolved.Entry
            $entryLabel = "Managed identity '$($entry.Name)' in solution '$($solutionState.Name)'"
            $records = @(Get-DataverseRecord -TableName managedidentity -FilterValues @{ name = $entry.Name })
            if ($records.Count -eq 0) {
                throw "$entryLabel was not found in the target environment after import."
            }
            if ($records.Count -gt 1) {
                throw "$entryLabel matched $($records.Count) records. Names must be unique for deployment."
            }
            $record = $records[0]

            $recordId = ConvertTo-AlmGuidString -Value (Get-AlmManagedIdentityObjectValue -InputObject $record -Name 'Id')
            if ([string]::IsNullOrWhiteSpace($recordId)) {
                $recordId = ConvertTo-AlmGuidString -Value (Get-AlmManagedIdentityObjectValue -InputObject $record -Name 'managedidentityid')
            }
            if ([string]::IsNullOrWhiteSpace($recordId)) {
                $recordId = ConvertTo-AlmGuidString -Value (Get-AlmManagedIdentityObjectValue -InputObject $record -Name 'ManagedIdentityId')
            }
            if ([string]::IsNullOrWhiteSpace($recordId)) {
                throw "$entryLabel has no resolvable record ID after import. Re-export the record and retry."
            }

            $actualApplicationId = ConvertTo-AlmGuidString -Value $record.applicationid
            $actualTenantId = ConvertTo-AlmGuidString -Value $record.tenantid
            if ($actualApplicationId -ne ([guid]$resolved.ApplicationId).ToString()) {
                throw "$entryLabel has applicationid '$actualApplicationId' after import; expected '$($resolved.ApplicationId)'. Check for an unmanaged layer on the record or component."
            }
            if ($actualTenantId -ne ([guid]$resolved.TenantId).ToString()) {
                throw "$entryLabel has tenantid '$actualTenantId' after import; expected '$($resolved.TenantId)'."
            }

            $credentialSource = Get-AlmOptionSetNumber -Value $record.credentialsource -Labels @{
                ClientSecret = 0; KeyVault = 1; IsManaged = 2; MicrosoftFirstPartyCertificate = 3
            }
            if ($credentialSource -ne 2) {
                throw "$entryLabel has credentialsource $($record.credentialsource); expected 2 (IsManaged)."
            }
            $subjectScope = Get-AlmOptionSetNumber -Value $record.subjectscope -Labels @{
                GlobalScope = 0; EnvironmentScope = 1; DevOnlyScope = 2
            }
            if ($subjectScope -ne 1) {
                throw "$entryLabel has subjectscope $($record.subjectscope); expected 1 (EnvironmentScope)."
            }
            $stateCode = Get-AlmOptionSetNumber -Value $record.statecode -Labels @{ Active = 0; Inactive = 1 }
            if ($stateCode -ne 0) {
                throw "$entryLabel is inactive after import."
            }
            $identityTypeValue = if ($null -ne $record.PSObject.Properties['identitytype']) {
                $record.identitytype
            }
            else {
                $null
            }
            $identityType = Get-AlmOptionSetNumber -Value $identityTypeValue -Labels @{
                'App Registeration' = 0; AppRegistration = 0; AgentId = 1; AgentIdentityBlueprint = 2; AgentUser = 3
            }
            if ($identityType -ne 0) {
                throw "$entryLabel has identitytype '$identityTypeValue'; expected 0 (App Registration)."
            }
            $recordVersion = Get-AlmOptionSetNumber -Value $record.version
            if ($null -ne $resolved.Version -and $recordVersion -ne [int]$resolved.Version) {
                throw "$entryLabel has version $($record.version); expected $($resolved.Version)."
            }
            if (-not $solutionUsesUnmanaged) {
                $recordIsManaged = $null -ne $record.PSObject.Properties['ismanaged'] -and [bool]$record.ismanaged
                if (-not $recordIsManaged) {
                    throw "$entryLabel is not managed in the target environment. An unmanaged layer can override the deployed application ID. Remove the unmanaged layer and deploy again."
                }
            }

            $componentRecord = $null
            if (-not [string]::IsNullOrWhiteSpace($entry.ComponentType)) {
                $tableName = if ($entry.ComponentType -eq 'PluginPackage') { 'pluginpackage' } else { 'pluginassembly' }
                $filter = if ($entry.ComponentType -eq 'PluginPackage') { @{ uniquename = $entry.ComponentName } } else { @{ name = $entry.ComponentName } }
                $components = @(Get-DataverseRecord -TableName $tableName -FilterValues $filter)
                if ($components.Count -eq 0) {
                    throw "$entryLabel component $($entry.ComponentType) '$($entry.ComponentName)' was not found after import."
                }
                if ($components.Count -gt 1) {
                    throw "$entryLabel component $($entry.ComponentType) '$($entry.ComponentName)' matched $($components.Count) records."
                }
                $componentRecord = $components[0]
                $componentIdentityId = ConvertTo-AlmGuidString -Value $componentRecord.managedidentityid
                if ([string]::IsNullOrWhiteSpace($componentIdentityId) -and $null -ne $componentRecord.PSObject.Properties['_managedidentityid_value']) {
                    $componentIdentityId = ConvertTo-AlmGuidString -Value $componentRecord._managedidentityid_value
                }
                if ($componentIdentityId -ne $recordId) {
                    throw "$entryLabel is not bound to $($entry.ComponentType) '$($entry.ComponentName)' after import; the component points to '$componentIdentityId'. Check for an unmanaged layer."
                }
                if (-not $solutionUsesUnmanaged) {
                    $componentIsManaged = $null -ne $componentRecord.PSObject.Properties['ismanaged'] -and [bool]$componentRecord.ismanaged
                    if (-not $componentIsManaged) {
                        throw "$entryLabel component '$($entry.ComponentName)' is not managed in the target environment. Remove the unmanaged layer and deploy again."
                    }
                }
            }
            else {
                $packages = @(Get-DataverseRecord -TableName pluginpackage -FilterValues @{ managedidentityid = $recordId })
                $assemblies = @(Get-DataverseRecord -TableName pluginassembly -FilterValues @{ managedidentityid = $recordId })
                if ($packages.Count -eq 0 -and $assemblies.Count -eq 0) {
                    throw "$entryLabel is not bound to any plug-in package or assembly after import."
                }
                $componentRecord = @($packages + $assemblies)[0]
                if (-not $solutionUsesUnmanaged) {
                    $componentIsManaged = $null -ne $componentRecord.PSObject.Properties['ismanaged'] -and [bool]$componentRecord.ismanaged
                    if (-not $componentIsManaged) {
                        throw "$entryLabel is bound to a component that is not managed in the target environment. Remove the unmanaged layer and deploy again."
                    }
                }
            }

            if ($entry.FederatedCredentialCheck -eq 'off') {
                Write-Host "##[debug]$entryLabel federated identity credential check is off."
                continue
            }

            $effectiveVersion = if ($null -ne $resolved.Version) { [int]$resolved.Version } else { $recordVersion }
            if ($effectiveVersion -lt 2) {
                $message = "$entryLabel uses managed identity version $effectiveVersion. Federated identity credential reporting supports version 2; upgrade the record before using the printed values."
                if ($entry.FederatedCredentialCheck -eq 'error') { throw $message }
                Write-Host "##[warning]$message" -ForegroundColor Yellow
                continue
            }

            $manifestKey = "$($solutionState.Name)|$($entry.Name)"
            $manifestIdentity = if ($null -ne $State.Manifest -and $State.Manifest.Contains($manifestKey)) { $State.Manifest[$manifestKey] } else { $null }
            if ($null -eq $manifestIdentity -or
                [string]::IsNullOrWhiteSpace([string]$manifestIdentity['certificateType'])) {
                $message = "$entryLabel has no certificate metadata in the build manifest. Add certificatePath and rebuild to report the federated identity credential values."
                if ($entry.FederatedCredentialCheck -eq 'error') { throw $message }
                Write-Host "##[warning]$message" -ForegroundColor Yellow
                continue
            }
            $manifestCertificateType = [string]$manifestIdentity['certificateType']
            $hasCertificateMaterial = if ($manifestCertificateType -eq 'SelfSigned') {
                -not [string]::IsNullOrWhiteSpace([string]$manifestIdentity['certificateHash'])
            }
            else {
                -not [string]::IsNullOrWhiteSpace([string]$manifestIdentity['issuerHash']) -and
                -not [string]::IsNullOrWhiteSpace([string]$manifestIdentity['subjectHash'])
            }
            if (-not $hasCertificateMaterial) {
                $message = "$entryLabel has incomplete certificate metadata in the build manifest. Rebuild with certificatePath to report the federated identity credential values."
                if ($entry.FederatedCredentialCheck -eq 'error') { throw $message }
                Write-Host "##[warning]$message" -ForegroundColor Yellow
                continue
            }

            $environmentId = $null
            try {
                $environmentId = Get-AlmManagedIdentityEnvironmentId
            }
            catch {
                $message = "$entryLabel could not resolve the Power Platform environment ID: $($_.Exception.Message)"
                if ($entry.FederatedCredentialCheck -eq 'error') { throw $message }
                Write-Host "##[warning]$message Set ALM_DATAVERSE_ENVIRONMENT_ID or use federatedCredentialCheck = 'warn'." -ForegroundColor Yellow
                continue
            }

            $descriptor = Get-AlmFederatedIdentityDescriptor `
                -TenantId ([string]$resolved.TenantId) `
                -EnvironmentId $environmentId `
                -CertificateType $manifestCertificateType `
                -IssuerHash ([string]$manifestIdentity['issuerHash']) `
                -SubjectHash ([string]$manifestIdentity['subjectHash']) `
                -CertificateHash ([string]$manifestIdentity['certificateHash'])

            Write-Host "##[group]$entryLabel federated identity credential"
            Write-Host "Issuer:   $($descriptor.Issuer)"
            Write-Host "Audience: $($descriptor.Audience)"
            Write-Host "Subject:  $($descriptor.Subject)"
            Write-Host "Certificate thumbprint: $($manifestIdentity['certificateThumbprint'])"
            Write-Host "##[endgroup]"

            if ($entry.FederatedCredentialCheck -in @('warn', 'error')) {
                $componentType = if (-not [string]::IsNullOrWhiteSpace($entry.ComponentType)) {
                    $entry.ComponentType
                }
                elseif ($null -ne $componentRecord.PSObject.Properties['pluginpackageid'] -and -not [string]::IsNullOrWhiteSpace([string]$componentRecord.pluginpackageid)) {
                    'PluginPackage'
                }
                else {
                    'PluginAssembly'
                }
                $componentId = if ($null -ne $componentRecord.PSObject.Properties['pluginpackageid']) {
                    [string]$componentRecord.pluginpackageid
                }
                else {
                    ''
                }
                if ([string]::IsNullOrWhiteSpace($componentId) -and $null -ne $componentRecord.PSObject.Properties['pluginassemblyid']) {
                    $componentId = [string]$componentRecord.pluginassemblyid
                }
                if ([string]::IsNullOrWhiteSpace($componentId) -or [string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) {
                    $missingInputs = @()
                    if ([string]::IsNullOrWhiteSpace($componentId)) { $missingInputs += 'component ID' }
                    if ([string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) { $missingInputs += 'DATAVERSE_URL' }
                    $message = "$entryLabel cannot verify the federated identity credential because $($missingInputs -join ' and ') is unavailable."
                    if ($entry.FederatedCredentialCheck -eq 'error') {
                        throw $message
                    }
                    Write-Host "##[warning]$message" -ForegroundColor Yellow
                }
                else {
                    $null = Invoke-AlmManagedIdentityFederatedCredentialCheck -ComponentType $componentType -ComponentId $componentId -EnvironmentUrl $env:DATAVERSE_URL -CheckMode $entry.FederatedCredentialCheck
                }
            }
        }
    }
}
