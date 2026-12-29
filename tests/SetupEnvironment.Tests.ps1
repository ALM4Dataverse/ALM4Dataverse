BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    . (Join-Path $repoRoot 'tests/helpers/SetupTestHelpers.ps1')
    function Get-VSTeamServiceEndpoint {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Mock command signature; Pester inspects this argument.')]
        [CmdletBinding()]
        param($ProjectName)
    }
    # These fallback implementations fail closed if a case misses a mock; the write stub
    # still honors ShouldProcess so a declined mutation cannot be mistaken for a live write.
    function Get-DataverseConnection {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Url', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($Url, $AccessToken)
        throw 'Unexpected live connection.'
    }
    function Get-DataverseEnvironment {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Mock command signature; Pester invokes the token callback.')]
        [CmdletBinding()]
        param($AccessToken)
        throw 'Unexpected live environment discovery.'
    }
    function Get-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Connection', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TableName', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'FilterValues', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Columns', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Top', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($Connection, $TableName, $FilterValues, $Columns, $Top)
        throw 'Unexpected live read.'
    }
    function Set-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Connection', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'CreateOnly', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PassThru', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Id', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'InputObject', Justification = 'Pester mock command parameter.')]
        [CmdletBinding(SupportsShouldProcess = $true)]
        param($Connection, $TableName, [switch]$CreateOnly, [switch]$PassThru, $Id, [Parameter(ValueFromPipeline)]$InputObject)
        process {
            if ($PSCmdlet.ShouldProcess($TableName, 'Write Dataverse record')) { throw 'Unexpected live write.' }
        }
    }
    function New-DataverseSdkObject {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Pester stub creates only an in-memory request object.')]
        [CmdletBinding()]
        param([string]$TypeName, [object[]]$ArgumentList)
        return [pscustomobject]@{
            TypeName = $TypeName
            Arguments = @($ArgumentList)
            UserId = $null
            BusinessId = $null
            ReassignPrincipal = $null
        }
    }
    function Invoke-DataverseRequest {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Connection', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Request', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($Connection, $Request)
        throw 'Unexpected live request.'
    }
}

