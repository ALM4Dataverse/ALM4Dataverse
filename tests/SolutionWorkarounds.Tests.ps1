<#
.SYNOPSIS
    Tests for solution packaging workarounds.
.DESCRIPTION
    Covers workaround configuration defaults, source-tree repair of decoded
    botcomponent file attachment folders and packed solution archive entry repair.
    No tenant or Dataverse connection is needed.
#>

BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/solution-workarounds.ps1')

    Add-Type -AssemblyName System.IO.Compression.FileSystem

    function New-WorkaroundTestPackage {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixture writes only under the Pester TestDrive.')]
        param(
            [Parameter(Mandatory)][string]$Path,
            [Parameter(Mandatory)][hashtable]$Entries
        )
        if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
        $archive = [System.IO.Compression.ZipFile]::Open($Path, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($name in $Entries.Keys) {
                $entry = $archive.CreateEntry($name)
                $stream = $entry.Open()
                try {
                    if ($Entries[$name] -is [byte[]]) {
                        $stream.Write($Entries[$name], 0, $Entries[$name].Length)
                    }
                    else {
                        $writer = [System.IO.StreamWriter]::new($stream)
                        try { $writer.Write([string]$Entries[$name]) } finally { $writer.Dispose() }
                    }
                }
                finally {
                    $stream.Dispose()
                }
            }
        }
        finally {
            $archive.Dispose()
        }
    }

    function Get-WorkaroundTestPackage {
        param([Parameter(Mandatory)][string]$Path)
        $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
        try {
            $result = [ordered]@{}
            foreach ($entry in $archive.Entries | Sort-Object FullName) {
                if ($entry.FullName.EndsWith('/')) { continue }
                $reader = [System.IO.StreamReader]::new($entry.Open())
                try { $result[$entry.FullName] = $reader.ReadToEnd() } finally { $reader.Dispose() }
            }
            return $result
        }
        finally {
            $archive.Dispose()
        }
    }
}

Describe 'Workaround settings' {
    It 'enables the agent file attachment workaround by default' -ForEach @(
        @{ Config = @{} }
        @{ Config = @{ workarounds = $null } }
        @{ Config = @{ workarounds = @{} } }
        @{ Config = @{ workarounds = @{ agentFileAttachmentPaths = $null } } }
        @{ Config = @{ workarounds = @{ agentFileAttachmentPaths = '' } } }
    ) {
        $settings = Get-AlmWorkaroundSetting -Config $Config
        $settings['agentFileAttachmentPaths'] | Should -BeTrue
    }

    It 'honors an explicit opt-out' {
        $settings = Get-AlmWorkaroundSetting -Config @{ workarounds = @{ agentFileAttachmentPaths = $false } }
        $settings['agentFileAttachmentPaths'] | Should -BeFalse
    }

    It 'rejects invalid workaround configuration' -ForEach @(
        @{ Config = @{ workarounds = 'invalid' } }
        @{ Config = @{ workarounds = @{ agentFileAttachmentPaths = 'false' } } }
    ) {
        { Get-AlmWorkaroundSetting -Config $Config } | Should -Throw '*workarounds*'
    }
}

