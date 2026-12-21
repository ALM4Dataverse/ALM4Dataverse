# Configure Security Assignments

Guided setup includes an optional **Security assignments** editor under **Advanced**. It
writes `securityAssignments` to `alm-config.psd1`; DEPLOY and IMPORT apply it later.
Setup does not assign anything in Dataverse. Every rule targets one Dataverse user or
team, called a **principal** below.

See [Security assignments](../usage/security-assignments.md) for operating guidance and
[ALM configuration](../config/alm-config.md#security-assignments) for every property.

## Open The Editor

1. Run guided setup for GitHub Actions or Azure DevOps.
2. Choose **Advanced**.
3. Choose **Security assignments**.

The step summary shows the number of role, profile, and membership rules and the number
of exclusions. Warnings point out `Replace` rules, system-managed teams, or configuration
errors that block Apply. Advisory warnings use the shared IDs `ALM-027` to `ALM-029`
documented in [configuration warnings](../config/configuration-warnings.md).

![Security assignments editor with seeded role, profile, and membership rules](./screenshots/security-assignments-menu.png)

The editor lists:

- Role rules in configured order, with mode, principal, role business unit, and roles.
- Column security profile rules.
- Team membership rules.
- Options for maximum parallel principals and excluded environments.

Select a row to edit it. Role rows also have **Move up**, **Move down**, and **Remove**
actions. The other rows have **Remove**.

## Add A Role Rule

1. Choose **Add security role rule**.
2. Choose `Add`, `Replace`, or `Remove`.
3. Choose one user or team principal.
4. Choose the role business unit.
5. Select the roles.

For a user `Replace` or `Remove` rule, the role business unit is required. For a team
rule, the team's business unit selects the role copy.

Replace shows a warning and asks for confirmation. It removes every other direct role in
that business unit, including `Basic User` unless it is listed.

## Add A Column Security Profile Rule

1. Choose **Add column security profile rule**.
2. Select a profile from the DEV environment, or enter its name.
3. Choose one user or team principal.

Assignments are additive. A default/system-managed team target requires explicit
confirmation because it affects every user in that business unit.

## Add A Team Membership Rule

1. Choose **Add team membership rule**.
2. Select a regular Dataverse owner team. Default/system-managed teams, access teams and
   Microsoft Entra group teams are not offered for membership rules.
3. Select one user.

Membership is additive. To change who belongs to a Microsoft Entra group team, manage the
group's membership in the Microsoft Entra admin center (or Entra ID) instead. Entra group
teams can still be the target of role and column security profile rules.

## Choose A Principal

Every rule targets one **principal**: a Dataverse user or team.

- Users are selected by UPN from DEV, or typed manually.
- Teams show their business unit and type in the picker.
- A system-managed/default team is selectable only after a default-No confirmation. It
  writes `principal.systemManaged = $true`.
- If the same team name exists in several business units, select the row with the right
  business unit.

Discovery reads DEV only. Each target environment must contain the same names. Prefer
Entra group teams or identical team names across environments. Use a `postDeploy` hook
when names genuinely differ per target; see [hooks](../config/alm-config.md#hooks).

## Set Options

**Max parallel** controls how many distinct principals can change at once. Rules for one
principal always run sequentially. The default is `1`.

**Excluded environments** is a list of case-insensitive wildcard patterns matched against
the target's environment short name, which jobs pass as `ALM_ENVIRONMENT_NAME` (for
example `TEST-main`, `PROD`, `Dev-main` or `Build-main`). Add patterns such as `BUILD-*`,
`DEV-*`, or one specific name such as `Build-main`. An empty list excludes nothing.

## Review And Apply

Choose **Review configuration and warnings** to see validation issues and broad-impact
warnings. Errors block Preview and Apply.

If the step is unchanged, setup does not rewrite `securityAssignments`. Clearing every
rule writes an empty configuration, which is a no-op at deployment.

## Related

- [Security assignments](../usage/security-assignments.md)
- [Version configuration data](../usage/versioning-configuration-data.md) for teams
  created by `data`
- [Deploying](../usage/deploying.md#deployment-sequence) for the deployment order
- [Troubleshooting](../usage/troubleshooting.md#security-assignments)
