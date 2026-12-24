---
name: e2e-testing
description: Run ALM4Dataverse setup end-to-end scenarios against the shared test repositories and environments using the exclusive resource lock, then clean up, release the lock, and complete the mandated live E2E PR verification loop. Use when asked to implement, review, run, debug, or verify setup/deployment/runtime changes or to drive a PR through shared-environment E2E validation.
argument-hint: "[PR number] [scenario name or provider]"
user-invocable: true
disable-model-invocation: true
---

# Shared-resource setup E2E testing

Use the real harness only under the shared-resource lock. The full reference is the
[setup end-to-end harness](../../../.github/contributing/setup-e2e.md) and the
[lock protocol](../../../.github/contributing/setup-e2e.md#shared-resource-lock).

## Non-negotiable rules

- **Mandatory real E2E gate and pull request.** Any change affecting setup flows,
  Entra/identity provisioning, generated callers, deployment/import/export/build/dependency
  runtime, templates, GitHub actions, or shared scripts MUST be exercised against a real
  application repository and real test environments before it is reported complete or
  merged. Offline Pester tests, mocks, analyzer checks, documentation checks, and CI are
  necessary but NOT sufficient. If live E2E is blocked (no credentials/access, lock held,
  unavailable service), report the PR as **LIVE E2E BLOCKED** with the exact reason and
  do not claim completion; a maintainer must explicitly waive the gate. The protocol also
  includes creating or updating the pull request for the branch: do not stop after local
  checks and an E2E run. Commit, push and open or update the PR with the observed E2E
  evidence and validation results, then wait for required checks to pass.
- Re-run affected live E2E after code changes. If no rerun is needed, explain why the
  change is provably behavior-neutral.
- Only **one pull request or operator** may use the shared test GitHub repositories,
  Azure DevOps project, and Dataverse environments at a time.
- Never start `Invoke-SetupE2e.ps1`, edit shared test resources, or run cleanup while
  another run holds the lock. Do not bypass the lock with direct API calls.
- You decide what to do with a lock you hold after a failed, interrupted or dirty run.
  Verify the shared test repositories and environments, clean up anything your run
  created, then release your lease with its lease ID if you are stopping, or keep it
  while you continue testing and release it once you are done. The lock tool authorizes
  `-Release` by the recorded lease ID, so treat the lease ID printed by your own run as
  yours alone; never use a lease ID shown in `-Status` for another operator's run or
  release another operator's active lock. Use `-ForceRelease` only for an abandoned,
  corrupt or unreadable lease after verifying the shared resources are clean.
- Do not publish raw E2E recordings; they can contain tenant, organization, repository
  and environment identifiers.

## Procedure

1. **Establish identity and open the PR.** Use a branch and commit for the PR under test,
   commit and push the changes, and create or update the pull request if it does not exist
   yet. Note the pull request number: the lock records it and the PR carries the E2E and
   validation evidence. A draft PR is acceptable before the E2E run; update it to ready
   only after the protocol passes. Ensure `tools/SetupE2e/config.local.psd1` exists and
   points at the dedicated test resources. If the file is absent in a linked worktree,
   copying it from the main worktree is acceptable because it is ignored by Git and is not
   committed state; verify it still names the shared test resources and platform scope
   before running. `lock.repository` may stay blank to use this checkout's GitHub
   `origin`, or name a coordination repository shared by all operators.
2. **Check the lock.** Use the coordination repository from `lock.repository` (or the
   GitHub origin) and the configured `lock.name` (default `shared`):
   ```powershell
   ./tools/SetupE2e/e2e-lock.ps1 -Repository 'example-owner/example-repo' -Name shared -Status
   ```
   If another PR holds it, stop and report the holder. Wait for it to finish and clean up;
   do not attempt the scenario.
3. **Acquire and run through the harness.** The harness atomically acquires the lock
   before opening the setup terminal and records the PR, branch, commit, scenario and
   owner:
   ```powershell
   ./tools/SetupE2e/Invoke-SetupE2e.ps1 -Scenario 'azdo-new-repository' -PullRequestNumber 310
   # or
   ./tools/SetupE2e/Invoke-SetupE2e.ps1 -Interactive -Provider github -PullRequestNumber 310
   ```
   A contended lock fails immediately by default and prints the active holder. Use
   `-LockWaitSeconds <seconds>` or `lock.waitSeconds` only when queueing is acceptable.
   To continue under a lock you kept after a failed or interrupted run, pass
   `-ReuseHeldLock` with the same `-LockOwner` to reuse that lease.
4. **Inspect the run artifacts.** Read `TestResults/setup-e2e/<run>/events.jsonl`,
   `transcript.txt` and `state.json`. Report the scenario, PR/commit, result and run
   directory. Do not add raw artifacts to Git.
5. **Clean up under the lock.** The harness keeps the lock after the run by default.
   Remove or recycle the resources created by the scenario as described in the
   [cleanup section](../../../.github/contributing/setup-e2e.md#cleanup): Azure DevOps
   pipelines/environments/service connections/variable groups/repositories (purge
   recycled repositories), GitHub disposable repositories/environments, and Dataverse
   application users or role assignments. Verify the known-clean baseline. Only use
   `-ReleaseLockOnSuccess` when the scenario is self-contained and needs no post-run
   cleanup.
6. **Release the lock.** After cleanup and verification succeed, run the release command
   printed by the harness with the lease ID it reported:
   ```powershell
   ./tools/SetupE2e/e2e-lock.ps1 -Repository 'example-owner/example-repo' -Name shared -Release -LeaseId 'lease-id'
   ```
7. **Failure handling.** If the scenario fails, is interrupted, or cleanup cannot be
   verified, check what the run changed and decide whether you will continue:
   - If you are stopping, clean up anything the run created, verify the shared test
     repositories and environments are clean, and release the lease you hold using the
     lease ID printed by the harness:
     ```powershell
     ./tools/SetupE2e/e2e-lock.ps1 -Repository 'example-owner/example-repo' -Name shared -Release -LeaseId 'lease-id'
     ```
     Use `-ForceRelease` only for your own abandoned, corrupt or unreadable lease after
     verifying the shared resources are clean.
   - If you are continuing to test, keep the lock while you investigate, fix and run
     further checks, then release it when you are done. Pass `-ReuseHeldLock` with the
     same `-LockOwner` when another harness invocation should run under that lease.
     Never release or take over another operator's active lock.
   Report the scenario, run directory, lease ID, what you verified and whether you kept
   or released the lock. Lease expiry is advisory only; there is no automatic takeover.

## PR verification loop

Every change covered by the mandatory real E2E gate follows this order:

1. Run focused Pester tests for the changed area, plus
   `./scripts/Test-PowerShell.ps1` and `./.github/scripts/test-documentation.ps1` as
   applicable, and `git diff --check`.
2. Run the real E2E scenario(s) on the PR commit under the shared-resource lock. Keep
   the lock through cleanup and verification, release it with the lease ID, and record
   the scenario name(s), run directory/events evidence, observed result and cleanup
   verification. Sanitize identifiers in PR evidence; never publish raw recordings.
3. Use an isolated reviewer subagent for a Copilot-style review of the complete diff
   against the base branch; fix real findings, re-run focused checks, and re-run affected
   live E2E when code changes.
4. Push the branch and open or update the pull request with observed behavior,
   implementation details, live E2E evidence (or an explicit `LIVE E2E BLOCKED` reason
   and maintainer waiver) and validation evidence.
5. Wait for required checks to pass and for the PR to be green and `CLEAN` before
   reporting completion. Never claim a live E2E result that was not observed in the
   recorded artifacts; offline/CI green alone does not satisfy the gate.
