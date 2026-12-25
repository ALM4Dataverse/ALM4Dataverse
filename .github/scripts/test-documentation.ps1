#Requires -Version 7.0
#Requires -Modules powershell-yaml

<#
.SYNOPSIS
    Validates local Markdown links, fenced examples and configuration references.
.PARAMETER Paths
    Explicit Markdown files; otherwise checks the root README, AGENTS, CONTRIBUTING
    and SECURITY files, docs, the contributor guides, the scaffolded AGENTS file and
    the scripts README.
.PARAMETER SkipCoverage
    Skips configuration/action/template reference checks, not links or examples.
.DESCRIPTION
    Parses PowerShell, YAML and JSON examples without executing them. External
    links are not fetched. Collects failures across files and throws once at the end.
#>
param(
    [string[]]$Paths = @(),
    [switch]$SkipCoverage
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
if ($Paths.Count -eq 0) {
    $Paths = @('README.md', 'AGENTS.md', 'CONTRIBUTING.md', 'SECURITY.md' | ForEach-Object { Join-Path $repoRoot $_ }) +
        @(Get-ChildItem (Join-Path $repoRoot 'docs') -Filter '*.md' -Recurse | Select-Object -ExpandProperty FullName) +
        @(Get-ChildItem (Join-Path $repoRoot '.github/contributing') -Filter '*.md' | Select-Object -ExpandProperty FullName) +
        @((Join-Path $repoRoot 'copy-to-your-repo/AGENTS.md'), (Join-Path $PSScriptRoot 'README.md'))
}

$failures = [System.Collections.Generic.List[string]]::new()
$headingCache = @{}
$linkCount = 0
$exampleCount = 0
$null = ConvertFrom-Markdown -InputObject '# Documentation validation'
$pipelineBuilder = [Markdig.MarkdownPipelineBuilder]::new()
$null = [Markdig.MarkdownExtensions]::UseAutoIdentifiers($pipelineBuilder, [Markdig.Extensions.AutoIdentifiers.AutoIdentifierOptions]::GitHub)
$markdownPipeline = $pipelineBuilder.Build()

function Get-HeadingId {
    # Cache IDs from the same GitHub-style heading renderer used for anchor checks;
    # punctuation, duplicate headings and escaped text cannot be matched by title alone.
    param([string]$Path)

    if (-not $headingCache.ContainsKey($Path)) {
        $html = [Markdig.Markdown]::ToHtml((Get-Content -LiteralPath $Path -Raw), $markdownPipeline)
        $headingCache[$Path] = @(
            [regex]::Matches($html, '\bid="([^"]+)"') |
                ForEach-Object { [System.Net.WebUtility]::HtmlDecode($_.Groups[1].Value) }
        )
    }
    return $headingCache[$Path]
}

foreach ($path in $Paths) {
    $file = Get-Item -LiteralPath $path
    $text = Get-Content -LiteralPath $file.FullName -Raw
    $null = Get-HeadingId -Path $file.FullName
    $document = [Markdig.Markdown]::Parse($text)

    foreach ($node in [Markdig.Syntax.MarkdownObjectExtensions]::Descendants($document)) {
        if ($node -is [Markdig.Syntax.Inlines.LinkInline] -and $node.Url) {
            if ($node.Url -match '^https://alm4dataverse\.github\.io(?:[/?#]|$)') {
                $uri = [Uri]$node.Url
                $sitePath = [Uri]::UnescapeDataString($uri.AbsolutePath.Trim('/'))
                $siteSegments = @($sitePath.Split('/', [StringSplitOptions]::RemoveEmptyEntries))
                # Versioned ALM4Dataverse pages mirror the local docs tree. Other
                # project sections and unversioned redirects stay external.
                if ($siteSegments.Count -gt 0 -and
                    $siteSegments[0] -match '^(?:stable|latest|v\d+\.\d+\.\d+(?:\.\d+)?)$') {
                    $linkCount++
                    if ($siteSegments.Count -gt 1) {
                        $relativePage = $siteSegments[1..($siteSegments.Count - 1)] -join '/'
                        $pageStem = Join-Path (Join-Path $repoRoot 'docs') $relativePage
                        $target = @("$pageStem.md", (Join-Path $pageStem 'index.md')) |
                            Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
                            Select-Object -First 1
                        if (-not $target) {
                            $failures.Add("$($file.Name): missing documentation site page '$($node.Url)'.")
                        }
                        elseif ($uri.Fragment) {
                            $fragment = [Uri]::UnescapeDataString($uri.Fragment.TrimStart('#'))
                            if ($fragment -notin @(Get-HeadingId -Path $target)) {
                                $failures.Add("$($file.Name): missing documentation site heading '$($node.Url)'.")
                            }
                        }
                    }
                }
            }
            elseif ($node.Url -notmatch '^(?:[a-z][a-z0-9+.-]*:|//)') {
                $linkCount++
                # Query strings are not filesystem paths; decode escaped path characters
                # only after separating the fragment and query components.
                $parts = $node.Url -split '#', 2
                $relativePath = [Uri]::UnescapeDataString(($parts[0] -split '\?', 2)[0])
                $target = if ($relativePath) {
                    [IO.Path]::GetFullPath((Join-Path $file.DirectoryName $relativePath))
                }
                else {
                    $file.FullName
                }

                if (-not (Test-Path -LiteralPath $target)) {
                    $failures.Add("$($file.Name): missing link target '$($node.Url)'.")
                }
                elseif ($parts.Count -gt 1 -and $parts[1] -and [IO.Path]::GetExtension($target) -eq '.md') {
                    $fragment = [Uri]::UnescapeDataString($parts[1])
                    if ($fragment -notin @(Get-HeadingId -Path $target)) {
                        $failures.Add("$($file.Name): missing heading '$($node.Url)'.")
                    }
                }
            }
        }

        if ($node -is [Markdig.Syntax.FencedCodeBlock]) {
            $language = [string]$node.Info
            $code = $node.Lines.ToString()
            try {
                switch ($language.ToLowerInvariant()) {
                    'powershell' {
                        $tokens = $null
                        $parseErrors = $null
                        [void][System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$tokens, [ref]$parseErrors)
                        if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
                        $exampleCount++
                    }
                    'yaml' { $null = ConvertFrom-Yaml $code; $exampleCount++ }
                    'json' { $null = ConvertFrom-Json $code; $exampleCount++ }
                }
            }
            catch {
                $failures.Add("$($file.Name): invalid $language example near line $($node.Line + 1): $($_.Exception.Message)")
            }
        }
    }
}

if (-not $SkipCoverage) {
    # Setup and the CLI open these pages from help links, so each page and heading must exist.
    $helpLinkCount = 0
    $helpSources = @(Get-ChildItem (Join-Path $repoRoot 'setup') -Filter '*.ps1' -Recurse) +
        @(Get-ChildItem (Join-Path $repoRoot 'cli') -Filter '*.ps1' -Recurse) +
        @(Get-ChildItem $repoRoot -Filter 'setup-*.ps1')
    foreach ($helpSource in $helpSources) {
        foreach ($match in [regex]::Matches((Get-Content $helpSource.FullName -Raw), '(?<page>docs/[a-z0-9/-]+\.md)(?:#(?<heading>[a-z0-9-]+))?')) {
            $helpLinkCount++
            $helpPage = Join-Path $repoRoot $match.Groups['page'].Value
            if (-not (Test-Path -LiteralPath $helpPage)) {
                $failures.Add("$($helpSource.Name): missing help page '$($match.Value)'.")
            }
            elseif ($match.Groups['heading'].Success -and $match.Groups['heading'].Value -notin @(Get-HeadingId -Path $helpPage)) {
                $failures.Add("$($helpSource.Name): missing help heading '$($match.Value)'.")
            }
        }
    }
    Write-Host "Checked $helpLinkCount help links from setup and the CLI."

    # These are reference-presence checks, not proof that the prose is semantically
    # complete. Contract accuracy still requires review against the consumers.
    $configReference = Get-Content (Join-Path $repoRoot 'docs/config/alm-config.md') -Raw
    $defaults = Import-PowerShellDataFile (Join-Path $repoRoot 'alm-config-defaults.psd1')
    $template = Import-PowerShellDataFile (Join-Path $repoRoot 'copy-to-your-repo/alm-config.psd1')
    foreach ($key in @($defaults.Keys) + @($template.Keys)) {
        if (-not $configReference.Contains([string]$key)) {
            $failures.Add("Configuration reference is missing '$key'.")
        }
    }
    # The index lists every top-level key; each feature page documents its nested keys.
    foreach ($contract in @(
            @{ Page = 'docs/setup/solutions-and-solution-checker.md'; Keys = @($defaults.solutionCheck.Keys) }
            @{ Page = 'docs/usage/writing-hooks.md'; Keys = @($template.hooks.Keys) }
        )) {
        $featureReference = Get-Content (Join-Path $repoRoot $contract.Page) -Raw
        foreach ($key in $contract.Keys) {
            if (-not $featureReference.Contains([string]$key)) {
                $failures.Add("'$($contract.Page)' is missing '$key'.")
            }
        }
    }

    $pipelineReference = Get-Content (Join-Path $repoRoot 'docs/config/pipelines.md') -Raw
    foreach ($actionFile in Get-ChildItem (Join-Path $repoRoot '.github/actions') -Filter 'action.yml' -Recurse) {
        $action = Get-Content $actionFile.FullName -Raw | ConvertFrom-Yaml
        foreach ($section in @('inputs', 'outputs')) {
            if ($action.ContainsKey($section)) {
                foreach ($key in $action[$section].Keys) {
                    if (-not $pipelineReference.Contains([string]$key)) {
                        $failures.Add("Action reference is missing '$key' from $($actionFile.Directory.Name) $section.")
                    }
                }
            }
        }
    }
    foreach ($templateFile in Get-ChildItem (Join-Path $repoRoot 'pipelines/templates') -Filter '*.yml' -Recurse) {
        $pipeline = Get-Content $templateFile.FullName -Raw | ConvertFrom-Yaml
        foreach ($parameter in $pipeline.parameters) {
            if (-not $pipelineReference.Contains([string]$parameter.name)) {
                $failures.Add("Template reference is missing '$($parameter.name)' from $($templateFile.Name).")
            }
        }
    }

    # Keep the per-group CLI reference synchronized with the implemented schema.
    $cliSchemaState = Join-Path ([IO.Path]::GetTempPath()) ("alm4d-docs-" + [guid]::NewGuid().ToString('N'))
    try {
        $pwshPath = [Environment]::ProcessPath
        $cliSchemaOutput = @(& $pwshPath -NoLogo -NoProfile -File (Join-Path $repoRoot 'cli/bin/alm4d.ps1') schema --state-dir $cliSchemaState --output json)
        if ($LASTEXITCODE -ne 0) {
            throw "alm4d schema failed with exit code $LASTEXITCODE."
        }
        $cliCommands = @((($cliSchemaOutput -join "`n") | ConvertFrom-Json).data.commands)
    }
    catch {
        $failures.Add("Could not read the alm4d schema for documentation coverage: $($_.Exception.Message)")
        $cliCommands = @()
    }
    finally {
        Remove-Item -LiteralPath $cliSchemaState -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($cliCommands.Count -gt 0) {
        $cliDocsDirectory = Join-Path $repoRoot 'docs/cli'
        $cliOverviewPath = Join-Path $cliDocsDirectory 'overview.md'
        $cliOverview = Get-Content -LiteralPath $cliOverviewPath -Raw
        $commandGroups = @($cliCommands | Group-Object { ($_.command -split ' ')[0] } | Sort-Object Name)
        $groupPageNames = @($commandGroups | ForEach-Object { "$($_.Name).md" })
        $requiredGroupHeadings = @('## Commands', '## Arguments And Options', '## Shared Options And Behavior', '## Related Pages')
        foreach ($group in $commandGroups) {
            if ($cliOverview -notmatch ('\]\(' + [regex]::Escape("$($group.Name).md") + '\)')) {
                $failures.Add("CLI overview is missing a link to command group 'docs/cli/$($group.Name).md'.")
            }
            $pagePath = Join-Path $cliDocsDirectory "$($group.Name).md"
            if (-not (Test-Path -LiteralPath $pagePath -PathType Leaf)) {
                $failures.Add("CLI documentation is missing command group page 'docs/cli/$($group.Name).md'.")
                continue
            }
            $pageText = Get-Content -LiteralPath $pagePath -Raw
            foreach ($heading in $requiredGroupHeadings) {
                if ($pageText -notmatch "(?m)^$([regex]::Escape($heading))\s*$") {
                    $failures.Add("CLI documentation page 'docs/cli/$($group.Name).md' is missing heading '$heading'.")
                }
            }
            if ($pageText -notmatch '\]\(overview\.md\)') {
                $failures.Add("CLI documentation page 'docs/cli/$($group.Name).md' must link to overview.md.")
            }
            foreach ($command in @($group.Group)) {
                if (-not $pageText.Contains("``alm4d $($command.command)``")) {
                    $failures.Add("CLI documentation page 'docs/cli/$($group.Name).md' is missing command 'alm4d $($command.command)'.")
                }
                foreach ($option in $command.options.PSObject.Properties) {
                    if (-not $pageText.Contains("--$($option.Name)")) {
                        $failures.Add("CLI documentation page 'docs/cli/$($group.Name).md' is missing option '--$($option.Name)' for 'alm4d $($command.command)'.")
                    }
                }
            }
        }
        $knownCliPages = @($groupPageNames + @('overview.md', 'agents.md'))
        foreach ($page in Get-ChildItem -LiteralPath $cliDocsDirectory -Filter '*.md' -File) {
            if ($page.Name -notin $knownCliPages) {
                $failures.Add("Unexpected CLI documentation page 'docs/cli/$($page.Name)' does not match a top-level command group in the alm4d schema.")
            }
        }
    }
}

if ($failures.Count) {
    throw ($failures -join [Environment]::NewLine)
}
Write-Host "PASS: $($Paths.Count) documentation files, $linkCount local or published documentation links, $exampleCount parsed examples."
if (-not $SkipCoverage) {
    Write-Host 'PASS: Configuration keys, hook names, action inputs/outputs, and template parameters are documented.'
}