Describe 'Agent file attachment source repair' {
    It 'restores encoded file names and leaves flat or unrelated files alone' {
        $solutionPath = Join-Path $TestDrive 'solution'
        $filedataPath = Join-Path $solutionPath 'botcomponents/testcomp/filedata'
        $nestedFile = Join-Path $filedataPath 'references/REFERENCE-doc.md'
        $flatFile = Join-Path $filedataPath 'references%2Fother.md'
        $componentFile = Join-Path $solutionPath 'botcomponents/testcomp/botcomponent.xml'
        $otherFile = Join-Path $solutionPath 'botcomponents/othercomp/botcomponent.xml'
        foreach ($path in @($nestedFile, $flatFile, $componentFile, $otherFile)) {
            $directory = Split-Path -Parent $path
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
        }
        Set-Content -LiteralPath $nestedFile -Value 'nested content' -NoNewline
        Set-Content -LiteralPath $flatFile -Value 'flat content' -NoNewline
        Set-Content -LiteralPath $componentFile -Value '<botcomponent />' -NoNewline
        Set-Content -LiteralPath $otherFile -Value '<other />' -NoNewline

        $changes = @(Repair-AlmAgentFileAttachmentSource -SolutionPath $solutionPath)

        $changes.Count | Should -Be 1
        $changes[0].OldPath | Should -Be 'botcomponents/testcomp/filedata/references/REFERENCE-doc.md'
        $changes[0].NewPath | Should -Be 'botcomponents/testcomp/filedata/references%2FREFERENCE-doc.md'
        Test-Path -LiteralPath $nestedFile | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $filedataPath 'references') | Should -BeFalse
        Get-Content -LiteralPath (Join-Path $filedataPath 'references%2FREFERENCE-doc.md') -Raw | Should -Be 'nested content'
        Get-Content -LiteralPath $flatFile -Raw | Should -Be 'flat content'
        Get-Content -LiteralPath $componentFile -Raw | Should -Be '<botcomponent />'
        Get-Content -LiteralPath $otherFile -Raw | Should -Be '<other />'

        @(Repair-AlmAgentFileAttachmentSource -SolutionPath $solutionPath).Count | Should -Be 0
    }

    It 'joins deeper decoded path segments with %2F' {
        $solutionPath = Join-Path $TestDrive 'deep'
        $nestedFile = Join-Path $solutionPath 'botcomponents/comp/filedata/a/b/file.txt'
        New-Item -ItemType Directory -Path (Split-Path -Parent $nestedFile) -Force | Out-Null
        Set-Content -LiteralPath $nestedFile -Value 'deep' -NoNewline

        $changes = @(Repair-AlmAgentFileAttachmentSource -SolutionPath $solutionPath)

        $changes.Count | Should -Be 1
        $changes[0].NewPath | Should -Be 'botcomponents/comp/filedata/a%2Fb%2Ffile.txt'
        Get-Content -LiteralPath (Join-Path $solutionPath 'botcomponents/comp/filedata/a%2Fb%2Ffile.txt') -Raw | Should -Be 'deep'
    }

    It 'returns no changes when there are no botcomponents' {
        $solutionPath = Join-Path $TestDrive 'empty'
        New-Item -ItemType Directory -Path $solutionPath -Force | Out-Null
        @(Repair-AlmAgentFileAttachmentSource -SolutionPath $solutionPath).Count | Should -Be 0
    }

    It 'refuses to overwrite an existing flat attachment' {
        $solutionPath = Join-Path $TestDrive 'collision'
        $filedataPath = Join-Path $solutionPath 'botcomponents/comp/filedata'
        New-Item -ItemType Directory -Path (Join-Path $filedataPath 'references') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $filedataPath 'references/REFERENCE-doc.md') -Value 'nested'
        Set-Content -LiteralPath (Join-Path $filedataPath 'references%2FREFERENCE-doc.md') -Value 'flat'

        { Repair-AlmAgentFileAttachmentSource -SolutionPath $solutionPath } | Should -Throw '*already exists*'
        Test-Path -LiteralPath (Join-Path $filedataPath 'references/REFERENCE-doc.md') | Should -BeTrue
    }

    It 'uses botcomponent.xml expected names for flat decoded names with spaces, commas and hashes' {
        $solutionPath = Join-Path $TestDrive 'metadata-flat'
        $componentPath = Join-Path $solutionPath 'botcomponents/comp'
        $filedataPath = Join-Path $componentPath 'filedata'
        New-Item -ItemType Directory -Path $filedataPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $componentPath 'botcomponent.xml') -Value @'
<botcomponent schemaname="comp">
  <componenttype>14</componenttype>
  <filedata mimetype="text/markdown">Orders%2C%20Subscriptions%20%231.md</filedata>
