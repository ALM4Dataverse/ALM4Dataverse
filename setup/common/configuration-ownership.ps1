function Get-SetupConfigurationOwnershipDefinition {
    <#
    .SYNOPSIS
        Returns the root and nested alm-config.psd1 keys that setup classifies.
    .DESCRIPTION
        Managed entries are written by a guided editor. Preserved entries are supported
        by the runtime but edited outside setup, or are unknown members beside a managed
        block. Unsupported entries are root keys that no guided editor or runtime
        contract recognizes. The classification mirrors the editors in setup; update it
        when an editor adds or removes a setting.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary keyed by dotted path.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the ownership definitions as one collection.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    return [ordered]@{
        'provider'                         = 'Managed'
        'repository'                       = 'Managed'
        'ref'                              = 'Managed'
        'GitHubUseEnvironments'            = 'Managed'
        'GitHubDeploymentPromotionMode'    = 'Managed'
        'GitHubUseRepositoryVariablePrefix' = 'Managed'
        'GitHubUseImmutableWifSubject'     = 'Managed'
        'azDOUseAlm4DataverseExtension'    = 'Managed'
        'playwright'                       = 'Managed'
        'runner'                            = 'Managed'
        'environmentValueSources'          = 'Managed'
        'branches'                         = 'Managed'
        'solutions'                        = 'Managed'
        'modules'                          = 'Managed'
        'd365Apps'                         = 'Managed'
        'data'                             = 'Managed'
        'dataJobs'                         = 'Managed'
        'deploymentAssurance'              = 'Managed'
        'securityAssignments'              = 'Managed'
        'assets'                           = 'Managed'
        'classicPowerPagesSites'           = 'Managed'
        'hooks'                            = 'Managed'
        'organizationSettings'             = 'Managed'
        'postDeployOrganizationSettings'   = 'Managed'
        'orgDbOrgSettings'                 = 'Managed'
        'postDeployOrgDbOrgSettings'       = 'Managed'
        'powerPlatformSettings'            = 'Managed'
        'postDeployPowerPlatformSettings'  = 'Managed'
        'scriptDependencies'               = 'Managed'
        'nugetDependencies'                = 'Managed'
        'pacCliVersion'                    = 'Managed'
        'nodeVersion'                      = 'Managed'
        'cloud'                         = 'Managed'
        'requiresDataverse'               = 'Managed'
        'dataverseDependentModules'       = 'Preserved'
        'dataverseDependentPowerShellModules' = 'Preserved'
        'cmrApps'                          = 'Managed'
        'cmrCliVersion'                    = 'Managed'
        'cmrNodeVersion'                   = 'Managed'
        'azureCliVersion'                 = 'Managed'
        'bicepCliVersion'                 = 'Managed'
        'terraformCliVersion'             = 'Managed'
        'buildVersion'                     = 'Managed'
        'export'                           = 'Managed'
        'build'                            = 'Managed'
        'workarounds'                      = 'Managed'
        'sharepointpnp'                    = 'Managed'
        'fabric'                           = 'Managed'
        'fabricCliVersion'                 = 'Managed'
        'importTimeoutSeconds'             = 'Managed'
        'buildValidation'                  = 'Managed'
        'solutionCheck'                    = 'Managed'
    }
}

