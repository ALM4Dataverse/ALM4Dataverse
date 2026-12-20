BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/rest.ps1')
}

Describe 'Bounded REST helper' {
    BeforeEach {
        Mock Start-Sleep {}
    }

    It 'extracts HTTP status codes from direct and wrapped exceptions' {
        $forbidden = [Microsoft.PowerShell.Commands.HttpResponseException]::new(
            'Forbidden',
            [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Forbidden))
        $record = [System.Management.Automation.ErrorRecord]::new(
            $forbidden, 'Request', [System.Management.Automation.ErrorCategory]::NotSpecified, $null)
        Get-AlmRestErrorStatusCode -ErrorRecord $record | Should -Be 403

        $wrapped = [System.Management.Automation.ErrorRecord]::new(
            [System.Exception]::new('Wrapped', $forbidden), 'Request', [System.Management.Automation.ErrorCategory]::NotSpecified, $null)
        Get-AlmRestErrorStatusCode -ErrorRecord $wrapped | Should -Be 403

        $transport = [System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new('Connection refused'), 'Request', [System.Management.Automation.ErrorCategory]::NotSpecified, $null)
        Get-AlmRestErrorStatusCode -ErrorRecord $transport | Should -BeNullOrEmpty
    }

    It 'classifies transient status codes without retrying other 4xx responses' -ForEach @(
        @{ Status = 408; Transient = $true }
        @{ Status = 429; Transient = $true }
        @{ Status = 500; Transient = $true }
        @{ Status = 502; Transient = $true }
        @{ Status = 503; Transient = $true }
        @{ Status = 504; Transient = $true }
        @{ Status = 400; Transient = $false }
        @{ Status = 401; Transient = $false }
        @{ Status = 403; Transient = $false }
        @{ Status = 404; Transient = $false }
        @{ Status = 409; Transient = $false }
    ) {
        $exception = [Microsoft.PowerShell.Commands.HttpResponseException]::new(
            'Failure',
            [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]$Status))
        $record = [System.Management.Automation.ErrorRecord]::new(
            $exception, 'Request', [System.Management.Automation.ErrorCategory]::NotSpecified, $null)
        Test-AlmTransientRestFailure -ErrorRecord $record | Should -Be $Transient
    }

    It 'retries HTTP 425 transient failures' {
        $script:tooEarlyAttempts = 0
        $tooEarly = [System.Exception]::new('Too Early')
        $tooEarly | Add-Member -NotePropertyName Response -NotePropertyValue ([pscustomobject]@{ StatusCode = 425 })
        Mock Invoke-RestMethod {
            $script:tooEarlyAttempts++
            if ($script:tooEarlyAttempts -eq 1) { throw $tooEarly }
            [pscustomobject]@{ ok = $true }
        }

        $result = Invoke-AlmRestMethod -Uri 'https://api.example.test/items' -TimeoutSec 10

        $result.ok | Should -BeTrue
        $script:tooEarlyAttempts | Should -Be 2
        $record = [System.Management.Automation.ErrorRecord]::new(
            $tooEarly, 'Request', [System.Management.Automation.ErrorCategory]::NotSpecified, $null)
        Test-AlmTransientRestFailure -ErrorRecord $record | Should -BeTrue
    }

    It 'retries transient GET failures a bounded three times with an explicit timeout' {
        $script:attempts = 0
        Mock Invoke-RestMethod {
            $script:attempts++
            if ($script:attempts -lt 3) { throw 'transient transport failure' }
            [pscustomobject]@{ value = 'ok' }
        }

        $result = Invoke-AlmRestMethod -Uri 'https://api.example.test/items' -TimeoutSec 15

        $result.value | Should -Be 'ok'
        $script:attempts | Should -Be 3
        Should -Invoke Invoke-RestMethod -Times 3 -Exactly -ParameterFilter { $TimeoutSec -eq 15 }
        Should -Invoke Start-Sleep -Times 2 -Exactly -ParameterFilter { $Milliseconds -eq 500 }
    }

    It 'throws the original failure after GET retries are exhausted' {
        Mock Invoke-RestMethod { throw 'persistent transport failure' }

        { Invoke-AlmRestMethod -Uri 'https://api.example.test/items' -TimeoutSec 10 -RetryDelayMilliseconds 0 } |
            Should -Throw '*persistent transport failure*'
        Should -Invoke Invoke-RestMethod -Times 3 -Exactly -ParameterFilter { $TimeoutSec -eq 10 }
    }

    It 'does not retry a non-transient GET HTTP failure' {
        $exception = [Microsoft.PowerShell.Commands.HttpResponseException]::new(
            'Forbidden',
            [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Forbidden))
        Mock Invoke-RestMethod { throw $exception }

        { Invoke-AlmRestMethod -Uri 'https://api.example.test/items' -TimeoutSec 10 } |
            Should -Throw '*Forbidden*'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly
    }

    It 'does not retry non-idempotent mutations by default' {
        Mock Invoke-RestMethod { throw 'mutation transport failure' }

        { Invoke-AlmRestMethod -Uri 'https://api.example.test/items/1' -Method Patch -Body '{}' -ContentType 'application/json' -TimeoutSec 10 } |
            Should -Throw '*mutation transport failure*'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Patch' -and $TimeoutSec -eq 10 -and $ContentType -eq 'application/json' -and $Body -eq '{}'
        }
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }

    It 'allows a token POST to opt into bounded retries' {
        $script:tokenAttempts = 0
        Mock Invoke-RestMethod {
            $script:tokenAttempts++
            if ($script:tokenAttempts -lt 3) { throw 'token endpoint unavailable' }
            [pscustomobject]@{ access_token = 'token-value' }
        }

        $token = Invoke-AlmRestMethod -Uri 'https://login.example.test/token' -Method Post -MaximumAttempts 3 -TimeoutSec 20

        $token.access_token | Should -Be 'token-value'
        $script:tokenAttempts | Should -Be 3
        Should -Invoke Invoke-RestMethod -Times 3 -Exactly -ParameterFilter { $TimeoutSec -eq 20 }
    }

    It 'preserves JSON arrays returned by the endpoint' {
        Mock Invoke-RestMethod { , @([pscustomobject]@{ id = 1 }, [pscustomobject]@{ id = 2 }) }

        $result = Invoke-AlmRestMethod -Uri 'https://api.example.test/items' -TimeoutSec 10

        $result.GetType().FullName | Should -Be 'System.Object[]'
        @($result).Count | Should -Be 2
    }
}