</botcomponent>
'@ -NoNewline
        $decodedFile = Join-Path $filedataPath 'Orders, Subscriptions #1.md'
        Set-Content -LiteralPath $decodedFile -Value 'attachment' -NoNewline

        $changes = @(Repair-AlmAgentFileAttachmentSource -SolutionPath $solutionPath)

        $changes.Count | Should -Be 1
        $changes[0].NewPath | Should -Be 'botcomponents/comp/filedata/Orders%2C%20Subscriptions%20%231.md'
        Test-Path -LiteralPath $decodedFile | Should -BeFalse
        Get-Content -LiteralPath (Join-Path $filedataPath 'Orders%2C%20Subscriptions%20%231.md') -Raw | Should -Be 'attachment'
    }

    It 'uses botcomponent.xml expected names for nested decoded paths with encoded characters' {
        $solutionPath = Join-Path $TestDrive 'metadata-nested'
        $componentPath = Join-Path $solutionPath 'botcomponents/comp'
        $filedataPath = Join-Path $componentPath 'filedata'
        $nestedFile = Join-Path $filedataPath 'references/Orders, Subscriptions #1.md'
        New-Item -ItemType Directory -Path (Split-Path -Parent $nestedFile) -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $componentPath 'botcomponent.xml') -Value @'
<botcomponent schemaname="comp">
  <filedata mimetype="text/markdown">references%2FOrders%2C%20Subscriptions%20%231.md</filedata>
</botcomponent>
'@ -NoNewline
        Set-Content -LiteralPath $nestedFile -Value 'nested attachment' -NoNewline

        $changes = @(Repair-AlmAgentFileAttachmentSource -SolutionPath $solutionPath)

        $changes.Count | Should -Be 1
        $changes[0].OldPath | Should -Be 'botcomponents/comp/filedata/references/Orders, Subscriptions #1.md'
        $changes[0].NewPath | Should -Be 'botcomponents/comp/filedata/references%2FOrders%2C%20Subscriptions%20%231.md'
        Test-Path -LiteralPath $nestedFile | Should -BeFalse
        Get-Content -LiteralPath (Join-Path $filedataPath 'references%2FOrders%2C%20Subscriptions%20%231.md') -Raw | Should -Be 'nested attachment'
    }

    It 'throws when metadata matches both encoded and decoded source files' {
        $solutionPath = Join-Path $TestDrive 'metadata-collision'
        $componentPath = Join-Path $solutionPath 'botcomponents/comp'
        $filedataPath = Join-Path $componentPath 'filedata'
        New-Item -ItemType Directory -Path $filedataPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $componentPath 'botcomponent.xml') -Value '<botcomponent><filedata>Report%20%231.md</filedata></botcomponent>' -NoNewline
        $encodedFile = Join-Path $filedataPath 'Report%20%231.md'
        $decodedFile = Join-Path $filedataPath 'Report #1.md'
        Set-Content -LiteralPath $encodedFile -Value 'encoded' -NoNewline
        Set-Content -LiteralPath $decodedFile -Value 'decoded' -NoNewline

        { Repair-AlmAgentFileAttachmentSource -SolutionPath $solutionPath } | Should -Throw '*multiple files match expected filedata name*'
        Test-Path -LiteralPath $encodedFile | Should -BeTrue
        Test-Path -LiteralPath $decodedFile | Should -BeTrue
    }

    It 'leaves an already encoded flat file untouched when metadata matches' {
        $solutionPath = Join-Path $TestDrive 'metadata-correct'
        $componentPath = Join-Path $solutionPath 'botcomponents/comp'
        $filedataPath = Join-Path $componentPath 'filedata'
        New-Item -ItemType Directory -Path $filedataPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $componentPath 'botcomponent.xml') -Value '<botcomponent><filedata>Report%20%231.md</filedata></botcomponent>' -NoNewline
        Set-Content -LiteralPath (Join-Path $filedataPath 'Report%20%231.md') -Value 'attachment' -NoNewline

        @(Repair-AlmAgentFileAttachmentSource -SolutionPath $solutionPath).Count | Should -Be 0
        Test-Path -LiteralPath (Join-Path $filedataPath 'Report%20%231.md') | Should -BeTrue
    }

    It 'throws for malformed botcomponent.xml metadata or unsafe expected names' {
        $malformedPath = Join-Path $TestDrive 'malformed'
        $componentPath = Join-Path $malformedPath 'botcomponents/comp'
        New-Item -ItemType Directory -Path (Join-Path $componentPath 'filedata') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $componentPath 'botcomponent.xml') -Value '<botcomponent><filedata>' -NoNewline
        Set-Content -LiteralPath (Join-Path $componentPath 'filedata/file.md') -Value 'attachment' -NoNewline
        { Repair-AlmAgentFileAttachmentSource -SolutionPath $malformedPath } | Should -Throw '*botcomponent.xml*'

        $unsafePath = Join-Path $TestDrive 'unsafe'
        $unsafeComponentPath = Join-Path $unsafePath 'botcomponents/comp'
        New-Item -ItemType Directory -Path (Join-Path $unsafeComponentPath 'filedata') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $unsafeComponentPath 'botcomponent.xml') -Value '<botcomponent><filedata>../escape.md</filedata></botcomponent>' -NoNewline
        Set-Content -LiteralPath (Join-Path $unsafeComponentPath 'filedata/file.md') -Value 'attachment' -NoNewline
        { Repair-AlmAgentFileAttachmentSource -SolutionPath $unsafePath } | Should -Throw '*invalid filedata name*'
    }

    It 'supports WhatIf without moving files' {
        $solutionPath = Join-Path $TestDrive 'whatif'
        $nestedFile = Join-Path $solutionPath 'botcomponents/comp/filedata/references/REFERENCE-doc.md'
        New-Item -ItemType Directory -Path (Split-Path -Parent $nestedFile) -Force | Out-Null
        Set-Content -LiteralPath $nestedFile -Value 'nested' -NoNewline

        $changes = @(Repair-AlmAgentFileAttachmentSource -SolutionPath $solutionPath -WhatIf)

        $changes.Count | Should -Be 0
        Test-Path -LiteralPath $nestedFile | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $solutionPath 'botcomponents/comp/filedata/references%2FREFERENCE-doc.md') | Should -BeFalse
    }
}

