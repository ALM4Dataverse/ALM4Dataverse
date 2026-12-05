BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/shared.ps1')
}

Describe 'Shared environment analysis helpers' {
    It 'reads fields from dictionaries, Dataverse attributes, and object properties' {
        $dictionaryField = Get-AnalysisRecordField -Record @{ displayname = 'Dictionary name' } -Name 'displayname'
        $attributeField = Get-AnalysisRecordField -Record ([pscustomobject]@{ Attributes = @{ displayname = 'Attribute name' } }) -Name 'displayname'
        $propertyField = Get-AnalysisRecordField -Record ([pscustomobject]@{ DisplayName = 'Property name' }) -Name 'displayname'
        $missingField = Get-AnalysisRecordField -Record ([pscustomobject]@{ Name = 'Other' }) -Name 'displayname'

        $dictionaryField.Found | Should -BeTrue
        $dictionaryField.Value | Should -Be 'Dictionary name'
        $attributeField.Value | Should -Be 'Attribute name'
        $propertyField.Value | Should -Be 'Property name'
        $missingField.Found | Should -BeFalse
        $missingField.Value | Should -BeNullOrEmpty
    }

    It 'lists field names from dictionaries, Dataverse attributes, and object properties' {
        $dictionaryNames = @(Get-AnalysisRecordFieldName -Record @{ First = 1; Second = 2 })
        $attributeNames = @(Get-AnalysisRecordFieldName -Record ([pscustomobject]@{
                    Attributes = @{ First = 1; Second = 2 }
                    Id = 'record-id'
                }))
        $propertyNames = @(Get-AnalysisRecordFieldName -Record ([pscustomobject]@{ DisplayName = 'Name'; Count = 2 }))

        $dictionaryNames | Should -Contain 'First'
        $dictionaryNames | Should -Contain 'Second'
        $attributeNames | Should -Contain 'First'
        $attributeNames | Should -Contain 'Id'
        $propertyNames | Should -Contain 'DisplayName'
        $propertyNames | Should -Contain 'Count'
    }

    It 'finds object values without depending on property-name casing' {
        $dictionaryValue = Get-AnalysisObjectValue -InputObject @{ DisplayName = 'Dictionary name' } -Name 'displayname'
        $propertyValue = Get-AnalysisObjectValue -InputObject ([pscustomobject]@{ DisplayName = 'Property name' }) -Name 'displayname'
        $nullValue = Get-AnalysisObjectValue -InputObject $null -Name 'displayname'
        $missingValue = Get-AnalysisObjectValue -InputObject @{ Name = 'Other' } -Name 'displayname'

        $dictionaryValue.Value | Should -Be 'Dictionary name'
        $propertyValue.Value | Should -Be 'Property name'
        $nullValue.Found | Should -BeFalse
        $missingValue.Found | Should -BeFalse
    }

    It 'creates Dataverse record links only for valid HTTPS targets and record IDs' {
        $recordId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'

        Get-AnalysisDataverseRecordUrl -EnvironmentUrl 'https://example.crm.dynamics.com' -TableName 'contoso_setting' -RecordId $recordId |
            Should -Be "https://example.crm.dynamics.com/main.aspx?pagetype=entityrecord&etn=contoso_setting&id=$recordId"
        Get-AnalysisDataverseRecordUrl -EnvironmentUrl '' -TableName 'contoso_setting' -RecordId $recordId | Should -BeNullOrEmpty
        Get-AnalysisDataverseRecordUrl -EnvironmentUrl 'https://example.crm.dynamics.com' -TableName 'bad table' -RecordId $recordId | Should -BeNullOrEmpty
        Get-AnalysisDataverseRecordUrl -EnvironmentUrl 'https://example.crm.dynamics.com' -TableName 'contoso_setting' -RecordId 'not-a-guid' | Should -BeNullOrEmpty
        { Get-AnalysisDataverseRecordUrl -EnvironmentUrl 'http://example.crm.dynamics.com' -TableName 'contoso_setting' -RecordId $recordId } |
            Should -Throw '*valid HTTPS Dataverse URL*'
    }

    It 'serializes comparable values consistently' {
        $value = [ordered]@{ Name = 'setting'; Values = @(1, 2) }

        ConvertTo-AnalysisComparableValue -Value $value | Should -Be '{"Name":"setting","Values":[1,2]}'
    }

    It 'hashes relative content paths and excludes Power Pages deployment metadata' {
        $contentPath = Join-Path $TestDrive 'site-content'
        New-Item -ItemType Directory -Path (Join-Path $contentPath '.git') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $contentPath 'deployment-profiles') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $contentPath '.portalconfig') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $contentPath 'index.html') -Value 'site content'
        Set-Content -LiteralPath (Join-Path $contentPath '.git/config') -Value 'git metadata'
        Set-Content -LiteralPath (Join-Path $contentPath 'deployment-profiles/dev.deployment-profile') -Value 'deployment profile'
        Set-Content -LiteralPath (Join-Path $contentPath '.portalconfig/manifest.yml') -Value 'portal manifest'
        Set-Content -LiteralPath (Join-Path $contentPath '.portalconfig/site-manifest.yml') -Value 'site manifest'
        Set-Content -LiteralPath (Join-Path $contentPath '.portalconfig/custom.yml') -Value 'site configuration'

        $hashes = Get-AnalysisDirectoryHashMap -Path $contentPath -ClassicPowerPagesContent

        $hashes.Keys | Should -Contain 'index.html'
        $hashes.Keys | Should -Contain '.portalconfig/custom.yml'
        $hashes.Keys | Should -Not -Contain '.git/config'
        $hashes.Keys | Should -Not -Contain 'deployment-profiles/dev.deployment-profile'
        $hashes.Keys | Should -Not -Contain '.portalconfig/manifest.yml'
        $hashes.Keys | Should -Not -Contain '.portalconfig/site-manifest.yml'
        $hashes['index.html'] | Should -Match '^[A-F0-9]{64}$'
    }

    It 'rejects a missing content directory and linked files' {
        $missingPath = Join-Path $TestDrive 'missing-content'
        { Get-AnalysisDirectoryHashMap -Path $missingPath } | Should -Throw '*Content directory was not found*'

        $contentPath = Join-Path $TestDrive 'linked-content'
        New-Item -ItemType Directory -Path $contentPath -Force | Out-Null
        $linkedFile = [pscustomobject]@{
            Attributes = [System.IO.FileAttributes]::ReparsePoint
            FullName = Join-Path $contentPath 'linked-file'
        }
        Mock Get-ChildItem { @($linkedFile) } -ParameterFilter { $LiteralPath -eq $contentPath }

        { Get-AnalysisDirectoryHashMap -Path $contentPath } | Should -Throw '*linked or reparse file*'
    }
}
