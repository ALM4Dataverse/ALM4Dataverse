# Tests in this folder save and restore $global:LASTEXITCODE around native commands. PowerShell
# only defines that variable after a native command runs, so a test file that runs first in a
# fresh process would otherwise fail under Set-StrictMode. Pester dot-sources this file before
# every test container, in sequential, sharded and stand-alone runs.
if (-not (Test-Path variable:global:LASTEXITCODE)) {
    $global:LASTEXITCODE = 0
}

# Install the shared Spectre test substitute before any test container runs. A CLR type cannot
# be replaced after it loads, so a container that exercised console rendering before the fake
# was installed would otherwise force later containers to use the real package and lose the
# Output/Actions test hooks.
. (Join-Path (Split-Path -Parent $PSCommandPath) 'helpers/SpectreTestTypes.ps1')
Add-TestSpectreType
