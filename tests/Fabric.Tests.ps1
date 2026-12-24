[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixtures create isolated temporary files under Pester TestDrive.')]
param()

BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/fabric.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/environment-analysis/shared.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/environment-analysis/fabric.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/environment-analysis/report/common.ps1')
    . (Join-Path $script:repoRoot 'pipelines/scripts/environment-analysis/report/fabric-impact.ps1')
    . (Join-Path $script:repoRoot 'setup/setup-common.ps1')

    function New-FabricTestWorkspace {
        param(
            [string]$RelativePath = 'fabric/sales',
            [string[]]$ItemFolders = @('Sales.SemanticModel', 'Sales.Report'),
            [string]$ParameterFileContent = ''
        )
        $root = Join-Path $TestDrive ("fabric-root-" + [guid]::NewGuid().ToString('N'))
        $workspacePath = Join-Path $root $RelativePath
        $null = New-Item -ItemType Directory -Path $workspacePath -Force
        foreach ($folder in $ItemFolders) {
            $null = New-Item -ItemType Directory -Path (Join-Path $workspacePath $folder) -Force
        }
        if (-not [string]::IsNullOrWhiteSpace($ParameterFileContent)) {
            Set-Content -LiteralPath (Join-Path $workspacePath 'parameter.yml') -Value $ParameterFileContent -NoNewline
        }
        return [pscustomobject]@{ Root = $root; WorkspacePath = $workspacePath; RelativePath = $RelativePath }
    }

    function New-FabricTestConfig {
        param(
            [string]$RelativePath = 'fabric/sales',
            [string]$WorkspaceVariable = 'FABRIC_WORKSPACE_SALES',
            [string[]]$ItemTypes = @('SemanticModel', 'Report'),
            [string]$ParameterFile = '',
            [bool]$Unpublish = $false
        )
        $workspace = @{
            name = 'sales'
            path = $RelativePath
            workspaceIdEnvironmentVariable = $WorkspaceVariable
            unpublish = $Unpublish
        }
        if ($null -ne $ItemTypes) { $workspace.itemTypes = $ItemTypes }
        if (-not [string]::IsNullOrWhiteSpace($ParameterFile)) { $workspace.parameterFile = $ParameterFile }
        return @{
            fabric = @{ workspaces = @($workspace) }
            cloud = 'public'
        }
    }

    function New-FabricTestCli {
        param([string]$LogDirectory)
        $cliDirectory = Join-Path $TestDrive ("fabric-cli-" + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $cliDirectory, $LogDirectory -Force
        $scriptPath = Join-Path $cliDirectory 'fab.ps1'
        $content = @'
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$CliArgs)
$log = $env:FAKE_FAB_LOG_DIR
if ($CliArgs.Count -ge 3 -and $CliArgs[0] -eq 'config' -and $CliArgs[1] -eq 'set') {
    if ($env:FAKE_FAB_CONFIG_EXIT_CODE) {
        Write-Output 'fake fabric config failure'
        exit ([int]$env:FAKE_FAB_CONFIG_EXIT_CODE)
    }
    $CliArgs | Set-Content -LiteralPath (Join-Path $log 'config-set.txt')
    if ($env:FAKE_FAB_ROTATE_TOKEN_FILE) {
        Set-Content -LiteralPath $env:FAKE_FAB_ROTATE_TOKEN_FILE -Value $env:FAKE_FAB_ROTATED_TOKEN -NoNewline
    }
    Write-Output 'fake fabric config ok'
    exit 0
}
if ($CliArgs.Count -ge 2 -and $CliArgs[0] -eq 'auth' -and $CliArgs[1] -eq 'login') {
    if ($env:FAKE_FAB_LOGIN_EXIT_CODE) {
        Write-Output 'fake fabric sign-in failure'
        exit ([int]$env:FAKE_FAB_LOGIN_EXIT_CODE)
    }
    $CliArgs | Set-Content -LiteralPath (Join-Path $log 'auth-login.txt')
    Write-Output 'fake fabric sign-in ok'
    exit 0
}
if ($env:FAKE_FAB_EXIT_CODE) {
    Write-Output 'fake fabric failure'
    exit ([int]$env:FAKE_FAB_EXIT_CODE)
}
$CliArgs | Set-Content -LiteralPath (Join-Path $log 'args.txt')
$snapshot = @{}
foreach ($name in @('FAB_TOKEN', 'FAB_TOKEN_ONELAKE', 'FAB_SPN_CLIENT_ID', 'FAB_TENANT_ID', 'FAB_SPN_CLIENT_SECRET', 'FAB_SPN_FEDERATED_TOKEN', 'FAB_MANAGED_IDENTITY', 'HOME', 'USERPROFILE')) {
    $snapshot[$name] = [Environment]::GetEnvironmentVariable($name)
}
$snapshot | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $log 'env.json')
$snapshot | ConvertTo-Json -Compress | Add-Content -LiteralPath (Join-Path $log 'env-log.jsonl')
$configIndex = [Array]::IndexOf($CliArgs, '--config')
if ($configIndex -ge 0 -and $configIndex + 1 -lt $CliArgs.Count -and (Test-Path -LiteralPath $CliArgs[$configIndex + 1])) {
    Copy-Item -LiteralPath $CliArgs[$configIndex + 1] -Destination (Join-Path $log 'config.yml')
}
Write-Output 'fake fabric deploy ok'
exit 0
'@
        Set-Content -LiteralPath $scriptPath -Value $content
        return [pscustomobject]@{ ScriptPath = $scriptPath; Directory = $cliDirectory }
    }

    function Invoke-WithFabricEnvironment {
        param(
            [Parameter(Mandatory)][scriptblock]$Action,
            [string]$Path = '',
            [string]$EnvironmentName = '',
            [string]$WorkspaceId = '',
            [hashtable]$Environment = @{}
        )
        $credentialNames = @(
            'AZURE_CLIENT_ID', 'AZURE_TENANT_ID', 'AZURE_CLIENT_SECRET', 'AZURE_FEDERATED_TOKEN_FILE',
            'ACTIONS_ID_TOKEN_REQUEST_URL', 'ACTIONS_ID_TOKEN_REQUEST_TOKEN',
            'FAB_TOKEN', 'FAB_TOKEN_ONELAKE', 'FAB_TOKEN_AZURE', 'FAB_SPN_CLIENT_ID', 'FAB_SPN_CLIENT_SECRET',
            'FAB_SPN_CERT_PATH', 'FAB_SPN_CERT_PASSWORD', 'FAB_SPN_FEDERATED_TOKEN', 'FAB_MANAGED_IDENTITY', 'FAB_TENANT_ID'
        )
        $names = @('PATH', 'ALM_ENVIRONMENT_NAME', 'FABRIC_WORKSPACE_SALES', 'FABRIC_WORKSPACE_FINANCE', 'FAKE_FAB_LOG_DIR', 'FAKE_FAB_EXIT_CODE', 'FAKE_FAB_LOGIN_EXIT_CODE', 'FAKE_FAB_CONFIG_EXIT_CODE', 'FAKE_FAB_ROTATE_TOKEN_FILE', 'FAKE_FAB_ROTATED_TOKEN', 'HOME', 'USERPROFILE') + $credentialNames
        $previous = @{}
        foreach ($name in $names) { $previous[$name] = [Environment]::GetEnvironmentVariable($name) }
        try {
            if ($PSBoundParameters.ContainsKey('Path')) { $env:PATH = $Path }
            if ($PSBoundParameters.ContainsKey('EnvironmentName')) { $env:ALM_ENVIRONMENT_NAME = $EnvironmentName }
            if ($PSBoundParameters.ContainsKey('WorkspaceId')) { $env:FABRIC_WORKSPACE_SALES = $WorkspaceId }
            foreach ($name in $credentialNames) { [Environment]::SetEnvironmentVariable($name, [NullString]::Value, 'Process') }
            foreach ($name in $Environment.Keys) { [Environment]::SetEnvironmentVariable($name, [string]$Environment[$name], 'Process') }
            & $Action
        }
        finally {
            foreach ($name in $names) {
                $value = if ($null -eq $previous[$name]) { [NullString]::Value } else { $previous[$name] }
                [Environment]::SetEnvironmentVariable($name, $value, 'Process')
            }
        }
    }
}

