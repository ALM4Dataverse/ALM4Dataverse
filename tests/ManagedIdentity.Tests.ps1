<#
.SYNOPSIS
    Tests for managed identity configuration, solution patching and deployment checks.
.DESCRIPTION
    Builds small solution archives in the test drive, generates a public certificate
    without a platform certificate store, and mocks the Dataverse cmdlets. No test
    needs a tenant, environment or private key.
#>

BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')

    function Get-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($TableName, $FilterValues, $Links, $Columns)
    }

    function New-ManagedIdentitySolutionPackage {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixture writes only under the Pester TestDrive.')]
        param(
            [Parameter(Mandatory)][string]$Path,
            [string]$IdentityName = 'contoso-keyvault',
            [string]$ApplicationId = '{11111111-1111-1111-1111-111111111111}',
            [string]$TenantId = '{22222222-2222-2222-2222-222222222222}',
            [int]$CredentialSource = 2,
            [int]$SubjectScope = 1,
            [int]$IdentityType = 0,
            [int]$StateCode = 0,
            [string]$ClientSecret = '',
            [string]$Version = '2',
            [switch]$OmitVersion,
            [switch]$OmitIdentityType,
            [switch]$OmitStateCode,
            [switch]$OmitIdentityId,
            [switch]$OmitComponentId,
            [switch]$OmitBinding,
            [string]$ComponentName = 'contoso_Contoso.Plugins',
            [switch]$IncludeExtraIdentity
        )

        $versionXml = if ($OmitVersion) { '' } else { "      <version>$Version</version>`n" }
        $identityTypeXml = if ($OmitIdentityType) { '' } else { "      <identitytype>$IdentityType</identitytype>`n" }
        $stateCodeXml = if ($OmitStateCode) { '' } else { "      <statecode>$StateCode</statecode>`n" }
        $clientSecretXml = if ([string]::IsNullOrWhiteSpace($ClientSecret)) { '' } else { "      <clientsecret>$ClientSecret</clientsecret>`n" }
        $identityIdAttribute = if ($OmitIdentityId) { '' } else { ' managedidentityid="9d01f8c0-84c3-4d48-b430-ed8c6e64647e"' }
        $componentIdentityXml = if ($OmitComponentId) { '' } else { "      <managedidentityid><managedidentityid>9d01f8c0-84c3-4d48-b430-ed8c6e64647e</managedidentityid></managedidentityid>`n" }
        $bindingXml = if ($OmitBinding) {
            ''
        }
        else {
            "    <pluginpackage uniquename=`"$ComponentName`">`n$componentIdentityXml      <name>$ComponentName</name>`n    </pluginpackage>`n"
        }
        $extraIdentityXml = if ($IncludeExtraIdentity) {
            "    <managedidentity managedidentityid=`"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa`">`n      <applicationid>{33333333-3333-3333-3333-333333333333}</applicationid>`n      <credentialsource>2</credentialsource>`n      <name>other-identity</name>`n      <subjectscope>1</subjectscope>`n      <tenantid>{22222222-2222-2222-2222-222222222222}</tenantid>`n      <version>2</version>`n    </managedidentity>`n"
        }
        else {
            ''
        }

        $customizations = @"
<?xml version="1.0" encoding="utf-8"?>
<ImportExportXml xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <managedidentities>
    <managedidentity$identityIdAttribute>
      <applicationid>$ApplicationId</applicationid>
      <credentialsource>$CredentialSource</credentialsource>
$clientSecretXml$identityTypeXml      <iscustomizable>1</iscustomizable>
      <name>$IdentityName</name>
$stateCodeXml      <statuscode>1</statuscode>
      <subjectscope>$SubjectScope</subjectscope>
      <tenantid>$TenantId</tenantid>
$versionXml    </managedidentity>
$extraIdentityXml  </managedidentities>
  <pluginpackages>
$bindingXml  </pluginpackages>
</ImportExportXml>
"@

        Add-Type -AssemblyName System.IO.Compression.FileSystem
        if (Test-Path -LiteralPath $Path) {
            Remove-Item -LiteralPath $Path -Force
        }
        $archive = [System.IO.Compression.ZipFile]::Open($Path, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entry = $archive.CreateEntry('customizations.xml')
            $writer = [System.IO.StreamWriter]::new($entry.Open())
            try {
                $writer.Write($customizations)
            }
            finally {
                $writer.Dispose()
            }
        }
        finally {
            $archive.Dispose()
        }
    }

    function New-ManagedIdentityAssemblyPackage {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixture writes only under the Pester TestDrive.')]
        param([Parameter(Mandatory)][string]$Path)

        $customizations = @'
<?xml version="1.0" encoding="utf-8"?>
<ImportExportXml xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <managedidentities>
    <managedidentity managedidentityid="9d01f8c0-84c3-4d48-b430-ed8c6e64647e">
      <applicationid>{11111111-1111-1111-1111-111111111111}</applicationid>
      <credentialsource>2</credentialsource>
      <identitytype>0</identitytype>
      <name>contoso-keyvault</name>
      <statecode>0</statecode>
      <subjectscope>1</subjectscope>
      <tenantid>{22222222-2222-2222-2222-222222222222}</tenantid>
      <version>2</version>
    </managedidentity>
  </managedidentities>
  <PluginAssemblies>
    <PluginAssembly FullName="Contoso.Plugin, Version=1.0.0.0, Culture=neutral, PublicKeyToken=null" PluginAssemblyId="f801dd37-fa67-45ab-b96a-c4e4206be09b">
      <ManagedIdentityId>9d01f8c0-84c3-4d48-b430-ed8c6e64647e</ManagedIdentityId>
      <FileName>/PluginAssemblies/Contoso.Plugin.dll</FileName>
    </PluginAssembly>
  </PluginAssemblies>
</ImportExportXml>
'@

        Add-Type -AssemblyName System.IO.Compression.FileSystem
        if (Test-Path -LiteralPath $Path) {
            Remove-Item -LiteralPath $Path -Force
        }
        $archive = [System.IO.Compression.ZipFile]::Open($Path, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entry = $archive.CreateEntry('customizations.xml')
            $writer = [System.IO.StreamWriter]::new($entry.Open())
            try {
                $writer.Write($customizations)
            }
            finally {
                $writer.Dispose()
            }
        }
        finally {
            $archive.Dispose()
        }
    }

    function New-ManagedIdentityTestCertificate {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixture writes only under the Pester TestDrive.')]
        param([Parameter(Mandatory)][string]$Path)

        $rsa = [System.Security.Cryptography.RSA]::Create(2048)
        try {
            $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
                [System.Security.Cryptography.X509Certificates.X500DistinguishedName]::new('CN=Contoso Plugin Signing'),
                $rsa,
                [System.Security.Cryptography.HashAlgorithmName]::SHA256,
                [System.Security.Cryptography.RSASignaturePadding]::Pkcs1
            )
            $certificate = $request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddDays(-1), [DateTimeOffset]::UtcNow.AddDays(30))
            try {
                [System.IO.File]::WriteAllBytes($Path, $certificate.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
            }
            finally {
                $certificate.Dispose()
            }
        }
        finally {
            $rsa.Dispose()
        }
    }

    function New-ManagedIdentityEntry {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper returns an in-memory object and changes no state.')]
        param(
            [string]$Name = 'contoso-keyvault',
            [string]$ApplicationId = '$(TEST_MI_APP_ID)',
            [string]$TenantId = '$(AZURE_TENANT_ID)',
            [string]$CertificatePath = '',
            [string]$CertificateType = 'TrustedIssuer',
            [AllowNull()]$Version = $null,
            [string]$ComponentType = 'PluginPackage',
            [string]$ComponentName = 'contoso_Contoso.Plugins',
            [string]$CheckMode = 'off'
        )

        return [pscustomobject]@{
            SolutionName             = 'ContosoPlugins'
            Name                     = $Name
            ApplicationId            = $ApplicationId
            TenantId                 = $TenantId
            CertificatePath          = $CertificatePath
            CertificateType          = $CertificateType
            Version                  = $Version
            ComponentType            = $ComponentType
            ComponentName            = $ComponentName
            FederatedCredentialCheck = $CheckMode
        }
    }
}

Describe 'Managed identity configuration' {
    It 'returns no configuration when the key is absent' {
        $config = @{ solutions = @(@{ name = 'ContosoPlugins' }) }
        $result = Get-AlmManagedIdentityConfiguration -Config $config
        $result.HasConfiguration | Should -BeFalse
        $result.Entries.Count | Should -Be 0
    }

    It 'normalizes a valid entry and opts the solution in' {
        $config = @{
            solutions = @(@{
                    name              = 'ContosoPlugins'
                    managedIdentities = @(@{
                            name            = ' contoso-keyvault '
                            applicationId   = '$(APP_ID)'
                            tenantId        = '$(AZURE_TENANT_ID)'
                            certificatePath = 'certs/signing.cer'
                            component       = @{ type = 'pluginpackage'; name = 'contoso_Contoso.Plugins' }
                        })
                })
        }

        $result = Get-AlmManagedIdentityConfiguration -Config $config
        $result.HasConfiguration | Should -BeTrue
        $result.ConfiguredSolutions | Should -Be @('ContosoPlugins')
        $result.Entries.Count | Should -Be 1
        $result.Entries[0].Name | Should -Be 'contoso-keyvault'
        $result.Entries[0].ComponentType | Should -Be 'PluginPackage'
        $result.Entries[0].CertificateType | Should -Be 'TrustedIssuer'
        $result.Entries[0].FederatedCredentialCheck | Should -Be 'warn'
    }

    It 'accepts an empty array as an explicit no-identity assertion' {
        $config = @{ solutions = @(@{ name = 'ContosoPlugins'; managedIdentities = @() }) }
        $result = Get-AlmManagedIdentityConfiguration -Config $config
        $result.HasConfiguration | Should -BeTrue
        $result.Entries.Count | Should -Be 0
        Test-AlmManagedIdentitySolutionConfigured -Config $config -SolutionName 'ContosoPlugins' | Should -BeTrue
    }

    It 'rejects unknown properties' {
        $config = @{ solutions = @(@{ name = 'ContosoPlugins'; managedIdentities = @(@{ name = 'x'; applicationId = '$(A)'; typo = 1 }) }) }
        { Get-AlmManagedIdentityConfiguration -Config $config } | Should -Throw '*unknown properties*typo*'
    }

    It 'rejects duplicate record names' {
        $config = @{
            solutions = @(
                @{ name = 'One'; managedIdentities = @(@{ name = 'same'; applicationId = '$(A)' }) }
                @{ name = 'Two'; managedIdentities = @(@{ name = 'same'; applicationId = '$(A)' }) }
            )
        }
        { Get-AlmManagedIdentityConfiguration -Config $config } | Should -Throw '*configured more than once*'
    }

    It 'rejects an invalid application ID shape' {
        $config = @{ solutions = @(@{ name = 'ContosoPlugins'; managedIdentities = @(@{ name = 'x'; applicationId = 'not-a-guid' }) }) }
        { Get-AlmManagedIdentityConfiguration -Config $config } | Should -Throw '*applicationId*'
    }

    It 'rejects private-key certificate paths' {
        $config = @{ solutions = @(@{ name = 'ContosoPlugins'; managedIdentities = @(@{ name = 'x'; applicationId = '$(A)'; certificatePath = 'cert.pfx' }) }) }
        { Get-AlmManagedIdentityConfiguration -Config $config } | Should -Throw '*private-key container*'
    }

    It 'rejects an invalid component type' {
        $config = @{ solutions = @(@{ name = 'ContosoPlugins'; managedIdentities = @(@{ name = 'x'; applicationId = '$(A)'; component = @{ type = 'ServiceEndpoint'; name = 'x' } }) }) }
        { Get-AlmManagedIdentityConfiguration -Config $config } | Should -Throw "*component.type*"
    }

    It 'rejects an invalid FIC check mode' {
        $config = @{ solutions = @(@{ name = 'ContosoPlugins'; managedIdentities = @(@{ name = 'x'; applicationId = '$(A)'; federatedCredentialCheck = 'sometimes' }) }) }
        { Get-AlmManagedIdentityConfiguration -Config $config } | Should -Throw "*federatedCredentialCheck*"
    }
}

Describe 'Managed identity certificate and federated credential values' {
    BeforeAll {
        $script:certificatePath = Join-Path $TestDrive 'signing.cer'
        New-ManagedIdentityTestCertificate -Path $script:certificatePath
    }

    It 'computes trusted issuer and subject hashes' {
        $info = Get-AlmManagedIdentityCertificateInfo -CertificatePath $script:certificatePath -CertificateType 'TrustedIssuer'
        $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($script:certificatePath)
        try {
            $sha = [System.Security.Cryptography.SHA256]::Create()
            try {
                $expectedIssuer = [Convert]::ToBase64String($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($certificate.Issuer))).TrimEnd('=').Replace('+', '-').Replace('/', '_')
                $expectedSubject = [Convert]::ToBase64String($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($certificate.Subject))).TrimEnd('=').Replace('+', '-').Replace('/', '_')
            }
            finally {
                $sha.Dispose()
            }
        }
        finally {
            $certificate.Dispose()
        }

        $info.IssuerHash | Should -Be $expectedIssuer
        $info.SubjectHash | Should -Be $expectedSubject
        $info.IssuerHash.Length | Should -Be 43
        $info.SubjectHash.Length | Should -Be 43
        $info.CertificateHash | Should -BeNullOrEmpty
    }

    It 'computes the self-signed certificate hash' {
        $info = Get-AlmManagedIdentityCertificateInfo -CertificatePath $script:certificatePath -CertificateType 'SelfSigned'
        $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($script:certificatePath)
        try {
            $sha = [System.Security.Cryptography.SHA256]::Create()
            try {
                $expectedHash = [Convert]::ToHexString($sha.ComputeHash($certificate.RawData)).ToLowerInvariant()
            }
            finally {
                $sha.Dispose()
            }
        }
        finally {
            $certificate.Dispose()
        }

        $info.CertificateHash | Should -Be $expectedHash
        $info.IssuerHash | Should -BeNullOrEmpty
        $info.SubjectHash | Should -BeNullOrEmpty
    }

    It 'builds the version 2 subject from the tenant and environment GUIDs' {
        $descriptor = Get-AlmFederatedIdentityDescriptor `
            -TenantId '11111111-1111-1111-1111-111111111111' `
            -EnvironmentId '22222222-2222-2222-2222-222222222222' `
            -CertificateType 'TrustedIssuer' `
            -IssuerHash 'issuer-hash' `
            -SubjectHash 'subject-hash'

        $descriptor.EncodedTenantId | Should -Be 'EREREREREREREREREREREQ'
        $descriptor.Issuer | Should -Be 'https://login.microsoftonline.com/11111111-1111-1111-1111-111111111111/v2.0'
        $descriptor.Audience | Should -Be 'api://AzureADTokenExchange'
        $descriptor.Subject | Should -Be '/eid1/c/pub/t/EREREREREREREREREREREQ/a/qzXoWDkuqUa3l6zM5mM0Rw/n/plugin/e/22222222-2222-2222-2222-222222222222/i/issuer-hash/s/subject-hash'
    }

    It 'builds the self-signed subject with the certificate hash segment' {
        $descriptor = Get-AlmFederatedIdentityDescriptor `
            -TenantId '11111111-1111-1111-1111-111111111111' `
            -EnvironmentId '22222222-2222-2222-2222-222222222222' `
            -CertificateType 'SelfSigned' `
            -CertificateHash 'certificate-hash'

        $descriptor.Subject | Should -Be '/eid1/c/pub/t/EREREREREREREREREREREQ/a/qzXoWDkuqUa3l6zM5mM0Rw/n/plugin/e/22222222-2222-2222-2222-222222222222/h/certificate-hash'
    }

    It 'rejects a non-GUID tenant or environment' {
        { Get-AlmFederatedIdentityDescriptor -TenantId 'tenant' -EnvironmentId '22222222-2222-2222-2222-222222222222' -CertificateType 'TrustedIssuer' -IssuerHash 'i' -SubjectHash 's' } | Should -Throw '*tenant ID*'
        { Get-AlmFederatedIdentityDescriptor -TenantId '11111111-1111-1111-1111-111111111111' -EnvironmentId 'environment' -CertificateType 'TrustedIssuer' -IssuerHash 'i' -SubjectHash 's' } | Should -Throw '*environment ID*'
    }
}

