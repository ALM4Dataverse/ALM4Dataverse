[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixtures create isolated temporary artifacts under Pester TestDrive.')]
param()

BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/deployment-assurance.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/deployment-preflight.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/deployment-verification.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/cmr-apps.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/report/common.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/preflight.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/environment-analysis/report/preflight-impact.ps1')

    function Get-DataverseConnection {
        param([switch]$GetDefault)
        $null = $GetDefault
        return [pscustomobject]@{ IsReady = $true }
    }
    function Get-DataverseWhoAmI { return [pscustomobject]@{ OrganizationId = 'org-id' } }
    function Get-DataverseRecord {
        param($TableName, $FilterValues, $Links, $Columns, $Connection)
        $null = @($TableName, $FilterValues, $Links, $Columns, $Connection)
        return @()
    }
    function Get-BapApiAccessToken { return 'bap-token' }
    function Resolve-PowerPlatformEnvironmentId {
        param($OrganizationId, $AccessToken, $DataverseUrl)
        $null = @($OrganizationId, $AccessToken, $DataverseUrl)
        return 'environment-id'
    }

    function New-TestZipSolution {
        param([Parameter(Mandatory)][string]$Path, [string]$Version = '1.0.0.0', [hashtable]$Entries = @{})
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
        $zip = [System.IO.Compression.ZipFile]::Open($Path, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entry = $zip.CreateEntry('solution.xml')
            $writer = [System.IO.StreamWriter]::new($entry.Open())
            try {
                $writer.Write("<ImportExportXml><SolutionManifest><Version>$Version</Version></SolutionManifest></ImportExportXml>")
            }
            finally { $writer.Dispose() }
            foreach ($name in $Entries.Keys) {
                $entry = $zip.CreateEntry([string]$name)
                $writer = [System.IO.StreamWriter]::new($entry.Open())
                try { $writer.Write([string]$Entries[$name]) } finally { $writer.Dispose() }
            }
        }
        finally { $zip.Dispose() }
    }
}

Describe 'Deployment assurance configuration and receipts' {
    It 'uses safe defaults and validates malformed assurance settings' {
        $defaults = Get-AlmDeploymentAssuranceConfiguration -Config @{}
        $defaults.Preflight | Should -BeFalse
        $defaults.Verification | Should -BeFalse
        @($defaults.BackupEnvironments).Count | Should -Be 0

        $configured = Get-AlmDeploymentAssuranceConfiguration -Config @{
            branches = @{ main = @{ deploymentEnvironments = @('TEST', 'PROD') } }
            deploymentAssurance = @{ preflight = $false; verification = $false; backup = @{ environments = @('PROD') } }
        }
        $configured.Preflight | Should -BeFalse
        $configured.Verification | Should -BeFalse
        Test-AlmDeploymentAssuranceBackupEnabled -Configuration $configured -EnvironmentName 'prod' | Should -BeTrue
        Test-AlmDeploymentAssuranceBackupEnabled -Configuration $configured -EnvironmentName 'TEST' | Should -BeFalse
        Test-AlmDeploymentAssuranceBackupEnabled -Configuration $configured -EnvironmentName '' | Should -BeFalse

        { Get-AlmDeploymentAssuranceConfiguration -Config @{ deploymentAssurance = 'bad' } } | Should -Throw '*hashtable*'
        { Get-AlmDeploymentAssuranceConfiguration -Config @{ deploymentAssurance = @{ preflight = 'yes' } } } | Should -Throw '*preflight*'
        { Get-AlmDeploymentAssuranceConfiguration -Config @{ deploymentAssurance = @{ verification = 1 } } } | Should -Throw '*verification*'
        { Get-AlmDeploymentAssuranceConfiguration -Config @{ deploymentAssurance = @{ backup = @{ environments = 'PROD' } } } } | Should -Throw '*array*'
        { Get-AlmDeploymentAssuranceConfiguration -Config @{ deploymentAssurance = @{ backup = @{ environments = @('PROD', 'prod') } } } } | Should -Throw '*duplicate*'
        { Get-AlmDeploymentAssuranceConfiguration -Config @{ deploymentAssurance = @{ backup = @{ environments = @('') } } } } | Should -Throw '*non-empty*'
        { Get-AlmDeploymentAssuranceConfiguration -Config @{ branches = @{ main = @{ deploymentEnvironments = @('TEST') } }; deploymentAssurance = @{ backup = @{ environments = @('PROD') } } } } | Should -Throw '*not a configured*'
    }

    It 'creates and formats findings, asserts blockers and redacts secrets' {
        $pass = New-AlmDeploymentFinding -Id 'x' -Category 'Cat' -Status 'Passed' -Message 'fine'
        (Get-AlmDeploymentFindingLine -Finding $pass) | Should -Be '[Passed] x: fine'
        $blocked = New-AlmDeploymentFinding -Id 'b' -Category 'Cat' -Status 'Blocked' -Message 'broken' -Remediation 'fix it' -TargetUrl 'https://example.invalid/target'
        (Get-AlmDeploymentFindingLine -Finding $blocked) | Should -Match 'Remediation: fix it'
        { Assert-AlmDeploymentFinding -Findings @($pass) -Phase 'Preflight' } | Should -Not -Throw
        { Assert-AlmDeploymentFinding -Findings @($blocked) -Phase 'Preflight' -EnvironmentName 'TEST' -ReceiptPath 'receipt.json' } | Should -Throw '*no changes were applied*broken*receipt.json*'
        { Assert-AlmDeploymentFinding -Findings @($blocked) -Phase 'Verification' -EnvironmentName 'TEST' } | Should -Throw '*changes were applied*verification failed*'
        { Assert-AlmDeploymentFinding -Findings @($blocked) -Phase 'Backup' } | Should -Throw '*Backup*'

        $safe = ConvertTo-AlmDeploymentSafeText -Text 'Bearer abc123 user@example.com 11111111-2222-3333-4444-555555555555 secret=tokenvalue my-secret' -Secrets @('my-secret')
        $safe | Should -Not -Match 'abc123|user@example.com|11111111|tokenvalue|my-secret'
        $safe | Should -Match '\[REDACTED\]|<GUID>|<EMAIL>'
    }

    It 'writes a receipt with build identity, stages and markdown summary' {
        $artifacts = Join-Path $TestDrive 'receipt-artifacts'
        New-Item -ItemType Directory -Path $artifacts -Force | Out-Null
        @{ provider = 'github'; runId = '42'; runNumber = '7'; version = '1.0.7-main'; tag = 'v1.0.7-main'; branch = 'main'; sourceCommit = ('a' * 40) } |
            ConvertTo-Json | Set-Content -LiteralPath (Join-Path $artifacts 'build-version.json')
        $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $artifacts -Config @{} -Operation 'DEPLOY' -EnvironmentName 'TEST' -DataverseUrl 'https://example.crm.dynamics.com'
        $context.BuildIdentity.Version | Should -Be '1.0.7-main'
        Set-AlmDeploymentStage -Context $context -Name 'Mutate target' -Status 'Running'
        Set-AlmDeploymentStage -Context $context -Name 'Mutate target' -Status 'Succeeded'
        $context.Preflight = [ordered]@{ Status = 'Passed'; Findings = @((New-AlmDeploymentFinding -Id 'p' -Category 'Preflight' -Status 'Passed' -Message 'ok')) }
        $context.Verification = [ordered]@{ Status = 'Failed'; Findings = @((New-AlmDeploymentFinding -Id 'v' -Category 'Verification' -Status 'Blocked' -Message 'bad' -Remediation 'fix')); Hooks = @() }
        $context.Backup = [ordered]@{ Status = 'Succeeded'; Reference = 'backup-1'; CreatedAt = 'now'; BackupUrl = 'https://example.invalid/restore'; Findings = @() }
        $context.Outcome = 'verification_failed'
        $context.ChangesApplied = $true
        $context.ErrorMessage = 'Changes were applied but verification failed for user@example.com'

        $path = Write-AlmDeploymentReceipt -Context $context
        Test-Path -LiteralPath $path | Should -BeTrue
        $receipt = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        $receipt.outcome | Should -Be 'verification_failed'
        $receipt.changesApplied | Should -BeTrue
        $receipt.stages.Count | Should -Be 1
        $receipt.errorMessage | Should -Not -Match 'user@example.com'
        $markdown = Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($path, '.md')) -Raw
        $markdownLines = @($markdown -split '\r?\n')
        $markdownLines | Should -Contain '# Deployment verification_failed - TEST'
        $markdownLines | Should -Contain '## preflight'
        $markdown | Should -Match '\[Blocked\] v: bad'
        $markdown | Should -Match 'backup-1'

        $emptyContext = New-AlmDeploymentAssuranceContext -ArtifactsPath $artifacts -Config @{} -EnvironmentName '' -DataverseUrl ''
        $emptyContext.TargetEnvironment.Name | Should -Be ''
        $summary = Get-AlmDeploymentMarkdownSummary -Receipt ([ordered]@{ outcome = 'succeeded'; operation = 'DEPLOY'; deploymentId = 'id'; changesApplied = $false; targetEnvironment = @{ Name = '' }; buildIdentity = @{}; errorMessage = '' })
        ($summary -join "`n") | Should -Match '\(not specified\)'
        { New-AlmDeploymentAssuranceContext -ArtifactsPath $artifacts -Config @{} -Operation 'INVALID' } | Should -Throw '*invalid*'
    }

    It 'reads fallback build identity from environment variables when metadata is absent' {
        $artifacts = Join-Path $TestDrive 'identity-fallback'
        New-Item -ItemType Directory -Path $artifacts -Force | Out-Null
        $saved = @{}
        foreach ($name in @('GITHUB_ACTIONS', 'GITHUB_RUN_ID', 'GITHUB_RUN_NUMBER', 'GITHUB_REF_NAME', 'GITHUB_SHA')) {
            $saved[$name] = [Environment]::GetEnvironmentVariable($name)
        }
        try {
            $env:GITHUB_ACTIONS = 'true'; $env:GITHUB_RUN_ID = '9'; $env:GITHUB_RUN_NUMBER = '3'; $env:GITHUB_REF_NAME = 'main'; $env:GITHUB_SHA = 'abc'
            $identity = Get-AlmDeploymentBuildIdentity -ArtifactsPath $artifacts
            $identity.Provider | Should -Be 'github'
            $identity.RunId | Should -Be '9'
            $identity.Branch | Should -Be 'main'
        }
        finally {
            foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
        }
        $bad = Join-Path $TestDrive 'bad-identity'
        New-Item -ItemType Directory -Path $bad -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $bad 'build-version.json') -Value '{bad'
        { Get-AlmDeploymentBuildIdentity -ArtifactsPath $bad } | Should -Throw '*invalid JSON*'
    }
}

