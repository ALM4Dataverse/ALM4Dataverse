# Collects exact customer-supplied runtime values for a Package Deployer artifact
# and generates the recipient-facing deployment files beside the package.

function Get-AlmPackageDeploymentChildText {
    <#
    .SYNOPSIS
        Returns the trimmed text of the first direct child with the requested local name.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Xml.XmlNode]$Node,
        [Parameter(Mandatory)][string]$LocalName
    )

    foreach ($child in @($Node.ChildNodes)) {
        if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element -and $child.LocalName -ieq $LocalName) {
            return ([string]$child.InnerText).Trim()
        }
    }
    return ''
}

function Get-AlmPackageDeploymentSolutionResourceRequirement {
    <#
    .SYNOPSIS
        Lists connection references and environment-variable definitions in one solution.
    .DESCRIPTION
        Reads customizations.xml from the packed managed solution in the artifact, or
        from an unpacked source solution when requested. Unreadable or missing files
        contribute no requirements so an unfamiliar packaging layout does not fail
        package generation.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter()][AllowEmptyString()][string]$PackagePath = '',
        [Parameter()][AllowEmptyString()][string]$SourceDirectory = ''
    )

    $customizationsText = ''
    if (-not [string]::IsNullOrWhiteSpace($PackagePath) -and (Test-Path -LiteralPath $PackagePath -PathType Leaf)) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        $archive = [System.IO.Compression.ZipFile]::OpenRead($PackagePath)
        try {
            $entry = @($archive.Entries | Where-Object { $_.FullName -ieq 'customizations.xml' -or $_.FullName -ieq 'Other/Customizations.xml' } | Select-Object -First 1)
            if ($entry.Count -gt 0) {
                $reader = [System.IO.StreamReader]::new($entry[0].Open())
                try { $customizationsText = $reader.ReadToEnd() } finally { $reader.Dispose() }
            }
        }
        finally { $archive.Dispose() }
    }
    if ([string]::IsNullOrWhiteSpace($customizationsText) -and -not [string]::IsNullOrWhiteSpace($SourceDirectory)) {
        foreach ($relativePath in @("solutions/$SolutionName/customizations.xml", "solutions/$SolutionName/Other/Customizations.xml", "solutions/$SolutionName/Other/customizations.xml")) {
            $sourcePath = Join-Path $SourceDirectory $relativePath
            if (Test-Path -LiteralPath $sourcePath -PathType Leaf) {
                $customizationsText = Get-Content -LiteralPath $sourcePath -Raw -ErrorAction Stop
                break
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($customizationsText)) { return @() }

    try {
        $settings = [System.Xml.XmlReaderSettings]::new()
        $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
        $settings.XmlResolver = $null
        $stringReader = [System.IO.StringReader]::new($customizationsText)
        $xmlReader = [System.Xml.XmlReader]::Create($stringReader, $settings)
        try {
            $document = [System.Xml.XmlDocument]::new()
            $document.XmlResolver = $null
            $document.Load($xmlReader)
        }
        finally {
            $xmlReader.Dispose()
            $stringReader.Dispose()
        }
    }
    catch {
        return @()
    }

    $requirements = [System.Collections.Generic.List[object]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($node in @($document.SelectNodes("//*[local-name()='connectionreference']"))) {
        $name = Get-AlmPackageDeploymentChildText -Node $node -LocalName 'connectionreferencelogicalname'
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        if (-not $seen.Add("cr|$name")) { continue }
        $displayName = Get-AlmPackageDeploymentChildText -Node $node -LocalName 'connectionreferencedisplayname'
        if ([string]::IsNullOrWhiteSpace($displayName)) { $displayName = $name }
        $requirements.Add([pscustomobject]@{
                Kind          = 'Connection reference'
                Name          = $name
                DisplayName   = $displayName
                SolutionName  = $SolutionName
                IsSensitive   = $false
                HasDefaultValue = $false
            })
    }
    foreach ($node in @($document.SelectNodes("//*[local-name()='environmentvariabledefinition']"))) {
        $name = Get-AlmPackageDeploymentChildText -Node $node -LocalName 'schemaname'
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        if (-not $seen.Add("ev|$name")) { continue }
        $displayName = Get-AlmPackageDeploymentChildText -Node $node -LocalName 'displayname'
        if ([string]::IsNullOrWhiteSpace($displayName)) { $displayName = $name }
        $type = Get-AlmPackageDeploymentChildText -Node $node -LocalName 'type'
        $defaultValue = Get-AlmPackageDeploymentChildText -Node $node -LocalName 'defaultvalue'
        $requirements.Add([pscustomobject]@{
                Kind            = 'Environment variable'
                Name            = $name
                DisplayName     = $displayName
                SolutionName    = $SolutionName
                IsSensitive     = $type -eq '100000005'
                HasDefaultValue = -not [string]::IsNullOrWhiteSpace($defaultValue)
            })
    }
    return @($requirements.ToArray())
}

function Add-AlmPackageDeploymentVariable {
    <#
    .SYNOPSIS
        Adds one customer-facing runtime variable to the context collection.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.Generic.Dictionary[string, object]]$Variables,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Description,
        [Parameter()][string]$Placeholder = '<value>',
        [Parameter()][switch]$Sensitive,
        [Parameter()][switch]$Optional
    )

    if ([string]::IsNullOrWhiteSpace($Name)) { return }
    if ($Variables.ContainsKey($Name)) {
        $existing = $Variables[$Name]
        if (-not [string]::IsNullOrWhiteSpace($Description) -and $existing.Description -notlike "*$Description*") {
            $existing.Description = "$($existing.Description); $Description"
        }
        $existing.IsSensitive = [bool]$existing.IsSensitive -or [bool]$Sensitive
        $existing.Optional = [bool]$existing.Optional -and [bool]$Optional
        return
    }
    $Variables[$Name] = [pscustomobject]@{
        Name        = $Name
        Description = $Description
        Placeholder = $Placeholder
        IsSensitive = [bool]$Sensitive
        Optional    = [bool]$Optional
    }
}