Describe 'Managed identity package validation' {
    BeforeEach {
        $script:packagePath = Join-Path $TestDrive ('ContosoPlugins-' + [guid]::NewGuid().ToString('N') + '.zip')
        New-ManagedIdentitySolutionPackage -Path $script:packagePath
    }

    It 'accepts a matching record, binding and component' {
        $entry = New-ManagedIdentityEntry
        $result = Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry)
        $result.Identities.Count | Should -Be 1
        $result.Components.Count | Should -Be 1
    }

    It 'accepts a matching plug-in assembly binding' {
        $assemblyPackagePath = Join-Path $TestDrive ('ContosoPluginAssembly-' + [guid]::NewGuid().ToString('N') + '.zip')
        New-ManagedIdentityAssemblyPackage -Path $assemblyPackagePath
        $entry = New-ManagedIdentityEntry -ComponentType 'PluginAssembly' -ComponentName 'Contoso.Plugin'
        { Test-AlmManagedIdentityPackage -PackagePath $assemblyPackagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Not -Throw
    }

    It 'rejects a package with a managed identity and no configured entry' {
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @() } | Should -Throw '*no managedIdentities entries*'
    }

    It 'rejects an entry that has no matching record' {
        $entry = New-ManagedIdentityEntry -Name 'missing'
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*is not in solution*'
    }

    It 'rejects a solution with an unconfigured identity' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -IncludeExtraIdentity
        $entry = New-ManagedIdentityEntry
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*other-identity*'
    }

    It 'requires credentialsource 2' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -CredentialSource 0
        $entry = New-ManagedIdentityEntry
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*credentialsource 0*'
    }

    It 'requires subjectscope 1' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -SubjectScope 0
        $entry = New-ManagedIdentityEntry
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*subjectscope 0*'
    }

    It 'rejects a packaged client secret' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -ClientSecret 'not-a-real-secret'
        $entry = New-ManagedIdentityEntry
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*client secret*'
    }

    It 'rejects an inactive managed identity record' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -StateCode 1
        $entry = New-ManagedIdentityEntry
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*inactive*'
    }

    It 'rejects an unsupported identity type' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -IdentityType 1
        $entry = New-ManagedIdentityEntry
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*identitytype 1*'
    }

    It 'rejects a record with no identitytype element' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -OmitIdentityType
        $entry = New-ManagedIdentityEntry
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*identitytype*'
    }

    It 'rejects a record with no statecode element' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -OmitStateCode
        $entry = New-ManagedIdentityEntry
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*statecode*'
    }

    It 'rejects a record that is not bound to the configured component' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -OmitBinding
        $entry = New-ManagedIdentityEntry
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*not bound to PluginPackage*'
    }

    It 'rejects a record with no managedidentityid' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -OmitIdentityId
        $entry = New-ManagedIdentityEntry
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*no valid managedidentityid*'
    }

    It 'rejects a component binding with no managedidentityid' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -OmitComponentId
        $entry = New-ManagedIdentityEntry
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*no valid managedidentityid binding*'
    }

    It 'allows a version change that deployment will patch' {
        $entry = New-ManagedIdentityEntry -Version 2
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -Version 1
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Not -Throw
    }

    It 'rejects a configured version when the record has no version element' {
        $entry = New-ManagedIdentityEntry -Version 2
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -OmitVersion
        { Test-AlmManagedIdentityPackage -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Entries @($entry) } | Should -Throw '*no <version> element*'
    }
}