Describe 'Deployment backup checkpoints' {
    It 'skips backup when not applicable or configured and blocks missing ids' {
        $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config @{} -Operation 'IMPORT' -EnvironmentName 'TEST'
        (Invoke-AlmDeploymentBackup -Context $context -Config @{}).Status | Should -Be 'Skipped'

        $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config @{} -Operation 'DEPLOY' -EnvironmentName 'TEST'
        (Invoke-AlmDeploymentBackup -Context $context -Config @{}).Status | Should -Be 'Skipped'

        $config = @{ deploymentAssurance = @{ backup = @{ environments = @('TEST') } } }
        $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $config -Operation 'DEPLOY' -EnvironmentName ''
        (Invoke-AlmDeploymentBackup -Context $context -Config $config).Status | Should -Be 'Blocked'

        $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $config -Operation 'DEPLOY' -EnvironmentName 'TEST' -DataverseUrl ''
        $savedId = $env:POWER_PLATFORM_ENVIRONMENT_ID
        try {
            $env:POWER_PLATFORM_ENVIRONMENT_ID = ''
            $blocked = Invoke-AlmDeploymentBackup -Context $context -Config $config
            $blocked.Status | Should -Be 'Blocked'
        }
        finally { $env:POWER_PLATFORM_ENVIRONMENT_ID = $savedId }
    }

    It 'creates a backup through the admin API, handles api failures and supports SkipApi' {
        $config = @{ deploymentAssurance = @{ backup = @{ environments = @('TEST') } } }
        $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $config -Operation 'DEPLOY' -EnvironmentName 'TEST' -DataverseUrl 'https://example.crm.dynamics.com'
        $skip = Invoke-AlmDeploymentBackup -Context $context -Config $config -SkipApi
        $skip.Status | Should -Be 'Succeeded'

        Mock Get-DataverseWhoAmI { [pscustomobject]@{ OrganizationId = 'org-id' } }
        Mock Get-PowerPlatformApiAccessToken { 'pp-token' }
        Mock Resolve-PowerPlatformEnvironmentId { 'env-guid' }
        Mock Invoke-RestMethod { [pscustomobject]@{ id = 'checkpoint-1' } }
        $created = Invoke-AlmDeploymentBackup -Context $context -Config $config
        $created.Status | Should -Be 'Succeeded'
        $created.Reference | Should -Be 'checkpoint-1'
        $created.BackupUrl | Should -Be 'https://api.powerplatform.com/environmentmanagement/environments/env-guid/backups/checkpoint-1'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://api.powerplatform.com/environmentmanagement/environments/env-guid/backups?api-version=2024-10-01' -and $Headers.Authorization -eq 'Bearer pp-token' }

        Mock Invoke-RestMethod { throw 'Forbidden: insufficient permission' }
        $failed = Invoke-AlmDeploymentBackup -Context $context -Config $config
        $failed.Status | Should -Be 'Blocked'
        $failed.Finding.Message | Should -Match 'Could not create the backup'

        Mock Invoke-RestMethod { [pscustomobject]@{} }
        $fallback = Invoke-AlmDeploymentBackup -Context $context -Config $config
        $fallback.Status | Should -Be 'Succeeded'
        $fallback.Reference | Should -Match '^backup-'
    }
}

