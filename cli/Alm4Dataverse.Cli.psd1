@{
    RootModule        = 'Alm4Dataverse.Cli.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = 'c5f0c7e1-9e6f-4a5d-9f66-2f6e3b16d4ad'
    Author            = 'ALM4Dataverse'
    CompanyName       = 'ALM4Dataverse'
    Copyright         = '(c) ALM4Dataverse contributors'
    Description       = 'Command-line interface for ALM4Dataverse setup, configuration and operations.'
    PowerShellVersion = '7.2'
    # The module exports only the two entry points unless ALM4D_CLI_TESTING is set.
    # The adapter names stay listed so Pester can resolve module mocks when that
    # opt-in is enabled; they are never exported by the normal module entry point.
    FunctionsToExport = @(
        'Invoke-Alm4dCli'
        'Get-Alm4dCommandCatalog'
        'Get-Alm4dGitHubToken'
        'Invoke-Alm4dGitHubApi'
        'Get-Alm4dAzDoToken'
        'Invoke-Alm4dAzDoApi'
        'Get-Alm4dGraphToken'
        'Invoke-Alm4dGraphApi'
        'Invoke-Alm4dProcess'
        'Invoke-Alm4dSetupScript'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