Describe '<Provider> credential and environment configuration' -ForEach @(
    @{ Provider = 'GitHub'; Source = 'setup-github.ps1'; CredentialHelper = 'Get-GitHubCredentialsForEnvironment'; ApplyHelper = 'Set-GitHubEnvironmentConfiguration' }
    @{ Provider = 'Azure DevOps'; Source = 'setup-azdo.ps1'; CredentialHelper = 'Get-PowerPlatformSCCredential'; ApplyHelper = 'Set-AzDoEnvironmentConfiguration' }
) {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint $Source
        # Load provider function bodies without executing installer bootstrap/authentication.
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        $script:ALM4DataverseRef = 'stable'
        $script:credentialAnswers = [System.Collections.Generic.Queue[int]]::new()
        $script:environmentCredential = [pscustomobject]@{ Name = 'App'; ApplicationId = '00000000-0000-0000-0000-000000000001'; ApplicationObjectId = $null; TenantId = 'example.com'; ClientSecret = $null; HasExistingSecret = $true; AuthType = 'WIF'; IsExistingServiceConnection = $false }
        Mock Write-SetupGuidance {}
        Mock Select-FromMenu {
            if ($script:credentialAnswers.Count -eq 0) { throw "Unexpected credential menu: $Title" }
            $script:credentialAnswers.Dequeue()
        }
        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = 'fake-token' } }
        Mock Invoke-RestMethod { [pscustomobject]@{ value = @() } }
        $script:entraState = [pscustomobject]@{
            TenantId                 = 'example.com'
            UserObjectId             = 'example-user'
            DirectoryRoles           = @()
            CanCreateApplications    = $true
            CanManageAllApplications = $true
            CanReadApplications      = $true
        }
        Mock Get-EntraIdApplicationManagementState { $script:entraState }
        Mock Test-EntraIdApplicationManagement { $true }
        $script:validatedCredential = [pscustomobject]@{
            Name                        = 'Manual'
            ApplicationId               = '00000000-0000-0000-0000-000000000001'
            ApplicationObjectId         = 'object-id'
            ClientSecret                = 'fake-client-secret-value'
            TenantId                    = 'example.com'
            AuthType                    = 'WIF'
            RotateSecret                = $false
            IsExistingServiceConnection = $false
            Validation                  = [pscustomobject]@{ HasServicePrincipal = $true }
        }
        Mock Read-SetupEntraIdApplicationCredential { $script:validatedCredential }
        $script:searchedApplication = [pscustomobject]@{ appId = 'searched-app'; displayName = 'Searched App'; id = 'searched-object' }
        Mock Select-EntraIdApplicationBySearch { $null }
        Mock Get-VSTeamServiceEndpoint { @() }
        Mock Resolve-EntraIdApplicationByAppId { [pscustomobject]@{ id = 'object-id'; displayName = 'App' } }
        Mock New-EntraIdApplicationSecret { 'fake-rotated-secret' }
        Mock New-EntraIdApplication { [pscustomobject]@{ ApplicationId = 'new-app'; AuthType = $AuthType } }
        Mock Initialize-EntraIdServicePrincipal { [pscustomobject]@{ id = 'service-principal-id' } }
        Mock Read-TextWithDefault { if ($Prompt -like '*ID*') { '00000000-0000-0000-0000-000000000001' } else { 'Manual' } }
        Mock Read-SecretText { 'fake-client-secret-value' }
        Mock Read-YesNo { $true }
        $script:credentialParameters = @{ TenantId = 'example.com'; EnvironmentName = 'TEST' }
        if ($Provider -eq 'GitHub') { $script:credentialParameters.RepoName = 'repo' }
        else { $script:credentialParameters.ProjectName = 'project' }
    }

    It 'reuses WIF credentials without creating an application or secret' {
        $script:credentialAnswers.Enqueue(0)
        $script:credentialParameters.ExistingCredential = $script:environmentCredential
        $result = & $CredentialHelper @script:credentialParameters
        $result.ApplicationId | Should -Be $script:environmentCredential.ApplicationId
        $result.AuthType | Should -Be WIF
        Should -Invoke New-EntraIdApplication -Times 0 -Exactly
        Should -Invoke New-EntraIdApplicationSecret -Times 0 -Exactly
    }

    It 'keeps or explicitly rotates an existing secret without changing the original fixture' -ForEach @(
        @{ Rotate = 0 }
        @{ Rotate = 1 }
    ) {
        $script:credentialAnswers.Enqueue(0)
        $script:credentialAnswers.Enqueue($Rotate)
        $script:environmentCredential.AuthType = 'Secret'
        $script:credentialParameters.ExistingCredential = $script:environmentCredential
        $result = & $CredentialHelper @script:credentialParameters
        $script:environmentCredential.ClientSecret | Should -BeNullOrEmpty
        $result.ClientSecret | Should -BeNullOrEmpty
        $result.RotateSecret | Should -Be ([bool]$Rotate)
        # Rotation is deferred until Apply, so selection must not write a secret.
        Should -Invoke New-EntraIdApplicationSecret -Times 0 -Exactly
    }

    It 'creates the explicitly selected new application authentication mode' -ForEach @(
        @{ AuthIndex = 0; ExpectedAuth = 'WIF' }
        @{ AuthIndex = 1; ExpectedAuth = 'Secret' }
    ) {
        $script:credentialAnswers.Enqueue(0)
        $script:credentialAnswers.Enqueue($AuthIndex)
        $result = & $CredentialHelper @script:credentialParameters
        $result.AuthType | Should -Be $ExpectedAuth
        Should -Invoke New-EntraIdApplication -Times 1 -Exactly -ParameterFilter { $AuthType -eq $ExpectedAuth -and $CreateNew }
    }

    It 'ignores endpoint entries without a name while selecting Azure DevOps credentials' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Get-VSTeamServiceEndpoint { [pscustomobject]@{ id = 'unnamed-endpoint' } }
        $script:credentialAnswers.Enqueue(0)
        $script:credentialAnswers.Enqueue(0)

        $result = & $CredentialHelper @script:credentialParameters

        $result.AuthType | Should -Be 'WIF'
    }

    It 'reuses cached credentials by identity' {
        $script:credentialAnswers.Enqueue(4)
        $script:credentialParameters.ExistingCredentials = @($script:environmentCredential)
        & $CredentialHelper @script:credentialParameters | Should -Be $script:environmentCredential
    }

    It 'validates a manually entered application before returning it' {
        $script:credentialAnswers.Enqueue(1)
        $result = & $CredentialHelper @script:credentialParameters
        $result | Should -Be $script:validatedCredential
        Should -Invoke Read-SetupEntraIdApplicationCredential -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'Manual' -and
            [string]::IsNullOrWhiteSpace($ApplicationId) -and
            $ProviderName -eq $(if ($Provider -eq 'GitHub') { 'GitHub' } else { 'AzureDevOps' })
        }
        Should -Invoke Initialize-EntraIdServicePrincipal -Times 0 -Exactly
    }

    It 'returns to credential selection when application validation is backed out' {
        $script:credentialAnswers.Enqueue(1)
        $script:credentialAnswers.Enqueue(1)
        $script:credentialReadAttempt = 0
        Mock Read-SetupEntraIdApplicationCredential {
            $script:credentialReadAttempt++
            if ($script:credentialReadAttempt -eq 1) {
                return [pscustomobject]@{ BackRequested = $true }
            }
            return $script:validatedCredential
        }

        $result = & $CredentialHelper @script:credentialParameters

        $result | Should -Be $script:validatedCredential
        Should -Invoke Read-SetupEntraIdApplicationCredential -Times 2 -Exactly
        Should -Invoke Select-FromMenu -Times 2 -Exactly
        Should -Invoke Initialize-EntraIdServicePrincipal -Times 0 -Exactly
    }

    It 'continues with supplied credentials when Entra checks cannot read the app' {
        $script:validatedCredential.Validation = [pscustomobject]@{
            CheckFailed          = $true
            CheckError           = 'Could not read the application: 403 Forbidden'
            HasServicePrincipal = $null
        }
        $script:credentialAnswers.Enqueue(1)
        Mock Write-Warning {}

        $result = & $CredentialHelper @script:credentialParameters

        $result | Should -Be $script:validatedCredential
        Should -Invoke Initialize-EntraIdServicePrincipal -Times 0 -Exactly
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*Could not verify the enterprise application*'
        }
    }

    It 'reuses a supplied AzDO service connection when endpoint inspection is denied' -Skip:($Provider -ne 'Azure DevOps') {
        $script:environmentCredential.IsExistingServiceConnection = $true
        $script:credentialParameters.ExistingCredential = $script:environmentCredential
        $script:credentialAnswers.Enqueue(0)
        Mock Get-VSTeamServiceEndpoint { throw '403 Forbidden' }
        Mock Write-Warning {}

        $result = & $CredentialHelper @script:credentialParameters

        $result.ApplicationId | Should -Be $script:environmentCredential.ApplicationId
        $result.IsExistingServiceConnection | Should -BeTrue
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*Existing credentials already supplied to setup remain available*'
        }
    }

    It 'guides manual application creation and validates the resulting ID' {
        $script:credentialAnswers.Enqueue(2)
        $result = & $CredentialHelper @script:credentialParameters
        $result | Should -Be $script:validatedCredential
        Should -Invoke Read-SetupEntraIdApplicationCredential -Times 1 -Exactly -ParameterFilter {
            [bool]$ShowCreationInstructions
        }
        Should -Invoke Initialize-EntraIdServicePrincipal -Times 0 -Exactly
    }

    It 'searches for an existing application and validates the selection' {
        Mock Select-EntraIdApplicationBySearch { $script:searchedApplication }
        $script:credentialAnswers.Enqueue(3)
        $result = & $CredentialHelper @script:credentialParameters
        $result | Should -Be $script:validatedCredential
        Should -Invoke Select-EntraIdApplicationBySearch -Times 1 -Exactly
        Should -Invoke Read-SetupEntraIdApplicationCredential -Times 1 -Exactly -ParameterFilter {
            $ApplicationId -eq 'searched-app'
        }
        Should -Invoke Initialize-EntraIdServicePrincipal -Times 0 -Exactly
    }

    It 'returns to the credential menu when search is cancelled' {
        $script:credentialAnswers.Enqueue(3)
        $script:credentialAnswers.Enqueue(1)
        $result = & $CredentialHelper @script:credentialParameters
        $result | Should -Be $script:validatedCredential
        Should -Invoke Select-EntraIdApplicationBySearch -Times 1 -Exactly
        Should -Invoke Read-SetupEntraIdApplicationCredential -Times 1 -Exactly
        Should -Invoke Select-FromMenu -Times 2 -Exactly
    }

    It 'disables application search when the account cannot list applications' {
        $script:entraState.CanReadApplications = $false
        $script:credentialAnswers.Enqueue(3)
        $script:credentialAnswers.Enqueue(1)
        $result = & $CredentialHelper @script:credentialParameters
        $result | Should -Be $script:validatedCredential
        Should -Invoke Select-FromMenu -Times 2 -Exactly -ParameterFilter {
            $DimItems -contains 'Search for an existing application by name [requires Entra ID permissions]'
        }
    }

    It 'disables creating an application when the signed-in account cannot create app registrations' {
        $script:entraState.CanCreateApplications = $false
        $script:validatedCredential.Validation.HasServicePrincipal = $false
        $script:credentialAnswers.Enqueue(0) # Dimmed Create new
        $script:credentialAnswers.Enqueue(1) # Enter existing details
        $result = & $CredentialHelper @script:credentialParameters
        $result | Should -Be $script:validatedCredential
        Should -Invoke New-EntraIdApplication -Times 0 -Exactly
        Should -Invoke Read-SetupEntraIdApplicationCredential -Times 1 -Exactly
        Should -Invoke Initialize-EntraIdServicePrincipal -Times 1 -Exactly -ParameterFilter { $CreateIfMissing -eq $false }
        Should -Invoke Select-FromMenu -Times 2 -Exactly -ParameterFilter {
            $DimItems -contains 'Create new App Registration (Entra ID) [requires Entra ID permissions]'
        }
    }

    It 'disables rotating an existing secret when the account cannot manage the application' {
        Mock Test-EntraIdApplicationManagement { $false }
        $script:environmentCredential.AuthType = 'Secret'
        $script:credentialParameters.ExistingCredential = $script:environmentCredential
        $script:credentialAnswers.Enqueue(0) # Use existing
        $script:credentialAnswers.Enqueue(1) # Dimmed rotation
        $script:credentialAnswers.Enqueue(0) # Keep
        $result = & $CredentialHelper @script:credentialParameters
        $result.RotateSecret | Should -BeFalse
        Should -Invoke New-EntraIdApplicationSecret -Times 0 -Exactly
        Should -Invoke Select-FromMenu -Times 2 -Exactly -ParameterFilter {
            $DimItems -contains 'Generate a new client secret when changes are applied [requires Entra ID permissions]'
        }
    }

    It 'disables reusing a WIF credential when the account cannot manage its application' {
        Mock Test-EntraIdApplicationManagement { $false }
        $script:credentialParameters.ExistingCredentials = @($script:environmentCredential)
        $script:credentialAnswers.Enqueue(4) # Dimmed cached WIF credential
        $script:credentialAnswers.Enqueue(0) # Create new
        $script:credentialAnswers.Enqueue(0) # Supported auth type for a new application
        $result = & $CredentialHelper @script:credentialParameters
        $result.ApplicationId | Should -Be 'new-app'
        Should -Invoke New-EntraIdApplication -Times 1 -Exactly
        Should -Invoke Select-FromMenu -Times 2 -Exactly -ParameterFilter {
            $DimItems -contains 'Reuse: App (00000000-0000-0000-0000-000000000001) [requires Entra ID permissions]'
        }
    }

    It 'keeps write actions available when permission detection cannot answer' {
        $script:entraState.CanCreateApplications = $null
        $script:entraState.CanManageAllApplications = $null
        Mock Test-EntraIdApplicationManagement { $null }
        $script:environmentCredential.AuthType = 'Secret'
        $script:credentialParameters.ExistingCredential = $script:environmentCredential
        $script:credentialAnswers.Enqueue(0) # Use existing
        $script:credentialAnswers.Enqueue(1) # Rotation remains selectable
        $result = & $CredentialHelper @script:credentialParameters
        $result.RotateSecret | Should -BeTrue
        Should -Invoke Select-FromMenu -Times 2 -Exactly
    }

    It 'does not choose credentials after a cancelled selection' {
        Mock Select-FromMenu { $null }
        { & $CredentialHelper @script:credentialParameters } | Should -Throw '*No credential selected*'
        Should -Invoke New-EntraIdApplication -Times 0 -Exactly
    }

    It 'configures service identity and permissions for <AuthType> credentials' -ForEach @(
        @{ AuthType = 'WIF' }
        @{ AuthType = 'Secret' }
    ) {
        $script:environmentCredential.AuthType = $AuthType
        $script:environmentCredential.ApplicationObjectId = 'object-id'
        $script:environmentCredential.ClientSecret = 'fake-client-secret-value'
        $environment = [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://test.example.com'; Credentials = $script:environmentCredential; ServiceAccountUPN = 'service@example.com'; ServiceAccountBusinessUnit = 'Contoso'; IsDevelopmentEnvironment = $false; IsBuildValidationEnvironment = $false }
        Mock Add-EntraIdFederatedCredential {}
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
        if ($Provider -eq 'GitHub') {
            Mock Initialize-GitHubEnvironment {}
            Mock Set-GitHubEnvironmentVariable {}
            Mock Set-GitHubEnvironmentSecret {}
            Mock Set-GitHubPrefixedEnvironmentCredential {}
            Mock Remove-GitHubActionsVariable {}
            Set-GitHubEnvironmentConfiguration -EnvironmentConfiguration $environment -TenantId example.com -RepoOwner owner -RepoName repo -RepoFullName owner/repo -RepoOwnerId 1 -RepoId 2 -UseImmutableWifSubject $true
            Should -Invoke Set-GitHubEnvironmentVariable -Times 5 -Exactly
            Should -Invoke Set-GitHubEnvironmentVariable -Times 1 -Exactly -ParameterFilter {
                $VariableName -eq 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' -and $VariableValue -eq 'Contoso'
            }
            Set-GitHubEnvironmentConfiguration -EnvironmentConfiguration $environment -TenantId example.com -RepoOwner owner -RepoName repo -RepoFullName owner/repo -RepoOwnerId 1 -RepoId 2 -UseImmutableWifSubject $false -UseGitHubEnvironments $false -UseRepositoryVariablePrefix $false
            Should -Invoke Set-GitHubPrefixedEnvironmentCredential -Times 1 -Exactly -ParameterFilter { -not $UseEnvironmentPrefix -and $ServiceAccountBusinessUnit -eq 'Contoso' }
        }
        else {
            Mock Initialize-AzDoServiceEndpoint { [pscustomobject]@{ id = 3; authorization = [pscustomobject]@{ parameters = [pscustomobject]@{ workloadIdentityFederationIssuer = 'issuer'; workloadIdentityFederationSubject = 'subject' } } } }
            Mock Initialize-AzDoEnvironment { [pscustomobject]@{ id = 4 } }
            Mock Initialize-AzDoPipelinePermission {}
            Mock Initialize-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
            Set-AzDoEnvironmentConfiguration -EnvironmentConfiguration $environment -OrganizationName org -ProjectName project -ExportPipeline ([pscustomobject]@{ id = 1 }) -DeployPipeline ([pscustomobject]@{ id = 2 }) -AnalysisPipeline ([pscustomobject]@{ id = 3 })
            Should -Invoke Initialize-AzDoPipelinePermission -Times 3 -Exactly -ParameterFilter { $PipelineId -eq 2 }
            Should -Invoke Initialize-AzDoPipelinePermission -Times 3 -Exactly -ParameterFilter { $PipelineId -eq 3 }
            Should -Invoke Initialize-AzDoVariableGroup -Times 1 -Exactly -ParameterFilter { $RequireDeploymentApproval }
            $environment.IsDevelopmentEnvironment = $true
            Set-AzDoEnvironmentConfiguration -EnvironmentConfiguration $environment -OrganizationName org -ProjectName project -ExportPipeline ([pscustomobject]@{ id = 1 }) -DeployPipeline ([pscustomobject]@{ id = 2 })
            Should -Invoke Initialize-AzDoEnvironment -Times 1 -Exactly
            Should -Invoke Initialize-AzDoVariableGroup -Times 1 -Exactly -ParameterFilter { -not $RequireDeploymentApproval }
        }
        Should -Invoke Initialize-DataverseApplicationUser -Times 2 -Exactly
        Should -Invoke Initialize-DataverseServiceAccountUser -Times 2 -Exactly -ParameterFilter { $BusinessUnitName -eq 'Contoso' }
        if ($AuthType -eq 'WIF') { Should -Invoke Add-EntraIdFederatedCredential -Times 2 -Exactly }
        else { Should -Invoke Add-EntraIdFederatedCredential -Times 0 -Exactly }
    }

    It 'removes stale GitHub environment business-unit variables when the business unit is empty' -Skip:($Provider -ne 'GitHub') {
        $environment = [pscustomobject]@{
            ShortName                    = 'TEST'
            Url                          = 'https://test.example.com'
            Credentials                  = $script:environmentCredential
            ServiceAccountUPN            = 'service@example.com'
            ServiceAccountBusinessUnit   = ''
            IsDevelopmentEnvironment     = $false
            IsBuildValidationEnvironment = $false
        }
        Mock Add-EntraIdFederatedCredential {}
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
        Mock Initialize-GitHubEnvironment {}
        Mock Set-GitHubEnvironmentVariable {}
        Mock Set-GitHubEnvironmentSecret {}
        Mock Remove-GitHubActionsVariable {}
        Mock Set-GitHubPrefixedEnvironmentCredential {}

        Set-GitHubEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -TenantId example.com `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseImmutableWifSubject $true

        Should -Invoke Set-GitHubEnvironmentVariable -Times 0 -Exactly -ParameterFilter { $VariableName -eq 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { $EnvironmentName -eq 'TEST' -and $VariableName -eq 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { [string]::IsNullOrWhiteSpace($EnvironmentName) -and $VariableName -eq 'TEST_DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { [string]::IsNullOrWhiteSpace($EnvironmentName) -and $VariableName -eq 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { [string]::IsNullOrWhiteSpace($EnvironmentName) -and $VariableName -eq 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 4 -Exactly
        Should -Invoke Initialize-DataverseServiceAccountUser -Times 1 -Exactly -ParameterFilter { $BusinessUnitName -eq '' }
    }

    It 'removes stale GitHub repository business-unit variables when the business unit is empty' -Skip:($Provider -ne 'GitHub') {
        $environment = [pscustomobject]@{
            ShortName                    = 'TEST'
            Url                          = 'https://test.example.com'
            Credentials                  = $script:environmentCredential
            ServiceAccountUPN            = 'service@example.com'
            ServiceAccountBusinessUnit   = ''
            IsDevelopmentEnvironment     = $false
            IsBuildValidationEnvironment = $false
        }
        Mock Add-EntraIdFederatedCredential {}
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
        Mock Initialize-GitHubEnvironment {}
        Mock Set-GitHubEnvironmentVariable {}
        Mock Set-GitHubEnvironmentSecret {}
        Mock Remove-GitHubActionsVariable {}
        Mock Set-GitHubPrefixedEnvironmentCredential {}

        Set-GitHubEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -TenantId example.com `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseImmutableWifSubject $true `
            -UseGitHubEnvironments $false `
            -UseRepositoryVariablePrefix $true

        Should -Invoke Set-GitHubPrefixedEnvironmentCredential -Times 1 -Exactly -ParameterFilter { $UseEnvironmentPrefix -and $ServiceAccountBusinessUnit -eq '' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { $EnvironmentName -eq 'TEST' -and $VariableName -eq 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { [string]::IsNullOrWhiteSpace($EnvironmentName) -and $VariableName -eq 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { [string]::IsNullOrWhiteSpace($EnvironmentName) -and $VariableName -eq 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 3 -Exactly
    }

    It 'removes stale GitHub business-unit variables from inactive scopes when a named unit is selected' -Skip:($Provider -ne 'GitHub') {
        $environment = [pscustomobject]@{
            ShortName                    = 'TEST'
            Url                          = 'https://test.example.com'
            Credentials                  = $script:environmentCredential
            ServiceAccountUPN            = 'service@example.com'
            ServiceAccountBusinessUnit   = 'Contoso'
            IsDevelopmentEnvironment     = $false
            IsBuildValidationEnvironment = $false
        }
        Mock Add-EntraIdFederatedCredential {}
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
        Mock Initialize-GitHubEnvironment {}
        Mock Set-GitHubEnvironmentVariable {}
        Mock Set-GitHubEnvironmentSecret {}
        Mock Remove-GitHubActionsVariable {}
        Mock Set-GitHubPrefixedEnvironmentCredential {}

        Set-GitHubEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -TenantId example.com `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseImmutableWifSubject $true

        Should -Invoke Set-GitHubEnvironmentVariable -Times 1 -Exactly -ParameterFilter { $VariableName -eq 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' -and $VariableValue -eq 'Contoso' }
        Should -Invoke Remove-GitHubActionsVariable -Times 0 -Exactly -ParameterFilter { $EnvironmentName -eq 'TEST' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { $VariableName -eq 'TEST_DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { $VariableName -eq 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { $VariableName -eq 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 3 -Exactly

        Set-GitHubEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -TenantId example.com `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseImmutableWifSubject $true `
            -UseGitHubEnvironments $false `
            -UseRepositoryVariablePrefix $true

        Should -Invoke Set-GitHubPrefixedEnvironmentCredential -Times 1 -Exactly -ParameterFilter { $UseEnvironmentPrefix -and $ServiceAccountBusinessUnit -eq 'Contoso' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { $EnvironmentName -eq 'TEST' -and $VariableName -eq 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 2 -Exactly -ParameterFilter { [string]::IsNullOrWhiteSpace($EnvironmentName) -and $VariableName -eq 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 2 -Exactly -ParameterFilter { [string]::IsNullOrWhiteSpace($EnvironmentName) -and $VariableName -eq 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' }
        Should -Invoke Remove-GitHubActionsVariable -Times 6 -Exactly
    }

    It 'retains provider variables when a configured variables file branch differs from the publication branch' {
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.com'
            Credentials = $script:environmentCredential
            ServiceAccountUPN = 'service@example.com'
            ServiceAccountBusinessUnit = 'Contoso'
            IsDevelopmentEnvironment = $false
            IsBuildValidationEnvironment = $false
            DataverseRuntimeValues = @{
                DataverseEnvVar_contoso_Url = [pscustomobject]@{ Value = 'https://api.test.invalid'; IsConfigured = $true; IsSensitive = $false }
            }
        }
        $sources = [ordered]@{
            variables = @{ mode = 'repository'; file = @{ path = 'environments/TEST.values.json'; branch = 'config-branch' } }
        }
        Mock Add-EntraIdFederatedCredential {}
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
        if ($Provider -eq 'GitHub') {
            Mock Initialize-GitHubEnvironment {}
            Mock Set-GitHubEnvironmentVariable {}
            Mock Set-GitHubEnvironmentSecret {}
            Mock Set-GitHubPrefixedEnvironmentCredential {}
            Mock Remove-GitHubActionsVariable {}
            Set-GitHubEnvironmentConfiguration -EnvironmentConfiguration $environment -TenantId example.com -RepoOwner owner -RepoName repo -RepoFullName owner/repo -RepoOwnerId 1 -RepoId 2 -UseImmutableWifSubject $true -EnvironmentValueSources $sources -PublishBranch main
            Should -Invoke Set-GitHubEnvironmentVariable -Times 1 -Exactly -ParameterFilter { $VariableName -eq 'DataverseEnvVar_contoso_Url' -and $VariableValue -eq 'https://api.test.invalid' }
            Should -Invoke Remove-GitHubActionsVariable -Times 0 -Exactly -ParameterFilter { $VariableName -eq 'DataverseEnvVar_contoso_Url' }
        }
        else {
            Mock Initialize-AzDoServiceEndpoint { [pscustomobject]@{ id = 3 } }
            Mock Initialize-AzDoEnvironment { [pscustomobject]@{ id = 4 } }
            Mock Initialize-AzDoPipelinePermission {}
            Mock Initialize-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
            Mock Update-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
            Set-AzDoEnvironmentConfiguration -EnvironmentConfiguration $environment -OrganizationName org -ProjectName project -DeployPipeline ([pscustomobject]@{ id = 2 }) -AnalysisPipeline ([pscustomobject]@{ id = 3 }) -EnvironmentValueSources $sources -PublishBranch main
            Should -Invoke Update-AzDoVariableGroup -Times 1 -Exactly -ParameterFilter { $Variables.ContainsKey('DataverseEnvVar_contoso_Url') -and @($VariablesToDelete) -notcontains 'DataverseEnvVar_contoso_Url' }
        }
    }

    It 'retains provider secrets when a configured variables file branch differs from the publication branch' {
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.com'
            Credentials = $script:environmentCredential
            ServiceAccountUPN = 'service@example.com'
            ServiceAccountBusinessUnit = 'Contoso'
            IsDevelopmentEnvironment = $false
            IsBuildValidationEnvironment = $false
            DataverseRuntimeValues = @{
                DataverseEnvVar_contoso_ApiKey = [pscustomobject]@{ Value = 'api-secret'; IsConfigured = $true; IsSensitive = $true }
                DataverseEnvVar_contoso_RemovedUrl = [pscustomobject]@{ Value = 'https://old.example.invalid'; IsConfigured = $true; IsSensitive = $false }
                DataverseEnvVar_contoso_RemovedSecret = [pscustomobject]@{ Value = 'old-secret'; IsConfigured = $true; IsSensitive = $true }
            }
        }
        $runtimeRequirements = @([pscustomobject]@{ RuntimeName = 'DataverseEnvVar_contoso_ApiKey' })
        $sources = [ordered]@{
            variables = @{ mode = 'repository'; file = @{ path = 'environments/TEST.values.json'; branch = 'config-branch' } }
            secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-test-kv'; convention = @{ enabled = $true; template = '{environmentPrefix}-{name}' } } }
        }
        Mock Add-EntraIdFederatedCredential {}
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
        Mock Set-SetupEnvironmentKeyVaultSecrets {}
        if ($Provider -eq 'GitHub') {
            Mock Initialize-GitHubEnvironment {}
            Mock Set-GitHubEnvironmentVariable {}
            Mock Set-GitHubEnvironmentSecret {}
            Mock Set-GitHubPrefixedEnvironmentCredential {}
            Mock Remove-GitHubActionsVariable {}
            Mock Remove-GitHubActionsSecret {}
            Set-GitHubEnvironmentConfiguration -EnvironmentConfiguration $environment -TenantId example.com -RepoOwner owner -RepoName repo -RepoFullName owner/repo -RepoOwnerId 1 -RepoId 2 -UseImmutableWifSubject $true -RuntimeValueRequirements $runtimeRequirements -EnvironmentValueSources $sources -PublishBranch main
            Should -Invoke Set-SetupEnvironmentKeyVaultSecrets -Times 0 -Exactly
            Should -Invoke Set-GitHubEnvironmentSecret -Times 1 -Exactly -ParameterFilter { $SecretName -eq 'DataverseEnvVar_contoso_ApiKey' -and $SecretValue -eq 'api-secret' }
            Should -Invoke Remove-GitHubActionsSecret -Times 0 -Exactly -ParameterFilter { $SecretName -eq 'DataverseEnvVar_contoso_ApiKey' }
            Should -Invoke Remove-GitHubActionsVariable -Times 0 -Exactly -ParameterFilter { $VariableName -like 'DataverseEnvVar_*' }
            Should -Invoke Remove-GitHubActionsSecret -Times 0 -Exactly
        }
        else {
            Mock Initialize-AzDoServiceEndpoint { [pscustomobject]@{ id = 3 } }
            Mock Initialize-AzDoEnvironment { [pscustomobject]@{ id = 4 } }
            Mock Initialize-AzDoPipelinePermission {}
            Mock Initialize-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
            Mock Update-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
            Set-AzDoEnvironmentConfiguration -EnvironmentConfiguration $environment -OrganizationName org -ProjectName project -DeployPipeline ([pscustomobject]@{ id = 2 }) -AnalysisPipeline ([pscustomobject]@{ id = 3 }) -RuntimeValueRequirements $runtimeRequirements -EnvironmentValueSources $sources -PublishBranch main
            Should -Invoke Set-SetupEnvironmentKeyVaultSecrets -Times 0 -Exactly
            Should -Invoke Update-AzDoVariableGroup -Times 1 -Exactly -ParameterFilter { $SecretVariables.ContainsKey('DataverseEnvVar_contoso_ApiKey') -and @($VariablesToDelete).Count -eq 0 }
        }
    }

    It 'retains provider secrets for runtime variables disabled from Key Vault mapping' {
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.com'
            Credentials = $script:environmentCredential
            ServiceAccountUPN = 'service@example.com'
            ServiceAccountBusinessUnit = 'Contoso'
            IsDevelopmentEnvironment = $false
            IsBuildValidationEnvironment = $false
            DataverseRuntimeValues = @{
                DataverseEnvVar_contoso_ApiKey = [pscustomobject]@{ Value = 'api-secret'; IsConfigured = $true; IsSensitive = $true }
            }
        }
        $sources = [ordered]@{
            secrets = @{
                mode = 'keyVault'
                keyVault = @{
                    name = 'contoso-test-kv'
                    convention = @{ enabled = $true; template = '{environmentPrefix}-{name}' }
                    secrets = @{ DataverseEnvVar_contoso_ApiKey = $false }
                }
            }
        }
        Mock Add-EntraIdFederatedCredential {}
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
        Mock Set-SetupEnvironmentKeyVaultSecrets {}
        if ($Provider -eq 'GitHub') {
            Mock Initialize-GitHubEnvironment {}
            Mock Set-GitHubEnvironmentVariable {}
            Mock Set-GitHubEnvironmentSecret {}
            Mock Set-GitHubPrefixedEnvironmentCredential {}
            Mock Remove-GitHubActionsVariable {}
            Mock Remove-GitHubActionsSecret {}
            Set-GitHubEnvironmentConfiguration -EnvironmentConfiguration $environment -TenantId example.com -RepoOwner owner -RepoName repo -RepoFullName owner/repo -RepoOwnerId 1 -RepoId 2 -UseImmutableWifSubject $true -EnvironmentValueSources $sources -PublishBranch main
            Should -Invoke Set-GitHubEnvironmentSecret -Times 1 -Exactly -ParameterFilter { $SecretName -eq 'DataverseEnvVar_contoso_ApiKey' -and $SecretValue -eq 'api-secret' }
            Should -Invoke Remove-GitHubActionsSecret -Times 0 -Exactly -ParameterFilter { $SecretName -eq 'DataverseEnvVar_contoso_ApiKey' }
        }
        else {
            Mock Initialize-AzDoServiceEndpoint { [pscustomobject]@{ id = 3 } }
            Mock Initialize-AzDoEnvironment { [pscustomobject]@{ id = 4 } }
            Mock Initialize-AzDoPipelinePermission {}
            Mock Initialize-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
            Mock Update-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
            Set-AzDoEnvironmentConfiguration -EnvironmentConfiguration $environment -OrganizationName org -ProjectName project -DeployPipeline ([pscustomobject]@{ id = 2 }) -AnalysisPipeline ([pscustomobject]@{ id = 3 }) -EnvironmentValueSources $sources -PublishBranch main
            Should -Invoke Update-AzDoVariableGroup -Times 1 -Exactly -ParameterFilter { $SecretVariables.ContainsKey('DataverseEnvVar_contoso_ApiKey') -and @($SecretsToDelete) -notcontains 'DataverseEnvVar_contoso_ApiKey' }
        }
    }

    It 'preserves provider values for pull-request publication while still writing Key Vault secrets' {
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.com'
            Credentials = $script:environmentCredential
            ServiceAccountUPN = 'service@example.com'
            ServiceAccountBusinessUnit = 'Contoso'
            IsDevelopmentEnvironment = $false
            IsBuildValidationEnvironment = $false
            DataverseRuntimeValues = @{
                DataverseEnvVar_contoso_Url = [pscustomobject]@{ Value = 'https://api.test.invalid'; IsConfigured = $true; IsSensitive = $false }
                DataverseEnvVar_contoso_ApiKey = [pscustomobject]@{ Value = 'api-secret'; IsConfigured = $true; IsSensitive = $true }
            }
        }
        $sources = [ordered]@{
            variables = @{ mode = 'repository'; file = @{ path = 'environments/TEST.values.json' } }
            secrets = @{ mode = 'keyVault'; keyVault = @{ name = 'contoso-test-kv'; convention = @{ enabled = $true; template = '{environmentPrefix}-{name}' } } }
        }
        $environment.DataverseRuntimeValues['DataverseEnvVar_contoso_Removed'] = [pscustomobject]@{ Value = ''; IsConfigured = $false; IsSensitive = $false }
        Mock Add-EntraIdFederatedCredential {}
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
        Mock Set-SetupEnvironmentKeyVaultSecrets {}
        if ($Provider -eq 'GitHub') {
            Mock Initialize-GitHubEnvironment {}
            Mock Set-GitHubEnvironmentVariable {}
            Mock Set-GitHubEnvironmentSecret {}
            Mock Set-GitHubPrefixedEnvironmentCredential {}
            Mock Remove-GitHubActionsVariable {}
            Mock Remove-GitHubActionsSecret {}
            Set-GitHubEnvironmentConfiguration -EnvironmentConfiguration $environment -TenantId example.com -RepoOwner owner -RepoName repo -RepoFullName owner/repo -RepoOwnerId 1 -RepoId 2 -UseImmutableWifSubject $true -EnvironmentValueSources $sources -PublishBranch main -PreserveProviderValues
            Should -Invoke Set-GitHubEnvironmentVariable -Times 1 -Exactly -ParameterFilter { $VariableName -eq 'DataverseEnvVar_contoso_Url' -and $VariableValue -eq 'https://api.test.invalid' }
            Should -Invoke Set-GitHubEnvironmentSecret -Times 1 -Exactly -ParameterFilter { $SecretName -eq 'DataverseEnvVar_contoso_ApiKey' -and $SecretValue -eq 'api-secret' }
            Should -Invoke Remove-GitHubActionsVariable -Times 0 -Exactly -ParameterFilter { $VariableName -like 'DataverseEnvVar_*' }
            Should -Invoke Remove-GitHubActionsSecret -Times 0 -Exactly
        }
        else {
            Mock Initialize-AzDoServiceEndpoint { [pscustomobject]@{ id = 3 } }
            Mock Initialize-AzDoEnvironment { [pscustomobject]@{ id = 4 } }
            Mock Initialize-AzDoPipelinePermission {}
            Mock Initialize-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
            Mock Update-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
            Set-AzDoEnvironmentConfiguration -EnvironmentConfiguration $environment -OrganizationName org -ProjectName project -DeployPipeline ([pscustomobject]@{ id = 2 }) -AnalysisPipeline ([pscustomobject]@{ id = 3 }) -EnvironmentValueSources $sources -PublishBranch main -PreserveProviderValues
            Should -Invoke Update-AzDoVariableGroup -Times 1 -Exactly -ParameterFilter { $Variables.ContainsKey('DataverseEnvVar_contoso_Url') -and $SecretVariables.ContainsKey('DataverseEnvVar_contoso_ApiKey') -and @($VariablesToDelete).Count -eq 0 }
        }
        Should -Invoke Set-SetupEnvironmentKeyVaultSecrets -Times 1 -Exactly
    }

    It 'continues when a created WIF endpoint has no issuer or subject' -Skip:($Provider -ne 'Azure DevOps') {
        $script:environmentCredential.AuthType = 'WIF'
        $script:environmentCredential.ApplicationObjectId = 'object-id'
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.com'
            Credentials = $script:environmentCredential
            ServiceAccountUPN = 'service@example.com'
            IsDevelopmentEnvironment = $false
            IsBuildValidationEnvironment = $false
        }

        Mock Initialize-AzDoServiceEndpoint { [pscustomobject]@{ id = 3 } }
        Mock Initialize-AzDoEnvironment { [pscustomobject]@{ id = 4 } }
        Mock Initialize-AzDoPipelinePermission {}
        Mock Initialize-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
        Mock Add-EntraIdFederatedCredential {}
        Mock Write-Warning {}

        Set-AzDoEnvironmentConfiguration -EnvironmentConfiguration $environment -OrganizationName org -ProjectName project -ExportPipeline ([pscustomobject]@{ id = 1 }) -DeployPipeline ([pscustomobject]@{ id = 2 }) -AnalysisPipeline ([pscustomobject]@{ id = 3 })

        Should -Invoke Add-EntraIdFederatedCredential -Times 0 -Exactly
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*does not expose WIF issuer/subject properties*'
        }
    }

    It 'warns and continues when GitHub WIF app metadata cannot be read during apply' -Skip:($Provider -ne 'GitHub') {
        $script:environmentCredential.ApplicationObjectId = $null
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.com'
            Credentials = $script:environmentCredential
            ServiceAccountUPN = 'service@example.com'
        }
        Mock Resolve-EntraIdApplicationByAppId { $null }
        Mock Write-Warning {}
        Mock Initialize-GitHubEnvironment {}
        Mock Set-GitHubEnvironmentVariable {}
        Mock Set-GitHubEnvironmentSecret {}
        Mock Set-GitHubPrefixedEnvironmentCredential {}
        Mock Remove-GitHubActionsVariable {}
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
        Mock Add-EntraIdFederatedCredential {}

        Set-GitHubEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -TenantId example.com `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseImmutableWifSubject $true

        Should -Invoke Resolve-EntraIdApplicationByAppId -Times 1 -Exactly
        Should -Invoke Add-EntraIdFederatedCredential -Times 0 -Exactly
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*The GitHub federated credential was not added*'
        }
    }

    It 'passes the service account business unit prompt through the provider environment wizard' {
        $script:capturedBusinessUnitAction = $null
        $script:capturedBusinessUnitPrompt = $null
        Mock Invoke-SetupEnvironmentConfigurationWizard {
            $script:capturedBusinessUnitAction = $SelectServiceAccountBusinessUnitAction
            [pscustomobject]@{
                ShortName                  = 'TEST'
                FriendlyName               = 'Test'
                Url                        = 'https://test.example.com'
                Credentials                = $script:environmentCredential
                ServiceAccountUPN          = 'service@example.com'
                ServiceAccountBusinessUnit = 'Contoso'
            }
        }
        $initial = [pscustomobject]@{
            ShortName                  = 'TEST'
            FriendlyName               = 'Test'
            Url                        = 'https://test.example.com'
            Credentials                = $script:environmentCredential
            ServiceAccountUPN          = 'service@example.com'
            ServiceAccountBusinessUnit = 'Contoso'
        }
        Set-Variable -Name SetupCommandBindingOverrides -Scope Global -Value @{
            'Read-ServiceAccountBusinessUnit' = {
                [CmdletBinding()]
                param($EnvironmentName, $ExistingValue, $HelpDocRelativePath, $HelpRef)
                $null = @($HelpDocRelativePath, $HelpRef)
                $script:capturedBusinessUnitPrompt = [pscustomobject]@{
                    EnvironmentName = $EnvironmentName
                    ExistingValue   = $ExistingValue
                }
                return 'Fabrikam'
            }
        }

        try {
            if ($Provider -eq 'GitHub') {
                $result = Invoke-GitHubEnvironmentConfigurationWizard `
                    -Title 'Configure deployment environment' `
                    -DataverseEnvironmentPrompt 'Select a Dataverse environment' `
                    -InitialConfiguration $initial `
                    -TenantId example.com `
                    -RepoName repo
            }
            else {
                $result = Invoke-AzDoEnvironmentConfigurationWizard `
                    -Title 'Configure deployment environment' `
                    -DataverseEnvironmentPrompt 'Select a Dataverse environment' `
                    -InitialConfiguration $initial `
                    -TenantId example.com `
                    -ProjectName project
            }

            $script:capturedBusinessUnitAction | Should -Not -BeNullOrEmpty
            $selected = & $script:capturedBusinessUnitAction ([pscustomobject]@{
                    ShortName                  = 'TEST'
                    Url                        = 'https://test.example.com'
                    ServiceAccountUPN          = 'service@example.com'
                    ServiceAccountBusinessUnit = 'Contoso'
                })
            $selected | Should -Be 'Fabrikam'
            $script:capturedBusinessUnitPrompt.EnvironmentName | Should -Be 'TEST'
            $script:capturedBusinessUnitPrompt.ExistingValue | Should -Be 'Contoso'
            $result.ServiceAccountBusinessUnit | Should -Be 'Contoso'
        }
        finally {
            Remove-Variable -Name SetupCommandBindingOverrides -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It 'warns when an existing AzDO endpoint cannot be read for pipeline authorization' -Skip:($Provider -ne 'Azure DevOps') {
        $script:environmentCredential.IsExistingServiceConnection = $true
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            Url = 'https://test.example.com'
            Credentials = $script:environmentCredential
            ServiceAccountUPN = 'service@example.com'
            IsDevelopmentEnvironment = $false
            IsBuildValidationEnvironment = $false
        }
        Mock Get-VSTeamServiceEndpoint { throw '403 Forbidden' }
        Mock Write-Warning {}
        Mock Initialize-AzDoEnvironment { [pscustomobject]@{ id = 4 } }
        Mock Initialize-AzDoPipelinePermission {}
        Mock Initialize-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}

        Set-AzDoEnvironmentConfiguration `
            -EnvironmentConfiguration $environment `
            -OrganizationName org `
            -ProjectName project `
            -DeployPipeline ([pscustomobject]@{ id = 2 }) `
            -AnalysisPipeline ([pscustomobject]@{ id = 3 })

        Should -Invoke Initialize-AzDoPipelinePermission -Times 0 -Exactly -ParameterFilter {
            $ResourceType -eq 'endpoint'
        }
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*Could not read existing service connection*' -and
            $Message -like '*authorize pipelines to use it*'
        }
    }

    It 'applies Dataverse-independent environment configuration without a service connection or Dataverse users' {
        $script:environmentCredential.AuthType = 'Secret'
        $script:environmentCredential.HasExistingSecret = $false
        $script:environmentCredential.ClientSecret = 'fake-client-secret-value'
        $environment = [pscustomobject]@{
            ShortName                  = 'TEST'
            FriendlyName               = 'Contoso Portal'
            Url                        = ''
            PowerPlatformEnvironmentId = '22222222-2222-2222-2222-222222222222'
            Credentials                = $script:environmentCredential
            ServiceAccountUPN          = ''
            ServiceAccountBusinessUnit = ''
            IsDevelopmentEnvironment   = $false
            IsBuildValidationEnvironment = $false
        }
        Mock Initialize-DataverseApplicationUser {}
        Mock Initialize-DataverseServiceAccountUser {}
        Mock Resolve-EntraIdApplicationByAppId { $null }

        if ($Provider -eq 'GitHub') {
            Mock Initialize-GitHubEnvironment {}
            Mock Set-GitHubEnvironmentVariable {}
            Mock Set-GitHubEnvironmentSecret {}
            Mock Remove-GitHubActionsVariable {}
            Mock Remove-GitHubActionsSecret {}
            Set-GitHubEnvironmentConfiguration `
                -EnvironmentConfiguration $environment `
                -TenantId example.com `
                -RepoOwner owner `
                -RepoName repo `
                -RepoFullName owner/repo `
                -RepoOwnerId 1 `
                -RepoId 2 `
                -UseImmutableWifSubject $false `
                -UseGitHubEnvironments $true `
                -RequiresDataverse $false

            Should -Invoke Set-GitHubEnvironmentVariable -Times 1 -Exactly -ParameterFilter {
                $VariableName -eq 'POWER_PLATFORM_ENVIRONMENT_ID' -and $VariableValue -eq '22222222-2222-2222-2222-222222222222'
            }
            Should -Invoke Set-GitHubEnvironmentVariable -Times 0 -Exactly -ParameterFilter {
                $VariableName -like '*DATAVERSE*'
            }
            Should -Invoke Set-GitHubEnvironmentSecret -Times 1 -Exactly -ParameterFilter {
                $SecretName -eq 'AZURE_CLIENT_SECRET' -and $SecretValue -eq 'fake-client-secret-value'
            }
            Should -Invoke Initialize-GitHubEnvironment -Times 1 -Exactly
        }
        else {
            Mock Initialize-AzDoServiceEndpoint {}
            Mock Initialize-AzDoEnvironment { [pscustomobject]@{ id = 4 } }
            Mock Initialize-AzDoPipelinePermission {}
            Mock Initialize-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }
            Mock Update-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }

            Set-AzDoEnvironmentConfiguration `
                -EnvironmentConfiguration $environment `
                -OrganizationName org `
                -ProjectName project `
                -DeployPipeline ([pscustomobject]@{ id = 2 }) `
                -AnalysisPipeline ([pscustomobject]@{ id = 3 }) `
                -RequiresDataverse $false

            Should -Invoke Initialize-AzDoServiceEndpoint -Times 0 -Exactly
            Should -Invoke Initialize-AzDoVariableGroup -Times 1 -Exactly -ParameterFilter {
                $Variables['POWER_PLATFORM_ENVIRONMENT_ID'] -eq '22222222-2222-2222-2222-222222222222' -and
                $Variables['AZURE_CLIENT_ID'] -eq '00000000-0000-0000-0000-000000000001' -and
                $Variables['AZURE_TENANT_ID'] -eq 'example.com'
            }
            Should -Invoke Update-AzDoVariableGroup -Times 1 -Exactly -ParameterFilter {
                $Variables['POWER_PLATFORM_ENVIRONMENT_ID'] -eq '22222222-2222-2222-2222-222222222222' -and
                $Variables['AZURE_CLIENT_ID'] -eq '00000000-0000-0000-0000-000000000001' -and
                $Variables['AZURE_TENANT_ID'] -eq 'example.com' -and
                $SecretVariables['AZURE_CLIENT_SECRET'] -eq 'fake-client-secret-value'
            }
        }
        Should -Invoke Initialize-DataverseApplicationUser -Times 0 -Exactly
        Should -Invoke Initialize-DataverseServiceAccountUser -Times 0 -Exactly
    }

    It 'rejects WIF credentials for Dataverse-independent Azure DevOps environments' -Skip:($Provider -ne 'Azure DevOps') {
        $script:environmentCredential.AuthType = 'WIF'
        $environment = [pscustomobject]@{
            ShortName                    = 'TEST'
            Url                          = ''
            PowerPlatformEnvironmentId   = '22222222-2222-2222-2222-222222222222'
            Credentials                  = $script:environmentCredential
            IsDevelopmentEnvironment     = $false
            IsBuildValidationEnvironment = $false
        }
        Mock Initialize-AzDoServiceEndpoint {}
        Mock Initialize-AzDoVariableGroup { [pscustomobject]@{ id = 5 } }

        {
            Set-AzDoEnvironmentConfiguration `
                -EnvironmentConfiguration $environment `
                -OrganizationName org `
                -ProjectName project `
                -DeployPipeline ([pscustomobject]@{ id = 2 }) `
                -RequiresDataverse $false
        } | Should -Throw '*requires client-secret authentication*'
        Should -Invoke Initialize-AzDoServiceEndpoint -Times 0 -Exactly
        Should -Invoke Initialize-AzDoVariableGroup -Times 0 -Exactly
    }

    It 'creates secret credentials without inspecting a service connection for Dataverse-independent Azure DevOps environments' -Skip:($Provider -ne 'Azure DevOps') {
        $script:credentialAnswers.Enqueue(0)

        $result = Get-PowerPlatformSCCredential `
            -TenantId example.com `
            -ProjectName project `
            -EnvironmentName TEST `
            -RequiresDataverse $false

        $result.AuthType | Should -Be 'Secret'
        Should -Invoke Get-VSTeamServiceEndpoint -Times 0 -Exactly
        Should -Invoke New-EntraIdApplication -Times 1 -Exactly -ParameterFilter { $AuthType -eq 'Secret' }
    }

    Context 'Dataverse users and role assignments' {
        BeforeEach {
            $script:missingTable = ''
            $script:missingRoleName = ''
            $script:existingUser = $false
            $script:existingRole = $false
            $script:existingUserBusinessUnit = 'business-unit'
            $script:namedBusinessUnitMatches = @()
            Mock Get-DataverseConnection {
                # Invoke the callback as the module would; returning a connection alone would
                # miss regressions in deferred authentication and resource normalization.
                & $AccessToken 'https://test.example.com/api/data/v9.2' | Should -Be 'fake-token'
                [pscustomobject]@{ ConnectedOrgFriendlyName = 'Test' }
            }
            Mock Get-DataverseRecord {
                if ($TableName -eq $script:missingTable -or
                    ($TableName -eq 'role' -and [string]$FilterValues.name -eq $script:missingRoleName)) {
                    return $null
                }
                switch ($TableName) {
                    businessunit {
                        if ($FilterValues.ContainsKey('name')) {
                            $script:namedBusinessUnitMatches
                        }
                        else {
                            [pscustomobject]@{ businessunitid = 'business-unit'; name = 'Root' }
                        }
                    }
                    role {
                        $roleId = if ($FilterValues.businessunitid -eq 'named-business-unit') { 'named-admin-role' } elseif ($FilterValues.name -eq 'System Customizer') { 'customizer-role' } else { 'admin-role' }
                        [pscustomobject]@{ roleid = $roleId }
                    }
                    systemuser {
                        if ($script:existingUser) {
                            [pscustomobject]@{ systemuserid = 'user-id'; fullname = 'Service Account'; businessunitid = [pscustomobject]@{ TableName = 'businessunit'; Id = $script:existingUserBusinessUnit } }
                        }
                    }
                    systemuserroles { if ($script:existingRole) { [pscustomobject]@{ systemuserroleid = 'association-id' } } }
                }
            }
            Mock Set-DataverseRecord { [pscustomobject]@{ Id = 'user-id' } }
            Mock Move-SetupDataverseSystemUser {}
        }

        It 'uses the root business unit when the business unit name is empty' {
            Initialize-DataverseServiceAccountUser -EnvironmentUrl https://test.example.com -ServiceAccountUPN service@example.com -TenantId example.com -BusinessUnitName '   '

            Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'businessunit' -and $FilterValues.ContainsKey('parentbusinessunitid') -and $null -eq $FilterValues.parentbusinessunitid
            }
            Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'role' -and $FilterValues.name -eq 'System Administrator' -and $FilterValues.businessunitid -eq 'business-unit'
            }
            Should -Invoke Set-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'systemuser' -and $CreateOnly -and $InputObject.businessunitid -eq 'business-unit'
            }
            Should -Invoke Set-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'systemuserroles' -and $CreateOnly -and $InputObject.roleid -eq 'admin-role'
            }
        }

        It 'creates a service account user and assigns the System Administrator role in the named business unit' {
            $script:namedBusinessUnitMatches = @([pscustomobject]@{ businessunitid = 'named-business-unit'; name = 'Contoso' })

            Initialize-DataverseServiceAccountUser -EnvironmentUrl https://test.example.com -ServiceAccountUPN service@example.com -TenantId example.com -BusinessUnitName 'Contoso'

            Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'businessunit' -and $FilterValues.name -eq 'Contoso'
            }
            Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'role' -and $FilterValues.name -eq 'System Administrator' -and $FilterValues.businessunitid -eq 'named-business-unit'
            }
            Should -Invoke Set-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'systemuser' -and $CreateOnly -and $InputObject.businessunitid -eq 'named-business-unit'
            }
            Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'systemuserroles' -and $FilterValues.roleid -eq 'named-admin-role'
            }
            Should -Invoke Set-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'systemuserroles' -and $CreateOnly -and $InputObject.roleid -eq 'named-admin-role'
            }
        }

        It 'moves an existing service account user into the target business unit before assigning its role' {
            $script:namedBusinessUnitMatches = @([pscustomobject]@{ businessunitid = 'named-business-unit'; name = 'Contoso' })
            $script:existingUser = $true

            Initialize-DataverseServiceAccountUser -EnvironmentUrl https://test.example.com -ServiceAccountUPN service@example.com -TenantId example.com -BusinessUnitName 'Contoso'

            Should -Invoke Move-SetupDataverseSystemUser -Times 1 -Exactly -ParameterFilter {
                $UserId -eq 'user-id' -and $BusinessUnitId -eq 'named-business-unit'
            }
            Should -Invoke Set-DataverseRecord -Times 0 -Exactly -ParameterFilter {
                $TableName -eq 'systemuser' -and -not $CreateOnly
            }
            Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'systemuser' -and $Columns -contains 'businessunitid'
            }
            Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'systemuserroles' -and $FilterValues.roleid -eq 'named-admin-role'
            }
            Should -Invoke Set-DataverseRecord -Times 1 -Exactly -ParameterFilter {
                $TableName -eq 'systemuserroles' -and $CreateOnly -and $InputObject.roleid -eq 'named-admin-role'
            }
        }

        It 'does not move an existing service account user already in the target business unit' {
            $script:namedBusinessUnitMatches = @([pscustomobject]@{ businessunitid = 'named-business-unit'; name = 'Contoso' })
            $script:existingUser = $true
            $script:existingUserBusinessUnit = 'named-business-unit'
            $script:existingRole = $true

            Initialize-DataverseServiceAccountUser -EnvironmentUrl https://test.example.com -ServiceAccountUPN service@example.com -TenantId example.com -BusinessUnitName 'Contoso'

            Should -Invoke Move-SetupDataverseSystemUser -Times 0 -Exactly
            Should -Invoke Set-DataverseRecord -Times 0 -Exactly -ParameterFilter {
                $TableName -eq 'systemuser' -and -not $CreateOnly
            }
            Should -Invoke Set-DataverseRecord -Times 0 -Exactly -ParameterFilter { $TableName -eq 'systemuserroles' }
        }

        It 'rejects <Case> named business units before writing' -ForEach @(
            @{ Case = 'missing'; Matches = @(); Message = "*business unit 'Missing' was not found*" }
            @{ Case = 'ambiguous'; Matches = @([pscustomobject]@{ businessunitid = 'bu-1'; name = 'Duplicate' }, [pscustomobject]@{ businessunitid = 'bu-2'; name = 'Duplicate' }); Message = "*Multiple business units named 'Duplicate' were found*" }
        ) {
            $script:namedBusinessUnitMatches = $Matches
            $name = if ($Case -eq 'ambiguous') { 'Duplicate' } else { 'Missing' }

            { Initialize-DataverseServiceAccountUser -EnvironmentUrl https://test.example.com -ServiceAccountUPN service@example.com -TenantId example.com -BusinessUnitName $name } | Should -Throw $Message
            Should -Invoke Set-DataverseRecord -Times 0 -Exactly
        }

        It 'creates or reuses <Kind> users and their administrator association' -ForEach @(
            @{ Kind = 'application'; Exists = $false }
            @{ Kind = 'application'; Exists = $true }
            @{ Kind = 'service account'; Exists = $false }
            @{ Kind = 'service account'; Exists = $true }
        ) {
            $script:existingUser = $Exists
            $script:existingRole = $Exists
            if ($Kind -eq 'application') {
                Initialize-DataverseApplicationUser -EnvironmentUrl https://test.example.com -ApplicationId app-id -TenantId example.com
            }
            else {
                Initialize-DataverseServiceAccountUser -EnvironmentUrl https://test.example.com -ServiceAccountUPN service@example.com -TenantId example.com
            }
            $userWrites = if ($Exists) { 0 } else { 1 }
            $roleCount = if ($Kind -eq 'application') { 2 } else { 1 }
            $roleWrites = if ($Exists) { 0 } else { $roleCount }
            Should -Invoke Set-DataverseRecord -Times $userWrites -Exactly -ParameterFilter { $TableName -eq 'systemuser' -and $CreateOnly -and $PassThru }
            Should -Invoke Set-DataverseRecord -Times $roleWrites -Exactly -ParameterFilter { $TableName -eq 'systemuserroles' -and $CreateOnly }
            Should -Invoke Get-DataverseRecord -Times $roleCount -Exactly -ParameterFilter { $TableName -eq 'systemuserroles' -and $FilterValues.systemuserid -eq 'user-id' }
            if ($Kind -eq 'application') {
                Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter { $TableName -eq 'systemuserroles' -and $FilterValues.roleid -eq 'admin-role' }
                Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter { $TableName -eq 'systemuserroles' -and $FilterValues.roleid -eq 'customizer-role' }
            }
            Should -Invoke Get-AuthToken -Times 1 -Exactly -ParameterFilter { $ResourceUrl -eq 'https://test.example.com' -and $TenantId -eq 'example.com' }
        }

        It 'rejects missing <Missing> before writing users or associations' -ForEach @(
            @{ Missing = 'connection'; Message = '*Failed to connect*' }
            @{ Missing = 'businessunit'; Message = '*root business unit*' }
            @{ Missing = 'role'; Message = '*System Administrator*' }
            @{ Missing = 'customizer role'; Message = '*System Customizer*' }
        ) {
            if ($Missing -eq 'connection') { Mock Get-DataverseConnection { $null } }
            elseif ($Missing -eq 'customizer role') { $script:missingRoleName = 'System Customizer' }
            else { $script:missingTable = $Missing }
            { Initialize-DataverseApplicationUser -EnvironmentUrl https://test.example.com -ApplicationId app-id -TenantId example.com } | Should -Throw $Message
            if ($Missing -ne 'customizer role') {
                { Initialize-DataverseServiceAccountUser -EnvironmentUrl https://test.example.com -ServiceAccountUPN service@example.com -TenantId example.com } | Should -Throw $Message
            }
            Should -Invoke Set-DataverseRecord -Times 0 -Exactly
        }
    }

    Context 'Dataverse solution discovery' {
        BeforeEach {
            $script:TenantId = 'example.com'
            $script:selectedCatalogEnvironment = [pscustomobject]@{ FriendlyName = 'Development'; UniqueName = 'dev'; Endpoints = @{ WebApplication = 'https://DEV.example.com/' } }
            $script:catalogSolutions = @(
                [pscustomobject]@{ uniquename = 'Zebra'; friendlyname = 'Zebra' }
                [pscustomobject]@{ uniquename = 'Example'; friendlyname = 'Example' }
                [pscustomobject]@{ uniquename = 'Default'; friendlyname = 'Default' }
                [pscustomobject]@{ uniquename = 'System'; friendlyname = 'System' }
            )
            Mock Select-DataverseEnvironment { $script:selectedCatalogEnvironment }
            Mock Invoke-WithSpectreStatus { & $ScriptBlock }
            Mock Get-DataverseConnection {
                & $AccessToken $null | Should -Be 'fake-token'
                [pscustomobject]@{ ConnectedOrgFriendlyName = 'Development' }
            }
            Mock Get-DataverseRecord { $script:catalogSolutions }
            Mock Select-OrderedSolution { $AvailableSolutions }
            Mock Start-Sleep {}
        }

        It 'filters system solutions and writes normalized unmanaged configuration in selected order' {
            $result = Get-DataverseSolutionsSelection -ExistingEnvironmentUrl https://dev.example.com
            $result.EnvironmentUrl | Should -Be 'https://dev.example.com'
            $result.Solutions.name | Should -Be @('Example', 'Zebra')
            $result.Solutions.deployUnmanaged | Should -Be @($false, $false)
            if ($Provider -eq 'GitHub') { $result.ReuseExistingConfiguration | Should -BeTrue }
            Should -Invoke Get-DataverseRecord -Times 1 -Exactly -ParameterFilter { $TableName -eq 'solution' -and -not $FilterValues.ismanaged -and $FilterValues.isvisible }
        }

        It 'discovers configured environments without prompting and reuses the query for selection' {
            $environment = [pscustomobject]@{
                ShortName = 'Dev-main'
                FriendlyName = 'Configured Development'
                Url = 'https://dev.example.com'
            }
            $discovery = Get-DataverseSolutionsSelection `
                -ExistingEnvironmentUrl $environment.Url `
                -ExistingEnvironmentConfiguration $environment `
                -UseConfiguredEnvironment `
                -DiscoveryOnly

            $discovery.HasEligibleSolutions | Should -BeTrue
            $discovery.AvailableSolutions.uniquename | Should -Be @('Example', 'Zebra')
            $result = Get-DataverseSolutionsSelection `
                -ExistingEnvironmentUrl $environment.Url `
                -ExistingEnvironmentConfiguration $environment `
                -UseConfiguredEnvironment `
                -AvailableSolutions $discovery.AvailableSolutions `
                -DiscoveredConnection $discovery.Connection

            $result.EnvironmentUrl | Should -Be 'https://dev.example.com'
            $result.EnvironmentFriendlyName | Should -Be 'Configured Development'
            Should -Invoke Select-DataverseEnvironment -Times 0 -Exactly
            Should -Invoke Get-DataverseConnection -Times 1 -Exactly
            Should -Invoke Get-DataverseRecord -Times 1 -Exactly
        }

        It 'reports an empty configured environment without opening the solution picker' {
            $script:catalogSolutions = @()
            $discovery = Get-DataverseSolutionsSelection `
                -ExistingEnvironmentUrl https://dev.example.com `
                -UseConfiguredEnvironment `
                -DiscoveryOnly

            $discovery.HasEligibleSolutions | Should -BeFalse
            $discovery.AvailableSolutions.Count | Should -Be 0
            Should -Invoke Select-DataverseEnvironment -Times 0 -Exactly
            Should -Invoke Select-OrderedSolution -Times 0 -Exactly
        }

        It 'preselects configured solutions that still exist and honors edited selection order' {
            $configPath = Join-Path $TestDrive 'solutions.psd1'
            Set-Content $configPath "@{ solutions = @(@{ name = 'Zebra' }, @{ name = 'Missing' }) }"
            Mock Select-OrderedSolution {
                $InitiallySelectedSolutions.uniquename | Should -Be Zebra
                @($AvailableSolutions | Sort-Object friendlyname -Descending)
            }
            $result = Get-DataverseSolutionsSelection -ExistingConfigPath $configPath
            $result.Solutions.name | Should -Be @('Zebra', 'Example')
        }

        It 'passes repository context and existing advanced settings into the solution editor' {
            $configPath = Join-Path $TestDrive 'advanced-solutions.psd1'
            Set-Content $configPath "@{ solutions = @(@{ name = 'Zebra'; serviceAccountUpnConfigKey = 'ZebraUpn'; codeApps = @('apps/zebra'); solutionCheck = @{ enabled = `$false } }) }"
            Mock Select-OrderedSolution {
                $RepositoryRoot | Should -Be '/repo'
                $InitialSolutionName | Should -Be Zebra
                $SolutionSettings['Zebra'].serviceAccountUpnConfigKey | Should -Be ZebraUpn
                @($AvailableSolutions | Where-Object { $_.uniquename -eq 'Zebra' })
            }

            $result = Get-DataverseSolutionsSelection -ExistingConfigPath $configPath -RepositoryRoot '/repo' -InitialSolutionName Zebra

            $result.Solutions.Count | Should -Be 1
            $result.Solutions[0].name | Should -Be Zebra
            $result.Solutions[0].serviceAccountUpnConfigKey | Should -Be ZebraUpn
            $result.Solutions[0].codeApps | Should -Be @('apps/zebra')
            $result.Solutions[0].solutionCheck.enabled | Should -BeFalse
        }

        It 'returns no configuration for <Case> rather than selecting a system solution' -ForEach @(
            @{ Case = 'empty catalog' }
            @{ Case = 'system solutions only' }
            @{ Case = 'empty user selection' }
        ) {
            if ($Case -eq 'empty catalog') { $script:catalogSolutions = @() }
            elseif ($Case -eq 'system solutions only') { $script:catalogSolutions = @($script:catalogSolutions | Where-Object uniquename -In Default,System) }
            else { Mock Select-OrderedSolution { @() } }
            $result = Get-DataverseSolutionsSelection
            $result.Solutions.Count | Should -Be 0
            $result.EnvironmentUrl | Should -Be 'https://dev.example.com'
        }

        It 'propagates cancellation and connection failure without reading records' {
            Mock Select-DataverseEnvironment { $null }
            { Get-DataverseSolutionsSelection } | Should -Throw '*No environment selected*'
            Mock Select-DataverseEnvironment { $script:selectedCatalogEnvironment }
            Mock Get-DataverseConnection { $null }
            { Get-DataverseSolutionsSelection } | Should -Throw '*Failed to connect*'
            Should -Invoke Get-DataverseRecord -Times 0 -Exactly
        }
    }

    Context 'Deployment environment editor callbacks' {
        BeforeEach {
            # The callbacks bind these commands before creating nested closures, so
            # replace the bound bodies rather than the live functions.
            Set-Variable -Name SetupCommandBindingOverrides -Scope Global -Value @{
                'Read-TextWithDefault' = {
                    [CmdletBinding()]
                    param($Prompt, $DefaultValue, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
                    $null = @($Prompt, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
                    if ($DefaultValue) { return $DefaultValue }
                    return 'TEST'
                }
                'Request-SetupWizardBack' = {
                    throw [System.InvalidOperationException]::new('__ALM4DATAVERSE_WIZARD_BACK__')
                }
            }
            $script:targetConfiguration = [pscustomobject]@{ ShortName = 'TEST'; FriendlyName = 'Test'; Url = 'https://test.example.com'; Credentials = $script:environmentCredential; ServiceAccountUPN = 'service@example.com' }
            Mock Select-DataverseEnvironment { [pscustomobject]@{ FriendlyName = 'Test'; Endpoints = @{ WebApplication = 'https://test.example.com/' } } }
            Mock Get-DataverseServiceAccountUPN { 'service@example.com' }
            Mock Read-ServiceAccountBusinessUnit { '' }
            Mock Invoke-WithSpectreStatus { & $ScriptBlock }
            Mock Start-Sleep {}
            Mock Read-TextWithDefault { if ($DefaultValue) { $DefaultValue } else { 'TEST' } }
            if ($Provider -eq 'Azure DevOps') {
                Mock Get-ExistingEnvironmentsFromWorkingTree { @('TEST', 'PROD') }
                Mock Get-AzDoExistingEnvironmentState { $script:targetConfiguration }
                Mock Invoke-SetupEnvironmentConfigurationWizard {
                    $shortName = [string]$InitialTargetName
                    $url = 'https://test.example.com'
                    $friendlyName = 'Test'
                    if ($InitialConfiguration) {
                        if (-not [string]::IsNullOrWhiteSpace($InitialConfiguration.ShortName)) {
                            $shortName = [string]$InitialConfiguration.ShortName
                        }
                        if (-not [string]::IsNullOrWhiteSpace($InitialConfiguration.Url)) {
                            $url = [string]$InitialConfiguration.Url
                        }
                        elseif ($shortName -ieq 'PROD') {
                            $url = 'https://prod.example.com'
                            $friendlyName = 'Production'
                        }
                        if (-not [string]::IsNullOrWhiteSpace($InitialConfiguration.FriendlyName)) {
                            $friendlyName = [string]$InitialConfiguration.FriendlyName
                        }
                    }

                    $environmentState = [pscustomobject]@{ ShortName = $shortName; Url = $url }
                    if ($SelectTargetNameAction) {
                        try {
                            $selectedName = [string](& $SelectTargetNameAction $environmentState)
                            if (-not [string]::IsNullOrWhiteSpace($selectedName)) {
                                $shortName = $selectedName
                            }
                        }
                        catch {
                            if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                                return $null
                            }
                            throw
                        }
                    }

                    $baselineRelease = [string]$InitialBaselineRelease
                    if ($SelectBaselineAction) {
                        $baselineRelease = [string](& $SelectBaselineAction ([pscustomobject]@{ ShortName = $shortName; Url = $url }))
                    }
                    return [pscustomobject]@{
                        ShortName = $shortName
                        FriendlyName = $friendlyName
                        Url = $url
                        Credentials = $script:environmentCredential
                        ServiceAccountUPN = 'service@example.com'
                        BaselineRelease = $baselineRelease
                        BaselineConfigured = $null -ne $SelectBaselineAction
                    }
                }
            }
        }

        AfterEach {
            Remove-Variable -Name SetupCommandBindingOverrides -Scope Global -ErrorAction SilentlyContinue
        }

        It 'returns normalized environment configuration with reused credentials and ownership' {
            if ($Provider -eq 'GitHub') {
                Mock Get-GitHubCredentialsForEnvironment { $script:environmentCredential }
                $result = Get-GitHubEnvironmentConfiguration -EnvironmentName TEST -EnvironmentUrl https://TEST.example.com/ -TenantId example.com -RepoName repo
                $result.ShortName | Should -Be TEST
                $result.FriendlyName | Should -Be TEST
                $result.Url | Should -Be 'https://test.example.com'
                $result.Credentials | Should -Be $script:environmentCredential
                $result.ServiceAccountUPN | Should -Be 'service@example.com'
                $result.ServiceAccountBusinessUnit | Should -Be ''
            }
            else {
                Mock Select-ConfiguredDeploymentEnvironment {
                    $added = & $AddEnvironmentScriptBlock @()
                    & $EditEnvironmentScriptBlock @($added) $added 0
                }
                $result = @(Get-DataverseEnvironmentsSelection -ProjectName project -TenantId example.com)
                $result.Count | Should -Be 1
                $result[0].ShortName | Should -Be TEST
                Should -Invoke Invoke-SetupEnvironmentConfigurationWizard -Times 2 -Exactly
            }
        }

        It 'preserves scheduled analysis when Azure DevOps selection rebuilds a completed target' -Skip:($Provider -ne 'Azure DevOps') {
            Mock Select-ConfiguredDeploymentEnvironment { $InitialEnvironments }
            $initialEnvironment = [pscustomobject]@{
                ShortName = 'TEST'
                FriendlyName = 'Test'
                Url = 'https://test.example.com'
                Credentials = $script:environmentCredential
                ServiceAccountUPN = 'service@example.com'
                ScheduledAnalysisEnabled = $true
            }

            $result = @(Get-DataverseEnvironmentsSelection `
                -ProjectName project `
                -InitialEnvironments @($initialEnvironment))

            $result.Count | Should -Be 1
            $result[0].ScheduledAnalysisEnabled | Should -BeTrue
        }

        It 'rejects duplicate target URLs or short names in add and edit callbacks' -Skip:($Provider -eq 'GitHub') {
            Mock Select-ConfiguredDeploymentEnvironment {
                & $AddEnvironmentScriptBlock @($script:targetConfiguration) | Should -BeNullOrEmpty
                & $EditEnvironmentScriptBlock @($script:targetConfiguration, $script:targetConfiguration) $script:targetConfiguration 1 | Should -BeNullOrEmpty
                Mock Select-DataverseEnvironment { [pscustomobject]@{ FriendlyName = 'Other'; Endpoints = @{ WebApplication = 'https://other.example.com' } } }
                & $AddEnvironmentScriptBlock @($script:targetConfiguration) | Should -BeNullOrEmpty
                & $EditEnvironmentScriptBlock @($script:targetConfiguration, $script:targetConfiguration) $script:targetConfiguration 1 | Should -BeNullOrEmpty
                @()
            }
            @(Get-DataverseEnvironmentsSelection -ProjectName project).Count | Should -Be 0
            Should -Invoke Invoke-SetupEnvironmentConfigurationWizard -Times 4 -Exactly
        }

        It 'prepopulates existing stages and completes missing configuration' -Skip:($Provider -eq 'GitHub') {
            Mock Get-AzDoExistingEnvironmentState { [pscustomobject]@{ ShortName = $EnvironmentName; FriendlyName = ''; Url = ''; Credentials = $null; ServiceAccountUPN = '' } }
            Mock Select-ConfiguredDeploymentEnvironment { $InitialEnvironments }
            $result = @(Get-DataverseEnvironmentsSelection -RepoRoot $TestDrive -Branch main -ProjectName project -TenantId example.com)
            $result.Count | Should -Be 2
            $result[0].Credentials | Should -Be $script:environmentCredential
            $result[0].Url | Should -Be 'https://test.example.com'
            Should -Invoke Invoke-SetupEnvironmentConfigurationWizard -Times 2 -Exactly
        }
    }
}