function Add-AlmPackageDeploymentPlaceholderFromValue {
    <#
    .SYNOPSIS
        Finds $(NAME) placeholders in configuration values and records them.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.Dictionary[string, object]]$Variables,
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[string]]$TargetNameUses,
        [Parameter()][AllowNull()]$Value,
        [Parameter(Mandatory)][string]$Description,
        [Parameter()][string]$Placeholder = '<value>'
    )

    if ($null -eq $Value -or $Value -is [scriptblock]) { return }
    if ($Value -is [string]) {
        foreach ($match in [regex]::Matches($Value, '\$\(\s*(?<name>[A-Za-z_][A-Za-z0-9_]*)\s*(?:\|[^)]*)?\)')) {
            $name = $match.Groups['name'].Value
            if ($name -ieq 'ALM_ENVIRONMENT_NAME') {
                $use = 'Configuration placeholder $(ALM_ENVIRONMENT_NAME) uses targetName'
                if (-not $TargetNameUses.Contains($use)) { $TargetNameUses.Add($use) }
            }
            else {
                Add-AlmPackageDeploymentVariable -Variables $Variables -Name $name -Description $Description -Placeholder $Placeholder
            }
        }
        return
    }
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($key in @($Value.Keys)) {
            Add-AlmPackageDeploymentPlaceholderFromValue -Variables $Variables -TargetNameUses $TargetNameUses -Value $Value[$key] -Description $Description -Placeholder $Placeholder
        }
        return
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        foreach ($item in @($Value)) {
            Add-AlmPackageDeploymentPlaceholderFromValue -Variables $Variables -TargetNameUses $TargetNameUses -Value $item -Description $Description -Placeholder $Placeholder
        }
    }
}

