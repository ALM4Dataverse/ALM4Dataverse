# Tests in this folder save and restore $global:LASTEXITCODE around native commands. PowerShell
# only defines that variable after a native command runs, so a test file that runs first in a
# fresh process would otherwise fail under Set-StrictMode. Pester dot-sources this file before
# every test container, in sequential, sharded and stand-alone runs.
if (-not (Test-Path variable:global:LASTEXITCODE)) {
    $global:LASTEXITCODE = 0
}
