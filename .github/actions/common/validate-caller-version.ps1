<#
.SYNOPSIS
    Stops a workflow whose caller files were generated for another template version.
.DESCRIPTION
    Composite actions invoke this guard first. A missing or stale
    shared-template-version input fails with an instruction to regenerate the
    caller workflows from the shared ALM4Dataverse version they use. Bump the
    expected literal together with setup/common/shared-template-version.ps1 and
    pipelines/templates/steps/validate-shared-template-version.yml.
.PARAMETER ActualVersion
    Version passed by the caller workflow's shared-template-version input.
#>
[CmdletBinding()]
param(
    [Parameter()][AllowEmptyString()][string]$ActualVersion = ''
)

$ErrorActionPreference = 'Stop'
if ($ActualVersion -ne '10') {
    throw "ALM4D_OUTDATED_WORKFLOW: This workflow was generated for shared template version '$ActualVersion', but the ALM4Dataverse actions it references require version '10'. Treat this as an upgrade signal: when the repository follows a branch, run APPLY-CONFIG (or setup-github.ps1 -ApplyConfig with the latest tooling) to regenerate this file; when it uses a fixed version, upgrade or pin the shared version first. Do not edit it by hand."
}
