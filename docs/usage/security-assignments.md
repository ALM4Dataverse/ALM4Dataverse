# Security Assignments

Security assignments apply environment-specific Dataverse security after data and the
`postDeploy` hook, and before post-deployment settings. You define them in guided setup. They connect solution components that ship in a solution to the users
and teams that exist in each target environment.

Role definitions ship in solutions, but who has them differs in each environment. To choose between
group teams, these rules and manual administration, see
[Decide who gains or loses access](../concepts/identities-and-access.md#decide-who-gains-or-loses-access).

Use them for:

- Column security profiles that must be assigned to a team.
- Additional security roles for a user or team.
- An exact set of direct roles in one business unit.
- Adding users to an existing owner team.

They do **not** create users, teams, roles, column security profiles, or connections, and they
don't remove a team, role, or profile. Those remain environment administration.

## At A Glance

| Question | Answer |
| --- | --- |
| When do you use it? | Users or teams that already exist need roles, column security or team membership after each deployment. |
| Where is it in setup? | **Advanced > Security assignments** |
| Which setting is it? | `securityAssignments` |
| Which command? | No dedicated command. [Inspect the configuration](../cli/config.md) |
| What should you know first? | It doesn't create users, teams or roles. |

## Before You Start

- The target user or team must exist, or be created by a solution, `data`, or a hook
  before the assignments run.
- The role or column security profile must exist. Roles are business-unit-specific.
- The deployment identity needs permission to assign roles, profiles, and owner-team
  membership. Setup's application user normally has System Administrator.
- Prefer Microsoft Entra group teams for stable membership. Their membership is managed
  in Entra ID, outside this configuration.

## Configure In Guided Setup

Choose **Advanced > Security assignments**. Setup writes the rules to `alm-config.psd1`;
DEPLOY, IMPORT and BUILD validation apply them later. Setup assigns nothing in Dataverse.

![Security assignments editor with seeded role, profile, and membership rules](../setup/screenshots/security-assignments-menu.png)

- Add role, column security profile or team membership rules. Role rules run in the listed
  order, so use **Move up** and **Move down** to change it.
- Pick users by UPN and teams by name from the DEV environment, or type them. Each target
  must contain the same names. If names differ per target, use a
  [`postDeploy` hook](writing-hooks.md) instead.
- **Max parallel** sets how many users or teams can change at once. **Excluded
  environments** lists the targets to skip.
- **Review configuration and warnings** shows errors, which block Preview and Apply, and
  the advisory warnings [`ALM-027` to `ALM-029`](../config/configuration-warnings.md).

Clearing every rule writes an empty configuration, which changes nothing at deployment.

The CLI has no command for these rules. The sections below explain what each kind of rule does and show
the entry that setup writes, for when you review a change or edit the file yourself.

## Add Roles

Choose the **Add** mode for a role rule:

```powershell
securityAssignments = @{
    securityRoles = @(
        @{
            mode             = 'Add'
            roleBusinessUnit = 'Contoso'
            roles            = @('Contoso App User')
            principal        = @{ type = 'Team'; name = 'Contoso App Team' }
        }
    )
}
```

`Add` grants the listed roles and leaves other direct roles alone. Omitting
`roleBusinessUnit` uses the root business unit for a user, or the team's business unit for
a team.

## Replace Direct Roles In One Business Unit

Choose the **Replace** mode for a role rule. In the file, it sits beside your other rules:

```powershell
securityAssignments = @{
    securityRoles = @(
        # Keep other securityRoles rules here.
        @{
            mode             = 'Replace'
            roleBusinessUnit = 'Contoso'
            roles            = @('Contoso App User', 'Contoso Reader', 'Basic User')
            principal        = @{ type = 'User'; name = 'maker@contoso.com' }
        }
    )
}
```

`Replace` makes the listed roles the only **direct** roles for that principal in
`Contoso`. It:

- Removes other direct roles from the `Contoso` business unit.
- Leaves roles from other business units alone.
- Leaves roles inherited through team membership alone.
- Removes `Basic User` unless it is listed. Include it if the user should keep it.

Each business unit has its own copy of a role. To manage two business units, declare one
`Replace` rule for each. There is no all-business-units mode.

## Remove Listed Roles

Choose the **Remove** mode for a role rule. In the file, it sits beside your other rules:

```powershell
securityAssignments = @{
    securityRoles = @(
        # Keep other securityRoles rules here.
        @{
            mode             = 'Remove'
            roleBusinessUnit = 'Contoso'
            roles            = @('Legacy App User')
            principal        = @{ type = 'User'; name = 'former@contoso.com' }
        }
    )
}
```

`Remove` removes only the listed direct roles. Removing a role that is not assigned is a
no-op.

## Order Matters

Rules for one principal run sequentially in the order written. A later rule sees the
state left by earlier rules. For the same role in the same business unit, the last rule
wins.

| Rules in order | Result |
|---|---|
| `Add {A}`, `Remove {B}` | existing + `{A}` - `{B}` |
| `Remove {A}`, `Add {A}` | contains `A` |
| `Add {A}`, `Remove {A}` | does not contain `A` |
| `Replace {B}`, `Add {A}` | `{A, B}` |
| `Add {A}`, `Replace {B}` | `{B}` |

`maxParallel` lets distinct principals run at the same time. Rules for one principal are
always serialized. The default is `1`.

## Assign A Column Security Profile

Add a column security profile rule. In the file, it sits beside your other rules:

```powershell
securityAssignments = @{
    # Keep any securityRoles and teamMemberships entries here.
    columnSecurityProfiles = @(
        @{
            name      = 'Contoso Field Security'
            principal = @{ type = 'Team'; name = 'Contoso App Team' }
        }
    )
}
```

Profile assignments are additive. Assigning a profile to the default team of a business
unit grants it to every user in that unit; opt in with `systemManaged = $true` and review
the impact.

## Add Users To An Owner Team

Add a team membership rule. In the file, it sits beside your other rules:

```powershell
securityAssignments = @{
    # Keep any securityRoles and columnSecurityProfiles entries here.
    teamMemberships = @(
        @{
            team      = @{ name = 'Contoso App Team'; businessUnit = 'Contoso' }
            principal = @{ type = 'User'; name = 'maker@contoso.com' }
        }
    )
}
```

Membership is additive. Only regular owner teams are supported. Default/system-managed
teams, access teams, and Microsoft Entra group teams are rejected. Manage group-team
membership in Entra ID.

## Skip Environments

List the targets to skip in **Excluded environments**:

```powershell
securityAssignments = @{
    excludeEnvironments = @('BUILD-*', 'DEV-*')
    # other settings...
}
```

Patterns are case-insensitive PowerShell wildcards matched against
`ALM_ENVIRONMENT_NAME`. The generated BUILD, DEPLOY, and IMPORT workflows and pipelines
already set that name. An empty list means no environment is excluded. Setting `*`
disables assignments everywhere.

If exclusions are configured and the environment name is empty, deployment fails instead
of guessing. This protects direct script runs. When no exclusions are configured, the
environment name is optional, so a direct deployment without it still runs.

## Teams Created By Data

`data` runs first, then the `postDeploy` hook, then security assignments. A team created
or updated by a `data` entry is available by name.

- Version teams with a stable natural key. A team name is unique only within a business
  unit; include the business unit when names repeat.
- Use `onDelete = 'none'` for team entries referenced by security assignments. Otherwise
  removing the team from the data set deletes it, and the assignment fails afterward.
- Do not create or delete system-managed/default teams through `data`.
- Do not manage the same membership in both `data` and `teamMemberships`.

See [Version configuration data](versioning-configuration-data.md).

## Environment Analysis

COMPARE reports planned security changes when the target environment is not excluded.
The section shows additions, removals, unchanged assignments, and any rule that could not
be assessed. An excluded environment is reported as **Excluded** with the matching
pattern, not as unassessed.

COMPARE never changes security. It uses the same planner as DEPLOY, so the report and the
deployment use the same direct-assignment and per-business-unit rules.

## Settings Reference

| Setting | Type | Meaning |
| --- | --- | --- |
| `maxParallel` | Integer 1 to 8 | Maximum principals changed at once. Default `1`. Rules for one principal always run sequentially. |
| `excludeEnvironments` | Array of wildcard strings | Case-insensitive `-like` patterns matched against `ALM_ENVIRONMENT_NAME`. Matching environments skip assignment planning and writes. Default `@()`. |
| `securityRoles` | Array of rule hashtables | Role rules. Each rule targets exactly one principal. |
| `securityRoles[].mode` | `Add`, `Replace`, or `Remove` | `Add` grants; `Remove` removes listed direct roles; `Replace` makes the listed roles the only direct roles in `roleBusinessUnit`. Default `Add`. |
| `securityRoles[].roleBusinessUnit` | String | The business unit whose role copy is managed. Required for `Replace` and `Remove` with a user principal. Optional for `Add` (root unit) and for team principals (the team's unit). |
| `securityRoles[].roles` | Array of role names | Non-empty. Names resolve in the selected business unit. |
| `securityRoles[].principal` | Principal object | The user or team to change. |
| `columnSecurityProfiles` | Array of rule hashtables | Additive column security profile assignments. |
| `columnSecurityProfiles[].name` | String | Profile name, resolved in each target. |
| `columnSecurityProfiles[].principal` | Principal object | The user or team to change. |
| `teamMemberships` | Array of rule hashtables | Additive owner-team membership rules. |
| `teamMemberships[].team` | String or hashtable | Owner team name, optionally with `businessUnit`. |
| `teamMemberships[].principal` | Principal object | One user. `type` must be `User`. |

The configuration shape is validated before exclusions are evaluated, so a malformed
rule fails in every environment, including an excluded one.

A principal is exactly one user or team:

```powershell
principal = @{ type = 'User'; name = 'maker@contoso.com' }
principal = @{ type = 'Team'; name = 'Contoso App Team' }
principal = @{ type = 'Team'; name = 'Contoso'; businessUnit = 'Contoso'; systemManaged = $true }
```

- A team name must identify one team. Use `businessUnit` when names repeat.
- A system-managed/default team requires `systemManaged = $true`. A plain name that
  resolves to a default team fails rather than granting broad access by accident.
- Access teams cannot receive roles or profiles. Owner-team membership allows only a
  regular owner team; default, access, and Microsoft Entra group teams are rejected.

## Troubleshooting

| Symptom | Check |
|---|---|
| Deployment fails before changing security | A principal, role, profile, or business unit is missing or ambiguous. The error names the rule. |
| `ALM_ENVIRONMENT_NAME` is required | `excludeEnvironments` is configured but the operation did not supply an environment name. Run through the generated pipeline, or set the name explicitly. |
| `Replace` removed `Basic User` | Include `Basic User` in `roles` when it should stay. |
| A default team was rejected | Set `principal.systemManaged = $true` and confirm the business-unit-wide effect. `Replace` is not supported on a default team. |
| Team membership rejected | Only regular owner teams are supported. Use Entra ID for group-team membership and business units for default teams. |
| A team created by `data` is missing | The data entry runs after solutions. Confirm its team exists and the name matches, including business unit. |

See [Deploying](deploying.md) for the deployment sequence and the
[settings reference](#settings-reference) for every property.