Describe 'Fabric CLI version and configuration' {
    It 'accepts exact, prerelease and latest Fabric CLI selectors and rejects invalid versions' {
        (Resolve-AlmFabricCliVersion -Value '1.5.0') | Should -Be '1.5.0'
        (Resolve-AlmFabricCliVersion -Value ' 1.5.0-rc.1 ') | Should -Be '1.5.0-rc.1'
        (Resolve-AlmFabricCliVersion -Value 'prerelease') | Should -Be 'prerelease'
        (Resolve-AlmFabricCliVersion -Value '') | Should -Be ''
        { Resolve-AlmFabricCliVersion -Value 'latest' } | Should -Throw "*fabricCliVersion 'latest' is invalid*"
    }

    It 'returns no workspaces when fabric configuration is absent or empty' {
        @(Get-AlmFabricConfiguration -Config @{} -BaseDirectory $TestDrive).Count | Should -Be 0
        @(Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @() } } -BaseDirectory $TestDrive).Count | Should -Be 0
        @(Get-AlmFabricConfiguration -Config @{ fabric = $null } -BaseDirectory $TestDrive).Count | Should -Be 0
    }

    It 'parses a valid workspace with defaults and normalized fields' {
        $fixture = New-FabricTestWorkspace
        $config = @{
            fabric = @{
                workspaces = @(
                    @{
                        name = 'sales'
                        path = 'fabric/sales'
                        workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'
                        itemTypes = @('SemanticModel', 'Report')
                        parameterFile = 'parameter.yml'
                    }
                )
            }
        }
        Set-Content -LiteralPath (Join-Path $fixture.WorkspacePath 'parameter.yml') -Value 'find_replace: []'
        $workspaces = @(Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequirePaths -RequireParameterFiles)
        $workspaces.Count | Should -Be 1
        $workspaces[0].Name | Should -Be 'sales'
        $workspaces[0].Path | Should -Be 'fabric/sales'
        $workspaces[0].WorkspaceIdEnvironmentVariable | Should -Be 'FABRIC_WORKSPACE_SALES'
        $workspaces[0].ItemTypes | Should -Be @('SemanticModel', 'Report')
        $workspaces[0].Unpublish | Should -BeFalse
    }

    It 'rejects invalid fabric shapes and workspace entries' {
        { Get-AlmFabricConfiguration -Config @{ fabric = 'bad' } } | Should -Throw 'fabric must be a hashtable.'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = 'bad' } } } | Should -Throw 'fabric.workspaces must be an array of workspace hashtables.'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @('bad') } } } | Should -Throw '*must be a hashtable*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = '../bad'; path = 'fabric'; workspaceIdEnvironmentVariable = 'X' }) } } } | Should -Throw '*unique, safe label in name*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = '../outside'; workspaceIdEnvironmentVariable = 'X' }) } } } | Should -Throw '*must remain inside the repository*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = [System.IO.Path]::GetFullPath('outside'); workspaceIdEnvironmentVariable = 'X' }) } } } | Should -Throw '*repository-relative path*'
    }

    It 'treats an empty optional parameterFile as omitted' {
        $fixture = New-FabricTestWorkspace
        $config = New-FabricTestConfig -ItemTypes $null
        $config.fabric.workspaces[0].parameterFile = ''
        $workspaces = @(Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequirePaths -RequireParameterFiles)
        $workspaces.Count | Should -Be 1
        $workspaces[0].ParameterFile | Should -Be ''
        $workspaces[0].ParameterFilePath | Should -Be ''
    }

    It 'resolves the concrete installed Fabric CLI version for floating selectors' {
        $oldHome = $HOME
        $tempHome = Join-Path $TestDrive ("fabric-home-" + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $tempHome -Force
        $platformScripts = if ($IsWindows) { 'Scripts/python.exe' } else { 'bin/python' }
        foreach ($cacheKey in @('latest', 'prerelease')) {
            $pythonPath = Join-Path $tempHome ".alm4dataverse/tools/fabric-cli/$cacheKey/$platformScripts"
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $pythonPath) -Force
            Set-Content -LiteralPath $pythonPath -Value 'placeholder'
        }
        try {
            Set-Variable -Name HOME -Value $tempHome -Scope Global -Force
            Mock Get-AlmFabricCliPackageVersion { '1.9.0' }
            (Get-AlmFabricCliInstalledVersion -Selector '') | Should -Be '1.9.0'
            (Get-AlmFabricCliInstalledVersion -Selector 'prerelease') | Should -Be '1.9.0'
            (Get-AlmFabricCliInstalledVersion -Selector '1.9.0') | Should -Be ''
            { Get-AlmFabricCliInstalledVersion -Selector 'invalid' } | Should -Throw "*fabricCliVersion 'invalid' is invalid*"
        }
        finally {
            Set-Variable -Name HOME -Value $oldHome -Scope Global -Force
        }
    }

    It 'normalizes backslash separators and rejects backslash traversal paths' {
        $fixture = New-FabricTestWorkspace
        $config = New-FabricTestConfig -ItemTypes $null
        $config.fabric.workspaces[0].path = 'fabric\sales'
        $workspaces = @(Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequirePaths)
        $workspaces[0].Path | Should -Be 'fabric/sales'
        $config.fabric.workspaces[0].path = '..\outside'
        { Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root } | Should -Throw '*must remain inside the repository*'
        $config = New-FabricTestConfig -ParameterFile '..\outside.yml'
        { Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root } | Should -Throw '*must remain inside the workspace folder*'
    }

    It 'rejects reserved pipeline environment variable names' {
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'AZURE_CLIENT_SECRET' }) } } -BaseDirectory $TestDrive } | Should -Throw "*workspaceIdEnvironmentVariable 'AZURE_CLIENT_SECRET' is reserved*"
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'PATH' }) } } -BaseDirectory $TestDrive } | Should -Throw "*workspaceIdEnvironmentVariable 'PATH' is reserved*"
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'ACTIONS_ID_TOKEN_REQUEST_TOKEN' }) } } -BaseDirectory $TestDrive } | Should -Throw "*workspaceIdEnvironmentVariable 'ACTIONS_ID_TOKEN_REQUEST_TOKEN' is reserved*"
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'FAB_TOKEN' }) } } -BaseDirectory $TestDrive } | Should -Throw "*workspaceIdEnvironmentVariable 'FAB_TOKEN' is reserved*"
        $fixture = New-FabricTestWorkspace -ParameterFileContent 'find_replace: TEST: "$ENV:ALM_ENVIRONMENT_NAME $ENV:ACTIONS_ID_TOKEN_REQUEST_TOKEN $ENV:FAB_TOKEN"'
        $config = New-FabricTestConfig -ParameterFile 'parameter.yml'
        { Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequirePaths -RequireParameterFiles } | Should -Throw "*reserved environment variable 'ALM_ENVIRONMENT_NAME'*"
        $fixture = New-FabricTestWorkspace -ParameterFileContent 'find_replace: TEST: "$ENV:ACTIONS_ID_TOKEN_REQUEST_TOKEN"'
        { Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequirePaths -RequireParameterFiles } | Should -Throw "*reserved environment variable 'ACTIONS_ID_TOKEN_REQUEST_TOKEN'*"
        $fixture = New-FabricTestWorkspace -ParameterFileContent 'find_replace: TEST: "$ENV:FAB_TOKEN"'
        { Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequirePaths -RequireParameterFiles } | Should -Throw "*reserved environment variable 'FAB_TOKEN'*"
    }

    It 'rejects duplicate names, duplicate or overlapping paths and bad environment variable names' {
        $duplicateNames = @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A' }, @{ name = 'SALES'; path = 'fabric/b'; workspaceIdEnvironmentVariable = 'B' }) } }
        { Get-AlmFabricConfiguration -Config $duplicateNames -BaseDirectory $TestDrive } | Should -Throw "*duplicate name 'SALES'*"
        $duplicatePaths = @{ fabric = @{ workspaces = @(@{ name = 'one'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A' }, @{ name = 'two'; path = 'fabric/./a'; workspaceIdEnvironmentVariable = 'B' }) } }
        { Get-AlmFabricConfiguration -Config $duplicatePaths -BaseDirectory $TestDrive } | Should -Throw "*shares path*"
        $overlapPaths = @{ fabric = @{ workspaces = @(@{ name = 'one'; path = 'fabric'; workspaceIdEnvironmentVariable = 'A' }, @{ name = 'two'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'B' }) } }
        { Get-AlmFabricConfiguration -Config $overlapPaths -BaseDirectory $TestDrive } | Should -Throw '*overlaps another configured workspace path*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'BAD-NAME' }) } } } | Should -Throw '*valid process environment variable name*'
    }

    It 'treats case-variant workspace paths as duplicate or overlapping on case-insensitive filesystems' -Skip:(-not $IsWindows) {
        $duplicatePaths = @{ fabric = @{ workspaces = @(@{ name = 'one'; path = 'fabric/Sales'; workspaceIdEnvironmentVariable = 'A' }, @{ name = 'two'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'B' }) } }
        { Get-AlmFabricConfiguration -Config $duplicatePaths -BaseDirectory $TestDrive } | Should -Throw "*shares path*"
        $overlapPaths = @{ fabric = @{ workspaces = @(@{ name = 'one'; path = 'fabric/Sales'; workspaceIdEnvironmentVariable = 'A' }, @{ name = 'two'; path = 'FABRIC/sales/child'; workspaceIdEnvironmentVariable = 'B' }) } }
        { Get-AlmFabricConfiguration -Config $overlapPaths -BaseDirectory $TestDrive } | Should -Throw '*overlaps another configured workspace path*'
    }

    It 'keeps case-distinct workspace paths separate on case-sensitive filesystems' -Skip:$IsWindows {
        $caseDistinct = @{ fabric = @{ workspaces = @(@{ name = 'one'; path = 'fabric/Sales'; workspaceIdEnvironmentVariable = 'A' }, @{ name = 'two'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'B' }) } }
        { Get-AlmFabricConfiguration -Config $caseDistinct -BaseDirectory $TestDrive } | Should -Not -Throw
    }

    It 'validates item types, parameter files and unpublish safety' {
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A'; itemTypes = 'Report' }) } } } | Should -Throw '*itemTypes must be an array*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A'; itemTypes = @('') }) } } } | Should -Throw '*non-empty strings*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A'; itemTypes = @('bad-type') }) } } } | Should -Throw '*item type*invalid*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A'; itemTypes = @('Report', 'report') }) } } } | Should -Not -Throw
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A'; itemTypes = @() }) } } } | Should -Throw '*must not be empty*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A'; parameterFile = '../outside.yml' }) } } } | Should -Throw '*remain inside the workspace folder*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A'; unpublish = 'yes' }) } } } | Should -Throw '*unpublish must be*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A'; unpublish = $true }) } } } | Should -Throw '*must specify itemTypes when unpublish is*'
        $fixture = New-FabricTestWorkspace -ItemFolders @('Sales.Report') -RelativePath 'fabric/a'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A'; itemTypes = @('Notebook') }) } } -BaseDirectory $fixture.Root -RequirePaths } | Should -Throw '*no <item>.<Type> folders*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/missing'; workspaceIdEnvironmentVariable = 'A' }) } } -BaseDirectory $fixture.Root -RequirePaths } | Should -Throw '*path was not found*'
        { Get-AlmFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'A'; parameterFile = 'missing.yml' }) } } -BaseDirectory $fixture.Root -RequireParameterFiles } | Should -Throw '*parameterFile was not found*'
    }

    It 'requires a valid workspace GUID when workspace IDs are resolved' {
        $fixture = New-FabricTestWorkspace
        $config = New-FabricTestConfig -ItemTypes $null
        $actionMissing = { Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequireWorkspaceIds }
        { Invoke-WithFabricEnvironment -Action $actionMissing } | Should -Throw "*requires non-empty environment variable 'FABRIC_WORKSPACE_SALES'*"
        $actionBad = { Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequireWorkspaceIds }
        { Invoke-WithFabricEnvironment -WorkspaceId 'not-a-guid' -Action $actionBad } | Should -Throw '*must contain a workspace GUID*'
        $actionGood = {
            $workspace = @(Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequireWorkspaceIds)
            $workspace[0].WorkspaceId
        }
        $guid = [guid]::NewGuid().ToString()
        Invoke-WithFabricEnvironment -WorkspaceId $guid -Action $actionGood | Should -Be $guid
    }

    It 'finds parameter environment variables and validates they are set' {
        (Get-AlmFabricParameterEnvironmentVariables -Content 'replace_value: TEST: "$ENV:VAR_ONE" PROD: "$ENV:VAR_ONE $ENV:VAR_TWO"') | Should -Be @('VAR_ONE', 'VAR_TWO')
        $fixture = New-FabricTestWorkspace -ParameterFileContent 'find_replace: replace: "$ENV:MISSING_FABRIC_VALUE"'
        $config = New-FabricTestConfig -ParameterFile 'parameter.yml'
        $workspaces = @(Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequirePaths -RequireParameterFiles)
        $old = [Environment]::GetEnvironmentVariable('MISSING_FABRIC_VALUE')
        try {
            [Environment]::SetEnvironmentVariable('MISSING_FABRIC_VALUE', $null, 'Process')
            { Assert-AlmFabricParameterEnvironmentVariables -Workspaces $workspaces } | Should -Throw "*MISSING_FABRIC_VALUE*not set or is empty*"
            [Environment]::SetEnvironmentVariable('MISSING_FABRIC_VALUE', 'value', 'Process')
            { Assert-AlmFabricParameterEnvironmentVariables -Workspaces $workspaces } | Should -Not -Throw
        }
        finally {
            [Environment]::SetEnvironmentVariable('MISSING_FABRIC_VALUE', $old, 'Process')
        }
    }

    It 'validates only parameter tokens active for the target environment' {
        $content = @'
find_replace:
  - find_value: old-value
    replace_value:
      TEST: "$ENV:FABRIC_TEST_VALUE"
      PROD: "$ENV:FABRIC_PROD_VALUE"
  - find_value: another-value
    replace_value:
      _ALL_: "$ENV:FABRIC_ALL_VALUE"
semantic_model_binding:
  - semantic_model_name: Sales
    connection_id:
      TEST: "$ENV:FABRIC_TEST_CONNECTION"
      PROD: "$ENV:FABRIC_PROD_CONNECTION"
'@
        $fixture = New-FabricTestWorkspace -ParameterFileContent $content
        $config = New-FabricTestConfig -ParameterFile 'parameter.yml'
        $workspaces = @(Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequirePaths -RequireParameterFiles)
        $names = @('FABRIC_TEST_VALUE', 'FABRIC_PROD_VALUE', 'FABRIC_ALL_VALUE', 'FABRIC_TEST_CONNECTION', 'FABRIC_PROD_CONNECTION')
        $saved = @{}
        try {
            foreach ($name in $names) {
                $saved[$name] = [Environment]::GetEnvironmentVariable($name)
                [Environment]::SetEnvironmentVariable($name, $null, 'Process')
            }
            [Environment]::SetEnvironmentVariable('FABRIC_TEST_VALUE', 'test-value', 'Process')
            [Environment]::SetEnvironmentVariable('FABRIC_TEST_CONNECTION', 'test-connection', 'Process')
            [Environment]::SetEnvironmentVariable('FABRIC_ALL_VALUE', 'all-value', 'Process')
            { Assert-AlmFabricParameterEnvironmentVariables -Workspaces $workspaces -EnvironmentName 'TEST' } | Should -Not -Throw
            { Assert-AlmFabricParameterEnvironmentVariables -Workspaces $workspaces -EnvironmentName 'PROD' } | Should -Throw '*FABRIC_PROD_VALUE*not set or is empty*'
            [Environment]::SetEnvironmentVariable('FABRIC_PROD_VALUE', 'prod-value', 'Process')
            { Assert-AlmFabricParameterEnvironmentVariables -Workspaces $workspaces -EnvironmentName 'PROD' } | Should -Throw '*FABRIC_PROD_CONNECTION*not set or is empty*'
            [Environment]::SetEnvironmentVariable('FABRIC_PROD_CONNECTION', 'prod-connection', 'Process')
            { Assert-AlmFabricParameterEnvironmentVariables -Workspaces $workspaces -EnvironmentName 'PROD' } | Should -Not -Throw
            [Environment]::SetEnvironmentVariable('FABRIC_TEST_VALUE', $null, 'Process')
            { Assert-AlmFabricParameterEnvironmentVariables -Workspaces $workspaces -EnvironmentName 'TEST' } | Should -Throw '*FABRIC_TEST_VALUE*not set or is empty*'
            $unscoped = New-FabricTestWorkspace -ParameterFileContent 'find_replace: replace: "$ENV:FABRIC_UNSCOPED_VALUE"'
            $unscopedConfig = New-FabricTestConfig -ParameterFile 'parameter.yml'
            $unscopedWorkspaces = @(Get-AlmFabricConfiguration -Config $unscopedConfig -BaseDirectory $unscoped.Root -RequirePaths -RequireParameterFiles)
            { Assert-AlmFabricParameterEnvironmentVariables -Workspaces $unscopedWorkspaces -EnvironmentName 'TEST' } | Should -Throw '*FABRIC_UNSCOPED_VALUE*not set or is empty*'
        }
        finally {
            foreach ($name in $names) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process')
            }
        }
    }

    It 'handles flow-style parameter mappings when selecting active environment tokens' {
        $content = @'
find_replace:
  - find_value: inline
    replace_value: { TEST: "$ENV:FABRIC_FLOW_TEST", PROD: "$ENV:FABRIC_FLOW_PROD" }
  - find_value: nested
    replace_value: { TEST: { type: Capacity, name: "$ENV:FABRIC_FLOW_NESTED_TEST" }, PROD: { type: Capacity, name: "$ENV:FABRIC_FLOW_NESTED_PROD" } }
  - find_value: multiline
    replace_value: {
      TEST: "$ENV:FABRIC_FLOW_MULTILINE_TEST",
      PROD: "$ENV:FABRIC_FLOW_MULTILINE_PROD"
    }
semantic_model_binding:
  - semantic_model_name: Sales
    connection_id: { TEST: ["$ENV:FABRIC_FLOW_CONNECTION_TEST"], PROD: ["$ENV:FABRIC_FLOW_CONNECTION_PROD"] }
'@
        $fixture = New-FabricTestWorkspace -ParameterFileContent $content
        $config = New-FabricTestConfig -ParameterFile 'parameter.yml'
        $workspaces = @(Get-AlmFabricConfiguration -Config $config -BaseDirectory $fixture.Root -RequirePaths -RequireParameterFiles)
        $names = @(
            'FABRIC_FLOW_TEST', 'FABRIC_FLOW_PROD',
            'FABRIC_FLOW_NESTED_TEST', 'FABRIC_FLOW_NESTED_PROD',
            'FABRIC_FLOW_MULTILINE_TEST', 'FABRIC_FLOW_MULTILINE_PROD',
            'FABRIC_FLOW_CONNECTION_TEST', 'FABRIC_FLOW_CONNECTION_PROD'
        )
        $saved = @{}
        try {
            foreach ($name in $names) {
                $saved[$name] = [Environment]::GetEnvironmentVariable($name)
                [Environment]::SetEnvironmentVariable($name, $null, 'Process')
            }
            [Environment]::SetEnvironmentVariable('FABRIC_FLOW_TEST', 'value', 'Process')
            [Environment]::SetEnvironmentVariable('FABRIC_FLOW_NESTED_TEST', 'value', 'Process')
            [Environment]::SetEnvironmentVariable('FABRIC_FLOW_MULTILINE_TEST', 'value', 'Process')
            [Environment]::SetEnvironmentVariable('FABRIC_FLOW_CONNECTION_TEST', 'value', 'Process')
            { Assert-AlmFabricParameterEnvironmentVariables -Workspaces $workspaces -EnvironmentName 'TEST' } | Should -Not -Throw
            { Assert-AlmFabricParameterEnvironmentVariables -Workspaces $workspaces -EnvironmentName 'PROD' } | Should -Throw '*FABRIC_FLOW_PROD*not set or is empty*'
        }
        finally {
            foreach ($name in $names) {
                [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process')
            }
        }
    }

    It 'generates a fabric-cicd configuration with quoting, item scope, parameter file and unpublish' {
        $fixture = New-FabricTestWorkspace -ItemFolders @("Sales's Report.Report") -ParameterFileContent 'find_replace: []'
        $workspaces = @(Get-AlmFabricConfiguration -Config (New-FabricTestConfig -RelativePath $fixture.RelativePath -ParameterFile 'parameter.yml' -Unpublish $true) -BaseDirectory $fixture.Root -RequirePaths -RequireParameterFiles)
        $workspaces[0].WorkspaceId = '11111111-1111-1111-1111-111111111111'
        $yaml = Get-AlmFabricDeploymentConfig -Workspace $workspaces[0] -EnvironmentName 'TEST'
        $yaml | Should -Match "workspace_id: '11111111-1111-1111-1111-111111111111'"
        $yaml | Should -Match "repository_directory: '"
        $yaml | Should -Match "  item_types_in_scope:"
        $yaml | Should -Match "    - 'SemanticModel'"
        $yaml | Should -Match "  parameter: '"
        $yaml | Should -Match "publish:\n  skip:\n    'TEST': false"
        $yaml | Should -Match "unpublish:\n  skip:\n    'TEST': false"
        $yaml | Should -Match 'enable_environment_variable_replacement'
    }

    It 'refuses to generate an unpublish configuration without item types' {
        $workspace = [pscustomobject]@{
            Name = 'sales'; Path = 'fabric/sales'; FullPath = $TestDrive
            WorkspaceId = '11111111-1111-1111-1111-111111111111'
            ItemTypes = @(); ParameterFilePath = ''; Unpublish = $true
        }
        { Get-AlmFabricDeploymentConfig -Workspace $workspace -EnvironmentName 'TEST' } | Should -Throw '*must specify itemTypes when unpublish*'
    }

    It 'reports a missing Fabric CLI with a rebuild instruction' {
        $oldPath = $env:PATH
        $empty = Join-Path $TestDrive ("empty-path-" + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $empty
        try {
            $env:PATH = $empty
            { Assert-AlmFabricPrerequisite } | Should -Throw '*Fabric CLI (fab) is required*rebuild*'
        }
        finally { $env:PATH = $oldPath }
    }
}

Describe 'Fabric deployment orchestration' {
    It 'does nothing when no Fabric workspaces are configured' {
        { Invoke-AlmFabricDeploy -Config @{ fabric = @{ workspaces = @() } } -BaseDirectory $TestDrive } | Should -Not -Throw
    }

    It 'requires ALM_ENVIRONMENT_NAME, workspace IDs and parameter values before deploying' {
        $fixture = New-FabricTestWorkspace -ParameterFileContent 'find_replace: "$ENV:FABRIC_SALES_LAKEHOUSE_ID"'
        $config = New-FabricTestConfig -ParameterFile 'parameter.yml'
        $fake = New-FabricTestCli -LogDirectory (Join-Path $TestDrive 'logs-env')
        $path = "$($fake.Directory)$([IO.Path]::PathSeparator)$env:PATH"
        $guid = [guid]::NewGuid().ToString()

        $actionNoEnvName = { Invoke-AlmFabricDeploy -Config $config -BaseDirectory $fixture.Root }
        { Invoke-WithFabricEnvironment -Path $path -WorkspaceId $guid -Action $actionNoEnvName } | Should -Throw '*ALM_ENVIRONMENT_NAME is required*'
        $actionNoWorkspace = { Invoke-AlmFabricDeploy -Config $config -BaseDirectory $fixture.Root }
        { Invoke-WithFabricEnvironment -Path $path -EnvironmentName 'TEST' -Action $actionNoWorkspace } | Should -Throw "*requires non-empty environment variable 'FABRIC_WORKSPACE_SALES'*"
        $oldLakehouse = [Environment]::GetEnvironmentVariable('FABRIC_SALES_LAKEHOUSE_ID')
        try {
            [Environment]::SetEnvironmentVariable('FABRIC_SALES_LAKEHOUSE_ID', $null, 'Process')
            $actionMissingParam = { Invoke-AlmFabricDeploy -Config $config -BaseDirectory $fixture.Root }
            $missingParamRun = { Invoke-WithFabricEnvironment -Path $path -EnvironmentName 'TEST' -WorkspaceId $guid -Action $actionMissingParam }
            $missingParamRun | Should -Throw '*FABRIC_SALES_LAKEHOUSE_ID*not set or is empty*'
        }
        finally { [Environment]::SetEnvironmentVariable('FABRIC_SALES_LAKEHOUSE_ID', $oldLakehouse, 'Process') }
    }

    It 'rejects clouds without a verified Fabric endpoint before calling the CLI' {
        $fixture = New-FabricTestWorkspace
        $config = New-FabricTestConfig -ItemTypes $null
        $fake = New-FabricTestCli -LogDirectory (Join-Path $TestDrive 'logs-cloud')
        $path = "$($fake.Directory)$([IO.Path]::PathSeparator)$env:PATH"
        $oldCloud = $script:AlmCloudConfiguration
        try {
            $script:AlmCloudConfiguration = [pscustomobject]@{ Name = 'usgov'; FabricApiScope = '' }
            $action = { Invoke-AlmFabricDeploy -Config $config -BaseDirectory $fixture.Root }
            { Invoke-WithFabricEnvironment -Path $path -EnvironmentName 'TEST' -WorkspaceId ([guid]::NewGuid().ToString()) -Action $action } | Should -Throw "*not supported for cloud 'usgov'*"
        }
        finally { $script:AlmCloudConfiguration = $oldCloud }
    }

    It 'invokes fab deploy with a client-secret service principal, generated configuration and --target_env, then restores environment values' {
        $fixture = New-FabricTestWorkspace -ParameterFileContent 'find_replace: TEST: "$ENV:FABRIC_SALES_LAKEHOUSE_ID"'
        $config = New-FabricTestConfig -ParameterFile 'parameter.yml'
        $logDirectory = Join-Path $TestDrive 'logs-success'
        $fake = New-FabricTestCli -LogDirectory $logDirectory
        $path = "$($fake.Directory)$([IO.Path]::PathSeparator)$env:PATH"
        $guid = [guid]::NewGuid().ToString()
        $oldLakehouse = [Environment]::GetEnvironmentVariable('FABRIC_SALES_LAKEHOUSE_ID')
        $oldCloud = $script:AlmCloudConfiguration
        $originalHome = [Environment]::GetEnvironmentVariable('HOME')
        try {
            [Environment]::SetEnvironmentVariable('FABRIC_SALES_LAKEHOUSE_ID', '12345678-1234-1234-1234-123456789012', 'Process')
            $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud public
            $action = {
                $env:FAKE_FAB_LOG_DIR = $logDirectory
                $env:FAB_TOKEN = 'previous-token'
                Invoke-AlmFabricDeploy -Config $config -BaseDirectory $fixture.Root
                [Environment]::GetEnvironmentVariable('FAB_TOKEN') | Should -Be 'previous-token'
                [Environment]::GetEnvironmentVariable('HOME') | Should -Be $originalHome
            }
            Invoke-WithFabricEnvironment -Path $path -EnvironmentName 'TEST' -WorkspaceId $guid -Environment @{
                AZURE_CLIENT_ID     = '11111111-1111-1111-1111-111111111111'
                AZURE_TENANT_ID     = '22222222-2222-2222-2222-222222222222'
                AZURE_CLIENT_SECRET = 'fake-client-secret'
            } -Action $action
        }
        finally {
            [Environment]::SetEnvironmentVariable('FABRIC_SALES_LAKEHOUSE_ID', $oldLakehouse, 'Process')
            $script:AlmCloudConfiguration = $oldCloud
        }
        Test-Path -LiteralPath (Join-Path $logDirectory 'auth-login.txt') | Should -BeFalse
        @(Get-Content -LiteralPath (Join-Path $logDirectory 'config-set.txt')) | Should -Be @('config', 'set', 'encryption_fallback_enabled', 'true')
        $arguments = @(Get-Content -LiteralPath (Join-Path $logDirectory 'args.txt'))
        $arguments[0] | Should -Be 'deploy'
        $arguments[1] | Should -Be '--config'
        $arguments[3] | Should -Be '--target_env'
        $arguments[4] | Should -Be 'TEST'
        $arguments[5] | Should -Be '--force'
        $snapshot = Get-Content -LiteralPath (Join-Path $logDirectory 'env.json') -Raw | ConvertFrom-Json -AsHashtable
        $snapshot.FAB_SPN_CLIENT_ID | Should -Be '11111111-1111-1111-1111-111111111111'
        $snapshot.FAB_TENANT_ID | Should -Be '22222222-2222-2222-2222-222222222222'
        $snapshot.FAB_SPN_CLIENT_SECRET | Should -Be 'fake-client-secret'
        $snapshot.FAB_TOKEN | Should -BeNullOrEmpty
        $snapshot.HOME | Should -Not -Be $originalHome
        $snapshot.HOME | Should -Match 'alm4d-fabric-home-'
        $generated = Get-Content -LiteralPath (Join-Path $logDirectory 'config.yml') -Raw
        $generated | Should -Match "workspace_id: '$guid'"
        $generated | Should -Match "unpublish:\n  skip:\n    'TEST': true"
        $generated | Should -Match 'enable_environment_variable_replacement'
        Test-Path -LiteralPath $arguments[2] | Should -BeFalse
    }

    It 'passes a federated token file from the pipeline environment to the Fabric CLI' {
        $fixture = New-FabricTestWorkspace
        $config = New-FabricTestConfig -ItemTypes $null
        $logDirectory = Join-Path $TestDrive 'logs-federated'
        $fake = New-FabricTestCli -LogDirectory $logDirectory
        $path = "$($fake.Directory)$([IO.Path]::PathSeparator)$env:PATH"
        $tokenFile = Join-Path $TestDrive ("federated-token-" + [guid]::NewGuid().ToString('N') + '.txt')
        Set-Content -LiteralPath $tokenFile -Value 'federated-token-value' -NoNewline
        $oldCloud = $script:AlmCloudConfiguration
        try {
            $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud public
            $action = {
                $env:FAKE_FAB_LOG_DIR = $logDirectory
                Invoke-AlmFabricDeploy -Config $config -BaseDirectory $fixture.Root
            }
            Invoke-WithFabricEnvironment -Path $path -EnvironmentName 'TEST' -WorkspaceId ([guid]::NewGuid().ToString()) -Environment @{
                AZURE_CLIENT_ID            = '11111111-1111-1111-1111-111111111111'
                AZURE_TENANT_ID            = '22222222-2222-2222-2222-222222222222'
                AZURE_FEDERATED_TOKEN_FILE = $tokenFile
            } -Action $action
        }
        finally { $script:AlmCloudConfiguration = $oldCloud }
        $snapshot = Get-Content -LiteralPath (Join-Path $logDirectory 'env.json') -Raw | ConvertFrom-Json -AsHashtable
        $snapshot.FAB_SPN_FEDERATED_TOKEN | Should -Be 'federated-token-value'
        $snapshot.FAB_SPN_CLIENT_SECRET | Should -BeNullOrEmpty
    }

    It 're-reads the federated token file before each workspace deployment' {
        $fixture = New-FabricTestWorkspace
        $config = New-FabricTestConfig -ItemTypes $null
        $logDirectory = Join-Path $TestDrive 'logs-federated-refresh'
        $fake = New-FabricTestCli -LogDirectory $logDirectory
        $path = "$($fake.Directory)$([IO.Path]::PathSeparator)$env:PATH"
        $tokenFile = Join-Path $TestDrive ("federated-token-" + [guid]::NewGuid().ToString('N') + '.txt')
        Set-Content -LiteralPath $tokenFile -Value 'federated-token-before' -NoNewline
        $oldCloud = $script:AlmCloudConfiguration
        try {
            $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud public
            $action = {
                $env:FAKE_FAB_LOG_DIR = $logDirectory
                $env:FAKE_FAB_ROTATE_TOKEN_FILE = $tokenFile
                $env:FAKE_FAB_ROTATED_TOKEN = 'federated-token-after'
                Invoke-AlmFabricDeploy -Config $config -BaseDirectory $fixture.Root
            }
            Invoke-WithFabricEnvironment -Path $path -EnvironmentName 'TEST' -WorkspaceId ([guid]::NewGuid().ToString()) -Environment @{
                AZURE_CLIENT_ID            = '11111111-1111-1111-1111-111111111111'
                AZURE_TENANT_ID            = '22222222-2222-2222-2222-222222222222'
                AZURE_FEDERATED_TOKEN_FILE = $tokenFile
            } -Action $action
        }
        finally { $script:AlmCloudConfiguration = $oldCloud }
        $snapshot = Get-Content -LiteralPath (Join-Path $logDirectory 'env.json') -Raw | ConvertFrom-Json -AsHashtable
        $snapshot.FAB_SPN_FEDERATED_TOKEN | Should -Be 'federated-token-after'
    }

    It 'requests a fresh GitHub Actions OIDC token for each workspace deployment' {
        $fixture = New-FabricTestWorkspace
        $financePath = Join-Path $fixture.Root 'fabric/finance'
        New-Item -ItemType Directory -Path (Join-Path $financePath 'Finance.SemanticModel') -Force | Out-Null
        $config = @{
            fabric = @{
                workspaces = @(
                    @{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES' }
                    @{ name = 'finance'; path = 'fabric/finance'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_FINANCE' }
                )
            }
            cloud = 'public'
        }
        $logDirectory = Join-Path $TestDrive 'logs-oidc'
        $fake = New-FabricTestCli -LogDirectory $logDirectory
        $path = "$($fake.Directory)$([IO.Path]::PathSeparator)$env:PATH"
        $oldCloud = $script:AlmCloudConfiguration
        $script:oidcTokenRequestCount = 0
        Mock Invoke-RestMethod {
            $script:oidcTokenRequestCount++
            [pscustomobject]@{ value = "github-oidc-token-$($script:oidcTokenRequestCount)" }
        }
        try {
            $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud public
            $action = {
                $env:FAKE_FAB_LOG_DIR = $logDirectory
                Invoke-AlmFabricDeploy -Config $config -BaseDirectory $fixture.Root
            }
            Invoke-WithFabricEnvironment -Path $path -EnvironmentName 'TEST' -WorkspaceId ([guid]::NewGuid().ToString()) -Environment @{
                AZURE_CLIENT_ID                = '11111111-1111-1111-1111-111111111111'
                AZURE_TENANT_ID                = '22222222-2222-2222-2222-222222222222'
                ACTIONS_ID_TOKEN_REQUEST_URL   = 'https://token.actions.githubusercontent.com/id?api-version=2.0'
                ACTIONS_ID_TOKEN_REQUEST_TOKEN = 'request-token'
                FABRIC_WORKSPACE_FINANCE       = [guid]::NewGuid().ToString()
            } -Action $action
        }
        finally { $script:AlmCloudConfiguration = $oldCloud }
        Should -Invoke Invoke-RestMethod -Times 3 -Exactly -ParameterFilter {
            $Uri -like '*audience=api%3A%2F%2FAzureADTokenExchange*' -and $Headers.Authorization -eq 'Bearer request-token'
        }
        $snapshots = @(Get-Content -LiteralPath (Join-Path $logDirectory 'env-log.jsonl') | ForEach-Object { $_ | ConvertFrom-Json -AsHashtable })
        $snapshots.Count | Should -Be 2
        $snapshots[0].FAB_SPN_FEDERATED_TOKEN | Should -Be 'github-oidc-token-2'
        $snapshots[1].FAB_SPN_FEDERATED_TOKEN | Should -Be 'github-oidc-token-3'
    }

    It 'falls back to Fabric CLI Azure CLI sign-in when no service-principal credential is available' {
        $fixture = New-FabricTestWorkspace
        $config = New-FabricTestConfig -ItemTypes $null
        $logDirectory = Join-Path $TestDrive 'logs-azure-cli'
        $fake = New-FabricTestCli -LogDirectory $logDirectory
        $path = "$($fake.Directory)$([IO.Path]::PathSeparator)$env:PATH"
        $oldCloud = $script:AlmCloudConfiguration
        try {
            $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud public
            $action = {
                $env:FAKE_FAB_LOG_DIR = $logDirectory
                Invoke-AlmFabricDeploy -Config $config -BaseDirectory $fixture.Root
            }
            Invoke-WithFabricEnvironment -Path $path -EnvironmentName 'TEST' -WorkspaceId ([guid]::NewGuid().ToString()) -Action $action
        }
        finally { $script:AlmCloudConfiguration = $oldCloud }
        @(Get-Content -LiteralPath (Join-Path $logDirectory 'auth-login.txt')) | Should -Be @('auth', 'login', '--azure-cli')
        $arguments = @(Get-Content -LiteralPath (Join-Path $logDirectory 'args.txt'))
        $arguments[0] | Should -Be 'deploy'
    }

    It 'fails clearly when Fabric CLI Azure CLI sign-in fails' {
        $fixture = New-FabricTestWorkspace
        $config = New-FabricTestConfig -ItemTypes $null
        $logDirectory = Join-Path $TestDrive 'logs-signin-failure'
        $fake = New-FabricTestCli -LogDirectory $logDirectory
        $path = "$($fake.Directory)$([IO.Path]::PathSeparator)$env:PATH"
        $oldCloud = $script:AlmCloudConfiguration
        try {
            $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud public
            $action = {
                $env:FAKE_FAB_LOG_DIR = $logDirectory
                $env:FAKE_FAB_LOGIN_EXIT_CODE = '2'
                Invoke-AlmFabricDeploy -Config $config -BaseDirectory $fixture.Root
            }
            { Invoke-WithFabricEnvironment -Path $path -EnvironmentName 'TEST' -WorkspaceId ([guid]::NewGuid().ToString()) -Action $action } | Should -Throw '*Fabric CLI authentication failed with exit code 2*fake fabric sign-in failure*'
        }
        finally { $script:AlmCloudConfiguration = $oldCloud }
    }

    It 'fails with CLI output when fab deploy exits non-zero' {
        $fixture = New-FabricTestWorkspace
        $config = New-FabricTestConfig -ItemTypes $null
        $logDirectory = Join-Path $TestDrive 'logs-failure'
        $fake = New-FabricTestCli -LogDirectory $logDirectory
        $path = "$($fake.Directory)$([IO.Path]::PathSeparator)$env:PATH"
        $oldCloud = $script:AlmCloudConfiguration
        try {
            $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud public
            $action = {
                $env:FAKE_FAB_LOG_DIR = $logDirectory
                $env:FAKE_FAB_EXIT_CODE = '3'
                Invoke-AlmFabricDeploy -Config $config -BaseDirectory $fixture.Root
            }
            { Invoke-WithFabricEnvironment -Path $path -EnvironmentName 'TEST' -WorkspaceId ([guid]::NewGuid().ToString()) -Environment @{
                    AZURE_CLIENT_ID     = '11111111-1111-1111-1111-111111111111'
                    AZURE_TENANT_ID     = '22222222-2222-2222-2222-222222222222'
                    AZURE_CLIENT_SECRET = 'fake-client-secret'
                } -Action $action } | Should -Throw '*exit code 3*fake fabric failure*'
        }
        finally { $script:AlmCloudConfiguration = $oldCloud }
    }
}

Describe 'Fabric environment analysis' {
    It 'returns NotConfigured without Fabric workspaces and renders that section' {
        $impact = Get-AnalysisFabricImpact -Config @{} -ArtifactsPath $TestDrive
        $impact.Status | Should -Be 'NotConfigured'
        $impact.Workspaces.Count | Should -Be 0
        $impact.UnsupportedItems.Count | Should -Be 0
        $lines = [System.Collections.Generic.List[string]]::new()
        Add-AnalysisFabricReportSection -Lines $lines -Report ([pscustomobject]@{ DeploymentImpact = [pscustomobject]@{ Fabric = $impact } })
        ($lines -join "`n") | Should -Match 'Power BI and Fabric workspaces'
        ($lines -join "`n") | Should -Match 'No Fabric workspaces are configured'
    }

    It 'inventories configured workspace item folders and reports them as not compared' {
        $fixture = New-FabricTestWorkspace -ItemFolders @('Sales.SemanticModel', 'Sales.Report', 'Other.Notebook') -ParameterFileContent 'find_replace: []'
        $config = New-FabricTestConfig -ParameterFile 'parameter.yml'
        $impact = Get-AnalysisFabricImpact -Config $config -ArtifactsPath $fixture.Root
        $impact.Status | Should -Be 'NotCompared'
        $impact.Workspaces.Count | Should -Be 1
        $impact.Workspaces[0].Name | Should -Be 'sales'
        $impact.Workspaces[0].Items.Name | Should -Be @('Sales.Report', 'Sales.SemanticModel')
        $impact.UnsupportedItems[0].Type | Should -Be 'FabricWorkspace'
        $impact.UnsupportedItems[0].ConfigPath | Should -Be 'fabric.workspaces[0]'
        $lines = [System.Collections.Generic.List[string]]::new()
        Add-AnalysisFabricReportSection -Lines $lines -Report ([pscustomobject]@{ DeploymentImpact = [pscustomobject]@{ Fabric = $impact } })
        $summary = $lines -join "`n"
        $summary | Should -Match '\| sales \| fabric/sales \| SemanticModel, Report \| Sales.Report, Sales.SemanticModel \| Not compared \|'
    }
}

Describe 'Fabric guided setup configuration' {
    It 'reads workspaces, preserves unknown properties and defaults unpublish' {
        $config = Get-SetupFabricConfiguration -Config @{
            fabricCliVersion = '1.5.0'
            fabric = @{
                customFabricOption = 'keep-me'
                workspaces = @(
                    @{
                        name = 'sales'
                        path = 'fabric/sales'
                        workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'
                        itemTypes = @('SemanticModel', 'Report')
                        parameterFile = 'parameter.yml'
                        customWorkspaceOption = 'keep-workspace'
                    }
                )
            }
        }
        $config.FabricCliVersion | Should -Be '1.5.0'
        $config.Workspaces[0].unpublish | Should -BeFalse
        $config.Workspaces[0].customWorkspaceOption | Should -Be 'keep-workspace'
        $config.AdditionalFabricSettings.customFabricOption | Should -Be 'keep-me'
        $data = ConvertTo-SetupFabricConfigurationData -Configuration $config
        $data.fabric.customFabricOption | Should -Be 'keep-me'
        $data.fabric.workspaces[0].itemTypes | Should -Be @('SemanticModel', 'Report')
        $data.fabricCliVersion | Should -Be '1.5.0'
        { Get-SetupFabricConfiguration -Config @{ fabric = 'bad' } } | Should -Throw 'fabric must be a hashtable.'
        { Get-SetupFabricConfiguration -Config @{ fabric = @{ workspaces = 'bad' } } } | Should -Throw 'fabric.workspaces must be an array*'
    }

    It 'omits an empty itemTypes scope when serializing setup workspaces' {
        $configuration = Get-SetupFabricConfiguration -Config @{
            fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'; itemTypes = @() }) }
        }
        $data = ConvertTo-SetupFabricConfigurationData -Configuration $configuration
        $data.fabric.workspaces[0].Contains('itemTypes') | Should -BeFalse
        $settings = [ordered]@{}
        Set-SetupFabricConfigurationSetting -Settings $settings -Configuration $configuration
        $settings.fabric.workspaces[0].Contains('itemTypes') | Should -BeFalse
    }

    It 'serializes and updates settings while preserving unrelated settings' {
        $configuration = Get-SetupFabricConfiguration -Config @{
            fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'; itemTypes = @('Report') }) }
        }
        $settings = [ordered]@{ provider = 'GitHub'; fabricCliVersion = '1.5.0' }
        Set-SetupFabricConfigurationSetting -Settings $settings -Configuration $configuration
        $settings.provider | Should -Be 'GitHub'
        $settings.fabric.workspaces[0].name | Should -Be 'sales'
        $settings.fabricCliVersion | Should -Be $null
        Set-SetupFabricConfigurationSetting -Settings $settings -Configuration $configuration -PersistCliVersion
        $settings.Contains('fabricCliVersion') | Should -BeTrue
    }

    It 'validates setup Fabric values and reports each error' {
        $base = Get-SetupFabricConfiguration -Config @{ fabricCliVersion = 'bad-version' }
        (Test-SetupFabricConfiguration -Configuration $base).Message | Should -Contain "Fabric CLI version 'bad-version' is invalid. Use an exact version such as '1.9.0', 'prerelease', or leave empty to inherit the shared default."
        $invalid = [pscustomobject]@{
            FabricCliVersion = '1.5.0'
            Workspaces = @(
                [ordered]@{ name = '../bad'; path = '..\outside'; workspaceIdEnvironmentVariable = 'bad-name'; itemTypes = @('Report', 'report', 'bad-type'); parameterFile = '../outside.yml'; unpublish = $true }
                [ordered]@{ name = '../bad'; path = 'fabric/a'; workspaceIdEnvironmentVariable = ''; itemTypes = @(''); parameterFile = ''; unpublish = 'yes' }
                [ordered]@{ name = 'third'; path = 'fabric/a'; workspaceIdEnvironmentVariable = 'OK'; itemTypes = @(); parameterFile = ''; unpublish = $false }
                [ordered]@{ name = 'fourth'; path = 'fabric/b'; workspaceIdEnvironmentVariable = 'OK2'; itemTypes = @(); parameterFile = ''; unpublish = $true }
            )
            AdditionalFabricSettings = [ordered]@{}
        }
        $messages = @(Test-SetupFabricConfiguration -Configuration $invalid -RepositoryRoot $TestDrive | ForEach-Object Message)
        $messages | Should -Contain 'Fabric workspace 1 must have a unique, safe label in name.'
        $messages | Should -Contain "Fabric workspace '../bad' path must remain inside the repository."
        $messages | Should -Contain "Fabric workspace '../bad' must set workspaceIdEnvironmentVariable to a valid environment variable name."
        $messages | Should -Contain "Fabric workspace '../bad' item type 'bad-type' is invalid. Use Fabric item type names such as SemanticModel or Report."
        $messages | Should -Contain "Fabric workspace '../bad' item type 'report' is duplicated."
        $messages | Should -Contain "Fabric workspace 'fourth' must specify item types when unpublish is `$true so deployment cannot remove unrelated workspace items."
        $messages | Should -Contain "Fabric workspace '../bad' unpublish must be `$true or `$false."
        $messages | Should -Contain "Fabric workspace 'third' shares path 'fabric/a' with another workspace."
        $messages | Should -Contain "Fabric workspace '../bad' itemTypes entries must be non-empty strings."
        { Assert-SetupFabricConfiguration -Configuration $invalid -RepositoryRoot $TestDrive } | Should -Throw '*Fabric configuration is invalid*'
        $valid = Get-SetupFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'; itemTypes = @('Report'); parameterFile = 'parameter.yml'; unpublish = $false }) } }
        { Assert-SetupFabricConfiguration -Configuration $valid -RepositoryRoot $TestDrive } | Should -Not -Throw
        Get-SetupFabricSummary -Configuration $valid -Defaults ([pscustomobject]@{ FabricCliVersion = '1.5.0' }) | Should -Match '1 Fabric workspace'
        Get-SetupFabricSummary -Configuration (Get-SetupFabricConfiguration -Config @{}) -Defaults ([pscustomobject]@{ FabricCliVersion = '1.5.0' }) | Should -Match 'Not configured; CLI 1.5.0'
        Get-SetupFabricSummary -Configuration (Get-SetupFabricConfiguration -Config @{}) -Defaults @{ fabricCliVersion = '1.6.0' } | Should -Match 'CLI 1.6.0'
    }

    It 'lists runtime value requirements from workspace variables and parameter.yml tokens' {
        $fixture = New-FabricTestWorkspace -ParameterFileContent 'find_replace: TEST: "$ENV:FABRIC_SALES_LAKEHOUSE_ID" PROD: "$ENV:FABRIC_SALES_LAKEHOUSE_ID"'
        $configuration = Get-SetupFabricConfiguration -Config (New-FabricTestConfig -ParameterFile 'parameter.yml')
        $requirements = @(Get-SetupFabricRuntimeValueRequirement -Configuration $configuration -RepositoryRoot $fixture.Root)
        @($requirements.RuntimeName) | Should -Be @('FABRIC_WORKSPACE_SALES', 'FABRIC_SALES_LAKEHOUSE_ID')
        $requirements[0].Kind | Should -Be 'Fabric'
        $combined = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $null -CmrConfiguration $null -FabricConfiguration $configuration -RepositoryRoot $fixture.Root)
        @($combined.RuntimeName) | Should -Contain 'FABRIC_WORKSPACE_SALES'
        $items = @(Get-SetupFabricMenuItems -Configuration $configuration)
        $items.Count | Should -Be 3
        $items[0].Label | Should -Match 'Fabric CLI version'
        $items[1].Label | Should -Match 'Workspace 1 - sales'
        $items[2].Label | Should -Be 'Add Fabric workspace'
    }

    It 'only discovers parameter values from files inside the configured workspace and repository' {
        $root = Join-Path $TestDrive ("fabric-containment-" + [guid]::NewGuid().ToString('N'))
        $repositoryRoot = Join-Path $root 'repo'
        $insideContainer = Join-Path $repositoryRoot 'inside'
        $outsideContainer = Join-Path $root 'outside'
        $null = New-Item -ItemType Directory -Path $insideContainer, $outsideContainer -Force
        Set-Content -LiteralPath (Join-Path $insideContainer 'parameter.yml') -Value 'find_replace: TEST: "$ENV:INSIDE_VALUE"'
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'parameter.yml') -Value 'find_replace: TEST: "$ENV:REPO_ROOT_SECRET"'
        Set-Content -LiteralPath (Join-Path $outsideContainer 'parameter.yml') -Value 'find_replace: TEST: "$ENV:OUTSIDE_SECRET"'
        $configuration = Get-SetupFabricConfiguration -Config @{
            fabric = @{
                workspaces = @(
                    @{ name = 'valid'; path = 'inside'; workspaceIdEnvironmentVariable = 'FABRIC_VALID'; parameterFile = 'parameter.yml' }
                    @{ name = 'escape-workspace'; path = 'inside'; workspaceIdEnvironmentVariable = 'FABRIC_ESCAPE_PARAM'; parameterFile = '../parameter.yml' }
                    @{ name = 'escape-repo'; path = '../outside'; workspaceIdEnvironmentVariable = 'FABRIC_ESCAPE_REPO'; parameterFile = 'parameter.yml' }
                )
            }
        }
        $names = @(Get-SetupFabricRuntimeValueRequirement -Configuration $configuration -RepositoryRoot $repositoryRoot | ForEach-Object RuntimeName)
        $names | Should -Contain 'FABRIC_VALID'
        $names | Should -Contain 'INSIDE_VALUE'
        $names | Should -Contain 'FABRIC_ESCAPE_PARAM'
        $names | Should -Contain 'FABRIC_ESCAPE_REPO'
        $names | Should -Not -Contain 'REPO_ROOT_SECRET'
        $names | Should -Not -Contain 'OUTSIDE_SECRET'
    }

    It 'rejects reserved process variable names and backslash traversal in setup and skips them during discovery' {
        $fixture = New-FabricTestWorkspace -ParameterFileContent 'find_replace: TEST: "$ENV:AZURE_CLIENT_SECRET $ENV:ACTIONS_ID_TOKEN_REQUEST_TOKEN $ENV:FAB_TOKEN"'
        $configuration = Get-SetupFabricConfiguration -Config @{
            fabric = @{
                workspaces = @(
                    @{ name = 'sales'; path = '..\outside'; workspaceIdEnvironmentVariable = 'PATH'; parameterFile = 'parameter.yml' }
                    @{ name = 'valid-path'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'AZURE_TENANT_ID'; parameterFile = 'parameter.yml' }
                )
            }
        }
        $messages = @(Test-SetupFabricConfiguration -Configuration $configuration -RepositoryRoot $fixture.Root | ForEach-Object Message)
        $messages | Should -Contain "Fabric workspace 'sales' path must remain inside the repository."
        $messages | Should -Contain "Fabric workspace 'sales' workspaceIdEnvironmentVariable 'PATH' is reserved for pipeline credentials or control variables."
        $messages | Should -Contain "Fabric workspace 'valid-path' workspaceIdEnvironmentVariable 'AZURE_TENANT_ID' is reserved for pipeline credentials or control variables."
        $messages | Should -Contain "Fabric workspace 'valid-path' parameter file references reserved environment variable 'AZURE_CLIENT_SECRET'."
        $messages | Should -Contain "Fabric workspace 'valid-path' parameter file references reserved environment variable 'ACTIONS_ID_TOKEN_REQUEST_TOKEN'."
        $messages | Should -Contain "Fabric workspace 'valid-path' parameter file references reserved environment variable 'FAB_TOKEN'."
        $names = @(Get-SetupFabricRuntimeValueRequirement -Configuration $configuration -RepositoryRoot $fixture.Root | ForEach-Object RuntimeName)
        $names | Should -Not -Contain 'PATH'
        $names | Should -Not -Contain 'AZURE_TENANT_ID'
        $names | Should -Not -Contain 'AZURE_CLIENT_SECRET'
        $names | Should -Not -Contain 'ACTIONS_ID_TOKEN_REQUEST_TOKEN'
        $names | Should -Not -Contain 'FAB_TOKEN'
    }

    It 'reports case-variant duplicate and overlapping setup paths on case-insensitive filesystems' -Skip:(-not $IsWindows) {
        $configuration = Get-SetupFabricConfiguration -Config @{
            fabric = @{
                workspaces = @(
                    @{ name = 'one'; path = 'fabric/Sales'; workspaceIdEnvironmentVariable = 'FABRIC_ONE' }
                    @{ name = 'two'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_TWO' }
                )
            }
        }
        $messages = @(Test-SetupFabricConfiguration -Configuration $configuration -RepositoryRoot $TestDrive | ForEach-Object Message)
        $messages | Should -Contain "Fabric workspace 'two' shares path 'fabric/sales' with another workspace."

        $configuration = Get-SetupFabricConfiguration -Config @{
            fabric = @{
                workspaces = @(
                    @{ name = 'one'; path = 'fabric/Sales'; workspaceIdEnvironmentVariable = 'FABRIC_ONE' }
                    @{ name = 'two'; path = 'FABRIC/sales/child'; workspaceIdEnvironmentVariable = 'FABRIC_TWO' }
                )
            }
        }
        $messages = @(Test-SetupFabricConfiguration -Configuration $configuration -RepositoryRoot $TestDrive | ForEach-Object Message)
        $messages | Should -Contain "Fabric workspace 'two' path 'FABRIC/sales/child' overlaps another configured workspace path."
    }

    It 'keeps case-distinct setup paths separate on case-sensitive filesystems' -Skip:$IsWindows {
        $configuration = Get-SetupFabricConfiguration -Config @{
            fabric = @{
                workspaces = @(
                    @{ name = 'one'; path = 'fabric/Sales'; workspaceIdEnvironmentVariable = 'FABRIC_ONE' }
                    @{ name = 'two'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_TWO' }
                )
            }
        }
        @(Test-SetupFabricConfiguration -Configuration $configuration -RepositoryRoot $TestDrive) | Should -HaveCount 0
    }

    It 'renders the Fabric editor form and table with configured rows' {
        Mock Write-Section {}
        $script:fabricEditorSections = @()
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections)
            $null = $Title
            $script:fabricEditorSections = @($MenuSections)
            return [array]::IndexOf($Items, 'Done')
        }
        $configuration = Get-SetupFabricConfiguration -Config (New-FabricTestConfig -ItemTypes @('SemanticModel', 'Report') -Unpublish $false)
        $result = Invoke-SetupFabricEditor -Configuration $configuration -Defaults ([pscustomobject]@{ FabricCliVersion = '1.5.0' }) -HelpDocRelativePath 'docs/usage/powerbi-fabric.md' -HelpRef 'main'
        $script:fabricEditorSections[0].Layout | Should -Be 'Form'
        $script:fabricEditorSections[0].Rows[0].Cells | Should -Be @('Fabric CLI version', '1.5.0 (inherited)')
        $script:fabricEditorSections[1].Columns | Should -Be @('#', 'Workspace', 'Repository path', 'Workspace ID variable', 'Item types', 'Unpublish')
        $script:fabricEditorSections[1].Rows[0].Cells | Should -Be @('1', 'sales', 'fabric/sales', 'FABRIC_WORKSPACE_SALES', 'SemanticModel, Report', 'No')
        $script:fabricEditorSections[1].Rows[0].Actions[0].Name | Should -Be 'Remove'
        $result.Changed | Should -BeFalse
    }

    It 'adds and edits workspaces through the focused setup editor and resets the CLI version' {
        Mock Write-Section {}
        Mock Read-TextWithDefault {
            param($Prompt, $DefaultValue)
            switch -Wildcard ($Prompt) {
                'Fabric CLI version*' { return '--reset--' }
                '*workspace name*' { return 'marketing' }
                '*folder path*' { return 'fabric/marketing' }
                '*workspace GUID*' { return 'FABRIC_WORKSPACE_MARKETING' }
                '*item types*' { return 'SemanticModel, Report' }
                '*Parameter file*' { return 'parameter.yml' }
                default { return $DefaultValue }
            }
        }
        Mock Read-YesNo { $false }
        Mock Select-FromMenu { $null }
        $configuration = Get-SetupFabricConfiguration -Config @{ fabric = @{ workspaces = @(@{ name = 'sales'; path = 'fabric/sales'; workspaceIdEnvironmentVariable = 'FABRIC_WORKSPACE_SALES'; itemTypes = @('Report'); parameterFile = ''; unpublish = $false }) } }
        $added = Invoke-SetupFabricEditor -Configuration $configuration -InitialEditTarget ([pscustomobject]@{ Kind = 'Add' }) -Defaults ([pscustomobject]@{ FabricCliVersion = '1.5.0' }) -HelpDocRelativePath 'docs/usage/powerbi-fabric.md' -HelpRef 'main'
        $added.Configuration.Workspaces.Count | Should -Be 2
        $added.Configuration.Workspaces[1].name | Should -Be 'marketing'
        $added.Configuration.Workspaces[1].itemTypes | Should -Be @('SemanticModel', 'Report')
        $added.Changed | Should -BeTrue

        $withCli = [pscustomobject]@{ FabricCliVersion = '1.5.0'; Workspaces = $added.Configuration.Workspaces; AdditionalFabricSettings = [ordered]@{} }
        Mock Select-FromMenu { return $null }
        $edited = Invoke-SetupFabricEditor -Configuration $withCli -InitialEditTarget ([pscustomobject]@{ Kind = 'CliVersion' }) -Defaults ([pscustomobject]@{ FabricCliVersion = '1.6.0' }) -HelpDocRelativePath 'docs/usage/powerbi-fabric.md' -HelpRef 'main'
        $edited.Configuration.FabricCliVersion | Should -BeNullOrEmpty
    }
}
