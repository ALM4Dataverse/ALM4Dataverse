# ALM-033: Environment values could not be checked

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

Guided setup tried to discover which environment variables and connection references the selected solutions and Copilot Managed Runtime apps need, but could not complete the check. The warning names the affected solutions and whether no configured branch has a development environment or the discovery failed.

## Potential impact

The environments may be missing required values without setup warning you about each one. Deployment or import can then fail in the target environment because a value or connection reference is absent, and you lose the early warning that guided setup normally gives.

## Solution

In guided setup, open **Choose branches and environments** and make sure a development environment is configured on a branch, then confirm the signed-in account can read the solutions in that environment and review the environment values again. Alternatively check the `environmentValueSources` settings in **Advanced > Configure environment value sources** or `alm-config.psd1`, then rerun setup.

**Why BUILD cannot assess this offline:** environment value requirements come from solution components, connection references and environment variable definitions discovered in the live development Dataverse environment. The repository does not contain that component inventory, so BUILD cannot decide which values are required and marks the rule unassessed.

See [Dataverse runtime values](../../setup/dataverse-runtime-values.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an accepted warning.

**Verify the fix.** Repeat discovery with access to the relevant development solution. A check that could not run is not evidence that the target needs no settings.
