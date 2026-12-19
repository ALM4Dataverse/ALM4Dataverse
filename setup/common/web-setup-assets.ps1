# Shared library: dot-sourced by setup-common.ps1 and embedded into release installers.
# The browser assets are embedded so released setup installers remain a single file.
function Get-SetupWebUiAsset {
    <#
    .SYNOPSIS
        Returns one of the embedded setup web UI assets as text.
    .PARAMETER Name
        Embedded asset name. Logo bytes have a separate helper because they are binary.
    .OUTPUTS
        System.String. UTF-8 text for the requested asset.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('index.html', 'app.css', 'app.js')][string]$Name
    )

    switch ($Name) {
        'index.html' { return $script:SetupWebUiHtml }
        'app.css' { return $script:SetupWebUiCss }
        'app.js' { return $script:SetupWebUiJavaScript }
    }
}

function Get-SetupWebLogo {
    <#
    .SYNOPSIS
        Decodes the embedded product logo.
    .DESCRIPTION
        The constant is a copy of the repository logo.png kept for standalone installers.
        Tests compare the decoded bytes with logo.png so the two cannot drift silently.
    .OUTPUTS
        System.Byte[]. PNG image content.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'The unary comma preserves one byte array object; the declared element type is intentional.')]
    [CmdletBinding()]
    [OutputType([byte[]])]
    param()

    return ,([Convert]::FromBase64String(($script:SetupWebLogoBase64 -replace '\s', '')))
}

$script:SetupWebUiHtml = @'
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <meta name="color-scheme" content="light" />
  <title>ALM4Dataverse Setup</title>
  <link rel="icon" href="logo.png" />
  <link rel="stylesheet" href="app.css" />
</head>
<body>
  <svg xmlns="http://www.w3.org/2000/svg" style="display:none" aria-hidden="true">
    <defs>
      <linearGradient id="github-copilot-colour" x1="0%" y1="0%" x2="100%" y2="100%">
        <stop offset="0%" stop-color="#58a6ff"/>
        <stop offset="48%" stop-color="#a371f7"/>
        <stop offset="100%" stop-color="#f778ba"/>
      </linearGradient>
    </defs>
    <!--
      Icons: Lucide v1.91.0 (https://lucide.dev), ISC license.
      Custom GitHub Copilot brand mark uses the same 24x24 view box.
      Embedded locally so setup works offline and under the loopback CSP.
      Keep symbol IDs stable: setup JavaScript refers to them with icon('<name>').
      To update, follow docs/maintainers.md#icon-set.
    -->
    <symbol id="icon-check" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M20 6 9 17l-5-5" />
    </symbol>
    <symbol id="icon-dismiss" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M18 6 6 18" />
      <path d="m6 6 12 12" />
    </symbol>
    <symbol id="icon-github-copilot" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M23.922 16.997C23.061 18.492 18.063 22.02 12 22.02 5.937 22.02.939 18.492.078 16.997A.641.641 0 0 1 0 16.741v-2.869a.883.883 0 0 1 .053-.22c.372-.935 1.347-2.292 2.605-2.656.167-.429.414-1.055.644-1.517a10.098 10.098 0 0 1-.052-1.086c0-1.331.282-2.499 1.132-3.368.397-.406.89-.717 1.474-.952C7.255 2.937 9.248 1.98 11.978 1.98c2.731 0 4.767.957 6.166 2.093.584.235 1.077.546 1.474.952.85.869 1.132 2.037 1.132 3.368 0 .368-.014.733-.052 1.086.23.462.477 1.088.644 1.517 1.258.364 2.233 1.721 2.605 2.656a.841.841 0 0 1 .053.22v2.869a.641.641 0 0 1-.078.256Zm-11.75-5.992h-.344a4.359 4.359 0 0 1-.355.508c-.77.947-1.918 1.492-3.508 1.492-1.725 0-2.989-.359-3.782-1.259a2.137 2.137 0 0 1-.085-.104L4 11.746v6.585c1.435.779 4.514 2.179 8 2.179 3.486 0 6.565-1.4 8-2.179v-6.585l-.098-.104s-.033.045-.085.104c-.793.9-2.057 1.259-3.782 1.259-1.59 0-2.738-.545-3.508-1.492a4.359 4.359 0 0 1-.355-.508Zm2.328 3.25c.549 0 1 .451 1 1v2c0 .549-.451 1-1 1-.549 0-1-.451-1-1v-2c0-.549.451-1 1-1Zm-5 0c.549 0 1 .451 1 1v2c0 .549-.451 1-1 1-.549 0-1-.451-1-1v-2c0-.549.451-1 1-1Zm3.313-6.185c.136 1.057.403 1.913.878 2.497.442.544 1.134.938 2.344.938 1.573 0 2.292-.337 2.657-.751.384-.435.558-1.15.558-2.361 0-1.14-.243-1.847-.705-2.319-.477-.488-1.319-.862-2.824-1.025-1.487-.161-2.192.138-2.533.529-.269.307-.437.808-.438 1.578v.021c0 .265.021.562.063.893Zm-1.626 0c.042-.331.063-.628.063-.894v-.02c-.001-.77-.169-1.271-.438-1.578-.341-.391-1.046-.69-2.533-.529-1.505.163-2.347.537-2.824 1.025-.462.472-.705 1.179-.705 2.319 0 1.211.175 1.926.558 2.361.365.414 1.084.751 2.657.751 1.21 0 1.902-.394 2.344-.938.475-.584.742-1.44.878-2.497Z" fill="url(#github-copilot-colour)" stroke="none"/>
    </symbol>
    <symbol id="icon-model" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M9.937 15.5A2 2 0 0 0 8.5 14.063l-6.135-1.582a.5.5 0 0 1 0-.962L8.5 9.936A2 2 0 0 0 9.937 8.5l1.582-6.135a.5.5 0 0 1 .963 0L14.063 8.5A2 2 0 0 0 15.5 9.937l6.135 1.581a.5.5 0 0 1 0 .964L15.5 14.063a2 2 0 0 0-1.437 1.437l-1.582 6.135a.5.5 0 0 1-.963 0z" />
      <path d="M20 3v4" />
      <path d="M22 5h-4" />
      <path d="M4 17v2" />
      <path d="M5 18H3" />
    </symbol>
    <symbol id="icon-info" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <circle cx="12" cy="12" r="10" />
      <path d="M12 16v-4" />
      <path d="M12 8h.01" />
    </symbol>
    <symbol id="icon-sun" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <circle cx="12" cy="12" r="4" />
      <path d="M12 2v2" />
      <path d="M12 20v2" />
      <path d="m4.93 4.93 1.41 1.41" />
      <path d="m17.66 17.66 1.41 1.41" />
      <path d="M2 12h2" />
      <path d="M20 12h2" />
      <path d="m6.34 17.66-1.41 1.41" />
      <path d="m19.07 4.93-1.41 1.41" />
    </symbol>
    <symbol id="icon-moon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M20.985 12.486a9 9 0 1 1-9.473-9.472c.405-.022.617.46.402.803a6 6 0 0 0 8.268 8.268c.344-.215.825-.004.803.401" />
    </symbol>
    <symbol id="icon-repo" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M18 19a5 5 0 0 1-5-5v8" />
      <path d="M9 20H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h3.9a2 2 0 0 1 1.69.9l.81 1.2a2 2 0 0 0 1.67.9H20a2 2 0 0 1 2 2v5" />
      <circle cx="13" cy="12" r="2" />
      <circle cx="20" cy="19" r="2" />
    </symbol>
    <symbol id="icon-search" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="m21 21-4.34-4.34" />
      <circle cx="11" cy="11" r="8" />
    </symbol>
    <symbol id="icon-activity" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M22 12h-2.48a2 2 0 0 0-1.93 1.46l-2.35 8.36a.25.25 0 0 1-.48 0L9.24 2.18a.25.25 0 0 0-.48 0l-2.35 8.36A2 2 0 0 1 4.49 12H2" />
    </symbol>
    <symbol id="icon-warning" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3" />
      <path d="M12 9v4" />
      <path d="M12 17h.01" />
    </symbol>
    <symbol id="icon-clock" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <circle cx="12" cy="12" r="10" />
      <path d="M12 6v6l4 2" />
    </symbol>
    <symbol id="icon-branch" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M15 6a9 9 0 0 0-9 9V3" />
      <circle cx="18" cy="6" r="3" />
      <circle cx="6" cy="18" r="3" />
    </symbol>
    <symbol id="icon-pull-request" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <circle cx="18" cy="18" r="3" />
      <circle cx="6" cy="6" r="3" />
      <path d="M13 6h3a2 2 0 0 1 2 2v7" />
      <line x1="6" x2="6" y1="9" y2="21" />
    </symbol>
    <symbol id="icon-commit" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <circle cx="12" cy="12" r="3" />
      <line x1="3" x2="9" y1="12" y2="12" />
      <line x1="15" x2="21" y1="12" y2="12" />
    </symbol>
    <symbol id="icon-tag" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M12.586 2.586A2 2 0 0 0 11.172 2H4a2 2 0 0 0-2 2v7.172a2 2 0 0 0 .586 1.414l8.704 8.704a2.426 2.426 0 0 0 3.42 0l6.58-6.58a2.426 2.426 0 0 0 0-3.42z" />
      <circle cx="7.5" cy="7.5" r=".5" fill="currentColor" />
    </symbol>
    <symbol id="icon-environment" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <rect width="20" height="8" x="2" y="2" rx="2" ry="2" />
      <rect width="20" height="8" x="2" y="14" rx="2" ry="2" />
      <line x1="6" x2="6.01" y1="6" y2="6" />
      <line x1="6" x2="6.01" y1="18" y2="18" />
    </symbol>
    <symbol id="icon-settings" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M9.671 4.136a2.34 2.34 0 0 1 4.659 0 2.34 2.34 0 0 0 3.319 1.915 2.34 2.34 0 0 1 2.33 4.033 2.34 2.34 0 0 0 0 3.831 2.34 2.34 0 0 1-2.33 4.033 2.34 2.34 0 0 0-3.319 1.915 2.34 2.34 0 0 1-4.659 0 2.34 2.34 0 0 0-3.32-1.915 2.34 2.34 0 0 1-2.33-4.033 2.34 2.34 0 0 0 0-3.831A2.34 2.34 0 0 1 6.35 6.051a2.34 2.34 0 0 0 3.319-1.915" />
      <circle cx="12" cy="12" r="3" />
    </symbol>
    <symbol id="icon-solution" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M11 21.73a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73z" />
      <path d="M12 22V12" />
      <polyline points="3.29 7 12 12 20.71 7" />
      <path d="m7.5 4.27 9 5.15" />
    </symbol>
    <symbol id="icon-data" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <ellipse cx="12" cy="5" rx="9" ry="3" />
      <path d="M3 5v14a9 3 0 0 0 18 0V5" />
      <path d="M3 12a9 3 0 0 0 18 0" />
    </symbol>
    <symbol id="icon-runtimevalues" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M10 5H3" />
      <path d="M12 19H3" />
      <path d="M14 3v4" />
      <path d="M16 17v4" />
      <path d="M21 12h-9" />
      <path d="M21 19h-5" />
      <path d="M21 5h-7" />
      <path d="M8 10v4" />
      <path d="M8 12H3" />
    </symbol>
    <symbol id="icon-asset" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="m16 6-8.414 8.586a2 2 0 0 0 2.829 2.829l8.414-8.586a4 4 0 1 0-5.657-5.657l-8.379 8.551a6 6 0 1 0 8.485 8.485l8.379-8.551" />
    </symbol>
    <symbol id="icon-hook" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M15.914 4a1.5 1.5 0 0 0-2.474-1.561l-9 9A1.5 1.5 0 0 0 5.5 14h4.002a.5.5 0 0 1 .471.666L8.086 20a1.5 1.5 0 0 0 2.475 1.56l9-9A1.5 1.5 0 0 0 18.5 10h-3.997a.5.5 0 0 1-.472-.667z" />
    </symbol>
    <symbol id="icon-plus" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M5 12h14" />
      <path d="M12 5v14" />
    </symbol>
    <symbol id="icon-blocked" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <circle cx="12" cy="12" r="10" />
      <path d="M22 2 2 22" />
    </symbol>
    <symbol id="icon-folder" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z" />
    </symbol>
    <symbol id="icon-file" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M6 22a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h8a2.4 2.4 0 0 1 1.704.706l3.588 3.588A2.4 2.4 0 0 1 20 8v12a2 2 0 0 1-2 2z" />
      <path d="M14 2v5a1 1 0 0 0 1 1h5" />
    </symbol>
    <symbol id="icon-identity" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <circle cx="12" cy="8" r="5" />
      <path d="M20 21a8 8 0 0 0-16 0" />
    </symbol>
    <symbol id="icon-key" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M2.586 17.414A2 2 0 0 0 2 18.828V21a1 1 0 0 0 1 1h3a1 1 0 0 0 1-1v-1a1 1 0 0 1 1-1h1a1 1 0 0 0 1-1v-1a1 1 0 0 1 1-1h.172a2 2 0 0 0 1.414-.586l.814-.814a6.5 6.5 0 1 0-4-4z" />
      <circle cx="16.5" cy="7.5" r=".5" fill="currentColor" />
    </symbol>
    <symbol id="icon-shield" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z" />
      <path d="m9 12 2 2 4-4" />
    </symbol>
    <symbol id="icon-project" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M4 20h16a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.93a2 2 0 0 1-1.66-.9l-.82-1.2A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13c0 1.1.9 2 2 2" />
      <path d="M8 10v4" />
      <path d="M12 10v2" />
      <path d="M16 10v6" />
    </symbol>
    <symbol id="icon-mapping" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M14.106 5.553a2 2 0 0 0 1.788 0l3.659-1.83A1 1 0 0 1 21 4.619v12.764a1 1 0 0 1-.553.894l-4.553 2.277a2 2 0 0 1-1.788 0l-4.212-2.106a2 2 0 0 0-1.788 0l-3.659 1.83A1 1 0 0 1 3 19.381V6.618a1 1 0 0 1 .553-.894l4.553-2.277a2 2 0 0 1 1.788 0z" />
      <path d="M15 5.764v15" />
      <path d="M9 3.236v15" />
    </symbol>
    <symbol id="icon-export" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M12 3v12" />
      <path d="m17 8-5-5-5 5" />
      <path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4" />
    </symbol>
    <symbol id="icon-import" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M12 15V3" />
      <path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4" />
      <path d="m7 10 5 5 5-5" />
    </symbol>
    <symbol id="icon-codeapp" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <rect x="2" y="4" width="20" height="16" rx="2" />
      <path d="M14 4v4" />
      <path d="M18 4v4" />
      <path d="M2 8h20" />
    </symbol>
    <symbol id="icon-codesite" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <circle cx="12" cy="12" r="10" />
      <path d="M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20" />
      <path d="M2 12h20" />
    </symbol>
    <symbol id="icon-chevron" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="m9 18 6-6-6-6" />
    </symbol>
    <symbol id="icon-refresh" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8" />
      <path d="M21 3v5h-5" />
      <path d="M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16" />
      <path d="M8 16H3v5" />
    </symbol>
    <symbol id="icon-arrow-left" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="m12 19-7-7 7-7" />
      <path d="M19 12H5" />
    </symbol>
    <symbol id="icon-arrow-up" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="m5 12 7-7 7 7" />
      <path d="M12 19V5" />
    </symbol>
    <symbol id="icon-dashboard" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <rect width="7" height="9" x="3" y="3" rx="1" />
      <rect width="7" height="5" x="14" y="3" rx="1" />
      <rect width="7" height="9" x="14" y="12" rx="1" />
      <rect width="7" height="5" x="3" y="16" rx="1" />
    </symbol>
  </svg>

  <div class="shell">
    <header class="shell-header">
      <div class="brand">
        <img class="brand-logo" src="logo.png" alt="ALM4Dataverse" />
      </div>
      <div id="dashboard-header-slot" class="dashboard-header-slot" hidden>
        <span id="dashboard-header-title" class="dashboard-header-title"></span>
        <span id="dashboard-header-preview" class="dashboard-preview-badge" hidden>PREVIEW</span>
      </div>
      <a id="repository-chip" class="repo-chip" hidden target="_blank" rel="noreferrer noopener">
        <svg class="icon" aria-hidden="true"><use href="#icon-repo"></use></svg>
        <span id="repository-name" class="repo-name"></span>
      </a>
      <div class="header-meta">
        <div id="dashboard-header-actions" class="dashboard-header-actions" hidden></div>
        <span id="provider-pill" class="pill pill-provider">Setup</span>
        <span id="version-pill" class="pill pill-version">Development</span>
        <button id="theme-toggle" class="icon-button theme-toggle" type="button" aria-label="Switch to dark theme" title="Switch to dark theme">
          <svg class="icon" aria-hidden="true"><use href="#icon-moon"></use></svg>
        </button>
      </div>
    </header>

    <div id="device-banner" class="device-banner" role="dialog" aria-modal="true" aria-labelledby="device-title" hidden>
      <div class="device-mark" aria-hidden="true"><svg class="icon" aria-hidden="true"><use href="#icon-warning"></use></svg></div>
      <div class="device-copy">
        <p id="device-title" class="eyebrow">Sign-in required</p>
        <pre id="device-message" class="device-message"></pre>
        <div class="device-actions">
          <a id="device-link" class="btn btn-secondary" href="#" target="_blank" rel="noreferrer noopener" hidden>Open sign-in page</a>
          <button id="device-copy" class="btn btn-ghost" type="button">Copy code</button>
        </div>
      </div>
    </div>

    <main id="stage" class="stage" aria-live="polite">
      <section class="card hero-card">
        <p class="eyebrow">ALM4Dataverse</p>
        <h1>Preparing your setup workspace</h1>
        <p class="lede">The setup window is starting. This page will update automatically.</p>
        <div class="thinking"><span class="spinner" aria-hidden="true"></span><span>Connecting to setup...</span></div>
      </section>
    </main>

    <footer class="shell-footer">
      <span>ALM4Dataverse automated setup</span>
      <div class="footer-status">
        <span id="connection" class="connection is-online"><span class="connection-dot"></span><span id="connection-text">Connected</span></span>
        <button id="activity-fab" class="activity-fab" type="button" aria-controls="activity-drawer" aria-expanded="false">
          <svg class="icon" aria-hidden="true"><use href="#icon-activity"></use></svg>
          <span>Activity</span>
          <span id="activity-count" class="activity-count">0</span>
        </button>
      </div>
    </footer>
  </div>

  <aside id="activity-drawer" class="activity-drawer" aria-label="Setup activity">
    <header class="activity-head">
      <div>
        <p class="eyebrow">Live log</p>
        <h2>Setup activity</h2>
      </div>
      <button id="activity-close" class="icon-button" type="button" aria-label="Close activity">Close</button>
    </header>
    <div id="activity-log" class="activity-log" role="log" aria-live="polite"></div>
  </aside>

  <button id="copilot-fab" class="copilot-fab" type="button" aria-controls="copilot-drawer" aria-expanded="false" hidden>
    <svg class="icon" aria-hidden="true"><use href="#icon-github-copilot"></use></svg>
    <span class="copilot-fab-label">GitHub Copilot<span class="copilot-fab-subtitle">for ALM4Dataverse</span></span>
    <span class="copilot-preview-tag">Experimental</span>
  </button>
  <aside id="copilot-drawer" class="copilot-drawer" aria-label="GitHub Copilot for ALM4Dataverse" aria-hidden="true">
    <header class="copilot-head">
      <div class="copilot-heading">
        <span class="copilot-head-icon" aria-hidden="true"><svg class="icon"><use href="#icon-github-copilot"></use></svg></span>
        <div class="copilot-heading-text">
          <h2>GitHub Copilot</h2>
          <span class="copilot-subtitle">for ALM4Dataverse</span>
        </div>
      </div>
      <button id="copilot-close" class="icon-button" type="button" aria-label="Close GitHub Copilot">Close</button>
    </header>
    <div class="copilot-boundary">
      <strong>AI answers can be wrong.</strong> Setup validates actions and keeps final confirmations.
    </div>
    <div id="copilot-body" class="copilot-body"></div>
  </aside>

  <dialog id="copilot-env-dialog" class="copilot-env-dialog" aria-labelledby="copilot-env-title">
    <div class="copilot-env-dialog-inner">
      <div class="copilot-env-dialog-head">
        <div>
          <p class="eyebrow">BYOK</p>
          <h2 id="copilot-env-title">Environment variables</h2>
        </div>
        <button id="copilot-env-close" class="icon-button" type="button" aria-label="Close environment variables">Close</button>
      </div>
      <p class="copilot-lead">Set these before starting setup to preselect BYOK. Non-secret endpoint details and the model are remembered for the current user; a key entered in the panel is stored with operating-system user protection when available. Environment-provided keys and commands stay in memory only.</p>
      <div class="copilot-env-list">
        <div class="copilot-env-item"><code>ALM4DATAVERSE_BYOK_BASE_URL</code><span>Required. Endpoint URL using http or https. Do not include credentials in the URL.</span></div>
        <div class="copilot-env-item"><code>ALM4DATAVERSE_BYOK_MODEL</code><span>Required. Model or deployment name sent to the endpoint.</span></div>
        <div class="copilot-env-item"><code>ALM4DATAVERSE_BYOK_API_KEY</code><span>Provider-dependent. API key kept only in memory and never returned to the browser state or logs.</span></div>
        <div class="copilot-env-item"><code>ALM4DATAVERSE_BYOK_API_KEY_COMMAND</code><span>Optional. Command that fetches a fresh API key before a request.</span></div>
        <div class="copilot-env-item"><code>ALM4DATAVERSE_BYOK_TYPE</code><span>Optional. <code>openai</code> (default), <code>azure</code>, <code>anthropic</code> or <code>google</code>.</span></div>
        <div class="copilot-env-item"><code>ALM4DATAVERSE_BYOK_PROVIDER</code><span>Optional. Local provider name used in the session, default <code>byok</code>.</span></div>
        <div class="copilot-env-item"><code>ALM4DATAVERSE_BYOK_WIRE_API</code><span>Optional. <code>completions</code> (default) or <code>responses</code> for OpenAI and Azure endpoints.</span></div>
        <div class="copilot-env-item"><code>ALM4DATAVERSE_BYOK_AZURE_API_VERSION</code><span>Optional. Azure OpenAI API version when using the versioned route.</span></div>
      </div>
      <form method="dialog" class="copilot-env-dialog-actions"><button class="btn btn-primary" type="submit">Done</button></form>
    </div>
  </dialog>

  <div id="toast" class="toast" hidden role="status"></div>

  <script src="app.js"></script>
</body>
</html>

'@

$script:SetupWebUiCss = @'
/* Fluent 2 design tokens and component patterns. Styles are embedded locally so
   released installers stay offline and single-file. Light is the default theme;
   the header toggle switches the browser page to dark mode. */

:root {
  color-scheme: light;

  --font-family-base: "Segoe UI Variable Text", "Segoe UI", -apple-system, "Helvetica Neue", Arial, sans-serif;
  --font-family-monospace: "Cascadia Code", "Segoe UI Mono", "SFMono-Regular", Consolas, "Liberation Mono", monospace;

  --neutral-background-1: #ffffff;
  --neutral-background-2: #faf9f8;
  --neutral-background-3: #f3f2f1;
  --neutral-background-4: #f0f0f0;
  --neutral-background-5: #e5e5e5;
  --neutral-background-disabled: #f0f0f0;
  --busy-scrim: rgba(250, 249, 248, 0.65);
  --neutral-foreground-1: #242424;
  --neutral-foreground-2: #424242;
  --neutral-foreground-3: #616161;
  --neutral-foreground-disabled: #bdbdbd;
  --neutral-stroke-1: #d1d1d1;
  --neutral-stroke-2: #e0e0e0;
  --neutral-stroke-3: #f0f0f0;
  --neutral-stroke-accessible: #616161;

  --brand-background: #0f6cbd;
  --brand-background-hover: #115ea3;
  --brand-background-pressed: #0f548c;
  --brand-background-2: #e6f2fb;
  --brand-background-3: #cfe8fa;
  --brand-foreground-1: #0f6cbd;
  --brand-foreground-2: #115ea3;
  --brand-stroke-1: #0f6cbd;
  --neutral-foreground-on-brand: #ffffff;
  --brand-logo-plate: transparent;

  --success-background: #f1faf1;
  --success-background-hover: #dff6dd;
  --success-foreground: #107c10;
  --success-border: #9fd89f;
  --warning-background: #fff9f5;
  --warning-foreground: #bc4b09;
  --warning-border: #fdcfb4;
  --danger-background: #fdf3f4;
  --danger-background-hover: #fbe8ea;
  --danger-foreground: #c50f1f;
  --danger-border: #eeacb2;
  --info-background: #f5fafd;
  --info-border: #b4d6fa;
  --info-foreground: #0f6cbd;
  --running-background: #f5f0ff;
  --running-foreground: #6b35a8;

  --shadow-2: 0 1px 2px rgba(0, 0, 0, 0.14), 0 0 2px rgba(0, 0, 0, 0.12);
  --shadow-4: 0 2px 4px rgba(0, 0, 0, 0.14), 0 0 2px rgba(0, 0, 0, 0.12);
  --shadow-8: 0 4px 8px rgba(0, 0, 0, 0.14), 0 0 2px rgba(0, 0, 0, 0.12);
  --shadow-16: 0 8px 16px rgba(0, 0, 0, 0.14), 0 0 2px rgba(0, 0, 0, 0.12);
  --shadow-64: 0 32px 64px rgba(0, 0, 0, 0.24), 0 0 8px rgba(0, 0, 0, 0.2);

  --radius-small: 2px;
  --radius-medium: 4px;
  --radius-large: 6px;
  --radius-xlarge: 8px;
  --radius-circular: 10000px;

  --duration-fast: 100ms;
  --curve-easy-ease: cubic-bezier(0.33, 0, 0.67, 1);
}

:root[data-theme="dark"] {
  color-scheme: dark;
  --neutral-background-1: #292929;
    --neutral-background-2: #1f1f1f;
    --neutral-background-3: #141414;
    --neutral-background-4: #0f0f0f;
    --neutral-background-5: #333333;
    --neutral-background-disabled: #141414;
    --busy-scrim: rgba(15, 15, 15, 0.68);
    --neutral-foreground-1: #ffffff;
    --neutral-foreground-2: #d6d6d6;
    --neutral-foreground-3: #adadad;
    --neutral-foreground-disabled: #5c5c5c;
    --neutral-stroke-1: #666666;
    --neutral-stroke-2: #525252;
    --neutral-stroke-3: #3d3d3d;
    --neutral-stroke-accessible: #adadad;

    --brand-background: #479ef5;
    --brand-background-hover: #62abf5;
    --brand-background-pressed: #2886de;
    --brand-background-2: #082338;
    --brand-background-3: #0c3b5e;
    --brand-foreground-1: #479ef5;
    --brand-foreground-2: #62abf5;
    --brand-stroke-1: #479ef5;
    --neutral-foreground-on-brand: #000000;
    --brand-logo-plate: #ffffff;

    --success-background: #052505;
    --success-background-hover: #0e3a0e;
    --success-foreground: #6ccb5f;
    --success-border: #2c682c;
    --warning-background: #291a05;
    --warning-foreground: #fce100;
    --warning-border: #6d4b0f;
    --danger-background: #3f1011;
    --danger-background-hover: #4d1516;
    --danger-foreground: #dc626d;
    --danger-border: #8a2b33;
    --info-background: #082338;
    --info-border: #0c3b5e;
    --running-background: #2a1740;
    --running-foreground: #d0adff;
    --info-foreground: #62abf5;

    --shadow-2: 0 1px 2px rgba(0, 0, 0, 0.4), 0 0 2px rgba(0, 0, 0, 0.3);
    --shadow-4: 0 2px 4px rgba(0, 0, 0, 0.4), 0 0 2px rgba(0, 0, 0, 0.3);
    --shadow-8: 0 4px 8px rgba(0, 0, 0, 0.4), 0 0 2px rgba(0, 0, 0, 0.3);
    --shadow-16: 0 8px 16px rgba(0, 0, 0, 0.4), 0 0 2px rgba(0, 0, 0, 0.3);
  --shadow-64: 0 32px 64px rgba(0, 0, 0, 0.55), 0 0 8px rgba(0, 0, 0, 0.4);
}

* {
  box-sizing: border-box;
}

[hidden] {
  display: none !important;
}

html {
  min-height: 100%;
}

body {
  margin: 0;
  min-height: 100vh;
  background: var(--neutral-background-2);
  color: var(--neutral-foreground-1);
  font-family: var(--font-family-base);
  font-size: 14px;
  line-height: 1.45;
  -webkit-font-smoothing: antialiased;
}

.shell {
  width: min(1120px, 100%);
  margin: 0 auto;
  padding: 20px clamp(16px, 3vw, 32px) 32px;
}

/* The launcher supplies the product header when the wizard is embedded. */
:root.embedded .shell-header {
  display: none;
}

:root.embedded .shell {
  padding-top: 16px;
}

.shell-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  flex-wrap: wrap;
  padding: 4px 0 16px;
  border-bottom: 1px solid var(--neutral-stroke-2);
}

.brand {
  display: flex;
  align-items: center;
  gap: 12px;
}

.brand-logo {
  display: block;
  height: 48px;
  width: auto;
  padding: 0;
  background: var(--brand-logo-plate);
  border-radius: var(--radius-medium);
}

:root[data-theme="dark"] .brand-logo {
  height: 44px;
  padding: 5px 10px;
}

.repo-chip {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  max-width: 420px;
  height: 28px;
  padding: 0 8px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  font-size: 12px;
  font-weight: 600;
  text-decoration: none;
  overflow: hidden;
}

.repo-chip .icon {
  flex: none;
  width: 16px;
  height: 16px;
  color: var(--neutral-foreground-3);
}

.repo-chip .repo-name {
  min-width: 0;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.repo-chip:hover {
  background: var(--neutral-background-3);
  border-color: var(--neutral-stroke-1);
}

.repo-chip:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.header-meta {
  display: flex;
  align-items: center;
  gap: 8px;
  flex-wrap: wrap;
}

.pill {
  display: inline-flex;
  align-items: center;
  height: 20px;
  padding: 0 6px;
  border-radius: var(--radius-small);
  background: var(--neutral-background-3);
  color: var(--neutral-foreground-2);
  font-size: 12px;
  font-weight: 600;
  white-space: nowrap;
}

.pill-provider {
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
}

.connection {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
  font-weight: 600;
}

.connection-dot {
  width: 8px;
  height: 8px;
  border-radius: 50%;
  background: var(--warning-foreground);
}

.connection.is-online .connection-dot {
  background: var(--success-foreground);
}

.connection.is-offline {
  color: var(--danger-foreground);
}

.connection.is-offline .connection-dot {
  background: var(--danger-foreground);
}

.stage {
  padding-top: 24px;
}

.stage-inner {
  display: grid;
  gap: 16px;
}

.card {
  background: var(--neutral-background-1);
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-xlarge);
  box-shadow: var(--shadow-2);
  padding: 24px;
}

.card > *:first-child {
  margin-top: 0;
}

.eyebrow {
  margin: 0 0 6px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
  font-weight: 600;
  letter-spacing: 0;
  text-transform: none;
}

h1,
h2,
h3 {
  margin: 0;
  color: var(--neutral-foreground-1);
  font-weight: 600;
  line-height: 1.2;
}

h1 {
  font-size: clamp(22px, 2.6vw, 28px);
}

h2 {
  font-size: 20px;
}

h3 {
  font-size: 16px;
}

.lede {
  margin: 8px 0 0;
  max-width: 72ch;
  color: var(--neutral-foreground-2);
  font-size: 14px;
  line-height: 1.5;
}

.guidance {
  display: grid;
  gap: 4px;
  margin: 16px 0 0;
  padding: 10px 12px;
  list-style: none;
  background: var(--info-background);
  border: 1px solid var(--info-border);
  border-radius: var(--radius-medium);
}

.guidance li {
  position: relative;
  padding-left: 18px;
  color: var(--neutral-foreground-2);
  font-size: 13px;
  line-height: 1.45;
}

.guidance li::before {
  content: "";
  position: absolute;
  left: 4px;
  top: 6px;
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: var(--info-foreground);
}

.help-link {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  margin-top: 12px;
  padding: 4px 0;
  color: var(--brand-foreground-1);
  font-size: 13px;
  font-weight: 600;
  text-decoration: none;
  border-radius: var(--radius-medium);
}

.help-link:hover {
  color: var(--brand-foreground-2);
  text-decoration: underline;
}

.help-link:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 2px;
}

.thinking {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  margin-top: 16px;
  color: var(--neutral-foreground-2);
  font-size: 13px;
}

.spinner {
  width: 20px;
  height: 20px;
  border-radius: 50%;
  border: 2px solid var(--neutral-stroke-2);
  border-top-color: var(--brand-foreground-1);
  animation: spin 0.9s linear infinite;
  flex: none;
}

@keyframes spin {
  to {
    transform: rotate(360deg);
  }
}

/* Fluent Badge / InfoBar / Card patterns */

.prompt-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 16px;
  flex-wrap: wrap;
}

.prompt-title-with-icon {
  display: flex;
  align-items: center;
  gap: 12px;
}

.prompt-title-icon {
  flex: none;
  display: grid;
  place-items: center;
  width: 32px;
  height: 32px;
  border-radius: var(--radius-medium);
  background: var(--neutral-background-2);
}

.prompt-title-icon .icon {
  width: 20px;
  height: 20px;
}

.prompt-kind {
  flex: none;
  display: inline-flex;
  align-items: center;
  height: 20px;
  padding: 0 6px;
  border-radius: var(--radius-small);
  background: var(--neutral-background-3);
  color: var(--neutral-foreground-2);
  font-size: 12px;
  font-weight: 600;
}

.notice {
  display: flex;
  align-items: flex-start;
  gap: 8px;
  margin-top: 16px;
  padding: 10px 12px;
  border: 1px solid var(--info-border);
  border-radius: var(--radius-medium);
  background: var(--info-background);
  color: var(--neutral-foreground-2);
  font-size: 13px;
  line-height: 1.45;
}

.notice::before {
  content: "i";
  flex: none;
  display: grid;
  place-items: center;
  width: 16px;
  height: 16px;
  margin-top: 1px;
  border-radius: 50%;
  background: var(--info-foreground);
  color: var(--neutral-background-1);
  font-family: "Segoe UI", sans-serif;
  font-size: 11px;
  font-weight: 700;
}

.notice.is-error {
  border-color: var(--danger-border);
  background: var(--danger-background);
  color: var(--neutral-foreground-1);
}

.notice.is-error::before {
  content: "!";
  background: var(--danger-foreground);
  color: var(--neutral-background-1);
}

/* Fluent Radio list for menus */

.choice-list {
  display: grid;
  gap: 6px;
  margin-top: 16px;
}

.choice {
  display: flex;
  align-items: center;
  gap: 10px;
  width: 100%;
  min-height: 40px;
  padding: 8px 12px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  font: inherit;
  font-size: 14px;
  font-weight: 400;
  text-align: left;
  cursor: pointer;
  transition: background var(--duration-fast) var(--curve-easy-ease),
    border-color var(--duration-fast) var(--curve-easy-ease);
}

.choice:hover {
  background: var(--neutral-background-2);
  border-color: var(--neutral-stroke-1);
}

.choice:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.choice-marker {
  flex: none;
  width: 16px;
  height: 16px;
  border: 1px solid var(--neutral-stroke-accessible);
  border-radius: 50%;
  background: var(--neutral-background-1);
  position: relative;
}

.choice.is-selected .choice-marker {
  border-color: var(--brand-stroke-1);
  border-width: 5px;
}

.choice-text {
  flex: 1;
  min-width: 0;
}

.choice-hint {
  display: block;
  margin-top: 2px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
}

.choice.is-action {
  border-color: var(--neutral-stroke-1);
  background: var(--neutral-background-2);
}

.choice.is-action .choice-marker {
  border-color: var(--brand-stroke-1);
  background: var(--brand-background-2);
}

.choice.is-action::after {
  content: "\203A";
  color: var(--neutral-foreground-3);
  font-size: 18px;
  line-height: 1;
  padding-left: 4px;
}

.choice.is-dimmed {
  color: var(--neutral-foreground-disabled);
  background: var(--neutral-background-disabled);
  cursor: not-allowed;
}

.menu-action-section {
  margin-top: 8px;
}

.menu-action-buttons {
  margin-top: 8px;
  padding-top: 12px;
}

.menu-action {
  min-width: 112px;
}

.menu-action-hint {
  display: block;
  margin-left: 8px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
  font-weight: 400;
}

.multi-choice-list {
  display: grid;
  gap: 8px;
  margin-top: 16px;
}

.multi-choice {
  display: flex;
  align-items: center;
  gap: 12px;
  min-height: 44px;
  padding: 10px 12px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  cursor: pointer;
}

.multi-choice:focus-within {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.multi-choice input {
  width: 18px;
  height: 18px;
  margin: 0;
  accent-color: var(--brand-background-1);
}

.multi-choice:has(input:checked) {
  border-color: var(--brand-stroke-1);
  background: var(--brand-background-2);
}

.choice-separator {
  display: flex;
  align-items: center;
  gap: 8px;
  margin: 8px 0 0;
  color: var(--neutral-foreground-3);
  font-size: 12px;
  font-weight: 600;
}

.choice-separator::after {
  content: "";
  flex: 1;
  height: 1px;
  background: var(--neutral-stroke-2);
}

.menu-table-wrap {
  overflow-x: auto;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
}

.menu-form-fields {
  display: grid;
  gap: 8px;
  margin-top: 8px;
}

.menu-tree,
.menu-tree-children {
  margin: 0;
  padding: 0;
  list-style: none;
}

.menu-tree {
  display: grid;
  gap: 8px;
  margin-top: 8px;
}

.menu-tree-children {
  display: grid;
  gap: 2px;
  margin: 4px 0 4px 22px;
  padding: 2px 0 2px 13px;
  border-left: 1px solid var(--neutral-stroke-2);
}

.menu-tree-node {
  min-width: 0;
}

.menu-tree-entry.choice {
  display: flex;
  align-items: center;
  gap: 8px;
  min-width: 0;
}

.menu-tree-entry .subitem-text {
  flex: 1;
}

.menu-tree-row-actions {
  display: flex;
  flex: none;
  gap: 4px;
}

.menu-form-field {
  display: grid;
  grid-template-columns: minmax(120px, 0.35fr) minmax(0, 1fr) auto;
  align-items: center;
  gap: 10px;
  padding: 8px 10px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
}

.menu-form-field:hover {
  background: var(--neutral-background-2);
  border-color: var(--neutral-stroke-1);
}

.menu-form-field:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.menu-form-label {
  color: var(--neutral-foreground-2);
  font-size: 13px;
  font-weight: 600;
}

.menu-form-value {
  width: 100%;
  min-width: 0;
  padding: 7px 9px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-small);
  background: var(--neutral-background-2);
  color: var(--neutral-foreground-1);
  font: inherit;
  font-size: 13px;
}

.menu-table {
  width: 100%;
  min-width: 560px;
  border-collapse: collapse;
  background: var(--neutral-background-1);
}

.menu-table th {
  padding: 10px 12px;
  border-bottom: 1px solid var(--neutral-stroke-2);
  color: var(--neutral-foreground-3);
  font-size: 12px;
  font-weight: 600;
  text-align: left;
  white-space: nowrap;
}

.menu-table .menu-table-actions-heading {
  width: 1%;
  text-align: right;
  white-space: nowrap;
}

.menu-table .menu-table-actions-cell {
  width: 1%;
  white-space: nowrap;
}

.menu-table-row-actions {
  display: flex;
  justify-content: flex-end;
  gap: 4px;
}

.menu-table-row-action {
  display: inline-grid;
  width: 32px;
  height: 32px;
  padding: 0;
  place-items: center;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-small);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-2);
  cursor: pointer;
}

.menu-table-row-action:hover:not(:disabled) {
  background: var(--neutral-background-2);
  border-color: var(--neutral-stroke-1);
  color: var(--neutral-foreground-1);
}

.menu-table-row-action:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.menu-table-row-action-primary {
  border-color: var(--brand-stroke-1);
  color: var(--brand-foreground-1);
}

.menu-table-row-action-destructive {
  color: var(--danger-foreground);
}

.menu-table-row-action:disabled {
  color: var(--neutral-foreground-disabled);
  cursor: not-allowed;
  opacity: 0.6;
}

.menu-table-row-action svg {
  width: 16px;
  height: 16px;
  fill: none;
  stroke: currentColor;
  stroke-linecap: round;
  stroke-linejoin: round;
  stroke-width: 1.6;
}

.menu-table tr.choice {
  display: table-row;
  min-height: 0;
  padding: 0;
  border: 0;
  border-radius: 0;
  background: transparent;
  color: var(--neutral-foreground-1);
  cursor: pointer;
  transition: background var(--duration-fast) var(--curve-easy-ease);
}

.menu-table td {
  padding: 10px 12px;
  border-bottom: 1px solid var(--neutral-stroke-2);
  font-size: 13px;
  text-align: left;
  vertical-align: middle;
}

.menu-table tbody tr:last-child td {
  border-bottom: 0;
}

.menu-table tr.choice:hover td,
.menu-table tr.choice:focus-visible td {
  background: var(--neutral-background-2);
}

.menu-table tr.choice:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: -2px;
}

.menu-table tr.choice.is-selected td {
  background: var(--brand-background-2);
}

.menu-table tr.choice.is-action td {
  background: var(--neutral-background-2);
}

.menu-table tr.choice.is-dimmed {
  color: var(--neutral-foreground-disabled);
  cursor: not-allowed;
}

.menu-table .choice-marker {
  display: inline-block;
  vertical-align: middle;
}

/* Fluent Card step board */

.wizard-head {
  display: block;
}

.wizard-title-row {
  display: flex;
  align-items: center;
  gap: 16px;
  flex-wrap: wrap;
}

.wizard-title-row h1 {
  margin: 0;
}

.step-grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(300px, 1fr));
  gap: 12px;
  margin-top: 16px;
}

.wizard-menu-actions {
  display: flex;
  align-items: flex-end;
  margin-left: auto;
}

.wizard-menu-action-reasons {
  display: flex;
  justify-content: flex-end;
  margin-top: 4px;
}

.wizard-menu-action-reason {
  max-width: 280px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
  text-align: right;
}

.wizard-menu-action .icon {
  width: 16px;
  height: 16px;
}

.step-card {
  display: block;
  width: 100%;
  overflow: hidden;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-xlarge);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  box-shadow: none;
  transition: background var(--duration-fast) var(--curve-easy-ease),
    border-color var(--duration-fast) var(--curve-easy-ease),
    box-shadow var(--duration-fast) var(--curve-easy-ease);
}

.step-card.has-subitems {
  grid-column: 1 / -1;
}

.step-card:hover {
  border-color: var(--neutral-stroke-1);
  box-shadow: var(--shadow-2);
}

.step-card.is-active {
  border-color: var(--brand-stroke-1);
  box-shadow: inset 0 0 0 1px var(--brand-stroke-1);
}

.step-card.is-complete {
  background: var(--neutral-background-1);
}

.step-card.is-warning {
  border-color: var(--warning-border);
  background: var(--warning-background);
}

.step-card.is-warning .step-index,
.step-card.is-warning .step-badge {
  background: var(--warning-background);
  color: var(--warning-foreground);
}

.step-card.is-locked,
.step-card.is-blocked {
  color: var(--neutral-foreground-disabled);
  background: var(--neutral-background-2);
}

.step-card.is-locked .step-summary,
.step-card.is-blocked .step-summary {
  color: var(--neutral-foreground-disabled);
}

.step-card-main {
  display: flex;
  align-items: flex-start;
  gap: 12px;
  width: 100%;
  padding: 14px;
  border: 0;
  background: transparent;
  color: inherit;
  font: inherit;
  text-align: left;
  cursor: pointer;
}

.step-card-main:hover {
  background: var(--neutral-background-2);
}

.step-card-main:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: -2px;
}

.step-index {
  flex: none;
  display: grid;
  place-items: center;
  width: 32px;
  height: 32px;
  border-radius: var(--radius-medium);
  background: var(--neutral-background-3);
  color: var(--neutral-foreground-2);
  font-size: 12px;
  font-weight: 600;
}

.step-card.is-active .step-index {
  background: var(--brand-background);
  color: var(--neutral-foreground-on-brand);
}

.step-card.is-complete .step-index {
  background: var(--success-background);
  color: var(--success-foreground);
}

.step-index svg {
  width: 16px;
  height: 16px;
}

.step-main {
  flex: 1;
  min-width: 0;
}

.step-title-row {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 8px;
}

.step-title {
  font-size: 14px;
  font-weight: 600;
  line-height: 1.35;
}

.step-help {
  display: block;
  margin: 4px 0 0;
  color: var(--neutral-foreground-2);
  font-size: 12px;
  line-height: 1.45;
}

.step-warning {
  display: block;
  margin: 6px 0 0;
  color: var(--warning-foreground);
  font-size: 12px;
  line-height: 1.45;
}

.step-note {
  display: block;
  margin: 4px 0 0;
  color: var(--neutral-foreground-2);
  font-size: 12px;
  line-height: 1.45;
}

.step-summary {
  display: -webkit-box;
  margin: 4px 0 0;
  overflow: hidden;
  color: var(--neutral-foreground-3);
  font-size: 12px;
  line-height: 1.45;
  -webkit-line-clamp: 2;
  -webkit-box-orient: vertical;
}

.step-badge {
  flex: none;
  display: inline-flex;
  align-items: center;
  height: 20px;
  padding: 0 6px;
  border-radius: var(--radius-small);
  background: var(--neutral-background-3);
  color: var(--neutral-foreground-2);
  font-size: 12px;
  font-weight: 600;
  white-space: nowrap;
}

.step-card.is-complete .step-badge {
  background: var(--success-background);
  color: var(--success-foreground);
}

.step-card.is-active .step-badge {
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
}

.step-subitems {
  padding: 0 14px 14px 58px;
}

.subitem-tree,
.subitem-children {
  margin: 0;
  padding: 0;
  list-style: none;
}

.subitem-tree {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(300px, 1fr));
  gap: 10px;
  align-items: start;
}

.subitem-node {
  min-width: 0;
}

.subitem-tree > .subitem-node {
  overflow: hidden;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-large);
  background: var(--neutral-background-2);
}

.subitem-children {
  position: relative;
  display: grid;
  gap: 2px;
  margin-left: 18px;
  padding: 2px 8px 8px 13px;
  border-left: 1px solid var(--neutral-stroke-2);
}

.subitem-children > .subitem-node > .subitem-row::before {
  content: "";
  position: absolute;
  top: 17px;
  left: -13px;
  width: 9px;
  border-top: 1px solid var(--neutral-stroke-2);
}

.subitem-row {
  position: relative;
  display: flex;
  align-items: flex-start;
  gap: 8px;
  width: 100%;
  min-height: 32px;
  padding: 6px 8px;
  border: 0;
  border-radius: var(--radius-medium);
  background: transparent;
  color: inherit;
  font: inherit;
  text-align: left;
  cursor: pointer;
}

.subitem-row:hover {
  background: var(--neutral-background-1);
}

.subitem-row:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.subitem-tree > .subitem-node > .subitem-row.is-parent {
  align-items: center;
  min-height: 40px;
  padding: 8px 10px;
  border-radius: 0;
  border-bottom: 1px solid var(--neutral-stroke-2);
}

.subitem-tree > .subitem-node > .subitem-row.is-parent:hover {
  background: var(--neutral-background-3);
}

.subitem-branch-icon {
  flex: none;
  margin-top: 1px;
  display: grid;
  place-items: center;
  width: 24px;
  height: 24px;
  border-radius: var(--radius-small);
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
}

.subitem-branch-icon.is-warning {
  background: var(--warning-background);
  color: var(--warning-foreground);
}

.subitem-branch-icon .icon {
  width: 14px;
  height: 14px;
}

.subitem-kind {
  flex: none;
  margin-top: 1px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 84px;
  height: 20px;
  padding: 0 6px;
  border-radius: var(--radius-small);
  font-size: 10px;
  font-weight: 700;
  letter-spacing: .02em;
  text-transform: uppercase;
}

.subitem-kind.is-dev {
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
}

.subitem-kind.is-build {
  background: var(--success-background);
  color: var(--success-foreground);
}

.subitem-kind.is-deployment {
  background: var(--neutral-background-4);
  color: var(--neutral-foreground-2);
}

.subitem-text {
  display: flex;
  flex: 1;
  flex-direction: column;
  min-width: 0;
}

.subitem-primary {
  overflow-wrap: anywhere;
  font-size: 12px;
  font-weight: 600;
  line-height: 1.35;
}

.subitem-detail {
  margin-top: 1px;
  color: var(--neutral-foreground-3);
  font-size: 11px;
  line-height: 1.4;
  overflow-wrap: anywhere;
}

.subitem-count {
  flex: none;
  margin-top: 3px;
  color: var(--neutral-foreground-3);
  font-size: 11px;
  white-space: nowrap;
}

.subitem-chevron {
  flex: none;
  margin-top: 4px;
  display: grid;
  place-items: center;
  width: 16px;
  height: 16px;
  color: var(--neutral-foreground-3);
}

.subitem-chevron .icon {
  width: 12px;
  height: 12px;
}

.action-bar {
  display: flex;
  align-items: center;
  gap: 8px;
  flex-wrap: wrap;
  margin-top: 20px;
  padding-top: 16px;
  border-top: 1px solid var(--neutral-stroke-2);
}

.action-spacer {
  flex: 1;
}

.wizard-readiness {
  margin: 16px 0 -8px;
  color: var(--neutral-foreground-2);
  font-size: 14px;
  line-height: 1.5;
}

.wizard-warnings {
  margin-top: 16px;
  padding: 12px 14px;
  border: 1px solid var(--warning-foreground);
  border-radius: var(--radius-large);
  background: var(--warning-background);
  color: var(--warning-foreground);
}

.wizard-warnings .block-title {
  margin: 0 0 6px;
  font-weight: 600;
}

.wizard-warnings ul {
  margin: 0;
  padding-left: 20px;
}

.wizard-warnings li + li {
  margin-top: 4px;
}

/* Fluent buttons */

.btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 6px;
  min-height: 32px;
  padding: 0 12px;
  border: 1px solid transparent;
  border-radius: var(--radius-medium);
  font: inherit;
  font-size: 14px;
  font-weight: 600;
  line-height: 1;
  text-decoration: none;
  cursor: pointer;
  transition: background var(--duration-fast) var(--curve-easy-ease),
    border-color var(--duration-fast) var(--curve-easy-ease);
}

.btn:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 2px;
}

.btn-primary {
  background: var(--brand-background);
  color: var(--neutral-foreground-on-brand);
}

.btn-primary:hover {
  background: var(--brand-background-hover);
}

.btn-primary:active {
  background: var(--brand-background-pressed);
}

.btn-secondary {
  background: var(--neutral-background-1);
  border-color: var(--neutral-stroke-1);
  color: var(--neutral-foreground-1);
}

.btn-secondary:hover {
  background: var(--neutral-background-3);
}

.btn-ghost {
  background: transparent;
  color: var(--neutral-foreground-2);
}

.btn-ghost:hover {
  background: var(--neutral-background-3);
}

.btn-danger {
  background: transparent;
  color: var(--danger-foreground);
}

.btn-danger:hover {
  background: var(--danger-background);
}

.btn:disabled,
.btn[aria-disabled="true"] {
  background: var(--neutral-background-disabled);
  border-color: var(--neutral-stroke-2);
  color: var(--neutral-foreground-disabled);
  cursor: not-allowed;
}

.icon-button {
  padding: 4px 8px;
  border: 1px solid transparent;
  border-radius: var(--radius-medium);
  background: transparent;
  color: var(--neutral-foreground-2);
  font: inherit;
  font-size: 12px;
  font-weight: 600;
  cursor: pointer;
}

.icon-button:hover {
  background: var(--neutral-background-3);
}

.icon-button:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.prompt-actions {
  display: flex;
  align-items: center;
  gap: 8px;
  flex-wrap: wrap;
  margin-top: 20px;
  padding-top: 16px;
  border-top: 1px solid var(--neutral-stroke-2);
}

.dashboard-toolbar {
  justify-content: flex-end;
  margin: 0;
  padding: 0;
  border: 0;
}

.dashboard-controls {
  display: flex;
  align-items: center;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 10px 16px;
  margin: 0 0 16px;
}

.dashboard-view-switch {
  display: inline-flex;
  align-items: center;
  gap: 2px;
  padding: 3px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-2);
}

.dashboard-view-label {
  padding: 0 7px;
  color: var(--neutral-foreground-3);
  font-size: 11px;
  font-weight: 600;
}

.dashboard-view-option {
  min-height: 28px;
  padding: 4px 11px;
  border: 0;
  border-radius: var(--radius-small);
  background: transparent;
  color: var(--neutral-foreground-2);
  font: inherit;
  font-size: 12px;
  font-weight: 600;
  cursor: pointer;
}

.dashboard-view-option.is-active {
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  box-shadow: var(--shadow-2);
}

.dashboard-view-option:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.dashboard-filter {
  flex: 1 1 220px;
  max-width: 320px;
}

.dashboard-filter .search-field {
  margin: 0;
}

.dashboard-filter .search-input {
  width: 100%;
  min-height: 34px;
  padding: 6px 62px 6px 32px;
  border: 1px solid var(--neutral-stroke-1);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  font: inherit;
  font-size: 12px;
}

.dashboard-filter .search-input:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.dashboard-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  margin-bottom: 16px;
}

.dashboard-header h1 {
  margin: 0;
}

.dashboard-toolbar .btn-icon-only {
  width: 32px;
  min-width: 32px;
  padding: 0;
}

.dashboard-toolbar .btn-icon-only .icon {
  width: 16px;
  height: 16px;
}

.dashboard-action-dialog {
  width: min(440px, calc(100vw - 32px));
  padding: 0;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: 10px;
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  box-shadow: var(--shadow-16);
}

.dashboard-action-dialog::backdrop {
  background: rgb(0 0 0 / 35%);
}

.dashboard-action-dialog form {
  display: grid;
  gap: 16px;
  padding: 20px;
}

.dashboard-action-dialog h2 {
  margin: 0;
  font-size: 18px;
}

.dashboard-action-dialog p {
  margin: -8px 0 0;
  color: var(--neutral-foreground-2);
  font-size: 12px;
}

.dashboard-action-dialog label {
  display: grid;
  gap: 6px;
  font-size: 12px;
  font-weight: 600;
}

.dashboard-action-dialog input,
.dashboard-action-dialog select {
  width: 100%;
  min-height: 34px;
  padding: 6px 9px;
  border: 1px solid var(--neutral-stroke-1);
  border-radius: 4px;
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  font: inherit;
}

.dashboard-action-dialog menu {
  display: flex;
  justify-content: flex-end;
  gap: 8px;
  margin: 0;
  padding: 0;
}

.dashboard-release-section {
  padding: 16px 20px 18px;
  border-top: 1px solid var(--neutral-stroke-2);
}

.dashboard-release-heading {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 4px 16px;
  margin-bottom: 10px;
}

.dashboard-release-heading .dashboard-section-label {
  margin: 0;
}

.dashboard-release-hint {
  color: var(--neutral-foreground-3);
  font-size: 11px;
}

.dashboard-release-scroll {
  overflow-x: auto;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  scrollbar-width: thin;
}

.dashboard-release-footer {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 8px 16px;
  margin-top: 10px;
}

.dashboard-release-summary {
  display: inline-flex;
  align-items: flex-start;
  gap: 6px;
  max-width: 78ch;
  color: var(--neutral-foreground-3);
  font-size: 11px;
}

.dashboard-release-summary .icon {
  width: 14px;
  height: 14px;
  flex: none;
  margin-top: 1px;
}

.dashboard-matrix-group-row td {
  padding: 0;
  border-top: 1px dashed var(--neutral-stroke-1);
  background: var(--neutral-background-2);
}

.dashboard-matrix-group-toggle {
  display: flex;
  align-items: center;
  gap: 8px;
  width: 100%;
  padding: 8px 12px;
  border: 0;
  background: transparent;
  color: var(--neutral-foreground-2);
  font: inherit;
  font-size: 11px;
  font-weight: 600;
  text-align: left;
  cursor: pointer;
}

.dashboard-matrix-group-toggle:hover {
  background: var(--neutral-background-3);
}

.dashboard-matrix-group-toggle:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: -2px;
}

.dashboard-matrix-group-chevron {
  width: 14px;
  height: 14px;
  flex: none;
  transition: transform 120ms var(--curve-easy-ease);
}

.dashboard-matrix-group-toggle.is-expanded .dashboard-matrix-group-chevron {
  transform: rotate(90deg);
}

.dashboard-matrix-group-range {
  color: var(--neutral-foreground-3);
  font-weight: 400;
}

.dashboard-build-matrix tr[data-dashboard-omitted-row] .dashboard-matrix-build {
  background: var(--neutral-background-2);
}

.dashboard-build-matrix {
  width: 100%;
  min-width: 620px;
  border-collapse: collapse;
  font-size: 12px;
}

.dashboard-build-matrix th,
.dashboard-build-matrix td {
  padding: 10px 12px;
  border-bottom: 1px solid var(--neutral-stroke-2);
  text-align: left;
  vertical-align: top;
}

.dashboard-build-matrix thead th {
  position: sticky;
  top: 0;
  z-index: 1;
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-3);
  font-size: 11px;
  font-weight: 600;
}

.dashboard-build-matrix tbody tr:hover {
  background: var(--neutral-background-2);
}

.dashboard-matrix-build {
  position: sticky;
  left: 0;
  z-index: 1;
  min-width: 220px;
  background: var(--neutral-background-1);
  font-weight: 400;
}

.dashboard-build-matrix tbody tr:hover .dashboard-matrix-build {
  background: var(--neutral-background-2);
}

.dashboard-matrix-build-label {
  display: block;
  font-size: 13px;
  font-weight: 600;
}

.dashboard-matrix-build a,
.dashboard-matrix-cell a {
  color: var(--brand-foreground-1);
  font-size: 11px;
  font-weight: 600;
  text-decoration: none;
}

.dashboard-matrix-build a:hover,
.dashboard-matrix-cell a:hover {
  text-decoration: underline;
}

.dashboard-matrix-date {
  display: block;
  margin-top: 2px;
  color: var(--neutral-foreground-3);
  font-size: 11px;
}

.dashboard-matrix-message {
  display: block;
  margin-top: 2px;
  overflow: hidden;
  color: var(--neutral-foreground-2);
  font-size: 11px;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.dashboard-matrix-pinned {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  margin-top: 5px;
  padding: 2px 6px;
  border: 1px solid var(--warning-border);
  border-radius: var(--radius-small);
  background: var(--warning-background);
  color: var(--warning-foreground);
  font-size: 10px;
  font-weight: 600;
}

.dashboard-matrix-pinned .icon {
  width: 11px;
  height: 11px;
}

.dashboard-matrix-state {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  font-weight: 600;
  white-space: nowrap;
}

.dashboard-matrix-cell.is-deployed .dashboard-matrix-state {
  color: var(--success-foreground);
}

.dashboard-matrix-cell.is-pending .dashboard-matrix-state {
  color: var(--warning-foreground);
}

.dashboard-matrix-cell.is-superseded .dashboard-matrix-state {
  color: var(--neutral-foreground-3);
}

.dashboard-matrix-superseded {
  display: block;
  margin-top: 2px;
  color: var(--neutral-foreground-3);
  font-size: 10px;
}

.dashboard-matrix-cell.is-failed .dashboard-matrix-state {
  color: var(--danger-foreground);
}

.dashboard-matrix-cell.is-other .dashboard-matrix-state,
.dashboard-matrix-cell.is-empty .dashboard-matrix-state {
  color: var(--neutral-foreground-3);
  font-weight: 400;
  white-space: normal;
}

.dashboard-mini-approve {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  min-height: 24px;
  margin-top: 5px;
  padding: 3px 7px;
  border: 1px solid var(--brand-background);
  border-radius: var(--radius-medium);
  background: var(--brand-background);
  color: var(--neutral-foreground-on-brand);
  font: inherit;
  font-size: 11px;
  font-weight: 600;
  cursor: pointer;
}

.dashboard-mini-approve .icon {
  width: 12px;
  height: 12px;
}

.dashboard-mini-approve:hover {
  border-color: var(--brand-background-hover);
  background: var(--brand-background-hover);
}

.dashboard-matrix-deploy {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  min-height: 24px;
  margin-top: 5px;
  padding: 3px 7px;
  border: 1px solid var(--neutral-stroke-1);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  font: inherit;
  font-size: 11px;
  font-weight: 600;
  cursor: pointer;
}

.dashboard-matrix-deploy .icon {
  width: 12px;
  height: 12px;
  color: var(--brand-foreground-1);
}

.dashboard-matrix-deploy:hover {
  background: var(--neutral-background-3);
}

.dashboard-matrix-deploy:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.btn-small {
  min-height: 28px;
  padding: 4px 9px;
  font-size: 11px;
}

.dashboard-shell {
  max-width: 1280px;
}

.dashboard-inline-status {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  margin-top: 14px;
  padding: 7px 11px;
  border: 1px solid var(--brand-stroke-1);
  border-radius: 999px;
  color: var(--brand-foreground-1);
  font-size: 12px;
}

.dashboard-inline-status::before {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: var(--brand-background);
  content: '';
  animation: dashboard-pulse 1.1s ease-in-out infinite;
}

@keyframes dashboard-pulse {
  0%, 100% { opacity: .35; transform: scale(.8); }
  50% { opacity: 1; transform: scale(1); }
}

.dashboard-board {
  display: grid;
  gap: 14px;
}

.dashboard-branch-lane {
  overflow: hidden;
  border: 1px solid var(--neutral-stroke-1);
  border-radius: 12px;
  background: var(--neutral-background-1);
}

.dashboard-branch-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  padding: 13px 16px;
  border-bottom: 1px solid var(--neutral-stroke-1);
  background: var(--neutral-background-1);
}

.dashboard-branch-header > div:first-child {
  display: flex;
  align-items: center;
  gap: 10px;
}

.dashboard-branch-header h2 {
  margin: 0;
  font-size: 17px;
}

.dashboard-branch-link {
  color: inherit;
  text-decoration: none;
}

.dashboard-divergence {
  padding: 3px 7px;
  border-radius: 999px;
  background: var(--neutral-background-3);
  color: var(--neutral-foreground-2);
  font-size: 11px;
  text-decoration: none;
}

.dashboard-branch-pr {
  display: flex;
  align-items: center;
  gap: 6px;
}

.dashboard-pr-badge,
.dashboard-create-pr {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  padding: 5px 8px;
  border-radius: 999px;
  font-size: 11px;
  font-weight: 600;
}

.dashboard-pr-badge {
  border: 1px solid var(--brand-stroke-1);
}

.dashboard-pr-badge a,
.dashboard-create-pr {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  color: inherit;
  text-decoration: none;
}

.dashboard-pr-success {
  border-color: var(--success-background);
  background: var(--success-background);
  color: var(--success-foreground);
}

.dashboard-pr-pending {
  border-color: var(--warning-background);
  background: var(--warning-background);
  color: var(--warning-foreground);
}

.dashboard-pr-failed {
  border-color: var(--danger-background);
  background: var(--danger-background);
  color: var(--danger-foreground);
}

.dashboard-create-pr {
  border: 1px solid var(--brand-stroke-1);
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
}

.dashboard-job {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  padding: 5px 8px;
  border: 1px solid var(--brand-stroke-1);
  border-radius: 999px;
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
  font-size: 11px;
  font-weight: 600;
}

.dashboard-job a {
  color: inherit;
  text-decoration: none;
}

.dashboard-commit-date {
  color: var(--neutral-foreground-3);
  font-size: 10px;
}

.dashboard-commit-track {
  display: flex;
  gap: 0;
  overflow-x: auto;
  padding: 14px 16px;
  border-bottom: 1px solid var(--neutral-stroke-2);
}

.dashboard-commit {
  position: relative;
  display: flex;
  flex: 0 0 220px;
  flex-direction: column;
  gap: 4px;
  min-width: 220px;
  padding: 18px 12px 0;
  color: var(--neutral-foreground-2);
  font-size: 11px;
  text-align: center;
}

.dashboard-commit-link {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  color: inherit;
  text-decoration: none;
}

.dashboard-commit-message {
  display: flex;
  flex-direction: column;
  align-items: center;
  min-width: 0;
  color: inherit;
  text-decoration: none;
}

.dashboard-commit-identity {
  display: flex;
  align-items: center;
  justify-content: center;
  min-width: 0;
  gap: 5px;
  white-space: nowrap;
}

.dashboard-commit::after {
  position: absolute;
  top: 5px;
  left: 0;
  width: 100%;
  border-top: 2px solid var(--neutral-stroke-2);
  content: '';
}

.dashboard-commit:first-child::after {
  left: 50%;
  width: 50%;
}

.dashboard-commit:last-child::after {
  width: 50%;
}

.dashboard-commit-dot {
  position: absolute;
  top: 0;
  left: 50%;
  z-index: 1;
  display: grid;
  width: 14px;
  height: 14px;
  place-items: center;
  transform: translateX(-50%);
  border: 3px solid var(--brand-background);
  border-radius: 50%;
  background: var(--neutral-background-1);
  color: var(--brand-foreground-1);
  line-height: 1;
}

.dashboard-commit-icon {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 10px;
  height: 10px;
  flex: 0 0 auto;
  line-height: 0;
  color: var(--brand-foreground-1);
}

.dashboard-commit-icon .icon {
  width: 10px;
  height: 10px;
}

.dashboard-pr-badge .icon,
.dashboard-create-pr .icon,
.dashboard-job .icon,
.dashboard-approve-button .icon {
  width: 14px;
  height: 14px;
}

.dashboard-commit code {
  color: var(--brand-foreground-1);
  font-size: 10px;
}

.dashboard-commit > span:last-child {
  max-width: 196px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.dashboard-commit-date {
  display: block;
}

.dashboard-build {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  width: max-content;
  max-width: 150px;
  overflow: hidden;
  padding: 3px 6px;
  border-radius: 999px;
  font-size: 10px;
  font-weight: 700;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.dashboard-build .icon {
  width: 14px;
  height: 14px;
  flex: 0 0 auto;
}

.dashboard-environment-icon {
  width: 16px;
  height: 16px;
  flex: 0 0 auto;
}

.dashboard-branch-icon {
  width: 16px;
  height: 16px;
  flex: 0 0 auto;
}

.dashboard-board .icon {
  display: block;
  vertical-align: unset;
}

.dashboard-branch-icon,
.dashboard-environment-icon {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  line-height: 0;
}

.dashboard-environment-icon .icon {
  width: 16px;
  height: 16px;
}

.dashboard-branch-icon .icon {
  width: 16px;
  height: 16px;
}

.dashboard-status-icon {
  width: 14px;
  height: 14px;
  flex: 0 0 auto;
}

.dashboard-status-spinner {
  display: inline-block;
  width: 14px;
  height: 14px;
  flex: 0 0 auto;
  border: 2px solid currentColor;
  border-right-color: transparent;
  border-radius: 50%;
  animation: dashboard-spin .8s linear infinite;
}

@keyframes dashboard-spin {
  to { transform: rotate(360deg); }
}

.dashboard-branch-icon {
  color: var(--brand-foreground-1);
}

.dashboard-environment-icon {
  color: var(--brand-foreground-1);
}

.dashboard-build a {
  color: inherit;
  text-decoration: none;
}

.dashboard-build-success {
  background: var(--success-background);
  color: var(--success-foreground);
}

.dashboard-build-running {
  background: var(--running-background);
  color: var(--running-foreground);
}

.dashboard-build-pending {
  background: var(--warning-background);
  color: var(--warning-foreground);
}

.dashboard-build-idle {
  background: var(--neutral-background-3);
  color: var(--neutral-foreground-2);
}

.dashboard-pending-deployments {
  display: grid;
  justify-items: start;
  gap: 5px;
}

.dashboard-pending-deployment {
  display: flex;
  align-items: flex-start;
  gap: 6px;
  max-width: 100%;
}

.dashboard-deployment-record {
  display: inline-flex;
  align-items: flex-start;
  gap: 6px;
  min-width: 0;
  max-width: 100%;
}

.dashboard-pending-deployment .dashboard-deployment-record {
  flex: 1 1 auto;
}

.dashboard-pending-deployment .dashboard-build {
  flex: 1 1 auto;
  width: auto;
  max-width: 100%;
  overflow: visible;
  text-overflow: clip;
  white-space: normal;
}

.dashboard-pending-deployment .dashboard-build a {
  min-width: 0;
  overflow-wrap: anywhere;
}

.dashboard-deployment-date {
  color: var(--neutral-foreground-3);
  font-size: 10px;
  white-space: nowrap;
}

.dashboard-approve-button {
  flex: 0 0 auto;
  width: auto;
  min-width: 0;
  min-height: 0;
  padding: 5px 8px;
  border: 1px solid var(--brand-stroke-1);
  border-radius: 999px;
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
  gap: 4px;
  font-size: 11px;
  font-weight: 600;
  line-height: 1;
}

.dashboard-approve-button .icon {
  width: 14px;
  height: 14px;
}

.dashboard-build-failed {
  background: var(--danger-background);
  color: var(--danger-foreground);
}

.dashboard-build-action {
  border: 1px solid var(--brand-stroke-1);
  border-radius: 999px;
  cursor: pointer;
  display: inline-flex;
  align-items: center;
  gap: 4px;
  width: auto;
  min-height: 0;
  padding: 5px 8px;
  font-size: 11px;
  font-weight: 600;
  line-height: 1;
}

.dashboard-build-action.dashboard-build-idle {
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
}

.dashboard-build-action:hover {
  filter: brightness(0.95);
}

.dashboard-environment-flow {
  display: flex;
  align-items: stretch;
  overflow-x: auto;
  padding: 16px;
}

.dashboard-branch-jobs {
  align-items: center;
  gap: 8px;
  padding: 8px 16px;
}

.dashboard-development-environment {
  padding: 12px 16px 4px;
}

.dashboard-environment {
  display: flex;
  flex-direction: column;
  min-width: 190px;
  flex: 1 1 0;
  overflow: hidden;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: 9px;
  background: var(--neutral-background-2);
}

.dashboard-development-environment .dashboard-environment {
  min-width: 0;
  border: 1px solid var(--brand-stroke-1);
  border-radius: 8px;
  background: var(--neutral-background-1);
}

.dashboard-environment-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding: 9px 12px;
  border-bottom: 1px solid var(--neutral-stroke-1);
  background: var(--neutral-background-2);
}

.dashboard-development-environment .dashboard-environment-header {
  border-bottom-color: var(--brand-stroke-1);
  background: var(--brand-background-2);
}

.dashboard-environment-main {
  display: grid;
  width: 100%;
  min-width: 0;
  gap: 6px;
  padding: 11px 12px;
}

.dashboard-development-environment .dashboard-environment-main {
  gap: 8px;
  padding: 10px 12px;
}

.dashboard-environment-title {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

.dashboard-environment-title strong {
  display: flex;
  align-items: center;
  min-width: 0;
  gap: 6px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.dashboard-state {
  display: inline-flex;
  align-items: center;
  justify-content: flex-end;
  gap: 3px;
  color: var(--neutral-foreground-2);
  font-size: 10px;
  white-space: nowrap;
}

.dashboard-state.is-healthy {
  color: var(--success-foreground);
}

.dashboard-state.is-failed {
  color: var(--danger-foreground);
}

.dashboard-state.is-pending {
  color: var(--warning-foreground);
}

.dashboard-deployment {
  overflow: visible;
  color: var(--neutral-foreground-2);
  font-size: 11px;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.dashboard-deployment .dashboard-build {
  max-width: none;
}

.dashboard-deployment-items {
  display: grid;
  justify-items: start;
  gap: 5px;
}

.dashboard-deployment a {
  color: inherit;
}

.dashboard-job-inline {
  width: max-content;
  max-width: 100%;
  overflow: hidden;
  padding: 3px 6px;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.dashboard-environment-actions {
  display: flex;
  align-items: flex-start;
  flex-wrap: wrap;
  gap: 5px;
  margin-top: 3px;
}

.dashboard-environment-connector {
  position: relative;
  align-self: center;
  min-width: 22px;
  border-top: 2px solid var(--neutral-stroke-2);
}

.dashboard-environment-connector::after {
  position: absolute;
  top: -5px;
  right: -1px;
  border-top: 4px solid transparent;
  border-bottom: 4px solid transparent;
  border-left: 6px solid var(--neutral-stroke-2);
  content: '';
}

@media (max-width: 760px) {
  .dashboard-branch-header {
    align-items: flex-start;
    flex-direction: column;
  }
}

/* Project dashboard refresh: wide, card-based layout that matches the guided setup
   screens. Dashboard mode lifts the normal setup width cap; other prompts keep it. */
:root.dashboard-mode .shell {
  width: 100%;
  max-width: none;
  padding-left: clamp(16px, 2vw, 28px);
  padding-right: clamp(16px, 2vw, 28px);
}

.dashboard-shell {
  max-width: none;
  padding: clamp(20px, 2.4vw, 30px);
}

.dashboard-header {
  align-items: flex-start;
  flex-wrap: wrap;
  gap: 20px;
  margin-bottom: 0;
}

.dashboard-heading {
  min-width: 0;
  flex: 1 1 420px;
}

.dashboard-heading .eyebrow {
  margin-bottom: 4px;
}

.dashboard-heading h1 {
  overflow-wrap: anywhere;
}

.dashboard-subtitle {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px 18px;
  margin: 10px 0 0;
  color: var(--neutral-foreground-3);
  font-size: 13px;
}

.dashboard-subtitle span {
  display: inline-flex;
  align-items: center;
  gap: 6px;
}

.dashboard-subtitle .icon {
  width: 14px;
  height: 14px;
  flex: none;
}

.dashboard-toolbar {
  flex: none;
}

.dashboard-statusline {
  display: flex;
  align-items: center;
  gap: 8px;
  min-height: 28px;
  margin: 12px 0 16px;
  padding: 0 2px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
}

.dashboard-status-indicator {
  width: 7px;
  height: 7px;
  flex: none;
  border-radius: 50%;
  background: var(--success-foreground);
}

.dashboard-statusline.is-busy {
  color: var(--brand-foreground-1);
}

.dashboard-statusline.is-busy .dashboard-status-indicator {
  background: var(--brand-background);
  animation: dashboard-pulse 1.1s ease-in-out infinite;
}

.dashboard-board {
  gap: 18px;
}

.dashboard-branch-lane {
  border-color: var(--neutral-stroke-2);
  border-radius: var(--radius-large);
  box-shadow: var(--shadow-2);
}

.dashboard-branch-header {
  align-items: center;
  padding: 16px 20px;
  background: var(--neutral-background-2);
}

.dashboard-branch-identity {
  display: flex;
  align-items: center;
  gap: 12px;
  min-width: 0;
}

.dashboard-branch-icon {
  display: grid;
  width: 36px;
  height: 36px;
  flex: none;
  place-items: center;
  border-radius: var(--radius-medium);
  background: var(--brand-background-2);
}

.dashboard-branch-icon .icon {
  width: 20px;
  height: 20px;
}

.dashboard-branch-heading {
  min-width: 0;
}

.dashboard-branch-title {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 10px;
  min-width: 0;
}

.dashboard-branch-header h2 {
  font-size: 20px;
  overflow-wrap: anywhere;
}

.dashboard-branch-summary {
  display: block;
  margin-top: 3px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
}

.dashboard-branch-actions {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px;
}

.dashboard-divergence {
  padding: 4px 8px;
  border: 1px solid var(--neutral-stroke-2);
  background: var(--neutral-background-1);
  font-size: 12px;
  font-weight: 600;
}

.dashboard-divergence:hover {
  border-color: var(--neutral-stroke-1);
  background: var(--neutral-background-3);
}

.dashboard-branch-pr {
  flex-wrap: wrap;
}

.dashboard-pr-badge,
.dashboard-create-pr {
  padding: 5px 9px;
  font-size: 12px;
}

.dashboard-settings-button {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 30px;
  min-width: 30px;
  height: 30px;
  padding: 0;
  border: 1px solid transparent;
  border-radius: var(--radius-medium);
  background: transparent;
  color: var(--neutral-foreground-2);
  cursor: pointer;
}

.dashboard-settings-button .icon {
  width: 16px;
  height: 16px;
}

.dashboard-settings-button:hover {
  border-color: var(--neutral-stroke-2);
  background: var(--neutral-background-3);
  color: var(--neutral-foreground-1);
}

.dashboard-settings-button:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.dashboard-branch-jobs {
  gap: 8px;
  padding: 10px 20px;
  border-bottom: 1px solid var(--neutral-stroke-2);
}

.dashboard-branch-jobs .dashboard-section-label {
  margin: 0 4px 0 0;
}

.dashboard-section-label {
  display: block;
  margin: 0 0 10px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
  font-weight: 600;
}

.dashboard-commit-section,
.dashboard-environment-section {
  padding: 16px 20px 18px;
  border-top: 1px solid var(--neutral-stroke-2);
}

.dashboard-commit-track {
  gap: 10px;
  padding: 0 0 2px;
  border-bottom: 0;
}

.dashboard-commit {
  flex: 0 0 240px;
  min-width: 240px;
  gap: 8px;
  padding: 12px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-2);
  font-size: 12px;
  text-align: left;
}

.dashboard-commit:hover {
  border-color: var(--neutral-stroke-1);
  background: var(--neutral-background-2);
}

.dashboard-commit::after,
.dashboard-commit:first-child::after,
.dashboard-commit:last-child::after {
  content: none;
}

.dashboard-commit-date {
  display: block;
  color: var(--neutral-foreground-3);
  font-size: 11px;
}

.dashboard-commit-message {
  display: -webkit-box;
  overflow: hidden;
  align-items: flex-start;
  color: var(--neutral-foreground-1);
  font-size: 13px;
  line-height: 1.4;
  text-decoration: none;
  -webkit-box-orient: vertical;
  -webkit-line-clamp: 2;
}

.dashboard-commit-meta {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 6px;
}

.dashboard-commit-identity {
  justify-content: flex-start;
  gap: 6px;
}

.dashboard-commit-dot {
  display: none;
}

.dashboard-commit-icon {
  width: 14px;
  height: 14px;
  color: var(--brand-foreground-1);
}

.dashboard-commit-icon .icon {
  width: 14px;
  height: 14px;
}

.dashboard-commit code {
  font-size: 11px;
}

.dashboard-commit-link {
  color: var(--brand-foreground-1);
}

.dashboard-build {
  width: auto;
  max-width: 100%;
  padding: 3px 8px;
  border: 1px solid transparent;
  border-radius: var(--radius-circular);
  font-size: 11px;
  font-weight: 600;
  line-height: 1.35;
}

.dashboard-build .icon {
  width: 13px;
  height: 13px;
}

.dashboard-build-success {
  border-color: var(--success-border);
}

.dashboard-build-failed {
  border-color: var(--danger-border);
}

.dashboard-build-pending {
  border-color: var(--warning-border);
}

.dashboard-build-running {
  border-color: var(--brand-stroke-1);
}

.dashboard-development-environment {
  padding: 16px 20px;
  border-top: 1px solid var(--neutral-stroke-2);
}

.dashboard-development-environment .dashboard-environment-flow {
  padding: 0;
}

.dashboard-development-environment .dashboard-environment {
  border-color: var(--brand-stroke-1);
}

.dashboard-development-environment .dashboard-environment-header {
  background: var(--brand-background-2);
}

.dashboard-development-environment .dashboard-environment-main {
  padding: 12px 14px;
}

.dashboard-environment-flow {
  align-items: stretch;
  gap: 0;
  padding: 0;
  overflow-x: auto;
  scrollbar-width: thin;
}

.dashboard-environment {
  flex: 1 1 260px;
  min-width: 260px;
  border-color: var(--neutral-stroke-2);
  border-radius: var(--radius-large);
  background: var(--neutral-background-2);
}

.dashboard-environment-header {
  align-items: flex-start;
  padding: 12px 14px;
  background: var(--neutral-background-2);
}

.dashboard-environment-title {
  min-width: 0;
}

.dashboard-environment-title strong {
  gap: 7px;
  font-size: 14px;
}

.dashboard-environment-header-actions {
  display: flex;
  align-items: center;
  flex: none;
  gap: 4px;
}

.dashboard-development-badge {
  display: inline-flex;
  align-items: center;
  height: 20px;
  padding: 0 6px;
  border-radius: var(--radius-small);
  background: var(--brand-background);
  color: var(--neutral-foreground-on-brand);
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.02em;
}

.dashboard-environment-main {
  gap: 8px;
  padding: 12px 14px;
}

.dashboard-state {
  gap: 4px;
  font-size: 11px;
}

.dashboard-deployment {
  font-size: 12px;
  white-space: normal;
}

.dashboard-deployment-items {
  gap: 6px;
}

.dashboard-deployment-date {
  font-size: 11px;
}

.dashboard-pending-deployment {
  align-items: center;
  gap: 8px;
}

.dashboard-environment-actions {
  margin-top: 4px;
  gap: 6px;
}

.dashboard-job-inline {
  max-width: 100%;
  padding: 4px 8px;
  font-size: 11px;
}

.dashboard-build-action,
.dashboard-approve-button {
  min-height: 30px;
  padding: 5px 10px;
  border-radius: var(--radius-medium);
  font-size: 12px;
  line-height: 1.2;
}

.dashboard-build-action {
  border-color: var(--neutral-stroke-1);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
}

.dashboard-build-action.dashboard-build-idle {
  border-color: var(--brand-stroke-1);
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
}

.dashboard-build-action:hover {
  background: var(--neutral-background-3);
  filter: none;
}

.dashboard-build-action.dashboard-build-idle:hover {
  background: var(--brand-background-3);
}

.dashboard-build-action.dashboard-build-success {
  border-color: var(--success-border);
  background: var(--success-background);
  color: var(--success-foreground);
}

.dashboard-build-action.dashboard-build-failed {
  border-color: var(--danger-border);
  background: var(--danger-background);
  color: var(--danger-foreground);
}

.dashboard-build-action.dashboard-build-running {
  border-color: var(--brand-stroke-1);
  background: var(--running-background);
  color: var(--running-foreground);
}

.dashboard-approve-button {
  border-color: var(--brand-background);
  background: var(--brand-background);
  color: var(--neutral-foreground-on-brand);
}

.dashboard-approve-button:hover {
  border-color: var(--brand-background-hover);
  background: var(--brand-background-hover);
}

.dashboard-analysis {
  display: flex;
  align-items: center;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 8px 12px;
  margin-top: 4px;
  padding-top: 10px;
  border-top: 1px dashed var(--neutral-stroke-1);
}

.dashboard-analysis-info {
  display: flex;
  align-items: center;
  flex: 1 1 180px;
  flex-wrap: wrap;
  gap: 6px;
  min-width: 0;
  color: var(--neutral-foreground-3);
  font-size: 11px;
}

.dashboard-analysis-info > .icon {
  width: 14px;
  height: 14px;
  color: var(--brand-foreground-1);
}

.dashboard-analysis-last {
  color: var(--neutral-foreground-3);
  font-size: 11px;
}

.dashboard-analysis-last a {
  color: inherit;
  font-weight: 600;
  text-decoration: underline;
}

.dashboard-analysis-last.is-succeeded {
  color: var(--success-foreground);
}

.dashboard-analysis-last.is-failed {
  color: var(--danger-foreground);
}

.dashboard-analysis-last.is-running {
  color: var(--running-foreground);
}

.dashboard-analysis-badge {
  display: inline-flex;
  align-items: center;
  gap: 3px;
  height: 19px;
  padding: 0 5px;
  border: 1px solid var(--warning-border);
  border-radius: var(--radius-small);
  background: var(--warning-background);
  color: var(--warning-foreground);
  font-size: 10px;
  font-weight: 700;
}

.dashboard-analysis-badge .icon {
  width: 11px;
  height: 11px;
}

.dashboard-analysis-badge.is-scheduled {
  border-color: var(--brand-stroke-1);
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
}

.dashboard-compare-button {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  margin-left: auto;
  min-height: 28px;
  padding: 4px 9px;
  border: 1px solid var(--brand-stroke-1);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--brand-foreground-1);
  font: inherit;
  font-size: 11px;
  font-weight: 600;
  cursor: pointer;
}

.dashboard-compare-button .icon {
  width: 13px;
  height: 13px;
}

.dashboard-compare-button:hover {
  background: var(--brand-background-2);
}

.dashboard-compare-button:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.dashboard-approvals {
  margin-top: 18px;
  padding: 16px 18px;
  border: 1px solid var(--warning-border);
  border-radius: var(--radius-large);
  background: var(--warning-background);
}

.dashboard-approvals h2 {
  margin-bottom: 8px;
  font-size: 15px;
}

.dashboard-approval-row {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 6px 10px;
  padding: 4px 0;
  color: var(--neutral-foreground-2);
  font-size: 12px;
}

.dashboard-approval-row a {
  color: var(--brand-foreground-1);
  font-weight: 600;
}

.dashboard-environment-connector {
  min-width: 24px;
}

.dashboard-environment-connector::after {
  top: calc(50% - 4px);
}

.dashboard-board .icon {
  vertical-align: middle;
}

@media (max-width: 900px) {
  .dashboard-branch-header {
    align-items: flex-start;
  }

  .dashboard-environment {
    min-width: 240px;
  }
}

@media (max-width: 640px) {
  .dashboard-header {
    flex-direction: column;
  }

  .dashboard-toolbar {
    width: 100%;
    justify-content: flex-end;
  }

  .dashboard-controls {
    align-items: stretch;
    flex-direction: column;
  }

  .dashboard-filter {
    max-width: none;
  }

  .dashboard-release-heading {
    align-items: flex-start;
    flex-direction: column;
  }

  .dashboard-environment-flow {
    flex-direction: column;
    gap: 0;
    overflow: visible;
  }

  .dashboard-environment {
    width: 100%;
    min-width: 0;
  }

  .dashboard-environment-connector {
    align-self: flex-start;
    width: 2px;
    min-width: 0;
    min-height: 18px;
    margin-left: 30px;
    border-top: 0;
    border-left: 2px solid var(--neutral-stroke-2);
  }

  .dashboard-environment-connector::after {
    top: auto;
    right: auto;
    bottom: -1px;
    left: -5px;
    border-top: 6px solid var(--neutral-stroke-2);
    border-right: 4px solid transparent;
    border-bottom: 0;
    border-left: 4px solid transparent;
  }
}

/* Release-dashboard presentation: flat page, section bars, environment cards and a
   deployment matrix. This intentionally follows the host product's release view rather
   than the rounded setup cards used by the rest of the wizard. */
:root.dashboard-mode body {
  background: var(--neutral-background-1);
}

:root.dashboard-mode .repo-chip {
  display: none;
}

.dashboard-header-slot {
  display: flex;
  align-items: center;
  flex: 1 1 auto;
  gap: 10px;
  min-width: 0;
  padding-left: 16px;
  border-left: 1px solid var(--neutral-stroke-2);
}

/* The embedding launcher owns the product header. Keep the dashboard title and
   actions visible without duplicating the brand or provider badges. */
:root.embedded.dashboard-mode .shell-header {
  display: flex;
}

:root.embedded.dashboard-mode .brand,
:root.embedded.dashboard-mode .header-meta > .pill,
:root.embedded.dashboard-mode .header-meta > .theme-toggle {
  display: none;
}

:root.embedded.dashboard-mode .dashboard-header-slot {
  padding-left: 0;
  border-left: 0;
}

.dashboard-header-title {
  overflow: hidden;
  color: var(--neutral-foreground-1);
  font-size: 18px;
  font-weight: 600;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.dashboard-preview-badge {
  display: inline-flex;
  align-items: center;
  height: 20px;
  padding: 0 6px;
  border: 1px solid var(--warning-border);
  border-radius: var(--radius-small);
  background: var(--warning-background);
  color: var(--warning-foreground);
  font-size: 10px;
  font-weight: 700;
  white-space: nowrap;
}

.dashboard-header-actions .btn {
  min-height: 30px;
}

.dashboard-subtitle-row {
  margin: 0 0 4px;
}

.sr-only {
  position: absolute;
  width: 1px;
  height: 1px;
  padding: 0;
  margin: -1px;
  overflow: hidden;
  clip: rect(0, 0, 0, 0);
  white-space: nowrap;
  border: 0;
}

.dashboard-shell {
  max-width: none;
  padding: 0;
  border: 0;
  border-radius: 0;
  background: transparent;
  box-shadow: none;
}

.dashboard-header {
  align-items: center;
  flex-wrap: wrap;
  gap: 16px;
  margin: 0;
  padding: 8px 0 18px;
  border-bottom: 1px solid var(--neutral-stroke-2);
}

.dashboard-heading .eyebrow {
  display: none;
}

.dashboard-heading h1 {
  font-size: 24px;
}

.dashboard-subtitle {
  margin-top: 6px;
  font-size: 12px;
}

.dashboard-header-actions {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px;
}

.dashboard-header-actions .btn {
  min-height: 34px;
  border-radius: var(--radius-medium);
}

.dashboard-statusline {
  min-height: 24px;
  margin: 10px 0 12px;
  font-size: 11px;
}

.dashboard-controls {
  align-items: center;
  margin: 0 0 18px;
}

.dashboard-view-switch {
  gap: 4px;
  padding: 0;
  border: 0;
  background: transparent;
}

.dashboard-view-label {
  display: none;
}

.dashboard-view-option {
  min-height: 30px;
  padding: 4px 11px;
  border: 1px solid transparent;
  border-radius: var(--radius-medium);
  font-size: 12px;
}

.dashboard-view-option.is-active {
  border-color: var(--neutral-stroke-2);
  background: var(--neutral-background-1);
  box-shadow: none;
}

.dashboard-filter {
  flex: 1 1 220px;
  max-width: 360px;
}

.dashboard-filter .search-input {
  min-height: 32px;
  border-radius: var(--radius-medium);
  font-size: 12px;
}

.dashboard-board {
  gap: 24px;
}

.dashboard-branch-lane {
  overflow: visible;
  border: 0;
  border-radius: 0;
  background: transparent;
  box-shadow: none;
}

.dashboard-lane-bar,
.dashboard-section-bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 8px 16px;
  padding: 10px 16px;
  border-top: 1px solid var(--neutral-stroke-2);
  border-bottom: 1px solid var(--neutral-stroke-2);
  background: var(--neutral-background-3);
}

.dashboard-lane-bar h2,
.dashboard-section-bar h3 {
  margin: 0;
  font-size: 16px;
  font-weight: 600;
}

.dashboard-lane-title {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px 10px;
  min-width: 0;
}

.dashboard-lane-title .dashboard-branch-icon {
  display: grid;
  width: 28px;
  height: 28px;
  flex: none;
  place-items: center;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: 50%;
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-2);
}

.dashboard-lane-title .dashboard-branch-icon .icon {
  width: 16px;
  height: 16px;
}

.dashboard-lane-actions {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px;
}

.dashboard-section-meta {
  color: var(--neutral-foreground-3);
  font-size: 12px;
}

.dashboard-running-bar {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px;
  padding: 8px 16px;
  border-bottom: 1px solid var(--neutral-stroke-2);
}

.dashboard-env-grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(240px, 1fr));
  gap: 16px;
  padding: 16px;
}

.dashboard-env-card {
  display: flex;
  flex-direction: column;
  gap: 9px;
  padding: 16px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-large);
  background: var(--neutral-background-1);
  box-shadow: var(--shadow-2);
}

.dashboard-env-card-header {
  display: flex;
  align-items: flex-start;
  gap: 10px;
}

.dashboard-env-status-icon {
  display: grid;
  width: 28px;
  height: 28px;
  flex: none;
  place-items: center;
  border-radius: 50%;
  background: var(--success-foreground);
  color: var(--neutral-background-1);
}

.dashboard-env-status-icon .icon {
  width: 16px;
  height: 16px;
}

.dashboard-env-status-icon.is-failed {
  background: var(--danger-foreground);
}

.dashboard-env-status-icon.is-pending {
  background: var(--warning-foreground);
}

.dashboard-env-status-icon.is-empty {
  background: var(--neutral-foreground-3);
}

.dashboard-env-card-title {
  display: flex;
  align-items: center;
  flex: 1;
  flex-wrap: wrap;
  gap: 8px;
  min-width: 0;
}

.dashboard-env-card-title strong {
  font-size: 15px;
}

.dashboard-env-available {
  display: inline-flex;
  align-items: center;
  gap: 3px;
  padding: 2px 7px;
  border: 1px solid var(--brand-background-3);
  border-radius: var(--radius-circular);
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
  font-size: 10px;
  font-weight: 600;
  white-space: nowrap;
}

.dashboard-env-available .icon {
  width: 11px;
  height: 11px;
}

.dashboard-env-card-actions {
  display: flex;
  align-items: center;
  flex: none;
  gap: 4px;
}

.dashboard-icon-action,
.dashboard-env-card-actions .dashboard-settings-button {
  display: grid;
  width: 30px;
  height: 30px;
  padding: 0;
  place-items: center;
  border: 1px solid var(--brand-background-3);
  border-radius: var(--radius-medium);
  background: var(--brand-background-2);
  color: var(--brand-foreground-1);
  cursor: pointer;
}

.dashboard-icon-action .icon,
.dashboard-env-card-actions .dashboard-settings-button .icon {
  width: 16px;
  height: 16px;
}

.dashboard-icon-action:hover,
.dashboard-env-card-actions .dashboard-settings-button:hover {
  background: var(--brand-background-3);
  color: var(--brand-foreground-2);
}

.dashboard-env-card-status {
  color: var(--neutral-foreground-1);
  font-size: 13px;
  font-weight: 600;
}

.dashboard-env-card.is-failed .dashboard-env-card-status {
  color: var(--danger-foreground);
}

.dashboard-env-card.is-pending .dashboard-env-card-status {
  color: var(--warning-foreground);
}

.dashboard-env-card-detail {
  min-height: 18px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
}

.dashboard-env-card-detail a {
  color: inherit;
  font-weight: 600;
  text-decoration: underline;
}

.dashboard-env-card-detail .is-succeeded {
  color: var(--success-foreground);
}

.dashboard-env-card-detail .is-failed {
  color: var(--danger-foreground);
}

.dashboard-env-card-detail .is-running {
  color: var(--running-foreground);
}

.dashboard-env-card-running {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}

.dashboard-env-card-footer {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
  margin-top: auto;
}

.dashboard-env-action,
.dashboard-approve-button {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  min-height: 28px;
  padding: 4px 9px;
  border-radius: var(--radius-medium);
  font: inherit;
  font-size: 11px;
  font-weight: 600;
  cursor: pointer;
}

.dashboard-env-action {
  border: 1px solid var(--neutral-stroke-1);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
}

.dashboard-env-action:hover {
  background: var(--neutral-background-3);
}

.dashboard-env-action .icon {
  width: 13px;
  height: 13px;
}

.dashboard-env-action.is-failed {
  border-color: var(--danger-border);
  background: var(--danger-background);
  color: var(--danger-foreground);
}

.dashboard-env-action.is-running {
  border-color: var(--brand-stroke-1);
  background: var(--running-background);
  color: var(--running-foreground);
}

.dashboard-approve-button {
  border: 1px solid var(--brand-background);
  background: var(--brand-background);
  color: var(--neutral-foreground-on-brand);
}

.dashboard-approve-button:hover {
  border-color: var(--brand-background-hover);
  background: var(--brand-background-hover);
}

.dashboard-approve-button .icon {
  width: 13px;
  height: 13px;
}

.dashboard-commits {
  margin-top: 18px;
}

.dashboard-commit-track {
  display: flex;
  gap: 10px;
  overflow-x: auto;
  padding: 16px;
  border-bottom: 1px solid var(--neutral-stroke-2);
}

.dashboard-commit {
  flex: 0 0 240px;
  min-width: 240px;
  gap: 8px;
  padding: 12px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-large);
  background: var(--neutral-background-1);
  text-align: left;
}

.dashboard-commit:hover {
  border-color: var(--neutral-stroke-1);
  background: var(--neutral-background-2);
}

.dashboard-deployments {
  margin-top: 18px;
}

.dashboard-deployments-scroll {
  overflow-x: auto;
}

.dashboard-release-table {
  width: 100%;
  min-width: 620px;
  border-collapse: collapse;
  font-size: 13px;
}

.dashboard-release-table th,
.dashboard-release-table td {
  padding: 12px 16px;
  border-bottom: 1px solid var(--neutral-stroke-2);
  text-align: left;
  vertical-align: middle;
}

.dashboard-release-table thead th {
  color: var(--neutral-foreground-3);
  font-size: 11px;
  font-weight: 600;
  letter-spacing: 0.02em;
  text-transform: uppercase;
}

.dashboard-release-cell {
  width: 240px;
  font-weight: 400;
  vertical-align: top;
}

.dashboard-release-title {
  display: block;
  font-size: 14px;
  font-weight: 600;
}

.dashboard-release-title a,
.dashboard-release-link {
  color: inherit;
  text-decoration: none;
}

.dashboard-release-title a:hover,
.dashboard-release-link:hover {
  text-decoration: underline;
}

.dashboard-release-time {
  display: block;
  margin-top: 2px;
  color: var(--neutral-foreground-3);
  font-size: 11px;
}

.dashboard-release-message {
  display: block;
  margin-top: 2px;
  overflow: hidden;
  color: var(--neutral-foreground-2);
  font-size: 11px;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.dashboard-release-pinned {
  display: inline-flex;
  margin-top: 4px;
  padding: 1px 5px;
  border: 1px solid var(--warning-border);
  border-radius: var(--radius-small);
  background: var(--warning-background);
  color: var(--warning-foreground);
  font-size: 10px;
  font-weight: 600;
}

.dashboard-release-env-cell {
  min-width: 180px;
}

.dashboard-release-deployment {
  display: flex;
  align-items: flex-start;
  gap: 8px;
}

.dashboard-release-check {
  display: grid;
  width: 20px;
  height: 20px;
  flex: none;
  place-items: center;
  border-radius: 50%;
  background: var(--success-foreground);
  color: var(--neutral-background-1);
}

.dashboard-release-check .icon {
  width: 12px;
  height: 12px;
}

.dashboard-release-check.is-superseded {
  opacity: 0.35;
}

.dashboard-release-check.is-pending {
  background: var(--warning-foreground);
}

.dashboard-release-check.is-failed {
  background: var(--danger-foreground);
}

.dashboard-release-version {
  display: block;
  color: var(--neutral-foreground-1);
  font-size: 13px;
  font-weight: 600;
  text-decoration: none;
}

.dashboard-release-version:hover {
  text-decoration: underline;
}

.dashboard-release-state {
  display: block;
  font-size: 13px;
  font-weight: 600;
}

.dashboard-release-note {
  display: block;
  margin-top: 2px;
  color: var(--neutral-foreground-3);
  font-size: 10px;
}

.dashboard-release-empty {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  color: var(--neutral-foreground-3);
  font-size: 11px;
}

.dashboard-release-empty .icon {
  width: 16px;
  height: 16px;
}

.dashboard-deploy-button {
  min-height: 30px;
  padding: 4px 12px;
  border: 1px solid var(--brand-stroke-1);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--brand-foreground-1);
  font: inherit;
  font-size: 12px;
  font-weight: 600;
  cursor: pointer;
}

.dashboard-deploy-button:hover {
  background: var(--brand-background-2);
}

.dashboard-deploy-button:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.dashboard-approve-release {
  display: inline-flex;
  align-items: center;
  min-height: 26px;
  margin-top: 4px;
  padding: 3px 9px;
  border: 1px solid var(--brand-background);
  border-radius: var(--radius-medium);
  background: var(--brand-background);
  color: var(--neutral-foreground-on-brand);
  font: inherit;
  font-size: 11px;
  font-weight: 600;
  cursor: pointer;
}

.dashboard-approve-release:hover {
  background: var(--brand-background-hover);
}

.dashboard-release-group-row td {
  padding: 0;
  border-top: 1px dashed var(--neutral-stroke-1);
  background: var(--neutral-background-2);
}

.dashboard-release-group-toggle {
  display: flex;
  align-items: center;
  gap: 8px;
  width: 100%;
  padding: 8px 16px;
  border: 0;
  background: transparent;
  color: var(--neutral-foreground-2);
  font: inherit;
  font-size: 11px;
  font-weight: 600;
  text-align: left;
  cursor: pointer;
}

.dashboard-release-group-toggle:hover {
  background: var(--neutral-background-3);
}

.dashboard-release-group-toggle:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: -2px;
}

.dashboard-release-group-chevron {
  width: 14px;
  height: 14px;
  flex: none;
  transition: transform 120ms var(--curve-easy-ease);
}

.dashboard-release-group-toggle.is-expanded .dashboard-release-group-chevron {
  transform: rotate(90deg);
}

.dashboard-release-group-range {
  color: var(--neutral-foreground-3);
  font-weight: 400;
}

.dashboard-deployments-note {
  display: flex;
  align-items: flex-start;
  gap: 6px;
  padding: 8px 16px 16px;
  color: var(--neutral-foreground-3);
  font-size: 11px;
}

.dashboard-deployments-note .icon {
  width: 14px;
  height: 14px;
  flex: none;
  margin-top: 1px;
}

.dashboard-empty {
  padding: 16px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
}

.dashboard-unmapped-approvals {
  display: flex;
  align-items: flex-start;
  gap: 8px;
  margin-top: 18px;
  padding: 12px 16px;
  border: 1px solid var(--warning-border);
  border-radius: var(--radius-large);
  background: var(--warning-background);
  color: var(--neutral-foreground-2);
  font-size: 12px;
}

.dashboard-unmapped-approvals .icon {
  width: 16px;
  height: 16px;
  flex: none;
  margin-top: 1px;
}

.dashboard-unmapped-approvals strong {
  display: block;
  margin-bottom: 4px;
}

.dashboard-unmapped-approvals span {
  display: block;
}

/* Fluent TextField and segmented control */

.field {
  display: grid;
  gap: 4px;
  margin-top: 16px;
}

.field label {
  color: var(--neutral-foreground-1);
  font-size: 14px;
  font-weight: 600;
}

.field-control {
  display: flex;
  gap: 8px;
}

.field-control > .btn {
  flex: 0 0 auto;
}

.field-input {
  width: 100%;
  min-height: 32px;
  padding: 4px 10px;
  border: 1px solid var(--neutral-stroke-1);
  border-bottom: 2px solid var(--neutral-stroke-accessible);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  font: inherit;
  font-size: 14px;
}

.field-input:hover {
  border-bottom-color: var(--neutral-foreground-2);
}

.field-input:focus {
  outline: none;
  border-color: var(--neutral-stroke-1);
  border-bottom: 2px solid var(--brand-stroke-1);
}

.field-multiline {
  min-height: 220px;
  padding: 10px;
  resize: vertical;
  font-family: ui-monospace, SFMono-Regular, Consolas, "Liberation Mono", monospace;
  font-size: 13px;
  line-height: 1.45;
}

.field-hint {
  color: var(--neutral-foreground-3);
  font-size: 12px;
}

.search-field {
  margin-top: 16px;
}

.search-control {
  position: relative;
  display: flex;
  align-items: center;
}

.search-control .search-icon {
  position: absolute;
  left: 10px;
  z-index: 1;
  width: 16px;
  height: 16px;
  color: var(--neutral-foreground-3);
  pointer-events: none;
}

.search-input {
  padding-left: 32px;
  padding-right: 64px;
}

.search-input::-webkit-search-cancel-button {
  display: none;
}

.search-clear {
  position: absolute;
  right: 4px;
  height: 24px;
  padding: 0 6px;
  border: 1px solid transparent;
  border-radius: var(--radius-small);
  background: transparent;
  color: var(--brand-foreground-1);
  font: inherit;
  font-size: 12px;
  font-weight: 600;
  cursor: pointer;
}

.search-clear:hover {
  background: var(--neutral-background-3);
}

.search-clear:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.no-results {
  margin: 12px 0 0;
  text-align: center;
}

.field-error {
  position: relative;
  padding: 6px 8px 6px 26px;
  border-radius: var(--radius-medium);
  background: var(--danger-background);
  color: var(--danger-foreground);
  font-size: 12px;
  font-weight: 600;
}

.field-error::before {
  content: "!";
  position: absolute;
  left: 8px;
  top: 6px;
  display: grid;
  place-items: center;
  width: 14px;
  height: 14px;
  border-radius: 50%;
  background: var(--danger-foreground);
  color: var(--neutral-background-1);
  font-size: 10px;
  font-weight: 700;
}

.segmented {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin-top: 16px;
}

.segmented .btn {
  min-width: 96px;
}

/* Fluent tables and description lists */

.blocks {
  display: grid;
  gap: 16px;
  margin-top: 16px;
}

/* A prompt's queued summary tables already sit inside their own card. */
.context-card .blocks {
  margin-top: 0;
}

.block-title {
  margin: 0 0 8px;
  color: var(--neutral-foreground-2);
  font-size: 14px;
  font-weight: 600;
}

.metrics {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
  gap: 8px;
}

.metric {
  padding: 10px 12px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-large);
  background: var(--neutral-background-2);
}

.metric-value {
  display: block;
  color: var(--neutral-foreground-1);
  font-size: 20px;
  font-weight: 600;
  line-height: 1.2;
}

.metric-label {
  display: block;
  margin-top: 2px;
  color: var(--neutral-foreground-2);
  font-size: 12px;
  font-weight: 600;
}

.metric-detail {
  display: block;
  margin-top: 2px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
}

.table-wrap {
  overflow: auto;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-large);
}

.data-table {
  width: 100%;
  min-width: 520px;
  border-collapse: collapse;
  font-size: 13px;
}

.data-table th {
  padding: 8px 12px;
  border-bottom: 1px solid var(--neutral-stroke-2);
  background: var(--neutral-background-2);
  color: var(--neutral-foreground-2);
  font-size: 12px;
  font-weight: 600;
  text-align: left;
  white-space: nowrap;
}

.data-table td {
  padding: 8px 12px;
  border-bottom: 1px solid var(--neutral-stroke-3);
  color: var(--neutral-foreground-1);
  vertical-align: top;
}

.data-table tr:last-child td {
  border-bottom: 0;
}

.kv {
  display: grid;
  grid-template-columns: minmax(140px, 0.4fr) 1fr;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-large);
  overflow: hidden;
}

.kv-key,
.kv-value {
  padding: 8px 12px;
  border-bottom: 1px solid var(--neutral-stroke-3);
  font-size: 13px;
}

.kv-key {
  background: var(--neutral-background-2);
  color: var(--neutral-foreground-2);
  font-weight: 600;
}

.kv-value {
  color: var(--neutral-foreground-1);
}

.resource-list,
.file-list,
.next-links {
  display: grid;
  gap: 4px;
}

.resource,
.file-row,
.next-link {
  display: flex;
  align-items: center;
  gap: 8px;
  min-height: 36px;
  padding: 6px 10px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  font-size: 13px;
}

.file-row {
  width: 100%;
  font: inherit;
  text-align: left;
  cursor: pointer;
}

.file-row:hover {
  background: var(--neutral-background-2);
  border-color: var(--neutral-stroke-1);
}

.file-row:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.review-list-heading {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
}

.review-plan-notes {
  margin: 0;
  padding-left: 20px;
  color: var(--neutral-foreground-2);
}

.apply-confirmation-warnings {
  margin-top: 16px;
  padding: 12px 14px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-2);
}

.apply-confirmation-warnings .block-title {
  margin-top: 0;
}

.apply-confirmation-warnings ul {
  margin: 0;
  padding-left: 20px;
  color: var(--neutral-foreground-2);
}

.review-action-list,
.review-item-links {
  display: grid;
  gap: 6px;
}

.review-action-group {
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-2);
}

.review-action-group > summary {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 10px 12px;
  color: var(--neutral-foreground-1);
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
}

.review-group-icon {
  display: grid;
  flex: none;
  place-items: center;
  width: 20px;
  height: 20px;
  color: var(--neutral-foreground-2);
}

.review-group-icon .icon {
  width: 17px;
  height: 17px;
}

.review-action-target-groups {
  display: grid;
  gap: 8px;
  padding: 0 10px 10px;
}

.review-action-target-group {
  margin: 0;
  padding: 8px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
}

.review-action-target-group > summary {
  display: flex;
  align-items: center;
  padding: 2px 2px 8px;
  color: var(--neutral-foreground-2);
  font-size: 12px;
  font-weight: 600;
  cursor: pointer;
}

.review-action {
  display: flex;
  align-items: center;
  gap: 10px;
  width: 100%;
  min-height: 48px;
  padding: 8px 12px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  font: inherit;
  text-align: left;
  cursor: pointer;
}

.review-action:hover {
  background: var(--neutral-background-2);
  border-color: var(--neutral-stroke-1);
}

.review-action:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.review-action-main {
  display: grid;
  flex: 1;
  min-width: 0;
  gap: 4px;
}

.review-action-header {
  display: flex;
  align-items: center;
  gap: 8px;
  min-width: 0;
}

.review-action-icon,
.outcome-action-icon {
  display: grid;
  flex: none;
  place-items: center;
  width: 30px;
  height: 30px;
  border-radius: var(--radius-medium);
  background: var(--neutral-background-2);
  color: var(--neutral-foreground-2);
}

.review-action-icon .icon,
.outcome-action-icon .icon {
  width: 17px;
  height: 17px;
}

.review-action-label {
  flex: 1;
  max-width: 100%;
  overflow: hidden;
  font-size: 13px;
  font-weight: 600;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.review-action-summary {
  display: -webkit-box;
  overflow: hidden;
  color: var(--neutral-foreground-2);
  font-size: 12px;
  line-height: 1.4;
  -webkit-box-orient: vertical;
  -webkit-line-clamp: 2;
}

.review-list-status {
  color: var(--neutral-foreground-3);
  font-size: 12px;
  text-align: right;
}

.review-item-detail {
  display: grid;
  gap: 12px;
}

.review-item-detail p {
  display: grid;
  gap: 4px;
  margin: 0;
}

.review-item-description {
  padding: 12px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  color: var(--neutral-foreground-2);
  font-size: 13px;
  line-height: 1.5;
  white-space: pre-wrap;
}

.outcome-groups,
.outcome-target-groups,
.outcome-target-group,
.outcome-action-list {
  display: grid;
  gap: 8px;
}

.outcome-group {
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-2);
}

.outcome-group > summary {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 10px 12px;
  color: var(--neutral-foreground-1);
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
}

.outcome-target-groups {
  padding: 0 10px 10px;
}

.outcome-group-icon {
  display: grid;
  flex: none;
  place-items: center;
  width: 20px;
  height: 20px;
  color: var(--neutral-foreground-2);
}

.outcome-group-icon .icon {
  width: 17px;
  height: 17px;
}

.outcome-target-group {
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-2);
}

.outcome-target-group > summary {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 10px 12px;
  color: var(--neutral-foreground-1);
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
  cursor: pointer;
}

.outcome-target-group {
  margin: 0;
  background: var(--neutral-background-1);
}

.outcome-action-list {
  padding: 0 8px 8px;
}

.outcome-action {
  padding: 8px 10px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
}

.outcome-action > summary {
  display: flex;
  align-items: center;
  gap: 8px;
  cursor: pointer;
}

.outcome-group > summary::before,
.outcome-target-group > summary::before,
.outcome-action > summary::before {
  content: '>';
  display: inline-block;
  flex: none;
  width: 12px;
  color: var(--neutral-foreground-3);
  font-size: 13px;
  font-weight: 700;
}

.outcome-group[open] > summary::before,
.outcome-target-group[open] > summary::before,
.outcome-action[open] > summary::before {
  transform: rotate(90deg);
}

.outcome-action-title {
  display: flex;
  align-items: center;
  gap: 8px;
  min-width: 0;
}

.outcome-action-title strong {
  flex: 1;
  min-width: 0;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.outcome-action-summary {
  margin: 0 0 8px;
  color: var(--neutral-foreground-2);
  font-size: 12px;
  line-height: 1.4;
}

.outcome-status {
  flex: none;
  color: var(--neutral-foreground-2);
  font-size: 11px;
  font-weight: 700;
}

.outcome-status.is-complete {
  color: var(--success-foreground);
}

.outcome-status.is-pending {
  color: var(--warning-foreground);
}

.outcome-status.is-uncertain {
  color: var(--danger-foreground);
}

.outcome-action-content {
  padding: 8px 0 0 10px;
  color: var(--neutral-foreground-2);
  font-size: 12px;
  line-height: 1.5;
  white-space: pre-wrap;
}

.outcome-action-content p {
  margin: 5px 0;
}

.status-dot {
  flex: none;
  width: 8px;
  height: 8px;
  border-radius: 50%;
  background: var(--neutral-foreground-3);
}

.status-Added {
  background: var(--success-foreground);
}

.status-Modified {
  background: var(--warning-foreground);
}

.status-Deleted {
  background: var(--danger-foreground);
}

.status-chip {
  flex: none;
  display: inline-flex;
  align-items: center;
  height: 20px;
  padding: 0 6px;
  border-radius: var(--radius-small);
  background: var(--neutral-background-3);
  color: var(--neutral-foreground-2);
  font-size: 12px;
  font-weight: 600;
  text-transform: none;
}

.file-path {
  flex: 1;
  min-width: 0;
  overflow: hidden;
  color: var(--neutral-foreground-1);
  font-family: var(--font-family-monospace);
  font-size: 12px;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.resource-action {
  flex: none;
  color: var(--neutral-foreground-1);
  font-weight: 600;
}

.resource-target {
  color: var(--neutral-foreground-3);
}

.file-preview {
  max-height: 400px;
  margin: 0;
  padding: 12px;
  overflow: auto;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-large);
  background: var(--neutral-background-2);
  color: var(--neutral-foreground-1);
  font-family: var(--font-family-monospace);
  font-size: 12px;
  line-height: 1.5;
  white-space: pre-wrap;
  word-break: break-word;
}

/* Fluent code/diff surface */

.diff-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 16px;
  flex-wrap: wrap;
}

.diff-file {
  margin: 4px 0 0;
  color: var(--neutral-foreground-3);
  font-family: var(--font-family-monospace);
  font-size: 12px;
}

.diff-legend {
  display: flex;
  gap: 12px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
  font-weight: 600;
}

.diff-scroll {
  max-height: 58vh;
  margin-top: 16px;
  overflow: auto;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-large);
  background: var(--neutral-background-1);
}

.diff-table {
  min-width: 760px;
  font-family: var(--font-family-monospace);
  font-size: 12px;
  line-height: 1.5;
}

.diff-context-collapsed {
  border-top: 1px solid var(--neutral-stroke-3);
  background: var(--neutral-background-2);
}

.diff-context-collapsed > summary {
  padding: 4px 10px;
  color: var(--neutral-foreground-2);
  cursor: pointer;
  font-family: var(--font-family-base);
  font-size: 12px;
}

.diff-context-rows .diff-row:first-child {
  border-top: 1px solid var(--neutral-stroke-3);
}

.diff-header {
  position: sticky;
  top: 0;
  z-index: 2;
  display: grid;
  grid-template-columns: 1fr 1fr;
  border-bottom: 1px solid var(--neutral-stroke-2);
  background: var(--neutral-background-2);
  color: var(--neutral-foreground-2);
  font-family: var(--font-family-base);
  font-size: 12px;
  font-weight: 600;
}

.diff-header span {
  padding: 6px 10px;
}

.diff-header span + span {
  border-left: 1px solid var(--neutral-stroke-2);
}

.diff-row {
  display: grid;
  grid-template-columns: 1fr 1fr;
}

.diff-row + .diff-row {
  border-top: 1px solid var(--neutral-stroke-3);
}

.diff-cell {
  min-height: 18px;
  padding: 0 10px;
  white-space: pre-wrap;
  word-break: break-word;
}

.diff-cell + .diff-cell {
  border-left: 1px solid var(--neutral-stroke-3);
}

.diff-row.is-deleted .diff-cell:first-child {
  background: var(--danger-background);
  color: var(--danger-foreground);
}

.diff-row.is-added .diff-cell:last-child {
  background: var(--success-background);
  color: var(--success-foreground);
}

.diff-row.is-modified .diff-cell:first-child {
  background: var(--danger-background);
  color: var(--danger-foreground);
}

.diff-row.is-modified .diff-cell:last-child {
  background: var(--success-background);
  color: var(--success-foreground);
}

.diff-row.is-notice .diff-cell {
  padding: 4px 10px;
  background: var(--warning-background);
  color: var(--warning-foreground);
  font-family: var(--font-family-base);
  font-weight: 600;
}

/* Fluent result page */

.complete-hero {
  display: grid;
  justify-items: center;
  gap: 8px;
  padding: 8px 0 16px;
  text-align: center;
}

.complete-tick {
  display: grid;
  place-items: center;
  width: 48px;
  height: 48px;
  margin-bottom: 4px;
  border-radius: 50%;
  background: var(--success-background);
  color: var(--success-foreground);
}

.complete-tick svg {
  width: 24px;
  height: 24px;
}

.complete-hero h1 {
  font-size: clamp(22px, 2.8vw, 28px);
}

.complete-hero .lede {
  max-width: 60ch;
}

.summary-grid {
  display: grid;
  grid-template-columns: minmax(140px, 0.35fr) 1fr;
  margin: 16px 0 0;
  border-top: 1px solid var(--neutral-stroke-2);
}

.summary-item {
  display: contents;
}

.summary-label,
.summary-value {
  margin: 0;
  padding: 8px 0;
  border-bottom: 1px solid var(--neutral-stroke-3);
  font-size: 13px;
}

.summary-label {
  color: var(--neutral-foreground-3);
  font-weight: 600;
}

.summary-value {
  color: var(--neutral-foreground-1);
  overflow-wrap: anywhere;
}

.next-link {
  justify-content: space-between;
  text-decoration: none;
  transition: background var(--duration-fast) var(--curve-easy-ease);
}

.next-link:hover {
  background: var(--neutral-background-2);
  border-color: var(--neutral-stroke-1);
}

.next-link:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.next-link-arrow {
  color: var(--neutral-foreground-3);
  font-size: 16px;
  line-height: 1;
}

.finished-note {
  margin-top: 20px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
  text-align: center;
}

/* Fluent MessageBar (error) */

.error-details {
  max-height: 280px;
  margin: 16px 0 0;
  padding: 10px 12px;
  overflow: auto;
  border: 1px solid var(--danger-border);
  border-radius: var(--radius-medium);
  background: var(--danger-background);
  color: var(--danger-foreground);
  font-family: var(--font-family-monospace);
  font-size: 12px;
  line-height: 1.5;
  white-space: pre-wrap;
  word-break: break-word;
}

/* Sign-in modal (device code) */

.device-banner {
  position: fixed;
  top: 50%;
  left: 50%;
  transform: translate(-50%, -50%);
  z-index: 60;
  display: flex;
  align-items: flex-start;
  gap: 12px;
  width: min(560px, calc(100vw - 40px));
  max-height: calc(100vh - 40px);
  overflow: auto;
  margin: 0;
  padding: 20px;
  border: 1px solid var(--warning-border);
  border-radius: var(--radius-large);
  background: var(--warning-background);
  box-shadow: var(--shadow-16);
}

body.device-signin::before {
  content: "";
  position: fixed;
  inset: 0;
  z-index: 55;
  background: var(--busy-scrim);
  backdrop-filter: blur(2px);
}

body.device-signin #stage {
  pointer-events: none;
}

.device-mark {
  flex: none;
  display: grid;
  place-items: center;
  width: 20px;
  height: 20px;
  margin-top: 0;
  color: var(--warning-foreground);
}

.device-mark .icon {
  width: 20px;
  height: 20px;
}

.icon {
  display: inline-block;
  flex: none;
  width: 16px;
  height: 16px;
  vertical-align: middle;
}

.device-copy {
  flex: 1;
  min-width: 0;
}

.device-copy .eyebrow {
  color: var(--warning-foreground);
  margin-bottom: 2px;
}

.device-message {
  margin: 0;
  padding: 0;
  border: 0;
  background: transparent;
  color: var(--neutral-foreground-1);
  font-family: var(--font-family-monospace);
  font-size: 12px;
  line-height: 1.5;
  white-space: pre-wrap;
  word-break: break-word;
}

.device-actions {
  display: flex;
  gap: 8px;
  flex-wrap: wrap;
  margin-top: 8px;
}

/* Fluent panel / activity drawer */

.activity-fab {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  height: 28px;
  padding: 0 8px;
  border: 1px solid transparent;
  border-radius: var(--radius-medium);
  background: transparent;
  color: var(--neutral-foreground-2);
  font: inherit;
  font-size: 12px;
  font-weight: 600;
  cursor: pointer;
}

.activity-fab:hover {
  background: var(--neutral-background-3);
  color: var(--neutral-foreground-1);
}

.activity-fab:focus-visible {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 1px;
}

.activity-fab .icon {
  width: 16px;
  height: 16px;
}

.theme-toggle {
  width: 28px;
  height: 28px;
  padding: 0;
  display: inline-grid;
  place-items: center;
}

.theme-toggle .icon {
  width: 16px;
  height: 16px;
}

.activity-count {
  display: inline-grid;
  place-items: center;
  min-width: 20px;
  height: 20px;
  padding: 0 6px;
  border-radius: var(--radius-circular);
  background: var(--neutral-background-3);
  color: var(--neutral-foreground-2);
  font-size: 12px;
  font-weight: 600;
}

.activity-drawer {
  position: fixed;
  right: 20px;
  bottom: 72px;
  z-index: 41;
  display: none;
  flex-direction: column;
  width: min(440px, calc(100vw - 24px));
  max-height: min(520px, 60vh);
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-xlarge);
  background: var(--neutral-background-1);
  box-shadow: var(--shadow-64);
  overflow: hidden;
}

.activity-drawer.is-open {
  display: flex;
}

.activity-fab[aria-expanded="true"] {
  background: var(--neutral-background-3);
  color: var(--neutral-foreground-1);
}

.activity-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 12px 16px;
  border-bottom: 1px solid var(--neutral-stroke-2);
}

.activity-head h2 {
  font-size: 16px;
}

.activity-log {
  padding: 8px 16px 12px;
  overflow: auto;
  font-size: 12px;
  line-height: 1.5;
}

.log-entry {
  display: flex;
  gap: 8px;
  padding: 1px 0;
}

.log-time {
  flex: none;
  color: var(--neutral-foreground-3);
}

.log-text {
  min-width: 0;
  color: var(--neutral-foreground-2);
  white-space: pre-wrap;
  word-break: break-word;
}

.log-entry.is-error .log-text {
  color: var(--danger-foreground);
}

.log-entry.is-warn .log-text {
  color: var(--warning-foreground);
}

.log-entry.is-success .log-text {
  color: var(--success-foreground);
}

.log-entry.is-muted .log-text {
  color: var(--neutral-foreground-3);
}

/* Page footer and toast */

.shell-footer {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  flex-wrap: wrap;
  margin-top: 24px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
}

.footer-status {
  display: flex;
  align-items: center;
  gap: 12px;
  flex-wrap: wrap;
}

.stage-inner-working {
  min-height: calc(100vh - 260px);
  place-items: center;
}

.working-card {
  width: min(560px, 100%);
  padding: 32px;
  text-align: center;
}

.working-status {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 12px;
  max-width: 100%;
  margin-top: 20px;
  text-align: left;
}

.working-card .busy-spinner {
  width: 36px;
  height: 36px;
  flex: 0 0 auto;
  transform-origin: center;
  animation: spin 0.9s linear infinite;
}

.working-latest-output {
  min-width: 0;
  overflow: hidden;
  color: var(--neutral-foreground-2);
  text-overflow: ellipsis;
  white-space: nowrap;
}

.working-output {
  margin-top: 20px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-2);
  text-align: left;
  overflow: hidden;
}

.working-output-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  padding: 8px 12px;
  color: var(--neutral-foreground-3);
  font-size: 12px;
  text-transform: uppercase;
  letter-spacing: 0.04em;
  cursor: pointer;
  list-style: none;
}

.working-output-head::-webkit-details-marker {
  display: none;
}

.working-output[open] > .working-output-head {
  border-bottom: 1px solid var(--neutral-stroke-2);
}

.working-output-toggle {
  font-size: 11px;
  font-weight: 600;
  letter-spacing: normal;
  text-transform: none;
}

.working-output-log {
  max-height: 220px;
  overflow: auto;
  padding: 8px 12px;
  font-family: ui-monospace, SFMono-Regular, Consolas, 'Liberation Mono', monospace;
  font-size: 12px;
  line-height: 1.5;
}

.working-output-log .log-entry {
  padding: 1px 0;
}

.working-output-empty {
  color: var(--neutral-foreground-3);
}


.browse-toolbar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 10px;
  margin-bottom: 12px;
}

.browse-crumbs {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 4px;
  min-width: 0;
}

.browse-crumb {
  border: 0;
  background: transparent;
  color: var(--brand-foreground-1);
  font: inherit;
  font-size: 13px;
  padding: 2px 4px;
  border-radius: var(--radius-small);
  cursor: pointer;
}

.browse-crumb:hover,
.browse-crumb:focus-visible {
  background: var(--brand-background-2);
}

.browse-crumb.is-current {
  color: var(--neutral-foreground-1);
  font-weight: 600;
  cursor: default;
}

.browse-crumb-sep {
  color: var(--neutral-foreground-3);
  font-size: 12px;
}

.browse-actions {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}
.browse-upload {
  position: relative;
  cursor: pointer;
}

.browse-upload:focus-within {
  outline: 2px solid var(--brand-stroke-1);
  outline-offset: 2px;
}

.browse-path-form {
  margin-bottom: 12px;
}

.browse-path-form .field-label {
  display: block;
  margin-bottom: 4px;
  font-size: 13px;
  font-weight: 600;
  color: var(--neutral-foreground-2);
}

.browse-path-form .field-control {
  display: flex;
  gap: 8px;
}

.browse-path-form .field-input {
  flex: 1;
}

.browse-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(190px, 1fr));
  gap: 10px;
  margin: 12px 0;
}

.browse-tile {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 4px;
  padding: 12px 14px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-large);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  text-align: left;
  cursor: pointer;
  transition: border-color 120ms ease, background 120ms ease;
}

.browse-tile:hover,
.browse-tile:focus-visible {
  border-color: var(--brand-stroke-1);
  background: var(--brand-background-2);
  outline: none;
}

.browse-tile .browse-icon {
  display: inline-flex;
  color: var(--brand-foreground-1);
}

.browse-tile.is-file .browse-icon {
  color: var(--neutral-foreground-2);
}

.browse-tile .browse-icon .icon {
  width: 26px;
  height: 26px;
}

.browse-name {
  font-size: 14px;
  font-weight: 600;
  overflow-wrap: anywhere;
}

.browse-markers {
  display: flex;
  flex-wrap: wrap;
  gap: 4px;
}

.browse-marker {
  display: inline-block;
  padding: 1px 6px;
  border-radius: 999px;
  background: var(--brand-background-3);
  color: var(--brand-foreground-2);
  font-size: 11px;
  font-weight: 600;
}

.browse-path {
  color: var(--neutral-foreground-3);
  font-size: 12px;
  overflow-wrap: anywhere;
}

.busy-spinner-track,
.busy-spinner-arc {
  fill: none;
  stroke-width: 4.5;
}

.busy-spinner-track {
  stroke: var(--neutral-background-5);
}

.busy-spinner-arc {
  stroke: var(--brand-foreground-1);
  stroke-linecap: round;
  stroke-dasharray: 78 200;
}

@media (prefers-reduced-motion: reduce) {
  .working-card .busy-spinner {
    animation-duration: 2.4s;
  }
}

.toast {
  position: fixed;
  left: 20px;
  bottom: 20px;
  z-index: 50;
  max-width: min(420px, calc(100vw - 40px));
  padding: 8px 12px;
  border: 1px solid var(--neutral-stroke-2);
  border-radius: var(--radius-medium);
  background: var(--neutral-background-1);
  color: var(--neutral-foreground-1);
  font-size: 13px;
  font-weight: 600;
  box-shadow: var(--shadow-16);
}

@media (max-width: 720px) {
  .shell {
    padding-top: 12px;
  }

  .brand-logo {
    height: 40px;
  }

  .card {
    padding: 16px;
    border-radius: var(--radius-large);
  }

  .stage {
    padding-top: 16px;
  }

  .step-grid {
    grid-template-columns: 1fr;
  }

  .step-subitems {
    padding-left: 14px;
  }

  .subitem-tree {
    grid-template-columns: 1fr;
  }

  .segmented .btn {
    flex: 1;
  }

  .kv {
    grid-template-columns: 1fr;
  }

  .kv-key {
    padding-bottom: 2px;
    border-bottom: 0;
  }

  .kv-value {
    padding-top: 0;
  }

  .action-bar .btn,
  .prompt-actions .btn {
    flex: 1;
  }

  .diff-scroll {
    max-height: 48vh;
  }

  .activity-drawer {
    right: 12px;
    bottom: 64px;
  }
}

.copilot-fab {
    position: fixed;
    right: 20px;
    bottom: 64px;
    z-index: 42;
    display: inline-flex;
    align-items: center;
    gap: 8px;
    min-height: 42px;
    padding: 4px 12px;
    border: 1px solid var(--brand-stroke-1);
    border-radius: 21px;
    background: var(--neutral-background-1);
    color: var(--brand-foreground-1);
    box-shadow: var(--shadow-8);
    font: inherit;
    font-size: 12px;
    font-weight: 600;
    cursor: pointer;
    transition: right 160ms var(--curve-easy-ease);
  }
  .copilot-fab-label { display: flex; flex-direction: column; align-items: flex-start; line-height: 1.15; }
  .copilot-fab-subtitle { font-size: 9px; font-weight: 600; color: var(--neutral-foreground-3); }
  .copilot-fab:hover { background: var(--brand-background-2); }
  .copilot-fab[hidden] { display: none; }
  .copilot-preview-tag {
    border-radius: 3px;
    padding: 2px 4px;
    background: var(--brand-background-2);
    font-size: 9px;
    font-weight: 700;
    letter-spacing: .3px;
    text-transform: uppercase;
  }
  body.copilot-open { padding-right: 400px; }
  body.copilot-open .copilot-fab { right: 420px; }
  .copilot-drawer {
    position: fixed;
    top: 0;
    right: 0;
    bottom: 0;
    z-index: 46;
    width: 400px;
    max-width: 94vw;
    display: flex;
    flex-direction: column;
    background: var(--neutral-background-1);
    border-left: 1px solid var(--neutral-stroke-1);
    box-shadow: var(--shadow-64);
    transform: translateX(102%);
    visibility: hidden;
    transition: transform 160ms var(--curve-easy-ease), visibility 160ms;
  }
  .copilot-drawer.is-open { transform: translateX(0); visibility: visible; }
  .copilot-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding: 14px 16px;
    border-bottom: 1px solid var(--neutral-stroke-2);
  }
  .copilot-heading { display: flex; align-items: center; gap: 9px; min-width: 0; }
  .copilot-heading-text { display: flex; flex-direction: column; gap: 1px; min-width: 0; }
  .copilot-head-icon {
    width: 32px;
    height: 32px;
    border-radius: 8px;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    flex: none;
    background: radial-gradient(circle at 28% 22%, #30363d, #161b22);
    border: 1px solid rgba(255,255,255,.08);
    box-shadow: inset 0 1px 0 rgba(255,255,255,.12), 0 1px 3px rgba(22,27,34,.22);
  }
  .copilot-head-icon .icon { width: 21px; height: 21px; }
  .copilot-head h2 { margin: 0; font-size: 16px; font-weight: 650; line-height: 1.15; }
  .copilot-subtitle { font-size: 10.5px; font-weight: 600; color: var(--neutral-foreground-3); line-height: 1.2; }
  .copilot-fab .icon { width: 17px; height: 17px; }
  .copilot-boundary {
    padding: 8px 16px;
    border-bottom: 1px solid var(--neutral-stroke-2);
    color: var(--neutral-foreground-2);
    font-size: 11px;
    line-height: 1.4;
  }
  .copilot-boundary::before { content: "⛨"; color: var(--brand-foreground-1); margin-right: 5px; }
  .copilot-boundary strong { color: var(--neutral-foreground-1); font-weight: 600; }
  .copilot-model-picker {
    display: flex;
    align-items: center;
    gap: 4px;
    min-width: 0;
    color: var(--neutral-foreground-3);
    font-size: 11px;
  }
  .copilot-model-picker > .icon { width: 13px; height: 13px; flex: none; color: var(--neutral-foreground-3); }
  .copilot-model-picker select,
  .copilot-model-picker input[type="text"] {
    min-width: 0;
    height: 24px;
    border: 1px solid transparent;
    border-radius: var(--radius-medium);
    background: transparent;
    color: var(--neutral-foreground-2);
    font: inherit;
    font-size: 11px;
    padding: 0 5px;
  }
  .copilot-model-picker select { max-width: 240px; }
  .copilot-model-picker input[type="text"] { width: 180px; flex: 0 1 180px; }
  .copilot-model-picker select:hover,
  .copilot-model-picker select:focus-visible,
  .copilot-model-picker input[type="text"]:hover,
  .copilot-model-picker input[type="text"]:focus-visible {
    border-color: var(--neutral-stroke-2);
    background: var(--neutral-background-2);
    color: var(--neutral-foreground-1);
    outline: none;
  }
  .copilot-model-picker select:focus-visible,
  .copilot-model-picker input[type="text"]:focus-visible { box-shadow: 0 0 0 1px var(--brand-stroke-1); }
  .copilot-model-apply {
    width: 24px;
    height: 24px;
    padding: 0;
    border: 0;
    border-radius: var(--radius-medium);
    display: inline-flex;
    align-items: center;
    justify-content: center;
    background: transparent;
    color: var(--neutral-foreground-3);
    cursor: pointer;
  }
  .copilot-model-apply:hover,
  .copilot-model-apply:focus-visible { background: var(--neutral-background-2); color: var(--brand-foreground-1); outline: none; }
  .copilot-model-apply .icon { width: 13px; height: 13px; }
  .copilot-divider {
    display: flex;
    align-items: center;
    gap: 8px;
    color: var(--neutral-foreground-3);
    font-size: 10px;
    font-weight: 600;
    letter-spacing: .4px;
    text-transform: uppercase;
  }
  .copilot-divider::before,
  .copilot-divider::after { content: ""; flex: 1; height: 1px; background: var(--neutral-stroke-2); }
  .copilot-byok-card {
    display: flex;
    flex-direction: column;
    gap: 7px;
    padding: 11px;
    border: 1px solid var(--neutral-stroke-2);
    border-radius: var(--radius-large);
    background: var(--neutral-background-2);
  }
  .copilot-byok-card > strong { font-size: 12.5px; color: var(--neutral-foreground-1); }
  .copilot-byok-field { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
  .copilot-byok-field label { font-size: 11px; font-weight: 600; color: var(--neutral-foreground-1); }
  .copilot-byok-field input,
  .copilot-byok-field select {
    width: 100%;
    min-width: 0;
    height: 30px;
    border: 1px solid var(--neutral-stroke-1);
    border-radius: var(--radius-medium);
    background: var(--neutral-background-1);
    color: var(--neutral-foreground-1);
    font: inherit;
    font-size: 11.5px;
    padding: 0 7px;
  }
  .copilot-byok-fields { display: grid; grid-template-columns: 1fr 1fr; gap: 7px; }
  .copilot-byok-details { margin-top: 4px; border-top: 1px solid var(--neutral-stroke-2); padding-top: 7px; }
  .copilot-byok-details > summary {
    cursor: pointer;
    color: var(--brand-foreground-1);
    font-size: 11.5px;
    font-weight: 600;
    line-height: 1.4;
  }
  .copilot-byok-details[open] > summary { margin-bottom: 7px; }
  .copilot-env-dialog {
    width: min(560px, calc(100vw - 32px));
    max-height: calc(100vh - 40px);
    margin: auto;
    padding: 0;
    border: 1px solid var(--neutral-stroke-1);
    border-radius: var(--radius-xlarge);
    background: var(--neutral-background-1);
    color: var(--neutral-foreground-1);
    box-shadow: var(--shadow-64);
  }
  .copilot-env-dialog::backdrop { background: var(--busy-scrim); backdrop-filter: blur(2px); }
  .copilot-env-dialog-inner {
    display: flex;
    flex-direction: column;
    gap: 11px;
    max-height: calc(100vh - 40px);
    padding: 18px 20px 20px;
    overflow: auto;
  }
  .copilot-env-dialog-head { display: flex; align-items: flex-start; justify-content: space-between; gap: 12px; }
  .copilot-env-dialog-head .eyebrow { margin: 0 0 2px; }
  .copilot-env-dialog-head h2 { margin: 0; font-size: 20px; font-weight: 650; line-height: 1.2; }
  .copilot-env-list { display: flex; flex-direction: column; gap: 7px; }
  .copilot-env-item {
    padding: 8px 10px;
    border: 1px solid var(--neutral-stroke-2);
    border-radius: var(--radius-large);
    background: var(--neutral-background-2);
    font-size: 11.5px;
    line-height: 1.4;
  }
  .copilot-env-item code {
    display: block;
    color: var(--neutral-foreground-1);
    font-family: var(--font-family-monospace);
    font-size: 11.5px;
    font-weight: 600;
    overflow-wrap: anywhere;
  }
  .copilot-env-item > span { display: block; margin-top: 3px; color: var(--neutral-foreground-2); }
  .copilot-env-item > span code { display: inline; font-weight: 500; background: var(--neutral-background-3); padding: 1px 4px; border-radius: 3px; }
  .copilot-env-dialog-actions { display: flex; justify-content: flex-end; margin-top: 2px; }
  .copilot-body { flex: 1; min-height: 0; overflow: auto; padding: 14px 16px 16px; display: flex; flex-direction: column; gap: 10px; }
  .copilot-body h3 { margin: 0 0 4px; font-size: 17px; font-weight: 650; }
  .copilot-body p { margin: 0; font-size: 12.5px; line-height: 1.45; }
  .copilot-lead { color: var(--neutral-foreground-2); }
  .copilot-cap-list { display: flex; flex-direction: column; gap: 8px; }
  .copilot-cap { display: flex; gap: 8px; align-items: flex-start; font-size: 12px; line-height: 1.4; }
  .copilot-cap::before { content: "•"; color: var(--brand-foreground-1); font-weight: 700; }
  .copilot-cap strong { display: block; }
  .copilot-cap span { color: var(--neutral-foreground-3); }
  .copilot-choice {
    display: flex;
    flex-direction: column;
    gap: 8px;
    padding: 12px;
    border: 1px solid var(--neutral-stroke-2);
    border-radius: var(--radius-large);
    background: var(--neutral-background-2);
  }
  .copilot-choice-head { display: flex; align-items: center; gap: 9px; }
  .copilot-choice-head strong { display: block; font-size: 13px; font-weight: 650; color: var(--neutral-foreground-1); line-height: 1.2; }
  .copilot-choice-head div > span { display: block; font-size: 10.5px; font-weight: 600; color: var(--neutral-foreground-3); margin-top: 1px; }
  .copilot-choice p { font-size: 11.5px; color: var(--neutral-foreground-2); }
  .copilot-choice .copilot-head-icon { width: 28px; height: 28px; border-radius: 7px; }
  .copilot-choice .copilot-head-icon .icon { width: 18px; height: 18px; }
  .copilot-choice-badge {
    width: 28px;
    height: 28px;
    border-radius: 7px;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    flex: none;
    border: 1px solid var(--info-border);
    background: var(--brand-background-2);
    color: var(--brand-foreground-1);
  }
  .copilot-choice-badge .icon { width: 16px; height: 16px; }
  .copilot-info {
    border: 1px solid var(--neutral-stroke-2);
    border-radius: var(--radius-large);
    background: var(--neutral-background-2);
    padding: 10px 11px;
    color: var(--neutral-foreground-2);
    font-size: 11.5px;
    line-height: 1.45;
  }
  .copilot-info strong { display: block; color: var(--neutral-foreground-1); margin-bottom: 3px; }
  .copilot-info ul { margin: 0; padding-left: 16px; }
  .copilot-mcp-info .copilot-command { margin-top: 3px; margin-bottom: 6px; }
  .copilot-mcp-info p + p { margin-top: 6px; }
  .copilot-selectable { user-select: all; }
  .copilot-fine { color: var(--neutral-foreground-3); font-size: 11px; line-height: 1.4; }
  .copilot-actions { display: flex; flex-wrap: wrap; gap: 7px; align-items: center; margin-top: 2px; }
  .copilot-actions .btn { min-height: 32px; }
  .copilot-messages { display: flex; flex-direction: column; gap: 9px; }
  .copilot-msg { font-size: 12.5px; line-height: 1.45; white-space: pre-wrap; overflow-wrap: anywhere; }
  .copilot-msg.user {
    align-self: flex-end;
    max-width: 88%;
    padding: 7px 10px;
    border-radius: 10px 10px 2px 10px;
    border: 1px solid var(--info-border);
    background: var(--brand-background-2);
    color: var(--neutral-foreground-1);
  }
  .copilot-msg.assistant { color: var(--neutral-foreground-1); }
  .copilot-msg.action {
    display: flex;
    align-items: flex-start;
    gap: 7px;
    padding: 6px 8px;
    border: 1px solid var(--neutral-stroke-2);
    border-radius: var(--radius-medium);
    background: var(--neutral-background-2);
    color: var(--neutral-foreground-2);
    font-size: 11.5px;
    line-height: 1.4;
    white-space: normal;
  }
  .copilot-msg.action .copilot-event-icon {
    flex: none;
    width: 18px;
    height: 18px;
    border-radius: 50%;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    background: var(--success-background);
    color: var(--success-foreground);
    border: 1px solid var(--success-border);
  }
  .copilot-msg.action .copilot-event-icon .icon { width: 12px; height: 12px; }
  .copilot-msg.action .copilot-action-body { min-width: 0; display: flex; flex-direction: column; gap: 1px; }
  .copilot-msg.action .copilot-action-label {
    font-size: 10px;
    font-weight: 650;
    letter-spacing: .02em;
    text-transform: uppercase;
    color: var(--success-foreground);
  }
  .copilot-msg.warning,
  .copilot-msg.error {
    display: flex;
    align-items: flex-start;
    gap: 7px;
    padding: 7px 9px;
    border-radius: var(--radius-large);
    font-size: 11.5px;
    line-height: 1.4;
    white-space: normal;
  }
  .copilot-msg.warning { border: 1px solid var(--warning-border); background: var(--warning-background); color: var(--warning-foreground); }
  .copilot-msg.error { border: 1px solid var(--danger-border); background: var(--danger-background); color: var(--danger-foreground); }
  .copilot-msg.warning .copilot-event-icon,
  .copilot-msg.error .copilot-event-icon {
    flex: none;
    width: 16px;
    height: 16px;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    margin-top: 1px;
  }
  .copilot-msg.warning .copilot-event-icon .icon,
  .copilot-msg.error .copilot-event-icon .icon { width: 14px; height: 14px; }
  .copilot-plan {
    border: 1px solid var(--neutral-stroke-1);
    border-radius: var(--radius-xlarge);
    background: var(--neutral-background-1);
    overflow: hidden;
    box-shadow: var(--shadow-2);
  }
  .copilot-plan-head {
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 8px;
    padding: 9px 11px;
    border-bottom: 1px solid var(--neutral-stroke-2);
    background: var(--neutral-background-2);
    font-size: 12px;
    font-weight: 650;
  }
  .copilot-plan-badge {
    border: 1px solid var(--info-border);
    border-radius: 4px;
    padding: 2px 6px;
    background: var(--brand-background-2);
    color: var(--brand-foreground-1);
    font-size: 10px;
    white-space: nowrap;
  }
  .copilot-plan-step {
    display: grid;
    grid-template-columns: 20px minmax(0, 1fr);
    gap: 7px;
    padding: 9px 11px;
    border-top: 1px solid var(--neutral-stroke-3);
  }
  .copilot-plan-step:first-of-type { border-top: 0; }
  .copilot-step-n {
    width: 20px;
    height: 20px;
    border-radius: 50%;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    background: var(--neutral-background-3);
    color: var(--neutral-foreground-2);
    font-size: 10px;
    font-weight: 700;
  }
  .copilot-plan-step.risk .copilot-step-n { background: var(--warning-background); color: var(--warning-foreground); border: 1px solid var(--warning-border); }
  .copilot-plan-step strong { display: block; font-size: 12px; line-height: 1.3; }
  .copilot-plan-step span { display: block; margin-top: 2px; color: var(--neutral-foreground-3); font-size: 11px; line-height: 1.4; }
  .copilot-plan-note {
    padding: 8px 11px;
    border-top: 1px solid var(--neutral-stroke-2);
    background: var(--info-background);
    color: var(--neutral-foreground-2);
    font-size: 11px;
    line-height: 1.4;
  }
  .copilot-plan-note.risk { background: var(--warning-background); color: var(--warning-foreground); }
  .copilot-plan-actions { display: flex; flex-wrap: wrap; gap: 7px; padding: 9px 11px; border-top: 1px solid var(--neutral-stroke-2); align-items: center; }
  .copilot-plan-actions .btn { min-height: 30px; }
  .copilot-link { border: 0; background: transparent; color: var(--brand-foreground-1); font: inherit; font-size: 11.5px; font-weight: 600; cursor: pointer; padding: 4px 2px; margin-left: auto; }
  .copilot-composer { margin-top: auto; padding-top: 10px; border-top: 1px solid var(--neutral-stroke-2); display: flex; flex-direction: column; gap: 6px; }
  .copilot-composer-input { display: flex; gap: 7px; align-items: flex-end; }
  .copilot-composer textarea {
    flex: 1;
    min-height: 38px;
    max-height: 110px;
    resize: vertical;
    padding: 8px 9px;
    border: 1px solid var(--neutral-stroke-1);
    border-radius: var(--radius-large);
    background: var(--neutral-background-1);
    color: var(--neutral-foreground-1);
    font: inherit;
    font-size: 12.5px;
    line-height: 1.4;
  }
  .copilot-composer-input .btn { min-height: 38px; }
  .copilot-notice { border: 1px solid var(--warning-border); border-radius: var(--radius-large); background: var(--warning-background); color: var(--warning-foreground); padding: 9px 10px; font-size: 11.8px; line-height: 1.45; }
  .copilot-status { color: var(--neutral-foreground-3); font-size: 11px; }
  .copilot-agent-bar {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    padding: 7px 9px;
    border: 1px solid var(--info-border);
    border-radius: var(--radius-large);
    background: var(--info-background);
    color: var(--neutral-foreground-2);
    font-size: 11px;
    line-height: 1.35;
  }
  .copilot-agent-bar .btn { min-height: 26px; padding: 3px 9px; font-size: 11px; }
  .copilot-inline-code { font-family: var(--font-family-monospace); font-size: .92em; background: var(--neutral-background-3); padding: 1px 4px; border-radius: 3px; }
  .copilot-byok-card .copilot-inline-code { white-space: nowrap; }
  .copilot-command { font-family: var(--font-family-monospace); font-size: 10.5px; line-height: 1.45; background: var(--neutral-background-3); border: 1px solid var(--neutral-stroke-2); border-radius: var(--radius-large); padding: 8px 9px; white-space: pre-wrap; overflow-wrap: anywhere; user-select: all; }
  .copilot-device-code {
    font-family: var(--font-family-monospace);
    font-size: 26px;
    font-weight: 700;
    letter-spacing: 3px;
    text-align: center;
    padding: 12px 10px;
    border: 1px dashed var(--brand-stroke-1);
    border-radius: var(--radius-large);
    background: var(--brand-background-2);
    color: var(--neutral-foreground-1);
    user-select: all;
  }
  @media (max-width: 820px) {
    body.copilot-open { padding-right: 0; }
    body.copilot-open .copilot-fab { display: none; }
    .copilot-drawer { width: 100vw; max-width: 100vw; }
  }

@media (prefers-reduced-motion: reduce) {
  *,
  *::before,
  *::after {
    animation: none !important;
    transition: none !important;
  }
}

'@

$script:SetupWebUiJavaScript = @'
(function () {
  'use strict';

  var token = new URLSearchParams(window.location.search).get('token') || '';
  var stage = document.getElementById('stage');
  var connection = document.getElementById('connection');
  var connectionText = document.getElementById('connection-text');
  var providerPill = document.getElementById('provider-pill');
  var repositoryChip = document.getElementById('repository-chip');
  var repositoryName = document.getElementById('repository-name');
  var versionPill = document.getElementById('version-pill');
  var dashboardHeaderSlot = document.getElementById('dashboard-header-slot');
  var dashboardHeaderTitle = document.getElementById('dashboard-header-title');
  var dashboardHeaderPreview = document.getElementById('dashboard-header-preview');
  var dashboardHeaderActions = document.getElementById('dashboard-header-actions');
  var deviceBanner = document.getElementById('device-banner');
  var deviceMessage = document.getElementById('device-message');
  var deviceLink = document.getElementById('device-link');
  var deviceCopy = document.getElementById('device-copy');
  var activityFab = document.getElementById('activity-fab');
  var activityDrawer = document.getElementById('activity-drawer');
  var activityLog = document.getElementById('activity-log');
  var activityCount = document.getElementById('activity-count');
  var activityClose = document.getElementById('activity-close');
  var themeToggle = document.getElementById('theme-toggle');
  var toast = document.getElementById('toast');

  var lastVersion = -1;
  var lastInteractiveVersion = 0;
  var actionInteractiveVersion = 0;
  var lastRenderedState = null;
  var lastRenderedPayload = null;
  var lastDeviceCode = '';
  var lastActivitySignature = '';
  var currentPromptId = null;
  var currentRenderSignature = null;
  var promptBusy = false;
  var finished = false;
  var polling = false;
  var pollingTimer = null;
  var dashboardRefreshTimer = null;
  var dashboardActionPending = false;
  var dashboardActionDialogOpen = false;
  var toastTimer = null;
  var completionAcknowledged = false;

  var embedded = window.parent !== window;
  if (embedded) {
    document.documentElement.classList.add('embedded');
  }
  var embeddedSource = 'alm4dataverse-setup';
  var embeddedVersion = 1;
  var embeddedCompletionPosted = false;

  function postToLauncher(type, payload) {
    if (!embedded) {
      return;
    }
    var message = { source: embeddedSource, version: embeddedVersion, type: type };
    if (payload) {
      Object.keys(payload).forEach(function (key) {
        message[key] = payload[key];
      });
    }
    window.parent.postMessage(message, '*');
  }

  function openExternal(url) {
    if (!url) {
      return;
    }
    var parsed;
    try {
      parsed = new URL(url, window.location.href);
    } catch (error) {
      return;
    }
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
      return;
    }
    if (embedded) {
      postToLauncher('open-url', { url: parsed.toString() });
    } else {
      window.open(parsed.toString(), '_blank', 'noopener,noreferrer');
    }
  }

  function copyText(text, successMessage) {
    if (!text) {
      showToast('Select the text above to copy it.');
      return;
    }
    if (embedded) {
      postToLauncher('copy', { text: text });
      showToast(successMessage);
      return;
    }
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(function () {
        showToast(successMessage);
      }, function () {
        showToast('Select the text above to copy it.');
      });
      return;
    }
    showToast('Select the text above to copy it.');
  }

  function embeddedProvider(state) {
    return String(state && state.app ? state.app : '').toLowerCase().indexOf('azure') === 0 ? 'azdo' : 'github';
  }

  function embeddedSummary(prompt) {
    if (!prompt) {
      return null;
    }
    var values = [];
    asArray(prompt.summary).forEach(function (item) {
      if (!item) {
        return;
      }
      var label = item.label || '';
      var value = item.value || '';
      if (label) {
        values.push(label + ': ' + value);
      } else if (value) {
        values.push(String(value));
      }
    });
    var summary = values.join('; ') || prompt.heading || null;
    if (summary && summary.length > 2000) {
      summary = summary.slice(0, 2000);
    }
    return summary;
  }

  function publishEmbeddedState(state, prompt) {
    if (!embedded) {
      return;
    }
    postToLauncher('state', {
      state: {
        finished: !!state.finished,
        provider: embeddedProvider(state),
        section: state.section || '',
        title: state.title || '',
        repository: state.repository || ''
      }
    });
    if (state.finished && !embeddedCompletionPosted && prompt && prompt.kind === 'complete') {
      embeddedCompletionPosted = true;
      postToLauncher('finished', {
        result: {
          repositoryUrl: state.repositoryUrl || null,
          provider: embeddedProvider(state),
          applied: true,
          summary: embeddedSummary(prompt)
        }
      });
    }
  }

  if (embedded) {
    document.addEventListener('click', function (event) {
      var element = event.target instanceof Element ? event.target.closest('a[target="_blank"]') : null;
      if (!element) {
        return;
      }
      event.preventDefault();
      openExternal(element.href);
    }, true);

    window.addEventListener('message', function (event) {
      var data = event.data;
      if (!data || data.source !== 'pptb-alm4dataverse-setup' || data.version !== 1 || data.type !== 'theme') {
        return;
      }
      if (data.theme === 'light' || data.theme === 'dark') {
        applyTheme(data.theme);
      }
    });

    window.setInterval(function () {
      postToLauncher('heartbeat', { at: new Date().toISOString() });
    }, 10000);
  }

  function applyTheme(theme) {
    if (theme === 'dark') {
      document.documentElement.setAttribute('data-theme', 'dark');
    } else {
      document.documentElement.removeAttribute('data-theme');
    }
    var nextLabel = theme === 'dark' ? 'Switch to light theme' : 'Switch to dark theme';
    themeToggle.innerHTML = '<svg class="icon" aria-hidden="true"><use href="#icon-' + (theme === 'dark' ? 'sun' : 'moon') + '"></use></svg>';
    themeToggle.setAttribute('aria-label', nextLabel);
    themeToggle.title = nextLabel;
  }

  function asArray(value) {
    if (Array.isArray(value)) {
      return value;
    }
    if (value === null || value === undefined) {
      return [];
    }
    return [value];
  }

  function icon(name, className) {
    return '<svg class="icon' + (className ? ' ' + className : '') + '" aria-hidden="true"><use href="#icon-' + name + '"></use></svg>';
  }

  function reviewIcon(name) {
    var supported = ['branch', 'data', 'environment', 'file', 'identity', 'key', 'project', 'repo', 'settings', 'shield'];
    var safeName = supported.indexOf(String(name || '')) >= 0 ? String(name) : 'settings';
    return icon(safeName);
  }

  function escapeHtml(value) {
    return String(value === null || value === undefined ? '' : value).replace(/[&<>"']/g, function (character) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[character];
    });
  }

  function showToast(message) {
    toast.textContent = message;
    toast.hidden = false;
    if (toastTimer) {
      window.clearTimeout(toastTimer);
    }
    toastTimer = window.setTimeout(function () {
      toast.hidden = true;
    }, 4200);
  }

  function setConnection(online, message) {
    connection.classList.toggle('is-online', online);
    connection.classList.toggle('is-offline', !online);
    connectionText.textContent = message || (online ? 'Connected' : 'Reconnecting');
  }

  function safeUrl(value) {
    var text = String(value === null || value === undefined ? '' : value);
    return /^https?:\/\//i.test(text) ? text : '#';
  }

  function shortDate(value) {
    if (!value) { return ''; }
    var date = new Date(value);
    if (isNaN(date.getTime())) { return ''; }
    return date.toLocaleString([], { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });
  }

  function stopPolling() {
    finished = true;
    if (pollingTimer) {
      window.clearTimeout(pollingTimer);
      pollingTimer = null;
    }
  }

  function setDashboardInlineLoading(isLoading, message) {
    var status = stage.querySelector('.dashboard-statusline');
    if (!status) {
      return;
    }
    // The status line always occupies the same space, so showing progress never moves
    // the board or toolbar.
    status.classList.toggle('is-busy', !!isLoading);
    status.setAttribute('aria-busy', isLoading ? 'true' : 'false');
    var text = status.querySelector('.dashboard-status-text');
    if (text) {
      text.textContent = isLoading && message
        ? message
        : (status.getAttribute('data-idle-text') || 'Up to date');
    }
  }

  async function postAction(payload, quiet) {
    var isDashboardAction = payload && payload.action === 'dashboard';
    if (promptBusy) {
      return;
    }
    if (isDashboardAction && dashboardActionPending) {
      if (payload.operation !== 'refresh') {
        showToast('A dashboard update is already in progress. Try again when it finishes.');
      }
      return;
    }
    var body = Object.assign({ id: currentPromptId }, payload);
    if (isDashboardAction) {
      dashboardActionPending = true;
      var dashboardPendingMessage = payload.operation === 'refresh'
        ? 'Refreshing branch and environment state...'
        : payload.operation === 'compare'
          ? 'Starting read-only environment analysis...'
          : payload.operation === 'settings'
            ? 'Opening setup settings...'
            : 'Starting job and refreshing state...';
      setDashboardInlineLoading(true, dashboardPendingMessage);
    } else if (!quiet) {
      promptBusy = true;
      actionInteractiveVersion = lastInteractiveVersion;
      var progressState = lastRenderedState || {};
      currentPromptId = null;
      currentRenderSignature = getWorkingRenderSignature(progressState);
      renderWorking(progressState);
    }
    try {
      var response = await fetch('api/action?token=' + encodeURIComponent(token), {
        method: 'POST',
        cache: 'no-store',
        headers: {
          'Content-Type': 'application/json',
          'X-Setup-Token': token
        },
        body: JSON.stringify(body)
      });
      if (!response.ok) {
        throw new Error('Setup did not accept this action (HTTP ' + response.status + ').');
      }
      if (isDashboardAction || !quiet) {
        scheduleTick(90);
      }
    } catch (error) {
      if (isDashboardAction) {
        dashboardActionPending = false;
        setDashboardInlineLoading(false);
        showToast(error && error.message ? error.message : 'Could not reach setup.');
        scheduleDashboardRefresh();
      } else if (!quiet) {
        promptBusy = false;
        if (lastRenderedPayload) {
          render(lastRenderedPayload);
        }
        showToast(error && error.message ? error.message : 'Could not reach setup.');
      }
    }
  }

  function scheduleTick(delay) {
    if (finished) {
      return;
    }
    if (pollingTimer) {
      window.clearTimeout(pollingTimer);
    }
    pollingTimer = window.setTimeout(tick, delay);
  }

  async function tick() {
    if (finished || polling) {
      return;
    }
    polling = true;
    pollingTimer = null;
    try {
      var response = await fetch('api/state?token=' + encodeURIComponent(token), { cache: 'no-store' });
      if (!response.ok) {
        throw new Error('HTTP ' + response.status);
      }
      var payload = await response.json();
      var state = payload.state || {};
      var interactiveVersion = state.interactiveVersion || 0;
      setConnection(true);
      updateDeviceCode(payload.deviceCode || '');

      if (promptBusy) {
        if (interactiveVersion !== actionInteractiveVersion) {
          // A new prompt or board is ready; the previous interactive state is no
          // longer the place where setup is running.
          promptBusy = false;
          lastInteractiveVersion = interactiveVersion;
          lastVersion = payload.version;
          render(payload);
          polling = false;
          if (!finished) {
            scheduleTick(420);
          }
          return;
        }

        lastInteractiveVersion = interactiveVersion;
        if (payload.version !== lastVersion) {
          lastVersion = payload.version;
          render(payload);
        } else {
          updateWorkingStatusLine(state);
        }
      } else if (payload.version !== lastVersion) {
        lastVersion = payload.version;
        lastInteractiveVersion = interactiveVersion;
        render(payload);
      } else {
        updateWorkingStatusLine(state);
      }
    } catch (error) {
      setConnection(false);
    }
    polling = false;
    if (!finished) {
      scheduleTick(promptBusy ? 160 : 420);
    }
  }

  function render(payload) {
    var state = payload.state || {};
    lastRenderedPayload = payload;
    lastRenderedState = state;
    document.title = (state.title || 'Setup') + ' - ALM4Dataverse';
    providerPill.textContent = state.app || 'Setup';
    versionPill.textContent = state.version || 'Development';

    var repositoryText = state.repository || '';
    repositoryChip.hidden = !repositoryText;
    if (repositoryText) {
      repositoryName.textContent = repositoryText;
      repositoryChip.title = repositoryText;
      if (state.repositoryUrl) {
        repositoryChip.href = state.repositoryUrl;
        repositoryChip.removeAttribute('aria-disabled');
      } else {
        repositoryChip.removeAttribute('href');
        repositoryChip.setAttribute('aria-disabled', 'true');
      }
    }

    renderActivity(state.activity);
    if (state.copilot) {
      copilotSending = state.copilot.status === 'busy';
      renderCopilotPane(state.copilot);
    }

    var prompt = state.prompt || null;
    var wizard = state.wizard || null;
    var isWorking = promptBusy || (!prompt && (!wizard || !!state.busy));
    var signature;
    if (isWorking) {
      signature = getWorkingRenderSignature(state);
    } else if (prompt) {
      signature = 'prompt:' + prompt.id;
    } else if (wizard) {
      signature = 'wizard:' + JSON.stringify(wizard);
    } else {
      signature = 'working:' + (state.section || '') + ':' + (state.busy || '');
    }

    if (signature !== currentRenderSignature) {
      currentRenderSignature = signature;
      if (isWorking) {
        currentPromptId = null;
        renderWorking(state);
      } else if (prompt) {
        if (prompt.kind === 'dashboard') {
          dashboardActionPending = false;
        }
        currentPromptId = prompt.id;
        renderPrompt(prompt, state, wizard);
      } else if (wizard) {
        currentPromptId = null;
        renderWizard(wizard, state);
      } else {
        currentPromptId = null;
        renderWorking(state);
      }
    }

    if (isWorking) {
      updateWorkingStatusLine(state);
      updateWorkingOutput(state.activity);
    }

    if (state.finished) {
      stopPolling();
    }

    if (state.copilot) {
      driveCopilotAgent(state.copilot, state);
    }

    publishEmbeddedState(state, prompt);
  }

  function renderActivity(entries) {
    entries = asArray(entries);
    activityCount.textContent = String(entries.length);
    var signature = JSON.stringify(entries.slice(-1));
    if (signature === lastActivitySignature) {
      return;
    }
    lastActivitySignature = signature;
    var wasNearBottom = activityLog.scrollTop + activityLog.clientHeight >= activityLog.scrollHeight - 24;
    activityLog.innerHTML = entries.map(function (entry) {
      var tone = entry.tone || 'info';
      return '<div class="log-entry is-' + escapeHtml(tone) + '">' +
        '<span class="log-time">' + escapeHtml(entry.time || '') + '</span>' +
        '<span class="log-text">' + escapeHtml(entry.text || '') + '</span>' +
        '</div>';
    }).join('');
    if (wasNearBottom || activityDrawer.classList.contains('is-open')) {
      activityLog.scrollTop = activityLog.scrollHeight;
    }
  }

  function updateDeviceCode(message) {
    if (message === lastDeviceCode) {
      return;
    }
    lastDeviceCode = message;
    if (!message) {
      deviceBanner.hidden = true;
      document.body.classList.remove('device-signin');
      return;
    }
    var wasHidden = deviceBanner.hidden;
    deviceBanner.hidden = false;
    document.body.classList.add('device-signin');
    deviceMessage.textContent = message;
    var match = message.match(/https?:\/\/[^\s]+/i);
    if (match) {
      deviceLink.href = match[0];
      deviceLink.hidden = false;
    } else {
      deviceLink.hidden = true;
    }
    var codeMatch = message.match(/(?:one-time code|verification code|enter the code)[^A-Z0-9]*([A-Z0-9][A-Z0-9-]{3,})/i);
    deviceCopy.setAttribute('data-code', codeMatch ? codeMatch[1] : '');
    if (wasHidden) {
      if (!deviceLink.hidden) {
        deviceLink.focus();
      } else {
        deviceCopy.focus();
      }
    }
  }

  function renderGuidance(prompt) {
    var lines = asArray(prompt.guidance);
    var html = '';
    if (lines.length) {
      html += '<ul class="guidance">' + lines.map(function (line) {
        return '<li>' + escapeHtml(line) + '</li>';
      }).join('') + '</ul>';
    }
    if (prompt.helpUrl) {
      html += '<a class="help-link" href="' + escapeAttribute(safeUrl(prompt.helpUrl)) + '" target="_blank" rel="noreferrer noopener">Open the setup guide <span aria-hidden="true">&rarr;</span></a>';
    }
    return html;
  }

  function escapeAttribute(value) {
    return escapeHtml(value);
  }

  function renderBlocks(blocks) {
    blocks = asArray(blocks);
    if (!blocks.length) {
      return '';
    }
    return '<div class="blocks">' + blocks.map(function (block) {
      switch (block.type) {
        case 'metrics':
          return renderMetrics(block);
        case 'table':
          return renderTable(block);
        case 'keyvalue':
          return renderKeyValue(block);
        case 'resources':
          return renderResources(block);
        case 'files':
          return renderFileSummary(block);
        case 'file':
          return '<section><p class="block-title">' + escapeHtml(block.heading || block.path || 'File') + '</p>' +
            '<pre class="file-preview">' + escapeHtml(block.content || '') + '</pre></section>';
        default:
          return '';
      }
    }).join('') + '</div>';
  }

  function renderMetrics(block) {
    var cards = asArray(block.cards);
    return '<section><p class="block-title">' + escapeHtml(block.heading || 'Overview') + '</p><div class="metrics">' +
      cards.map(function (card) {
        return '<div class="metric">' +
          '<span class="metric-value">' + escapeHtml(card.value) + '</span>' +
          '<span class="metric-label">' + escapeHtml(card.label) + '</span>' +
          (card.detail ? '<span class="metric-detail">' + escapeHtml(card.detail) + '</span>' : '') +
          '</div>';
      }).join('') + '</div></section>';
  }

  function renderTable(block) {
    var columns = asArray(block.columns);
    var rows = asArray(block.rows);
    return '<section><p class="block-title">' + escapeHtml(block.heading || 'Details') + '</p><div class="table-wrap">' +
      '<table class="data-table"><thead><tr>' + columns.map(function (column) {
        return '<th>' + escapeHtml(column) + '</th>';
      }).join('') + '</tr></thead><tbody>' + rows.map(function (row) {
        return '<tr>' + asArray(row).map(function (cell) {
          return '<td>' + escapeHtml(cell) + '</td>';
        }).join('') + '</tr>';
      }).join('') + '</tbody></table></div></section>';
  }

  function renderKeyValue(block) {
    var values = asArray(block.values);
    return '<section><p class="block-title">' + escapeHtml(block.heading || 'Summary') + '</p><div class="kv">' +
      values.map(function (entry) {
        return '<div class="kv-key">' + escapeHtml(entry.label) + '</div><div class="kv-value">' + escapeHtml(entry.value) + '</div>';
      }).join('') + '</div></section>';
  }

  function renderResources(block) {
    var items = asArray(block.items);
    return '<section><p class="block-title">' + escapeHtml(block.heading || 'Deferred resource changes') + ' (' + items.length + ')</p>' +
      (items.length ? '<div class="resource-list">' + items.map(function (item) {
        return '<div class="resource"><span class="resource-action">' + escapeHtml(item.action) + '</span>' +
          '<span>' + escapeHtml(item.resource) + '</span>' +
          '<span class="resource-target">' + escapeHtml(item.target) + '</span></div>' +
          (item.details ? '<p class="field-hint">' + escapeHtml(item.details) + '</p>' : '');
      }).join('') + '</div>' : '<p class="field-hint">No external resources will be modified by this operation.</p>') +
      (block.note ? '<p class="field-hint" style="margin-top:10px">' + escapeHtml(block.note) + '</p>' : '') +
      '</section>';
  }

  function renderFileSummary(block) {
    var files = asArray(block.files);
    return '<section><p class="block-title">' + escapeHtml(block.heading || 'Repository files') + ' (' + files.length + ')</p>' +
      (files.length ? '<div class="file-list">' + files.map(function (file) {
        return '<div class="resource"><span class="status-dot status-' + escapeAttribute(file.status) + '"></span>' +
          '<span class="file-path">' + escapeHtml(file.path) + '</span>' +
          '<span class="status-chip">' + escapeHtml(file.status) + '</span></div>';
      }).join('') + '</div>' : '<p class="field-hint">No repository files need changes.</p>') +
      '</section>';
  }

  function promptHeader(prompt, kindLabel) {
    var titleIcon = prompt.titleIcon ?
      '<span class="prompt-title-icon">' + reviewIcon(prompt.titleIcon) + '</span>' : '';
    return '<div class="prompt-head"><div>' +
      (prompt.eyebrow ? '<p class="eyebrow">' + escapeHtml(prompt.eyebrow) + '</p>' : '') +
      '<h1' + (prompt.titleIcon ? ' class="prompt-title-with-icon"' : '') + '>' +
      titleIcon + escapeHtml(prompt.title || 'Setup') + '</h1>' +
      (prompt.message ? '<p class="lede">' + escapeHtml(prompt.message) + '</p>' : '') +
      '</div>' +
      (kindLabel ? '<span class="prompt-kind">' + escapeHtml(kindLabel) + '</span>' : '') +
      '</div>' + renderGuidance(prompt);
  }

  function promptFooter(prompt, primaryHtml) {
    var buttons = primaryHtml || '';
    if (prompt.allowBack) {
      buttons += '<button class="btn btn-ghost" type="button" data-back>Back</button>';
    } else if (prompt.cancelLabel) {
      buttons += '<button class="btn btn-danger" type="button" data-cancel>' + escapeHtml(prompt.cancelLabel) + '</button>';
    }
    if (!buttons) {
      return '';
    }
    return '<div class="prompt-actions">' + buttons + '</div>';
  }

  function renderPrompt(prompt, state, wizard) {
    if (dashboardRefreshTimer) {
      window.clearTimeout(dashboardRefreshTimer);
      dashboardRefreshTimer = null;
    }
    // Only the operations dashboard lifts the normal setup width cap. Keep this on the
    // document element so the page shell and header widen together with the board.
    document.documentElement.classList.toggle('dashboard-mode', prompt.kind === 'dashboard');
    if (prompt.kind !== 'dashboard') {
      dashboardHeaderSlot.hidden = true;
      dashboardHeaderActions.hidden = true;
      dashboardHeaderActions.innerHTML = '';
    }
    var html = '';
    if (wizard && prompt.kind !== 'complete') {
      html += renderWizardTrail(wizard);
    }
    html += renderPromptContext(prompt);
    switch (prompt.kind) {
      case 'menu':
        html += renderMenu(prompt);
        break;
      case 'dashboard':
        html += renderDashboard(prompt);
        break;
      case 'browse':
        html += renderBrowse(prompt);
        break;
      case 'confirm':
        html += renderConfirm(prompt);
        break;
      case 'yesno':
        html += renderYesNo(prompt);
        break;
      case 'multiselect':
        html += renderMultiSelect(prompt);
        break;
      case 'text':
      case 'secret':
        html += renderTextPrompt(prompt);
        break;
      case 'multiline':
        html += renderMultilinePrompt(prompt);
        break;
      case 'notice':
        html += renderNoticePrompt(prompt);
        break;
      case 'error':
        html += renderErrorPrompt(prompt);
        break;
      case 'review':
        html += renderReview(prompt);
        break;
      case 'reviewItem':
        html += renderReviewItem(prompt);
        break;
      case 'diff':
        html += renderDiff(prompt);
        break;
      case 'device':
        html += renderDevicePrompt(prompt);
        break;
      case 'complete':
        html += renderComplete(prompt);
        break;
      case 'stopped':
        html += renderStopped(prompt);
        break;
      default:
        html += '<section class="card">' + promptHeader(prompt, '') + '</section>';
        break;
    }
    stage.innerHTML = '<div class="stage-inner">' + html + '</div>';
    focusStage(prompt);
  }

  function renderPromptContext(prompt) {
    // Summary tables queued before a prompt, such as the current branch or environment
    // configuration the console prints above its edit menu. Review renders its own.
    if (prompt.kind === 'review') {
      return '';
    }
    var body = renderBlocks(prompt.blocks);
    if (!body) {
      return '';
    }
    return '<section class="card context-card">' + body + '</section>';
  }

  function renderWizardTrail(wizard) {
    return '<div class="card" style="padding:16px 20px"><div>' +
      '<p class="eyebrow" style="margin-bottom:3px">Guided setup</p><strong>' + escapeHtml(wizard.title || 'Setup') + '</strong></div></div>';
  }

  function renderMenu(prompt) {
    var items = asArray(prompt.items);
    var actionFirst = !!prompt.actionFirst;
    var normal = [];
    var actions = [];
    items.forEach(function (item, index) {
      var entry = { item: item, index: index };
      if (item.action) {
        actions.push(entry);
      } else {
        normal.push(entry);
      }
    });

    function choiceHtml(entry) {
      var item = entry.item;
      var classes = 'choice';
      if (item.dimmed) {
        classes += ' is-dimmed';
      }
      return '<button class="' + classes + '" type="button" role="option" data-choice="' + entry.index + '" aria-selected="false">' +
        '<span class="choice-marker" aria-hidden="true"></span>' +
        '<span class="choice-text">' + escapeHtml(item.label) +
        (item.hint ? '<span class="choice-hint">' + escapeHtml(item.hint) + '</span>' : '') +
        '</span></button>';
    }

    function actionHtml(entry) {
      var item = entry.item;
      var role = item.actionRole || 'secondary';
      var variant = role === 'primary' ? 'primary' :
        role === 'destructive' ? 'danger' :
        role === 'navigation' ? 'ghost' : 'secondary';
      var classes = 'btn menu-action btn-' + variant;
      if (item.dimmed) {
        classes += ' is-dimmed';
      }
      return '<button class="' + classes + '" type="button" data-choice="' + entry.index + '">' +
        escapeHtml(item.label) +
        (item.hint ? '<span class="menu-action-hint">' + escapeHtml(item.hint) + '</span>' : '') +
        '</button>';
    }

    function actionGroupHtml(entries, title) {
      if (!entries.length) {
        return '';
      }
      var heading = title && title !== '---'
        ? '<div class="choice-separator">' + escapeHtml(title) + '</div>'
        : '';
      return '<div class="menu-action-section">' + heading +
        '<div class="prompt-actions menu-action-buttons">' + entries.map(actionHtml).join('') + '</div></div>';
    }

    function tableActionIcon(action) {
      if (action === 'Edit') {
        return '<svg viewBox="0 0 16 16" aria-hidden="true" focusable="false"><path d="M9.8 3.2 12.8 6.2M3 13l2.8-.6 7.3-7.3a1.4 1.4 0 0 0-2-2l-7.3 7.3L3 13Z"></path></svg>';
      }
      if (action === 'Remove') {
        return '<svg viewBox="0 0 16 16" aria-hidden="true" focusable="false"><path d="M3 4.5h10M6 4.5V3h4v1.5M5 6.5l.5 6h5l.5-6M7 7v4M9 7v4"></path></svg>';
      }
      if (action === 'MoveUp') {
        return '<svg viewBox="0 0 16 16" aria-hidden="true" focusable="false"><path d="m4 9 4-4 4 4"></path></svg>';
      }
      return '<svg viewBox="0 0 16 16" aria-hidden="true" focusable="false"><path d="m4 7 4 4 4-4"></path></svg>';
    }

    function tableActionButton(action, item, index) {
      var isEdit = action === 'Edit';
      if (isEdit && item.editable === false) {
        return '';
      }
      var labels = {
        Edit: 'Edit ' + item.label,
        Remove: 'Remove ' + item.label,
        MoveUp: 'Move ' + item.label + ' up',
        MoveDown: 'Move ' + item.label + ' down'
      };
      var classes = 'menu-table-row-action' + (isEdit ? ' menu-table-row-action-primary' : '') +
        (action === 'Remove' ? ' menu-table-row-action-destructive' : '');
      var disabled = '';
      var dataAction = '';
      if (isEdit) {
        dataAction = ' data-choice="' + index + '"';
      } else {
        dataAction = ' data-choice="' + index + '" data-row-action="' + action + '"';
        var rowActions = asArray(item.rowActions);
        var descriptor = rowActions.filter(function (candidate) { return candidate.name === action; })[0];
        if (descriptor && descriptor.disabled) {
          disabled = ' disabled';
        }
      }
      return '<button class="' + classes + '" type="button" title="' + escapeAttribute(labels[action]) +
        '" aria-label="' + escapeAttribute(labels[action]) + '"' + dataAction + disabled + '>' +
        tableActionIcon(action) + '</button>';
    }

    function tableHtml(section) {
      var startIndex = Number(section.startIndex) || 0;
      var itemCount = Number(section.itemCount) || 0;
      var columns = asArray(section.columns);
      var html = '<div class="choice-separator">' + escapeHtml(section.title || 'Configured items') + '</div>' +
        '<div class="menu-table-wrap"><table class="menu-table"><thead><tr>';
      columns.forEach(function (column) {
        html += '<th scope="col">' + escapeHtml(column) + '</th>';
      });
      html += '<th class="menu-table-actions-heading" scope="col">Actions</th>';
      html += '</tr></thead><tbody>';
      for (var tableIndex = startIndex; tableIndex < startIndex + itemCount; tableIndex++) {
        var item = items[tableIndex];
        if (!item) {
          continue;
        }
        var classes = 'choice table-choice';
        if (item.dimmed) {
          classes += ' is-dimmed';
        }
        var rowLabel = item.editable === false ? item.label : 'Edit ' + item.label;
        html += '<tr class="' + classes + '" tabindex="0" data-choice="' + tableIndex +
          '" aria-label="' + escapeAttribute(rowLabel) + '">';
        var cells = asArray(item.cells);
        columns.forEach(function (_column, cellIndex) {
          var cell = cells[cellIndex] === undefined ? '' : cells[cellIndex];
          html += '<td>' + escapeHtml(cell) +
            (cellIndex === 0 && item.hint ? '<span class="choice-hint">' + escapeHtml(item.hint) + '</span>' : '') +
            '</td>';
        });
        html += '<td class="menu-table-actions-cell"><div class="menu-table-row-actions">' +
          tableActionButton('Edit', item, tableIndex);
        asArray(item.rowActions).forEach(function (action) {
          html += tableActionButton(action.name, item, tableIndex);
        });
        html += '</div></td>';
        html += '</tr>';
      }
      html += '</tbody></table></div>';
      return html;
    }

    function formHtml(section) {
      var startIndex = Number(section.startIndex) || 0;
      var itemCount = Number(section.itemCount) || 0;
      var html = '<div class="choice-separator">' + escapeHtml(section.title || 'Settings') + '</div>' +
        '<div class="menu-form-fields">';
      for (var formIndex = startIndex; formIndex < startIndex + itemCount; formIndex++) {
        var item = items[formIndex];
        if (!item) {
          continue;
        }
        var cells = asArray(item.cells);
        var field = cells[0] === undefined ? '' : cells[0];
        var value = cells[1] === undefined ? '' : cells[1];
        var classes = 'choice table-choice menu-form-field';
        if (item.dimmed) {
          classes += ' is-dimmed';
        }
        var rowLabel = item.editable === false ? item.label : 'Edit ' + field;
        html += '<div class="' + classes + '" tabindex="0" data-choice="' + formIndex +
          '" aria-label="' + escapeAttribute(rowLabel) + '">' +
          '<span class="menu-form-label">' + escapeHtml(field) + '</span>' +
          '<input class="menu-form-value" type="text" readonly tabindex="-1" value="' +
          escapeAttribute(value) + '" aria-label="' + escapeAttribute(field + ': ' + value) + '">' +
          '<div class="menu-table-row-actions">' + tableActionButton('Edit', item, formIndex) + '</div>' +
          '</div>';
      }
      html += '</div>';
      return html;
    }

    function treeNodeHtml(node) {
      var item = node.item;
      var index = item.choiceIndex;
      var parts = subItemParts(item.label);
      var hasChildren = node.children.length > 0;
      var typeIcon = item.icon || 'branch';
      var iconClassName = 'subitem-branch-icon' + (typeIcon === 'warning' ? ' is-warning' : '');
      var lead = parts.kindClass
        ? '<span class="subitem-kind ' + parts.kindClass + '" aria-label="' + escapeAttribute(parts.kindLabel) + '">' + escapeHtml(parts.kind) + '</span>'
        : '<span class="' + iconClassName + '" aria-hidden="true">' + icon(typeIcon) + '</span>';
      var count = hasChildren
        ? '<span class="subitem-count">' + node.children.length + (node.children.length === 1 ? ' target' : ' targets') + '</span>'
        : '';
      var classes = 'choice table-choice menu-tree-entry';
      if (item.dimmed) {
        classes += ' is-dimmed';
      }
      var rowLabel = item.editable === false ? item.label : 'Edit ' + item.label;
      var actions = tableActionButton('Edit', item, index) + asArray(item.rowActions).map(function (action) {
        return tableActionButton(action.name, item, index);
      }).join('');
      return '<li class="menu-tree-node' + (hasChildren ? ' has-children' : '') + '">' +
        '<div class="' + classes + '" tabindex="0" data-choice="' + index + '" role="option" aria-label="' + escapeAttribute(rowLabel) + '">' +
        lead + '<span class="subitem-text"><span class="subitem-primary">' + escapeHtml(parts.primary) + '</span>' +
        (parts.detail ? '<span class="subitem-detail">' + escapeHtml(parts.detail) + '</span>' : '') + '</span>' +
        count + '<div class="menu-tree-row-actions">' + actions + '</div></div>' +
        (hasChildren ? '<ul class="menu-tree-children">' + node.children.map(treeNodeHtml).join('') + '</ul>' : '') +
        '</li>';
    }

    function treeHtml(section) {
      var startIndex = Number(section.startIndex) || 0;
      var itemCount = Number(section.itemCount) || 0;
      var treeItems = [];
      for (var treeIndex = startIndex; treeIndex < startIndex + itemCount; treeIndex++) {
        var item = items[treeIndex];
        if (item) {
          treeItems.push({
            label: item.label,
            depth: item.depth,
            icon: item.icon,
            choiceIndex: treeIndex,
            editable: item.editable,
            rowActions: item.rowActions,
            dimmed: item.dimmed
          });
        }
      }
      var nodes = buildSubItemTree(treeItems);
      return '<div class="choice-separator">' + escapeHtml(section.title || 'Options') + '</div>' +
        '<ul class="menu-tree">' + nodes.map(treeNodeHtml).join('') + '</ul>';
    }

    var body = '';
    var sections = asArray(prompt.sections);
    if (sections.length > 1) {
      sections.forEach(function (section) {
        var startIndex = Number(section.startIndex) || 0;
        var itemCount = Number(section.itemCount) || 0;
        var entries = [];
        for (var sectionIndex = startIndex; sectionIndex < startIndex + itemCount; sectionIndex++) {
          if (items[sectionIndex]) {
            entries.push({ item: items[sectionIndex], index: sectionIndex });
          }
        }
        if (section.isAction) {
          body += actionGroupHtml(entries, section.title);
        } else {
          var sectionBody = section.layout === 'form'
            ? formHtml(section)
            : (section.layout === 'tree'
              ? treeHtml(section)
              : (asArray(section.columns).length
              ? tableHtml(section)
            : (section.title ? '<div class="choice-separator">' + escapeHtml(section.title) + '</div>' : '') +
              entries.map(choiceHtml).join('')));
          if (sectionBody) {
            body += '<div class="choice-list" role="listbox" aria-label="' +
              escapeAttribute(section.title || prompt.title || 'Options') + '">' + sectionBody + '</div>';
          }
        }
      });
    } else if (sections.length === 1) {
      if (sections[0].isAction) {
        body += actionGroupHtml(items.map(function (item, index) {
          return { item: item, index: index };
        }), sections[0].title);
      } else {
        var singleSectionBody = sections[0].layout === 'form'
          ? formHtml(sections[0])
          : (sections[0].layout === 'tree'
            ? treeHtml(sections[0])
            : (asArray(sections[0].columns).length
            ? tableHtml(sections[0])
            : items.map(function (item, index) {
              return choiceHtml({ item: item, index: index });
            }).join('')));
        body += '<div class="choice-list" role="listbox" aria-label="' +
          escapeAttribute(prompt.title || 'Options') + '">' + singleSectionBody + '</div>';
      }
    } else {
      var normalBody = normal.map(choiceHtml).join('');
      var actionBody = actionGroupHtml(actions, prompt.actionSectionTitle || 'Actions');
      if (actionFirst && actions.length) {
        body += actionBody;
      }
      if (normalBody) {
        body += '<div class="choice-list" id="choice-list" role="listbox" aria-label="' +
          escapeAttribute(prompt.title || 'Options') + '">' + normalBody + '</div>';
      }
      if (!actionFirst && actions.length) {
        body += actionBody;
      }
    }

    var filter = items.length > 5
      ? '<div class="field search-field"><label for="choice-filter">Search options</label>' +
        '<div class="search-control">' + icon('search', 'search-icon') +
        '<input id="choice-filter" class="field-input search-input" type="search" autocomplete="off" placeholder="Type to narrow the list" aria-describedby="choice-count" />' +
        '<button class="search-clear" type="button" data-clear-filter hidden>Clear</button></div>' +
        '<span class="field-hint" id="choice-count">' + items.length + ' options</span></div>'
      : '';

    return '<section class="card">' + promptHeader(prompt, items.length > 5 ? 'Searchable list' : 'Choose one') + filter + body +
      '<p class="field-hint no-results" id="choice-empty" hidden>No matching options. Try a different search.</p>' +
      promptFooter(prompt, '') + '</section>';
  }

  function renderBrowse(prompt) {
    var current = prompt.path || '';
    var crumbs = asArray(prompt.breadcrumbs);
    var entries = asArray(prompt.entries);
    var crumbHtml = crumbs.map(function (crumb, index) {
      var label = escapeHtml(crumb.label || 'Repository root');
      if (index === crumbs.length - 1) {
        return '<span class="browse-crumb is-current" aria-current="location">' + label + '</span>';
      }
      return '<button class="browse-crumb" type="button" data-browse-enter="' + escapeAttribute(crumb.path || '') + '">' + label + '</button>';
    }).join('<span class="browse-crumb-sep" aria-hidden="true">/</span>');

    var tiles = entries.map(function (entry) {
      var markers = asArray(entry.markers).map(function (marker) {
        return '<span class="browse-marker">' + escapeHtml(marker) + '</span>';
      }).join('');
      var attribute = entry.directory ? 'data-browse-enter' : 'data-browse-select';
      var parentPath = String(entry.path || '').indexOf('/') >= 0 ? String(entry.path).substring(0, String(entry.path).lastIndexOf('/')) : '';
      return '<button class="browse-tile' + (entry.directory ? ' is-folder' : ' is-file') + '" type="button" role="option" aria-selected="false" ' + attribute + '="' + escapeAttribute(entry.path) + '">' +
        '<span class="browse-icon" aria-hidden="true">' + icon(entry.directory ? 'folder' : 'file') + '</span>' +
        '<span class="browse-name">' + escapeHtml(entry.name) + '</span>' +
        (markers ? '<span class="browse-markers">' + markers + '</span>' : '') +
        '<span class="browse-path">' + escapeHtml(entry.directory ? 'Folder' : 'File') + (parentPath ? ' in ' + escapeHtml(parentPath) : '') + '</span>' +
        '</button>';
    }).join('');

    var errorHtml = prompt.error ? '<div class="field-error">' + escapeHtml(prompt.error) + '</div>' : '';
    var useLabel = current ? 'Use this folder: ' + current : 'Use the repository root';
    var upButton = current ? '<button class="btn btn-ghost" type="button" data-browse-up>Up one level</button>' : '';
    var remoteButton = prompt.repositoryBranch
      ? '<button class="btn btn-ghost" type="button" data-browse-remote>Fetch ' + escapeHtml(prompt.repositoryBranch) + ' and refresh</button>'
      : '';
    var uploadButton = prompt.allowUpload
      ? '<label class="btn btn-ghost browse-upload" title="Upload a local file into this repository folder">' +
        escapeHtml(prompt.uploadLabel || 'Upload file') +
        '<input class="sr-only browse-upload-input" type="file" data-browse-upload' +
        (prompt.uploadAccept ? ' accept="' + escapeAttribute(prompt.uploadAccept) + '"' : '') + ' /></label>'
      : '';
    var uploadHint = prompt.allowUpload
      ? '<p class="field-hint">Upload adds a local file to this repository folder and selects it. Existing files are not overwritten.</p>'
      : '';
    var filter = entries.length > 6
      ? '<div class="field search-field"><label for="browse-filter">Filter this folder</label>' +
        '<div class="search-control">' + icon('search', 'search-icon') +
        '<input id="browse-filter" class="field-input search-input" type="search" autocomplete="off" placeholder="Type to filter files and folders" aria-describedby="browse-count" />' +
        '<button class="search-clear" type="button" data-browse-clear-filter hidden>Clear</button></div>' +
        '<span class="field-hint" id="browse-count">' + entries.length + ' entries</span></div>'
      : '';

    return '<section class="card">' + promptHeader(prompt, 'Browse repository') +
      '<div class="browse-toolbar"><nav class="browse-crumbs" aria-label="Current folder">' + crumbHtml + '</nav>' +
      '<div class="browse-actions">' + upButton + uploadButton +
      '<button class="btn btn-ghost" type="button" data-browse-refresh>Refresh</button>' + remoteButton + '</div></div>' +
      '<form class="browse-path-form" data-browse-form>' +
      '<label class="field-label" for="browse-path">Path</label>' +
      '<div class="field-control"><input id="browse-path" class="field-input" type="text" autocomplete="off" spellcheck="false" value="' + escapeAttribute(current) + '" placeholder="Type a repository-relative path" />' +
      '<button class="btn btn-secondary" type="submit">Go</button></div></form>' + uploadHint +
      filter +
      '<div class="browse-grid" id="browse-grid" role="listbox" aria-label="Repository contents">' + tiles + '</div>' +
      '<p class="field-hint no-results" id="browse-empty" hidden>No matching files or folders.</p>' +
      (entries.length ? '' : '<p class="field-hint">This folder has no visible files or folders.</p>') +
      errorHtml +
      '<div class="prompt-actions"><button class="btn btn-primary" type="button" data-browse-use>' + escapeHtml(useLabel) + '</button>' +
      (prompt.allowBack ? '<button class="btn btn-ghost" type="button" data-back>Back</button>' : '') +
      (!prompt.allowBack && prompt.cancelLabel ? '<button class="btn btn-danger" type="button" data-cancel>' + escapeHtml(prompt.cancelLabel) + '</button>' : '') +
      '</div></section>';
  }

  function renderConfirm(prompt) {
    var confirmButtons = '<button class="btn btn-primary" type="button" data-confirm="yes">' +
      escapeHtml(prompt.confirmLabel || 'Continue') + '</button>' +
      '<button class="btn btn-secondary" type="button" data-confirm="no">' +
      escapeHtml(prompt.declineLabel || 'No') + '</button>';
    return '<section class="card">' + promptHeader(prompt, 'Confirmation') +
      promptFooter(prompt, confirmButtons) + '</section>';
  }

  function renderYesNo(prompt) {
    var yesClass = prompt.defaultYes ? 'btn btn-primary' : 'btn btn-secondary';
    var noClass = prompt.defaultYes ? 'btn btn-secondary' : 'btn btn-primary';
    return '<section class="card">' + promptHeader(prompt, 'Yes or no') +
      '<div class="segmented"><button class="' + yesClass + '" type="button" data-confirm="yes">Yes</button>' +
      '<button class="' + noClass + '" type="button" data-confirm="no">No</button></div>' +
      promptFooter(prompt, '') + '</section>';
  }

  function renderMultiSelect(prompt) {
    var choices = asArray(prompt.items).map(function (item, index) {
      return '<label class="multi-choice"><input type="checkbox" data-multi-choice="' + index + '"' +
        (item.selected ? ' checked' : '') + '><span>' + escapeHtml(item.label) + '</span></label>';
    }).join('');
    var submitButton = '<button class="btn btn-primary" type="button" data-multi-submit>Done</button>';
    return '<section class="card">' + promptHeader(prompt, 'Choose any that apply') +
      '<div class="multi-choice-list" role="group" aria-label="' + escapeAttribute(prompt.title || 'Options') + '">' +
      choices + '</div>' + promptFooter(prompt, submitButton) + '</section>';
  }

  function renderTextPrompt(prompt) {
    var isSecret = prompt.kind === 'secret';
    var defaultValue = !isSecret && prompt.default ? String(prompt.default) : '';
    var inputAttributes = isSecret
      ? 'type="password" autocomplete="off" spellcheck="false"'
      : 'type="text" autocomplete="off" spellcheck="false"';
    var inputValue = defaultValue ? ' value="' + escapeAttribute(defaultValue) + '"' : '';
    var valueHint = '';
    var resetButton = '';
    if (defaultValue) {
      valueHint = '<span class="field-hint">Default: <strong>' + escapeHtml(defaultValue) + '</strong>.</span>';
      resetButton = '<button class="btn btn-ghost" type="button" data-reset-default disabled title="Reset to the default value">Reset to default</button>';
    } else if (prompt.allowEmpty) {
      valueHint = '<span class="field-hint">This value is optional.</span>';
    }
    var errorHtml = prompt.error ? '<div class="field-error">' + escapeHtml(prompt.error) + '</div>' : '';
    var revealButton = isSecret
      ? '<button class="btn btn-ghost" type="button" data-reveal aria-label="Show or hide the value">Show</button>'
      : '';
    return '<section class="card">' + promptHeader(prompt, isSecret ? 'Private input' : 'Input') +
      '<form data-text-form>' +
      '<div class="field"><label for="prompt-value">' + escapeHtml(prompt.valueLabel || prompt.title || 'Value') + '</label>' +
      '<div class="field-control"><input id="prompt-value" class="field-input" ' + inputAttributes + inputValue + ' />' + resetButton + revealButton + '</div>' +
      valueHint + errorHtml + '</div>' +
      '<div class="prompt-actions"><button class="btn btn-primary" type="submit">Continue</button>' +
      (prompt.allowBack ? '<button class="btn btn-ghost" type="button" data-back>Back</button>' : '') +
      (!prompt.allowBack && prompt.cancelLabel ? '<button class="btn btn-danger" type="button" data-cancel>' + escapeHtml(prompt.cancelLabel) + '</button>' : '') +
      '</div></form></section>';
  }

  function renderMultilinePrompt(prompt) {
    var defaultValue = prompt.default ? String(prompt.default) : '';
    var valueHint = '';
    if (defaultValue) {
      valueHint = '<span class="field-hint">The current value is pre-filled. Clear the box to keep it unchanged.</span>';
    } else if (prompt.allowEmpty) {
      valueHint = '<span class="field-hint">This value is optional.</span>';
    }
    var errorHtml = prompt.error ? '<div class="field-error">' + escapeHtml(prompt.error) + '</div>' : '';
    return '<section class="card">' + promptHeader(prompt, 'Input') +
      '<form data-text-form>' +
      '<div class="field"><label for="prompt-value">' + escapeHtml(prompt.valueLabel || prompt.title || 'Value') + '</label>' +
      '<div class="field-control"><textarea id="prompt-value" class="field-input field-multiline" rows="14" autocomplete="off" spellcheck="false">' + escapeHtml(defaultValue) + '</textarea></div>' +
      valueHint + errorHtml + '</div>' +
      '<div class="prompt-actions"><button class="btn btn-primary" type="submit">Continue</button>' +
      (prompt.allowBack ? '<button class="btn btn-ghost" type="button" data-back>Back</button>' : '') +
      (!prompt.allowBack && prompt.cancelLabel ? '<button class="btn btn-danger" type="button" data-cancel>' + escapeHtml(prompt.cancelLabel) + '</button>' : '') +
      '</div></form></section>';
  }

  function renderNoticePrompt(prompt) {
    return '<section class="card">' + promptHeader(prompt, 'Notice') +
      (prompt.message ? '' : '<p class="lede">' + escapeHtml(prompt.notice || '') + '</p>') +
      '<div class="prompt-actions"><button class="btn btn-primary" type="button" data-continue>' + escapeHtml(prompt.continueLabel || 'Continue') + '</button>' +
      (prompt.allowBack ? '<button class="btn btn-ghost" type="button" data-back>Back</button>' : '') + '</div></section>';
  }

  function renderErrorPrompt(prompt) {
    var options = asArray(prompt.options);
    if (!options.length) {
      options = [{ id: 'abort', label: 'Abort setup', kind: 'danger' }];
    }
    return '<section class="card"><p class="eyebrow">Setup error</p><h1>' + escapeHtml(prompt.title || 'Something went wrong') + '</h1>' +
      (prompt.message ? '<p class="lede">' + escapeHtml(prompt.message) + '</p>' : '') +
      '<pre class="error-details">' + escapeHtml(asArray(prompt.details).join('\n')) + '</pre>' +
      '<div class="prompt-actions">' + options.map(function (option) {
        return '<button class="btn ' + (option.kind === 'primary' ? 'btn-primary' : option.kind === 'danger' ? 'btn-danger' : 'btn-ghost') + '" type="button" data-error-option="' + escapeAttribute(option.id) + '">' + escapeHtml(option.label) + '</button>';
      }).join('') + '</div></section>';
  }

  function renderReview(prompt) {
    var blocks = asArray(prompt.blocks);
    var actions = asArray(prompt.actions);
    var confirmation = prompt.confirmation === true;
    var body = blocks.map(function (block) {
      if (block.type === 'files' || block.type === 'resources') {
        return '';
      }
      return renderBlock(block);
    }).join('');
    if (prompt.planNote) {
      body += '<p class="field-hint">' + escapeHtml(prompt.planNote) + '</p>';
    }
    var planNotes = asArray(prompt.planNotes);
    if (planNotes.length) {
      body += '<ul class="review-plan-notes">' + planNotes.map(function (note) {
        return '<li>' + escapeHtml(note) + '</li>';
      }).join('') + '</ul>';
    }
    if (actions.length) {
      var actionCount = Number(prompt.actionCount) || 0;
      var actionUnit = actionCount === 1 ? ' action' : ' actions';
      var reviewStatus = [escapeHtml(actionCount) + actionUnit];
      if (prompt.optionalActionCount) {
        reviewStatus.push(escapeHtml(prompt.optionalActionCount) + ' optional');
      }
      if (prompt.reviewOnlyCount) {
        reviewStatus.push(escapeHtml(prompt.reviewOnlyCount) + ' for review only');
      }
      body += '<section><div class="review-list-heading"><p class="block-title">Setup actions (' + actions.length + ')</p>' +
        '<span class="review-list-status">' + reviewStatus.join(' · ') + '</span></div>' +
        '<div class="review-action-list">' + renderReviewActionGroups(actions) + '</div></section>';
    }
    if (confirmation && asArray(prompt.warnings).length) {
      body += '<aside class="apply-confirmation-warnings"><p class="block-title">Before applying</p><ul>' +
        asArray(prompt.warnings).map(function (warning) {
          return '<li>' + escapeHtml(warning) + '</li>';
        }).join('') + '</ul></aside>';
    }
    var footerButtons = confirmation ?
      '<button class="btn btn-secondary" type="button" data-confirm="yes">Yes, apply changes</button>' +
      '<button class="btn btn-primary" type="button" data-confirm="no">No, go back</button>' :
      '<button class="btn btn-primary" type="button" data-review-done>' + escapeHtml(prompt.doneLabel || 'Done reviewing') + '</button>';
    return '<section class="card">' + promptHeader(prompt, confirmation ? 'Apply confirmation' : 'Review') +
      '<div class="blocks">' + body + '</div>' + promptFooter(prompt, footerButtons) + '</section>';
  }

  function renderReviewActionGroups(actions) {
    var groups = [];
    actions.forEach(function (item, index) {
      var groupName = String(item.groupName || item.target || item.resource || 'Setup changes');
      var target = String(item.parentName || item.displayName || item.target || item.resource || 'Setup changes');
      var group = groups.find(function (entry) { return entry.name === groupName; });
      if (!group) {
        group = { name: groupName, icon: item.groupIcon, targets: [] };
        groups.push(group);
      }
      var targetGroup = group.targets.find(function (entry) { return entry.name === target; });
      if (!targetGroup) {
        targetGroup = { name: target, icon: item.parentIcon || item.icon, items: [] };
        group.targets.push(targetGroup);
      }
      targetGroup.items.push({ item: item, index: index });
    });

    return groups.map(function (group) {
      return '<details class="review-action-group" open><summary><span class="review-group-icon">' + reviewIcon(group.icon) + '</span>' +
        escapeHtml(group.name) + '</summary><div class="review-action-target-groups">' +
        group.targets.map(function (targetGroup) {
          return '<details class="review-action-target-group" open><summary><span class="review-group-icon">' +
            reviewIcon(targetGroup.icon) + '</span>' + escapeHtml(targetGroup.name) + '</summary>' +
            '<div class="review-action-list">' + targetGroup.items.map(function (entry) {
              var item = entry.item;
              return '<button class="review-action" type="button" data-action-index="' + entry.index + '">' +
                '<span class="review-action-main"><span class="review-action-header">' +
                '<span class="review-action-label">' + escapeHtml(item.operationName || item.label || item.resource || 'Setup action') + '</span></span>' +
                (item.summary ? '<span class="review-action-summary">' + escapeHtml(item.summary) + '</span>' : '') + '</span>' +
                '<span class="next-link-arrow" aria-hidden="true">&rsaquo;</span></button>';
            }).join('') + '</div></details>';
        }).join('') + '</div></details>';
    }).join('');
  }

  function renderReviewItem(prompt) {
    var item = prompt.item || {};
    var links = asArray(item.links);
    var details = item.details && item.details !== item.summary ?
      '<div class="review-item-description">' + escapeHtml(item.details) + '</div>' : '';
    return '<section class="card">' + promptHeader(prompt, 'Action details') +
      '<div class="review-item-detail">' +
      (item.operationName ? '<p><span class="eyebrow">Planned change</span><strong>' + escapeHtml(item.operationName) + '</strong></p>' : '') +
      (item.groupName ? '<p><span class="eyebrow">Project or repository</span><strong>' + escapeHtml(item.groupName) + '</strong></p>' : '') +
      '<p><span class="eyebrow">Affected resource</span><strong>' + escapeHtml(item.target || '') + '</strong></p>' +
      details +
      (links.length ? '<div class="review-item-links"><p class="block-title">Affected resources</p>' +
        links.map(function (link) {
          return '<a class="next-link" href="' + escapeAttribute(link.url) + '" target="_blank" rel="noopener noreferrer">' +
            '<span>' + escapeHtml(link.label || 'Open resource') + '</span><span class="next-link-arrow" aria-hidden="true">&rsaquo;</span></a>';
        }).join('') + '</div>' : '') +
      '</div><div class="prompt-actions"><button class="btn btn-primary" type="button" data-review-item-close>Back to review</button></div></section>';
  }

  function renderOutcomeGroups(prompt) {
    var outcomes = asArray(prompt.actionOutcomes);
    var groups = [];
    outcomes.forEach(function (item) {
      var groupName = String(item.groupName || item.target || 'Setup changes');
      var target = String(item.parentName || item.displayName || item.target || 'Setup changes');
      var group = groups.find(function (entry) { return entry.name === groupName; });
      if (!group) {
        group = { name: groupName, icon: item.groupIcon, targets: [] };
        groups.push(group);
      }
      var targetGroup = group.targets.find(function (entry) { return entry.name === target; });
      if (!targetGroup) {
        targetGroup = { name: target, icon: item.parentIcon || item.icon, items: [] };
        group.targets.push(targetGroup);
      }
      targetGroup.items.push(item);
    });

    var message = prompt.outcomeMessage ?
      '<p class="field-hint">' + escapeHtml(prompt.outcomeMessage) + '</p>' : '';
    if (!groups.length) {
      return message;
    }

    return '<section style="margin-top:24px"><p class="block-title">Setup action results</p>' + message +
      '<div class="outcome-groups">' + groups.map(function (group) {
        return '<details class="outcome-group" open><summary><span class="outcome-group-icon">' + reviewIcon(group.icon) + '</span>' +
          escapeHtml(group.name) + '</summary><div class="outcome-target-groups">' +
          group.targets.map(function (targetGroup) {
            return '<details class="outcome-target-group" open><summary><span class="outcome-group-icon">' +
              reviewIcon(targetGroup.icon) + '</span>' + escapeHtml(targetGroup.name) + '</summary>' +
              '<div class="outcome-action-list">' + targetGroup.items.map(function (item) {
                var statusClass = item.outcome === 'Completed' || item.outcome === 'Completed during setup' ?
                  'is-complete' : (item.outcome === 'Outcome not confirmed' ? 'is-uncertain' : 'is-pending');
                var outcomeLabel = item.outcome === 'Todo for you' ? 'TODO for you' : (item.outcome || 'Unknown');
                var links = asArray(item.links);
                return '<details class="outcome-action"><summary><span class="outcome-action-title"><span class="outcome-status ' + statusClass + '">' +
                  escapeHtml(outcomeLabel) + '</span>' +
                  '<strong>' + escapeHtml(item.operationName || item.label || item.resource || 'Setup action') + '</strong></span></summary>' +
                  '<div class="outcome-action-content">' +
                  (item.summary ? '<p class="outcome-action-summary">' + escapeHtml(item.summary) + '</p>' : '') +
                  '<p>' + escapeHtml(item.target || '') + '</p>' +
                  (item.details ? '<p>' + escapeHtml(item.details) + '</p>' : '') +
                  (links.length ? links.map(function (link) {
                    return '<p><a href="' + escapeAttribute(safeUrl(link.url)) + '" target="_blank" rel="noopener noreferrer">' +
                      escapeHtml(link.label || 'Open resource') + '</a></p>';
                  }).join('') : '') + '</div></details>';
              }).join('') + '</div></details>';
          }).join('') + '</div></details>';
      }).join('') + '</div></section>';
  }

  function renderDiff(prompt) {
    var rows = asArray(prompt.rows);
    var file = prompt.file || {};
    var fileContext = file.repository ?
      '<p class="diff-context">' + (file.repositoryUrl ?
        '<a href="' + escapeAttribute(safeUrl(file.repositoryUrl)) + '" target="_blank" rel="noopener noreferrer">' + escapeHtml(file.repository) + '</a>' :
        escapeHtml(file.repository)) +
      (file.branch ? ' · Branch: <code>' + escapeHtml(file.branch) + '</code> (commit to branch)' : '') + '</p>' : '';
    function renderDiffRow(row) {
      var type = String(row.type || 'Context').toLowerCase();
      return '<div class="diff-row is-' + escapeAttribute(type) + '">' +
        '<div class="diff-cell">' + escapeHtml(row.left) + '</div>' +
        '<div class="diff-cell">' + escapeHtml(row.right) + '</div>' +
        '</div>';
    }
    var rowsHtml = rows.map(function (row) {
      if (String(row.type || '').toLowerCase() === 'collapsedcontext') {
        return '<details class="diff-context-collapsed"><summary>Show ' + escapeHtml(row.count) +
          ' unchanged lines</summary><div class="diff-context-rows">' +
          asArray(row.contextRows).map(renderDiffRow).join('') + '</div></details>';
      }
      return renderDiffRow(row);
    }).join('');
    return '<section class="card"><div class="diff-head"><div><p class="eyebrow">File diff</p><h1>' + escapeHtml(file.status || 'Changed') + '</h1>' +
      '<p class="diff-file">' + escapeHtml(file.path || '') + '</p></div>' +
      '<div class="diff-legend"><span>BEFORE</span><span>AFTER</span></div></div>' +
      fileContext +
      (prompt.summary ? '<p class="lede">' + escapeHtml(prompt.summary) + '</p>' : '') +
      '<div class="diff-scroll"><div class="diff-table"><div class="diff-header"><span>Before</span><span>After</span></div>' + rowsHtml + '</div></div>' +
      '<div class="prompt-actions"><button class="btn btn-primary" type="button" data-diff-close>Back to review</button></div></section>';
  }

  function renderDevicePrompt(prompt) {
    return '<section class="card">' + promptHeader(prompt, 'Sign-in') +
      '<div class="thinking"><span class="spinner" aria-hidden="true"></span><span>' + escapeHtml(prompt.message || 'Complete sign-in in your browser.') + '</span></div>' +
      '<p class="lede" style="margin-top:16px">The verification details appear at the top of this page. Setup continues automatically after sign-in.</p></section>';
  }

  function renderComplete(prompt) {
    var summary = asArray(prompt.summary);
    var nextSteps = asArray(prompt.nextSteps);
    var access = prompt.access || {};
    var html = '<section class="card"><div class="complete-hero"><div class="complete-tick" aria-hidden="true">' + icon('check') + '</div>' +
      '<p class="eyebrow">Setup finished</p><h1>' + escapeHtml(prompt.heading || 'Setup completed successfully') + '</h1>' +
      (prompt.message ? '<p class="lede" style="margin-left:auto;margin-right:auto">' + escapeHtml(prompt.message) + '</p>' : '') + '</div>';
    if (summary.length) {
      html += '<dl class="summary-grid">' + summary.map(function (entry) {
        return '<div class="summary-item"><dt class="summary-label">' + escapeHtml(entry.label) + '</dt><dd class="summary-value">' + escapeHtml(entry.value) + '</dd></div>';
      }).join('') + '</dl>';
    }
    html += renderOutcomeGroups(prompt);
    if (access.url) {
      html += '<div class="prompt-actions" style="justify-content:center"><a class="btn btn-primary" href="' + escapeAttribute(safeUrl(access.url)) + '" target="_blank" rel="noreferrer noopener">' + escapeHtml(access.label || 'Open') + '</a></div>';
    }
    if (nextSteps.length) {
      html += '<section style="margin-top:28px"><p class="block-title">Next steps</p><div class="next-links">' + nextSteps.map(function (step) {
        return '<a class="next-link" href="' + escapeAttribute(safeUrl(step.url)) + '" target="_blank" rel="noreferrer noopener"><span>' + escapeHtml(step.label) + '</span><span class="next-link-arrow" aria-hidden="true">&rarr;</span></a>';
      }).join('') + '</div></section>';
    }
    html += '<p class="finished-note">You can close this tab when you are ready. The setup window can also be closed.</p></section>';
    return html;
  }

  function renderStopped(prompt) {
    return '<section class="card"><div class="complete-hero"><div class="complete-tick" style="background:var(--warning-background);color:var(--warning-foreground)" aria-hidden="true">' + icon('dismiss') + '</div>' +
      '<p class="eyebrow">Setup stopped</p><h1>' + escapeHtml(prompt.title || 'Setup stopped') + '</h1>' +
      (prompt.message ? '<p class="lede" style="margin-left:auto;margin-right:auto">' + escapeHtml(prompt.message) + '</p>' : '') +
      '</div>' + renderOutcomeGroups(prompt) +
      '<p class="finished-note">Completed changes may remain even when setup stops.</p></section>';
  }

  function renderBlock(block) {
    switch (block.type) {
      case 'metrics': return renderMetrics(block);
      case 'table': return renderTable(block);
      case 'keyvalue': return renderKeyValue(block);
      case 'resources': return renderResources(block);
      case 'files': return renderFileSummary(block);
      case 'file': return '<section><p class="block-title">' + escapeHtml(block.heading || block.path) + '</p><pre class="file-preview">' + escapeHtml(block.content || '') + '</pre></section>';
      default: return '';
    }
  }

  // Sub-items arrive flat with a Depth so the console menu can reuse them. Build
  // the same tree here, then nest each branch's DEV, BUILD and deployment rows
  // inside its group instead of rendering every target as a separate card.
  function buildSubItemTree(subItems) {
    var roots = [];
    var stack = [];
    asArray(subItems).forEach(function (subItem) {
      var depth = Math.max(1, Number(subItem.depth) || 1);
      var node = { item: subItem, depth: depth, children: [] };
      while (stack.length && stack[stack.length - 1].depth >= depth) {
        stack.pop();
      }
      if (stack.length) {
        stack[stack.length - 1].node.children.push(node);
      } else {
        roots.push(node);
      }
      stack.push({ depth: depth, node: node });
    });
    return roots;
  }

  function subItemParts(label) {
    var match = /^(DEV|BUILD validation|Deployment)\s*:\s*([\s\S]*)$/.exec(String(label || ''));
    if (!match) {
      return { kind: '', kindClass: '', primary: String(label || ''), detail: '' };
    }
    var parts = match[2].split(/\s+-\s+/);
    return {
      kind: match[1] === 'BUILD validation' ? 'BUILD' : match[1] === 'Deployment' ? 'DEPLOYMENT' : 'DEV',
      kindLabel: match[1],
      kindClass: match[1] === 'DEV' ? 'is-dev' : match[1] === 'BUILD validation' ? 'is-build' : 'is-deployment',
      primary: parts.shift() || '',
      detail: parts.join(' \u00b7 ')
    };
  }

  function renderSubItemNode(node, parentDepth, stepIndex) {
    var item = node.item;
    var parts = subItemParts(item.label);
    var depth = Math.max(1, Number(item.depth) || 1);
    var extraIndent = Math.max(0, depth - (parentDepth + 1));
    var hasChildren = node.children.length > 0;
    var classes = 'subitem-row' + (hasChildren ? ' is-parent' : ' is-child');
    var style = extraIndent ? ' style="padding-left:' + (8 + extraIndent * 14) + 'px"' : '';
    var typeIcon = item.icon || 'branch';
    var iconClassName = 'subitem-branch-icon' + (typeIcon === 'warning' ? ' is-warning' : '');
    var lead = parts.kindClass
      ? '<span class="subitem-kind ' + parts.kindClass + '" aria-label="' + escapeAttribute(parts.kindLabel) + '">' + escapeHtml(parts.kind) + '</span>'
      : '<span class="' + iconClassName + '" aria-hidden="true">' + icon(typeIcon) + '</span>';
    var count = hasChildren
      ? '<span class="subitem-count">' + node.children.length + (node.children.length === 1 ? ' target' : ' targets') + '</span>'
      : '';
    return '<li class="subitem-node' + (hasChildren ? ' has-children' : '') + '">' +
      '<button class="' + classes + '" type="button" data-wizard-entry="' + escapeAttribute(item.id) + '" data-wizard-step="' + stepIndex + '" title="' + escapeAttribute(item.label) + '"' + style + '>' +
      lead + '<span class="subitem-text"><span class="subitem-primary">' + escapeHtml(parts.primary) + '</span>' +
      (parts.detail ? '<span class="subitem-detail">' + escapeHtml(parts.detail) + '</span>' : '') + '</span>' +
      count + '<span class="subitem-chevron" aria-hidden="true">' + icon('chevron') + '</span></button>' +
      (hasChildren ? renderSubItemTree(node.children, depth, stepIndex) : '') + '</li>';
  }

  function renderSubItemTree(nodes, parentDepth, stepIndex) {
    var className = parentDepth === 0 ? 'subitem-tree' : 'subitem-children';
    return '<ul class="' + className + '">' + nodes.map(function (node) {
      return renderSubItemNode(node, parentDepth, stepIndex);
    }).join('') + '</ul>';
  }

  var dashboardBranches = [];
  var dashboardProvider = '';
  var dashboardViewMode = 'environment';
  var dashboardBranchFilter = '';
  var dashboardExpandedGroups = {};

  function getDashboardBuildAliases(item) {
    var aliases = [];
    var genericNames = ['build', 'deploy', 'export', 'import', 'compare'];
    var addAlias = function (value) {
      var text = String(value === null || value === undefined ? '' : value).trim().toLowerCase();
      if (text && aliases.indexOf(text) < 0) {
        aliases.push(text);
      }
    };
    var buildName = String(item && (item.Name || item.name) || '').trim();
    var displayName = String(item && (item.DisplayName || item.displayName) || '').trim();
    addAlias(item && (item.Tag || item.tag));
    // GitHub calls every BUILD run 'BUILD'. Treating that as an identifier would
    // collapse unrelated commits into one build row.
    if (buildName && genericNames.indexOf(buildName.toLowerCase()) < 0) {
      addAlias(buildName);
    }
    // Deployment records can use the source commit as their display name. A commit is
    // not a build identity: two builds from the same commit must stay separate rows.
    if (!/^[0-9a-f]{7,40}$/i.test(displayName)) {
      addAlias(displayName);
    }
    return aliases;
  }

  function getDashboardBuildLabel(item, fallback) {
    var genericNames = ['build', 'deploy', 'export', 'import', 'compare'];
    var tag = String(item && (item.Tag || item.tag) || '').trim();
    if (tag) { return tag; }
    var name = String(item && (item.Name || item.name) || '').trim();
    if (name && genericNames.indexOf(name.toLowerCase()) < 0) { return name; }
    var display = String(item && (item.DisplayName || item.displayName) || '').trim();
    if (display) { return display; }
    return fallback || 'Build';
  }

  function dashboardBuildAliasesIntersect(left, right) {
    for (var leftIndex = 0; leftIndex < left.length; leftIndex++) {
      if (right.indexOf(left[leftIndex]) >= 0) {
        return true;
      }
    }
    return false;
  }

  function dashboardBuildMatchesDeployment(build, item) {
    var itemAliases = getDashboardBuildAliases(item);
    if (dashboardBuildAliasesIntersect(build.aliases, itemAliases)) {
      return true;
    }
    // A commit can produce several builds. Commit-SHA matching is only a fallback for
    // deployment records that have no build identifier of their own.
    if (itemAliases.length > 0) {
      return false;
    }
    var displayName = String(item && (item.DisplayName || item.displayName) || '').trim();
    var itemCommitSha = String(item && (item.SourceCommit || item.sourceCommit) || '').trim().toLowerCase();
    if (!itemCommitSha && /^[0-9a-f]{7,40}$/i.test(displayName)) {
      itemCommitSha = displayName.toLowerCase();
    }
    var buildCommitSha = String(build.commitSha || '').trim().toLowerCase();
    if (!itemCommitSha || !buildCommitSha) {
      return false;
    }
    return buildCommitSha === itemCommitSha ||
      buildCommitSha.indexOf(itemCommitSha) === 0 ||
      itemCommitSha.indexOf(buildCommitSha) === 0;
  }

  function getDashboardBuildRows(branch) {
    var environments = asArray(branch.Environments || branch.environments).filter(function (environment) {
      return !(environment.IsDevelopment || environment.isDevelopment);
    });
    var builds = [];
    var buildByAlias = {};
    var buildByCommitSha = {};

    var addBuild = function (item, details) {
      var aliases = getDashboardBuildAliases(item);
      var hasBuildAlias = aliases.length > 0;
      var displayName = String(item && (item.DisplayName || item.displayName) || '').trim();
      var itemCommitSha = String(details.commitSha || '').trim().toLowerCase();
      if (!itemCommitSha && /^[0-9a-f]{7,40}$/i.test(displayName)) {
        itemCommitSha = displayName.toLowerCase();
      }
      if (!aliases.length) {
        var fallback = String(details.label || '').trim().toLowerCase();
        if (!fallback) { return null; }
        aliases = [fallback];
      }

      var build = null;
      for (var aliasIndex = 0; aliasIndex < aliases.length; aliasIndex++) {
        if (buildByAlias[aliases[aliasIndex]]) {
          build = buildByAlias[aliases[aliasIndex]];
          break;
        }
      }
      // A commit can produce more than one build, so only use the commit SHA to merge
      // when the record has no build identifier (for example an older GitHub deployment
      // without a release tag).
      if (!build && !hasBuildAlias && itemCommitSha && buildByCommitSha[itemCommitSha]) {
        build = buildByCommitSha[itemCommitSha];
      }
      if (!build) {
        build = {
          label: details.label || aliases[0],
          aliases: [],
          commitSha: itemCommitSha,
          date: details.date || '',
          message: details.message || '',
          runUrl: details.runUrl || '',
          status: details.status || '',
          runId: details.runId || '',
          pinnedEnvironments: []
        };
        builds.push(build);
      }
      if (!build.commitSha && itemCommitSha) {
        build.commitSha = itemCommitSha;
      }
      if (build.commitSha) {
        buildByCommitSha[build.commitSha] = build;
      }
      for (var mergeIndex = 0; mergeIndex < aliases.length; mergeIndex++) {
        if (build.aliases.indexOf(aliases[mergeIndex]) < 0) {
          build.aliases.push(aliases[mergeIndex]);
        }
        buildByAlias[aliases[mergeIndex]] = build;
      }
      if (!build.date && details.date) { build.date = details.date; }
      if (!build.message && details.message) { build.message = details.message; }
      if (!build.runUrl && details.runUrl) { build.runUrl = details.runUrl; }
      if (!build.status && details.status) { build.status = details.status; }
      if (!build.runId && details.runId) { build.runId = details.runId; }
      return build;
    };

    asArray(branch.Commits || branch.commits).forEach(function (commit) {
      var build = commit.Build || commit.build;
      if (!build) { return; }
      addBuild(build, {
        label: getDashboardBuildLabel(build, commit.Id || commit.id),
        date: commit.CreatedAt || commit.createdAt,
        message: commit.Message || commit.message,
        runUrl: build.Url || build.url,
        status: build.Status || build.status,
        runId: build.RunId || build.runId,
        commitSha: commit.Sha || commit.sha
      });
    });

    environments.forEach(function (environment) {
      var latest = environment.LatestDeployment || environment.latestDeployment;
      if (latest) {
        addBuild(latest, {
          label: getDashboardBuildLabel(latest),
          date: latest.CreatedAt || latest.createdAt,
          runUrl: latest.Url || latest.url,
          status: latest.Status || latest.status,
          commitSha: latest.SourceCommit || latest.sourceCommit
        });
      }
      asArray(environment.DeploymentHistory || environment.deploymentHistory).forEach(function (history) {
        addBuild(history, {
          label: getDashboardBuildLabel(history),
          date: history.CreatedAt || history.createdAt,
          runUrl: history.Url || history.url,
          status: history.Status || history.status || 'success',
          commitSha: history.SourceCommit || history.sourceCommit
        });
      });
      asArray(environment.SubsequentFailures || environment.subsequentFailures).forEach(function (failure) {
        addBuild(failure, {
          label: getDashboardBuildLabel(failure),
          date: failure.CreatedAt || failure.createdAt,
          runUrl: failure.Url || failure.url,
          status: 'failure',
          commitSha: failure.SourceCommit || failure.sourceCommit
        });
      });
      asArray(environment.PendingDeployments || environment.pendingDeployments).forEach(function (pending) {
        addBuild(pending, {
          label: getDashboardBuildLabel(pending),
          date: pending.CreatedAt || pending.createdAt,
          runUrl: pending.Url || pending.url,
          status: 'pending',
          commitSha: pending.SourceCommit || pending.sourceCommit
        });
      });
    });

    builds.forEach(function (build) {
      build.environments = environments.map(function (environment) {
        var latest = environment.LatestDeployment || environment.latestDeployment;
        var pendingDeployments = asArray(environment.PendingDeployments || environment.pendingDeployments);
        var failures = asArray(environment.SubsequentFailures || environment.subsequentFailures);
        var history = asArray(environment.DeploymentHistory || environment.deploymentHistory);
        if (latest && dashboardBuildMatchesDeployment(build, latest)) {
          return { type: 'deployed', date: latest.CreatedAt || latest.createdAt, url: latest.Url || latest.url };
        }
        var pending = pendingDeployments.filter(function (candidate) {
          return dashboardBuildMatchesDeployment(build, candidate);
        })[0];
        if (pending) {
          return {
            type: 'pending',
            date: pending.CreatedAt || pending.createdAt,
            url: pending.Url || pending.url,
            runId: pending.RunId || pending.runId || '',
            environmentId: pending.EnvironmentId || pending.environmentId || '',
            approvalId: environment.ApprovalId || environment.approvalId || ''
          };
        }
        var previous = history.filter(function (candidate) {
          return dashboardBuildMatchesDeployment(build, candidate);
        })[0];
        if (previous) {
          return {
            type: 'superseded',
            date: previous.CreatedAt || previous.createdAt,
            url: previous.Url || previous.url,
            supersededBy: getDashboardBuildLabel(latest, 'a newer build')
          };
        }
        var failure = failures.filter(function (candidate) {
          return dashboardBuildMatchesDeployment(build, candidate);
        })[0];
        if (failure) {
          return { type: 'failed', date: failure.CreatedAt || failure.createdAt, url: failure.Url || failure.url };
        }
        if (latest) {
          return { type: 'other', label: getDashboardBuildLabel(latest, 'another build') };
        }
        return { type: 'none' };
      });
    });

    builds.sort(function (left, right) {
      var leftTime = new Date(left.date || 0).getTime() || 0;
      var rightTime = new Date(right.date || 0).getTime() || 0;
      return rightTime - leftTime;
    });

    var findBuild = function (item) {
      var aliases = getDashboardBuildAliases(item);
      if (!aliases.length) {
        aliases = [getDashboardBuildLabel(item).toLowerCase()];
      }
      for (var aliasIndex = 0; aliasIndex < aliases.length; aliasIndex++) {
        if (buildByAlias[aliases[aliasIndex]]) {
          return buildByAlias[aliases[aliasIndex]];
        }
      }
      return null;
    };

    // Start with the most recent builds, then force in each environment's last
    // attempted build (successful, failed or pending). Older non-pinned builds are
    // dropped when needed so the matrix stays compact; the caller shows what was hidden.
    var maxRows = 12;
    var selected = builds.slice(0, maxRows);
    var pinnedOlderCount = 0;
    environments.forEach(function (environment) {
      var latest = environment.LatestDeployment || environment.latestDeployment;
      var failures = asArray(environment.SubsequentFailures || environment.subsequentFailures);
      var pendingDeployments = asArray(environment.PendingDeployments || environment.pendingDeployments);
      var candidates = [];
      var toTime = function (value) {
        var time = new Date(value || 0).getTime();
        return isNaN(time) ? 0 : time;
      };
      if (latest) {
        candidates.push({ item: latest, date: toTime(latest.CreatedAt || latest.createdAt), priority: 1 });
      }
      failures.forEach(function (failure) {
        candidates.push({ item: failure, date: toTime(failure.CreatedAt || failure.createdAt), priority: 2 });
      });
      pendingDeployments.forEach(function (pending) {
        candidates.push({ item: pending, date: toTime(pending.CreatedAt || pending.createdAt), priority: 3 });
      });
      if (!candidates.length) {
        return;
      }
      candidates.sort(function (left, right) {
        if (right.date !== left.date) { return right.date - left.date; }
        return right.priority - left.priority;
      });
      var build = findBuild(candidates[0].item);
      if (!build) {
        return;
      }
      var environmentName = environment.Name || environment.name || '';
      if (build.pinnedEnvironments.indexOf(environmentName) < 0) {
        build.pinnedEnvironments.push(environmentName);
      }
      if (selected.indexOf(build) < 0) {
        selected.push(build);
        if (builds.indexOf(build) >= maxRows) {
          pinnedOlderCount++;
        }
      }
    });

    if (selected.length > maxRows) {
      selected.sort(function (left, right) {
        var leftTime = new Date(left.date || 0).getTime() || 0;
        var rightTime = new Date(right.date || 0).getTime() || 0;
        return rightTime - leftTime;
      });
      var removedBuild = true;
      while (selected.length > maxRows && removedBuild) {
        removedBuild = false;
        for (var selectedIndex = selected.length - 1; selectedIndex >= 0; selectedIndex--) {
          if (!selected[selectedIndex].pinnedEnvironments.length) {
            selected.splice(selectedIndex, 1);
            removedBuild = true;
            break;
          }
        }
      }
    }

    selected.sort(function (left, right) {
      var leftTime = new Date(left.date || 0).getTime() || 0;
      var rightTime = new Date(right.date || 0).getTime() || 0;
      return rightTime - leftTime;
    });
    var omittedBuilds = builds.filter(function (build) {
      return selected.indexOf(build) < 0;
    });

    // Keep hidden builds in their chronological position as expandable groups, so the
    // gap that was omitted is obvious instead of being a flat list at the bottom.
    var rows = [];
    var omittedGroup = [];
    builds.forEach(function (build) {
      if (selected.indexOf(build) >= 0) {
        if (omittedGroup.length) {
          rows.push({ type: 'group', builds: omittedGroup.slice() });
          omittedGroup = [];
        }
        rows.push({ type: 'build', build: build });
      }
      else {
        omittedGroup.push(build);
      }
    });
    if (omittedGroup.length) {
      rows.push({ type: 'group', builds: omittedGroup.slice() });
    }

    return {
      builds: selected,
      rows: rows,
      environments: environments,
      totalCount: builds.length,
      omittedCount: omittedBuilds.length,
      omittedBuilds: omittedBuilds,
      pinnedOlderCount: pinnedOlderCount
    };
  }

  function renderDashboardReleaseView(branch, buildView) {
    var branchName = branch.Name || branch.name || '';
    var environments = buildView.environments;
    var builds = buildView.builds;
    if (!environments.length) {
      return '<section class="dashboard-deployments"><div class="dashboard-section-bar"><h3>Deployments</h3></div><p class="dashboard-empty">No deployment environments are configured for this branch.</p></section>';
    }
    var isGitHubProvider = dashboardProvider === 'github';
    var isAzureProvider = dashboardProvider === 'azdo' || dashboardProvider === 'azure devops';

    var renderDeployButton = function (build, environmentName) {
      var deployValue = build ? (build.runId || (isGitHubProvider ? build.label : '')) : '';
      if (!deployValue) { return ''; }
      return '<button class="dashboard-deploy-button" type="button" data-dashboard-action="deploy" data-dashboard-branch="' + escapeAttribute(branchName) +
        '" data-dashboard-environment="' + escapeAttribute(environmentName) + '" data-dashboard-parameter="' + escapeAttribute(deployValue) +
        '" data-dashboard-build-label="' + escapeAttribute(build.label) + '">Deploy...</button>';
    };

    var renderCell = function (cell, environmentName, environmentIndex, build, nextEnvironmentIndex) {
      var date = cell.date ? shortDate(cell.date) : '';
      var versionHtml = cell.url
        ? '<a class="dashboard-release-version" href="' + escapeAttribute(safeUrl(cell.url)) + '" target="_blank" rel="noreferrer noopener">' + escapeHtml(build.label) + '</a>'
        : '<span class="dashboard-release-version">' + escapeHtml(build.label) + '</span>';
      if (cell.type === 'deployed') {
        return '<td class="dashboard-release-env-cell"><div class="dashboard-release-deployment"><span class="dashboard-release-check is-current">' + icon('check') + '</span><div>' + versionHtml +
          (date ? '<span class="dashboard-release-time">' + escapeHtml(date) + '</span>' : '') + '</div></div></td>';
      }
      if (cell.type === 'superseded') {
        return '<td class="dashboard-release-env-cell"><div class="dashboard-release-deployment"><span class="dashboard-release-check is-superseded">' + icon('check') + '</span><div>' + versionHtml +
          (date ? '<span class="dashboard-release-time">' + escapeHtml(date) + '</span>' : '') +
          '<span class="dashboard-release-note">Superseded by ' + escapeHtml(cell.supersededBy) + '</span></div></div></td>';
      }
      if (cell.type === 'pending') {
        var canApprove = (isGitHubProvider && cell.runId && cell.environmentId) || (isAzureProvider && cell.approvalId && cell.runId);
        var approveButton = canApprove
          ? '<button class="dashboard-approve-release" type="button" data-dashboard-action="approve" data-dashboard-branch="' + escapeAttribute(branchName) +
            '" data-dashboard-environment="' + escapeAttribute(environmentName) + '" data-dashboard-run-id="' + escapeAttribute(cell.runId) +
            '" data-dashboard-environment-id="' + escapeAttribute(cell.environmentId) + '" data-dashboard-approval-id="' + escapeAttribute(cell.approvalId) +
            '">Approve</button>'
          : '';
        return '<td class="dashboard-release-env-cell"><div class="dashboard-release-deployment"><span class="dashboard-release-check is-pending">' + icon('clock') + '</span><div>' +
          '<span class="dashboard-release-state">Pending approval</span>' +
          (date ? '<span class="dashboard-release-time">' + escapeHtml(date) + '</span>' : '') + approveButton + '</div></div></td>';
      }
      if (cell.type === 'failed') {
        var failedDeploy = environmentIndex === nextEnvironmentIndex ? renderDeployButton(build, environmentName) : '';
        return '<td class="dashboard-release-env-cell"><div class="dashboard-release-deployment"><span class="dashboard-release-check is-failed">' + icon('dismiss') + '</span><div>' +
          '<span class="dashboard-release-state">Failed</span>' +
          (date ? '<span class="dashboard-release-time">' + escapeHtml(date) + '</span>' : '') + failedDeploy + '</div></div></td>';
      }
      // Not deployed: show the action only at the next promotion stage.
      if (environmentIndex === nextEnvironmentIndex) {
        var deployButton = renderDeployButton(build, environmentName);
        return '<td class="dashboard-release-env-cell is-action">' + (deployButton || '<span class="dashboard-release-empty">' + icon('blocked') + '</span>') + '</td>';
      }
      return '<td class="dashboard-release-env-cell"><span class="dashboard-release-empty">' + icon('blocked') + '<span>Not deployed</span></span></td>';
    };

    var renderBuildRow = function (build, groupKey, hidden) {
      var lastDeployedIndex = -1;
      build.environments.forEach(function (cell, index) {
        if (cell.type === 'deployed' || cell.type === 'superseded') {
          lastDeployedIndex = index;
        }
      });
      var nextEnvironmentIndex = lastDeployedIndex + 1;
      if (nextEnvironmentIndex >= environments.length) {
        nextEnvironmentIndex = -1;
      }
      var buildDate = build.date ? shortDate(build.date) : '';
      var buildTitle = build.runUrl
        ? '<a class="dashboard-release-link" href="' + escapeAttribute(safeUrl(build.runUrl)) + '" target="_blank" rel="noreferrer noopener">' + escapeHtml(build.label) + '</a>'
        : '<span>' + escapeHtml(build.label) + '</span>';
      var buildMessage = build.message ? '<span class="dashboard-release-message" title="' + escapeAttribute(build.message) + '">' + escapeHtml(build.message) + '</span>' : '';
      var pinnedHtml = build.pinnedEnvironments.length
        ? '<span class="dashboard-release-pinned">Last attempted in ' + escapeHtml(build.pinnedEnvironments.join(', ')) + '</span>'
        : '';
      var attributes = groupKey
        ? ' data-dashboard-omitted-row="' + escapeAttribute(groupKey) + '"' + (hidden ? ' hidden' : '')
        : '';
      return '<tr' + attributes + '><th scope="row" class="dashboard-release-cell">' +
        '<span class="dashboard-release-title">' + buildTitle + '</span>' +
        (buildDate ? '<span class="dashboard-release-time">' + escapeHtml(buildDate) + '</span>' : '') +
        buildMessage + pinnedHtml + '</th>' +
        build.environments.map(function (cell, environmentIndex) {
          return renderCell(cell, environments[environmentIndex].Name || environments[environmentIndex].name || '', environmentIndex, build, nextEnvironmentIndex);
        }).join('') + '</tr>';
    };

    var matrixBody = buildView.rows.map(function (row) {
      if (row.type === 'build') {
        return renderBuildRow(row.build, '', false);
      }
      var group = row.builds;
      var groupKey = ((group[0].date || '') + '|' + (group[group.length - 1].date || '') + '|' + group.length).replace(/[^A-Za-z0-9]+/g, '-');
      var expanded = !!dashboardExpandedGroups[groupKey];
      var startDate = group[0].date ? shortDate(group[0].date) : '';
      var endDate = group[group.length - 1].date ? shortDate(group[group.length - 1].date) : '';
      var range = startDate && endDate && startDate !== endDate ? startDate + ' – ' + endDate : (startDate || endDate);
      var hiddenLabel = group.length + ' older release' + (group.length === 1 ? '' : 's') + ' hidden';
      var shownLabel = 'Hide ' + group.length + ' older release' + (group.length === 1 ? '' : 's');
      var groupRow = '<tr class="dashboard-release-group-row"><td colspan="' + (environments.length + 1) + '">' +
        '<button class="dashboard-release-group-toggle" type="button" aria-expanded="' + (expanded ? 'true' : 'false') + '"' +
        ' data-dashboard-omitted-group="' + escapeAttribute(groupKey) + '"' +
        ' data-dashboard-group-hidden-label="' + escapeAttribute(hiddenLabel) + '"' +
        ' data-dashboard-group-shown-label="' + escapeAttribute(shownLabel) + '">' +
        icon('chevron', 'dashboard-release-group-chevron') +
        '<span class="dashboard-matrix-group-label">' + escapeHtml(expanded ? shownLabel : hiddenLabel) + '</span>' +
        (range ? '<span class="dashboard-release-group-range">' + escapeHtml(range) + '</span>' : '') +
        '</button></td></tr>';
      return groupRow + group.map(function (build) {
        return renderBuildRow(build, groupKey, !expanded);
      }).join('');
    }).join('');

    var tableHtml = '<table class="dashboard-release-table"><thead><tr><th scope="col">Release</th>' +
      environments.map(function (environment) {
        return '<th scope="col">' + escapeHtml(environment.Name || environment.name || '') + '</th>';
      }).join('') + '</tr></thead><tbody>' + matrixBody + '</tbody></table>';

    var summary = builds.length + ' of ' + buildView.totalCount + ' releases';
    var footerNote = buildView.omittedCount > 0
      ? '<div class="dashboard-deployments-note">' + icon('info') + ' Expand a hidden group in place to review omitted releases. Each environment keeps its last attempted release visible.</div>'
      : '';
    return '<section class="dashboard-deployments">' +
      '<div class="dashboard-section-bar"><h3>Deployments</h3><span class="dashboard-section-meta">Showing ' + escapeHtml(summary) + '</span></div>' +
      '<div class="dashboard-deployments-scroll">' + (builds.length ? tableHtml : '<p class="dashboard-empty">No releases were returned for this branch.</p>') + '</div>' +
      footerNote + '</section>';
  }

  function scheduleDashboardRefresh() {
    if (dashboardRefreshTimer) {
      window.clearTimeout(dashboardRefreshTimer);
    }
    if (dashboardActionDialogOpen) {
      dashboardRefreshTimer = null;
      return;
    }
    dashboardRefreshTimer = window.setTimeout(function () {
      postAction({ action: 'dashboard', operation: 'refresh' });
    }, 30000);
  }

  function renderDashboard(prompt) {
    var snapshot = prompt.snapshot || {};
    var branches = asArray(snapshot.Branches || snapshot.branches);
    var provider = String(snapshot.Provider || snapshot.provider || '').toLowerCase();
    var isAzureDevOps = provider === 'azdo' || provider === 'azure devops';
    var isGitHub = provider === 'github';
    var providerLabel = isAzureDevOps ? 'Azure DevOps' : isGitHub ? 'GitHub Actions' : (snapshot.Provider || snapshot.provider || 'Provider');
    var retrievedAt = shortDate(snapshot.RetrievedAt || snapshot.retrievedAt);
    var rawDashboardTitle = prompt.title || 'Project Dashboard';
    var previewTitleMatch = /^PREVIEW:\s*(.+)$/i.exec(rawDashboardTitle);
    var dashboardTitleText = previewTitleMatch ? previewTitleMatch[1] : rawDashboardTitle;
    dashboardBranches = branches;
    dashboardProvider = provider;
    var dashboardViewIsRelease = dashboardViewMode === 'release';
    var normalizedBranchFilter = dashboardBranchFilter.trim().toLowerCase();
    var branchMatchesFilter = function (branch) {
      return !normalizedBranchFilter || String(branch.Name || branch.name || '').toLowerCase().indexOf(normalizedBranchFilter) >= 0;
    };
    var visibleBranchCount = branches.filter(branchMatchesFilter).length;
    var approvals = asArray(snapshot.PendingApprovals || snapshot.pendingApprovals);

    var countLabel = function (count, singular) {
      return count + ' ' + singular + (count === 1 ? '' : 's');
    };

    var renderSettingsButton = function (branchName, environmentName, isDevelopment) {
      var targetLabel = environmentName ? branchName + ' / ' + environmentName : branchName;
      var attributes = ' data-dashboard-action="settings" data-dashboard-branch="' + escapeAttribute(branchName) + '"';
      if (environmentName) {
        attributes += ' data-dashboard-environment="' + escapeAttribute(environmentName) + '" data-dashboard-development="' + (isDevelopment ? 'true' : 'false') + '"';
      }
      return '<button class="dashboard-settings-button" type="button" title="Configure ' + escapeAttribute(targetLabel) +
        '" aria-label="Configure ' + escapeAttribute(targetLabel) + '"' + attributes + '>' + icon('settings') + '</button>';
    };

    var renderJob = function (job) {
      var jobStatus = String(job.Status || job.status || 'running');
      var jobName = job.Name || job.name || 'Job';
      var normalizedStatus = jobStatus.toLowerCase();
      var jobIcon = normalizedStatus === 'waiting'
        ? icon('clock', 'dashboard-status-icon')
        : ['queued', 'in_progress', 'notstarted', 'inprogress'].indexOf(normalizedStatus) >= 0
          ? '<span class="dashboard-status-spinner" aria-hidden="true"></span>'
          : ['failed', 'failure', 'canceled'].indexOf(normalizedStatus) >= 0
            ? icon('dismiss', 'dashboard-status-icon')
            : icon('check', 'dashboard-status-icon');
      var jobLabel = normalizedStatus === 'waiting' ? 'pending approval' : jobStatus;
      var jobUrl = safeUrl(job.Url || job.url);
      var jobText = escapeHtml(jobName + ' · ' + jobLabel);
      return '<span class="dashboard-job dashboard-job-inline">' + jobIcon + (jobUrl !== '#'
        ? '<a href="' + escapeAttribute(jobUrl) + '" target="_blank" rel="noreferrer noopener">' + jobText + '</a>'
        : jobText) + '</span>';
    };

    var renderStatusCircle = function (stateClass, iconName) {
      return '<span class="dashboard-env-status-icon ' + stateClass + '">' + icon(iconName) + '</span>';
    };

    var renderCommitSection = function (commits) {
      var commitHtml = commits.slice(0, 8).map(function (commit) {
        var build = commit.Build || commit.build;
        var buildStatus = build ? (build.Status || build.status || '') : '';
        var buildLabel = buildStatus === 'success' ? (build.Tag || build.tag || 'passed') : buildStatus === 'running' ? 'BUILD running' : buildStatus === 'failed' ? 'BUILD failed' : '';
        var buildIcon = buildStatus === 'success' && (build.Tag || build.tag) ? icon('tag') : buildStatus === 'failed' ? icon('dismiss', 'dashboard-status-icon') : buildStatus === 'running' ? '<span class="dashboard-status-spinner" aria-hidden="true"></span>' : '';
        var buildHtml = buildLabel ? '<span class="dashboard-build dashboard-build-' + escapeAttribute(buildStatus) + '">' + buildIcon +
          (build.Url || build.url ? '<a href="' + escapeAttribute(safeUrl(build.Url || build.url)) + '" target="_blank" rel="noreferrer noopener">' + escapeHtml(buildLabel) + '</a>' : escapeHtml(buildLabel)) + '</span>' : '';
        var commitUrl = commit.Url || commit.url;
        var commitDate = shortDate(commit.CreatedAt || commit.createdAt);
        var commitId = escapeHtml(commit.Id || commit.id || '');
        var commitIdentity = '<span class="dashboard-commit-identity">' +
          (commitUrl ? '<a class="dashboard-commit-link" href="' + escapeAttribute(safeUrl(commitUrl)) + '" target="_blank" rel="noreferrer noopener">' : '<span class="dashboard-commit-link">') +
          '<span class="dashboard-commit-icon">' + icon('commit') + '</span><code>' + commitId + '</code>' +
          (commitUrl ? '</a>' : '</span>') + buildHtml + '</span>';
        var commitMessageText = escapeHtml(commit.Message || commit.message || '');
        var commitMessage = commitUrl
          ? '<a class="dashboard-commit-message" href="' + escapeAttribute(safeUrl(commitUrl)) + '" target="_blank" rel="noreferrer noopener" title="' + escapeAttribute(commit.Message || commit.message || '') + '">' + commitMessageText + '</a>'
          : '<span class="dashboard-commit-message" title="' + escapeAttribute(commit.Message || commit.message || '') + '">' + commitMessageText + '</span>';
        return '<article class="dashboard-commit">' +
          (commitDate ? '<span class="dashboard-commit-date">' + escapeHtml(commitDate) + '</span>' : '') +
          commitMessage +
          '<div class="dashboard-commit-meta">' + commitIdentity + '</div>' +
          '</article>';
      }).join('');
      return '<section class="dashboard-commits"><div class="dashboard-section-bar"><h3>Recent commits</h3>' +
        '<span class="dashboard-section-meta">' + countLabel(commits.length, 'commit') + '</span></div>' +
        '<div class="dashboard-commit-track">' + (commitHtml || '<span class="dashboard-empty">No commits returned</span>') + '</div></section>';
    };

    var renderEnvironmentCard = function (branchName, environment, jobs, latestSuccessfulLabel) {
      var latest = environment.LatestDeployment || environment.latestDeployment;
      var failures = asArray(environment.SubsequentFailures || environment.subsequentFailures);
      var pending = environment.PendingApproval || environment.pendingApproval;
      var pendingDeployments = asArray(environment.PendingDeployments || environment.pendingDeployments);
      if (!pendingDeployments.length && (environment.PendingDeployment || environment.pendingDeployment)) {
        pendingDeployments = [environment.PendingDeployment || environment.pendingDeployment];
      }
      pendingDeployments = pendingDeployments.slice().sort(function (left, right) {
        return new Date(right.CreatedAt || right.createdAt || 0).getTime() - new Date(left.CreatedAt || left.createdAt || 0).getTime();
      });
      var environmentName = environment.Name || environment.name || '';
      var isDevelopment = environment.IsDevelopment || environment.isDevelopment;
      var compareAvailable = environment.CompareAvailable !== false && environment.compareAvailable !== false;
      var scheduledAnalysis = environment.ScheduledAnalysis || environment.scheduledAnalysis;
      var compareStatus = String(environment.CompareStatus || environment.compareStatus || '');
      var compareAt = shortDate(environment.CompareAt || environment.compareAt);
      var compareUrl = environment.CompareUrl || environment.compareUrl;
      var environmentJobs = jobs.filter(function (job) { return (job.Environment || job.environment) === environmentName; });
      var stateClass = failures.length ? 'is-failed' : pending ? 'is-pending' : latest ? 'is-healthy' : 'is-empty';
      var stateIconName = failures.length ? 'dismiss' : pending ? 'clock' : latest ? 'check' : 'info';
      if (isDevelopment) {
        stateClass = 'is-healthy';
        stateIconName = 'check';
      }
      var currentItem = failures.length ? failures[0] : pending ? (pendingDeployments[0] || null) : latest;
      var currentLabel = currentItem ? getDashboardBuildLabel(currentItem) : '';
      var currentTime = currentItem ? shortDate(currentItem.CreatedAt || currentItem.createdAt) : '';
      var latestSuccessLabel = latest ? getDashboardBuildLabel(latest) : '';
      var availableLabel = (!isDevelopment && latestSuccessfulLabel && latestSuccessfulLabel !== latestSuccessLabel) ? latestSuccessfulLabel : '';
      var compareStatusClass = compareStatus === 'failed' ? 'is-failed' : compareStatus === 'running' ? 'is-running' : compareStatus === 'succeeded' ? 'is-succeeded' : '';
      var compareStatusLabel = compareStatus === 'failed' ? 'failed' : compareStatus === 'running' ? 'running' : compareStatus === 'succeeded' ? 'succeeded' : compareStatus;
      var compareText = compareStatus
        ? 'Last analysis: ' + (compareUrl ? '<a href="' + escapeAttribute(safeUrl(compareUrl)) + '" target="_blank" rel="noreferrer noopener" class="' + compareStatusClass + '">' + escapeHtml(compareStatusLabel) + '</a>' : '<span class="' + compareStatusClass + '">' + escapeHtml(compareStatusLabel) + '</span>') + (compareAt ? ' · ' + escapeHtml(compareAt) : '')
        : 'Not analyzed yet';
      var refreshAction = !isDevelopment && compareAvailable
        ? '<button class="dashboard-icon-action" type="button" title="Run environment analysis" data-dashboard-action="compare" data-dashboard-branch="' + escapeAttribute(branchName) + '" data-dashboard-environment="' + escapeAttribute(environmentName) + '">' + icon('refresh') + '</button>'
        : '';
      var settingsAction = renderSettingsButton(branchName, environmentName, isDevelopment);
      var pendingApprove = '';
      if (pending) {
        var firstPending = pendingDeployments[0] || {};
        var runId = firstPending.RunId || firstPending.runId || '';
        var environmentId = firstPending.EnvironmentId || firstPending.environmentId || '';
        var approvalId = environment.ApprovalId || environment.approvalId || '';
        var canApprove = (isAzureDevOps && approvalId && runId) || (isGitHub && runId && environmentId);
        if (canApprove) {
          pendingApprove = '<button class="dashboard-approve-button" type="button" data-dashboard-action="approve" data-dashboard-branch="' + escapeAttribute(branchName) + '" data-dashboard-environment="' + escapeAttribute(environmentName) + '" data-dashboard-run-id="' + escapeAttribute(runId) + '" data-dashboard-environment-id="' + escapeAttribute(environmentId) + '" data-dashboard-approval-id="' + escapeAttribute(approvalId) + '">' + icon('check') + 'Approve</button>';
        }
      }
      var developmentActions = '';
      if (isDevelopment) {
        developmentActions = ['EXPORT', 'IMPORT'].map(function (operation) {
          var actionJob = environmentJobs.filter(function (job) { return String(job.Name || job.name || '').toUpperCase() === operation; })[0];
          var actionStatus = actionJob ? String(actionJob.Status || actionJob.status || '').toLowerCase() : '';
          var actionClass = actionStatus === 'failed' || actionStatus === 'failure' || actionStatus === 'canceled' ? ' is-failed' : actionStatus === 'success' || actionStatus === 'completed' ? ' is-success' : actionStatus ? ' is-running' : '';
          var actionIcon = actionStatus ? '<span class="dashboard-status-spinner" aria-hidden="true"></span>' : icon(operation === 'EXPORT' ? 'export' : 'import');
          return '<button class="dashboard-env-action' + actionClass + '" type="button" data-dashboard-action="' + operation.toLowerCase() + '" data-dashboard-environment="' + escapeAttribute(environmentName) + '" data-dashboard-branch="' + escapeAttribute(branchName) + '">' + actionIcon + operation + (actionStatus ? ' · ' + escapeHtml(actionStatus) : '') + '</button>';
        }).join('');
      }
      var runningJobs = environmentJobs.filter(function (job) {
        var jobName = String(job.Name || job.name || '').toUpperCase();
        var jobStatus = String(job.Status || job.status || '').toLowerCase();
        return jobName !== 'EXPORT' && jobName !== 'IMPORT' && !(jobName === 'DEPLOY' && jobStatus === 'waiting');
      }).map(renderJob).join('');
      var statusText = isDevelopment
        ? 'Development environment'
        : (failures.length ? 'Failed' : pending ? 'Pending approval' : latest ? 'Healthy' : 'Not deployed') +
          (currentLabel ? ' · ' + currentLabel : '') + (currentTime ? ' · ' + currentTime : '');
      var detailText = isDevelopment
        ? 'Exports and imports'
        : compareText + (scheduledAnalysis ? ' · Daily analysis' : '');
      return '<article class="dashboard-env-card ' + stateClass + '">' +
        '<div class="dashboard-env-card-header">' +
        renderStatusCircle(stateClass, stateIconName) +
        '<div class="dashboard-env-card-title"><strong>' + escapeHtml(environmentName) + '</strong>' +
        (availableLabel ? '<span class="dashboard-env-available">' + icon('arrow-up') + ' ' + escapeHtml(availableLabel) + ' available</span>' : '') + '</div>' +
        '<div class="dashboard-env-card-actions">' + refreshAction + settingsAction + '</div>' +
        '</div>' +
        '<div class="dashboard-env-card-status">' + escapeHtml(statusText) + '</div>' +
        '<div class="dashboard-env-card-detail">' + detailText + '</div>' +
        (runningJobs ? '<div class="dashboard-env-card-running">' + runningJobs + '</div>' : '') +
        ((pendingApprove || developmentActions) ? '<div class="dashboard-env-card-footer">' + pendingApprove + developmentActions + '</div>' : '') +
        '</article>';
    };

    var branchHtml = branches.map(function (branch) {
      var branchName = branch.Name || branch.name || '';
      var commits = asArray(branch.Commits || branch.commits);
      var environments = asArray(branch.Environments || branch.environments);
      var jobs = asArray(branch.RunningJobs || branch.runningJobs);
      var buildView = getDashboardBuildRows(branch);
      var latestSuccessfulBuild = buildView.builds.filter(function (build) { return build.status === 'success'; })[0] || null;
      var latestSuccessfulLabel = latestSuccessfulBuild ? latestSuccessfulBuild.label : '';
      var branchJobsHtml = jobs.filter(function (job) {
        return !(job.Environment || job.environment);
      }).map(renderJob).join('');
      var branchJobs = branchJobsHtml
        ? '<div class="dashboard-running-bar"><span class="dashboard-section-meta">Running</span>' + branchJobsHtml + '</div>'
        : '';
      var ahead = Number(branch.AheadBy || branch.aheadBy || 0);
      var behind = Number(branch.BehindBy || branch.behindBy || 0);
      var compareUrl = branch.CompareUrl || branch.compareUrl;
      var divergenceHtml = compareUrl
        ? '<a class="dashboard-divergence" href="' + escapeAttribute(safeUrl(compareUrl)) + '" target="_blank" rel="noreferrer noopener" title="Compare with the default branch">+' + ahead + ' / -' + behind + '</a>'
        : '';
      var pullRequest = branch.PullRequest || branch.pullRequest;
      var checkStatus = pullRequest ? (pullRequest.CheckStatus || pullRequest.checkStatus || 'pending') : '';
      var checkStatusLabel = checkStatus === 'success' ? 'checks passing' : checkStatus === 'failed' ? 'checks failing' : checkStatus === 'pending' ? 'checks pending' : 'check status unknown';
      var pullRequestNumber = pullRequest ? (pullRequest.Number || pullRequest.number || '') : '';
      var prHtml = pullRequest
        ? '<span class="dashboard-pr-badge dashboard-pr-' + escapeAttribute(checkStatus) + '">' +
          '<a href="' + escapeAttribute(safeUrl(pullRequest.Url || pullRequest.url)) + '" aria-label="PR #' + escapeAttribute(pullRequestNumber) + ', ' + escapeAttribute(checkStatusLabel) + '" target="_blank" rel="noreferrer noopener">' + icon('pull-request') + 'PR #' + escapeHtml(pullRequestNumber) + ' · ' + escapeHtml(checkStatusLabel) + (pullRequest.Draft || pullRequest.draft ? ' · draft' : '') + '</a></span>'
        : branch.CreatePullRequestUrl || branch.createPullRequestUrl
          ? '<a class="dashboard-create-pr" href="' + escapeAttribute(safeUrl(branch.CreatePullRequestUrl || branch.createPullRequestUrl)) + '" target="_blank" rel="noreferrer noopener">' + icon('pull-request') + 'Create PR</a>'
          : '';
      var environmentCards = environments.map(function (environment) {
        return renderEnvironmentCard(branchName, environment, jobs, latestSuccessfulLabel);
      }).join('');
      var environmentSection = '<div class="dashboard-env-grid">' +
        (environmentCards || '<p class="dashboard-empty">No environments are configured for this branch.</p>') + '</div>';
      var commitSection = renderCommitSection(commits);
      var releaseSection = dashboardViewIsRelease ? renderDashboardReleaseView(branch, buildView) : '';
      var branchContent = dashboardViewIsRelease ? releaseSection : commitSection;
      var branchSummaryParts = [countLabel(environments.length, 'environment')];
      if (commits.length) { branchSummaryParts.push(countLabel(commits.length, 'recent commit')); }
      return '<article class="dashboard-branch-lane"' +
        (branchMatchesFilter(branch) ? '' : ' hidden') +
        ' data-dashboard-branch-name="' + escapeAttribute(branchName) + '">' +
        '<div class="dashboard-lane-bar"><div class="dashboard-lane-title">' +
        '<span class="dashboard-branch-icon">' + icon('branch') + '</span>' +
        (branch.Url || branch.url ? '<a class="dashboard-branch-link" href="' + escapeAttribute(safeUrl(branch.Url || branch.url)) + '" target="_blank" rel="noreferrer noopener"><h2>' + escapeHtml(branchName) + '</h2></a>' : '<h2>' + escapeHtml(branchName) + '</h2>') +
        divergenceHtml + '<span class="dashboard-section-meta">' + escapeHtml(branchSummaryParts.join(' · ')) + '</span></div>' +
        '<div class="dashboard-lane-actions">' + prHtml + renderSettingsButton(branchName, '', false) + '</div></div>' +
        branchJobs + environmentSection + branchContent + '</article>';
    }).join('');

    var dashboardErrorHtml = prompt.error
      ? '<div class="field-error" role="alert">' + escapeHtml(prompt.error) + '</div>'
      : '';
    var unmappedApprovals = approvals.filter(function (approval) {
      return !(approval.Branch || approval.branch) || !(approval.Environment || approval.environment);
    });
    var approvalHtml = unmappedApprovals.length
      ? '<div class="dashboard-unmapped-approvals">' + icon('info') + '<div><strong>Pending approvals without a unique environment</strong>' +
        unmappedApprovals.map(function (approval) {
          var approvalUrl = approval.Url || approval.url;
          return '<span>' + escapeHtml(approval.Status || approval.status || 'Pending approval') +
            (approvalUrl ? ' · <a href="' + escapeAttribute(safeUrl(approvalUrl)) + '" target="_blank" rel="noreferrer noopener">Open run</a>' : '') + '</span>';
        }).join('') + '</div></div>'
      : '';
    var actions = asArray(prompt.actions).map(function (action) {
      var isRefresh = action.id === 'refresh';
      var classes = isRefresh ? 'btn btn-primary' : 'btn btn-secondary';
      var label = isRefresh ? 'Refresh' : (action.label || 'Return to setup');
      var actionIcon = isRefresh ? 'refresh' : 'arrow-left';
      return '<button class="' + classes + '" type="button" data-dashboard-action="' + escapeAttribute(action.id) + '">' + icon(actionIcon) + escapeHtml(label) + '</button>';
    }).join('');
    var branchCountLabel = normalizedBranchFilter
      ? visibleBranchCount + ' of ' + branches.length + ' branches'
      : countLabel(branches.length, 'branch');
    var subtitleParts = [
      '<span>' + icon('repo') + escapeHtml(providerLabel) + '</span>',
      '<span id="dashboard-branch-count">' + icon('branch') + '<span class="dashboard-branch-count-text">' + escapeHtml(branchCountLabel) + '</span></span>'
    ];
    if (approvals.length) {
      subtitleParts.push('<span>' + icon('clock') + countLabel(approvals.length, 'pending approval') + '</span>');
    }
    if (retrievedAt) {
      subtitleParts.push('<span>' + icon('clock') + 'Updated ' + escapeHtml(retrievedAt) + '</span>');
    }
    var viewSwitch = '<div class="dashboard-view-switch" role="group" aria-label="View dashboard by">' +
      '<span class="dashboard-view-label">View by</span>' +
      '<button class="dashboard-view-option' + (dashboardViewMode === 'environment' ? ' is-active' : '') + '" type="button" data-dashboard-view="environment" aria-pressed="' + (dashboardViewMode === 'environment' ? 'true' : 'false') + '">Environment</button>' +
      '<button class="dashboard-view-option' + (dashboardViewMode === 'release' ? ' is-active' : '') + '" type="button" data-dashboard-view="release" aria-pressed="' + (dashboardViewMode === 'release' ? 'true' : 'false') + '">Release</button>' +
      '</div>';
    var filterControl = '<div class="dashboard-filter"><div class="search-control">' + icon('search', 'search-icon') +
      '<input id="dashboard-branch-filter" class="search-input" type="search" placeholder="Filter branches" aria-label="Filter branches" value="' + escapeAttribute(dashboardBranchFilter) + '">' +
      '<button class="search-clear" type="button" data-dashboard-clear-filter' + (normalizedBranchFilter ? '' : ' hidden') + '>Clear</button></div></div>';
    var noBranchResults = '<p id="dashboard-no-branch-results" class="field-hint"' +
      (normalizedBranchFilter && visibleBranchCount === 0 ? '' : ' hidden') + '>No branches match this filter.</p>';
    var idleStatus = 'Up to date · refreshes every 30 seconds';
    dashboardHeaderTitle.textContent = dashboardTitleText;
    dashboardHeaderPreview.hidden = !previewTitleMatch;
    dashboardHeaderSlot.hidden = false;
    dashboardHeaderActions.innerHTML = actions;
    dashboardHeaderActions.hidden = false;
    scheduleDashboardRefresh();
    return '<section class="dashboard-shell">' +
      '<h1 class="sr-only">' + escapeHtml(dashboardTitleText) + (previewTitleMatch ? ' PREVIEW' : '') + '</h1>' +
      dashboardErrorHtml +
      '<p class="dashboard-subtitle dashboard-subtitle-row">' + subtitleParts.join('') + '</p>' +
      '<div class="dashboard-statusline" data-idle-text="' + escapeAttribute(idleStatus) + '" role="status" aria-live="polite" aria-busy="false"><span class="dashboard-status-indicator" aria-hidden="true"></span><span class="dashboard-status-text">' + escapeHtml(idleStatus) + '</span></div>' +
      '<div class="dashboard-controls">' + viewSwitch + filterControl + '</div>' +
      '<div class="dashboard-board">' + (branchHtml || '<p class="dashboard-empty">No configured branches were found.</p>') + '</div>' +
      noBranchResults +
      approvalHtml +
      '</section>';
  }

  function renderWizard(wizard, state) {
    var steps = asArray(wizard.steps);
    var menuActions = asArray(wizard.menuActions);
    var blockingSteps = asArray(wizard.blockingSteps);
    var actions = asArray(wizard.actions);
    var cards = steps.map(function (step) {
      var classes = 'step-card';
      if (step.complete) { classes += ' is-complete'; }
      if (step.active) { classes += ' is-active'; }
      if (step.status === 'warning') { classes += ' is-warning'; }
      if (step.status === 'locked') { classes += ' is-locked'; }
      if (step.status === 'blocked') { classes += ' is-blocked'; }
      var subitems = asArray(step.subItems);
      if (subitems.length) { classes += ' has-subitems'; }
      var subitemTree = subitems.length
        ? '<div class="step-subitems">' + renderSubItemTree(buildSubItemTree(subitems), 0, step.index) + '</div>'
        : '';
      return '<article class="' + classes + '" aria-labelledby="step-title-' + step.index + '">' +
        '<button class="step-card-main" type="button" data-wizard-step="' + step.index + '">' +
        '<span class="step-index">' + (step.status === 'warning' ? icon('warning') : step.complete ? icon('check') : escapeHtml(String(step.index + 1).padStart(2, '0'))) + '</span>' +
        '<span class="step-main"><span class="step-title-row"><span class="step-title" id="step-title-' + step.index + '">' + escapeHtml(step.name) + '</span>' +
        (step.statusLabel ? '<span class="step-badge">' + escapeHtml(step.statusLabel) + '</span>' : '') + '</span>' +
        (step.help ? '<span class="step-help">' + escapeHtml(step.help) + '</span>' : '') +
        (step.note ? '<span class="step-note">' + escapeHtml(step.note) + '</span>' : '') +
        (step.warning ? '<span class="step-warning">' + escapeHtml(step.warning) + '</span>' : '') +
        (step.summary ? '<span class="step-summary">' + escapeHtml(step.summary) + '</span>' : '') +
        '</span></button>' + subitemTree + '</article>';
    }).join('');

    var menuActionButtons = menuActions.map(function (action) {
      var disabled = action.enabled ? '' : ' disabled aria-disabled="true"';
      var title = action.reason ? ' title="' + escapeAttribute(action.reason) + '"' : '';
      return '<button class="btn btn-secondary wizard-menu-action" type="button" data-wizard-step="' + action.index + '"' + disabled + title + '>' +
        icon('dashboard') + escapeHtml(action.label) + '</button>';
    }).join('');
    var menuActionBar = menuActions.length
      ? '<div class="wizard-menu-actions" role="group" aria-label="Optional setup actions">' + menuActionButtons + '</div>'
      : '';
    var menuActionReasons = menuActions.filter(function (action) { return action.reason; }).map(function (action) {
      return '<span class="wizard-menu-action-reason">' + escapeHtml(action.reason) + '</span>';
    }).join('');
    var menuActionReasonRow = menuActionReasons
      ? '<div class="wizard-menu-action-reasons">' + menuActionReasons + '</div>'
      : '';

    var actionButtons = actions.map(function (action) {
      var classes = 'btn ' + (action.kind === 'primary' ? 'btn-primary' : action.kind === 'danger' ? 'btn-danger' : action.kind === 'secondary' ? 'btn-secondary' : 'btn-ghost');
      var disabled = action.enabled ? '' : ' disabled aria-disabled="true"';
      return '<button class="' + classes + '" type="button" data-wizard-action="' + escapeAttribute(action.id) + '"' + disabled + '>' + escapeHtml(action.label) + '</button>';
    }).join('');

    var previewAction = actions.find(function (action) { return action.id === 'preview'; });
    var applyAction = actions.find(function (action) { return action.id === 'apply'; });
    var readinessMessage = '';
    if (previewAction) {
      readinessMessage = blockingSteps.length
        ? 'Complete ' + blockingSteps.join(', ') + ' to enable Preview and Apply.'
        : applyAction && applyAction.enabled
          ? 'Nothing is blocking Preview or Apply.'
          : 'Nothing is blocking Preview. Preview your changes before applying.';
    }
    var readiness = readinessMessage
      ? '<p class="wizard-readiness" role="status">' + escapeHtml(readinessMessage) + '</p>'
      : '';
    var warnings = asArray(wizard.warnings);
    var warningSummary = warnings.length
      ? '<aside class="wizard-warnings" aria-label="Warnings before Preview"><p class="block-title">Warnings to review before Preview</p><ul>' +
        warnings.map(function (warning) { return '<li>' + escapeHtml(warning) + '</li>'; }).join('') +
        '</ul></aside>'
      : '';

    var dashboardLink = state && state.app ? '' : '';
    stage.innerHTML = '<div class="stage-inner"><section class="card"><div class="wizard-head"><p class="eyebrow">Guided setup</p><div class="wizard-title-row"><h1>' + escapeHtml(wizard.title) + '</h1>' +
      menuActionBar + '</div>' + menuActionReasonRow + '</div>' +
      (wizard.notice ? '<div class="notice' + (wizard.noticeTone === 'error' ? ' is-error' : '') + '">' + escapeHtml(wizard.notice) + '</div>' : '') +
      '<div class="step-grid">' + cards + '</div>' + dashboardLink + readiness + warningSummary +
      '<div class="action-bar">' + actionButtons + '</div></section></div>';
    currentRenderSignature = 'wizard:' + JSON.stringify(wizard);
    var firstCard = stage.querySelector('.step-card-main');
    if (firstCard) {
      firstCard.focus({ preventScroll: true });
    }
  }

  function renderWorking(state) {
    var existingOutput = stage.querySelector('.working-output');
    var outputIsOpen = existingOutput ? existingOutput.open : false;
    stage.innerHTML = '<div class="stage-inner stage-inner-working"><section class="card hero-card working-card">' +
      '<p class="eyebrow">' + escapeHtml(state.app || 'ALM4Dataverse setup') + '</p>' +
      '<h1>' + escapeHtml(state.section || 'Preparing setup') + '</h1>' +
      '<div class="thinking working-status" role="status" aria-live="polite">' +
      '<svg class="busy-spinner" viewBox="0 0 48 48" aria-hidden="true">' +
      '<circle class="busy-spinner-track" cx="24" cy="24" r="19"></circle>' +
      '<circle class="busy-spinner-arc" cx="24" cy="24" r="19"></circle>' +
      '</svg><span class="working-latest-output" id="working-latest-output"></span></div>' +
      '<details class="working-output"' + (outputIsOpen ? ' open' : '') + '>' +
      '<summary class="working-output-head"><span>Console output</span><span class="working-output-toggle">' + (outputIsOpen ? 'Hide details' : 'Show details') + '</span></summary>' +
      '<div class="working-output-log" id="working-output-log" role="log" aria-live="polite"></div></details>' +
      '</section></div>';
    var outputDetails = stage.querySelector('.working-output');
    outputDetails.addEventListener('toggle', function () {
      var toggle = outputDetails.querySelector('.working-output-toggle');
      if (toggle) {
        toggle.textContent = outputDetails.open ? 'Hide details' : 'Show details';
      }
    });
    updateWorkingStatusLine(state);
    updateWorkingOutput(state.activity);
  }

  function getWorkingRenderSignature(state) {
    return 'working:' + (state.section || '') + ':' + (promptBusy ? 'pending' : state.busy ? 'busy' : 'idle');
  }

  function updateWorkingStatusLine(state) {
    var line = document.getElementById('working-latest-output');
    if (!line) {
      return;
    }
    var entries = asArray(state.activity);
    var latest = entries.length ? entries[entries.length - 1] : null;
    var message = latest && latest.text ? latest.text : state.busy || 'Working on the next step...';
    line.textContent = message;
    line.title = message;
  }

  function updateWorkingOutput(entries) {
    var log = document.getElementById('working-output-log');
    if (!log) {
      return;
    }
    entries = asArray(entries).slice(-14);
    if (!entries.length) {
      log.innerHTML = '<div class="working-output-empty">Waiting for console output...</div>';
      return;
    }
    var initialized = log.getAttribute('data-initialized') === 'true';
    var wasNearBottom = log.scrollTop + log.clientHeight >= log.scrollHeight - 24;
    log.innerHTML = entries.map(function (entry) {
      var tone = entry.tone || 'info';
      return '<div class="log-entry is-' + escapeHtml(tone) + '">' +
        '<span class="log-time">' + escapeHtml(entry.time || '') + '</span>' +
        '<span class="log-text">' + escapeHtml(entry.text || '') + '</span>' +
        '</div>';
    }).join('');
    if (!initialized || wasNearBottom) {
      log.scrollTop = log.scrollHeight;
    }
    log.setAttribute('data-initialized', 'true');
  }

  function focusStage(prompt) {
    var element = null;
    if (prompt.kind === 'text' || prompt.kind === 'secret' || prompt.kind === 'multiline') {
      element = stage.querySelector('#prompt-value');
    } else if (prompt.kind === 'menu') {
      element = stage.querySelector('#choice-filter') || stage.querySelector('[data-choice]');
    } else if (prompt.kind === 'multiselect') {
      element = stage.querySelector('[data-multi-choice]') || stage.querySelector('[data-multi-submit]');
    } else if (prompt.kind === 'browse') {
      element = stage.querySelector('#browse-filter') || stage.querySelector('.browse-tile') || stage.querySelector('[data-browse-use]');
    } else if (prompt.kind === 'review') {
      element = stage.querySelector('[data-review-done]');
    } else if (prompt.kind === 'reviewItem') {
      element = stage.querySelector('[data-review-item-close]');
    } else if (prompt.kind === 'diff') {
      element = stage.querySelector('[data-diff-close]');
    } else if (prompt.kind === 'error') {
      element = stage.querySelector('[data-error-option]');
    } else if (prompt.kind === 'complete') {
      element = stage.querySelector('.btn-primary');
      if (!completionAcknowledged) {
        completionAcknowledged = true;
        window.setTimeout(function () {
          postAction({ action: 'complete', operation: 'ack' }, true);
        }, 650);
      }
    } else if (prompt.kind === 'stopped') {
      if (!completionAcknowledged) {
        completionAcknowledged = true;
        window.setTimeout(function () {
          postAction({ action: 'stopped', operation: 'ack' }, true);
        }, 500);
      }
    }
    if (element && typeof element.focus === 'function') {
      element.focus({ preventScroll: true });
      if (prompt.kind === 'text' && element.value && typeof element.select === 'function') {
        element.select();
      }
    }
  }

  function submitChoice(index) {
    postAction({ action: 'choose', value: index });
  }

  function submitRowAction(index, action) {
    postAction({ action: 'rowAction', value: index, rowAction: action });
  }

  function openDashboardActionDialog(operation, branchName, branchCommits) {
    if (dashboardRefreshTimer) {
      window.clearTimeout(dashboardRefreshTimer);
      dashboardRefreshTimer = null;
    }
    dashboardActionDialogOpen = true;
    return new Promise(function (resolve) {
      var dialog = document.createElement('dialog');
      var isImport = operation === 'import';
      var commits = Array.isArray(branchCommits) ? branchCommits : [];
      var defaultValue = isImport
        ? (commits[0] && (commits[0].Id || commits[0].id) || '')
        : 'Dashboard export for ' + (branchName || 'this branch');
      var commitOptions = commits.map(function (commit) {
        var commitId = commit.Id || commit.id || '';
        var commitMessage = commit.Message || commit.message || 'Commit ' + commitId;
        return '<option value="' + escapeAttribute(commitId) + '">' + escapeHtml(commitId + ' · ' + commitMessage) + '</option>';
      }).join('');
      dialog.className = 'dashboard-action-dialog';
      dialog.innerHTML = '<form method="dialog">' +
        '<h2>' + (isImport ? 'IMPORT from ' : 'EXPORT from ') + escapeHtml(branchName || 'branch') + '</h2>' +
        '<p>' + (isImport ? 'Choose the commit to import.' : 'Enter the commit message for the export.') + '</p>' +
        '<label>' + (isImport ? 'Commit' : 'Commit message') +
        (isImport
          ? '<select name="parameter" required>' + commitOptions + '</select>'
          : '<input name="parameter" type="text" required value="' + escapeAttribute(defaultValue) + '">') +
        '</label><menu><button type="button" class="btn btn-secondary" data-dashboard-dialog-cancel>Cancel</button>' +
        '<button type="submit" class="btn btn-primary">Run ' + operation.toUpperCase() + '</button></menu></form>';
      document.body.appendChild(dialog);
      var settled = false;
      var finish = function (value) {
        if (settled) {
          return;
        }
        settled = true;
        dialog.close();
        dialog.remove();
        dashboardActionDialogOpen = false;
        if (value === null) {
          scheduleDashboardRefresh();
        }
        resolve(value);
      };
      dialog.querySelector('[data-dashboard-dialog-cancel]').addEventListener('click', function () {
        finish(null);
      });
      dialog.querySelector('form').addEventListener('submit', function (event) {
        event.preventDefault();
        var value = dialog.querySelector('[name="parameter"]').value.trim();
        if (value) {
          finish(value);
        }
      });
      dialog.addEventListener('cancel', function (event) {
        event.preventDefault();
        finish(null);
      });
      dialog.addEventListener('keydown', function (event) {
        if (event.key === 'Escape') {
          event.preventDefault();
          finish(null);
        }
      });
      dialog.showModal();
      dialog.querySelector('[name="parameter"]').focus();
    });
  }

  var copilotState = {};
  var copilotOpen = false;
  var copilotRenderKey = '';
  var copilotSending = false;
  var copilotAgentLocalStopped = false;
  var copilotAgentAutoPlanId = '';
  var copilotAgentContinueWake = -1;

  function postCopilotAction(payload, includePromptId, force) {
    if (copilotSending && !force) {
      return;
    }
    var body = Object.assign({ action: 'copilot' }, payload);
    if (includePromptId && currentPromptId) {
      body.id = currentPromptId;
    }
    if (!force) {
      copilotSending = true;
    }
    fetch('api/action?token=' + encodeURIComponent(token), {
      method: 'POST',
      cache: 'no-store',
      headers: {
        'Content-Type': 'application/json',
        'X-Setup-Token': token
      },
      body: JSON.stringify(body)
    }).then(function (response) {
      if (!response.ok) {
        throw new Error('Setup did not accept the assistant request (HTTP ' + response.status + ').');
      }
      scheduleTick(60);
    }).catch(function (error) {
      if (!force) {
        copilotSending = false;
      }
      copilotRenderKey = '';
      renderCopilotPane(copilotState);
      showToast(error && error.message ? error.message : 'Could not reach the assistant.');
    });
  }

  function copilotAgentBarHtml(state) {
    if (!state || !state.agentActive) {
      return '';
    }
    var label = state.agentPaused && state.agentPausedReason
      ? state.agentPausedReason
      : (state.agentWaiting ? 'Agent ready to continue' : 'Agent running');
    if (copilotAgentLocalStopped) {
      label = 'Stopping agent after the current operation...';
    }
    return '<div class="copilot-agent-bar"><span>' + escapeHtml(label) + '</span>' +
      '<button class="btn" type="button" data-copilot-action="stop-agent"' + (copilotAgentLocalStopped ? ' disabled' : '') + '>' +
      (copilotAgentLocalStopped ? 'Stopping...' : 'Stop') + '</button></div>';
  }

  function driveCopilotAgent(state, fullState) {
    if (!state || !state.agentActive) {
      copilotAgentAutoPlanId = '';
      copilotAgentContinueWake = -1;
      if (!state || state.status !== 'busy') {
        copilotAgentLocalStopped = false;
      }
      return;
    }
    if (copilotAgentLocalStopped) {
      return;
    }
    if (state.plan) {
      var plan = state.plan;
      var planKey = String(plan.id || '');
      if (plan.autoRun === true && planKey && copilotAgentAutoPlanId !== planKey) {
        copilotAgentAutoPlanId = planKey;
        var planSteps = Array.isArray(plan.steps) ? plan.steps : [];
        postCopilotAction({
          operation: 'execute',
          planToken: plan.id,
          steps: planSteps.map(function (item) { return { actionId: item.actionId }; }),
          confirmedRiskStepIds: [],
          confirmedFileEditPaths: []
        }, true);
      }
      return;
    }
    if (state.agentWaiting === true && !state.agentPaused && state.status === 'ready' &&
        fullState && !fullState.busy && !fullState.finished && (fullState.prompt || fullState.wizard)) {
      var wake = Number(state.agentWakeId) || 0;
      if (copilotAgentContinueWake !== wake) {
        copilotAgentContinueWake = wake;
        postCopilotAction({ operation: 'agent-continue' }, false);
      }
    }
  }

  function copilotPlanHtml(plan, planNote) {
    var actionSteps = plan && Array.isArray(plan.steps) ? plan.steps : [];
    var fileEdits = plan && Array.isArray(plan.fileEdits) ? plan.fileEdits : [];
    var screenChoice = plan && plan.promptChoice && typeof plan.promptChoice === 'object' ? plan.promptChoice : null;
    if (!plan || (!actionSteps.length && !fileEdits.length && !screenChoice)) {
      return '';
    }
    var steps = actionSteps.map(function (step, index) {
      var risk = step.requiresConfirmation || step.risk === 'high';
      return '<div class="copilot-plan-step' + (risk ? ' risk' : '') + '">' +
        '<span class="copilot-step-n">' + (index + 1) + '</span>' +
        '<div><strong>' + escapeHtml(step.title || step.actionId || 'Step') + '</strong>' +
        '<span>' + escapeHtml(step.summary || '') + '</span>' +
        (continuePlanNote(step) ? '<span>' + escapeHtml(continuePlanNote(step)) + '</span>' : '') +
        '</div></div>';
    }).join('');
    var choiceStep = screenChoice
      ? '<div class="copilot-plan-step">' +
        '<span class="copilot-step-n">' + (actionSteps.length + 1) + '</span>' +
        '<div><strong>' + escapeHtml(screenChoice.title || 'Answer setup screen') + '</strong>' +
        '<span>' + escapeHtml(screenChoice.summary || '') + '</span>' +
        (screenChoice.reason ? '<span>' + escapeHtml(screenChoice.reason) + '</span>' : '') +
        '</div></div>'
      : '';
    var fileOffset = actionSteps.length + (screenChoice ? 1 : 0);
    var fileSteps = fileEdits.map(function (edit, index) {
      return '<div class="copilot-plan-step risk">' +
        '<span class="copilot-step-n">' + (fileOffset + index + 1) + '</span>' +
        '<div><strong>' + escapeHtml(edit.title || ((edit.change === 'create' ? 'Create' : 'Update') + ' repository file ' + (edit.path || ''))) + '</strong>' +
        '<span>' + escapeHtml(edit.summary || '') + '</span>' +
        (edit.reason ? '<span>' + escapeHtml(edit.reason) + '</span>' : '') +
        '</div></div>';
    }).join('');
    var highRisk = actionSteps.some(function (step) { return step.requiresConfirmation || step.risk === 'high'; }) ||
      fileEdits.some(function (edit) { return edit.requiresConfirmation !== false; });
    return '<div class="copilot-plan">' +
      '<div class="copilot-plan-head"><span>Proposed plan</span><span class="copilot-plan-badge">Needs approval</span></div>' +
      steps + choiceStep + fileSteps +
      (plan.summary ? '<div class="copilot-plan-note">' + escapeHtml(plan.summary) + '</div>' : '') +
      (highRisk ? '<div class="copilot-plan-note risk">High-risk steps and repository file edits ask for their own confirmation before they run.</div>' : '') +
      (planNote ? '<div class="copilot-plan-note risk">' + escapeHtml(planNote) + '</div>' : '') +
      '<div class="copilot-plan-actions">' +
      '<button class="btn btn-primary" type="button" data-copilot-action="approve">Approve plan</button>' +
      '<button class="copilot-link" type="button" data-copilot-action="dismiss-plan">Dismiss</button>' +
      '</div></div>';
  }

  function continuePlanNote(step) {
    if (!step || !step.reason) {
      return '';
    }
    return step.reason;
  }

  function copilotMessagesHtml(messages) {
    if (!messages || !messages.length) {
      return '';
    }
    return '<div class="copilot-messages">' + messages.map(function (message) {
      var kind = String(message.kind || 'message');
      var text = String(message.text || '');
      if (kind === 'action') {
        var label = 'Action';
        var detail = text;
        var prefixes = [
          [/^Agent action:\s*/i, 'Agent action'],
          [/^Completed the approved plan:\s*/i, 'Plan completed'],
          [/^Approved plan step accepted:\s*/i, 'Plan step']
        ];
        for (var index = 0; index < prefixes.length; index++) {
          if (prefixes[index][0].test(detail)) {
            label = prefixes[index][1];
            detail = detail.replace(prefixes[index][0], '');
            break;
          }
        }
        return '<div class="copilot-msg action" data-message-kind="action">' +
          '<span class="copilot-event-icon" aria-hidden="true"><svg class="icon"><use href="#icon-check"></use></svg></span>' +
          '<div class="copilot-action-body"><span class="copilot-action-label">' + escapeHtml(label) + '</span>' +
          '<span>' + escapeHtml(detail) + '</span></div></div>';
      }
      if (kind === 'warning' || kind === 'error') {
        return '<div class="copilot-msg ' + kind + '" data-message-kind="' + kind + '">' +
          '<span class="copilot-event-icon" aria-hidden="true"><svg class="icon"><use href="#icon-warning"></use></svg></span>' +
          '<span>' + escapeHtml(text) + '</span></div>';
      }
      var role = message.role === 'user' ? 'user' : 'assistant';
      return '<div class="copilot-msg ' + role + '">' + escapeHtml(text) + '</div>';
    }).join('') + '</div>';
  }

  function copilotModelPickerHtml(state) {
    if (!state || state.status !== 'ready') {
      return '';
    }
    if (state.modelSource === 'byok') {
      var title = state.byokHost ? ' title="BYOK endpoint: ' + escapeAttribute(state.byokHost) + '"' : '';
      return '<div class="copilot-model-picker"' + title + '>' +
        '<svg class="icon" aria-hidden="true"><use href="#icon-model"></use></svg>' +
        '<input id="copilot-byok-model" type="text" value="' + escapeAttribute(state.byokModel || '') + '" placeholder="your-model" aria-label="BYOK model" autocomplete="off" spellcheck="false">' +
        '<button class="copilot-model-apply" type="button" data-copilot-action="set-byok-model" aria-label="Apply BYOK model" title="Apply BYOK model"><svg class="icon" aria-hidden="true"><use href="#icon-check"></use></svg></button>' +
        '</div>';
    }
    var models = Array.isArray(state.models) ? state.models : [];
    var selected = state.selectedModel || '';
    if (models.length && !models.some(function (model) { return model && model.id === selected; })) {
      selected = models[0].id;
    }
    var options = models.length
      ? models.map(function (model) {
          return '<option value="' + escapeAttribute(model.id) + '"' + (model.id === selected ? ' selected' : '') + '>' + escapeHtml(model.name || model.id) + '</option>';
        }).join('')
      : (selected
          ? '<option value="' + escapeAttribute(selected) + '" selected>' + escapeHtml(selected) + '</option>'
          : '<option value="">Default model</option>');
    return '<div class="copilot-model-picker">' +
      '<svg class="icon" aria-hidden="true"><use href="#icon-model"></use></svg>' +
      '<select id="copilot-copilot-model" aria-label="Model"' + (models.length ? '' : ' disabled') + '>' + options + '</select>' +
      '</div>';
  }

  function copilotMcpConnectionHtml(state) {
    if (state.mcpHttpUrl) {
      return '<p class="copilot-fine">HTTP endpoint (loopback only):</p>' +
        '<div class="copilot-command">' + escapeHtml(state.mcpHttpUrl) + '</div>' +
        '<p class="copilot-fine">Authorization header: <span class="copilot-inline-code">Bearer &#8226;&#8226;&#8226;&#8226;&#8226;&#8226;&#8226;&#8226;</span> ' +
        '<button type="button" class="copilot-link" style="margin-left:0" data-copilot-action="copy-mcp-token">Copy token</button></p>';
    }
    if (state.mcpHttpError) {
      return '<div class="copilot-notice">HTTP endpoint unavailable: ' + escapeHtml(state.mcpHttpError) + '</div>';
    }
    return '<div class="copilot-status">Starting the loopback HTTP endpoint...</div>';
  }

  function copilotByokFormHtml(state) {
    var baseUrl = state.byokEntryBaseUrl || '';
    var model = state.byokEntryModel || '';
    var type = String(state.byokEntryType || 'openai').toLowerCase();
    var types = [
      ['openai', 'OpenAI-compatible'],
      ['azure', 'Azure OpenAI'],
      ['anthropic', 'Anthropic'],
      ['google', 'Google']
    ];
    var typeOptions = types.map(function (entry) {
      return '<option value="' + entry[0] + '"' + (entry[0] === type ? ' selected' : '') + '>' + escapeHtml(entry[1]) + '</option>';
    }).join('');
    var keyPlaceholder = state.byokKeyStored
      ? 'Stored key is kept if left blank'
      : (state.byokHasKey ? 'Using key from environment or session' : 'Optional for local providers');
    return '<div class="copilot-byok-card">' +
      '<strong>Use your own model endpoint (BYOK)</strong>' +
      '<p>Connect directly without GitHub Copilot sign-in. Non-secret endpoint details and model are remembered for the current user; a key entered here is stored with operating-system user protection when available and never shown again. Environment-provided keys stay in memory only.</p>' +
      '<div class="copilot-byok-field"><label for="copilot-byok-base-url">Endpoint URL</label>' +
      '<input id="copilot-byok-base-url" type="url" value="' + escapeAttribute(baseUrl) + '" placeholder="https://your-endpoint.example/v1" autocomplete="off" spellcheck="false"></div>' +
      '<div class="copilot-byok-field"><label for="copilot-byok-model-input">Model</label>' +
      '<input id="copilot-byok-model-input" type="text" value="' + escapeAttribute(model) + '" placeholder="your-model" autocomplete="off" spellcheck="false"></div>' +
      '<div class="copilot-byok-fields">' +
      '<div class="copilot-byok-field"><label for="copilot-byok-api-key">API key</label>' +
      '<input id="copilot-byok-api-key" type="password" value="" placeholder="' + escapeAttribute(keyPlaceholder) + '" autocomplete="off"></div>' +
      '<div class="copilot-byok-field"><label for="copilot-byok-type">Provider type</label>' +
      '<select id="copilot-byok-type">' + typeOptions + '</select></div>' +
      '</div>' +
      '<div class="copilot-actions"><button class="btn btn-primary" type="button" data-copilot-action="use-byok">Use BYOK</button>' +
      '<button class="copilot-link" style="margin-left:0" type="button" data-copilot-action="show-byok-env">Environment variables</button></div>' +
      '<p class="copilot-fine">Or set the BYOK environment variables before starting setup to select BYOK by default.</p>' +
      '</div>';
  }

  function copilotFieldValue(id) {
    var field = document.getElementById(id);
    return field ? String(field.value || '') : '';
  }

  function renderCopilotPane(state) {
    copilotState = state || {};
    var fab = document.getElementById('copilot-fab');
    var drawer = document.getElementById('copilot-drawer');
    var body = document.getElementById('copilot-body');
    if (!fab || !drawer || !body) {
      return;
    }
    fab.hidden = !!copilotState.policyDisabled;
    var key = JSON.stringify(copilotState) + '|' + (copilotOpen ? 'open' : 'closed') + '|' + (copilotSending ? 'sending' : 'idle');
    if (key === copilotRenderKey) {
      return;
    }
    copilotRenderKey = key;
    drawer.classList.toggle('is-open', copilotOpen);
    document.body.classList.toggle('copilot-open', copilotOpen);
    drawer.setAttribute('aria-hidden', copilotOpen ? 'false' : 'true');
    fab.setAttribute('aria-expanded', copilotOpen ? 'true' : 'false');
    if (!copilotOpen) {
      return;
    }

    var status = copilotState.status || 'off';
    var messages = copilotState.messages || [];
    var notice = copilotState.notice || '';
    var html = '';

    if (status === 'disabled' || copilotState.policyDisabled) {
      html = '<h3>GitHub Copilot is disabled by policy</h3><p class="copilot-lead">This computer is configured not to run the assistant. The rest of setup works normally.</p>';
      body.innerHTML = html;
      return;
    }

    html += copilotAgentBarHtml(copilotState);

    if (status === 'off') {
      if (copilotState.mcpEnabled) {
        html += '<h3>Your own AI assistant can connect</h3>' +
          '<p class="copilot-lead">MCP access is on for this setup session. Add this loopback HTTP endpoint in your AI assistant while setup stays open:</p>' +
          copilotMcpConnectionHtml(copilotState) +
          '<div class="copilot-info"><strong>What your assistant can do</strong><ul>' +
          '<li>Read the sanitized current screen context and available action list.</li>' +
          '<li>Read existing repository text files when needed.</li>' +
          '<li>Ask setup to show a plan here for your approval, including screen choices and repository file edits.</li>' +
          '<li>It has no tool to approve or run a plan. Setup stays in control.</li>' +
          '</ul></div>' +
          copilotMessagesHtml(messages) +
          copilotPlanHtml(copilotState.plan, copilotState.planNote) +
          (copilotState.lastPlan ? '<div class="copilot-info"><strong>Last plan</strong><p>' + escapeHtml((copilotState.lastPlan.status || 'unknown') + (copilotState.lastPlan.message ? ': ' + copilotState.lastPlan.message : '')) + '</p></div>' : '') +
          '<div class="copilot-actions"><button class="btn" type="button" data-copilot-action="disable-mcp">Turn off MCP access</button>' +
          '<button class="btn" type="button" data-copilot-action="enable">Turn on built-in GitHub Copilot</button></div>' +
          '<p class="copilot-fine">Keep MCP access on only while setup is open. Use these local connection details only in your MCP client configuration, not in chat.</p>';
        body.innerHTML = html;
        return;
      }
      html += '<h3>Choose how to use AI help</h3>' +
        '<p class="copilot-lead">Both options share setup’s sanitized screen context and registered actions. GitHub Copilot can walk through ordinary setup steps for your objective and stops for operator confirmations; MCP proposals always wait for your approval.</p>' +
        '<div class="copilot-choice">' +
        '<div class="copilot-choice-head"><span class="copilot-head-icon" aria-hidden="true"><svg class="icon"><use href="#icon-github-copilot"></use></svg></span><div><strong>GitHub Copilot</strong><span>Built-in assistant</span></div></div>' +
        '<p>Plans a new or existing setup end to end, explains screens and guides each choice, reads repository files, and prepares plans and file edits. Uses an existing GitHub Copilot or GitHub CLI sign-in, device-code sign-in, or your own BYOK endpoint.</p>' +
        (copilotState.modelSource === 'byok' && copilotState.byok
          ? '<p class="copilot-fine">Configured BYOK endpoint: ' + escapeHtml(copilotState.byokModel || 'configured model') + (copilotState.byokHost ? ' at ' + escapeHtml(copilotState.byokHost) : '') + '</p>'
          : '') +
        '<div class="copilot-actions"><button class="btn btn-primary" type="button" data-copilot-action="enable">Turn on GitHub Copilot</button></div>' +
        '</div>' +
        '<div class="copilot-choice">' +
        '<div class="copilot-choice-head"><span class="copilot-choice-badge" aria-hidden="true"><svg class="icon"><use href="#icon-model"></use></svg></span><div><strong>Your own AI assistant</strong><span>MCP connection</span></div></div>' +
        '<p>Connect your own MCP-capable assistant. No GitHub Copilot sign-in or BYOK is needed. Setup starts a local HTTP MCP endpoint while this page stays open. It can read the sanitized screen context and actions, read repository files, and propose plans, screen choices or repository file edits for your approval.</p>' +
        '<div class="copilot-actions"><button class="btn" type="button" data-copilot-action="enable-mcp">Use MCP</button></div>' +
        '</div>' +
        '<div class="copilot-info"><strong>What leaves this computer</strong><ul>' +
        '<li>The current screen and non-secret setup values it needs.</li>' +
        '<li>Never tokens, passwords, or secret values.</li>' +
        '<li>Messages are kept for this setup session only.</li>' +
        '</ul></div>';
      body.innerHTML = html;
      return;
    }

    if (status === 'needs-sign-in') {
      html += (notice ? '<div class="copilot-notice">' + escapeHtml(notice) + '</div>' : '') +
        '<div class="copilot-info"><strong>Sign in with GitHub</strong><p>Use a one-time device code to sign in to GitHub Copilot. The sign-in is stored on this computer and setup never asks for your password.</p><p>If you already signed in with the GitHub CLI or Copilot CLI, choose Check again.</p></div>' +
        copilotMessagesHtml(messages) +
        '<div class="copilot-actions"><button class="btn btn-primary" type="button" data-copilot-action="auth-begin">Sign in with GitHub</button><button class="btn" type="button" data-copilot-action="check">Check again</button></div>' +
        '<div class="copilot-divider">or</div>' +
        copilotByokFormHtml(copilotState);
      body.innerHTML = html;
      return;
    }

    if (status === 'device-code') {
      html += '<h3>Sign in to GitHub Copilot</h3>' +
        '<p class="copilot-lead">Open the GitHub sign-in page and enter this one-time code:</p>' +
        '<div class="copilot-device-code">' + escapeHtml(copilotState.deviceCode || '') + '</div>' +
        '<div class="copilot-actions"><button class="btn btn-primary" type="button" data-copilot-action="open-signin">Open GitHub sign-in page</button><button class="btn" type="button" data-copilot-action="copy-code">Copy code</button></div>' +
        '<div class="copilot-status">Waiting for you to finish sign-in in your browser...</div>' +
        '<div class="copilot-actions"><button class="btn" type="button" data-copilot-action="auth-cancel">Cancel sign-in</button></div>' +
        '<details class="copilot-byok-details"><summary>Use your own endpoint (BYOK) instead</summary>' +
        copilotByokFormHtml(copilotState) + '</details>';
      body.innerHTML = html;
      return;
    }

    if (status === 'unavailable' || status === 'error') {
      html += (notice ? '<div class="copilot-notice">' + escapeHtml(notice) + '</div>' : '') +
        copilotMessagesHtml(messages) +
        '<div class="copilot-actions"><button class="btn" type="button" data-copilot-action="check">Try again</button></div>';
      body.innerHTML = html;
      return;
    }

    if (status === 'busy') {
      html += '<div class="copilot-status">Preparing the assistant and checking the current request…</div>' + copilotMessagesHtml(messages) +
        (notice ? '<div class="copilot-notice">' + escapeHtml(notice) + '</div>' : '') +
        copilotPlanHtml(copilotState.plan, copilotState.planNote);
      body.innerHTML = html;
      return;
    }

    if (!messages.length) {
      html += '<p class="copilot-lead">Ask about this screen or give the agent an objective. It can work through setup menus, pauses for operator confirmations, and you can stop it at any time.</p>';
    }
    html += copilotMessagesHtml(messages);
    html += copilotPlanHtml(copilotState.plan, copilotState.planNote);
    if (notice) {
      html += '<div class="copilot-notice">' + escapeHtml(notice) + '</div>';
    }
    if (copilotState.mcpEnabled) {
      html += '<div class="copilot-info copilot-mcp-info"><strong>MCP access is on</strong>' +
        '<p>Add this loopback HTTP endpoint in your AI assistant while setup stays open:</p>' +
        copilotMcpConnectionHtml(copilotState) +
        '<p>Keep MCP access on only while setup is open. Use these local connection details only in your MCP client configuration.</p></div>';
    }
    if (!copilotState.plan) {
      html += '<div class="copilot-composer">' +
        '<div class="copilot-composer-input">' +
        '<textarea id="copilot-input" rows="1" placeholder="Ask about this screen..." aria-label="Message GitHub Copilot"></textarea>' +
        '<button class="btn btn-primary" type="button" data-copilot-action="send">Send</button>' +
        '</div>' +
        copilotModelPickerHtml(copilotState) +
        '</div>' +
        '<p class="copilot-fine">' +
        (copilotState.mcpEnabled
          ? '<button type="button" class="copilot-link" style="margin-left:0" data-copilot-action="disable-mcp">Turn off MCP access</button>'
          : '<button type="button" class="copilot-link" style="margin-left:0" data-copilot-action="enable-mcp">Use your own assistant via MCP</button>') +
        '</p>';
    } else {
      html += '<p class="copilot-fine">Approve or dismiss this plan to continue the conversation.</p>';
    }
    body.innerHTML = html;
    var input = document.getElementById('copilot-input');
    if (input && document.activeElement !== input) {
      input.focus();
    }
  }

  function submitCopilotMessage() {
    var input = document.getElementById('copilot-input');
    if (!input) {
      return;
    }
    var message = (input.value || '').trim();
    if (!message) {
      return;
    }
    copilotAgentLocalStopped = false;
    copilotAgentAutoPlanId = '';
    copilotAgentContinueWake = -1;
    postCopilotAction({ operation: 'chat', message: message }, false);
  }

  function wireCopilotEvents() {
    var fab = document.getElementById('copilot-fab');
    var drawer = document.getElementById('copilot-drawer');
    var close = document.getElementById('copilot-close');
    var body = document.getElementById('copilot-body');
    var envDialog = document.getElementById('copilot-env-dialog');
    var envClose = document.getElementById('copilot-env-close');
    if (!fab || !drawer || !close || !body) {
      return;
    }
    function openEnvDialog() {
      if (!envDialog) {
        return;
      }
      if (typeof envDialog.showModal === 'function') {
        if (!envDialog.open) {
          envDialog.showModal();
        }
      } else {
        envDialog.setAttribute('open', '');
      }
    }
    function closeEnvDialog() {
      if (!envDialog) {
        return;
      }
      if (typeof envDialog.close === 'function') {
        if (envDialog.open) {
          envDialog.close();
        }
      } else {
        envDialog.removeAttribute('open');
      }
    }
    if (envClose) {
      envClose.addEventListener('click', closeEnvDialog);
    }
    if (envDialog) {
      envDialog.addEventListener('click', function (event) {
        if (event.target === envDialog) {
          closeEnvDialog();
        }
      });
    }
    fab.addEventListener('click', function () {
      copilotOpen = true;
      copilotRenderKey = '';
      renderCopilotPane(copilotState);
    });
    close.addEventListener('click', function () {
      if (copilotState && copilotState.agentActive) {
        copilotAgentLocalStopped = true;
        copilotAgentAutoPlanId = '';
        copilotAgentContinueWake = -1;
        postCopilotAction({ operation: 'stop-agent' }, false, true);
      }
      copilotOpen = false;
      copilotRenderKey = '';
      renderCopilotPane(copilotState);
    });
    body.addEventListener('click', function (event) {
      var button = event.target.closest('[data-copilot-action]');
      if (!button) {
        return;
      }
      var action = button.getAttribute('data-copilot-action');
      if (action === 'send') {
        submitCopilotMessage();
        return;
      }
      if (action === 'stop-agent') {
        if (copilotAgentLocalStopped) {
          return;
        }
        copilotAgentLocalStopped = true;
        copilotAgentAutoPlanId = '';
        copilotAgentContinueWake = -1;
        postCopilotAction({ operation: 'stop-agent' }, false, true);
        copilotRenderKey = '';
        renderCopilotPane(copilotState);
        showToast('Stopping the agent after the current operation...');
        return;
      }
      if (action === 'enable') {
        postCopilotAction({ operation: 'enable' }, false);
        return;
      }
      if (action === 'show-byok-env') {
        openEnvDialog();
        return;
      }
      if (action === 'use-byok') {
        postCopilotAction({
          operation: 'use-byok',
          baseUrl: copilotFieldValue('copilot-byok-base-url'),
          model: copilotFieldValue('copilot-byok-model-input'),
          apiKey: copilotFieldValue('copilot-byok-api-key'),
          type: copilotFieldValue('copilot-byok-type')
        }, false);
        return;
      }
      if (action === 'set-byok-model') {
        postCopilotAction({ operation: 'set-byok-model', model: copilotFieldValue('copilot-byok-model') }, false);
        return;
      }
      if (action === 'auth-begin') {
        postCopilotAction({ operation: 'auth-begin' }, false);
        return;
      }
      if (action === 'auth-cancel') {
        postCopilotAction({ operation: 'auth-cancel' }, false);
        return;
      }
      if (action === 'open-signin') {
        openExternal(copilotState.verificationUri || 'https://github.com/login/device');
        return;
      }
      if (action === 'copy-code') {
        copyText(copilotState.deviceCode || '', 'Device code copied.');
        return;
      }
      if (action === 'copy-mcp-token') {
        copyText(copilotState.mcpHttpToken || '', 'MCP HTTP token copied.');
        return;
      }
      if (action === 'enable-mcp') {
        postCopilotAction({ operation: 'enable-mcp' }, false);
        return;
      }
      if (action === 'disable-mcp') {
        postCopilotAction({ operation: 'disable-mcp' }, false);
        return;
      }
      if (action === 'check') {
        postCopilotAction({ operation: 'check' }, false);
        return;
      }
      if (action === 'dismiss-plan') {
        postCopilotAction({ operation: 'dismiss-plan' }, false);
        return;
      }
      if (action === 'approve') {
        var plan = copilotState.plan;
        var planSteps = plan && Array.isArray(plan.steps) ? plan.steps : [];
        var planFileEdits = plan && Array.isArray(plan.fileEdits) ? plan.fileEdits : [];
        var planPromptChoice = plan && plan.promptChoice && typeof plan.promptChoice === 'object' ? plan.promptChoice : null;
        if (!plan || (!planSteps.length && !planFileEdits.length && !planPromptChoice)) {
          return;
        }
        var confirmed = [];
        for (var i = 0; i < planSteps.length; i++) {
          var step = planSteps[i];
          if (step.requiresConfirmation || step.risk === 'high') {
            var promptText = 'Confirm this high-risk step?\n\n' + (step.title || step.actionId) + '\n\n' + (step.summary || '');
            if (!window.confirm(promptText)) {
              return;
            }
            confirmed.push(step.actionId);
          }
        }
        var confirmedFileEditPaths = [];
        for (var f = 0; f < planFileEdits.length; f++) {
          var edit = planFileEdits[f];
          if (edit.requiresConfirmation !== false) {
            var filePrompt = 'Confirm this repository file change?\n\n' + (edit.title || edit.path) + '\n\n' + (edit.reason || edit.summary || '');
            if (!window.confirm(filePrompt)) {
              return;
            }
          }
          if (edit.path) {
            confirmedFileEditPaths.push(edit.path);
          }
        }
        postCopilotAction({
          operation: 'execute',
          planToken: plan.id,
          steps: planSteps.map(function (item) { return { actionId: item.actionId }; }),
          confirmedRiskStepIds: confirmed,
          confirmedFileEditPaths: confirmedFileEditPaths
        }, true);
      }
    });
    body.addEventListener('change', function (event) {
      if (event.target && event.target.id === 'copilot-copilot-model') {
        postCopilotAction({ operation: 'select-model', model: event.target.value }, false);
      }
    });
    body.addEventListener('keydown', function (event) {
      if (event.target && event.target.id === 'copilot-input' && event.key === 'Enter' && !event.shiftKey) {
        event.preventDefault();
        submitCopilotMessage();
      }
      if (event.target && event.target.id === 'copilot-byok-model' && event.key === 'Enter') {
        event.preventDefault();
        postCopilotAction({ operation: 'set-byok-model', model: event.target.value }, false);
      }
    });
  }

  function wireEvents() {
    wireCopilotEvents();
    stage.addEventListener('click', async function (event) {
      var target = event.target.closest('button, a, [data-choice]');
      if (!target) {
        return;
      }
      if (target.hasAttribute('data-clear-filter')) {
        var filterField = stage.querySelector('#choice-filter');
        if (filterField) {
          filterField.value = '';
          filterField.dispatchEvent(new Event('input', { bubbles: true }));
          filterField.focus();
        }
        return;
      }
      if (target.hasAttribute('data-multi-submit')) {
        var selectedChoices = Array.prototype.slice.call(stage.querySelectorAll('[data-multi-choice]:checked'));
        postAction({
          action: 'submit',
          values: selectedChoices.map(function (choice) { return Number(choice.getAttribute('data-multi-choice')); })
        });
        return;
      }
      if (target.hasAttribute('data-row-action')) {
        submitRowAction(
          Number(target.getAttribute('data-choice')),
          target.getAttribute('data-row-action')
        );
        return;
      }
      if (target.hasAttribute('data-choice')) {
        submitChoice(Number(target.getAttribute('data-choice')));
        return;
      }
      if (target.hasAttribute('data-dashboard-omitted-group')) {
        var omittedGroupKey = target.getAttribute('data-dashboard-omitted-group');
        var groupExpanded = target.getAttribute('aria-expanded') === 'true';
        var nextExpanded = !groupExpanded;
        dashboardExpandedGroups[omittedGroupKey] = nextExpanded;
        target.setAttribute('aria-expanded', nextExpanded ? 'true' : 'false');
        target.classList.toggle('is-expanded', nextExpanded);
        var groupLabel = target.querySelector('.dashboard-matrix-group-label');
        if (groupLabel) {
          groupLabel.textContent = nextExpanded
            ? target.getAttribute('data-dashboard-group-shown-label')
            : target.getAttribute('data-dashboard-group-hidden-label');
        }
        var omittedRows = stage.querySelectorAll('[data-dashboard-omitted-row="' + omittedGroupKey + '"]');
        Array.prototype.slice.call(omittedRows).forEach(function (row) {
          row.hidden = !nextExpanded;
        });
        return;
      }
      if (target.hasAttribute('data-dashboard-view')) {
        var nextView = target.getAttribute('data-dashboard-view');
        if (dashboardActionPending) {
          showToast('Wait for the current dashboard update to finish before changing the view.');
          return;
        }
        if ((nextView === 'environment' || nextView === 'release') && nextView !== dashboardViewMode) {
          dashboardViewMode = nextView;
          var dashboardScroll = window.scrollY;
          currentRenderSignature = null;
          if (lastRenderedPayload) {
            render(lastRenderedPayload);
          }
          window.scrollTo(0, dashboardScroll);
          window.requestAnimationFrame(function () {
            var activeView = stage.querySelector('[data-dashboard-view].is-active');
            if (activeView && typeof activeView.focus === 'function') {
              activeView.focus({ preventScroll: true });
            }
          });
        }
        return;
      }
      if (target.hasAttribute('data-dashboard-clear-filter')) {
        var dashboardFilter = stage.querySelector('#dashboard-branch-filter');
        if (dashboardFilter) {
          dashboardFilter.value = '';
          dashboardFilter.dispatchEvent(new Event('input', { bubbles: true }));
          dashboardFilter.focus();
        }
        return;
      }
      if (target.hasAttribute('data-dashboard-action')) {
        var dashboardOperation = target.getAttribute('data-dashboard-action');
        var dashboardEnvironment = target.getAttribute('data-dashboard-environment');
        var dashboardBranch = target.getAttribute('data-dashboard-branch');
        var dashboardRunId = target.getAttribute('data-dashboard-run-id');
        var dashboardEnvironmentId = target.getAttribute('data-dashboard-environment-id');
        var dashboardApprovalId = target.getAttribute('data-dashboard-approval-id');
        var dashboardIsDevelopment = target.getAttribute('data-dashboard-development') === 'true';
        var dashboardParameter = '';
        if (dashboardOperation === 'export' || dashboardOperation === 'import') {
          if (dashboardActionPending) {
            showToast('Wait for the current dashboard update to finish before starting an action.');
            return;
          }
          var dashboardBranchData = dashboardBranches.filter(function (branch) {
            return (branch.Name || branch.name || '') === dashboardBranch;
          })[0] || {};
          var dashboardCommits = asArray(dashboardBranchData.Commits || dashboardBranchData.commits);
          dashboardParameter = await openDashboardActionDialog(dashboardOperation, dashboardBranch, dashboardCommits);
          if (dashboardParameter === null) {
            return;
          }
        }
        if (dashboardOperation === 'compare') {
          if (!window.confirm('Start a read-only environment analysis for ' + dashboardBranch + (dashboardEnvironment ? ' / ' + dashboardEnvironment : '') + '? Analysis compares the proposed build with the environment and never deploys.')) {
            return;
          }
        }
        if (dashboardOperation === 'deploy') {
          if (!window.confirm('Deploy build ' + dashboardParameter + ' to ' + dashboardBranch + (dashboardEnvironment ? ' / ' + dashboardEnvironment : '') + '? The provider deployment approval gates still apply.')) {
            return;
          }
        }
        if (dashboardOperation === 'approve') {
          if (!window.confirm('Run ' + dashboardOperation.toUpperCase() + (dashboardEnvironment ? ' for ' + dashboardEnvironment : '') + '?')) {
            return;
          }
        }
        postAction({ action: 'dashboard', operation: dashboardOperation, environment: dashboardEnvironment, branch: dashboardBranch, parameter: dashboardParameter, approvalId: dashboardApprovalId, runId: dashboardRunId, environmentId: dashboardEnvironmentId, isDevelopment: dashboardIsDevelopment }, true);
        return;
      }
      if (target.hasAttribute('data-browse-enter')) {
        postAction({ action: 'enter', value: target.getAttribute('data-browse-enter') });
        return;
      }
      if (target.hasAttribute('data-browse-select')) {
        postAction({ action: 'select', value: target.getAttribute('data-browse-select') });
        return;
      }
      if (target.hasAttribute('data-browse-up')) {
        postAction({ action: 'up' });
        return;
      }
      if (target.hasAttribute('data-browse-refresh')) {
        postAction({ action: 'refresh' });
        return;
      }
      if (target.hasAttribute('data-browse-remote')) {
        postAction({ action: 'remote-refresh' });
        return;
      }
      if (target.hasAttribute('data-browse-use')) {
        postAction({ action: 'use-current' });
        return;
      }
      if (target.hasAttribute('data-browse-clear-filter')) {
        var browseFilterField = stage.querySelector('#browse-filter');
        if (browseFilterField) {
          browseFilterField.value = '';
          browseFilterField.dispatchEvent(new Event('input', { bubbles: true }));
          browseFilterField.focus();
        }
        return;
      }
      if (target.hasAttribute('data-wizard-step')) {
        var operation = target.hasAttribute('data-wizard-entry') ? 'selectEntry' : 'selectStep';
        var payload = { action: 'wizard', operation: operation, index: Number(target.getAttribute('data-wizard-step')) };
        if (operation === 'selectEntry') {
          payload.entryId = target.getAttribute('data-wizard-entry');
        }
        postAction(payload);
        return;
      }
      if (target.hasAttribute('data-wizard-action')) {
        postAction({ action: 'wizard', operation: target.getAttribute('data-wizard-action') });
        return;
      }
      if (target.hasAttribute('data-confirm')) {
        postAction({ action: target.getAttribute('data-confirm') === 'yes' ? 'yes' : 'no' });
        return;
      }
      if (target.hasAttribute('data-continue')) {
        postAction({ action: 'continue' });
        return;
      }
      if (target.hasAttribute('data-back')) {
        postAction({ action: 'back' });
        return;
      }
      if (target.hasAttribute('data-cancel')) {
        postAction({ action: 'cancel' });
        return;
      }
      if (target.hasAttribute('data-reveal')) {
        var field = stage.querySelector('#prompt-value');
        if (field) {
          var reveal = field.type === 'password';
          field.type = reveal ? 'text' : 'password';
          target.textContent = reveal ? 'Hide' : 'Show';
        }
        return;
      }
      if (target.hasAttribute('data-reset-default')) {
        var resetField = stage.querySelector('#prompt-value');
        if (resetField) {
          resetField.value = resetField.defaultValue;
          resetField.dispatchEvent(new Event('input', { bubbles: true }));
          resetField.focus();
        }
        return;
      }
      if (target.hasAttribute('data-review-done')) {
        postAction({ action: 'review', operation: 'done' });
        return;
      }
      if (target.hasAttribute('data-action-index')) {
        postAction({ action: 'review', operation: 'openItem', index: Number(target.getAttribute('data-action-index')) });
        return;
      }
      if (target.hasAttribute('data-review-item-close')) {
        postAction({ action: 'reviewItem', operation: 'close' });
        return;
      }
      if (target.hasAttribute('data-diff-close')) {
        postAction({ action: 'diff', operation: 'close' });
        return;
      }
      if (target.hasAttribute('data-error-option')) {
        postAction({ action: 'error', value: target.getAttribute('data-error-option') });
      }
    });

    stage.addEventListener('input', function (event) {
      if (!event.target || event.target.id !== 'dashboard-branch-filter') {
        return;
      }
      dashboardBranchFilter = event.target.value;
      var branchFilterText = dashboardBranchFilter.trim().toLowerCase();
      var branchLanes = Array.prototype.slice.call(stage.querySelectorAll('.dashboard-branch-lane'));
      var visibleBranches = 0;
      branchLanes.forEach(function (lane) {
        var name = String(lane.getAttribute('data-dashboard-branch-name') || '').toLowerCase();
        var matches = !branchFilterText || name.indexOf(branchFilterText) >= 0;
        lane.hidden = !matches;
        if (matches) {
          visibleBranches++;
        }
      });
      var branchCount = stage.querySelector('#dashboard-branch-count .dashboard-branch-count-text');
      if (branchCount) {
        branchCount.textContent = branchFilterText ? visibleBranches + ' of ' + branchLanes.length + ' branches' : branchLanes.length + ' branches';
      }
      var clearFilter = stage.querySelector('[data-dashboard-clear-filter]');
      if (clearFilter) {
        clearFilter.hidden = !branchFilterText;
      }
      var noBranchResults = stage.querySelector('#dashboard-no-branch-results');
      if (noBranchResults) {
        noBranchResults.hidden = !branchFilterText || visibleBranches > 0;
      }
    });

    stage.addEventListener('input', function (event) {
      if (!event.target || event.target.id !== 'choice-filter') {
        return;
      }
      var filterText = event.target.value.trim().toLowerCase();
      var choices = Array.prototype.slice.call(stage.querySelectorAll('.choice'));
      var visibleCount = 0;
      choices.forEach(function (choice) {
        var matches = !filterText || choice.textContent.toLowerCase().indexOf(filterText) >= 0;
        choice.hidden = !matches;
        if (matches) {
          visibleCount++;
        }
      });
      var countLabel = stage.querySelector('#choice-count');
      if (countLabel) {
        countLabel.textContent = filterText ? visibleCount + ' of ' + choices.length + ' options' : choices.length + ' options';
      }
      var clearButton = stage.querySelector('[data-clear-filter]');
      if (clearButton) {
        clearButton.hidden = !filterText;
      }

      var noResults = stage.querySelector('#choice-empty');
      if (noResults) {
        noResults.hidden = visibleCount > 0 || !filterText;
      }
      var choiceLists = Array.prototype.slice.call(stage.querySelectorAll('.choice-list'));
      choiceLists.forEach(function (choiceList) {
        var children = Array.prototype.slice.call(choiceList.children);
        children.forEach(function (child, childIndex) {
          if (!child.classList.contains('choice-separator')) {
            return;
          }
          var hasVisibleChoice = false;
          for (var index = childIndex + 1; index < children.length; index++) {
            if (children[index].classList.contains('choice-separator')) {
              break;
            }
            var containedChoices = children[index].classList.contains('choice')
              ? [children[index]]
              : Array.prototype.slice.call(children[index].querySelectorAll('.choice'));
            if (containedChoices.some(function (choice) { return !choice.hidden; })) {
              hasVisibleChoice = true;
              break;
            }
          }
          child.hidden = !hasVisibleChoice;
        });
      });
    });

    stage.addEventListener('input', function (event) {
      if (!event.target || event.target.id !== 'browse-filter') {
        if (!event.target || event.target.id !== 'prompt-value') {
          return;
        }
      }
      if (event.target.id === 'browse-filter') {
        var browseText = event.target.value.trim().toLowerCase();
        var browseTiles = Array.prototype.slice.call(stage.querySelectorAll('.browse-tile'));
        var visibleTiles = 0;
        browseTiles.forEach(function (tile) {
          var matches = !browseText || tile.textContent.toLowerCase().indexOf(browseText) >= 0;
          tile.hidden = !matches;
          if (matches) {
            visibleTiles++;
          }
        });
        var browseCount = stage.querySelector('#browse-count');
        if (browseCount) {
          browseCount.textContent = browseText ? visibleTiles + ' of ' + browseTiles.length + ' entries' : browseTiles.length + ' entries';
        }
        var browseClear = stage.querySelector('[data-browse-clear-filter]');
        if (browseClear) {
          browseClear.hidden = !browseText;
        }
        var browseEmpty = stage.querySelector('#browse-empty');
        if (browseEmpty) {
          browseEmpty.hidden = visibleTiles > 0 || !browseText;
        }
        return;
      }
      if (!event.target || event.target.id !== 'prompt-value') {
        return;
      }
      var reset = stage.querySelector('[data-reset-default]');
      if (reset) {
        reset.disabled = event.target.value === event.target.defaultValue;
      }
    });

    stage.addEventListener('submit', function (event) {
      if (event.target.matches('[data-browse-form]')) {
        event.preventDefault();
        var browsePathField = stage.querySelector('#browse-path');
        postAction({ action: 'manual', value: browsePathField ? browsePathField.value : '' });
        return;
      }
      if (!event.target.matches('[data-text-form]')) {
        return;
      }
      event.preventDefault();
      var field = stage.querySelector('#prompt-value');
      postAction({ action: 'submit', value: field ? field.value : '' });
    });

    stage.addEventListener('change', function (event) {
      if (!event.target.matches('[data-browse-upload]')) {
        return;
      }
      var file = event.target.files && event.target.files[0];
      if (!file) {
        return;
      }
      if (file.size > 8 * 1024 * 1024) {
        showToast('The selected file is too large (maximum 8 MB).');
        event.target.value = '';
        return;
      }
      var reader = new FileReader();
      reader.onload = function () {
        var result = String(reader.result || '');
        var comma = result.indexOf(',');
        var contentBase64 = comma >= 0 ? result.substring(comma + 1) : '';
        postAction({ action: 'upload', name: file.name, contentBase64: contentBase64 });
      };
      reader.onerror = function () {
        showToast('Could not read the selected file.');
        event.target.value = '';
      };
      reader.readAsDataURL(file);
    });

    document.addEventListener('keydown', function (event) {
      var tag = (event.target && event.target.tagName) || '';
      var isTyping = tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT';
      if (event.key === 'Escape' && event.target && event.target.id === 'browse-filter' && event.target.value) {
        event.preventDefault();
        var clearBrowseFilter = stage.querySelector('[data-browse-clear-filter]');
        if (clearBrowseFilter) {
          clearBrowseFilter.click();
        }
        return;
      }
      if (event.key === 'Escape' && event.target && event.target.id === 'choice-filter' && event.target.value) {
        event.preventDefault();
        var clearFilter = stage.querySelector('[data-clear-filter]');
        if (clearFilter) {
          clearFilter.click();
        }
        return;
      }
      if (event.key === 'Escape') {
        var back = stage.querySelector('[data-back]');
        var cancel = stage.querySelector('[data-cancel]');
        var diffClose = stage.querySelector('[data-diff-close]');
        if (diffClose) {
          event.preventDefault();
          diffClose.click();
        } else if (back) {
          event.preventDefault();
          back.click();
        } else if (cancel) {
          event.preventDefault();
          cancel.click();
        }
        return;
      }
      if (!isTyping && stage.querySelector('.browse-grid')) {
        var browseTiles = Array.prototype.slice.call(stage.querySelectorAll('.browse-tile:not([hidden])'));
        if (browseTiles.length) {
          var browseIndex = browseTiles.indexOf(document.activeElement);
          if (event.key === 'ArrowRight' || event.key === 'ArrowDown') {
            event.preventDefault();
            var nextBrowse = browseIndex + 1;
            browseTiles[nextBrowse >= browseTiles.length ? 0 : nextBrowse].focus();
            return;
          }
          if (event.key === 'ArrowLeft' || event.key === 'ArrowUp') {
            event.preventDefault();
            var previousBrowse = browseIndex - 1;
            browseTiles[previousBrowse < 0 ? browseTiles.length - 1 : previousBrowse].focus();
            return;
          }
          if (event.key === 'Enter' && browseIndex >= 0) {
            event.preventDefault();
            browseTiles[browseIndex].click();
            return;
          }
        }
      }
      if (event.target && event.target.id === 'choice-filter') {
        var firstVisibleChoice = stage.querySelector('.choice:not(.is-dimmed):not([hidden])');
        if ((event.key === 'ArrowDown' || event.key === 'Enter') && firstVisibleChoice) {
          event.preventDefault();
          if (event.key === 'Enter') {
            firstVisibleChoice.click();
          } else {
            firstVisibleChoice.focus();
          }
        }
        return;
      }
      if (isTyping) {
        return;
      }
      var choices = Array.prototype.slice.call(stage.querySelectorAll('.choice:not(.is-dimmed):not([hidden]), .step-card-main, .subitem-row'));
      if (!choices.length) {
        return;
      }
      var currentIndex = choices.indexOf(document.activeElement);
      if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
        event.preventDefault();
        var nextIndex = event.key === 'ArrowDown' ? currentIndex + 1 : currentIndex - 1;
        if (nextIndex < 0) { nextIndex = choices.length - 1; }
        if (nextIndex >= choices.length) { nextIndex = 0; }
        choices[nextIndex].focus();
      } else if (event.key === 'Enter' && document.activeElement.classList.contains('table-choice')) {
        event.preventDefault();
        document.activeElement.click();
      } else if (event.key === 'Enter' && currentIndex < 0) {
        event.preventDefault();
        choices[0].click();
      }
    });

    activityFab.addEventListener('click', function () {
      var open = activityDrawer.classList.toggle('is-open');
      activityFab.setAttribute('aria-expanded', open ? 'true' : 'false');
      if (open) {
        activityLog.scrollTop = activityLog.scrollHeight;
      }
    });

    activityClose.addEventListener('click', function () {
      activityDrawer.classList.remove('is-open');
      activityFab.setAttribute('aria-expanded', 'false');
    });

    themeToggle.addEventListener('click', function () {
      var nextTheme = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
      applyTheme(nextTheme);
      try {
        localStorage.setItem('alm4dataverse.setup.theme', nextTheme);
      } catch (error) {
        // Local storage can be unavailable in hardened browsers; the toggle still works.
      }
    });

    deviceCopy.addEventListener('click', function () {
      var text = deviceCopy.getAttribute('data-code') || deviceMessage.textContent || '';
      copyText(text, 'Device code copied.');
    });
    dashboardHeaderActions.addEventListener('click', function (event) {
      var target = event.target.closest('button[data-dashboard-action]');
      if (!target) {
        return;
      }
      postAction({
        action: 'dashboard',
        operation: target.getAttribute('data-dashboard-action')
      }, true);
    });
  }

  var initialTheme = 'light';
  try {
    if (localStorage.getItem('alm4dataverse.setup.theme') === 'dark') {
      initialTheme = 'dark';
    }
  } catch (error) {
    // Default to light when local storage is unavailable.
  }
  applyTheme(initialTheme);

  wireEvents();
  tick();
})();

'@

$script:SetupWebLogoBase64 = @'
iVBORw0KGgoAAAANSUhEUgAAAZcAAABmCAYAAAAH39wFAAAACXBIWXMAAAVrAAAFawFarLYdAAAAGXRFWHRTb2Z0d2FyZQB3d3cuaW5rc2NhcGUub3Jnm+48
GgAAIABJREFUeJzsXXmcTeX/f3+ec5fZmGEYM2bGWDMTfgjfEpEiEaKasbQvSNKiRQrXQUpERXyp9C2kZlqYVOqbZEmIicyMZQaD2c2+L/ee5/fHPefcc+69
szH13e67l+ae5zzruTPP+3zWhzjn8MADDzzwwIPmBPtXT8ADDzzwwIP/PnjIxQMPPPDAg2aHh1w88MADDzxodnjIxQMPPPDAg2aHh1w88MADDzxodnjIxQMP
PPDAg2aHh1w88MADDzxodnjIxQMPPPDAg2aHh1w88MADDzxodnjIxQMPPPDAg2aH4V89AXeYvmG6sbBVUGdmYJHEhM4EhBBjbTjnvgROcsKaGgLyJKAEoEyy
8bOV1ZUp2ya9doED/1U5bWLiYgSbcE2YQMYoJrCuxKUwRvDnYAEcMJC9mgTwSoDnc6JcycYzSEKqlFd5Mnba68X/2hV44IEH/2ugf4fcYqIospO9bP3IYBzJ
CDdzYAAR+XEOxgkgKHzCidv/R5yIk9IBBzg4GMA5eAGAw5CwT7JJP0SdwDGLxSL9i5Z2RbA/D/QhgUYQYRiIBoBTACcwAPZ1E6B+dfKDIG5/UASZXQmcSdzK
wc9xYD+38R+rCTu/Gm8p+utX5YEHHvwv4V9KLvfHL+lug/QgEU3kjHVS5A3OORHZeUSZpnxH2TdJLVN3UmVbVcCJOCTOcZ6Y9ImtvPajTycuPvtXrOtKMekr
8RrG8AAnmkhM6MI5B4jb16qslsDBAVLIRV0yAeCkl9k4oPANgdsZSaoCx3ewWjen5GXvODJtfe1fuEQPPPDgfwR/ObkQQFO2L7oNRM+CseGccwEqkWhJREMu
JJdzRzkHqW/wbpVgnBOIuPKTAVYJ0neolZZ/MsGy/69Ya2NAIIrZvvBWgdhzIBoBgGnYkwMgkglFXhEAcBDBTj72KxBxRWWoPkUAcltSru1jAgRIHPwSl7DG
VlP+Xmy0R3XmgQceNB/+UnKZ+OWCQYLB9AYYDbSXyG/abslFI4q4IRdXyUWBo5mzLGOvzjmXpF1WyTo3dvyio82+yCZgYrw4hBFbSqCBAJhduWdfF8nkQVp2
UDjHQSqck8IVenJRicSJXIgAOzFzOLrnhVyS3iwoKXv7+/uXl//Vz8EDDzz478NfQi4xcWKw0Yu9CdBEThD0hGKfRoPkwvXlquQCxfxgt86omypXTDPOs1HX
a+MS32irlubGRlsKmn/VdSNmx6uhBpvtbTA2AeCME3H7fOEgUhCIc4U87FzCYVcXaskFIDACuLxm7VOEe8nFLvjIvSuaNvscLkpW6wuf3bXoc/7vYIzzwAMP
/mPxp5PLlK8XxwC0BkRtHGZmOMjFjeTCwYlAjvdyt+oyUieuJxfZxMC5ojCya43UGWmbESfwbFutNOPTCQu2/6kPQsa9Xy9+iBOtBBBgX6xd2aWQC4G4KmEo
hErEZWlERy7EwSVyCDVuyUVD0lz9qMo35CAZOIhNsn1jsNZM23TXq1l/xTPxwAMP/vvwp5FLTNxsb4NXq3fAhEdldy4Zmo2Mu5dcVHLRSjb2V3cHuajSjGym
trdxkAs4cbkjjfkCenJRP0iSxN8vz5aejZ9mqfgznsed8XNa+DK/DQSKkeyrdyxAo9JyUfdpn5BMLhpbi1yVE4hxqASlLszhCAD35KL/HpR2xInzXF5rfXTr
XeI3zf80PPDAg/92/CnkMiX+lXZE3ts44Qb7Kza4C7nAveQiG1fspgFV5JDf5lVDPld2Rij2bXuXykcHudiHV27KM5AraV2ZQcQh2Y5aq/ndsdGWi835PCZv
EzuC0XYw1kszCZkLnZwX6iAXZ28xHU86FGeKT5jmuSh8o61cB7k4fSbAxiVp0afjFizRvh544IEHHjSEZieXe78UO8Mk/MCBLvIQ7slF2cjqVIspIgjp2jrI
hXSv205v5VAJSNnElbk46juRizpAliTV3LX1zkWHmuN5TI5f0JfI9DUntFc92AC9N1t9koteStN6jumlQWIqQTnUYk0kF2eQLDHW2rbYavFobLSlpjmeiQce
ePDfj2ZN/zJp2/wuMAk/c6CLspVxcEDieoMyd1zUsa1p6jnXcCJDuWeCiyiikpIrfbrrQx6OKIQJph/u3S6OrmdmjcKUr8TBxEy7OaF9/TW5mzkqcyOurykz
JecgLp3hNusqgB9UVY/aNZPdoUF2J6uzzzrLOezfncDuNZjYV+M2iD71r8MDDzzwwI5mI5eYHWIHJph+5ERhzve486ZF6kbOSbMZavZGrT7LuanTB/uFnYe0
N2Xph0jjrauM5B4kt+OgFhCEr+7bsWhi3SuuH1O+mjcYBuFbDrR0zFnzHOra4HXzcceLsrFGkn61Vhf1/XT8wudsVVGDSZI+VnnHUZeaJJhqiVyRWpRbAo3y
C6bYmDjR1IQePfDAg/9RNAu53Bk/p4WBC1+DsYiGNPPa3Y+cpBLSfXZ9idbWIq6/4cJDRIrZ21FJdr1VaERb13mCnMPESdh079eLH6p/Ra6YHC/2h9FrByf4
6ecOPYNqp1Bfhy71ObgNH8ZGr6wEgNjoaFvW7/wxcNvWxkkl7li7AbKTOHHGRhtMeI/I1cHbAw888ECLqyYXURSZD/f9CES9IHHSa/1dodqe4bTPcjefNVKN
w67N69qf9e7GqgmGk6ovI409QwvupLaz+1+Bcxg40Qf3frN4Wl3rcUbM1/M7ERN26CQWdxPVEaszlbqbpNM9A0VqS3ZbLNbsBDwImzXWXXdcEQWVlbp7Btzp
2nkunBMXhPsnbRNfrGdyHnjggQdXTy4ne+MpEth4AFCcfmWVlLq/O8eYKCKF8k/n9KT74HpJIKc+XeuSuomqm6K+Uh3Up7XZqCopIuISrbtvx5KpdQypIibu
JX8DTF+Do53b+SkbNne6hpv1SBJxgJQ6jjVz4gRiRLMmxYuTtE12WyzWljmZ95Nki3NdpEzJ3C4xkps51M1nmr4kTmC0ZGK8ZVhdtT3wwAMPrspbbNJXYk9m
YL9xIrPDQ8vu+eQ8jM77CQCHHDhIjlQkDs9iJXGlNsrD3tbRf12JK+WfdukA0Lgzq95R8hiO6TlykDlcgyVlDGVzlzjnsz4ZO3+tu2cRExcnCF4nvyZit0M1
lygu1MoU6/IW0y3IxVtMCaxUqhHnVZxwiCTpYJWEVV9OsORq5zJ9w3RjaXD7LZwJ98hCipqSDHJvXLNmNTuAM9RAV62rtHIL6VW1lX2+nLA0313Tq8XkyZNf
vnz58rXO5W3atEn79NNP5zXU/uGHH55y6dIlnVNG27Zty7du3Tq9MeNPmTJlaW5ubgd39wICAlivXr0eslga9p6LiYl5s6CgoJ27e+3atTu/ZcuW+Y2Zj4JJ
4qQVOci5GQBCEZqw2bJZJ1W//vrrrQ4fPryhpKSkuq4+jEajYDAYKr28vEpbtGhxqkuXLjteeeWVS02ZhwceNIQrPs9FFEXG+tAGzshcp52FAJvVhqryClRX
VsNaY4Vks4FLHCQwCIIAo8lIJh8z9/b1cbCLQwcGxUqiOM9qtkk3dhbopALHjui8dzpfytUkJSMAh+r+K2/CnHNGRKvvjV/Mtoybv8Z5aINX8hIww+327uzp
Vdxpn+T93TEDJeLeeR26JnYjvgTsAmwfCKX4dvO9lhLnrhWsn7a+dvTqp+7379imO6DE1mjNSk0wmehdBAA5cwIHwryMXm8CeKjxnTUOGzZsMKalpd1/8ODB
SOd7ffv2TRNF8XWLxVJWXx/V1dW9du3ada+2bNCgQY3OJZeTk9Pnp59+GuXunp+fHw8ICPgewEf19SGKYlBSUtK9ycnJbsll+PDh8Y2dDwDMeWNOWDKSJ57A
iTAAGImRqc51JEnySkxMHJ6SkhLQmD7NZjPCwsKW7d69+3hoaOg3/fv3XzVr1qw6iam5sXr1anNmZub/eXl5HW8MWXvwn4MrJpeTfehBJgg3yBuyah0hItRU
VKEorwilBcWoKq8EkWPXl9/gHZ/hEDL8/FvAt1ULtGztD7O3l/2VWxZrFDsIdD3pFWbyDBo2jpOWhTRgmpgPzglgajC8fSJgYPTOlK8X0SdjF6xWmk3ebplA
zPiinK7GrnuS4CqlyNN0kWZc/RXgkKBgA5e+kGxY/OkES2J9S9Pi21nvVE/avnAbqYGbOuZ1CCKq1OLmmTgyKDh0mbo5svsnbxP/sXW85efGzqsxSEhImJyc
nHyNu3vJyckde/Xq9SiAt5tzzKagrKyMsrKyRqMBcklNTX3yzJkzbonlSpBamfp6IhJdvDGvBtXV1Th79myLs2fPDjabzYOzsrLuTE5OfnrdunWHm3McBaIo
+pw+fXpxYWFheHl5eYfy8vL23t7efiNGjIgEkNtgBx78x+CKbC7jNkz3YYwt1lIEEVBeUo4LyWfp7PHTyMvMRXVVFUggEIOdYEi2rROUz5wUYiKgvKQUORcy
ceZoMs6dOIOi3AJwyUEppLPku1ik1Z926UezZ2qNNPUxj8TJifJ0UpT8gYjYW/fuWPQ0AEzatqQLY4aNIHtWY3tLzSCK6knTq+sUNLZ0xxo5wE9JtdW3bB1n
mdgUYlF7ZcINLiPICcsgSVl2d2OtM7hzB3pNnVzP0RWBiNGqmLg4oalzqw+XLl0aV1JS4vZ3s7q6GtnZ2cObc7wrQW5u7oAVK1b41lcnMzPzRqvV2izjPbng
yR6JSBwhQIAXvJqlT2dUV1fjn//85w0HDhz4fPr06YP/lEGAgN9+++3RnTt3Ru/bt+/6hISE8Ly8vCvXzXvwb4srIhe/4LDH7YGB9s23pqoKF06exaXT51FZ
Vs6J2UmEiFRScdjYSS4HVKZRIv0gb76MUFlajozUizhzJIkX5uTp9z6Nqoa7fNbxCNe1cd5I1c1T/sm0oyj7qkS6OvY7TAJbNSV+0XMkSJs5I39lRJUbXIIf
HWWuf0n6EgLnkKT3y0nq/9ldS/a6VJcxYZsYMDledAnQJCKatF1cIp8Po3rYATI12LilralVZy7Z3qvT6Obsnu1wPXBo1Tgnzlhvgznxvrrm2FQsW7bMPysr
62/asrCwsCrtdUZGRn9RFIOaa8wrQVJSUqfk5OQH6ro/d+7cjunp6X2ba7yL7OKKMzgTNAzDLvqiXk5zgZ+fH0aNGnXo1ltv3XfLLbfsHTx48KHrrrvuYosW
Ldye0PrHH3+EJyUlrX/55ZcDm2XyHvxPoslqsdGrnzIHRLR9RolRKbpcgNyMHIBzkECufsI6db29QNmdnN/gHeZ4dTfjVqsVmWfTkZ95Ge06hKBFYIDORCF7
h8k5Kh3D2xM92rOl6I5s1DbWqcCUuepn5VCzaQ3a9s45Y8tJbU9qbXm/JpDdL8vhhGZ3SNAOoXFBkB+VZONW63NbJyx6B24QEzfbWzD6T+SEe30EKi/j5ffr
niERTdy2cDEJwssa1ZoyvgSJv7J1vOV1ue7jE79akMyYYSUnpxcNrSpPeTakeVa6xyTMjYmL2xwbHW1zN+emIDk5+fGkpKRw5drLywtjx449v27duiil7PTp
08GpqakzAIhXO15j4efnVytJEquoqBAAoLKyEpmZmbcBWOeuflpa2uOpqamtleugoKCa3NzcKwpAfWDRA8/upb23+sO/NhKRPyYg4ZGmtPfy8sK11177/IoV
K9RD8latWuWdlJQUc+HChcf27ds3uLpab2Y5ePDgtaGhoSKAJ69kzh540GRy8Q8NvBuEMIAjNz2HF+UVyi68pPqLwfl9iABIyv4kX6h6fDm5PHdINxpDvFJQ
U1tTW5qecoH75uT7BHcK9TZ5ezn2bJ3c48Rsqo2lHmjfzNXPuk1Z7Ub3Eq/xOFMo09FcJ+m4jKfYW/T3uBU269StExb9w7lJTJxoYmaaIXgFvERgQeDS8dqq
onHb5UBK+5BEk7YtXAJBmOucNocDHJJt9qfjRdVWIZ/Z8vakLy0SGQ1vw5lZtVA8x9yZZhhdYzAmjgeiv6izfSORlZV1S02Nw67bvXv3DLPZvKBNmzaf5OXl
GQHAarUiOzv7pqsdqykIDg6uCA0Nvbxnz56uSll2dnb/ZcuW+c+ZM8flFM/s7OwbJcnxhzBmzJi8jRs3NpAGyBVzxDntk5E8oxjFxrEYu8ssmDfBhiaRizs8
++yzlQA+2rBhwyeBgYGbtm3bNlFLMDabDWlpaSNFUfSyWCw6yZGIaPr06XdnZ2ffWllZ2ba6utqfiMjLy6swMDAwuVu3bm9bLPozkh599NEHqqur+5pMJh+b
zabbd2w2mzEtLW3RfffdVwkAZrP58gcffLDUec4vvfRShwsXLkwvLi6OqK6ubi1JkjcRlQcEBKS3a9fuq3Xr1n2vrT9r1qxBRUVF0dqziUwmk23UqFFzot28
CD366KO3VVdX65w4fHx8cjds2PCac92nnnrqb9nZ2fcXFhZ2qK2tbUlEtd7e3vlBQUFHOnXq9K7zMwOA6dOnX19eXq4LHzCZTFkbN258Y86cOWFpaWkvFBYW
thcEwdqqVauz3bt3X6R1cnj88cdHZGdnxxQXF4cB8CKiam9v7/zAwMDEHj16rHX3e6hAFEWWkZExOTs7+9aysrIQAN4Aylu2bJkZFBS0c8OGDVf9t+uMphv0
BUwFOOWm56CksBiMkfLKrv+/AuWzIJMJB1RtnLrpk06iIBAg2c5xCR/bbLXfMqnq5LHl35cDQE8xxkTnLgWHd+88BAxTiQmDudIR50Qu7szOkopTmXaO0ARc
qq7C8jw511cFnMhETxikcTUm0mRhcbHhqJccVtuL7ojl3m0L+hnMho2csV6ypMQBviFWQywAMOmrhRZ3xALYOZwTu/ueL+Z/+/ndi1O09z69S1w9+SuxExmF
Z7ibto7n4Tpv9TkRmwngqn5Bn3/++YiLFy/205YFBQUdDwgI+PKaa645k5eX10MpT0tLu27u3LmdX3vttXNXM2ZjYbVaDWFhYecAqORy8uTJsOTk5GkAlmvr
zp49u0daWlof5To4OLiaiE4CDeWYc0UKUtYlIKHbNbgmJxzhz9u4zf8qluGCadOm1QK4Pz8/P/THH3/U2VnOnDnTuX///iMAfK2UTZ069abbbrvt9djY2L8V
Fha67B+CIKB3794PpKamvrVp0yb1RSYjI2P0999/7zadUmpqaovU1FTVRXzw4MGHAajkIoqiV3Jy8qrExMQJp06daqclbQXt2rV7ICsra3fXrl0fXLFiRR4A
GI3Gkv379z+SlpbWQqnXunVrm5eX1+7o6GiXoyQyMzNn7ty5c5y2bPz48f/QXoui2PrYsWPv/f7778MvXLjQ0rkPs9k8qX///g+lpaUt+vDDD+O092pqam7b
smXLM9qym2666cAjjzySfPz48bW///57uMKDN954Y9LWrVvnWywWrFq1ynv//v0fHzhwYHR2drZLfj+j0YhevXpNO378+Kfdu3d/xWKx6B7Q1KlTb05LS1ty
+PDhG0pKSlzso61bt34gIyPjl6ioqIdXrFhxwfn+laJJNpeYuJc6gOimgtx8XlZUCkaMiAh2G4tssGcEYgyMMRBjIFJ+Ehiz32eMZEM/ETEGEhiYwMAMAkhg
RdxqmxFgLIg8tvTzRSeWbT9yXCYWAEi0xNbsm/PRxU/GWzZ/Ms4y1FZbexdByiC7FszV60oLJV9Wne/nmmSXrI5ofujZU8tLcC2V69cxpDxfAjhs0uZP71r0
lnOVSdvFJyTB+Asn1kurUOMcOpvDxG3iPBiEBXVmOOaciLGbjCbjkUlfiWOcb2e3wovg0l7nNi5Lcvf8OCcwuumeL+d2djt2I5GZmTkzJSVF1fMbDAa0a9fu
sMVikVq3bn1MW/fcuXOt0tLSZlzNeE2BzWYzBAUF7WvZsqX6xltTU4OsrKybnetmZGRM025o11xzzYm8vLwU53oN4SHxoef3YM9tZph5H/TZ9K7l3WMNt2o6
pk2bVtuxY8d/+PrqbTlFRUUsNzf3FuV68uTJz/7888+f//DDDze6IxbALvEkJCR03LVr15IHHnig0Zkt6sIzzzzT7tdff92zbdu2x5OTk90SCwDk5OR4x8fH
jz59+vTnGzZsMALAypUrT3Tu3Pl3bb2CggIhOzv7Tuf2K1as8M3Nze2tLQsJCakMDQ39UDOXDnv37v0xPj7+LnfEAtidIn755Zeee/bsWffII480mJvQZDIZ
T548uTIhISFca/709/c/pUhc+/bt2xofH3+PO2IBgNraWiQkJHQ8ffr0A2VlZbrYsPvvv3/y/v37N//444+D3BELABQUFJi+/fbbYUePHv3mlVdeaTbvxiaR
CzOaJ1SWl7OSgmIQI4ARJ4FxxXDPiGQyId0/xhyko/xj6k/7fSYIIOCYtcra/9jSL9bvtuxulJvNpxPE7ZW1Uj9w6YBeSoHGjK0BdxVcNPdIdRWWFJWVnmO4
y/9lKAKRVlrSRNerBn03OjLO+fkKVjHT+WjhKdsXisTYGiIyEQCHEo2IMXph0nbxiejPF9w0aZvlHUFgYp3EopsntWRG9uWUbZbJ2uLdN1us1qrahwko1dTV
qQbrAwcJRjJFNzh+PcjOzh6k3Ty6dOlSEBERsREAgoODd/n6+qqTkCQJOTk5A69mvKaAc878/f239ejR47S2PCMjo7/zH2R2dvb12uugoKBDqN9P0QXTF0+/
/hAOPV2AAq9bcesvt4bc+vIVT74RCAsL+6xr164ZzuUVFRWtAeDxxx8fnZCQMC81NVV9qTGbzejTp0/GwIEDT0dEROjirrKysvzOnz//5OrVq81XOiciovT0
9Njvv//+b1pVaYcOHUpvvPHGM9ddd90ls9nRPeccP/3005ADBw48rZQFBwfvFwT9npqfn98HTjh16tTk06dPR2jLunfvfmzNmjV7AUAURVNKSsrmn376qa/2
dzQkJKT8+uuvT+7Xr1+ayeQwqZ0/fz7w9OnTloY8CgsLC7seOXKkm7ZMEAS0bds2EQCmTZt29759+25XvA6JCFFRUTmDBg1K7tWrV4ay/vbt25f06NFjwfLl
y1Wv0pkzZ/b5448/Xjt16lSotv+oqKi8G2644URkZORlbfmePXt6JCYmug0SvxI0zVuM89GFuQWqFxgxu9XaQRqkuaf5yZyvnQmGAcAfVdw2/I/XPm+ymuPL
CZbc0iw+kjj/Tp6o7od+s69DLwVACWjUvqTbpRknby6NV5puCHLaQXSuvnBIAlxbjzivsc3aPm5ZqbbplG3iM8SEeVp7kc5AQ8yXMbbaaDb+TAbjkxx1GZbc
6N84jBAM/5jylWWE9lZs9OLzNptVrD+JpZvgUNXbjo1z26QReOaZZ65PSUnR/dG3b9/+xJIlSy4B9s0vMjJSJ7Knpqb2efrpp3VqtD8LkiQRACk4OFh3zs+Z
M2eCLl68qEpQTz755MDU1NT/U67Dw8PLw8LCNjZlrDfeeKNFipSy9hROhUVRVGZHY8enZfXVnwaLxVLm4+Pjkm2htrbWDwB69Oixq1+/fu/36tUrHQA6dep0
OSYm5tXx48dfc+DAgcjRo0ffMmjQIJ1kdfz48Z6JiYl3A0BgYODOsWPHrrrnnnv+HhERUa6t16lTp9K777573dixY1eNHTt2VYcOHbYDdptgq1atxNtuu22f
n5+fzWg0YsyYMT+NHTv25l9++aX7Qw891O2ee+5Z7+fnp76IVlRUUEZGxnBN32u7deum20TPnz9/7XPPPaeTUnJycm4tL3dMSxAEtG/fXpXkz549+8zu3bt1
asMBAwYkjR49+p6DBw/2GDt2bPcJEybEaYns6NGjUcePH38a9SAhIaGV1WpFhw4digYPHnxo0KBBR4cMGZIVGhoaK89rVF5ensqgvXv3Pjdq1KgB+/fv73Hf
ffdF3XPPPa8PHDjw/M0337zu448//kDb94ULF8Q//vhDJUzGGMaNG/fj7bff3ufXX3/9v+HDh18/ZMiQI8p9zjlOnTo1ZPbs2VelgVDHa2zFkZte8C0tLB1k
s0mqOzGzSylcJQ2B7G7IAuOqBEMa1Rizt3FIK8SZvW4hQ+34REtsQcMzcY/4aZYKUwvpbuI2O8E4uxlrfMhUqPdcXYS5YifRSDNKN1xTR9eP0z3uaOI0nt3Z
DJwDNunHz6IX7dSuZfJ28UYIbBnXzFz9xx0/5X4aeCPWO7kp8+AgIzcatsTEzdO91ZReKlwDSUpzJRjFZ4JD9zz0qsi/jdv6fJv65+Me6enpU9PT01Wxn4gQ
FBSk/uJbLJaKtm3b/qFtc+nSJd+MjIyHr2S8K0X79u23tGvXTrV8W61WZGVlDVKus7KyHsrMzPRWrjt37nx81apVCY3tn4jot6rfPtqLvde1Qqvq62zXrVzz
8ppGt78aMMZcCIxzLgDArFmzqj/55JM5I0eOHDJ+/PhtN9100+KPP/54nsViPxZ87dq1Rzt37vyF/KIIACgtLaWCgoIBALBly5Z/xMfHz+7Zs+dio9Go00qY
TKbaXr16LYyPj58dHx8/e8uWLaq95b333vvpxhtvvHnChAkvT5gwYWf//v3vWLPG/jxmzZpVvWXLlhk9e/bUqRxLS0s7KZ+XLFmS0aFDB11mhvT0dN+MjAzV
y1IURUNeXp7uxaZ79+65nTp1UgOlL126NK6yslL9YwoKCqrq1auX5f33398JABaLpSYqKmpajx490pU61dXVyM3N1bnVu0Pfvn3PjBw5cvy+fftu2L9/f/+h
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
'@