Describe 'Deployment preflight and verification' {
    It 'reads connection references and environment variables and fails malformed inputs even when preflight disabled' {
        $savedConnectionRefs = [Environment]::GetEnvironmentVariable('DATAVERSE_CONNECTION_REFS')
        $savedEnvironmentVariable = [Environment]::GetEnvironmentVariable('DataverseEnvVar_PreflightTest')
        try {
            Remove-Item -LiteralPath 'Env:\DATAVERSE_CONNECTION_REFS' -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath 'Env:\DataverseEnvVar_PreflightTest' -ErrorAction SilentlyContinue
            $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config @{ deploymentAssurance = @{ preflight = $false } } -Operation 'DEPLOY' -EnvironmentName 'TEST'
            $result = Invoke-AlmDeploymentPreflight -Context $context -Config @{ deploymentAssurance = @{ preflight = $false } } -ArtifactsPath $TestDrive -Solutions @()
            $context.Preflight.Status | Should -Be 'Skipped'
            $result.ConnectionReferences | Should -BeOfType [hashtable]
            $result.EnvironmentVariables | Should -BeOfType [hashtable]
            (Get-AlmDeploymentPreflightConnectionReference).Count | Should -Be 0

            $env:DATAVERSE_CONNECTION_REFS = '{bad'
            { Invoke-AlmDeploymentPreflight -Context $context -Config @{ deploymentAssurance = @{ preflight = $false } } -ArtifactsPath $TestDrive -Solutions @() } | Should -Throw '*not valid JSON*'
        }
        finally {
            if ($null -eq $savedConnectionRefs) { Remove-Item -LiteralPath 'Env:\DATAVERSE_CONNECTION_REFS' -ErrorAction SilentlyContinue } else { $env:DATAVERSE_CONNECTION_REFS = $savedConnectionRefs }
            if ($null -eq $savedEnvironmentVariable) { Remove-Item -LiteralPath 'Env:\DataverseEnvVar_PreflightTest' -ErrorAction SilentlyContinue } else { $env:DataverseEnvVar_PreflightTest = $savedEnvironmentVariable }
        }
    }

    It 'does not block absent target runtime records and blocks multiple service-account matches' {
        $savedUpn = $env:DATAVERSESERVICEACCOUNTUPN
        $savedConnectionRefs = [Environment]::GetEnvironmentVariable('DATAVERSE_CONNECTION_REFS')
        $savedEnvironmentVariable = [Environment]::GetEnvironmentVariable('DataverseEnvVar_PreflightTest')
        $env:DATAVERSESERVICEACCOUNTUPN = 'svc@example.com'
        try {
            $env:DATAVERSE_CONNECTION_REFS = '{"ref":"connection-id"}'
            $env:DataverseEnvVar_PreflightTest = 'value'
            Mock Get-DataverseRecord {
                if ($TableName -eq 'systemuser') { return @(@{ fullname = 'Service'; Id = 'user-1' }) }
                if ($TableName -eq 'solution') { return @(@{ uniquename = 'Example'; version = '1.0.0.0' }) }
                return @()
            }
            $config = @{ deploymentAssurance = @{ preflight = $true }; solutions = @(@{ name = 'Example' }) }
            $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $config -Operation 'DEPLOY' -EnvironmentName 'TEST'
            $result = Invoke-AlmDeploymentPreflight -Context $context -Config $config -ArtifactsPath $TestDrive -Solutions @(@{ Name = 'Example'; File = 'x.zip'; ServiceAccountUpnConfigKey = 'DataverseServiceAccountUpn' })
            @($result.Findings | Where-Object Status -eq 'Blocked').Count | Should -Be 0
            ($result.Findings | Where-Object Id -eq 'preflight.connectionReferenceTargets').Status | Should -Be 'Unassessable'
            ($result.Findings | Where-Object Id -eq 'preflight.environmentVariableTargets').Status | Should -Be 'Unassessable'

            Mock Get-DataverseRecord {
                if ($TableName -eq 'systemuser') { return @(@{ fullname = 'One'; Id = 'user-1' }, @{ fullname = 'Two'; Id = 'user-2' }) }
                if ($TableName -eq 'solution') { return @(@{ uniquename = 'Example'; version = '1.0.0.0' }) }
                return @()
            }
            $ambiguous = Invoke-AlmDeploymentPreflight -Context $context -Config $config -ArtifactsPath $TestDrive -Solutions @(@{ Name = 'Example'; File = 'x.zip'; ServiceAccountUpnConfigKey = 'DataverseServiceAccountUpn' })
            $serviceAccountFinding = $ambiguous.Findings | Where-Object Id -eq 'preflight.serviceAccount.Example'
            $serviceAccountFinding.Status | Should -Be 'Blocked'
            $serviceAccountFinding.Message | Should -Not -Match 'svc@example\.com'
        }
        finally {
            $env:DATAVERSESERVICEACCOUNTUPN = $savedUpn
            if ($null -eq $savedConnectionRefs) { Remove-Item -LiteralPath 'Env:\DATAVERSE_CONNECTION_REFS' -ErrorAction SilentlyContinue } else { $env:DATAVERSE_CONNECTION_REFS = $savedConnectionRefs }
            if ($null -eq $savedEnvironmentVariable) { Remove-Item -LiteralPath 'Env:\DataverseEnvVar_PreflightTest' -ErrorAction SilentlyContinue } else { $env:DataverseEnvVar_PreflightTest = $savedEnvironmentVariable }
        }
    }

    It 'passes preflight with mocked target records and resolves the service account' {
        $savedUpn = $env:DATAVERSESERVICEACCOUNTUPN
        $env:DATAVERSESERVICEACCOUNTUPN = 'svc@example.com'
        try {
            Mock Get-DataverseRecord {
                if ($TableName -eq 'systemuser') { return @{ fullname = 'Service'; Id = 'user-1' } }
                if ($TableName -eq 'solution') { return @(@{ uniquename = 'Example'; version = '1.0.0.0'; solutionid = 's1' }) }
                return @()
            }
            $config = @{ deploymentAssurance = @{ preflight = $true }; solutions = @(@{ name = 'Example' }); d365Apps = @(@{ uniqueName = 'App' }) }
            $package = Join-Path $TestDrive 'Example_managed.zip'
            New-TestZipSolution -Path $package
            $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $config -Operation 'DEPLOY' -EnvironmentName 'TEST'
            $result = Invoke-AlmDeploymentPreflight -Context $context -Config $config -ArtifactsPath $TestDrive -Solutions @(@{ Name = 'Example'; File = $package; ServiceAccountUpnConfigKey = 'DataverseServiceAccountUpn' })
            @($result.Findings | Where-Object Status -eq 'Blocked').Count | Should -Be 0
            $result.ServiceAccountUsers['Example'].Id | Should -Be 'user-1'
            $result.InstalledSolutions['Example'].version | Should -Be '1.0.0.0'
            $context.Preflight.Status | Should -Be 'Passed'
        }
        finally { $env:DATAVERSESERVICEACCOUNTUPN = $savedUpn }
    }

    It 'blocks missing service account and target records without exposing the UPN' {
        $savedUpn = $env:DATAVERSESERVICEACCOUNTUPN
        $env:DATAVERSESERVICEACCOUNTUPN = 'svc@example.com'
        try {
            Mock Get-DataverseRecord {
                if ($TableName -eq 'systemuser') { return $null }
                if ($TableName -eq 'solution') { return @(@{ uniquename = 'Example'; version = '1.0.0.0'; solutionid = 's1' }) }
                return @()
            }
            $config = @{ deploymentAssurance = @{ preflight = $true }; solutions = @(@{ name = 'Example' }); requiresDataverse = $true }
            $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $config -Operation 'DEPLOY' -EnvironmentName 'TEST'
            $result = Invoke-AlmDeploymentPreflight -Context $context -Config $config -ArtifactsPath $TestDrive -Solutions @(@{ Name = 'Example'; File = 'x.zip'; ServiceAccountUpnConfigKey = 'DataverseServiceAccountUpn' })
            $blocked = @($result.Findings | Where-Object Status -eq 'Blocked')
            $blocked.Count | Should -BeGreaterThan 0
            ($blocked | Where-Object Id -like 'preflight.serviceAccount.*').Message | Should -Not -Match 'svc@example\.com'
            ($result.Findings | Where-Object Id -eq 'preflight.solutionState').Status | Should -Be 'Passed'
            $context.Preflight.Status | Should -Be 'Blocked'
        }
        finally { $env:DATAVERSESERVICEACCOUNTUPN = $savedUpn }

        $context2 = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config @{ deploymentAssurance = @{ preflight = $true } } -Operation 'DEPLOY' -EnvironmentName 'TEST'
        Mock Get-DataverseRecord { if ($TableName -eq 'systemuser') { return $null }; return @() }
        Mock Get-DataverseConnection { return $null }
        $blocked = Invoke-AlmDeploymentPreflight -Context $context2 -Config @{ deploymentAssurance = @{ preflight = $true }; solutions = @(@{ name = 'Example' }) } -ArtifactsPath $TestDrive -Solutions @(@{ Name = 'Example'; ServiceAccountUpnConfigKey = 'MissingKey' })
        @($blocked.Findings | Where-Object Status -eq 'Blocked').Count | Should -BeGreaterThan 0
    }

    It 'checks solution versions, runtime values, processes and data in verification' {
        $savedUpn = $env:DATAVERSESERVICEACCOUNTUPN
        $env:DATAVERSESERVICEACCOUNTUPN = 'svc@example.com'
        try {
            $packageDir = Join-Path $TestDrive 'solutions'
            New-Item -ItemType Directory -Path $packageDir -Force | Out-Null
            $package = Join-Path $packageDir 'Example_managed.zip'
            New-TestZipSolution -Path $package -Version '1.0.0.0'
            Get-AlmSolutionPackageVersion -PackagePath $package | Should -Be '1.0.0.0'
            $badZip = Join-Path $TestDrive 'bad.zip'
            Set-Content -LiteralPath $badZip -Value 'not zip'
            { Get-AlmSolutionPackageVersion -PackagePath $badZip } | Should -Throw

            Mock Get-DataverseRecord {
                if ($TableName -eq 'solution') { return @(@{ uniquename = 'Example'; version = '1.0.0.0'; solutionid = 's1' }) }
                return @()
            }
            $solutionFindings = @(Get-AlmDeploymentVerificationSolutionCheck -Context @{} -Solutions @(@{ Name = 'Example'; File = $package }, @{ Name = 'Missing'; File = (Join-Path $TestDrive 'missing.zip') }))
            $solutionFindings | Where-Object Id -eq 'verification.solution.Example' | Select-Object -ExpandProperty Status | Should -Be 'Passed'
            $solutionFindings | Where-Object Id -eq 'verification.solution.Missing' | Select-Object -ExpandProperty Status | Should -Be 'Unassessable'

            Mock Get-DataverseRecord {
                if ($TableName -eq 'solution') { return @(@{ uniquename = 'Example'; version = '2.0.0.0' }) }
                if ($TableName -eq 'environmentvariabledefinition') { return @(@{ environmentvariabledefinitionid = 'd1'; schemaname = 'Var'; defaultvalue = 'old' }) }
                if ($TableName -eq 'environmentvariablevalue') { return @(@{ environmentvariabledefinitionid = 'd1'; schemaname = 'Var'; value = 'new' }) }
                if ($TableName -eq 'connectionreference') { return @(@{ connectionreferencelogicalname = 'ref'; connectionid = 'conn-1' }) }
                if ($TableName -eq 'workflow') { return @(@{ name = 'Flow'; workflowid = 'w1'; statecode = 1; ownerid = 'user-1' }) }
                return @()
            }
            $mismatch = @(Get-AlmDeploymentVerificationSolutionCheck -Context @{} -Solutions @(@{ Name = 'Example'; File = $package }))
            $mismatch | Where-Object Id -eq 'verification.solution.Example' | Select-Object -ExpandProperty Status | Should -Be 'Blocked'
            $runtimeFindings = @(Get-AlmDeploymentVerificationRuntimeValueCheck -ConnectionReferences @{ ref = 'conn-1' } -EnvironmentVariables @{ Var = 'new' })
            @($runtimeFindings | Where-Object Status -eq 'Passed').Count | Should -Be 2
            $runtimeBlocked = @(Get-AlmDeploymentVerificationRuntimeValueCheck -ConnectionReferences @{ ref = 'other' } -EnvironmentVariables @{ Var = 'different' })
            @($runtimeBlocked | Where-Object Status -eq 'Blocked').Count | Should -Be 2
            $processFindings = @(Get-AlmDeploymentVerificationProcessCheck -Solutions @(@{ Name = 'Example' }) -ServiceAccountUsers @{ Example = @{ Id = 'user-1' } })
            $processFindings[0].Status | Should -Be 'Passed'
            Should -Invoke Get-DataverseRecord -ParameterFilter { $TableName -eq 'workflow' -and $Links['workflow.solutionid'] -eq 'solution.solutionid' } -Times 1 -Exactly
            $processMissing = @(Get-AlmDeploymentVerificationProcessCheck -Solutions @(@{ Name = 'Example' }) -ServiceAccountUsers @{})
            $processMissing[0].Status | Should -Be 'Unassessable'

            $dataRoot = Join-Path $TestDrive 'data/items'
            New-Item -ItemType Directory -Path $dataRoot -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $dataRoot 'one.json') -Value '{"contoso_name":"A"}'
            $config = @{ data = @(@{ tableName = 'contoso_item'; path = 'data/items'; matchOn = @('contoso_name') }) }
            Mock Get-DataverseRecord { return @(@{ contoso_name = 'A' }) }
            $dataPass = @(Get-AlmDeploymentVerificationDataCheck -Config $config -ArtifactsPath $TestDrive)
            $dataPass[0].Status | Should -Be 'Passed'
            Mock Get-DataverseRecord { return @() }
            $dataFail = @(Get-AlmDeploymentVerificationDataCheck -Config $config -ArtifactsPath $TestDrive)
            $dataFail[0].Status | Should -Be 'Blocked'
            $missingData = @(Get-AlmDeploymentVerificationDataCheck -Config @{ data = @(@{ tableName = 'contoso_pending'; path = 'data/pending' }) } -ArtifactsPath $TestDrive)
            $missingData[0].Status | Should -Be 'Skipped'

            $hookDir = Join-Path $TestDrive 'verify-hooks'
            New-Item -ItemType Directory -Path $hookDir -Force | Out-Null
            $savedHookSecret = $env:ALM_TEST_HOOK_SECRET
            $env:ALM_TEST_HOOK_SECRET = 'arbitrary-secret-value'
            try {
                $passHook = Join-Path $hookDir 'pass.ps1'
                Set-Content -LiteralPath $passHook -Value 'param($Context); Write-Output "checked $($Context.TargetEnvironment.Name)"; Write-Output $env:ALM_TEST_HOOK_SECRET'
                $failHook = Join-Path $hookDir 'fail.ps1'
                Set-Content -LiteralPath $failHook -Value 'param($Context); throw "failed with $env:ALM_TEST_HOOK_SECRET at user@example.com"'
                Mock Get-DataverseConnection { [pscustomobject]@{ IsReady = $true } }
                $configHook = @{ deploymentAssurance = @{ verification = $true }; solutions = @(); hooks = @{ postDeployVerification = @($passHook, $failHook) } }
                $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $configHook -Operation 'DEPLOY' -EnvironmentName 'TEST'
                Mock Get-DataverseRecord { return @() }
                $findings = @(Invoke-AlmDeploymentVerification -Context $context -Config $configHook -ArtifactsPath $TestDrive -Solutions @() -ServiceAccountUsers @{} -ConnectionReferences @{} -EnvironmentVariables @{})
                @($findings | Where-Object Status -eq 'Blocked').Count | Should -BeGreaterThan 0
                $context.Verification.Hooks.Count | Should -Be 2
                $context.Verification.Status | Should -Be 'Failed'
                $hookOutput = $context.Verification.Hooks | ConvertTo-Json -Depth 10
                $hookOutput | Should -Not -Match 'arbitrary-secret-value'
                $hookOutput | Should -Not -Match 'user@example\.com'
                $hookOutput | Should -Match 'Review the deployment log'
                $findingText = @($findings | ForEach-Object { "$($_.Message) $($_.Remediation)" }) -join "`n"
                $findingText | Should -Not -Match 'arbitrary-secret-value'
                $findingText | Should -Not -Match 'user@example\.com'
            }
            finally {
                $env:ALM_TEST_HOOK_SECRET = $savedHookSecret
            }
            (Get-AlmDeploymentVerificationRuntimeValueCheck -ConnectionReferences @{ ref = 'x' } -EnvironmentVariables @{ Var = 'v' }) | Should -Not -BeNullOrEmpty
        }
        finally { $env:DATAVERSESERVICEACCOUNTUPN = $savedUpn }
    }

    It 'validates environment-variable overrides and requires required definitions before staging and after deployment' {
        $savedUpn = $env:DATAVERSESERVICEACCOUNTUPN
        $savedUrlValue = [Environment]::GetEnvironmentVariable('DataverseEnvVar_contoso_url', 'Process')
        $savedRequiredValue = [Environment]::GetEnvironmentVariable('DataverseEnvVar_contoso_required', 'Process')
        $env:DATAVERSESERVICEACCOUNTUPN = 'svc@example.com'
        try {
            $packageDir = Join-Path $TestDrive 'ev-solutions'
            New-Item -ItemType Directory -Path $packageDir -Force | Out-Null
            $package = Join-Path $packageDir 'Example_managed.zip'
            $config = '{"control":{"customerrormessage":"Enter the full site URL"},"validation":{"minlength":30,"maxlength":200,"regex":"^https://[a-z0-9-]+\\.sharepoint\\.com/sites/[^/]+/?$"}}'
            $definitionXml = @"
<environmentvariabledefinition schemaname="contoso_url">
  <displayname default="Site URL" />
  <hint default="https://contoso.sharepoint.com/sites/hr" />
  <inputcontrolconfig>$([System.Security.SecurityElement]::Escape($config))</inputcontrolconfig>
  <isrequired>1</isrequired>
</environmentvariabledefinition>
"@
            New-TestZipSolution -Path $package -Entries @{
                'Entities/environmentvariabledefinition/contoso_url/environmentvariabledefinition.xml' = $definitionXml
                'Entities/environmentvariabledefinition/contoso_required/environmentvariabledefinition.xml' = '<environmentvariabledefinition schemaname="contoso_required"><isrequired>1</isrequired></environmentvariabledefinition>'
            }
            $env:DataverseEnvVar_contoso_url = 'bad-secret-value'
            Remove-Item -LiteralPath 'Env:\DataverseEnvVar_contoso_required' -ErrorAction SilentlyContinue
            Mock Get-DataverseRecord {
                if ($TableName -eq 'environmentvariabledefinition') {
                    return @(
                        [pscustomobject]@{ environmentvariabledefinitionid = 'd-url'; schemaname = 'contoso_url'; defaultvalue = ''; isrequired = 1 },
                        [pscustomobject]@{ environmentvariabledefinitionid = 'd-required'; schemaname = 'contoso_required'; defaultvalue = ''; isrequired = 1 }
                    )
                }
                if ($TableName -eq 'environmentvariablevalue') { return @() }
                if ($TableName -eq 'systemuser') { return @([pscustomobject]@{ fullname = 'Service'; Id = 'user-1' }) }
                if ($TableName -eq 'solution') { return @([pscustomobject]@{ uniquename = 'Example'; version = '1.0.0.0' }) }
                return @()
            }
            $solutions = @(@{ Name = 'Example'; File = $package; ServiceAccountUpnConfigKey = 'DataverseServiceAccountUpn' })
            $preflightConfig = @{ deploymentAssurance = @{ preflight = $true }; solutions = @(@{ name = 'Example' }) }
            $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $preflightConfig -Operation 'DEPLOY' -EnvironmentName 'TEST'
            $invalidResult = Invoke-AlmDeploymentPreflight -Context $context -Config $preflightConfig -ArtifactsPath $TestDrive -Solutions $solutions
            $invalidFinding = $invalidResult.Findings | Where-Object Id -eq 'preflight.environmentVariableValue.contoso_url'
            $invalidFinding.Status | Should -Be 'Blocked'
            $invalidFinding.Message | Should -Match 'Enter the full site URL'
            $invalidFinding.Message | Should -Not -Match 'bad-secret-value'
            $requiredFinding = $invalidResult.Findings | Where-Object Id -eq 'preflight.environmentVariableRequired.contoso_required'
            $requiredFinding.Status | Should -Be 'Blocked'
            $requiredFinding.Message | Should -Match 'DataverseEnvVar_contoso_required'
            $invalidResult.EnvironmentVariableDefinitions.Count | Should -Be 2

            Remove-Item -LiteralPath 'Env:\DataverseEnvVar_contoso_required' -ErrorAction SilentlyContinue
            $env:DataverseEnvVar_contoso_url = 'https://contoso.sharepoint.com/sites/hr'
            $env:DataverseEnvVar_contoso_required = 'configured-required-value'
            $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $preflightConfig -Operation 'DEPLOY' -EnvironmentName 'TEST'
            $validResult = Invoke-AlmDeploymentPreflight -Context $context -Config $preflightConfig -ArtifactsPath $TestDrive -Solutions $solutions
            @($validResult.Findings | Where-Object { $_.Id -like 'preflight.environmentVariable*' -and $_.Status -eq 'Blocked' }).Count | Should -Be 0

            Mock Get-DataverseRecord {
                if ($TableName -eq 'environmentvariabledefinition') {
                    return @(
                        [pscustomobject]@{ environmentvariabledefinitionid = 'd-url'; schemaname = 'contoso_url'; defaultvalue = ''; isrequired = 1; inputcontrolconfig = $config },
                        [pscustomobject]@{ environmentvariabledefinitionid = 'd-required'; schemaname = 'contoso_required'; defaultvalue = ''; isrequired = 1 }
                    )
                }
                if ($TableName -eq 'environmentvariablevalue') {
                    return @(
                        [pscustomobject]@{ environmentvariabledefinitionid = 'd-url'; schemaname = 'contoso_url'; value = 'https://contoso.sharepoint.com/sites/hr' },
                        [pscustomobject]@{ environmentvariabledefinitionid = 'd-required'; schemaname = 'contoso_required'; value = 'configured-required-value' }
                    )
                }
                return @()
            }
            $verification = @(Get-AlmDeploymentVerificationRuntimeValueCheck -ConnectionReferences @{} -EnvironmentVariables @{ contoso_url = 'https://contoso.sharepoint.com/sites/hr'; contoso_required = 'configured-required-value' } -EnvironmentVariableDefinitions $validResult.EnvironmentVariableDefinitions)
            @($verification | Where-Object Status -eq 'Passed').Count | Should -Be 2

            Mock Get-DataverseRecord {
                if ($TableName -eq 'environmentvariabledefinition') {
                    return @(
                        [pscustomobject]@{ environmentvariabledefinitionid = 'd-url'; schemaname = 'contoso_url'; defaultvalue = ''; isrequired = 1; inputcontrolconfig = '{"validation":{"minlength":100}}' }
                    )
                }
                if ($TableName -eq 'environmentvariablevalue') {
                    return @(
                        [pscustomobject]@{ environmentvariabledefinitionid = 'd-url'; schemaname = 'contoso_url'; value = 'https://contoso.sharepoint.com/sites/hr' }
                    )
                }
                return @()
            }
            $targetValidation = @(Get-AlmDeploymentVerificationRuntimeValueCheck -ConnectionReferences @{} -EnvironmentVariables @{ contoso_url = 'https://contoso.sharepoint.com/sites/hr' } -EnvironmentVariableDefinitions $validResult.EnvironmentVariableDefinitions)
            $targetValidation | Where-Object Id -eq 'verification.environmentVariableValue.contoso_url' | Select-Object -ExpandProperty Status | Should -Be 'Blocked'

            Mock Get-DataverseRecord {
                if ($TableName -eq 'environmentvariabledefinition') {
                    return @(
                        [pscustomobject]@{ environmentvariabledefinitionid = 'd-url'; schemaname = 'contoso_url'; defaultvalue = ''; isrequired = 1; inputcontrolconfig = $config },
                        [pscustomobject]@{ environmentvariabledefinitionid = 'd-required'; schemaname = 'contoso_required'; defaultvalue = ''; isrequired = 1 }
                    )
                }
                if ($TableName -eq 'environmentvariablevalue') { return @() }
                return @()
            }
            $missing = @(Get-AlmDeploymentVerificationRuntimeValueCheck -ConnectionReferences @{} -EnvironmentVariables @{} -EnvironmentVariableDefinitions $validResult.EnvironmentVariableDefinitions)
            $missing | Where-Object Id -eq 'verification.environmentVariableRequired.contoso_required' | Select-Object -ExpandProperty Status | Should -Be 'Blocked'
            $missing | Where-Object Id -eq 'verification.environmentVariableRequired.contoso_url' | Select-Object -ExpandProperty Status | Should -Be 'Blocked'

            $malformedPackage = Join-Path $packageDir 'Malformed_managed.zip'
            New-TestZipSolution -Path $malformedPackage -Entries @{
                'Entities/environmentvariabledefinition/contoso_broken/environmentvariabledefinition.xml' = '<environmentvariabledefinition><broken'
            }
            $malformedResult = Invoke-AlmDeploymentPreflight -Context (New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $preflightConfig -Operation 'DEPLOY' -EnvironmentName 'TEST') -Config $preflightConfig -ArtifactsPath $TestDrive -Solutions @(@{ Name = 'Malformed'; File = $malformedPackage; ServiceAccountUpnConfigKey = 'DataverseServiceAccountUpn' })
            $malformedResult.Findings | Where-Object Id -eq 'preflight.environmentVariableDefinition.contoso_broken' | Select-Object -ExpandProperty Status | Should -Be 'Unassessable'
        }
        finally {
            $env:DATAVERSESERVICEACCOUNTUPN = $savedUpn
            if ($null -eq $savedUrlValue) { Remove-Item -LiteralPath 'Env:\DataverseEnvVar_contoso_url' -ErrorAction SilentlyContinue } else { $env:DataverseEnvVar_contoso_url = $savedUrlValue }
            if ($null -eq $savedRequiredValue) { Remove-Item -LiteralPath 'Env:\DataverseEnvVar_contoso_required' -ErrorAction SilentlyContinue } else { $env:DataverseEnvVar_contoso_required = $savedRequiredValue }
        }
    }

    It 'reports unreadable solution packages when checking environment-variable metadata' {
        $savedUpn = $env:DATAVERSESERVICEACCOUNTUPN
        $env:DATAVERSESERVICEACCOUNTUPN = 'svc@example.com'
        try {
            $packageDir = Join-Path $TestDrive 'unreadable-ev'
            New-Item -ItemType Directory -Path $packageDir -Force | Out-Null
            $package = Join-Path $packageDir 'Broken_managed.zip'
            Set-Content -LiteralPath $package -Value 'not a zip'
            Mock Get-DataverseRecord {
                if ($TableName -eq 'environmentvariabledefinition') { return @() }
                if ($TableName -eq 'environmentvariablevalue') { return @() }
                if ($TableName -eq 'systemuser') { return @([pscustomobject]@{ fullname = 'Service'; Id = 'user-1' }) }
                if ($TableName -eq 'solution') { return @() }
                return @()
            }
            $config = @{ deploymentAssurance = @{ preflight = $true }; solutions = @(@{ name = 'Broken' }) }
            $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $config -Operation 'DEPLOY' -EnvironmentName 'TEST'
            $result = Invoke-AlmDeploymentPreflight -Context $context -Config $config -ArtifactsPath $TestDrive -Solutions @(@{ Name = 'Broken'; File = $package; ServiceAccountUpnConfigKey = 'DATAVERSESERVICEACCOUNTUPN' })

            $finding = $result.Findings | Where-Object Id -eq 'preflight.environmentVariablePackage.Broken'
            $finding.Status | Should -Be 'Unassessable'
            $finding.Message | Should -Match 'could not be opened as a zip archive'
        }
        finally { $env:DATAVERSESERVICEACCOUNTUPN = $savedUpn }
    }

    It 'normalizes struct lookup wrappers returned by the Dataverse module' {
        if (-not ('AlmTestDeploymentLookup' -as [type])) {
            Add-Type -TypeDefinition @'
public struct AlmTestDeploymentLookup {
    public System.Guid Id { get; }
    public string TableName { get; }
    public AlmTestDeploymentLookup(System.Guid id, string tableName) { Id = id; TableName = tableName; }
    public override string ToString() { return "TableName=" + TableName + "; Id=" + Id; }
}
'@
        }
        $id = [guid]::NewGuid()
        $lookup = [AlmTestDeploymentLookup]::new($id, 'environmentvariabledefinition')
        Get-AlmDeploymentLookupId -Value $lookup | Should -Be $id
        Get-AlmDeploymentLookupId -Value ([pscustomobject]@{ Id = $null; TableName = 'environmentvariabledefinition' }) | Should -BeNullOrEmpty
    }

    It 'normalizes lookup wrappers and evaluates multi-column and fallback match sets in verification' {
        Mock Get-DataverseRecord {
            if ($TableName -eq 'environmentvariabledefinition') { return @([pscustomobject]@{ environmentvariabledefinitionid = [pscustomobject]@{ Id = 'd1' }; schemaname = 'Var'; defaultvalue = 'old' }) }
            if ($TableName -eq 'environmentvariablevalue') { return @([pscustomobject]@{ environmentvariabledefinitionid = [pscustomobject]@{ Id = 'd1' }; schemaname = 'Var'; value = 'new' }) }
            if ($TableName -eq 'connectionreference') { return @([pscustomobject]@{ connectionreferencelogicalname = 'ref'; connectionid = [pscustomobject]@{ Id = 'conn-1' } }) }
            if ($TableName -eq 'workflow') { return @([pscustomobject]@{ name = 'Flow'; workflowid = 'w1'; statecode = 1; ownerid = [pscustomobject]@{ Id = 'user-1' } }) }
            return @()
        }
        $runtimeFindings = @(Get-AlmDeploymentVerificationRuntimeValueCheck -ConnectionReferences @{ ref = 'conn-1' } -EnvironmentVariables @{ Var = 'new' })
        @($runtimeFindings | Where-Object Status -eq 'Passed').Count | Should -Be 2
        $processFindings = @(Get-AlmDeploymentVerificationProcessCheck -Solutions @(@{ Name = 'Example' }) -ServiceAccountUsers @{ Example = [pscustomobject]@{ Id = 'user-1' } })
        $processFindings[0].Status | Should -Be 'Passed'

        $dataRoot = Join-Path $TestDrive 'data/fallback'
        New-Item -ItemType Directory -Path $dataRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $dataRoot 'one.json') -Value '{"firstname":"Ada","lastname":"Lovelace","emailaddress1":"ada@example.test"}'
        $script:fallbackFilters = [System.Collections.Generic.List[object]]::new()
        Mock Get-DataverseRecord {
            if ($TableName -eq 'contact') {
                $script:fallbackFilters.Add($FilterValues)
                if ($FilterValues.ContainsKey('emailaddress1')) { return @(@{ emailaddress1 = 'ada@example.test' }) }
                return @()
            }
            return @()
        }
        $fallbackConfig = @{ data = @(@{ tableName = 'contact'; path = 'data/fallback'; matchOn = @(@('firstname', 'lastname'), @('emailaddress1')) }) }
        $fallbackFindings = @(Get-AlmDeploymentVerificationDataCheck -Config $fallbackConfig -ArtifactsPath $TestDrive)
        $fallbackFindings[0].Status | Should -Be 'Passed'
        $script:fallbackFilters.Count | Should -Be 2
        @($script:fallbackFilters[0].Keys | Sort-Object) | Should -Be @('firstname', 'lastname')
        @($script:fallbackFilters[1].Keys) | Should -Be @('emailaddress1')

        $multiRoot = Join-Path $TestDrive 'data/multi'
        New-Item -ItemType Directory -Path $multiRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $multiRoot 'one.json') -Value '{"firstname":"Ada","lastname":"Lovelace"}'
        Mock Get-DataverseRecord {
            if ($TableName -eq 'contact') {
                if ($FilterValues.Count -eq 2 -and $FilterValues.ContainsKey('firstname') -and $FilterValues.ContainsKey('lastname')) { return @(@{ firstname = 'Ada'; lastname = 'Lovelace' }) }
                return @()
            }
            return @()
        }
        $multiConfig = @{ data = @(@{ tableName = 'contact'; path = 'data/multi'; matchOn = @('firstname', 'lastname') }) }
        $multiFindings = @(Get-AlmDeploymentVerificationDataCheck -Config $multiConfig -ArtifactsPath $TestDrive)
        $multiFindings[0].Status | Should -Be 'Passed'
    }

    It 'supports disabled verification and verification hooks' {
        $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config @{ deploymentAssurance = @{ verification = $false } } -Operation 'DEPLOY' -EnvironmentName 'TEST'
        $findings = @(Invoke-AlmDeploymentVerification -Context $context -Config @{ deploymentAssurance = @{ verification = $false } } -ArtifactsPath $TestDrive)
        $findings[0].Status | Should -Be 'Skipped'
        $context.Verification.Status | Should -Be 'Skipped'

        $hook = Join-Path $TestDrive 'safe-hook.ps1'
        $hookContextPath = (Join-Path $TestDrive 'alm-hook-operation.txt').Replace("'", "''")
        $hookUnmanagedPath = (Join-Path $TestDrive 'alm-hook-unmanaged.txt').Replace("'", "''")
        Set-Content -LiteralPath $hook -Value "param(`$Context); if (`$Context.ContainsKey('Config')) { throw 'Config must not be passed' }; `$Context.Operation | Set-Content -LiteralPath '$hookContextPath'; `$Context.UseUnmanagedSolutions | Set-Content -LiteralPath '$hookUnmanagedPath'"
        $config = @{ hooks = @{ postDeployVerification = @($hook) } }
        $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $config -Operation 'IMPORT' -EnvironmentName 'DEV'
        $context['UseUnmanagedSolutions'] = $true
        $results = @(Invoke-AlmDeploymentVerificationHook -Context $context -Config $config)
        $results[0].Status | Should -Be 'Passed'
        Get-Content -LiteralPath (Join-Path $TestDrive 'alm-hook-operation.txt') | Should -Be 'IMPORT'
        Get-Content -LiteralPath (Join-Path $TestDrive 'alm-hook-unmanaged.txt') | Should -Be 'True'

        $skippedHook = Join-Path $TestDrive 'skipped-hook.ps1'
        Set-Content -LiteralPath $skippedHook -Value 'param($Context); throw "should not run"'
        $skipConfig = @{ requiresDataverse = $false; hooks = @{ postDeployVerification = @(@{ path = $skippedHook; skipWhenDataverseDisabled = $true }) } }
        $skipContext = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $skipConfig -Operation 'DEPLOY' -EnvironmentName 'TEST'
        @(Invoke-AlmDeploymentVerificationHook -Context $skipContext -Config $skipConfig).Count | Should -Be 0

        $namedHook = Join-Path $TestDrive 'named-hook.ps1'
        $namedStepPath = (Join-Path $TestDrive 'alm-hook-step-name.txt').Replace("'", "''")
        Set-Content -LiteralPath $namedHook -Value "param(`$Context); `$Context.StepName | Set-Content -LiteralPath '$namedStepPath'"
        $namedConfig = @{ hooks = @{ postDeployVerification = @(@{ name = 'verify-named'; script = $namedHook }) } }
        $namedContext = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $namedConfig -Operation 'DEPLOY' -EnvironmentName 'TEST'
        $namedResults = @(Invoke-AlmDeploymentVerificationHook -Context $namedContext -Config $namedConfig)
        $namedResults[0].Status | Should -Be 'Passed'
        Get-Content -LiteralPath (Join-Path $TestDrive 'alm-hook-step-name.txt') | Should -Be 'verify-named'

        $resolved = Resolve-AlmHookPath -Path '[alm]/custom-hooks/verify.ps1'
        $resolved | Should -Be ($repoRoot + '/custom-hooks/verify.ps1')
    }
}