Describe 'Managed identity package patching' {
    BeforeEach {
        $script:packagePath = Join-Path $TestDrive ('ContosoPlugins-' + [guid]::NewGuid().ToString('N') + '.zip')
        New-ManagedIdentitySolutionPackage -Path $script:packagePath
    }

    It 'replaces the application and tenant IDs and keeps the XML structure' {
        $changes = @(Set-AlmSolutionManagedIdentityValues -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Values @{
                'contoso-keyvault' = @{
                    ApplicationId = '33333333-3333-3333-3333-333333333333'
                    TenantId      = '44444444-4444-4444-4444-444444444444'
                }
            } -Confirm:$false)

        $changes.Count | Should -Be 2
        $customizations = Read-AlmSolutionCustomizationsDocument -PackagePath $script:packagePath
        $identity = @(Get-AlmManagedIdentityNodes -Document $customizations.Document)[0]
        $identity.ApplicationId | Should -Be '{33333333-3333-3333-3333-333333333333}'
        $identity.TenantId | Should -Be '{44444444-4444-4444-4444-444444444444}'
        $customizations.Document.OuterXml | Should -Match '<name>contoso-keyvault</name>'
        $customizations.Document.OuterXml | Should -Match '<credentialsource>2</credentialsource>'
    }

    It 'does not rewrite a package when the values already match' {
        $values = @{ 'contoso-keyvault' = @{ ApplicationId = '11111111-1111-1111-1111-111111111111'; TenantId = '22222222-2222-2222-2222-222222222222' } }
        $changes = @(Set-AlmSolutionManagedIdentityValues -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Values $values -Confirm:$false)
        $changes.Count | Should -Be 0
    }

    It 'patches the version element' {
        $null = Set-AlmSolutionManagedIdentityValues -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Values @{
            'contoso-keyvault' = @{ Version = 1 }
        } -Confirm:$false
        $customizations = Read-AlmSolutionCustomizationsDocument -PackagePath $script:packagePath
        @(Get-AlmManagedIdentityNodes -Document $customizations.Document)[0].Version | Should -Be 1
    }

    It 'rejects an unknown record without writing' {
        { Set-AlmSolutionManagedIdentityValues -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Values @{ missing = @{ ApplicationId = '33333333-3333-3333-3333-333333333333' } } -Confirm:$false } | Should -Throw '*Expected one managed identity*'
        $customizations = Read-AlmSolutionCustomizationsDocument -PackagePath $script:packagePath
        @(Get-AlmManagedIdentityNodes -Document $customizations.Document)[0].ApplicationId | Should -Be '{11111111-1111-1111-1111-111111111111}'
    }

    It 'rejects a missing target element' {
        New-ManagedIdentitySolutionPackage -Path $script:packagePath -OmitVersion
        { Set-AlmSolutionManagedIdentityValues -PackagePath $script:packagePath -SolutionName 'ContosoPlugins' -Values @{ 'contoso-keyvault' = @{ Version = 2 } } -Confirm:$false } | Should -Throw '*has no <version> element*'
    }
}