function Get-SetupConfigurationOwnershipNestedDefinition {
    # Nested paths that setup edits or preserves, keyed by container path. Each
    # definition lists the members setup owns; every other member is preserved.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    return [ordered]@{
        'branches'                    = @('developmentEnvironment', 'deploymentEnvironments', 'scheduledAnalysisEnvironments', 'buildValidation')
        'branches.buildValidation'    = @('environmentName', 'baselineRelease')
        'solutions'                   = @('name', 'deployUnmanaged', 'serviceAccountUpnConfigKey', 'codeApps', 'codeSites', 'codeAppPublishMethod', 'mappings', 'solutionCheck', 'managedIdentities', 'unmanagedCleanup')
        'd365Apps'                    = @('uniqueName', 'minimumVersion')
        'classicPowerPagesSites'      = @('name', 'path', 'websiteId', 'modelVersion', 'deploymentProfiles')
        'cmrApps'                     = @('key', 'sourceNamePattern', 'displayName', 'deploymentMode', 'roleAssignments', 'connectionReferenceOverrides', 'appSettings', 'configurationFiles')
        'solutions.mappings'          = @('type', 'source', 'destination', 'buildCommand')
        'solutions.mappings.buildCommand' = @('name', 'executable', 'arguments', 'workingDirectory', 'parallel')
        'deploymentAssurance'         = @('preflight', 'verification', 'backup')
        'deploymentAssurance.backup'  = @('environments')
        'securityAssignments'         = @('securityRoles', 'columnSecurityProfiles', 'teamMemberships', 'excludeEnvironments', 'maxParallel')
        'securityAssignments.securityRoles' = @('mode', 'roleBusinessUnit', 'roles', 'principal')
        'securityAssignments.securityRoles.principal' = @('type', 'name', 'businessUnit', 'systemManaged')
        'securityAssignments.columnSecurityProfiles' = @('name', 'principal')
        'securityAssignments.columnSecurityProfiles.principal' = @('type', 'name', 'businessUnit', 'systemManaged')
        'securityAssignments.teamMemberships' = @('team', 'principal')
        'securityAssignments.teamMemberships.team' = @('name', 'businessUnit')
        'securityAssignments.teamMemberships.principal' = @('type', 'name')
        'modules'                     = @('type', 'source', 'path', 'parameters')
        'solutions.solutionCheck'     = @('enabled', 'geo', 'failThreshold', 'ruleSet', 'excludedFiles', 'ruleLevelOverride', 'maxParallel')
        'solutions.managedIdentities' = @('name', 'applicationId', 'tenantId', 'certificatePath', 'certificateType', 'component', 'version', 'federatedCredentialCheck')
        'solutions.managedIdentities.component' = @('type', 'name')
        'data'                        = @(
            'tableName', 'name', 'dependsOn', 'path', 'columns', 'excludeColumns', 'filterValues',
            'excludeFilterValues', 'excludeFilterOr', 'activeOnly', 'orderBy', 'top', 'idProperties',
            'matchOn', 'lookupColumns', 'ignoreProperties', 'noUpdateColumns', 'noCreate', 'noUpdate',
            'createOnly', 'upsert', 'onDelete', 'deleteState', 'exportParameters', 'deployParameters',
            'deleteParameters', 'fetchXml'
        )
        'dataJobs'                    = @('maxParallel')
        'buildValidation'             = @('baselineRelease')
        'solutionCheck'               = @('enabled', 'geo', 'failThreshold', 'ruleSet', 'excludedFiles', 'ruleLevelOverride', 'maxParallel')
        'buildVersion'                = @('default', 'branches')
        'export'                      = @('parallel', 'maxParallel', 'maxConcurrentOperations')
        'build'                       = @('parallel', 'maxParallel', 'versionCollisionGuard')
        'workarounds'                 = @('agentFileAttachmentPaths')
        'sharepointpnp'              = @('siteUrlEnvironmentVariable', 'sets')
        'sharepointpnp.sets'         = @('name', 'path', 'siteUrlEnvironmentVariable', 'export')
        'fabric'                     = @('workspaces')
        'fabric.workspaces'          = @('name', 'path', 'workspaceIdEnvironmentVariable', 'itemTypes', 'parameterFile', 'unpublish')
        'runner'                       = @('GitHub', 'azDO')
        'playwright'                   = @('enabled', 'path', 'runOn', 'failOperation', 'timeoutMinutes', 'accounts', 'accountAuthentication', 'environmentMode', 'environments', 'excludedEnvironments', 'devWorkflow')
        'environmentValueSources'      = @('variables', 'secrets', 'environments')
        'environmentValueSources.variables' = @('mode', 'file')
        'environmentValueSources.variables.file' = @('path', 'branch')
        'environmentValueSources.secrets' = @('mode', 'keyVault')
        'environmentValueSources.secrets.keyVault' = @('name', 'convention', 'secrets')
        'environmentValueSources.secrets.keyVault.convention' = @('enabled', 'template', 'unprefixedFallback')
        'hooks'                       = @()
    }
}