Describe 'Environment analysis preflight report section' {
    It 'assesses preflight read-only and renders a report section' {
        $config = @{ deploymentAssurance = @{ preflight = $true; backup = @{ environments = @('TEST') } }; branches = @{ main = @{ deploymentEnvironments = @('TEST') } } }
        Mock Get-DataverseConnection { [pscustomobject]@{ IsReady = $true } }
        Mock Get-DataverseRecord { return @() }
        $result = Get-AnalysisDeploymentPreflight -CandidateArtifactsPath $TestDrive -Config $config -EnvironmentName 'TEST'
        $result.BackupConfigured | Should -BeTrue
        $result.Findings | Should -Not -BeNullOrEmpty

        $report = [pscustomobject]@{ DeploymentPreflight = [pscustomobject]@{
                Status = 'Blocked'
                BackupConfigured = $true
                Findings = @(
                    New-AlmDeploymentFinding -Id 'p1' -Category 'Preflight' -Status 'Passed' -Message 'ok'
                    New-AlmDeploymentFinding -Id 'p2' -Category 'CMR' -Status 'Blocked' -Message 'bad' -Remediation 'fix'
                )
            }
        }
        $lines = [System.Collections.Generic.List[string]]::new()
        Add-AnalysisPreflightReportSection -Lines $lines -Report $report
        ($lines -join "`n") | Should -Match '## Deployment preflight'
        ($lines -join "`n") | Should -Match 'p2'
        ($lines -join "`n") | Should -Match 'Backup checkpoint is configured'

        $disabled = Get-AnalysisDeploymentPreflight -CandidateArtifactsPath $TestDrive -Config @{} -EnvironmentName 'TEST'
        $disabled.Status | Should -Be 'NotConfigured'
        $lines2 = [System.Collections.Generic.List[string]]::new()
        Add-AnalysisPreflightReportSection -Lines $lines2 -Report ([pscustomobject]@{ DeploymentPreflight = $disabled })
        $lines2.Count | Should -Be 0

        Mock Get-AlmSolutionPackageSelection { [pscustomobject]@{ Name = 'Example'; FileName = 'Example_managed.zip'; DeployUnmanaged = $false } }
        Mock Invoke-AlmDeploymentPreflight { [pscustomobject]@{ Findings = @() } }
        $emptyResult = Get-AnalysisDeploymentPreflight -CandidateArtifactsPath $TestDrive -Config @{ deploymentAssurance = @{ preflight = $true }; solutions = @(@{ name = 'Example' }) } -EnvironmentName 'TEST'
        $emptyResult.Status | Should -Be 'Passed'
        $emptyResult.Findings[0].Id | Should -Be 'preflight.none'

        Mock Invoke-AlmDeploymentPreflight { throw 'analysis failure for user@example.com' }
        $failed = Get-AnalysisDeploymentPreflight -CandidateArtifactsPath $TestDrive -Config @{ deploymentAssurance = @{ preflight = $true }; solutions = @(@{ name = 'Example' }) } -EnvironmentName 'TEST'
        $failed.Status | Should -Be 'PartiallyAssessed'
        $failed.Findings[0].Id | Should -Be 'preflight.assessment'
        $failed.Findings[0].Message | Should -Not -Match 'user@example.com'
    }
}

