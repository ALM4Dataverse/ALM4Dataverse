# ALM-033: Runtime value requirements could not be assessed

[Configuration warnings](../configuration-warnings.md) | Reported by guided setup only.

Guided setup tried to discover which environment variables and connection references the
selected solutions and CMR apps need, but could not complete the assessment. The message
names the affected solutions and whether no configured branch has a development
environment or the Dataverse discovery failed.

Configure a development environment on a branch and confirm the signed-in account can
read the solutions in that environment, then review the runtime values step again.

**Why BUILD cannot assess this offline:** runtime value requirements come from solution
components, connection references and environment variable definitions discovered in the
live development Dataverse environment. The repository does not contain that component
inventory, so BUILD cannot decide which values are required and marks the rule
unassessed rather than producing a misleading warning.

See [Dataverse runtime values](../../setup/dataverse-runtime-values.md) and
[suppressing warnings](../configuration-warnings.md#suppressing-warnings) to hide an
accepted warning.

**Verify the fix.** Repeat discovery with access to the relevant development solution. A check that couldn't run isn't evidence that the target needs no settings.