function Get-AlmPackageDeploymentContext {
    <#
    .SYNOPSIS
        Builds the exact runtime value requirements for a Package Deployer artifact.
    .DESCRIPTION
        Reads the built configuration, packaged managed solutions and feature files
        to list required service-account keys, connection references, Dataverse
        environment variables and feature variables. Secrets are marked so generated
        examples can reference environment variables instead of storing values.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactRoot,
        [Parameter()][AllowEmptyString()][string]$SourceDirectory = ''
    )

    $solutions = [System.Collections.Generic.List[string]]::new()
    $serviceAccountSolutions = [ordered]@{}
    $connectionReferences = [ordered]@{}
    $environmentVariables = [ordered]@{}
    $variables = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $targetNameUses = [System.Collections.Generic.List[string]]::new()
    $additionalAccess = [System.Collections.Generic.List[string]]::new()

    foreach ($solution in @($Config['solutions'])) {
        if ($solution -isnot [System.Collections.IDictionary]) { continue }
        $solutionName = [string]$solution['name']
        if ([string]::IsNullOrWhiteSpace($solutionName)) { continue }
        if (-not $solutions.Contains($solutionName)) { $solutions.Add($solutionName) }
        $serviceAccountKey = 'DataverseServiceAccountUpn'
        if ($solution.Contains('serviceAccountUpnConfigKey') -and -not [string]::IsNullOrWhiteSpace([string]$solution['serviceAccountUpnConfigKey'])) {
            $serviceAccountKey = [string]$solution['serviceAccountUpnConfigKey']
        }
        if (-not $serviceAccountSolutions.Contains($serviceAccountKey)) {
            $serviceAccountSolutions[$serviceAccountKey] = [System.Collections.Generic.List[string]]::new()
        }
        $serviceAccountSolutions[$serviceAccountKey].Add($solutionName)

        $managedPackage = Join-Path (Join-Path $ArtifactRoot 'solutions') "$solutionName`_managed.zip"
        if (-not (Test-Path -LiteralPath $managedPackage -PathType Leaf)) {
            $managedPackage = Join-Path (Join-Path $ArtifactRoot 'solutions') "$solutionName.zip"
        }
        foreach ($requirement in @(Get-AlmPackageDeploymentSolutionResourceRequirement -SolutionName $solutionName -PackagePath $managedPackage -SourceDirectory $SourceDirectory)) {
            if ($requirement.Kind -eq 'Connection reference') {
                if ($connectionReferences.Contains($requirement.Name)) {
                    $existing = $connectionReferences[$requirement.Name]
                    if ($existing.Solutions -notcontains $solutionName) { $existing.Solutions += $solutionName }
                    continue
                }
                $connectionReferences[$requirement.Name] = [pscustomobject]@{
                    Name        = $requirement.Name
                    DisplayName = $requirement.DisplayName
                    Solutions   = @($solutionName)
                }
            }
            elseif ($requirement.Kind -eq 'Environment variable') {
                if ($environmentVariables.Contains($requirement.Name)) {
                    $existing = $environmentVariables[$requirement.Name]
                    if ($existing.Solutions -notcontains $solutionName) { $existing.Solutions += $solutionName }
                    $existing.IsSensitive = $existing.IsSensitive -or $requirement.IsSensitive
                    $existing.HasDefaultValue = $existing.HasDefaultValue -and $requirement.HasDefaultValue
                    continue
                }
                $environmentVariables[$requirement.Name] = [pscustomobject]@{
                    Name            = $requirement.Name
                    DisplayName     = $requirement.DisplayName
                    Solutions       = @($solutionName)
                    IsSensitive     = [bool]$requirement.IsSensitive
                    HasDefaultValue = [bool]$requirement.HasDefaultValue
                }
            }
        }
    }

    foreach ($mapName in @('organizationSettings', 'orgDbOrgSettings', 'powerPlatformSettings', 'postDeployOrganizationSettings', 'postDeployOrgDbOrgSettings', 'postDeployPowerPlatformSettings')) {
        if ($Config.Contains($mapName) -and $Config[$mapName] -is [System.Collections.IDictionary] -and $Config[$mapName].Count -gt 0) {
            Add-AlmPackageDeploymentPlaceholderFromValue -Variables $variables -TargetNameUses $targetNameUses -Value $Config[$mapName] -Description "Used by $mapName"
        }
    }

    if ($Config.Contains('modules') -and $null -ne $Config['modules']) {
        $moduleIndex = 0
        foreach ($module in @($Config['modules'])) {
            $moduleIndex++
            if ($module -isnot [System.Collections.IDictionary]) { continue }
            $scope = $module['scope']
            if ($scope -is [System.Collections.IDictionary]) {
                foreach ($scopeKey in @('subscriptionId', 'resourceGroup')) {
                    if (-not $scope.Contains($scopeKey)) { continue }
                    $definition = $scope[$scopeKey]
                    $envName = if ($definition -is [System.Collections.IDictionary]) { [string]$definition['env'] } else { [string]$definition }
                    if (-not [string]::IsNullOrWhiteSpace($envName)) {
                        Add-AlmPackageDeploymentVariable -Variables $variables -Name $envName -Description "Infrastructure module $moduleIndex scope '$scopeKey'" -Placeholder '<azure-value>'
                    }
                }
            }
            $parameters = $module['parameters']
            if ($parameters -is [System.Collections.IDictionary]) {
                foreach ($parameterName in @($parameters.Keys)) {
                    $definition = $parameters[$parameterName]
                    $envName = ''
                    $optional = $false
                    if ($definition -is [System.Collections.IDictionary]) {
                        $envName = [string]$definition['env']
                        $optional = $definition.Contains('optional') -and $definition['optional'] -eq $true
                    }
                    else {
                        $envName = [string]$definition
                    }
                    if (-not [string]::IsNullOrWhiteSpace($envName)) {
                        $addArgs = @{ Variables = $variables; Name = $envName; Description = "Infrastructure module $moduleIndex parameter '$parameterName'"; Placeholder = '<value>' }
                        if ($optional) { $addArgs['Optional'] = $true }
                        Add-AlmPackageDeploymentVariable @addArgs
                    }
                }
            }
        }
        if ($moduleIndex -gt 0) {
            $additionalAccess.Add('Bicep and Terraform modules need an Azure CLI sign-in as the deployment identity, or ARM credentials for Terraform, in addition to the values listed above.')
        }
    }

    if ($Config.Contains('fabric') -and $Config['fabric'] -is [System.Collections.IDictionary]) {
        $workspaces = @($Config['fabric']['workspaces'])
        foreach ($workspace in $workspaces) {
            if ($workspace -isnot [System.Collections.IDictionary]) { continue }
            $name = [string]$workspace['name']
            $workspaceVariable = [string]$workspace['workspaceIdEnvironmentVariable']
            if (-not [string]::IsNullOrWhiteSpace($workspaceVariable)) {
                Add-AlmPackageDeploymentVariable -Variables $variables -Name $workspaceVariable -Description "Fabric workspace '$name' target workspace GUID" -Placeholder '<workspace-guid>'
            }
            $parameterFile = [string]$workspace['parameterFile']
            $workspacePath = [string]$workspace['path']
            if (-not [string]::IsNullOrWhiteSpace($parameterFile) -and -not [string]::IsNullOrWhiteSpace($workspacePath)) {
                $candidate = Join-Path $ArtifactRoot (Join-Path $workspacePath $parameterFile)
                if (-not (Test-Path -LiteralPath $candidate -PathType Leaf) -and -not [string]::IsNullOrWhiteSpace($SourceDirectory)) {
                    $candidate = Join-Path $SourceDirectory (Join-Path $workspacePath $parameterFile)
                }
                if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                    $content = Get-Content -LiteralPath $candidate -Raw -ErrorAction SilentlyContinue
                    foreach ($match in [regex]::Matches([string]$content, '\$ENV:(?<name>[A-Za-z_][A-Za-z0-9_]*)')) {
                        Add-AlmPackageDeploymentVariable -Variables $variables -Name $match.Groups['name'].Value -Description "Fabric parameter.yml value for workspace '$name'" -Placeholder '<fabric-parameter-value>'
                    }
                }
            }
        }
        if ($workspaces.Count -gt 0) {
            $use = 'Power BI and Fabric workspaces use targetName for parameter.yml environment selection; configure _ALL_ mappings for a target-independent package.'
            if (-not $targetNameUses.Contains($use)) { $targetNameUses.Add($use) }
            $additionalAccess.Add('Power BI and Fabric workspace deployment needs an Azure identity with access to each target workspace and the tenant setting allowing service principals to call Fabric APIs. Only the public cloud has been tested.')
        }
    }

    if ($Config.Contains('sharepointpnp') -and $Config['sharepointpnp'] -is [System.Collections.IDictionary]) {
        $definition = $Config['sharepointpnp']
        $defaultVariable = if ($definition.Contains('siteUrlEnvironmentVariable') -and -not [string]::IsNullOrWhiteSpace([string]$definition['siteUrlEnvironmentVariable'])) {
            [string]$definition['siteUrlEnvironmentVariable']
        }
        else { 'SHAREPOINT_SITE_URL' }
        $sets = @($definition['sets'])
        foreach ($set in $sets) {
            if ($set -isnot [System.Collections.IDictionary]) { continue }
            $setName = [string]$set['name']
            $variable = if ($set.Contains('siteUrlEnvironmentVariable') -and -not [string]::IsNullOrWhiteSpace([string]$set['siteUrlEnvironmentVariable'])) {
                [string]$set['siteUrlEnvironmentVariable']
            }
            else { $defaultVariable }
            Add-AlmPackageDeploymentVariable -Variables $variables -Name $variable -Description "SharePoint site URL for template set '$setName'" -Placeholder 'https://contoso.sharepoint.com/sites/site'
        }
        if ($sets.Count -gt 0) {
            $additionalAccess.Add('SharePoint PnP provisioning needs a federated identity context: set AZURE_CLIENT_ID, AZURE_TENANT_ID, AZURE_AUTHORITY_HOST and a refreshable AZURE_FEDERATED_TOKEN_FILE. A client secret or Azure CLI sign-in alone is not accepted.')
        }
    }

    if ($Config.Contains('cmrApps') -and $null -ne $Config['cmrApps']) {
        $cmrAppKeys = [System.Collections.Generic.List[string]]::new()
        foreach ($entry in @($Config['cmrApps'])) {
            $key = if ($entry -is [System.Collections.IDictionary]) { [string]$entry['key'] } else { [string]$entry }
            if (-not [string]::IsNullOrWhiteSpace($key)) { $cmrAppKeys.Add($key) }
        }
        foreach ($key in $cmrAppKeys) {
            $sanitizedKey = $key -replace '[^A-Za-z0-9_]', '_'
            $hasSharedConnection = $false
            $manifestPath = Join-Path (Join-Path $ArtifactRoot 'cmr-apps') (Join-Path $key 'cmr-app.json')
            if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
                try {
                    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
                    foreach ($reference in @($manifest['connectionReferences'])) {
                        if ($reference -is [System.Collections.IDictionary] -and $reference['usedSharedConnection'] -eq $true) { $hasSharedConnection = $true }
                    }
                }
                catch {
                    Write-Verbose "Could not read CMR artifact manifest '$manifestPath': $($_.Exception.Message)"
                }
            }
            if (-not $hasSharedConnection -and -not [string]::IsNullOrWhiteSpace($SourceDirectory)) {
                $sourceConfigPath = Join-Path $SourceDirectory (Join-Path (Join-Path 'cmr-apps' $key) 'ms.config.json')
                if (Test-Path -LiteralPath $sourceConfigPath -PathType Leaf) {
                    try {
                        $sourceConfig = Get-Content -LiteralPath $sourceConfigPath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
                        $sourceReferences = $sourceConfig['connectionReferences']
                        if ($sourceReferences -is [System.Collections.IDictionary]) {
                            foreach ($reference in $sourceReferences.Values) {
                                if ($reference -is [System.Collections.IDictionary] -and -not [string]::IsNullOrWhiteSpace([string]$reference['sharedConnectionId'])) {
                                    $hasSharedConnection = $true
                                }
                            }
                        }
                    }
                    catch {
                        Write-Verbose "Could not read CMR source metadata '$sourceConfigPath': $($_.Exception.Message)"
                    }
                }
            }
            if ($hasSharedConnection) {
                Add-AlmPackageDeploymentVariable -Variables $variables -Name "CMR_CONNECTION_REF_$sanitizedKey" -Description "CMR app '$key' target connection IDs (JSON object keyed by connection reference name)" -Placeholder '<json-object>'
            }
            $entryConfig = @($Config['cmrApps'] | Where-Object { ($_ -is [System.Collections.IDictionary] -and [string]$_['key'] -eq $key) })
            if ($entryConfig.Count -gt 0) {
                $entry = $entryConfig[0]
                foreach ($fieldName in @('displayName', 'roleAssignments', 'connectionReferenceOverrides', 'appSettings')) {
                    if ($entry.Contains($fieldName)) {
                        Add-AlmPackageDeploymentPlaceholderFromValue -Variables $variables -TargetNameUses $targetNameUses -Value $entry[$fieldName] -Description "CMR app '$key' $fieldName"
                    }
                }
                $configurationFiles = @($entry['configurationFiles'])
                foreach ($configurationFile in $configurationFiles) {
                    $sourcePath = if ($configurationFile -is [System.Collections.IDictionary]) { [string]$configurationFile['path'] } else { [string]$configurationFile }
                    if ([string]::IsNullOrWhiteSpace($sourcePath)) { continue }
                    $candidate = Join-Path $SourceDirectory (Join-Path (Join-Path 'cmr-apps' $key) $sourcePath)
                    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
                        $candidate = Join-Path $ArtifactRoot (Join-Path (Join-Path (Join-Path 'cmr-apps' $key) 'source') $sourcePath)
                    }
                    if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                        $content = Get-Content -LiteralPath $candidate -Raw -ErrorAction SilentlyContinue
                        Add-AlmPackageDeploymentPlaceholderFromValue -Variables $variables -TargetNameUses $targetNameUses -Value ([string]$content) -Description "CMR app '$key' configuration file '$sourcePath'"
                    }
                }
            }
        }
        if ($cmrAppKeys.Count -gt 0) {
            $additionalAccess.Add('Copilot Managed Runtime app deployment needs an Azure identity with the Power Platform API permissions described in the package documentation.')
        }
    }

    foreach ($solution in @($Config['solutions'])) {
        if ($solution -isnot [System.Collections.IDictionary]) { continue }
        $managedIdentities = @($solution['managedIdentities'])
        foreach ($identity in $managedIdentities) {
            if ($identity -isnot [System.Collections.IDictionary]) { continue }
            foreach ($fieldName in @('applicationId', 'tenantId')) {
                if ($identity.Contains($fieldName) -and -not [string]::IsNullOrWhiteSpace([string]$identity[$fieldName])) {
                    Add-AlmPackageDeploymentPlaceholderFromValue -Variables $variables -TargetNameUses $targetNameUses -Value ([string]$identity[$fieldName]) -Description "Managed identity '$([string]$identity['name'])' $fieldName" -Placeholder '<id>'
                }
            }
        }
        $codeApps = @($solution['codeApps'])
        if ($codeApps.Count -gt 0 -and [string]$solution['codeAppPublishMethod'] -ieq 'pac') {
            $note = 'Code Apps published with codeAppPublishMethod = pac need the authenticated PAC profile and Power Platform API RBAC permissions.'
            if (-not $additionalAccess.Contains($note)) { $additionalAccess.Add($note) }
        }
    }

    if ($Config.Contains('d365Apps') -and @($Config['d365Apps']).Count -gt 0) {
        $additionalAccess.Add('Dynamics 365 app installation and upgrades need an Azure identity with Power Platform API permissions for environment discovery and app package installation.')
    }
    if (($Config.Contains('powerPlatformSettings') -and $Config['powerPlatformSettings'] -is [System.Collections.IDictionary] -and $Config['powerPlatformSettings'].Count -gt 0) -or
        ($Config.Contains('postDeployPowerPlatformSettings') -and $Config['postDeployPowerPlatformSettings'] -is [System.Collections.IDictionary] -and $Config['postDeployPowerPlatformSettings'].Count -gt 0)) {
        $additionalAccess.Add('Power Platform environment settings need an Azure identity with the Power Platform API permissions to update the target environment.')
    }

    if ($Config.Contains('playwright') -and $Config['playwright'] -is [System.Collections.IDictionary] -and $Config['playwright']['enabled'] -eq $true) {
        $playwright = $Config['playwright']
        $authentication = if ([string]$playwright['accountAuthentication'] -ieq 'Certificate') { 'Certificate' } else { 'Password' }
        foreach ($account in @($playwright['accounts'])) {
            $slot = ([string]$account).ToUpperInvariant()
            $usernameVariable = "ALM_TEST_${slot}_USERNAME"
            Add-AlmPackageDeploymentVariable -Variables $variables -Name $usernameVariable -Description "Playwright sign-in username for account '$account'" -Placeholder '<test-account-upn>'
            if ($authentication -eq 'Certificate') {
                Add-AlmPackageDeploymentVariable -Variables $variables -Name "ALM_TEST_${slot}_CERTIFICATE" -Description "Playwright certificate for account '$account' (Base64 PFX)" -Placeholder '<base64-pfx>' -Sensitive
                Add-AlmPackageDeploymentVariable -Variables $variables -Name "ALM_TEST_${slot}_CERTIFICATE_PASSWORD" -Description "Playwright certificate password for account '$account'" -Placeholder '<pfx-password>' -Sensitive -Optional
            }
            else {
                Add-AlmPackageDeploymentVariable -Variables $variables -Name "ALM_TEST_${slot}_PASSWORD" -Description "Playwright password for account '$account'" -Placeholder '<password>' -Sensitive
                Add-AlmPackageDeploymentVariable -Variables $variables -Name "ALM_TEST_${slot}_TOTP_SECRET" -Description "Playwright TOTP secret for account '$account'" -Placeholder '<base32-seed>' -Sensitive -Optional
            }
        }
        $environments = @($playwright['environments'])
        $playwrightUse = 'Playwright UI tests select target environments by targetName.'
        if ($environments.Count -gt 0) { $playwrightUse += " Configured environments: $($environments -join ', ')." }
        if (-not $targetNameUses.Contains($playwrightUse)) { $targetNameUses.Add($playwrightUse) }
        $additionalAccess.Add('Playwright UI tests use the configured test accounts and install Chromium before running; network access may be required.')
    }

    if ($Config.Contains('securityAssignments') -and $Config['securityAssignments'] -is [System.Collections.IDictionary]) {
        $exclusions = @($Config['securityAssignments']['excludeEnvironments'])
        if ($exclusions.Count -gt 0) {
            $targetNameUses.Add("Security assignment exclusions compare targetName with: $($exclusions -join ', '). If targetName is omitted, the target host name is used and assignments are applied.")
        }
    }

    if ($Config.Contains('deploymentAssurance') -and $Config['deploymentAssurance'] -is [System.Collections.IDictionary]) {
        $assurance = $Config['deploymentAssurance']
        if ($assurance['backup'] -is [System.Collections.IDictionary]) {
            $backupEnvironments = @($assurance['backup']['environments'])
            if ($backupEnvironments.Count -gt 0) {
                $targetNameUses.Add("Backup checkpoints run only when targetName matches one of: $($backupEnvironments -join ', ').")
                $additionalAccess.Add('Backup checkpoints need an Azure identity with Power Platform environment backup permission.')
            }
        }
    }

    if ($Config.Contains('classicPowerPagesSites') -and $null -ne $Config['classicPowerPagesSites']) {
        $profileSites = @(foreach ($site in @($Config['classicPowerPagesSites'])) {
                if ($site -is [System.Collections.IDictionary] -and $site['deploymentProfiles'] -is [System.Collections.IDictionary] -and $site['deploymentProfiles'].Count -gt 0) {
                    [string]$site['name']
                }
            })
        if ($profileSites.Count -gt 0) {
            $targetNameUses.Add("Classic Power Pages deployment profiles are selected by targetName for site(s): $($profileSites -join ', '). Include a '*' profile for a target-independent package.")
        }
    }

    if ($Config.Contains('hooks') -and $Config['hooks'] -is [System.Collections.IDictionary]) {
        $reservedHookNames = @('DATAVERSE_URL', 'ALM_ENVIRONMENT_NAME', 'ALM4DATAVERSE_IN_PACKAGE_DEPLOY', 'ALM4DATAVERSE_OUTER_ARTIFACTS_PATH', 'PATH', 'HOME', 'USERPROFILE', 'TEMP', 'TMP', 'TF_BUILD')
        $reservedPrefixes = @('ALM_', 'AZURE_', 'ARM_', 'GITHUB_', 'RUNNER_', 'INPUT_', 'ACTIONS_', 'SYSTEM_', 'BUILD_', 'AGENT_', 'ENDPOINT_', 'FAB_', 'MS_', 'GIT_', 'CI_', 'GITLAB_', 'KUBERNETES_')
        foreach ($stageValue in @($Config['hooks'].Values)) {
            foreach ($entry in @($stageValue)) {
                $hookPath = if ($entry -is [System.Collections.IDictionary]) { [string]$entry['script'] } else { [string]$entry }
                if ([string]::IsNullOrWhiteSpace($hookPath) -and $entry -is [System.Collections.IDictionary]) { $hookPath = [string]$entry['path'] }
                if ([string]::IsNullOrWhiteSpace($hookPath)) { continue }
                $candidate = Join-Path $SourceDirectory $hookPath
                if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { $candidate = Join-Path $ArtifactRoot $hookPath }
                if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
                $content = Get-Content -LiteralPath $candidate -Raw -ErrorAction SilentlyContinue
                $assignedNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                foreach ($match in [regex]::Matches([string]$content, '(?i)\$(?:\{env:(?<name>[A-Za-z_][A-Za-z0-9_]*)\}|env:(?<name>[A-Za-z_][A-Za-z0-9_]*))')) {
                    $null = $assignedNames.Add($match.Groups['name'].Value)
                }
                foreach ($match in [regex]::Matches([string]$content, 'GetEnvironmentVariable\(\s*[''"](?<name>[A-Za-z_][A-Za-z0-9_]*)[''"]')) {
                    $null = $assignedNames.Add($match.Groups['name'].Value)
                }
                foreach ($name in @($assignedNames | Sort-Object)) {
                    if ($name -in $reservedHookNames -or @($reservedPrefixes | Where-Object { $name.StartsWith($_, [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0) { continue }
                    Add-AlmPackageDeploymentVariable -Variables $variables -Name $name -Description "Referenced by hook '$hookPath'"
                }
            }
        }
    }

    $serviceAccountRequirements = [System.Collections.Generic.List[object]]::new()
    foreach ($key in @($serviceAccountSolutions.Keys)) {
        $serviceAccountRequirements.Add([pscustomobject]@{
                Key       = $key
                Solutions = @($serviceAccountSolutions[$key].ToArray())
            })
    }

    return [pscustomobject]@{
        PackageFileName           = 'ALM4Dataverse.PackageDeployer.pdpkg.zip'
        Solutions                 = @($solutions.ToArray())
        ServiceAccountRequirements = @($serviceAccountRequirements.ToArray())
        ConnectionReferences      = @($connectionReferences.Values)
        EnvironmentVariables      = @($environmentVariables.Values)
        Variables                 = @($variables.Values | Sort-Object Name)
        TargetNameUses            = @($targetNameUses.ToArray())
        AdditionalAccess          = @($additionalAccess.ToArray() | Select-Object -Unique)
    }
}

function New-AlmPackageDeployerContextExampleJson {
    <#
    .SYNOPSIS
        Generates the editable deployment-context.example.json content for one artifact.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds JSON text only; the caller writes the artifact file.')]
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Context)

    $example = [ordered]@{
        environmentUrl = 'https://<your-environment>.crm.dynamics.com'
        targetName     = ''
    }
    $serviceAccountRequirements = @($Context.ServiceAccountRequirements)
    $defaultRequirement = @($serviceAccountRequirements | Where-Object { $_.Key -ieq 'DataverseServiceAccountUpn' })
    if ($defaultRequirement.Count -gt 0) {
        $example['serviceAccountUpn'] = '<service-account-upn>'
    }
    $customRequirements = @($serviceAccountRequirements | Where-Object { $_.Key -ine 'DataverseServiceAccountUpn' })
    if ($customRequirements.Count -gt 0) {
        $serviceAccounts = [ordered]@{}
        foreach ($requirement in $customRequirements) {
            $serviceAccounts[$requirement.Key] = "<owner-upn-for-$($requirement.Key)>"
        }
        $example['serviceAccounts'] = $serviceAccounts
    }
    if (@($Context.ConnectionReferences).Count -gt 0) {
        $connectionReferences = [ordered]@{}
        foreach ($reference in @($Context.ConnectionReferences)) {
            $connectionReferences[$reference.Name] = '<connection-id>'
        }
        $example['connectionReferences'] = $connectionReferences
    }
    if (@($Context.EnvironmentVariables).Count -gt 0) {
        $environmentVariables = [ordered]@{}
        foreach ($environmentVariable in @($Context.EnvironmentVariables)) {
            if ($environmentVariable.HasDefaultValue) { continue }
            if ($environmentVariable.IsSensitive) {
                $suggestedName = ($environmentVariable.Name.ToUpperInvariant() -replace '[^A-Z0-9_]', '_')
                $environmentVariables[$environmentVariable.Name] = "`${env:$suggestedName}"
            }
            else {
                $environmentVariables[$environmentVariable.Name] = '<value>'
            }
        }
        if ($environmentVariables.Count -gt 0) { $example['environmentVariables'] = $environmentVariables }
    }
    $nonSecretVariables = @($Context.Variables | Where-Object { -not $_.IsSensitive -and -not $_.Optional })
    if ($nonSecretVariables.Count -gt 0) {
        $variables = [ordered]@{}
        foreach ($variable in $nonSecretVariables) {
            $variables[$variable.Name] = $variable.Placeholder
        }
        $example['variables'] = $variables
    }
    $sensitiveVariables = @($Context.Variables | Where-Object { $_.IsSensitive -and -not $_.Optional })
    if ($sensitiveVariables.Count -gt 0) {
        if (-not $example.Contains('variables')) { $example['variables'] = [ordered]@{} }
        foreach ($variable in $sensitiveVariables) {
            $example['variables'][$variable.Name] = "`${env:$($variable.Name)}"
        }
    }
    if (@($Context.TargetNameUses).Count -gt 0) {
        $example['targetName'] = '<target-name-when-instructed>'
    }
    return ($example | ConvertTo-Json -Depth 10)
}

function New-AlmPackageDeployerReadme {
    <#
    .SYNOPSIS
        Generates the recipient-facing DEPLOY.md content for one artifact.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds Markdown text only; the caller writes the artifact file.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Context,
        [Parameter(Mandatory)][string]$TemplatePath
    )

    $template = Get-Content -LiteralPath $TemplatePath -Raw -ErrorAction Stop
    $serviceAccountLines = [System.Collections.Generic.List[string]]::new()
    if (@($Context.ServiceAccountRequirements).Count -eq 0) {
        $serviceAccountLines.Add('No service-account process owner key is configured for this package.')
    }
    else {
        $serviceAccountLines.Add('| Field in `deployment-context.json` | Used for solution(s) | Value |')
        $serviceAccountLines.Add('| --- | --- | --- |')
        foreach ($requirement in @($Context.ServiceAccountRequirements)) {
            $field = if ($requirement.Key -ieq 'DataverseServiceAccountUpn') { '`serviceAccountUpn`' } else { "``serviceAccounts.$($requirement.Key)``" }
            $serviceAccountLines.Add("| $field | $($requirement.Solutions -join ', ') | UPN of an existing enabled user in the target environment |")
        }
    }

    $connectionLines = [System.Collections.Generic.List[string]]::new()
    if (@($Context.ConnectionReferences).Count -eq 0) {
        $connectionLines.Add('No Dataverse connection references were found in the packaged solutions.')
    }
    else {
        $connectionLines.Add('| Field in `deployment-context.json` | Display name | Used by solution(s) | Value |')
        $connectionLines.Add('| --- | --- | --- | --- |')
        foreach ($reference in @($Context.ConnectionReferences)) {
            $connectionLines.Add("| ``connectionReferences.$($reference.Name)`` | $($reference.DisplayName) | $($reference.Solutions -join ', ') | Connection ID in the target environment |")
        }
    }

    $environmentVariableLines = [System.Collections.Generic.List[string]]::new()
    if (@($Context.EnvironmentVariables).Count -eq 0) {
        $environmentVariableLines.Add('No Dataverse environment-variable definitions were found in the packaged solutions.')
    }
    else {
        $environmentVariableLines.Add('| Field in `deployment-context.json` | Display name | Used by solution(s) | Value |')
        $environmentVariableLines.Add('| --- | --- | --- | --- |')
        foreach ($environmentVariable in @($Context.EnvironmentVariables)) {
            $requirement = if ($environmentVariable.IsSensitive) { 'Required; sensitive value referenced through an environment variable' } elseif ($environmentVariable.HasDefaultValue) { 'Optional; omit to use the solution default' } else { 'Required' }
            $environmentVariableLines.Add("| ``environmentVariables.$($environmentVariable.Name)`` | $($environmentVariable.DisplayName) | $($environmentVariable.Solutions -join ', ') | $requirement |")
        }
    }

    $variableLines = [System.Collections.Generic.List[string]]::new()
    if (@($Context.Variables).Count -eq 0) {
        $variableLines.Add('No additional feature variables were found for this build.')
    }
    else {
        $variableLines.Add('| Field in `deployment-context.json` | Used by | Required | Sensitive |')
        $variableLines.Add('| --- | --- | --- | --- |')
        foreach ($variable in @($Context.Variables)) {
            $requirement = if ($variable.Optional) { 'Optional' } else { 'Required' }
            $sensitivity = if ($variable.IsSensitive) { 'Yes; reference an environment variable as `${env:NAME}` instead of storing the value' } else { 'No' }
            $field = if ($variable.IsSensitive) { "``variables.$($variable.Name)`` or environment variable ``$($variable.Name)``" } else { "``variables.$($variable.Name)``" }
            $variableLines.Add("| $field | $($variable.Description) | $requirement | $sensitivity |")
        }
    }

    $targetNameLines = [System.Collections.Generic.List[string]]::new()
    if (@($Context.TargetNameUses).Count -eq 0) {
        $targetNameLines.Add('The optional `targetName` field is not required by any configured feature in this package.')
    }
    else {
        $targetNameLines.Add('`targetName` is optional for basic deployment. When omitted, the host name from `environmentUrl` is used. Supply it when this package uses environment-specific settings:')
        $targetNameLines.Add('')
        foreach ($use in @($Context.TargetNameUses)) { $targetNameLines.Add("- $use") }
    }

    $accessLines = [System.Collections.Generic.List[string]]::new()
    if (@($Context.AdditionalAccess).Count -eq 0) {
        $accessLines.Add('No additional Azure sign-in or workspace access is required for the features configured in this package.')
    }
    else {
        foreach ($access in @($Context.AdditionalAccess)) { $accessLines.Add("- $access") }
    }

    $replacements = @{
        '{{SOLUTION_LIST}}'                  = (@($Context.Solutions) -join ', ')
        '{{SERVICE_ACCOUNT_SECTION}}'        = ($serviceAccountLines -join "`n")
        '{{CONNECTION_REFERENCE_SECTION}}'   = ($connectionLines -join "`n")
        '{{ENVIRONMENT_VARIABLE_SECTION}}'   = ($environmentVariableLines -join "`n")
        '{{VARIABLES_SECTION}}'              = ($variableLines -join "`n")
        '{{TARGET_NAME_SECTION}}'            = ($targetNameLines -join "`n")
        '{{ADDITIONAL_ACCESS_SECTION}}'      = ($accessLines -join "`n")
    }
    foreach ($key in $replacements.Keys) {
        $template = $template.Replace($key, [string]$replacements[$key])
    }
    return $template
}

function Write-AlmPackageDeployerCustomerFiles {
    <#
    .SYNOPSIS
        Writes the customer-facing wrapper, context example and deployment guide beside the package.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes BUILD artifact recipient files after the package is assembled.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Writes the complete recipient file set for one package.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactRoot,
        [Parameter()][AllowEmptyString()][string]$SourceDirectory = '',
        [Parameter(Mandatory)][string]$TemplateDirectory
    )

    $wrapperSource = Join-Path $TemplateDirectory 'Deploy-Package.ps1'
    $templatePath = Join-Path $TemplateDirectory 'DEPLOY.md.template'
    if (-not (Test-Path -LiteralPath $wrapperSource -PathType Leaf)) {
        throw "Package Deployer wrapper template '$wrapperSource' was not found."
    }
    if (-not (Test-Path -LiteralPath $templatePath -PathType Leaf)) {
        throw "Package Deployer deployment guide template '$templatePath' was not found."
    }

    $context = Get-AlmPackageDeploymentContext -Config $Config -ArtifactRoot $ArtifactRoot -SourceDirectory $SourceDirectory
    Copy-Item -LiteralPath $wrapperSource -Destination (Join-Path $ArtifactRoot 'Deploy-Package.ps1') -Force
    New-AlmPackageDeployerContextExampleJson -Context $context |
        Set-Content -LiteralPath (Join-Path $ArtifactRoot 'deployment-context.example.json') -Encoding utf8
    New-AlmPackageDeployerReadme -Context $context -TemplatePath $templatePath |
        Set-Content -LiteralPath (Join-Path $ArtifactRoot 'DEPLOY.md') -Encoding utf8
    return $context
}
