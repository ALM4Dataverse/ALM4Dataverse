# Configuration Warnings

BUILD and guided setup report configuration warnings from one shared rule catalogue
implemented in [`pipelines/scripts/configuration-diagnostics.ps1`](../../pipelines/scripts/configuration-diagnostics.ps1).
Each warning has a stable ID and its own documentation page. BUILD log warnings link
directly to that page.

Warnings are advisory and never fail a build. Selections that make the pipeline fail are
validation errors handled by the normal runtime checks, not warnings. The shared rules
only use repository facts or checked-in files. Live environment data is added by guided
setup when it is available, and BUILD does not guess when a fact is unavailable.

| ID | Summary | Details |
| --- | --- | --- |
| ALM-WARN-001 | A solution component is not represented by the configured source mapping or project path. | [Unmapped solution component](warnings/alm-warn-001-unmapped-solution-component.md) |
| ALM-WARN-002 | A configuration key or hook stage is not understood by setup or the runtime. | [Unsupported configuration setting](warnings/alm-warn-002-unsupported-configuration-setting.md) |
| ALM-WARN-003 | A tool, module or NuGet setting differs from, floats away from, or is missing from the shared defaults. | [Runtime dependency advisory](warnings/alm-warn-003-runtime-dependency-advisory.md) |

## Suppressing warnings

Add `warningSuppressions` to `alm-config.psd1` to hide an accepted warning while
keeping the reason with the repository:

```powershell
warningSuppressions = @(
    @{
        id = 'ALM-WARN-001'
        scope = 'solutions/ContosoApp'
        reason = 'Code App source is maintained in another repository.'
    }
)
```

- `id` is a warning ID from the table above, or `*` to match every warning.
- `scope` is `global` (or omitted) to match every solution, or `solutions/<name>`
  to limit the suppression to one solution. Solution-scoped suppressions do not
  match configuration warnings that have no solution.
- `reason` must not be blank. Entries with an unknown ID, invalid scope or missing
  justification are ignored, so the warning remains visible, and `alm4d config validate`
  reports them as warnings.

The guided setup **Advanced > Warning suppressions** editor works in browser and
console setup, shows the configured entries, and requires a justification for each
addition or edit. BUILD and setup apply the same suppression matching. BUILD logs
write a plain informational line with the suppressed finding's scope and reason,
while the ordinary warning annotation is omitted.

Scripts and coding agents can use the [`alm4d warning` commands](../cli/warning.md) to
list, add, update and remove the same suppressions. Suppressions require a supported
ALM4Dataverse version profile with configuration warning support.

## Warnings not assessed by BUILD

Some setup warnings depend on live or target-specific facts and therefore are not emitted
by BUILD:

- Missing runtime values and secrets for connection references or environment variables.
- Entra federated credential checks and environment identity reuse.
- Git platform branch-protection or pull-request rules.
- Live classic Power Pages site discovery details that are not in repository files.

Guided setup continues to evaluate these when it has the required live connection and
will report them through the setup menu. New warnings must follow the same pattern: use
the shared catalogue, provide a stable ID and a dedicated documentation page, and
evaluate from repository facts or files whenever those facts are sufficient.