function Get-SetupConfigurationOwnershipMember {
    <#
    .SYNOPSIS
        Builds one ownership record.
    .PARAMETER Path
        Dotted path without an index, for example solutions[mapping].
    .PARAMETER Status
        Managed, Preserved or Unsupported.
    .PARAMETER Description
        User-facing explanation of who edits the value.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][ValidateSet('Managed', 'Preserved', 'Unsupported')][string]$Status,
        [Parameter(Mandatory)][string]$Description
    )

    return [pscustomobject]@{
        Path        = $Path
        Status      = $Status
        Ownership   = switch ($Status) {
            'Managed' { 'Setup-managed' }
            'Preserved' { 'Preserved-but-not-editable' }
            default { 'Unsupported' }
        }
        Description = $Description
    }
}

function Get-SetupConfigurationOwnership {
    <#
    .SYNOPSIS
        Classifies every supported and unknown setting present in alm-config.psd1.
    .DESCRIPTION
        Root keys are classified from the definition. Unknown members inside a managed
        container are reported as preserved so a later setup edit cannot silently drop
        them. Hooks stages outside the runtime contract are reported as unsupported.
        The function only reads the imported data; it never executes scriptblocks.
    .PARAMETER Configuration
        Imported alm-config.psd1 data.
    .OUTPUTS
        System.Collections.Generic.List[object]
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the ownership records as one collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    $records = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $Configuration) {
        return @($records.ToArray())
    }

    $definitions = Get-SetupConfigurationOwnershipDefinition
    $nested = Get-SetupConfigurationOwnershipNestedDefinition

    foreach ($key in @($Configuration.Keys | Sort-Object)) {
        $keyName = [string]$key
        $status = if ($definitions.Contains($keyName)) { [string]$definitions[$keyName] } else { 'Unsupported' }
        $description = if ($keyName -eq 'd365Apps') {
            'Guided setup can select Dynamics 365 app packages and set minimum versions. EXPORT fills omitted minimum versions from the selected development environment.'
        } else {
            switch ($status) {
            'Managed' { 'Setup may edit this setting.' }
            'Preserved' { 'Supported configuration; edit it manually because setup does not expose it.' }
            default { 'Unknown setting. Setup reports it and leaves it unchanged.' }
            }
        }
        $records.Add((Get-SetupConfigurationOwnershipMember -Path $keyName -Status $status -Description $description))
    }

    if ($Configuration.Contains('branches') -and $Configuration.branches -is [System.Collections.IDictionary]) {
        foreach ($branchName in @($Configuration.branches.Keys | Sort-Object)) {
            $branch = $Configuration.branches[$branchName]
            if ($branch -isnot [System.Collections.IDictionary]) { continue }
            foreach ($property in @($branch.Keys | Sort-Object)) {
                if ([string]$property -in $nested['branches']) { continue }
                $records.Add((Get-SetupConfigurationOwnershipMember `
                            -Path "branches[$branchName].$property" `
                            -Status 'Preserved' `
                            -Description 'Supported branch setting that guided setup does not edit.'))
            }
            if ($branch.Contains('buildValidation') -and $branch.buildValidation -is [System.Collections.IDictionary]) {
                foreach ($property in @($branch.buildValidation.Keys | Sort-Object)) {
                    if ([string]$property -in $nested['branches.buildValidation']) { continue }
                    $records.Add((Get-SetupConfigurationOwnershipMember `
                                -Path "branches[$branchName].buildValidation.$property" `
                                -Status 'Preserved' `
                                -Description 'Supported BUILD validation setting that guided setup does not edit.'))
                }
            }
        }
    }

    if ($Configuration.Contains('solutions') -and $Configuration.solutions -is [System.Collections.IEnumerable] -and $Configuration.solutions -isnot [System.Collections.IDictionary]) {
        $solutionIndex = 0
        foreach ($solution in @($Configuration.solutions)) {
            $solutionIndex++
            if ($solution -isnot [System.Collections.IDictionary]) { continue }
            $solutionName = [string](Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'name')
            $solutionLabel = if ([string]::IsNullOrWhiteSpace($solutionName)) { "#$solutionIndex" } else { $solutionName }
            foreach ($property in @($solution.Keys | Sort-Object)) {
                if ([string]$property -in $nested['solutions']) { continue }
                $records.Add((Get-SetupConfigurationOwnershipMember `
                            -Path "solutions[$solutionLabel].$property" `
                            -Status 'Preserved' `
                            -Description 'Supported solution property that guided setup does not edit.'))
            }
            if ($solution.Contains('mappings') -and $solution.mappings -is [System.Collections.IEnumerable]) {
                $mappingIndex = 0
                foreach ($mapping in @($solution.mappings)) {
                    $mappingIndex++
                    if ($mapping -isnot [System.Collections.IDictionary]) { continue }
                    foreach ($property in @($mapping.Keys | Sort-Object)) {
                        if ([string]$property -in $nested['solutions.mappings']) { continue }
                        $records.Add((Get-SetupConfigurationOwnershipMember `
                                    -Path "solutions[$solutionLabel].mappings[$mappingIndex].$property" `
                                    -Status 'Preserved' `
                                    -Description 'Supported mapping property that guided setup does not edit.'))
                    }
                    if ($mapping.Contains('buildCommand') -and $mapping.buildCommand -is [System.Collections.IDictionary]) {
                        foreach ($property in @($mapping.buildCommand.Keys | Sort-Object)) {
                            if ([string]$property -in $nested['solutions.mappings.buildCommand']) { continue }
                            $records.Add((Get-SetupConfigurationOwnershipMember `
                                        -Path "solutions[$solutionLabel].mappings[$mappingIndex].buildCommand.$property" `
                                        -Status 'Preserved' `
                                        -Description 'Supported build command property that guided setup does not edit.'))
                        }
                    }
                }
            }
            if ($solution.Contains('managedIdentities') -and $solution.managedIdentities -is [System.Collections.IEnumerable] -and $solution.managedIdentities -isnot [System.Collections.IDictionary]) {
                $identityIndex = 0
                foreach ($identity in @($solution.managedIdentities)) {
                    $identityIndex++
                    if ($identity -isnot [System.Collections.IDictionary]) { continue }
                    $identityName = [string](Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'name')
                    if ([string]::IsNullOrWhiteSpace($identityName)) { $identityName = "#$identityIndex" }
                    foreach ($property in @($identity.Keys | Sort-Object)) {
                        if ([string]$property -in $nested['solutions.managedIdentities']) { continue }
                        $records.Add((Get-SetupConfigurationOwnershipMember `
                                    -Path "solutions[$solutionLabel].managedIdentities[$identityName].$property" `
                                    -Status 'Preserved' `
                                    -Description 'Supported managed identity property that guided setup does not edit.'))
                    }
                    if ($identity.Contains('component') -and $identity.component -is [System.Collections.IDictionary]) {
                        foreach ($property in @($identity.component.Keys | Sort-Object)) {
                            if ([string]$property -in $nested['solutions.managedIdentities.component']) { continue }
                            $records.Add((Get-SetupConfigurationOwnershipMember `
                                        -Path "solutions[$solutionLabel].managedIdentities[$identityName].component.$property" `
                                        -Status 'Preserved' `
                                        -Description 'Supported managed identity component property that guided setup does not edit.'))
                        }
                    }
                }
            }
        }
    }

    if ($Configuration.Contains('d365Apps') -and
        $Configuration.d365Apps -is [System.Collections.IEnumerable] -and
        $Configuration.d365Apps -isnot [System.Collections.IDictionary] -and
        $Configuration.d365Apps -isnot [string]) {
        $applicationIndex = 0
        foreach ($application in @($Configuration.d365Apps)) {
            $applicationIndex++
            if ($application -isnot [System.Collections.IDictionary]) { continue }
            $applicationName = [string](Get-OptionalObjectPropertyValue -InputObject $application -PropertyName 'uniqueName')
            if ([string]::IsNullOrWhiteSpace($applicationName)) { $applicationName = "#$applicationIndex" }
            foreach ($property in @($application.Keys | Sort-Object)) {
                if ([string]$property -in $nested['d365Apps']) { continue }
                $records.Add((Get-SetupConfigurationOwnershipMember `
                            -Path "d365Apps[$applicationName].$property" `
                            -Status 'Preserved' `
                            -Description 'Unknown Dynamics 365 app property. Setup reports it and preserves it.'))
            }
        }
    }

    if ($Configuration.Contains('cmrApps') -and
        $Configuration.cmrApps -is [System.Collections.IEnumerable] -and
        $Configuration.cmrApps -isnot [System.Collections.IDictionary] -and
        $Configuration.cmrApps -isnot [string]) {
        $appIndex = 0
        foreach ($app in @($Configuration.cmrApps)) {
            $appIndex++
            if ($app -isnot [System.Collections.IDictionary]) { continue }
            $appKey = [string](Get-OptionalObjectPropertyValue -InputObject $app -PropertyName 'key')
            if ([string]::IsNullOrWhiteSpace($appKey)) { $appKey = "#$appIndex" }
            foreach ($property in @($app.Keys | Sort-Object)) {
                if ([string]$property -in $nested['cmrApps']) { continue }
                $records.Add((Get-SetupConfigurationOwnershipMember `
                            -Path "cmrApps[$appKey].$property" `
                            -Status 'Preserved' `
                            -Description 'Supported CMR app setting that guided setup does not edit.'))
            }
        }
    }

    if ($Configuration.Contains('data') -and $Configuration.data -is [System.Collections.IEnumerable] -and $Configuration.data -isnot [System.Collections.IDictionary]) {
        $dataIndex = 0
        foreach ($entry in @($Configuration.data)) {
            $dataIndex++
            if ($entry -isnot [System.Collections.IDictionary]) { continue }
            $entryName = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'name')
            if ([string]::IsNullOrWhiteSpace($entryName)) {
                $entryName = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'tableName')
            }
            if ([string]::IsNullOrWhiteSpace($entryName)) { $entryName = "#$dataIndex" }
            foreach ($property in @($entry.Keys | Sort-Object)) {
                if ([string]$property -in $nested['data']) { continue }
                $records.Add((Get-SetupConfigurationOwnershipMember `
                            -Path "data[$entryName].$property" `
                            -Status 'Preserved' `
                            -Description 'Unknown data entry property. Setup reports it and preserves it.'))
            }
        }
    }

    if ($Configuration.Contains('securityAssignments') -and $Configuration.securityAssignments -is [System.Collections.IDictionary]) {
        $securityAssignments = $Configuration.securityAssignments
        foreach ($property in @($securityAssignments.Keys | Sort-Object)) {
            if ([string]$property -in $nested['securityAssignments']) { continue }
            $records.Add((Get-SetupConfigurationOwnershipMember `
                        -Path "securityAssignments.$property" `
                        -Status 'Preserved' `
                        -Description 'Unknown security assignment setting. Setup reports it and preserves it.'))
        }
        foreach ($collectionName in @('securityRoles', 'columnSecurityProfiles', 'teamMemberships')) {
            if (-not $securityAssignments.Contains($collectionName) -or
                $securityAssignments[$collectionName] -isnot [System.Collections.IEnumerable] -or
                $securityAssignments[$collectionName] -is [System.Collections.IDictionary] -or
                $securityAssignments[$collectionName] -is [string]) {
                continue
            }
            $ruleIndex = 0
            foreach ($rule in @($securityAssignments[$collectionName])) {
                $ruleIndex++
                if ($rule -isnot [System.Collections.IDictionary]) { continue }
                $rulePath = "securityAssignments.$collectionName[$ruleIndex]"
                $knownRuleProperties = @($nested["securityAssignments.$collectionName"])
                foreach ($property in @($rule.Keys | Sort-Object)) {
                    if ([string]$property -in $knownRuleProperties) { continue }
                    $records.Add((Get-SetupConfigurationOwnershipMember `
                                -Path "$rulePath.$property" `
                                -Status 'Preserved' `
                                -Description 'Unknown security assignment rule property. Setup reports it and preserves it.'))
                }
                if ($rule.Contains('principal') -and $rule.principal -is [System.Collections.IDictionary]) {
                    foreach ($property in @($rule.principal.Keys | Sort-Object)) {
                        if ([string]$property -in $nested["securityAssignments.$collectionName.principal"]) { continue }
                        $records.Add((Get-SetupConfigurationOwnershipMember `
                                    -Path "$rulePath.principal.$property" `
                                    -Status 'Preserved' `
                                    -Description 'Unknown security assignment principal property. Setup reports it and preserves it.'))
                    }
                }
                if ($rule.Contains('team') -and $rule.team -is [System.Collections.IDictionary]) {
                    foreach ($property in @($rule.team.Keys | Sort-Object)) {
                        if ([string]$property -in $nested['securityAssignments.teamMemberships.team']) { continue }
                        $records.Add((Get-SetupConfigurationOwnershipMember `
                                    -Path "$rulePath.team.$property" `
                                    -Status 'Preserved' `
                                    -Description 'Unknown security assignment team property. Setup reports it and preserves it.'))
                    }
                }
            }
        }
    }

    if ($Configuration.Contains('classicPowerPagesSites') -and $Configuration.classicPowerPagesSites -is [System.Collections.IEnumerable] -and $Configuration.classicPowerPagesSites -isnot [System.Collections.IDictionary]) {
        $siteIndex = 0
        foreach ($site in @($Configuration.classicPowerPagesSites)) {
            $siteIndex++
            if ($site -isnot [System.Collections.IDictionary]) { continue }
            $siteName = [string](Get-OptionalObjectPropertyValue -InputObject $site -PropertyName 'name')
            if ([string]::IsNullOrWhiteSpace($siteName)) { $siteName = "#$siteIndex" }
            foreach ($property in @($site.Keys | Sort-Object)) {
                if ([string]$property -in $nested['classicPowerPagesSites']) { continue }
                $records.Add((Get-SetupConfigurationOwnershipMember `
                            -Path "classicPowerPagesSites[$siteName].$property" `
                            -Status 'Preserved' `
                            -Description 'Unknown classic Power Pages site property. Setup reports it and preserves it.'))
            }
        }
    }

    if ($Configuration.Contains('sharepointpnp') -and $Configuration.sharepointpnp -is [System.Collections.IDictionary]) {
        $sharePointPnp = $Configuration.sharepointpnp
        foreach ($property in @($sharePointPnp.Keys | Sort-Object)) {
            if ([string]$property -in $nested['sharepointpnp']) { continue }
            $records.Add((Get-SetupConfigurationOwnershipMember `
                        -Path "sharepointpnp.$property" `
                        -Status 'Preserved' `
                        -Description 'Unknown SharePoint PnP setting. Setup reports it and preserves it.'))
        }
        if ($sharePointPnp.Contains('sets') -and
            $sharePointPnp.sets -is [System.Collections.IEnumerable] -and
            $sharePointPnp.sets -isnot [System.Collections.IDictionary] -and
            $sharePointPnp.sets -isnot [string]) {
            $setIndex = 0
            foreach ($set in @($sharePointPnp.sets)) {
                $setIndex++
                if ($set -isnot [System.Collections.IDictionary]) { continue }
                $setName = [string](Get-OptionalObjectPropertyValue -InputObject $set -PropertyName 'name')
                if ([string]::IsNullOrWhiteSpace($setName)) { $setName = "#$setIndex" }
                foreach ($property in @($set.Keys | Sort-Object)) {
                    if ([string]$property -in $nested['sharepointpnp.sets']) { continue }
                    $records.Add((Get-SetupConfigurationOwnershipMember `
                                -Path "sharepointpnp.sets[$setName#$setIndex].$property" `
                                -Status 'Preserved' `
                                -Description 'Unknown SharePoint PnP set property. Setup reports it and preserves it.'))
                }
            }
        }
    }

    if ($Configuration.Contains('fabric') -and $Configuration.fabric -is [System.Collections.IDictionary]) {
        $fabric = $Configuration.fabric
        foreach ($property in @($fabric.Keys | Sort-Object)) {
            if ([string]$property -in $nested['fabric']) { continue }
            $records.Add((Get-SetupConfigurationOwnershipMember `
                        -Path "fabric.$property" `
                        -Status 'Preserved' `
                        -Description 'Unknown Fabric setting. Setup reports it and preserves it.'))
        }
        if ($fabric.Contains('workspaces') -and
            $fabric.workspaces -is [System.Collections.IEnumerable] -and
            $fabric.workspaces -isnot [System.Collections.IDictionary] -and
            $fabric.workspaces -isnot [string]) {
            $workspaceIndex = 0
            foreach ($workspace in @($fabric.workspaces)) {
                $workspaceIndex++
                if ($workspace -isnot [System.Collections.IDictionary]) { continue }
                $workspaceName = [string](Get-OptionalObjectPropertyValue -InputObject $workspace -PropertyName 'name')
                if ([string]::IsNullOrWhiteSpace($workspaceName)) { $workspaceName = "#$workspaceIndex" }
                foreach ($property in @($workspace.Keys | Sort-Object)) {
                    if ([string]$property -in $nested['fabric.workspaces']) { continue }
                    $records.Add((Get-SetupConfigurationOwnershipMember `
                                -Path "fabric.workspaces[$workspaceName#$workspaceIndex].$property" `
                                -Status 'Preserved' `
                                -Description 'Unknown Fabric workspace property. Setup reports it and preserves it.'))
                }
            }
        }
    }

    if ($Configuration.Contains('deploymentAssurance') -and $Configuration.deploymentAssurance -is [System.Collections.IDictionary]) {
        $assurance = $Configuration.deploymentAssurance
        foreach ($property in @($assurance.Keys | Sort-Object)) {
            if ([string]$property -in $nested['deploymentAssurance']) { continue }
            $records.Add((Get-SetupConfigurationOwnershipMember `
                        -Path "deploymentAssurance.$property" `
                        -Status 'Preserved' `
                        -Description 'Unknown deployment assurance setting. Setup reports it and preserves it.'))
        }
        if ($assurance.Contains('backup') -and $assurance.backup -is [System.Collections.IDictionary]) {
            foreach ($property in @($assurance.backup.Keys | Sort-Object)) {
                if ([string]$property -in $nested['deploymentAssurance.backup']) { continue }
                $records.Add((Get-SetupConfigurationOwnershipMember `
                            -Path "deploymentAssurance.backup.$property" `
                            -Status 'Preserved' `
                            -Description 'Unknown deployment assurance backup setting. Setup reports it and preserves it.'))
            }
        }
    }

    foreach ($containerName in @('dataJobs', 'buildValidation', 'solutionCheck', 'buildVersion', 'export', 'build', 'workarounds')) {
        if (-not $Configuration.Contains($containerName) -or $Configuration[$containerName] -isnot [System.Collections.IDictionary]) { continue }
        foreach ($property in @($Configuration[$containerName].Keys | Sort-Object)) {
            if ([string]$property -in $nested[$containerName]) { continue }
            if ($nested.Contains($containerName + ".$property")) { continue }
            $records.Add((Get-SetupConfigurationOwnershipMember `
                        -Path "$containerName.$property" `
                        -Status 'Preserved' `
                        -Description 'Supported setting that guided setup does not edit.'))
        }
    }

    if ($Configuration.Contains('hooks') -and $Configuration.hooks -is [System.Collections.IDictionary]) {
        $knownStages = @(Get-SetupDeploymentHookStageName)
        foreach ($stage in @($Configuration.hooks.Keys | Sort-Object)) {
            if ([string]$stage -in $knownStages) { continue }
            $records.Add((Get-SetupConfigurationOwnershipMember `
                        -Path "hooks.$stage" `
                        -Status 'Unsupported' `
                        -Description 'Unknown hook stage; the runtime never invokes it. Remove or correct the name.'))
        }
    }

    return @($records.ToArray())
}

function Get-SetupConfigurationOwnershipSummary {
    <#
    .SYNOPSIS
        Returns a one-line count of managed, preserved and unsupported settings.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object[]]$Ownership = @())

    $managed = @($Ownership | Where-Object { $_.Status -eq 'Managed' }).Count
    $preserved = @($Ownership | Where-Object { $_.Status -eq 'Preserved' }).Count
    $unsupported = @($Ownership | Where-Object { $_.Status -eq 'Unsupported' }).Count
    return "$managed setup-managed, $preserved preserved, $unsupported unsupported"
}

function Get-SetupConfigurationOwnershipAttention {
    # Returns the preserved and unsupported entries that preview should explain.
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][object[]]$Ownership = @())

    return @($Ownership | Where-Object { $_.Status -ne 'Managed' })
}

function Get-SetupConfigurationOwnershipWarning {
    <#
    .SYNOPSIS
        Returns a warning when the configuration contains unsupported keys.
    .PARAMETER Configuration
        Imported alm-config.psd1 data.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    $unsupported = @(Get-SetupConfigurationOwnership -Configuration $Configuration | Where-Object { $_.Status -eq 'Unsupported' })
    if ($unsupported.Count -eq 0) { return '' }
    return "$($unsupported.Count) unsupported setting(s) are preserved but not understood by setup: $(@($unsupported | ForEach-Object { $_.Path }) -join ', ')."
}

function Show-SetupConfigurationOwnershipForPath {
    <#
    .SYNOPSIS
        Reports ownership for a configuration file without blocking setup.
    .DESCRIPTION
        Preview can run against a scaffold whose configuration is intentionally
        invalid. A parse error is reported as guidance and does not stop the preview;
        Apply validates the configuration separately and blocks publication.
    .PARAMETER ConfigPath
        Path to the alm-config.psd1 file to inspect.
    .PARAMETER Heading
        Report heading.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter()][string]$Heading = 'Configuration ownership'
    )

    try {
        $configuration = Get-AlmConfigForSetup -ConfigPath $ConfigPath
    }
    catch {
        Write-Host "Configuration ownership is unavailable until alm-config.psd1 parses: $($_.Exception.Message)" -ForegroundColor Yellow
        return
    }
    Show-SetupConfigurationOwnership -Configuration $configuration -Heading $Heading
}

function Show-SetupConfigurationOwnership {
    <#
    .SYNOPSIS
        Renders configuration ownership in the console or browser.
    .DESCRIPTION
        Managed counts stay in a summary line; preserved and unsupported entries get a
        row each so reviewers see which values stay manual before applying. The browser
        receives the same rows as a table block.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Renders the ownership collection as one report.')]
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration,
        [Parameter()][string]$Heading = 'Configuration ownership'
    )

    $ownership = @(Get-SetupConfigurationOwnership -Configuration $Configuration)
    $summary = Get-SetupConfigurationOwnershipSummary -Ownership $ownership
    $attention = @(Get-SetupConfigurationOwnershipAttention -Ownership $ownership)
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in $attention) {
        $rows.Add(@($entry.Path, $entry.Ownership, $entry.Description))
    }

    if ($null -ne (Get-SetupWebHost)) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = $Heading
                columns = @('Setting', 'Ownership', 'Meaning')
                rows    = @($rows)
            })
        Write-Host "$Heading - $summary" -ForegroundColor Green
        foreach ($row in $rows) { Write-Host ("  {0} | {1}" -f $row[0], $row[1]) -ForegroundColor Yellow }
        return
    }

    [Spectre.Console.AnsiConsole]::MarkupLine("[bold green]$Heading[/] [grey]- $(ConvertTo-SpectreMarkupLiteral -Text $summary)[/]")
    if ($rows.Count -eq 0) {
        Write-Host 'Every configured setting is setup-managed.' -ForegroundColor DarkGray
        return
    }
    $table = New-SpectreTable -Columns @('Setting', 'Ownership', 'Meaning')
    foreach ($row in $rows) { Add-SpectreTableRow -Table $table -Cells $row }
    [Spectre.Console.AnsiConsole]::Write($table)
}