Describe 'Managed identity BUILD manifest' {
    BeforeAll {
        $script:certificatePath = Join-Path $TestDrive 'build-signing.cer'
        New-ManagedIdentityTestCertificate -Path $script:certificatePath
    }

    It 'validates both packages and writes the certificate hashes' {
        $artifacts = Join-Path $TestDrive 'artifacts'
        New-Item -ItemType Directory -Path (Join-Path $artifacts 'solutions') -Force | Out-Null
        New-ManagedIdentitySolutionPackage -Path (Join-Path $artifacts 'solutions/ContosoPlugins.zip')
        New-ManagedIdentitySolutionPackage -Path (Join-Path $artifacts 'solutions/ContosoPlugins_managed.zip')
        $config = @{
            solutions = @(@{
                    name              = 'ContosoPlugins'
                    managedIdentities = @(@{
                            name            = 'contoso-keyvault'
                            applicationId   = '$(APP_ID)'
                            certificatePath = 'certs/signing.cer'
                            component       = @{ type = 'PluginPackage'; name = 'contoso_Contoso.Plugins' }
                        })
                })
        }
        $source = Join-Path $TestDrive 'source'
        New-Item -ItemType Directory -Path (Join-Path $source 'certs') -Force | Out-Null
        Copy-Item -LiteralPath $script:certificatePath -Destination (Join-Path $source 'certs/signing.cer')

        $manifest = @(Assert-AlmManagedIdentityBuild -Config $config -SourceDirectory $source -ArtifactStagingDirectory $artifacts)
        $manifest.Count | Should -Be 1
        $manifest[0]['issuerHash'].Length | Should -Be 43
        $manifest[0]['subjectHash'].Length | Should -Be 43

        $readBack = Read-AlmManagedIdentityManifest -ArtifactsPath $artifacts
        $readBack.ContainsKey('ContosoPlugins|contoso-keyvault') | Should -BeTrue
        $readBack['ContosoPlugins|contoso-keyvault']['certificateThumbprint'] | Should -Not -BeNullOrEmpty
    }

    It 'writes a null certificate type when no certificate is configured' {
        $artifacts = Join-Path $TestDrive 'artifacts-no-cert'
        New-Item -ItemType Directory -Path (Join-Path $artifacts 'solutions') -Force | Out-Null
        New-ManagedIdentitySolutionPackage -Path (Join-Path $artifacts 'solutions/ContosoPlugins.zip')
        New-ManagedIdentitySolutionPackage -Path (Join-Path $artifacts 'solutions/ContosoPlugins_managed.zip')
        $config = @{
            solutions = @(@{
                    name              = 'ContosoPlugins'
                    managedIdentities = @(@{
                            name          = 'contoso-keyvault'
                            applicationId = '$(APP_ID)'
                        })
                })
        }

        $manifest = @(Assert-AlmManagedIdentityBuild -Config $config -SourceDirectory $TestDrive -ArtifactStagingDirectory $artifacts)
        $manifest.Count | Should -Be 1
        $manifest[0]['certificateType'] | Should -BeNullOrEmpty
        $manifest[0]['issuerHash'] | Should -BeNullOrEmpty
    }

    It 'fails when the public certificate is missing' {
        $artifacts = Join-Path $TestDrive 'artifacts-missing-cert'
        New-Item -ItemType Directory -Path (Join-Path $artifacts 'solutions') -Force | Out-Null
        New-ManagedIdentitySolutionPackage -Path (Join-Path $artifacts 'solutions/ContosoPlugins.zip')
        New-ManagedIdentitySolutionPackage -Path (Join-Path $artifacts 'solutions/ContosoPlugins_managed.zip')
        $config = @{
            solutions = @(@{
                    name              = 'ContosoPlugins'
                    managedIdentities = @(@{
                            name            = 'contoso-keyvault'
                            applicationId   = '$(APP_ID)'
                            certificatePath = 'certs/missing.cer'
                        })
                })
        }
        { Assert-AlmManagedIdentityBuild -Config $config -SourceDirectory (Join-Path $TestDrive 'source') -ArtifactStagingDirectory $artifacts } | Should -Throw '*was not found*'
    }
}

