BeforeAll {
    . (Join-Path (Split-Path $PSScriptRoot -Parent) 'pipelines/scripts/common.ps1')
    function az {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester replaces this command.')]
        param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
    }
    function bicep {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester replaces this command.')]
        param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
    }
}

Describe 'Bicep infrastructure deployment' {
    BeforeEach {
        Set-Content -LiteralPath (Join-Path $TestDrive 'main.bicep') -Value '// compiled by the mock'
        $script:template = @{
            '$schema' = 'https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#'
            contentVersion = '1.0.0.0'
            parameters = @{}
            resources = @()
        }
        $script:deployments = [System.Collections.Generic.List[object]]::new()
        $script:deploymentExit = 0
        $script:compileExit = 0
        $script:emitSecretDiagnostic = $false
        $script:throwDeployment = $false
        $script:throwCompile = $false
        $script:module = [pscustomobject]@{
            Type = 'bicep'
            IsPath = $true
            Source = 'main.bicep'
            Scope = @{ type = 'subscription'; subscriptionId = 'example'; location = 'westus' }
            Parameters = [ordered]@{}
        }
        Mock bicep {
            param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
            if ($Arguments[0] -ne 'build' -or $Arguments[-1] -ne '--stdout') { throw 'Unexpected Bicep invocation.' }
            if ($script:throwCompile) { throw 'example-secret' }
            $global:LASTEXITCODE = $script:compileExit
            $script:template | ConvertTo-Json -Depth 100 -Compress
        }
        Mock az {
            param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
            $file = $Arguments[[array]::IndexOf($Arguments, '--parameters') + 1].Substring(1)
            $templateFile = $Arguments[[array]::IndexOf($Arguments, '--template-file') + 1]
            $script:deployments.Add([pscustomobject]@{
                Arguments = $Arguments
                File = $file
                TemplateFile = $templateFile
                Parameters = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
                Mode = if (-not $IsWindows) { [System.IO.File]::GetUnixFileMode($file) } else { $null }
                Acl = if ($IsWindows) { Get-Acl -LiteralPath $file } else { $null }
            })
            if ($script:throwDeployment) { throw 'example-secret' }
            $global:LASTEXITCODE = $script:deploymentExit
            if ($script:emitSecretDiagnostic) {
                Write-Error 'example-secret' -ErrorAction Continue
                Write-Output 'example-secret'
            }
        }
    }

    It 'preserves declared types, literal strings, secure values, and default omission' {
        $script:template.parameters = @{
            count = @{ type = 'int' }
            enabled = @{ type = 'bool' }
            list = @{ type = 'array' }
            settings = @{ type = 'object' }
            text = @{ type = 'string' }
            secret = @{ type = 'secureString' }
            secretObject = @{ type = 'secureObject' }
            defaulted = @{ type = 'int'; defaultValue = 9 }
            viaRef = @{ '$ref' = '#/definitions/example' }
            nullable = @{ type = 'int'; nullable = $true }
        }
        $script:template.definitions = @{ example = @{ type = 'array' } }
        $script:module.Parameters = [ordered]@{
            count = '-42'; enabled = 'false'; list = '[1,true,{"x":[2]}]'; settings = '{"nested":{"a":1}}'
            text = 'true'; secret = 'example-secret'; secretObject = '{"token":"example-secret"}'; viaRef = '[]'; nullable = 'null'
        }
        $output = @(Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) 6>&1)
        $output.Count | Should -Be 0
        $p = $script:deployments[0].Parameters.parameters
        $p.count.value | Should -BeOfType [long]
        $p.count.value | Should -Be -42
        $p.enabled.value | Should -BeOfType [bool]
        $p.enabled.value | Should -BeFalse
        $p.list.value | Should -HaveCount 3
        $p.list.value[2].x[0] | Should -Be 2
        $p.settings.value.nested.a | Should -Be 1
        $p.text.value | Should -Be 'true'
        $p.secret.value | Should -Be 'example-secret'
        $p.secretObject.value.token | Should -Be 'example-secret'
        $p.viaRef.value | Should -HaveCount 0
        $p.nullable.value | Should -BeNullOrEmpty
        $p.Contains('defaulted') | Should -BeFalse
        if (-not $IsWindows) { $script:deployments[0].Mode.ToString() | Should -Be 'UserWrite, UserRead' }
        else {
            $acl = $script:deployments[0].Acl
            $acl.AreAccessRulesProtected | Should -BeTrue
            $rules = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
            $rules | Should -HaveCount 1
            $rules[0].IdentityReference | Should -Be ([System.Security.Principal.WindowsIdentity]::GetCurrent().User)
            $rules[0].IsInherited | Should -BeFalse
        }
        Test-Path -LiteralPath $script:deployments[0].File | Should -BeFalse
        Test-Path -LiteralPath $script:deployments[0].TemplateFile | Should -BeFalse
        $script:deployments[0].Arguments | Should -Contain '--output'
        $script:deployments[0].Arguments | Should -Contain 'none'
    }

    It 'rejects invalid <Type> JSON without disclosing the value' -TestCases @(
        @{ Type = 'int'; Value = '1.5' }
        @{ Type = 'int'; Value = '9223372036854775808' }
        @{ Type = 'bool'; Value = 'True' }
        @{ Type = 'array'; Value = '{}' }
        @{ Type = 'object'; Value = '[]' }
        @{ Type = 'secureObject'; Value = '{"secret":"example-secret",}' }
        @{ Type = 'object'; Value = 'null' }
    ) {
        param($Type, $Value)
        $script:template.parameters = @{ item = @{ type = $Type } }
        $script:module.Parameters = @{ item = $Value }
        $message = try { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module); '' } catch { $_.ToString() }
        $message | Should -BeLike "*parameter 'item' must be a valid JSON $Type value*"
        $message | Should -Not -Match 'example-secret'
        $script:deployments.Count | Should -Be 0
    }

    It 'rejects unknown and missing parameters and unsupported references' {
        $script:template.parameters = @{ required = @{ type = 'string' } }
        $script:module.Parameters = @{ unknown = 'example-secret' }
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw "*parameter 'unknown'*not uniquely declared*"
        $script:module.Parameters = @{}
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw "*required parameter 'required'*"
        $script:template.parameters.required = @{ '$ref' = '#/definitions/missing' }
        $script:module.Parameters = @{ required = 'example-secret' }
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw '*unresolved type reference*'
        $script:template.definitions = @{ cyclic = @{ '$ref' = '#/definitions/cyclic' } }
        $script:template.parameters.required = @{ '$ref' = '#/definitions/cyclic' }
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw '*unsupported type reference*'
    }

    It 'honors nullable type references' {
        $script:template.parameters = @{ item = @{ '$ref' = '#/definitions/example'; nullable = $true } }
        $script:template.definitions = @{ example = @{ type = 'object' } }
        $script:module.Parameters = @{ item = 'null' }
        Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module)
        $script:deployments[0].Parameters.parameters.item.value | Should -BeNullOrEmpty
    }

    It 'rejects unsupported and malformed parameter declarations' {
        $script:template.parameters = @{ item = @{ type = 'unsupported' } }
        $script:module.Parameters = @{ item = 'example-secret' }
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw '*unsupported ARM type*'
        $script:template.parameters = @{ item = 'invalid' }
        $script:module.Parameters = @{}
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw '*invalid declaration*'
        $script:template.parameters = @('invalid')
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw '*invalid ARM template*'
        $script:deployments.Count | Should -Be 0
    }

    It 'uses stable deployment names per location at non-resource-group scopes' {
        Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module)
        $script:module.Scope.location = ' EASTUS '
        Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module)
        $script:module.Scope.location = 'eastus'
        Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module)
        $names = @($script:deployments | ForEach-Object { $_.Arguments[[array]::IndexOf($_.Arguments, '--name') + 1] })
        $names[0] | Should -Not -Be $names[1]
        $names[1] | Should -Be $names[2]
        $script:module.Scope = @{ type = 'resourceGroup'; subscriptionId = 'example'; resourceGroup = 'example' }
        Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module)
        $script:deployments[3].Arguments | Should -Contain 'alm4dataverse-1'
    }

    It 'passes management-group and tenant scope arguments' {
        $script:module.Scope = @{ type = 'managementGroup'; managementGroupId = 'example'; location = 'eastus' }
        Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module)
        $script:deployments[0].Arguments | Should -Contain 'mg'
        $script:deployments[0].Arguments | Should -Contain '--management-group-id'
        $script:deployments[0].Arguments | Should -Contain 'example'
        $script:module.Scope = @{ type = 'tenant'; location = 'eastus' }
        Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module)
        $script:deployments[1].Arguments | Should -Contain 'tenant'
        $script:deployments[1].Arguments | Should -Contain '--location'
        $script:deployments[1].Arguments | Should -Not -Contain '--subscription'
    }

    It 'accepts a module directory and rejects missing templates' {
        $directory = Join-Path $TestDrive 'infrastructure'
        New-Item -ItemType Directory -Path $directory | Out-Null
        $script:module.Source = 'infrastructure'
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw '*exactly one main.bicep*'
        Set-Content -LiteralPath (Join-Path $directory 'main.bicep') -Value '// mock'
        Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module)
        $script:deployments.Count | Should -Be 1
        $script:module.Source = 'missing-file.bicep'
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw '*template*not found*'
    }

    It 'cleans files and suppresses diagnostics when deployment fails' {
        $script:template.parameters = @{ password = @{ type = 'secureString' } }
        $script:module.Parameters = @{ password = 'example-secret' }
        $script:deploymentExit = 1
        $script:emitSecretDiagnostic = $true
        $output = @(try { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) 2>&1 } catch { $_.ToString() })
        $output | Should -HaveCount 1
        $output[0] | Should -BeLike '*deployment failed with exit code 1*'
        $output[0] | Should -Not -Match 'example-secret'
        Test-Path -LiteralPath $script:deployments[0].File | Should -BeFalse
        Test-Path -LiteralPath $script:deployments[0].TemplateFile | Should -BeFalse
    }

    It 'fails closed on compilation failure or malformed output' {
        $script:compileExit = 1
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw '*compilation failed*'
        $script:compileExit = 0
        $script:template = 'not a template'
        { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) } | Should -Throw '*invalid ARM template*'
    }

    It 'cleans the partial parameter file after invalid input without logging its value' {
        $script:removedFiles = [System.Collections.Generic.List[string]]::new()
        Mock Remove-Item {
            param($LiteralPath)
            $script:removedFiles.Add($LiteralPath)
            [System.IO.File]::Delete($LiteralPath)
        }
        $script:template.parameters = @{ secret = @{ type = 'secureObject' } }
        $script:module.Parameters = @{ secret = '{"example-secret":' }
        $output = @(try { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) 2>&1 } catch { $_.ToString() })
        $output | Should -HaveCount 1
        $output[0] | Should -BeLike '*valid JSON secureObject value*'
        $output[0] | Should -Not -Match 'example-secret'
        $script:removedFiles | Should -HaveCount 1
        Test-Path -LiteralPath $script:removedFiles[0] | Should -BeFalse
        $script:deployments.Count | Should -Be 0
    }

    It 'cleans both files and hides exceptions when the deployment CLI cannot start' {
        $script:template.parameters = @{ secret = @{ type = 'secureString' } }
        $script:module.Parameters = @{ secret = 'example-secret' }
        $script:throwDeployment = $true
        $output = @(try { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) 2>&1 } catch { $_.ToString() })
        $output | Should -HaveCount 1
        $output[0] | Should -BeLike '*deployment could not be started*'
        $output[0] | Should -Not -Match 'example-secret'
        Test-Path -LiteralPath $script:deployments[0].File | Should -BeFalse
        Test-Path -LiteralPath $script:deployments[0].TemplateFile | Should -BeFalse
    }

    It 'hides exceptions when the Bicep compiler cannot start' {
        $script:throwCompile = $true
        $output = @(try { Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module) 2>&1 } catch { $_.ToString() })
        $output | Should -HaveCount 1
        $output[0] | Should -BeLike '*compilation could not be started*'
        $output[0] | Should -Not -Match 'example-secret'
        $script:deployments.Count | Should -Be 0
    }

    It 'handles a compiled template without parameters under strict mode' {
        $script:template.Remove('parameters')
        & {
            Set-StrictMode -Version Latest
            Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($script:module)
        }
        $script:deployments[0].Parameters.parameters.Count | Should -Be 0
    }

    It 'keeps configured module indexes when modules deploy separately' {
        Set-Content -LiteralPath (Join-Path $TestDrive 'first.bicep') -Value '// first'
        Set-Content -LiteralPath (Join-Path $TestDrive 'second.bicep') -Value '// second'
        $savedSubscription = $env:ALM4DATAVERSE_TEST_MODULE_SUBSCRIPTION
        try {
            $env:ALM4DATAVERSE_TEST_MODULE_SUBSCRIPTION = 'example-subscription'
            $modules = @(Get-AlmModuleConfiguration -Config @{
                    modules = @(
                        @{ type = 'bicep'; path = 'first.bicep'; scope = @{ type = 'subscription'; subscriptionId = 'ALM4DATAVERSE_TEST_MODULE_SUBSCRIPTION'; location = 'westus' } }
                        @{ type = 'bicep'; path = 'second.bicep'; scope = @{ type = 'subscription'; subscriptionId = 'ALM4DATAVERSE_TEST_MODULE_SUBSCRIPTION'; location = 'westus' } }
                    )
                })
            $modules[0].ModuleIndex | Should -Be 1
            $modules[1].ModuleIndex | Should -Be 2
            Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($modules[1])
            Invoke-AlmInfrastructureModule -BaseDirectory $TestDrive -Modules @($modules[0])
            $names = @($script:deployments | ForEach-Object {
                    $index = [array]::IndexOf($_.Arguments, '--name')
                    [string]$_.Arguments[$index + 1]
                })
            $names[0] | Should -Match '^alm4dataverse-2-'
            $names[1] | Should -Match '^alm4dataverse-1-'
            $names[0] | Should -Not -Be $names[1]
        }
        finally {
            $env:ALM4DATAVERSE_TEST_MODULE_SUBSCRIPTION = $savedSubscription
        }
    }
}