Describe 'Agent file attachment package repair' {
    It 'renames nested botcomponent filedata entries and preserves all content' {
        $packagePath = Join-Path $TestDrive 'solution.zip'
        $flatPath = 'botcomponents/flat/filedata/references%2FREFERENCE-doc.md'
        $nestedPath = 'botcomponents/comp/filedata/references/REFERENCE-doc.md'
        $deepPath = 'botcomponents/comp/filedata/a/b/file.txt'
        New-WorkaroundTestPackage -Path $packagePath -Entries ([ordered]@{
                'customizations.xml'                         = '<customizations />'
                'solution.xml'                               = '<solution />'
                $flatPath                                    = 'flat content'
                $nestedPath                                  = 'nested content'
                $deepPath                                    = 'deep content'
                'botcomponents/comp/botcomponent.xml'        = '<botcomponent />'
                'botcomponents/comp/other/references/a.md'   = 'unrelated'
            })

        $changes = @(Repair-AlmAgentFileAttachmentPackage -PackagePath $packagePath)

        $changes.Count | Should -Be 2
        $changes.OldPath | Should -Contain $nestedPath
        $changes.OldPath | Should -Contain $deepPath
        $entries = Get-WorkaroundTestPackage -Path $packagePath
        $entries.Keys | Should -Contain 'botcomponents/comp/filedata/references%2FREFERENCE-doc.md'
        $entries.Keys | Should -Contain 'botcomponents/comp/filedata/a%2Fb%2Ffile.txt'
        $entries.Keys | Should -Not -Contain $nestedPath
        $entries.Keys | Should -Not -Contain $deepPath
        $entries['botcomponents/comp/filedata/references%2FREFERENCE-doc.md'] | Should -Be 'nested content'
        $entries['botcomponents/comp/filedata/a%2Fb%2Ffile.txt'] | Should -Be 'deep content'
        $entries[$flatPath] | Should -Be 'flat content'
        $entries['customizations.xml'] | Should -Be '<customizations />'
        $entries['solution.xml'] | Should -Be '<solution />'
        $entries['botcomponents/comp/botcomponent.xml'] | Should -Be '<botcomponent />'
        $entries['botcomponents/comp/other/references/a.md'] | Should -Be 'unrelated'

        @(Repair-AlmAgentFileAttachmentPackage -PackagePath $packagePath).Count | Should -Be 0
    }

    It 'leaves an already-correct package untouched' {
        $packagePath = Join-Path $TestDrive 'correct.zip'
        New-WorkaroundTestPackage -Path $packagePath -Entries ([ordered]@{
                'customizations.xml'                       = '<customizations />'
                'botcomponents/comp/filedata/references%2FREFERENCE-doc.md' = 'content'
            })
        $before = Get-Content -LiteralPath $packagePath -AsByteStream -Raw

        @(Repair-AlmAgentFileAttachmentPackage -PackagePath $packagePath).Count | Should -Be 0

        $after = Get-Content -LiteralPath $packagePath -AsByteStream -Raw
        [Convert]::ToBase64String($after) | Should -Be ([Convert]::ToBase64String($before))
    }

    It 'throws when the target entry already exists' {
        $packagePath = Join-Path $TestDrive 'collision.zip'
        New-WorkaroundTestPackage -Path $packagePath -Entries ([ordered]@{
                'botcomponents/comp/filedata/references/REFERENCE-doc.md'   = 'nested'
                'botcomponents/comp/filedata/references%2FREFERENCE-doc.md' = 'flat'
            })

        { Repair-AlmAgentFileAttachmentPackage -PackagePath $packagePath } | Should -Throw '*already exists*'
        (Get-WorkaroundTestPackage -Path $packagePath).Keys | Should -Contain 'botcomponents/comp/filedata/references/REFERENCE-doc.md'
    }

    It 'throws when the package does not exist' {
        { Repair-AlmAgentFileAttachmentPackage -PackagePath (Join-Path $TestDrive 'missing.zip') } | Should -Throw '*not found*'
    }

    It 'uses botcomponent.xml metadata for decoded spaces, commas and hashes in packages' {
        $packagePath = Join-Path $TestDrive 'metadata.zip'
        New-WorkaroundTestPackage -Path $packagePath -Entries ([ordered]@{
                'botcomponents/comp/botcomponent.xml'                         = '<botcomponent><filedata>Orders%2C%20Subscriptions%20%231.md</filedata></botcomponent>'
                'botcomponents/comp/filedata/Orders, Subscriptions #1.md'     = 'attachment'
                'botcomponents/nested/botcomponent.xml'                       = '<botcomponent><filedata>references%2FOrders%2C%20Subscriptions%20%231.md</filedata></botcomponent>'
                'botcomponents/nested/filedata/references/Orders, Subscriptions #1.md' = 'nested'
            })

        $changes = @(Repair-AlmAgentFileAttachmentPackage -PackagePath $packagePath)

        $changes.Count | Should -Be 2
        $entries = Get-WorkaroundTestPackage -Path $packagePath
        $entries['botcomponents/comp/filedata/Orders%2C%20Subscriptions%20%231.md'] | Should -Be 'attachment'
        $entries['botcomponents/nested/filedata/references%2FOrders%2C%20Subscriptions%20%231.md'] | Should -Be 'nested'
        $entries.Keys | Should -Not -Contain 'botcomponents/comp/filedata/Orders, Subscriptions #1.md'
        $entries.Keys | Should -Not -Contain 'botcomponents/nested/filedata/references/Orders, Subscriptions #1.md'
    }

    It 'uses the exact expected name from botcomponent.xml metadata' {
        $packagePath = Join-Path $TestDrive 'metadata-literal.zip'
        New-WorkaroundTestPackage -Path $packagePath -Entries ([ordered]@{
                'botcomponents/comp/botcomponent.xml'          = '<botcomponent><filedata>Report #1.md</filedata></botcomponent>'
                'botcomponents/comp/filedata/Report%20%231.md' = 'attachment'
            })

        $changes = @(Repair-AlmAgentFileAttachmentPackage -PackagePath $packagePath)

        $changes.Count | Should -Be 1
        (Get-WorkaroundTestPackage -Path $packagePath)['botcomponents/comp/filedata/Report #1.md'] | Should -Be 'attachment'
    }

    It 'supports WhatIf without rewriting the package' {
        $packagePath = Join-Path $TestDrive 'whatif.zip'
        New-WorkaroundTestPackage -Path $packagePath -Entries ([ordered]@{
                'botcomponents/comp/filedata/references/REFERENCE-doc.md' = 'nested'
            })
        $before = Get-Content -LiteralPath $packagePath -AsByteStream -Raw

        @(Repair-AlmAgentFileAttachmentPackage -PackagePath $packagePath -WhatIf).Count | Should -Be 0

        $after = Get-Content -LiteralPath $packagePath -AsByteStream -Raw
        [Convert]::ToBase64String($after) | Should -Be ([Convert]::ToBase64String($before))
    }
}
