BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')

    $script:workingRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-handshake-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:workingRoot -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $script:workingRoot '.alm4dataverse') -Value 'not a directory'
}

AfterAll {
    Close-SetupWebHost
    Remove-Item -LiteralPath $script:workingRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Optional launcher handshake folder' {
    It 'keeps browser setup running when the handshake folder cannot be created' {
        $createdHost = Initialize-SetupWebHost `
            -Provider 'GitHub' `
            -ProductVersion '1.2.3-test' `
            -Title 'Test setup' `
            -NoBrowser `
            -LauncherWorkingDirectory $script:workingRoot

        $createdHost.NoLauncherHandshake | Should -BeTrue
        $createdHost.StateDirectory | Should -BeNullOrEmpty
        $createdHost.Url | Should -Match '^http://127\.0\.0\.1:\d+/\?token=[0-9a-f]{32}$'
    }
}
