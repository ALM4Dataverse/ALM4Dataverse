Describe 'Setup command resolution' {
    # Other suites load pipelines/scripts/common.ps1 as well, which hides a setup call
    # to a function that setup itself never loads. Compare the calls with exactly the
    # sources each entrypoint loads.
    It '<EntryPoint> calls only functions and parameters that its own sources define' -ForEach @(
        @{ EntryPoint = 'setup-azdo.ps1'; Platform = 'AzDo' }
        @{ EntryPoint = 'setup-github.ps1'; Platform = 'GitHub' }
        @{ EntryPoint = 'setup-gitlab.ps1'; Platform = 'GitLab' }
    ) {
        $repoRoot = Split-Path $PSScriptRoot -Parent
        $setupRoot = Join-Path $repoRoot 'setup'
        $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $setupRoot 'setup-sources.psd1')
        $platformSources = @($manifest["${Platform}Bootstrap"]) + @($manifest[$Platform])
        $getAst = {
            param($Path)
            [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path -LiteralPath $Path).Path, [ref]$null, [ref]$null)
        }
        $getFunctions = {
            param($Ast)
            $Ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
        }

        $platformAsts = @(@($platformSources | ForEach-Object { Join-Path $setupRoot $_ }) + (Join-Path $repoRoot $EntryPoint) | ForEach-Object { & $getAst $_ })
        $commonAsts = @($manifest.Common | ForEach-Object { & $getAst (Join-Path $setupRoot $_) })

        $parametersByFunction = @{}
        foreach ($function in @($platformAsts + $commonAsts | ForEach-Object { & $getFunctions $_ })) {
            $declared = if ($function.Body.ParamBlock) { $function.Body.ParamBlock.Parameters } else { $function.Parameters }
            $names = @($declared | Where-Object { $_ } | ForEach-Object { $_.Name.VariablePath.UserPath })
            if (-not $parametersByFunction.ContainsKey($function.Name)) { $parametersByFunction[$function.Name] = [System.Collections.Generic.List[string]]::new() }
            $parametersByFunction[$function.Name].AddRange([string[]]$names)
        }
        $runtimeFunctions = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'pipelines/scripts') -Filter '*.ps1' | ForEach-Object { & $getFunctions (& $getAst $_.FullName) } | ForEach-Object { $_.Name })
        $runtimeOnly = [System.Collections.Generic.HashSet[string]]::new([string[]]$runtimeFunctions, [System.StringComparer]::OrdinalIgnoreCase)
        $runtimeOnly.ExceptWith([string[]]$parametersByFunction.Keys)
        $commonParameters = @([System.Management.Automation.PSCmdlet]::CommonParameters) + @([System.Management.Automation.PSCmdlet]::OptionalCommonParameters)

        $problems = foreach ($ast in $platformAsts) {
            foreach ($call in $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true)) {
                $name = $call.GetCommandName()
                if ([string]::IsNullOrEmpty($name)) { continue }
                $location = "$(Split-Path -Leaf $call.Extent.File):$($call.Extent.StartLineNumber)"
                if ($runtimeOnly.Contains($name)) { "$location calls '$name', which setup does not load."; continue }
                if (-not $parametersByFunction.ContainsKey($name)) { continue }
                $accepted = @($parametersByFunction[$name]) + $commonParameters
                foreach ($parameter in @($call.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] })) {
                    if (@($accepted | Where-Object { $_ -like "$($parameter.ParameterName)*" }).Count -eq 0) { "$location passes unknown parameter '-$($parameter.ParameterName)' to '$name'." }
                }
            }
        }
        $parametersByFunction.Count | Should -BeGreaterThan 100
        @($problems) | Should -BeNullOrEmpty
    }
}
