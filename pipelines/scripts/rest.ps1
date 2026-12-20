<#
.SYNOPSIS
    Shared bounded HTTP helpers for pipeline REST calls.
.DESCRIPTION
    Dot-source this file for Invoke-AlmRestMethod and its transient-failure
    classifier. Every request has an explicit timeout and a small bounded retry
    for idempotent reads; non-idempotent mutations default to one attempt.
#>

function Get-AlmRestErrorStatusCode {
    <#
    .SYNOPSIS
        Reads an HTTP status code from an error record's exception chain.
    .DESCRIPTION
        Walks Response.StatusCode on the exception and its inner exceptions,
        accepting enum or numeric status values. Returns $null for transport,
        timeout or synthetic failures without an HTTP response so callers can
        treat them as retryable.
    .PARAMETER ErrorRecord
        Error record returned by Invoke-RestMethod.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]$ErrorRecord
    )

    $exception = $ErrorRecord.Exception
    while ($null -ne $exception) {
        $responseProperty = $exception.PSObject.Properties['Response']
        if ($null -ne $responseProperty -and $null -ne $responseProperty.Value) {
            $response = $responseProperty.Value
            $statusProperty = $response.PSObject.Properties['StatusCode']
            if ($null -ne $statusProperty -and $null -ne $statusProperty.Value) {
                $status = $statusProperty.Value
                if ($status -is [System.Enum]) { return [int]$status }
                $parsedStatus = 0
                if ([int]::TryParse([string]$status, [ref]$parsedStatus)) { return $parsedStatus }
            }
        }
        $innerProperty = $exception.PSObject.Properties['InnerException']
        $exception = if ($null -ne $innerProperty) { $innerProperty.Value } else { $null }
    }
    return $null
}

function Test-AlmTransientRestFailure {
    <#
    .SYNOPSIS
        Decides whether a failed REST call is safe to retry.
    .DESCRIPTION
        Network and timeout failures without an HTTP response are transient.
        HTTP 408, 425, 429 and 5xx gateway/server availability responses are
        transient. Authorization, validation and other 4xx responses are not.
    .PARAMETER ErrorRecord
        Error record returned by Invoke-RestMethod.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]$ErrorRecord
    )

    $statusCode = Get-AlmRestErrorStatusCode -ErrorRecord $ErrorRecord
    if ($null -eq $statusCode) { return $true }
    return $statusCode -in @(408, 425, 429, 500, 502, 503, 504)
}

function Invoke-AlmRestMethod {
    <#
    .SYNOPSIS
        Invokes Invoke-RestMethod with a timeout and bounded transient retry.
    .DESCRIPTION
        Always passes TimeoutSec so a stalled HTTP call fails before the job
        timeout. GET and HEAD default to three total attempts for idempotent
        reads; other methods default to one attempt so mutations are never
        replayed implicitly. A token endpoint POST may opt in with
        MaximumAttempts because requesting a token has no external mutation.
        Non-transient HTTP responses fail immediately. Preserves array results
        as arrays for callers that enumerate JSON array responses.
    .PARAMETER Uri
        Absolute request URI.
    .PARAMETER Method
        HTTP method; defaults to GET.
    .PARAMETER Headers
        Optional request headers.
    .PARAMETER ContentType
        Optional request content type.
    .PARAMETER Body
        Optional request body.
    .PARAMETER TimeoutSec
        Per-attempt timeout in seconds; defaults to 30.
    .PARAMETER MaximumAttempts
        Total attempts from 1 to 10; 0 selects three for GET/HEAD and one otherwise.
    .PARAMETER RetryDelayMilliseconds
        Delay between transient retry attempts; defaults to 500 ms.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter()][ValidateSet('Get', 'Head', 'Post', 'Put', 'Patch', 'Delete')][string]$Method = 'Get',
        [Parameter()][AllowNull()][hashtable]$Headers,
        [Parameter()][AllowNull()][string]$ContentType,
        [Parameter()][AllowNull()]$Body,
        [Parameter()][ValidateRange(1, 2147483647)][int]$TimeoutSec = 30,
        [Parameter()][ValidateRange(0, 10)][int]$MaximumAttempts = 0,
        [Parameter()][ValidateRange(0, 60000)][int]$RetryDelayMilliseconds = 500
    )

    $attempts = if ($MaximumAttempts -gt 0) {
        $MaximumAttempts
    }
    elseif ($Method -in @('Get', 'Head')) {
        3
    }
    else {
        1
    }

    $parameters = @{
        Uri         = $Uri
        Method      = $Method
        TimeoutSec  = $TimeoutSec
        ErrorAction = 'Stop'
    }
    if ($PSBoundParameters.ContainsKey('Headers')) { $parameters['Headers'] = $Headers }
    if ($PSBoundParameters.ContainsKey('ContentType')) { $parameters['ContentType'] = $ContentType }
    if ($PSBoundParameters.ContainsKey('Body')) { $parameters['Body'] = $Body }

    $attempt = 1
    while ($true) {
        try {
            return Invoke-RestMethod @parameters
        }
        catch {
            $lastError = $_
            if ($attempt -ge $attempts -or -not (Test-AlmTransientRestFailure -ErrorRecord $_)) {
                throw $lastError
            }
            if ($RetryDelayMilliseconds -gt 0) {
                Start-Sleep -Milliseconds $RetryDelayMilliseconds
            }
            $attempt++
        }
    }
}
