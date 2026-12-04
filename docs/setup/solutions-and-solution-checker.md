# Solutions and Solution Checker

In **Configure solutions**, choose a branch with a DEV environment, add unmanaged
solutions and order them by dependency. Select a solution to move or remove it, or open
its **Advanced settings**. The editor supports managed or unmanaged deployment, a
service-account configuration key, Code App paths and publish method, Power Pages Code
Site paths, and per-solution
Solution Checker overrides. Existing mappings and unrelated checker settings are retained.
Code App and Code Site paths are validated; [component mappings](component-mappings.md)
can also discover and edit them.

The optional **Configure Solution Checker** step edits global checker settings: whether
checking runs, geography, failure threshold, rule set, excluded files, rule overrides and
concurrency. Per-solution settings inherit global values unless overridden. Clear an
override to inherit again; reset global settings to return to shipped defaults.

If you do not review the checker step, setup sets `solutionCheck.enabled` according to
whether BUILD validation is enabled for any branch. Once you review it, setup writes the
values you save. Preview shows the effective checker configuration. See the
[solutions](../config/alm-config.md#solutions) and
[Solution Checker](../config/alm-config.md#solution-check-pac-solution-check)
references for supported values.
