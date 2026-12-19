Describe 'Copilot sidecar package' {
    It 'passes the Node sidecar test suite when Node.js is available' {
        $nodeCommand = Get-Command node -ErrorAction SilentlyContinue
        if (-not $nodeCommand) {
            Set-ItResult -Skipped -Because 'Node.js is not available on PATH.'
            return
        }

        $repoRoot = Split-Path $PSScriptRoot -Parent
        $sidecarRoot = Join-Path $repoRoot 'setup/copilot'
        $savedExitCode = $global:LASTEXITCODE
        try {
            Push-Location -LiteralPath $sidecarRoot
            try {
                & $nodeCommand.Source --test
                $sidecarExitCode = $LASTEXITCODE
            }
            finally {
                Pop-Location
            }
        }
        finally {
            $global:LASTEXITCODE = $savedExitCode
        }

        $sidecarExitCode | Should -Be 0
    }
}