Describe 'Managed identity deployment preparation' {
    BeforeEach {
        $script:savedAppId = $env:TEST_MI_APP_ID
        $script:savedTenantId = $env:AZURE_TENANT_ID
        $env:TEST_MI_APP_ID = '33333333-3333-3333-3333-333333333333'
        $env:AZURE_TENANT_ID = '44444444-4444-4444-4444-444444444444'
        $script:packagePath = Join-Path $TestDrive ('deploy-' + [guid]::NewGuid().ToString('N') + '.zip')
        New-ManagedIdentitySolutionPackage -Path $script:packagePath
    }

    AfterEach {
        $env:TEST_MI_APP_ID = $script:savedAppId
        $env:AZURE_TENANT_ID = $script:savedTenantId
    }

    It 'resolves placeholders and patches the selected package' {
        $config = @{
            solutions = @(@{
                    name              = 'ContosoPlugins'
                    managedIdentities = @(@{
                            name          = 'contoso-keyvault'
                            applicationId = '$(TEST_MI_APP_ID)'
                            federatedCredentialCheck = 'off'
                        })
                })
        }
        $solutions = @(@{ Name = 'ContosoPlugins'; File = $script:packagePath })
        $state = Invoke-AlmManagedIdentityDeployment -Config $config -ArtifactsPath $TestDrive -Solutions $solutions

        $state.Solutions.Count | Should -Be 1
        $state.Solutions[0].Entries.Count | Should -Be 1
        $customizations = Read-AlmSolutionCustomizationsDocument -PackagePath $script:packagePath
        $identity = @(Get-AlmManagedIdentityNodes -Document $customizations.Document)[0]
        $identity.ApplicationId | Should -Be '{33333333-3333-3333-3333-333333333333}'
        $identity.TenantId | Should -Be '{44444444-4444-4444-4444-444444444444}'
    }

    It 'carries the per-solution unmanaged mode into verification state' {
        $config = @{
            solutions = @(@{
                    name              = 'ContosoPlugins'
                    managedIdentities = @(@{
                            name          = 'contoso-keyvault'
                            applicationId = '$(TEST_MI_APP_ID)'
                            federatedCredentialCheck = 'off'
                        })
                })
        }
        $solutions = @(@{ Name = 'ContosoPlugins'; File = $script:packagePath; DeployUnmanaged = $true })
        $state = Invoke-AlmManagedIdentityDeployment -Config $config -ArtifactsPath $TestDrive -Solutions $solutions

        $state.Solutions[0].DeployUnmanaged | Should -BeTrue
    }

    It 'fails when a placeholder variable is missing' {
        $config = @{
            solutions = @(@{
                    name              = 'ContosoPlugins'
                    managedIdentities = @(@{
                            name          = 'contoso-keyvault'
                            applicationId = '$(MISSING_MI_APP_ID)'
                        })
                })
        }
        $solutions = @(@{ Name = 'ContosoPlugins'; File = $script:packagePath })
        { Invoke-AlmManagedIdentityDeployment -Config $config -ArtifactsPath $TestDrive -Solutions $solutions } | Should -Throw "*MISSING_MI_APP_ID*"
    }

    It 'returns null when no solution opts in' {
        $config = @{ solutions = @(@{ name = 'ContosoPlugins' }) }
        $solutions = @(@{ Name = 'ContosoPlugins'; File = $script:packagePath })
        Invoke-AlmManagedIdentityDeployment -Config $config -ArtifactsPath $TestDrive -Solutions $solutions | Should -BeNullOrEmpty
    }

    It 'accepts an empty solution list without managed identity configuration' {
        $state = Invoke-AlmManagedIdentityDeployment -Config @{} -ArtifactsPath $TestDrive -Solutions @()
        $state | Should -BeNullOrEmpty
    }

    It 'returns a managed identity state with no solutions for an empty solution list' {
        $config = @{
            solutions = @(@{
                    name              = 'ContosoPlugins'
                    managedIdentities = @(@{
                            name                     = 'contoso-keyvault'
                            applicationId            = '$(TEST_MI_APP_ID)'
                            federatedCredentialCheck = 'off'
                        })
                })
        }
        $state = Invoke-AlmManagedIdentityDeployment -Config $config -ArtifactsPath $TestDrive -Solutions @()

        @($state.Solutions).Count | Should -Be 0
        $state.ArtifactsPath | Should -Be $TestDrive
    }
}

