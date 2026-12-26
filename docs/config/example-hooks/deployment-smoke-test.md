# Deployment smoke-test verification hook example

Use a `postDeployVerification` hook to check application behavior after the
built-in deployment checks pass. The script below checks a configured health
endpoint and optional target record using platform environment variables. It
is safe to rerun and never prints secret values.

Register the script in guided setup's **Configure assets and hooks** step and add its folder as an asset,
so it is packaged in the build artifact. From the CLI:

```powershell
./alm4d.ps1 hook set postDeployVerification --path hooks/smoke-test.ps1
./alm4d.ps1 asset add hooks
```

Both write these entries to `alm-config.psd1`:

```powershell
hooks = @{
    postDeployVerification = @('hooks/smoke-test.ps1')
}
assets = @('hooks')
```

```powershell
param([hashtable]$Context)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$url = [Environment]::GetEnvironmentVariable('CONTOSO_SMOKE_HEALTH_URL')
if ([string]::IsNullOrWhiteSpace($url)) {
    throw 'Set CONTOSO_SMOKE_HEALTH_URL in the target environment values.'
}

$response = Invoke-WebRequest -Uri $url -Method Get -TimeoutSec 30 -ErrorAction Stop
if ($response.StatusCode -ne 200) {
    throw "Smoke test failed for $($Context.TargetEnvironment.Name): expected HTTP 200, got $($response.StatusCode)."
}

Write-Host "Smoke test passed for $($Context.TargetEnvironment.Name) using build $($Context.BuildIdentity.Version)."
```

Keep checks read-only, fail with an exception so verification fails clearly, and
do not write credentials or identifiers to output. See
`hooks.postDeployVerification` and see the
[Writing hooks](../../usage/writing-hooks.md) guide for the hook context.
