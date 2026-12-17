# Shared Repository Updates

The shared repository contains the automation used by your application. Setup checks
whether it matches the ALM4Dataverse version that is running. A newly created repository
is initialized from the selected ALM4Dataverse version without a separate
update-strategy or backup prompt; a private GitHub repository starts empty and is seeded
automatically. Existing repositories that match or are ahead need no action. Failed
checks can be retried.

**Recommendation:** choose **Fast-forward** when it is offered. It updates the shared
repository to the ALM4Dataverse version being installed without rewriting existing
history. Choose another strategy only when history has diverged and you need to preserve
those commits or force alignment.

| Update strategy | What it does | Risk and when to use it |
| --- | --- | --- |
| Fast-forward | Advances an unchanged shared repository to the running ALM4Dataverse version. | Recommended. Keeps existing history and is only offered when there are no divergent commits. |
| Rebase | Replays your shared repository's commits on top of the running ALM4Dataverse version. | Preserves divergent work but can conflict; setup aborts a failed rebase before reporting it. |
| Reset | Force-aligns the shared repository to the running ALM4Dataverse version. | Can discard divergent history. Use only when you intend to replace existing history. |

GitHub applies the selected update at Apply. When GitHub needs to rebase or reset an
existing repository, setup asks before Preview whether to back it up; if chosen, the
backup branch is created during Apply immediately before the history is rewritten.
Azure DevOps performs existing-repository updates immediately during repository selection
so Preview uses the updated templates, and asks about its backup immediately before the
history rewrite during selection. Creating and initializing a shared repository also
happens before Preview. A backup preserves only the shared repository's history, not
secrets or other provider resources.

GitHub setup can use the public ALM4Dataverse repository directly at the running
ALM4Dataverse version. This option is read-only and needs no update strategy. Enterprise
teams should use a fork they control when they need change control and release
management.

To receive a pull request for each new upstream release, enable
[upstream release tracking](../usage/updating.md#track-upstream-releases).

See [Automated Setup](automated-setup.md) for the first-run journey.