Describe 'Identity and environment discovery in <Provider>' -ForEach @(
    @{ Provider = 'GitHub'; Source = 'setup-github.ps1' }
    @{ Provider = 'Azure DevOps'; Source = 'setup-azdo.ps1' }
) {
    BeforeAll {
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint $Source
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        $script:ALM4DataverseRef = 'stable'
        $script:TenantId = 'example.com'
        $script:identityExisting = $false
        $script:identityApp = [pscustomobject]@{ id = 'object-id'; appId = 'app-id'; displayName = 'App' }
        $script:federatedCredentials = @()
        $script:identityIssuer = if ($Provider -eq 'GitHub') { 'https://token.actions.githubusercontent.com' } else { 'https://issuer.example.com' }
        $script:identitySecret = $false
        # Catalog caching is script-scoped; reset it so provider cases cannot share discovery.
        $script:dataverseEnvironmentCatalog = $null
        $script:discoveryCatalog = @(
            [pscustomobject]@{ FriendlyName = 'Development'; UniqueName = 'dev'; Endpoints = @{ WebApplication = 'https://dev.example.com/' } }
            [pscustomobject]@{ FriendlyName = 'Test'; UniqueName = 'test'; Endpoints = @{ WebApplication = 'https://test.example.com/' } }
        )
        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = 'fake-token' } }
        Mock Start-Sleep {}
        Mock Write-SetupGuidance {}
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Read-TextWithDefault { 'service@example.com' }
        Mock Select-FromMenu { 0 }
        Mock Get-DataverseEnvironment {
            & $AccessToken 'https://globaldisco.crm.dynamics.com/api/discovery' | Should -Be 'fake-token'
            $script:discoveryCatalog
        }
        Mock Invoke-RestMethod {
            if ($Method -eq 'Get') {
                if ($Uri -like '*federatedIdentityCredentials*') { [pscustomobject]@{ value = @($script:federatedCredentials) } }
                else { [pscustomobject]@{ value = @($script:identityApp | Where-Object { $script:identityExisting }) } }
            }
            else { $script:identityApp }
        }
    }

    It 'creates or reuses application and service-principal identities using <AuthType>' -ForEach @(
        @{ AuthType = 'WIF'; Existing = $false }
        @{ AuthType = 'WIF'; Existing = $true }
        @{ AuthType = 'Secret'; Existing = $false }
        @{ AuthType = 'Secret'; Existing = $true }
    ) {
        $script:identityExisting = $Existing
        Mock New-EntraIdApplicationSecret { 'fake-secret' }
        Mock Read-YesNo { $true }
        $providerName = if ($Provider -eq 'GitHub') { 'GitHub' } else { 'AzureDevOps' }
        $result = New-EntraIdApplication -DisplayName App -TenantId example.com -AuthType $AuthType -Provider $providerName
        $result.ApplicationId | Should -Be app-id
        $result.ApplicationObjectId | Should -Be object-id
        $result.AuthType | Should -Be $AuthType
        if ($Provider -eq 'Azure DevOps') { $result.IsExistingServiceConnection | Should -BeFalse }
        else { $result.PSObject.Properties.Name | Should -Not -Contain 'IsExistingServiceConnection' }
        $creates = if ($Existing) { 0 } else { 1 }
        Should -Invoke Invoke-RestMethod -Times $creates -Exactly -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/applications' }
        Should -Invoke Invoke-RestMethod -Times $creates -Exactly -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/servicePrincipals' }
        $confirmations = if ($Existing -and $AuthType -eq 'WIF') { 0 } else { 1 }
        Should -Invoke Read-YesNo -Times $confirmations -Exactly -ParameterFilter { $DefaultNo }
        if (-not $Existing) {
            Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
                if ($Method -ne 'Post' -or $Uri -notlike '*/applications') { return $false }
                $payload = $Body | ConvertFrom-Json
                $resource = @($payload.requiredResourceAccess | Where-Object {
                        $_.resourceAppId -eq '00000007-0000-0000-c000-000000000000'
                    })
                $scope = @($resource.resourceAccess | Where-Object {
                        $_.id -eq '78ce3f0f-a1ce-49c2-8cde-64b5c0896db4' -and $_.type -eq 'Scope'
                    })
                $scope.Count -eq 1
            }
        }
        if ($AuthType -eq 'Secret') { $result.ClientSecret | Should -Be fake-secret }
        else { $result.ClientSecret | Should -BeNullOrEmpty }
    }

    It 'uses the provider-specific default AuthType when AuthType is omitted' {
        Mock New-EntraIdApplicationSecret { 'fake-secret' }
        Mock Read-YesNo { $true }
        $providerName = if ($Provider -eq 'GitHub') { 'GitHub' } else { 'AzureDevOps' }
        $expectedAuthType = if ($Provider -eq 'GitHub') { 'WIF' } else { 'Secret' }

        $result = New-EntraIdApplication -DisplayName App -TenantId example.com -Provider $providerName

        $result.AuthType | Should -Be $expectedAuthType
        if ($expectedAuthType -eq 'Secret') { $result.ClientSecret | Should -Be 'fake-secret' }
        else { $result.ClientSecret | Should -BeNullOrEmpty }
    }

    It 'warns and retries service-principal creation when Azure DevOps lookup fails' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Write-Warning {}
        Mock Invoke-RestMethod {
            if ($Method -eq 'Get') { throw 'lookup denied' }
            [pscustomobject]@{ id = 'sp-id'; appId = 'app-id' }
        }

        $result = Initialize-EntraIdServicePrincipal -ApplicationId app-id -TenantId example.com -SkipConfirmation:$true -Provider AzureDevOps

        $result.id | Should -Be 'sp-id'
        $result.CreatedDuringSetup | Should -BeTrue
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*Failed to check for existing Service Principal*lookup denied*' }
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/servicePrincipals' }
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 10 }
    }

    It 'creates a new application with an unused name when CreateNew finds an exact-name match' {
        Mock Invoke-RestMethod {
            if ($Method -eq 'Get') {
                if ($Uri -like '*federatedIdentityCredentials*') {
                    return [pscustomobject]@{ value = @($script:federatedCredentials) }
                }
                if ($Uri -like '*servicePrincipals*') {
                    return [pscustomobject]@{ value = @() }
                }
                $decodedUri = [Uri]::UnescapeDataString($Uri)
                if ($decodedUri -match "displayName eq 'App \(2\)'") {
                    return [pscustomobject]@{ value = @() }
                }
                return [pscustomobject]@{ value = @($script:identityApp) }
            }
            return $script:identityApp
        }
        Mock Read-YesNo { $true }

        $providerName = if ($Provider -eq 'GitHub') { 'GitHub' } else { 'AzureDevOps' }
        $result = New-EntraIdApplication -DisplayName App -TenantId example.com -AuthType WIF -CreateNew -Provider $providerName

        $result.Name | Should -Be 'App (2)'
        $result.CreatedDuringSetup | Should -BeTrue
        $result.ServicePrincipalCreatedDuringSetup | Should -BeTrue
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/applications' }
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/servicePrincipals' }
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter { $Prompt -like "*App (2)*" -and $DefaultNo }
    }

    It 'creates or reuses a federated credential for the exact issuer and subject' -ForEach @(
        @{ Existing = $false }
        @{ Existing = $true }
    ) {
        if ($Existing) { $script:federatedCredentials = @([pscustomobject]@{ id = 'credential-id'; name = 'TEST'; issuer = $script:identityIssuer; subject = 'subject'; audiences = @('api://AzureADTokenExchange') }) }
        $parameters = @{ ApplicationObjectId = 'object-id'; TenantId = 'example.com'; Subject = 'subject'; CredentialName = 'TEST'; Provider = $(if ($Provider -eq 'GitHub') { 'GitHub' } else { 'AzureDevOps' }) }
        if ($Provider -eq 'Azure DevOps') { $parameters.Issuer = $script:identityIssuer }
        Add-EntraIdFederatedCredential @parameters | Should -Not -BeNullOrEmpty
        $creates = if ($Existing) { 0 } else { 1 }
        Should -Invoke Invoke-RestMethod -Times $creates -Exactly -ParameterFilter {
            if ($Method -ne 'Post') { return $false }
            $payload = $Body | ConvertFrom-Json
            $payload.subject -eq 'subject' -and $payload.issuer -eq $script:identityIssuer -and $payload.audiences[0] -eq 'api://AzureADTokenExchange'
        }
    }

    It 'refreshes outdated GitHub federated settings rather than adding another credential' -Skip:($Provider -ne 'GitHub') {
        $script:federatedCredentials = @([pscustomobject]@{ id = 'credential-id'; name = 'TEST'; issuer = 'old'; subject = 'old'; audiences = @('old') })
        Add-EntraIdFederatedCredential -ApplicationObjectId object-id -TenantId example.com -Subject subject -CredentialName TEST -Provider GitHub | Should -Be $script:identityApp
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Method -eq 'Patch' -and $Uri -like '*/credential-id' }
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly -ParameterFilter { $Method -eq 'Post' }
    }

    It 'caches catalog discovery and explicitly refreshes it' {
        @(Get-DataverseEnvironmentCatalog -ShowStatus).Count | Should -Be 2
        @(Get-DataverseEnvironmentCatalog).Count | Should -Be 2
        Should -Invoke Get-DataverseEnvironment -Times 1 -Exactly
        @(Get-DataverseEnvironmentCatalog -ForceRefresh).Count | Should -Be 2
        Should -Invoke Get-DataverseEnvironment -Times 2 -Exactly
    }

    It 'normalizes preferred and excluded environment URLs before selection' {
        $result = Select-DataverseEnvironment -Prompt Select -PreferredUrl https://DEV.example.com -ExcludeUrl https://test.example.com
        $result.UniqueName | Should -Be dev
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter { @($Items).Count -eq 2 -and $Items[0] -like 'Use existing*' -and $Items[-1] -eq 'Enter an environment URL' }
        Mock Select-FromMenu { $null }
        Select-DataverseEnvironment -Prompt Select | Should -BeNullOrEmpty
    }

    It 'allows entering an environment URL that discovery does not list' {
        Mock Select-FromMenu { 2 }
        Mock Read-SetupDataverseEnvironmentUrl { 'https://unlisted.example.com' }

        $result = Select-DataverseEnvironment -Prompt Select

        $result.FriendlyName | Should -Be 'unlisted.example.com'
        $result.UniqueName | Should -Be 'unlisted.example.com'
        $result.Endpoints.WebApplication | Should -Be 'https://unlisted.example.com'
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter { @($Items).Count -eq 3 -and $Items[-1] -eq 'Enter an environment URL' }
    }

    It 'rejects a manually entered URL that matches the excluded URL' {
        $script:manualUrlAttempts = [System.Collections.Generic.Queue[string]]::new()
        @('https://dev.example.com', 'https://manual.example.com') |
            ForEach-Object { $script:manualUrlAttempts.Enqueue($_) }
        Mock Select-FromMenu { 1 }
        Mock Read-SetupDataverseEnvironmentUrl { $script:manualUrlAttempts.Dequeue() }

        $result = Select-DataverseEnvironment -Prompt Select -ExcludeUrl https://dev.example.com

        $result.Endpoints.WebApplication | Should -Be 'https://manual.example.com'
        Should -Invoke Read-SetupDataverseEnvironmentUrl -Times 2 -Exactly
        Should -Invoke Read-SetupDataverseEnvironmentUrl -Times 1 -Exactly -ParameterFilter {
            ($PromptGuidanceLines -join ' ') -match 'The URL ''https://dev.example.com'' is excluded for this target'
        }
    }

    It 'offers the saved environment URL and manual entry when discovery is empty or filtered' {
        $script:discoveryCatalog = @()
        Mock Select-FromMenu { 0 }
        Mock Read-SetupDataverseEnvironmentUrl { 'https://manual.example.com' }

        $manual = Select-DataverseEnvironment -Prompt Select
        $manual.Endpoints.WebApplication | Should -Be 'https://manual.example.com'
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter { @($Items).Count -eq 1 -and $Items[0] -eq 'Enter an environment URL' }

        $script:discoveryCatalog = @([pscustomobject]@{ FriendlyName = 'Development'; UniqueName = 'dev'; Endpoints = @{ WebApplication = 'https://dev.example.com/' } })
        Get-DataverseEnvironmentCatalog -ForceRefresh | Out-Null
        $preferred = Select-DataverseEnvironment -Prompt Select -PreferredUrl https://saved.example.com -ExcludeUrl https://dev.example.com
        $preferred.Endpoints.WebApplication | Should -Be 'https://saved.example.com'
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter { $Items[0] -like 'Use existing environment:*saved.example.com*' -and $Items[-1] -eq 'Enter an environment URL' }
    }

    It 'keeps rejecting empty catalog results from explicit discovery refresh' {
        $script:discoveryCatalog = @()
        { Get-DataverseEnvironmentCatalog -ForceRefresh } | Should -Throw '*No Dataverse environments*'
    }

    It 'reuses existing or cached service-account ownership and re-asks after the user chooses to edit' {
        Mock Confirm-ServiceAccountUPN { $UserPrincipalName -ne 'invalid' }
        Get-DataverseServiceAccountUPN -EnvironmentName TEST -ExistingValue existing@example.com | Should -Be existing@example.com
        Should -Invoke Confirm-ServiceAccountUPN -Times 0 -Exactly
        Mock Select-FromMenu { 1 }
        Get-DataverseServiceAccountUPN -EnvironmentName TEST -ExistingServiceAccounts @('cached@example.com') | Should -Be cached@example.com
        Mock Select-FromMenu { 0 }
        $script:serviceInputs = [System.Collections.Generic.Queue[string]]::new()
        @('', 'invalid', 'manual@example.com') | ForEach-Object { $script:serviceInputs.Enqueue($_) }
        Mock Read-TextWithDefault { $script:serviceInputs.Dequeue() }
        Get-DataverseServiceAccountUPN -EnvironmentName TEST -EnvironmentUrl https://test.example.com | Should -Be manual@example.com
        Should -Invoke Confirm-ServiceAccountUPN -Times 1 -Exactly -ParameterFilter { $UserPrincipalName -eq 'invalid' -and $EnvironmentUrl -eq 'https://test.example.com' }
        Mock Select-FromMenu { $null }
        { Get-DataverseServiceAccountUPN -EnvironmentName TEST } | Should -Throw '*No service account selected*'
    }

    Context 'service-account validation' {
        BeforeEach {
            $script:sgId = '11111111-1111-1111-1111-111111111111'
            $script:graphUser = [pscustomobject]@{ id = 'user-id'; accountEnabled = $true }
            $script:graphRoles = @()
            $script:graphPlans = @('DYN365_ENTERPRISE_PLAN1')
            $script:graphGroups = @($script:sgId)
            $script:bapGroup = $script:sgId
            Mock Get-ServiceAccountAccessToken { 'token' }
            Mock Invoke-ServiceAccountGraphGet {
                switch -Wildcard ($Uri) {
                    '*/users?*' { [pscustomobject]@{ value = @($script:graphUser | Where-Object { $_ }) } }
                    '*directoryRole*' { [pscustomobject]@{ value = @($script:graphRoles) } }
                    '*licenseDetails*' { [pscustomobject]@{ value = @([pscustomobject]@{ servicePlans = @($script:graphPlans | ForEach-Object { [pscustomobject]@{ servicePlanName = $_; provisioningStatus = 'Success' } }) }) } }
                    '*api.bap.microsoft.com*' { [pscustomobject]@{ value = @([pscustomobject]@{ properties = [pscustomobject]@{ linkedEnvironmentMetadata = [pscustomobject]@{ instanceUrl = 'https://test.crm.dynamics.com/'; securityGroupId = $script:bapGroup } } }) } }
                    '*memberOf*' { [pscustomobject]@{ value = @($script:graphGroups | ForEach-Object { [pscustomobject]@{ id = $_ } }) } }
                }
            }
        }

        It 'accepts a UPN syntax check and rejects malformed values' {
            Test-IsValidUserPrincipalName -UserPrincipalName 'svc@contoso.com' | Should -BeTrue
            Test-IsValidUserPrincipalName -UserPrincipalName 'svc@contoso' | Should -BeFalse
            Test-IsValidUserPrincipalName -UserPrincipalName 'a b@contoso.com' | Should -BeFalse
            Get-ServiceAccountValidationIssue -UserPrincipalName 'bad' | Should -Match 'valid UPN'
            @(Get-ServiceAccountValidationIssue -UserPrincipalName 'bad' -Suppressions @(@{ id = 'ALM-037'; scope = 'global'; reason = 'Accepted risk.' })).Count | Should -Be 0
            Should -Invoke Get-ServiceAccountAccessToken -Times 0 -Exactly
        }

        It 'reports nothing for an enabled, licensed user in the environment security group' {
            @(Get-ServiceAccountValidationIssue -UserPrincipalName 'svc@contoso.com' -EnvironmentUrl 'https://test.crm.dynamics.com').Count | Should -Be 0
        }

        It 'reports a missing or disabled user' {
            $script:graphUser = $null
            Get-ServiceAccountValidationIssue -UserPrincipalName 'svc@contoso.com' | Should -Match 'No user with UPN'
            $script:graphUser = [pscustomobject]@{ id = 'user-id'; accountEnabled = $false }
            (Get-ServiceAccountValidationIssue -UserPrincipalName 'svc@contoso.com') -join "`n" | Should -Match 'disabled'
        }

        It 'reports missing or seeded-only licences but exempts Power Platform administrators' {
            $script:graphPlans = @('POWERAPPS_O365_P2', 'DYN365_CDS_O365_P1')
            (Get-ServiceAccountValidationIssue -UserPrincipalName 'svc@contoso.com') -join "`n" | Should -Match 'eligible Dynamics 365 or Power Platform licence'
            $script:graphRoles = @([pscustomobject]@{ roleTemplateId = '11648597-926c-4cf3-9c36-bcebb0ba8dcc' })
            @(Get-ServiceAccountValidationIssue -UserPrincipalName 'svc@contoso.com' -EnvironmentUrl 'https://test.crm.dynamics.com').Count | Should -Be 0
        }

        It 'reports a user outside the environment security group and skips it when none is set' {
            $script:graphGroups = @('22222222-2222-2222-2222-222222222222')
            (Get-ServiceAccountValidationIssue -UserPrincipalName 'svc@contoso.com' -EnvironmentUrl 'https://test.crm.dynamics.com') -join "`n" | Should -Match 'not a direct member'
            $script:bapGroup = ''
            @(Get-ServiceAccountValidationIssue -UserPrincipalName 'svc@contoso.com' -EnvironmentUrl 'https://test.crm.dynamics.com').Count | Should -Be 0
        }

        It 'reports unverifiable checks instead of failing' {
            Mock Get-ServiceAccountAccessToken { throw 'no token' }
            Get-ServiceAccountValidationIssue -UserPrincipalName 'svc@contoso.com' | Should -Match 'Could not verify'
        }

        It 'lets the user edit or continue when there are findings' {
            Mock Get-ServiceAccountValidationIssue { @('A problem') }
            Mock Select-FromMenu { 0 }
            Confirm-ServiceAccountUPN -UserPrincipalName 'svc@contoso.com' | Should -BeFalse
            Mock Select-FromMenu { 1 }
            Confirm-ServiceAccountUPN -UserPrincipalName 'svc@contoso.com' | Should -BeTrue
            Mock Get-ServiceAccountValidationIssue { @() }
            Confirm-ServiceAccountUPN -UserPrincipalName 'svc@contoso.com' | Should -BeTrue
        }
    }

    Context 'pull request required warnings' {
        BeforeEach {
            $dev = [pscustomobject]@{ ShortName = 'Dev-main'; Url = 'https://dev.crm.dynamics.com' }
            $script:mainOnlyWithDev = [pscustomobject]@{ BranchName = 'main'; DevEnvironmentConfiguration = $dev; ExistingDevEnvironment = $null; DeploymentEnvironments = @() }
            $script:mainNoDev = [pscustomobject]@{ BranchName = 'main'; DevEnvironmentConfiguration = $null; ExistingDevEnvironment = $null; DeploymentEnvironments = @() }
            $script:developState = [pscustomobject]@{ BranchName = 'develop'; DevEnvironmentConfiguration = $dev; ExistingDevEnvironment = $null; DeploymentEnvironments = @() }
        }

        It 'warns about a main only layout and a DEV environment on main when PRs are required' {
            $warnings = @(Get-BranchStrategyWarning -BranchStates @($script:mainOnlyWithDev) -DefaultBranch 'main' -PullRequestsRequired $true)
            $warnings.Count | Should -Be 2
            ($warnings -join ' ') | Should -Match 'only manages that branch'
            ($warnings -join ' ') | Should -Match 'DEV environment'
        }

        It 'does not warn for a develop and main layout or when PRs are not required or unknown' {
            @(Get-BranchStrategyWarning -BranchStates @($script:mainNoDev, $script:developState) -DefaultBranch 'main' -PullRequestsRequired $true).Count | Should -Be 0
            @(Get-BranchStrategyWarning -BranchStates @($script:mainOnlyWithDev) -DefaultBranch 'main' -PullRequestsRequired $false).Count | Should -Be 0
            @(Get-BranchStrategyWarning -BranchStates @($script:mainOnlyWithDev) -DefaultBranch 'main' -PullRequestsRequired $null).Count | Should -Be 0
        }

        It 'warns in the branch strategy prompt when main requires pull requests' {
            $script:strategyGuidance = $null
            Mock Write-Section {}
            Mock Show-BranchEnvironmentMappingTable {}
            Mock Write-Warning {}
            Mock Select-FromMenu {
                if ($Items -contains 'Done') { return [array]::IndexOf($Items, 'Done') }
                $script:strategyGuidance = $PromptGuidanceLines
                $script:strategyItems = $Items
                return 1
            }
            $null = Select-BranchEnvironmentMapping -IsNewRepository -PullRequestsRequired $true -DefaultBranch 'main'
            $script:strategyGuidance[0] | Should -Match '^Warning: pull requests are required'
            $script:strategyItems[0] | Should -Match 'not recommended'
        }

        It 'detects required pull requests from rulesets and classic protection' -Skip:($Provider -ne 'GitHub') {
            $script:ghRules = @([pscustomobject]@{ type = 'pull_request' })
            $script:ghProtection = $null
            $script:ghFail = $false
            Mock Invoke-GhApi {
                if ($script:ghFail) { throw 'boom' }
                if ($Endpoint -like '*rules/branches*') { return $script:ghRules }
                return $script:ghProtection
            }
            Test-GitHubBranchRequiresPullRequest -Owner 'o' -Repo 'r' -Branch 'main' | Should -BeTrue
            $script:ghRules = @()
            $script:ghProtection = [pscustomobject]@{ required_approving_review_count = 1 }
            Test-GitHubBranchRequiresPullRequest -Owner 'o' -Repo 'r' -Branch 'main' | Should -BeTrue
            $script:ghProtection = $null
            Test-GitHubBranchRequiresPullRequest -Owner 'o' -Repo 'r' -Branch 'main' | Should -BeFalse
            $script:ghFail = $true
            Test-GitHubBranchRequiresPullRequest -Owner 'o' -Repo 'r' -Branch 'main' | Should -BeNullOrEmpty
        }

        It 'detects a blocking minimum reviewers policy in Azure DevOps' -Skip:($Provider -ne 'Azure DevOps') {
            $script:policyEnabled = $true
            $script:policyBlocking = $true
            $script:policyFail = $false
            Mock Invoke-RestMethod {
                if ($script:policyFail) { throw 'denied' }
                [pscustomobject]@{ value = @([pscustomobject]@{ type = [pscustomobject]@{ id = 'fa4e907d-c16b-4a4c-9dfa-4906e5d171dd' }; isEnabled = $script:policyEnabled; isBlocking = $script:policyBlocking }) }
            }
            $policyArgs = @{ OrganizationName = 'org'; ProjectName = 'p'; RepositoryId = 'id'; Branch = 'main'; AccessToken = 'token' }
            Test-AzDoBranchRequiresPullRequest @policyArgs | Should -BeTrue
            $script:policyBlocking = $false
            Test-AzDoBranchRequiresPullRequest @policyArgs | Should -BeFalse
            $script:policyFail = $true
            Test-AzDoBranchRequiresPullRequest @policyArgs | Should -BeNullOrEmpty
        }
    }

    Context 'menu item help' {
        It 'returns help for known setup steps and nothing for unknown ones' {
            Get-SetupStepHelpText -Name 'Configure data' | Should -Match 'lookup values'
            Get-SetupStepHelpText -Name 'Unknown step' | Should -Be ''
        }
        It 'adds one guidance line for each item that has help' {
            $lines = @(Add-SetupItemHelpGuidance -PromptGuidanceLines @('Intro.') -Items @('A', 'B') -ItemHelp @{ A = 'Does A.' })
            $lines | Should -Be @('Intro.', 'A: Does A.')
            @(Add-SetupItemHelpGuidance -PromptGuidanceLines @('Intro.') -Items @('A')).Count | Should -Be 1
        }
    }

    Context 'identity reuse warning' {
        BeforeEach {
            $mk = { param($n, $url, $app, $upn) [pscustomobject]@{ ShortName = $n; Url = $url; Credentials = [pscustomobject]@{ ApplicationId = $app; TenantId = 't' }; ServiceAccountUPN = $upn } }
            $script:envA = & $mk 'TEST' 'https://a.crm.dynamics.com' 'app1' 'a@contoso.com'
            $script:envB = & $mk 'PROD' 'https://b.crm.dynamics.com/' 'app1' 'A@contoso.com'
            $script:envC = & $mk 'UAT' 'https://c.crm.dynamics.com' 'app2' 'c@contoso.com'
        }

        It 'warns about a shared service principal and a shared service account' {
            $warnings = @(Get-EnvironmentIdentityReuseWarning -EnvironmentConfigurations @($script:envA, $script:envB, $script:envC))
            $warnings.Count | Should -Be 2
            ($warnings -join "`n") | Should -Match 'service principal app1 is used for more than one environment \(TEST, PROD|PROD, TEST\)'
            ($warnings -join "`n") | Should -Match 'service account'
            @(Get-EnvironmentIdentityReuseWarning -EnvironmentConfigurations @($script:envA, $script:envB, $script:envC) -Suppressions @(
                    @{ id = 'ALM-035'; scope = 'global'; reason = 'Accepted sharing.' }
                )).Count | Should -Be 0
        }

        It 'does not warn for distinct identities or the same environment listed twice' {
            @(Get-EnvironmentIdentityReuseWarning -EnvironmentConfigurations @($script:envA, $script:envC)).Count | Should -Be 0
            @(Get-EnvironmentIdentityReuseWarning -EnvironmentConfigurations @($script:envA, $script:envA)).Count | Should -Be 0
        }

        It 'strongly recommends WIF for service principals that use a client secret' {
            $script:envA.Credentials | Add-Member -NotePropertyName AuthType -NotePropertyValue 'Secret'
            $script:envC.Credentials | Add-Member -NotePropertyName AuthType -NotePropertyValue 'WIF'
            $warnings = @(Get-EnvironmentIdentityReuseWarning -EnvironmentConfigurations @($script:envA, $script:envC))
            $warnings.Count | Should -Be 1
            $warnings[0] | Should -Match 'deployment service principal app1 for TEST uses a client secret'
            $warnings[0] | Should -Match 'workload identity federation'
        }

        It 'flattens every role of each branch state' {
            $branch = [pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = $script:envA
                BuildValidationEnabled = $true
                BuildValidationEnvironmentConfiguration = $script:envB
                DeploymentEnvironments = @($script:envC)
            }
            @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($branch)).Count | Should -Be 3
        }

        It 'lets the user choose again or keep a shared identity during entry' {
            Set-SetupEnvironmentPeerProvider -Provider { @($script:envA) }
            try {
                $state = $script:envB
                Mock Select-FromMenu { 0 }
                Confirm-EnvironmentIdentityReuse -EnvironmentState $state | Should -BeFalse
                Mock Select-FromMenu { 1 }
                Confirm-EnvironmentIdentityReuse -EnvironmentState $state | Should -BeTrue
                Confirm-EnvironmentIdentityReuse -EnvironmentState $script:envC | Should -BeTrue
                Mock Select-FromMenu { throw 'A suppressed reuse warning should not prompt.' }
                Confirm-EnvironmentIdentityReuse -EnvironmentState $state -Suppressions @(@{ id = 'ALM-035'; scope = 'global'; reason = 'Accepted sharing.' }) | Should -BeTrue
            }
            finally {
                Set-SetupEnvironmentPeerProvider -Provider $null
            }
        }
    }

    It 'treats an explicitly empty canonical business-unit variable as root without legacy fallback' -Skip:($Provider -ne 'GitHub') {
        Mock Resolve-EntraIdApplicationByAppId { $script:identityApp }
        Mock Resolve-DataverseEnvironmentFriendlyName { 'Test' }
        $script:repositoryVariables = @{
            AZURE_CLIENT_ID = 'unprefixed-app'
            AZURE_TENANT_ID = 'example.com'
            DATAVERSE_URL = 'https://unprefixed.example.com'
            DATAVERSESERVICEACCOUNTUPN = 'unprefixed@example.com'
            DATAVERSESERVICEACCOUNTBUSINESSUNIT = ''
            DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT = 'LegacyNamedUnit'
        }
        Mock Get-GitHubActionsVariableValue {
            if ([string]::IsNullOrWhiteSpace($EnvironmentName) -and $script:repositoryVariables.ContainsKey($VariableName)) {
                return $script:repositoryVariables[$VariableName]
            }
            return $null
        }
        Mock Test-GitHubActionSecretExistence { $false }

        $result = Get-GitHubExistingEnvironmentState -Owner owner -Repo repo -EnvironmentName 'TEST-main' -TenantId example.com
        $result.ServiceAccountBusinessUnit | Should -Be ''

        $script:repositoryVariables.Remove('DATAVERSESERVICEACCOUNTBUSINESSUNIT')
        $script:repositoryVariables['TEST_MAIN_DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT'] = ''
        $result = Get-GitHubExistingEnvironmentState -Owner owner -Repo repo -EnvironmentName 'TEST-main' -TenantId example.com
        $result.ServiceAccountBusinessUnit | Should -Be ''
    }

    It 'recognizes unprefixed repository variables and prefers active-environment values' -Skip:($Provider -ne 'GitHub') {
        Mock Resolve-EntraIdApplicationByAppId { $script:identityApp }
        Mock Resolve-DataverseEnvironmentFriendlyName { 'Test' }
        $script:repositoryVariables = @{
            AZURE_CLIENT_ID = 'unprefixed-app'
            AZURE_TENANT_ID = 'example.com'
            DATAVERSE_URL = 'https://unprefixed.example.com'
            DATAVERSE_SERVICE_ACCOUNT_UPN = 'unprefixed@example.com'
            TEST_MAIN_AZURE_CLIENT_ID = 'prefixed-app'
            TEST_MAIN_DATAVERSE_URL = 'https://prefixed.example.com'
            TEST_MAIN_DATAVERSE_SERVICE_ACCOUNT_UPN = 'prefixed@example.com'
            TEST_MAIN_DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT = 'Contoso'
            DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT = 'Fabrikam'
        }
        Mock Get-GitHubActionsVariableValue {
            if ([string]::IsNullOrWhiteSpace($EnvironmentName) -and $script:repositoryVariables.ContainsKey($VariableName)) {
                return $script:repositoryVariables[$VariableName]
            }
            return $null
        }
        Mock Test-GitHubActionSecretExistence { $false }

        $result = Get-GitHubExistingEnvironmentState -Owner owner -Repo repo -EnvironmentName 'TEST-main' -TenantId example.com
        $result.StorageScope | Should -Be RepositoryPrefix
        $result.Credentials.ApplicationId | Should -Be prefixed-app
        $result.Url | Should -Be 'https://prefixed.example.com'
        $result.ServiceAccountUPN | Should -Be 'prefixed@example.com'
        $result.ServiceAccountBusinessUnit | Should -Be 'Contoso'

        $script:repositoryVariables.Remove('TEST_MAIN_AZURE_CLIENT_ID')
        $script:repositoryVariables.Remove('TEST_MAIN_DATAVERSE_URL')
        $script:repositoryVariables.Remove('TEST_MAIN_DATAVERSE_SERVICE_ACCOUNT_UPN')
        $script:repositoryVariables.Remove('TEST_MAIN_DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT')
        $result = Get-GitHubExistingEnvironmentState -Owner owner -Repo repo -EnvironmentName 'TEST-main' -TenantId example.com
        $result.StorageScope | Should -Be RepositoryUnprefixed
        $result.Credentials.ApplicationId | Should -Be unprefixed-app
        $result.Url | Should -Be 'https://unprefixed.example.com'
        $result.ServiceAccountUPN | Should -Be 'unprefixed@example.com'
        $result.ServiceAccountBusinessUnit | Should -Be 'Fabrikam'
    }

    It 'writes bare repository variable names when preserving unprefixed storage' -Skip:($Provider -ne 'GitHub') {
        $script:writtenGitHubVariableNames = @()
        $script:writtenGitHubVariables = @{}
        Mock Set-GitHubRepoVariable {
            $script:writtenGitHubVariableNames += $VariableName
            $script:writtenGitHubVariables[$VariableName] = $VariableValue
        }
        $credentials = [pscustomobject]@{ ApplicationId = 'app-id'; TenantId = 'example.com'; AuthType = 'WIF'; ClientSecret = $null }

        Set-GitHubPrefixedEnvironmentCredential -Owner owner -Repo repo -EnvironmentName 'TEST-main' -Credentials $credentials -DataverseUrl 'https://test.example.com' -ServiceAccountUPN 'service@example.com' -ServiceAccountBusinessUnit 'Contoso' -UseEnvironmentPrefix $false

        $script:writtenGitHubVariableNames | Should -Contain AZURE_CLIENT_ID
        $script:writtenGitHubVariableNames | Should -Contain AZURE_TENANT_ID
        $script:writtenGitHubVariableNames | Should -Contain DATAVERSE_URL
        $script:writtenGitHubVariableNames | Should -Contain DATAVERSE_SERVICE_ACCOUNT_UPN
        $script:writtenGitHubVariableNames | Should -Contain DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT
        $script:writtenGitHubVariables['DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT'] | Should -Be 'Contoso'
        $script:writtenGitHubVariableNames | Should -Not -Contain TEST_MAIN_AZURE_CLIENT_ID
    }

    It 'removes the active repository business-unit variable when empty' -Skip:($Provider -ne 'GitHub') {
        Mock Set-GitHubRepoVariable {}
        Mock Remove-GitHubActionsVariable {}
        $credentials = [pscustomobject]@{ ApplicationId = 'app-id'; TenantId = 'example.com'; AuthType = 'WIF'; ClientSecret = $null }

        Set-GitHubPrefixedEnvironmentCredential -Owner owner -Repo repo -EnvironmentName 'TEST-main' -Credentials $credentials -DataverseUrl 'https://test.example.com' -ServiceAccountUPN 'service@example.com' -ServiceAccountBusinessUnit '' -UseEnvironmentPrefix $true
        Should -Invoke Set-GitHubRepoVariable -Times 0 -Exactly -ParameterFilter { $VariableName -like '*BUSINESS_UNIT*' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { $VariableName -eq 'TEST_MAIN_DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' -and [string]::IsNullOrWhiteSpace($EnvironmentName) }

        Set-GitHubPrefixedEnvironmentCredential -Owner owner -Repo repo -EnvironmentName 'TEST-main' -Credentials $credentials -DataverseUrl 'https://test.example.com' -ServiceAccountUPN 'service@example.com' -ServiceAccountBusinessUnit '' -UseEnvironmentPrefix $false
        Should -Invoke Set-GitHubRepoVariable -Times 0 -Exactly -ParameterFilter { $VariableName -like '*BUSINESS_UNIT*' }
        Should -Invoke Remove-GitHubActionsVariable -Times 1 -Exactly -ParameterFilter { $VariableName -eq 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' -and [string]::IsNullOrWhiteSpace($EnvironmentName) }
        Should -Invoke Remove-GitHubActionsVariable -Times 2 -Exactly
    }

    It 'writes only the Power Platform environment ID for Dataverse-independent prefixed repository storage' -Skip:($Provider -ne 'GitHub') {
        $script:writtenGitHubVariableNames = @()
        $script:writtenGitHubVariables = @{}
        Mock Set-GitHubRepoVariable {
            $script:writtenGitHubVariableNames += $VariableName
            $script:writtenGitHubVariables[$VariableName] = $VariableValue
        }
        $credentials = [pscustomobject]@{ ApplicationId = 'app-id'; TenantId = 'example.com'; AuthType = 'WIF'; ClientSecret = $null }

        Set-GitHubPrefixedEnvironmentCredential `
            -Owner owner `
            -Repo repo `
            -EnvironmentName 'TEST-main' `
            -Credentials $credentials `
            -PowerPlatformEnvironmentId '22222222-2222-2222-2222-222222222222' `
            -RequiresDataverse $false `
            -UseEnvironmentPrefix $true

        $script:writtenGitHubVariableNames | Should -Be @('TEST_MAIN_AZURE_CLIENT_ID', 'TEST_MAIN_AZURE_TENANT_ID', 'TEST_MAIN_POWER_PLATFORM_ENVIRONMENT_ID')
        $script:writtenGitHubVariables['TEST_MAIN_POWER_PLATFORM_ENVIRONMENT_ID'] | Should -Be '22222222-2222-2222-2222-222222222222'
    }

    It 'discovers Dataverse-independent environment identity from provider variables' {
        Mock Resolve-EntraIdApplicationByAppId { $script:identityApp }
        if ($Provider -eq 'GitHub') {
            $script:identitySecret = $true
            Mock Invoke-GhApi {
                if ($Endpoint -like '*secrets/*') { [pscustomobject]@{ name = 'AZURE_CLIENT_SECRET' } }
                else {
                    $value = switch -Wildcard ($Endpoint) {
                        '*POWER_PLATFORM_ENVIRONMENT_ID' { '22222222-2222-2222-2222-222222222222' }
                        '*AZURE_CLIENT_ID' { 'app-id' }
                        '*AZURE_TENANT_ID' { 'example.com' }
                        default { $null }
                    }
                    [pscustomobject]@{ value = $value }
                }
            }
            $result = Get-GitHubExistingEnvironmentState -Owner owner -Repo repo -EnvironmentName TEST -TenantId example.com
            $result.StorageScope | Should -Be Environment
        }
        else {
            Mock Get-AzDoExistingEnvironmentServiceAccountUPN { $null }
            Mock Get-AzDoExistingEnvironmentServiceAccountBusinessUnit { $null }
            Mock Get-AzDoExistingEnvironmentPowerPlatformEnvironmentId { '22222222-2222-2222-2222-222222222222' }
            Mock Get-AzDoVariableGroupByName {
                [pscustomobject]@{
                    variables = [pscustomobject]@{
                        AZURE_CLIENT_ID     = [pscustomobject]@{ value = 'app-id' }
                        AZURE_TENANT_ID     = [pscustomobject]@{ value = 'example.com' }
                        AZURE_CLIENT_SECRET = [pscustomobject]@{ value = $null; isSecret = $true }
                    }
                }
            }
            Mock Get-VSTeamServiceEndpoint { @() }
            $result = Get-AzDoExistingEnvironmentState -ProjectName project -EnvironmentName TEST -TenantId example.com
        }
        $result.PowerPlatformEnvironmentId | Should -Be '22222222-2222-2222-2222-222222222222'
        $result.Url | Should -BeNullOrEmpty
        $result.Credentials.ApplicationId | Should -Be app-id
        $result.Credentials.AuthType | Should -Be 'Secret'
        $result.Credentials.HasExistingSecret | Should -BeTrue
        $result.ServiceAccountUPN | Should -BeNullOrEmpty
    }

    It 'discovers existing environment identity and authentication mode' -ForEach @(
        @{ AuthType = 'WIF' }
        @{ AuthType = 'Secret' }
    ) {
        Mock Resolve-EntraIdApplicationByAppId { $script:identityApp }
        Mock Resolve-DataverseEnvironmentFriendlyName { 'Test' }
        if ($Provider -eq 'GitHub') {
            $script:identitySecret = $AuthType -eq 'Secret'
            Mock Invoke-GhApi {
                if ($Endpoint -like '*secrets/*') { if ($script:identitySecret) { [pscustomobject]@{ name = 'AZURE_CLIENT_SECRET' } } }
                else {
                    $value = switch -Wildcard ($Endpoint) {
                        '*AZURE_CLIENT_ID' { 'app-id' }
                        '*AZURE_TENANT_ID' { 'example.com' }
                        '*DATAVERSE_URL' { 'https://TEST.example.com/' }
                        '*BUSINESSUNIT' { 'Contoso' }
                        default { 'service@example.com' }
                    }
                    [pscustomobject]@{ value = $value }
                }
            }
            $result = Get-GitHubExistingEnvironmentState -Owner owner -Repo repo -EnvironmentName TEST -TenantId example.com
            $result.StorageScope | Should -Be Environment
            $result.ServiceAccountBusinessUnit | Should -Be 'Contoso'
        }
        else {
            Mock Get-AzDoExistingEnvironmentServiceAccountUPN { 'service@example.com' }
            Mock Get-AzDoExistingEnvironmentServiceAccountBusinessUnit { 'Contoso' }
            Mock Get-VSTeamServiceEndpoint {
                [pscustomobject]@{ id = 'unnamed-endpoint' }
                [pscustomobject]@{ name = 'TEST'; id = 'endpoint-id'; url = 'https://TEST.example.com/'; authorization = [pscustomobject]@{ scheme = $(if ($AuthType -eq 'WIF') { 'WorkloadIdentityFederation' } else { 'None' }); parameters = [pscustomobject]@{ applicationId = 'app-id'; tenantId = 'example.com' } } }
            }
            $result = Get-AzDoExistingEnvironmentState -ProjectName project -EnvironmentName TEST -TenantId example.com
        }
        $result.Url | Should -Be 'https://test.example.com'
        $result.Credentials.ApplicationId | Should -Be app-id
        $result.Credentials.AuthType | Should -Be $AuthType
        $result.ServiceAccountUPN | Should -Be service@example.com
        $result.ServiceAccountBusinessUnit | Should -Be Contoso
    }

    It 'retains existing AzDO endpoint credentials when Entra app metadata is unreadable' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Get-AzDoExistingEnvironmentServiceAccountUPN { 'service@example.com' }
        Mock Get-AzDoVariableGroupByName { $null }
        Mock Resolve-EntraIdApplicationByAppId { $null }
        Mock Resolve-DataverseEnvironmentFriendlyName { 'Test' }
        Mock Get-VSTeamServiceEndpoint {
            [pscustomobject]@{
                name = 'TEST'
                url = 'https://TEST.example.com/'
                authorization = [pscustomobject]@{
                    scheme = 'WorkloadIdentityFederation'
                    parameters = [pscustomobject]@{ applicationId = 'app-id'; tenantId = 'example.com' }
                }
            }
        }

        $result = Get-AzDoExistingEnvironmentState -ProjectName project -EnvironmentName TEST -TenantId example.com

        $result.Credentials.ApplicationId | Should -Be 'app-id'
        $result.Credentials.ApplicationObjectId | Should -BeNullOrEmpty
        $result.Credentials.Name | Should -Be 'Existing-TEST'
        $result.Credentials.IsExistingServiceConnection | Should -BeTrue
        $result.Credentials.AuthType | Should -Be 'WIF'
    }

    It 'propagates AzDO business-unit lookup failures instead of defaulting to root' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Get-AzDoExistingEnvironmentServiceAccountUPN { 'service@example.com' }
        Mock Get-AzDoVariableGroupByName { throw 'Forbidden' }
        Mock Get-VSTeamServiceEndpoint { @() }

        { Get-AzDoExistingEnvironmentState -ProjectName project -EnvironmentName TEST -TenantId example.com } |
            Should -Throw '*Forbidden*'
    }
}

Describe 'Dataverse system user moves' {
    It 'invokes SetBusinessSystemUser to move a user while retaining owned records' {
        $script:capturedMoveRequest = $null
        Mock Invoke-DataverseRequest {
            $script:capturedMoveRequest = $Request
        } -ParameterFilter { $Request.TypeName -eq 'Microsoft.Crm.Sdk.Messages.SetBusinessSystemUserRequest' }

        Move-SetupDataverseSystemUser -Connection ([pscustomobject]@{ Id = 'conn' }) -UserId '11111111-1111-1111-1111-111111111111' -BusinessUnitId '22222222-2222-2222-2222-222222222222'

        Should -Invoke Invoke-DataverseRequest -Times 1 -Exactly
        $script:capturedMoveRequest.UserId | Should -Be ([guid]'11111111-1111-1111-1111-111111111111')
        $script:capturedMoveRequest.BusinessId | Should -Be ([guid]'22222222-2222-2222-2222-222222222222')
        $script:capturedMoveRequest.ReassignPrincipal.TypeName | Should -Be Microsoft.Xrm.Sdk.EntityReference
        $script:capturedMoveRequest.ReassignPrincipal.Arguments[0] | Should -Be systemuser
        $script:capturedMoveRequest.ReassignPrincipal.Arguments[1] | Should -Be ([guid]'11111111-1111-1111-1111-111111111111')
    }
}