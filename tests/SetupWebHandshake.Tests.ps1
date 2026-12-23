BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'tests/helpers/SpectreTestTypes.ps1')
    Add-TestSpectreType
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

Describe 'Remote browser access' {
    BeforeEach {
        Close-SetupWebHost
    }

    It 'discovers a browser address without relying on the Windows networking cmdlet' {
        Get-SetupRemoteBrowserHostName | Should -Match '^\d{1,3}(?:\.\d{1,3}){3}$'
    }

    It 'rejects invalid remote addresses before starting a listener' {
        {
            Initialize-SetupWebHost `
                -Provider 'GitHub' `
                -NoBrowser `
                -AllowRemoteConnections `
                -RemoteAddress 'not-an-ip'
        } | Should -Throw "*RemoteAddress 'not-an-ip' must be a valid IPv4 address.*"

        Get-SetupWebHost | Should -BeNullOrEmpty
    }

    It 'rejects plaintext remote access before starting a listener' {
        {
            Initialize-SetupWebHost `
                -Provider 'GitHub' `
                -NoBrowser `
                -AllowRemoteConnections `
                -RemoteAddress '192.0.2.1'
        } | Should -Throw '*Direct remote HTTP browser setup is disabled*'

        Get-SetupWebHost | Should -BeNullOrEmpty
    }
}