Describe 'Managed identity environment and PAC checks' {
    It 'uses the explicit Power Platform environment ID override' {
        $savedEnvironmentId = $env:ALM_DATAVERSE_ENVIRONMENT_ID
        try {
            $env:ALM_DATAVERSE_ENVIRONMENT_ID = '55555555-5555-5555-5555-555555555555'
            Get-AlmManagedIdentityEnvironmentId | Should -Be '55555555-5555-5555-5555-555555555555'
        }
        finally {
            $env:ALM_DATAVERSE_ENVIRONMENT_ID = $savedEnvironmentId
        }
    }

    It 'rejects a non-GUID environment ID override' {
        $savedEnvironmentId = $env:ALM_DATAVERSE_ENVIRONMENT_ID
        try {
            $env:ALM_DATAVERSE_ENVIRONMENT_ID = 'environment'
            { Get-AlmManagedIdentityEnvironmentId } | Should -Throw '*is not a GUID*'
        }
        finally {
            $env:ALM_DATAVERSE_ENVIRONMENT_ID = $savedEnvironmentId
        }
    }

    It 'unwraps Dataverse option set values before parsing' {
        Get-AlmOptionSetNumber -Value ([pscustomobject]@{ Value = 2 }) | Should -Be 2
        Get-AlmOptionSetNumber -Value ([pscustomobject]@{ Value = 'IsManaged' }) -Labels @{ IsManaged = 2 } | Should -Be 2
    }

    It 'warns when PAC is unavailable and the check is best effort' {
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'pac' }
        $result = Invoke-AlmManagedIdentityFederatedCredentialCheck `
            -ComponentType PluginPackage `
            -ComponentId 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' `
            -EnvironmentUrl 'https://org.crm.dynamics.com' `
            -CheckMode warn
        $result | Should -BeFalse
    }

    It 'fails when PAC is unavailable and the check is required' {
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'pac' }
        {
            Invoke-AlmManagedIdentityFederatedCredentialCheck `
                -ComponentType PluginPackage `
                -ComponentId 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' `
                -EnvironmentUrl 'https://org.crm.dynamics.com' `
                -CheckMode error
        } | Should -Throw '*could not be verified*'
    }

    It 'clears a best-effort PAC failure exit code' {
        function global:Invoke-AlmManagedIdentityFakePac {
            $global:LASTEXITCODE = 1
            Write-Output 'Error: Insufficient privileges to complete the operation.'
        }
        try {
            Mock Get-Command {
                [pscustomobject]@{ Source = 'Invoke-AlmManagedIdentityFakePac' }
            } -ParameterFilter { $Name -eq 'pac' }
            $result = Invoke-AlmManagedIdentityFederatedCredentialCheck `
                -ComponentType PluginAssembly `
                -ComponentId 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' `
                -EnvironmentUrl 'https://org.crm.dynamics.com' `
                -CheckMode warn
            $result | Should -BeFalse
            $global:LASTEXITCODE | Should -Be 0
        }
        finally {
            Remove-Item Function:\Invoke-AlmManagedIdentityFakePac -ErrorAction SilentlyContinue
            $global:LASTEXITCODE = 0
        }
    }
}

Describe 'Managed identity deployment verification' {
    BeforeEach {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    name             = 'contoso-keyvault'
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    identitytype     = 0
                    version          = 2
                    ismanaged        = $true
                }
            }
            if ($TableName -eq 'pluginpackage') {
                return [pscustomobject]@{
                    pluginpackageid  = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
                    uniquename       = 'contoso_Contoso.Plugins'
                    managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    ismanaged        = $true
                }
            }
            return @()
        }

        $entry = [pscustomobject]@{
            Name                     = 'contoso-keyvault'
            ComponentType            = 'PluginPackage'
            ComponentName            = 'contoso_Contoso.Plugins'
            FederatedCredentialCheck = 'off'
        }
        $script:state = [pscustomobject]@{
            ArtifactsPath = $TestDrive
            Manifest      = @{}
            Solutions     = @([pscustomobject]@{
                    Name    = 'ContosoPlugins'
                    File    = 'package.zip'
                    Entries = @([pscustomobject]@{
                            Entry         = $entry
                            ApplicationId = [guid]'33333333-3333-3333-3333-333333333333'
                            TenantId      = [guid]'44444444-4444-4444-4444-444444444444'
                            Version       = $null
                        })
                })
        }
    }

    It 'accepts a matching managed record and binding' {
        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Not -Throw
    }

    It 'rejects an application ID mismatch' {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    applicationid    = [guid]'99999999-9999-9999-9999-999999999999'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    identitytype     = 0
                    version          = 2
                    ismanaged        = $true
                }
            }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $true }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Throw '*applicationid*'
    }

    It 'skips FIC reporting when the manifest has no certificate metadata' {
        $script:state.Solutions[0].Entries[0].Entry.FederatedCredentialCheck = 'warn'
        $script:state.Manifest = @{
            'ContosoPlugins|contoso-keyvault' = @{ certificateType = $null }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Not -Throw
    }

    It 'skips FIC reporting for legacy version 1 records' {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    identitytype     = 0
                    version          = 1
                    ismanaged        = $true
                }
            }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $true }
        }
        $script:state.Solutions[0].Entries[0].Entry.FederatedCredentialCheck = 'warn'
        $script:state.Manifest = @{
            'ContosoPlugins|contoso-keyvault' = @{ certificateType = 'TrustedIssuer'; issuerHash = 'issuer'; subjectHash = 'subject' }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Not -Throw
    }

    It 'fails when FIC verification is required but certificate metadata is missing' {
        $script:state.Solutions[0].Entries[0].Entry.FederatedCredentialCheck = 'error'
        $script:state.Manifest = @{}
        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Throw '*no certificate metadata*'
    }

    It 'rejects a missing component binding' {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    identitytype     = 0
                    version          = 2
                    ismanaged        = $true
                }
            }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'00000000-0000-0000-0000-000000000000'; ismanaged = $true }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Throw '*not bound*'
    }

    It 'rejects an inactive record' {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 1
                    identitytype     = 0
                    version          = 2
                    ismanaged        = $true
                }
            }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $true }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Throw '*inactive*'
    }

    It 'rejects an unmanaged record in a managed deployment' {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    identitytype     = 0
                    version          = 2
                    ismanaged        = $false
                }
            }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $true }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Throw '*not managed*'
    }

    It 'allows an unmanaged record for an unmanaged deployment' {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    identitytype     = 0
                    version          = 2
                    ismanaged        = $false
                }
            }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $false }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state -UseUnmanagedSolutions } | Should -Not -Throw
    }

    It 'rejects an unmanaged component in a managed deployment' {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    identitytype     = 0
                    version          = 2
                    ismanaged        = $true
                }
            }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $false }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Throw '*component*not managed*'
    }

    It 'rejects a record with no identitytype after import' {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    version          = 2
                    ismanaged        = $true
                }
            }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $true }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Throw '*identitytype*'
    }

    It 'rejects an unrecognized identitytype after import' {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    identitytype     = 'FutureIdentityType'
                    version          = 2
                    ismanaged        = $true
                }
            }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $true }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Throw '*identitytype*'
    }

    It 'rejects an imported record with no resolvable ID' {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    identitytype     = 0
                    version          = 2
                    ismanaged        = $true
                }
            }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $true }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Throw '*no resolvable record ID*'
    }

    It 'rejects an unmanaged discovered component in a managed deployment' {
        $script:state.Solutions[0].Entries[0].Entry.ComponentType = ''
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    identitytype     = 0
                    version          = 2
                    ismanaged        = $true
                }
            }
            if ($TableName -eq 'pluginassembly') { return @() }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $false }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Throw '*component that is not managed*'
    }

    It 'allows unmanaged layers for a per-solution unmanaged deployment' {
        $script:state.Solutions[0] | Add-Member -NotePropertyName DeployUnmanaged -NotePropertyValue $true -Force
        Mock Get-DataverseRecord {
            if ($TableName -eq 'managedidentity') {
                return [pscustomobject]@{
                    Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                    applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                    tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                    credentialsource = 2
                    subjectscope     = 1
                    statecode        = 0
                    identitytype     = 0
                    version          = 2
                    ismanaged        = $false
                }
            }
            return [pscustomobject]@{ pluginpackageid = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $false }
        }

        { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Not -Throw
    }

    It 'fails a required FIC check when its inputs are unavailable' {
        $savedEnvironmentId = $env:ALM_DATAVERSE_ENVIRONMENT_ID
        $savedDataverseUrl = $env:DATAVERSE_URL
        try {
            $env:ALM_DATAVERSE_ENVIRONMENT_ID = '55555555-5555-5555-5555-555555555555'
            $env:DATAVERSE_URL = ''
            $script:state.Solutions[0].Entries[0].Entry.FederatedCredentialCheck = 'error'
            $script:state.Manifest = @{
                'ContosoPlugins|contoso-keyvault' = @{
                    certificateType = 'TrustedIssuer'
                    issuerHash      = 'issuer'
                    subjectHash     = 'subject'
                }
            }
            Mock Get-DataverseRecord {
                if ($TableName -eq 'managedidentity') {
                    return [pscustomobject]@{
                        Id               = '9d01f8c0-84c3-4d48-b430-ed8c6e64647e'
                        applicationid    = [guid]'33333333-3333-3333-3333-333333333333'
                        tenantid         = [guid]'44444444-4444-4444-4444-444444444444'
                        credentialsource = 2
                        subjectscope     = 1
                        statecode        = 0
                        identitytype     = 0
                        version          = 2
                        ismanaged        = $true
                    }
                }
                return [pscustomobject]@{ uniquename = 'contoso_Contoso.Plugins'; managedidentityid = [guid]'9d01f8c0-84c3-4d48-b430-ed8c6e64647e'; ismanaged = $true }
            }

            { Assert-AlmManagedIdentityDeployment -State $script:state } | Should -Throw '*cannot verify*DATAVERSE_URL*'
        }
        finally {
            $env:ALM_DATAVERSE_ENVIRONMENT_ID = $savedEnvironmentId
            $env:DATAVERSE_URL = $savedDataverseUrl
        }
    }
}