Describe 'Pre-mutation deployment input validation' {
    BeforeAll {
        $script:validateInputsScript = Join-Path (Split-Path $PSScriptRoot -Parent) 'pipelines/scripts/validate-deployment-inputs.ps1'
    }

    BeforeEach {
        $script:savedValidationEnvironment = @{}
        $script:validationEnvironmentNames = @(
            'AZURE_CLIENT_ID', 'AZURE_TENANT_ID', 'DATAVERSE_URL', 'DATAVERSESERVICEACCOUNTUPN', 'CUSTOMUPN',
            'TESTMAIN_DATAVERSESERVICEACCOUNTUPN', 'DATAVERSE_CONNECTION_REFS', 'DATAVERSE_CONN_REFS',
            'DataverseEnvVar_ValidationInputs'
        )
        foreach ($name in $script:validationEnvironmentNames) {
            $script:savedValidationEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
            Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
        }
        $script:validationRoot = Join-Path $TestDrive ("validation-inputs-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:validationRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:validationRoot 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example' }) }"
        $env:AZURE_CLIENT_ID = 'example-client'
        $env:AZURE_TENANT_ID = 'example.com'
        $env:DATAVERSE_URL = 'https://example.crm.dynamics.com'
        $env:DATAVERSESERVICEACCOUNTUPN = 'svc@example.com'
    }

    AfterEach {
        foreach ($name in $script:validationEnvironmentNames) {
            $savedValue = $script:savedValidationEnvironment[$name]
            if ([string]::IsNullOrEmpty($savedValue)) {
                Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
            }
            else {
                [Environment]::SetEnvironmentVariable($name, $savedValue)
            }
        }
    }

    It 'validates service-account UPN syntax and resolves solution requirement keys' {
        Test-AlmDeploymentServiceAccountUpn -Value 'svc@example.com' | Should -BeTrue
        Test-AlmDeploymentServiceAccountUpn -Value 'svc@contoso.onmicrosoft.com' | Should -BeTrue
        Test-AlmDeploymentServiceAccountUpn -Value 'not-a-upn' | Should -BeFalse
        Test-AlmDeploymentServiceAccountUpn -Value ' svc@example.com ' | Should -BeFalse
        Test-AlmDeploymentServiceAccountUpn -Value "svc@example.com`t" | Should -BeFalse
        Test-AlmDeploymentServiceAccountUpn -Value ' ' | Should -BeFalse

        $fromConfig = @(Get-AlmDeploymentServiceAccountRequirement -Config @{ solutions = @(
                    @{ name = 'Default' }
                    @{ name = 'Custom'; serviceAccountUpnConfigKey = 'CustomUpn' }
                ) })
        $fromConfig.Count | Should -Be 2
        $fromConfig[0].EnvironmentVariableName | Should -Be 'DATAVERSESERVICEACCOUNTUPN'
        $fromConfig[1].EnvironmentVariableName | Should -Be 'CUSTOMUPN'

        $fromSolutions = @(Get-AlmDeploymentServiceAccountRequirement -Config @{} -Solutions @(
                @{ Name = 'Selected'; ServiceAccountUpnConfigKey = 'SelectedKey' }
                @{ Name = ''; ServiceAccountUpnConfigKey = 'Ignored' }
            ))
        $fromSolutions.Count | Should -Be 1
        $fromSolutions[0].EnvironmentVariableName | Should -Be 'SELECTEDKEY'
    }

    It 'rejects missing or malformed service-account UPNs when deployment preflight is disabled' {
        $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config @{ deploymentAssurance = @{ preflight = $false } } -Operation 'DEPLOY' -EnvironmentName 'TEST'
        $config = @{ deploymentAssurance = @{ preflight = $false }; solutions = @(@{ name = 'Example' }) }
        $solutions = @(@{ Name = 'Example'; ServiceAccountUpnConfigKey = 'DataverseServiceAccountUpn' })

        $env:DATAVERSESERVICEACCOUNTUPN = $null
        { Invoke-AlmDeploymentPreflight -Context $context -Config $config -ArtifactsPath $TestDrive -Solutions $solutions } |
            Should -Throw '*DATAVERSESERVICEACCOUNTUPN*'
        $env:DATAVERSESERVICEACCOUNTUPN = 'not-a-valid-upn'
        { Invoke-AlmDeploymentPreflight -Context $context -Config $config -ArtifactsPath $TestDrive -Solutions $solutions } |
            Should -Throw '*not a valid UPN*'

        Set-Content -LiteralPath (Join-Path $script:validationRoot 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Example'; serviceAccountUpnConfigKey = 'CustomUpn' }) }"
        $customConfig = @{ deploymentAssurance = @{ preflight = $false }; solutions = @(@{ name = 'Example'; serviceAccountUpnConfigKey = 'CustomUpn' }) }
        $customSolutions = @(@{ Name = 'Example'; ServiceAccountUpnConfigKey = 'CustomUpn' })
        { Invoke-AlmDeploymentPreflight -Context $context -Config $customConfig -ArtifactsPath $TestDrive -Solutions $customSolutions } |
            Should -Throw '*CUSTOMUPN*'
        $env:CUSTOMUPN = 'custom@example.com'
        $result = Invoke-AlmDeploymentPreflight -Context $context -Config $customConfig -ArtifactsPath $TestDrive -Solutions $customSolutions
        $context.Preflight.Status | Should -Be 'Skipped'
        $result.Findings[0].Id | Should -Be 'preflight.disabled'

        $independentConfig = @{ deploymentAssurance = @{ preflight = $false }; requiresDataverse = $false }
        $env:DATAVERSESERVICEACCOUNTUPN = $null
        $independentContext = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $independentConfig -Operation 'DEPLOY' -EnvironmentName 'TEST'
        $independent = Invoke-AlmDeploymentPreflight -Context $independentContext -Config $independentConfig -ArtifactsPath $TestDrive -Solutions $solutions
        $independentContext.Preflight.Status | Should -Be 'Skipped'
        $independent.Findings[0].Id | Should -Be 'preflight.disabled'
    }

    It 'reports invalid service-account syntax in enabled preflight without exposing the value' {
        $env:DATAVERSESERVICEACCOUNTUPN = 'not-a-valid-upn'
        Mock Get-DataverseRecord { return @() }
        $config = @{ deploymentAssurance = @{ preflight = $true }; solutions = @(@{ name = 'Example' }); requiresDataverse = $true }
        $context = New-AlmDeploymentAssuranceContext -ArtifactsPath $TestDrive -Config $config -Operation 'DEPLOY' -EnvironmentName 'TEST'
        $result = Invoke-AlmDeploymentPreflight -Context $context -Config $config -ArtifactsPath $TestDrive -Solutions @(@{ Name = 'Example'; ServiceAccountUpnConfigKey = 'DataverseServiceAccountUpn' })
        $finding = $result.Findings | Where-Object Id -eq 'preflight.serviceAccount.Example'
        $finding.Status | Should -Be 'Blocked'
        $finding.Message | Should -Match 'not a valid UPN'
        $finding.Message | Should -Not -Match 'not-a-valid-upn'
    }

    It 'validates the shared deployment inputs script for both Dataverse and independent configurations' {
        & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl $env:DATAVERSE_URL -RequireServiceAccount

        $env:AZURE_CLIENT_ID = $null
        { & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl $env:DATAVERSE_URL -RequireServiceAccount } | Should -Throw '*AZURE_CLIENT_ID is required*variable group*'
        try {
            & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl $env:DATAVERSE_URL -RequireServiceAccount
        }
        catch {
            $_.Exception.Message | Should -Not -Match 'prefixed repository variable|GitHub'
        }
        $env:AZURE_CLIENT_ID = 'example-client'

        $env:AZURE_TENANT_ID = $null
        { & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl $env:DATAVERSE_URL } | Should -Throw '*AZURE_TENANT_ID is required*variable group*'
        $env:AZURE_TENANT_ID = 'not a tenant'
        { & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl $env:DATAVERSE_URL } | Should -Throw '*is invalid*'
        $env:AZURE_TENANT_ID = '00000000-0000-0000-0000-000000000001'
        & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl $env:DATAVERSE_URL

        $env:DATAVERSE_URL = $null
        { & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl '' -RequireServiceAccount } | Should -Throw '*DATAVERSE_URL is required*'
        { & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl '$(DATAVERSE_URL)' -RequireServiceAccount } | Should -Throw '*unresolved*'

        $env:DATAVERSESERVICEACCOUNTUPN = $null
        { & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl 'https://example.crm.dynamics.com' -RequireServiceAccount } |
            Should -Throw '*DATAVERSESERVICEACCOUNTUPN*'
        $env:DATAVERSESERVICEACCOUNTUPN = 'not-a-valid-upn'
        { & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl 'https://example.crm.dynamics.com' -RequireServiceAccount } |
            Should -Throw '*not a valid UPN*'
        $env:DATAVERSESERVICEACCOUNTUPN = ' svc@example.com '
        { & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl 'https://example.crm.dynamics.com' -RequireServiceAccount } |
            Should -Throw '*not a valid UPN*'
        $env:DATAVERSESERVICEACCOUNTUPN = 'svc@example.com'

        Set-Content -LiteralPath (Join-Path $script:validationRoot 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'Custom'; serviceAccountUpnConfigKey = 'CustomUpn' }) }"
        $env:CUSTOMUPN = 'custom@example.com'
        & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl 'https://example.crm.dynamics.com' -RequireServiceAccount

        Set-Content -LiteralPath (Join-Path $script:validationRoot 'alm-config.psd1') -Value '@{ solutions = @(); requiresDataverse = $false }'
        $env:DATAVERSE_URL = $null
        $env:DATAVERSESERVICEACCOUNTUPN = $null
        & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl '' -RequireServiceAccount

        $env:DATAVERSE_CONNECTION_REFS = '{bad'
        { & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl '' } | Should -Throw '*not valid JSON*'
    }

    It 'requires the default service-account variable for RequireServiceAccount with no configured solutions' {
        Set-Content -LiteralPath (Join-Path $script:validationRoot 'alm-config.psd1') -Value '@{ solutions = @() }'
        $env:DATAVERSESERVICEACCOUNTUPN = $null
        { & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl 'https://example.crm.dynamics.com' -RequireServiceAccount } |
            Should -Throw '*DATAVERSESERVICEACCOUNTUPN*'
        $env:DATAVERSESERVICEACCOUNTUPN = 'svc@example.com'
        & $script:validateInputsScript -ConfigRoot $script:validationRoot -EnvironmentUrl 'https://example.crm.dynamics.com' -RequireServiceAccount
    }
}
