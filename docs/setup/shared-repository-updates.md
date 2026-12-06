# Shared Repository Updates

The shared repository contains the automation used by the application. Setup checks
whether it matches the ref being run. A newly created repository is aligned immediately;
an existing one that matches or is ahead needs no action. Otherwise, choose an offered
update strategy. Failed checks can be retried.

Choose **Fast-forward** when appropriate. **Rebase** preserves divergent work but can
conflict; setup aborts a failed rebase before reporting it. **Reset** force-aligns the
shared repository to the running ref and can discard divergent history. GitHub performs
the selected update at Apply; Azure DevOps performs it immediately so preview uses the
updated templates. Creation of a shared repository also happens before preview.

GitHub setup can use the ALM4Dataverse source repository directly at the ref being run.
This option is read-only and needs no update strategy. Enterprise teams should use a fork
they control when they need change control and release management.

To receive a pull request for each new upstream release, enable
[upstream release tracking](../usage/updating.md#track-upstream-releases).

See [Automated Setup](automated-setup.md) for the first-run journey.
