$setupGitLabManifest = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'setup-sources.psd1')

foreach ($relativePath in $setupGitLabManifest.GitLab) {
    . (Join-Path $PSScriptRoot $relativePath)
}
