$setupGitLabBootstrapManifest = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'setup-sources.psd1')

foreach ($relativePath in $setupGitLabBootstrapManifest.GitLabBootstrap) {
    . (Join-Path $PSScriptRoot $relativePath)
}
