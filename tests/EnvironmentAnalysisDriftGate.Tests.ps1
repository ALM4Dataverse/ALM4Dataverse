BeforeAll {
    $script:repositoryRoot = Split-Path -Parent $PSScriptRoot
    $script:driftGateScript = Join-Path $script:repositoryRoot 'pipelines/scripts/assert-environment-analysis-drift.ps1'
}

Describe 'Environment analysis drift gate' {
    It 'passes when the report has no confirmed drift' {
        $reportPath = Join-Path $TestDrive 'no-drift.json'
        Set-Content -LiteralPath $reportPath -Value '{"Drift":{"ConfirmedFindingCount":0}}'

        { & $script:driftGateScript -ReportPath $reportPath } | Should -Not -Throw
    }

    It 'fails when the report has confirmed drift findings' {
        $reportPath = Join-Path $TestDrive 'drift.json'
        Set-Content -LiteralPath $reportPath -Value '{"Drift":{"ConfirmedFindingCount":2}}'

        { & $script:driftGateScript -ReportPath $reportPath } | Should -Throw '*2 confirmed drift finding(s)*'
    }

    It 'fails when the report does not include a drift count' {
        $reportPath = Join-Path $TestDrive 'missing-drift.json'
        Set-Content -LiteralPath $reportPath -Value '{"DeploymentImpact":{}}'

        { & $script:driftGateScript -ReportPath $reportPath } | Should -Throw '*Drift.ConfirmedFindingCount*'
    }

    It 'fails when the report file is missing' {
        $reportPath = Join-Path $TestDrive 'missing-report.json'

        { & $script:driftGateScript -ReportPath $reportPath } | Should -Throw '*report was not created*'
    }

    It 'fails when the report contains an invalid negative count' {
        $reportPath = Join-Path $TestDrive 'invalid-count.json'
        Set-Content -LiteralPath $reportPath -Value '{"Drift":{"ConfirmedFindingCount":-1}}'

        { & $script:driftGateScript -ReportPath $reportPath } | Should -Throw '*invalid confirmed drift count*'
    }
}
