# Versioning And Pinning

Four different "versions" decide what runs your delivery pipeline. Confusing them makes
repositories follow a moving branch by accident or stay stranded on an old version. This
page explains the model in one place. For the practical update steps, see
[Updating And Customizing ALM4Dataverse](../usage/updating.md).

```mermaid
flowchart LR
    A["Shared branch, tag, or commit<br/>selected in alm-config.psd1"] --> B["Compatibility profile<br/>which features that version supports"]
    B --> C["Generated workflow and pipeline files<br/>shared template version they require"]
    C --> D["BUILD artifact<br/>shared scripts, defaults, and dependency lock"]
```

The shared version is one of several things to pin.
[Builds And Supply Chain](builds-and-supply-chain.md#pin-what-runs) covers tools, packages and
actions, and what no pin can freeze.

## Floating Versus Pinned Refs

Your `alm-config.psd1` names the shared implementation by `repository` and `ref`:

- A **floating ref** (`main`, `stable`, `latest` or `current`) advances over time.
  Builds always use the current shared implementation, so fixes arrive without an
  explicit change — and so do breaking template changes, until a build rejects your
  outdated workflows and pipelines (see below).
- A **pinned ref** (a release tag such as `v1.49.0`, or a full commit SHA for the
  strongest reproducibility) stays fixed until you change it deliberately. Pinned
  production repositories update on your schedule, after testing; floating refs suit
  a trial repository or a platform team that wants the shared implementation's latest
  behavior everywhere at once.

Record the tested ref rather than assuming all applications update together. The
[update procedure](../usage/updating.md#understand-what-is-pinned) starts from that
record.

## Compatibility Profiles And Capability Gating

Setup and the `alm4d` CLI map your configured version to a **compatibility profile**
shipped with the tool. Profiles cover `v1.26.1`, `v1.27.0`, `v1.28.0`, every release from
`v1.37.1` to the release the tool came from, and the moving branch names. If your application
uses a newer release than the tool, the tool stops and asks you to use setup or the CLI from
that release. The profile states which capabilities that version supports:

```powershell
$repo = '<application-repository>'
./alm4d.ps1 version status --local $repo
```

Status reports the version, template version, capabilities, unavailable features,
unsupported configured keys and whether you follow a moving branch or a fixed version.
Features a version cannot understand are blocked in the wizard and CLI and checked
again when planning; direct commands return `feature_unsupported` or
`version_profile_unsupported` instead of guessing. The CLI does not run setup code
from an older shared version to make this judgment.

## Template Versions And Regeneration

Generated workflows, pipelines and the GitLab `.gitlab-ci.yml` embed a **shared template version**. When following a
moving branch crosses a template-version change, outdated workflows and pipelines stop with an
upgrade message until you regenerate them with `APPLY-CONFIG` (or
`setup --apply-config`) using the new shared tooling. Fixed versions never meet this
mid-flight: they change template version only when you explicitly move the pin.

Run these from the `alm4d-cli.zip` of the release you're moving to. Your repository's `./alm4d.ps1` runs the
version you already use, which doesn't recognize newer releases:

```powershell
$repo = '<application-repository>'
$tag = 'vX.Y.Z'

# Keep following the shared branch for automatic updates
./cli/bin/alm4d.ps1 setup --keep-floating --local $repo

# Upgrade and pin a fixed version (also possible while following a branch)
./cli/bin/alm4d.ps1 setup --upgrade-to $tag --yes --local $repo

# Pin a fixed version, including an older one
./cli/bin/alm4d.ps1 setup --pin-to $tag --yes --local $repo
```

`version pin` accepts a supported release tag or a 40-character commit SHA and rejects
moving branch names. It changes only `alm-config.psd1`, so commit and merge that change, then
regenerate the workflows and pipelines with `setup --apply-config`. `setup --upgrade-to` and
`--pin-to` publish the version and the regenerated files together when you apply. Without `--upgrade-to` or `--pin-to`, interactive
setup shows
the keep, upgrade and pin choices and requires an explicit choice when following a
branch or using an unrecognized version. When `setup --pin-to` or `--upgrade-to`
moves to a newer template version than the running CLI checkout, guided setup fetches
and runs the destination version's setup sources instead of the older entrypoint. See
[Version Compatibility And Version Pinning](../cli/overview.md#version-compatibility-and-version-pinning)
for the command reference.

## Choosing A Pinning Policy

- **Production:** pin a release tag (or commit SHA). Update deliberately: review the
  [upgrade notes](../usage/upgrade-notes.md), test with representative solutions, data,
  hooks and authentication, then move the pin and regenerate the workflows and pipelines (see
  [Update An Application](../usage/updating.md#update-an-application)).
- **Trial or platform-owned repositories:** following `stable` is reasonable while you
  evaluate new behavior immediately — but say so in the repository, because
  "automatic updates" is a policy, not an accident.
- **Everyone:** never hand-edit generated workflows and pipelines to chase a template
  change. Regenerate them from configuration so the pin, the templates and the generated
  files agree.
- **Shared repository copy:** an unmodified fork, Azure Repos copy or GitLab shared project
  should usually be fast-forwarded from upstream. Use pull-request tracking only when the copy has local
  changes or policy requires review. See
  [Keep A Shared Copy Up To Date](../usage/shared-repository.md#keep-a-shared-copy-up-to-date).

## What An Update Does Not Change

An update changes future operations and builds. It does not rewrite history:

- Existing artifacts keep the deployment scripts, defaults and dependency lock copied
  into them at BUILD.
- Application configuration and solution source change only when you commit them and
  build again.
- Target credentials, connections and values are supplied at deployment runtime, so
  they can change the effect of deploying an unchanged package — pinning the shared
  implementation does not freeze the target.
- Hosted runner images and external services are not frozen by the artifact either.

See [Understand What Is Pinned](../usage/updating.md#understand-what-is-pinned) for the
full table.
