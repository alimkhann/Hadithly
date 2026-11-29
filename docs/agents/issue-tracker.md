# Working from Linear

Use Linear's HAD team for roadmap, decisions, issue status, and dependencies. Work in the private Hadithly workspace. The repository holds code, contracts, runbooks, and durable evidence. Use one primary agent per issue and one writer per worktree.

- [Ready to pick up](https://linear.app/hadithly/view/05d86b12-a310-401a-b4a4-8118406f3296)
- [Work board](https://linear.app/hadithly/view/2f03399f-ef6b-422e-b2cb-9e0c9b2fa70d)
- [Review queue](https://linear.app/hadithly/view/0938d1b7-91e7-42b5-96a3-cc218d25320e)
- [Release readiness](https://linear.app/hadithly/project/hadithly-release-readiness-29e563a3ae27)
- [Product improvements](https://linear.app/hadithly/project/hadithly-product-improvements-4622608d30c2)

## Start a session

1. Follow the owner's explicit direction. Otherwise inspect the worktree,
   active branches and PRs, and the HAD board. Resume the owner's unfinished
   issue when its checkpoint and local changes match.
2. Query the **Ready to pick up** view. Inspect blockers and choose an
   unblocked **Todo** in order of Urgent, High, Medium, Low, and no priority.
   Break ties by oldest creation time, then lowest HAD issue number. An issue
   that needs an unavailable device, permission, or owner decision is not actionable.
3. Read the issue, its evidence, and the relevant code. Check for an existing
   writer before claiming it **In Progress**. Set one outcome, acceptance
   checks, and a stop point. Name the exact platform and journey.
4. Fetch `origin/main`. Create an isolated issue branch and worktree from its
   latest commit, or validate and resume the existing issue worktree. Record
   the base SHA and any approved stacked dependency in Linear. Preserve local
   changes and check both GitHub and Linear for overlapping work.

## Finish or hand off

- Reproduce before editing. Verify the actual journey on each affected app.
  Use the same workload for cost and performance comparisons. State which
  environments, devices, languages, and accessibility checks passed.
- Move the issue to **In Review** when the implementation is ready for review
  or acceptance. Mark it **Done** after verified integration and issue acceptance.
  Keep any separate production, store, device, or language gates open on a named
  issue. Keep private evidence in Linear or in the owner's local artifact folder.
- Close a rights-acquisition task when the owner confirms permission for its
  scope. Record the date, covered uses, and owner confirmation in Linear.
  The underlying correspondence may stay private. Before enabling delivery,
  record the exact licensed material, attribution, and applicable terms.
- Before opening a follow-up, search HAD for the same symptom or outcome.
  Update the existing issue when it fits. Record a new idea in **Backlog**.
  Use a blocker relationship for a real dependency. Use **Duplicate** for a
  duplicate and **Canceled** for withdrawn work.
- On interruption, leave the last test, worktree and commit, open gate, and
  next command or check. Keep **In Progress** if work can resume. Use a
  blocker relationship when another issue prevents progress.
- If Linear is unavailable, use the known Git checkpoint for work the owner
  explicitly scoped. Return the issue ID and pending tracker update in the
  handoff. Resume Linear before selecting more roadmap work.

## Integrate through main

1. Run the relevant [local quality checks](../CODE_GUIDE.md#run-the-quality-checks)
   and verify the actual entry point. Have an independent reviewer check the
   standards and the issue requirements. Resolve findings or record the
   agreed disposition with the checks and open acceptance criteria.
2. Inspect outgoing commits for secrets, private artifacts, and unlicensed
   content. Push the issue branch to Hadithly's GitHub remote and open a PR
   against `main`. Put the HAD ID in the PR title and attach the PR and
   evidence to Linear. Use a draft while the change is incomplete or the
   owner has asked to review the integration result. Keep private issue
   details and evidence out of the public PR.
3. Fetch `origin/main` again. Bring the latest main into the issue branch
   with a normal merge if needed. Resolve overlapping edits by reading both
   issues and preserving their verified behavior. Inspect the combined
   diff, including CI and deployment configuration, and rerun relevant
   checks after any update. Run [local CI](../CODE_GUIDE.md#run-local-ci-for-a-pull-request)
   on the exact PR head. Require its green GitHub status and resolve review
   threads before merging.
4. For a routine, low-risk PR with independent review and local evidence,
   use GitHub squash merge with the reviewed head SHA or enable auto-merge
   on that PR while local CI runs.
   Before either merge path, check for stacked PRs and confirm the head branch
   can be deleted. Preserve required source and evidence refs first.
   Before enabling auto-merge, confirm the current head, target, approval scope and
   required status on GitHub. Strict required checks serialize competing
   PRs. After another PR lands, bring the stale PR up to date and review
   the new combined diff before it merges. Disable auto-merge before another
   push or branch update and whenever approval conditions change. Re-enable it
   only for the freshly reviewed head.
5. Fetch the merged `origin/main`, verify the squash commit and its checks,
   and recheck the affected entry point where needed. Record the merged SHA,
   PR, test results and remaining gates in Linear. Follow the
   [cleanup procedure](#clean-up-a-merged-branch) for branches and worktrees.

### Clean up a merged branch

1. Fetch `origin/main` and verify the merged PR and its exact head and squash
   SHAs. A squash can leave the source branch ahead by ancestry. Compare its
   affected files with main and trace any later edits or equivalent patches.
   Keep the branch if it contains unfinished work or unmatched changes.
2. Check open PR head and base refs, issue dependencies, deployment refs,
   and every worktree attached to the branch. Check staged, unstaged, untracked,
   and ignored files. Keep active or dirty worktrees intact. Copy and verify
   any local evidence before removing an inactive worktree.
3. Record the source and integrated SHAs and durable evidence links before
   retiring a ref. Keep production, archive, and required evidence branches
   under the GitHub deletion ruleset. Use a protected reference ref when a
   source commit must remain addressable after a squash.
4. GitHub automatically deletes eligible merged PR head branches. Verify the
   result before deleting a local branch. Remove clean, inactive worktrees
   and manually delete verified redundant refs only with cleanup approval.
   Recheck the remote tips before manual deletion. Leave unresolved cases
   in the Linear handoff.

### Merge authority

Routine merges cover bounded fixes, tests, and documentation within existing
contracts. Obtain owner approval tied to the final PR head before merging
significant architecture, shared API or schema contracts, auth or account
behavior, access controls, privacy, content rights, credentials, release or
deployment wiring, and changes to the merge gates. Record approval in Linear.
Treat an unclear classification as an owner decision. Obtain separate
approval at the action boundary for destructive operations and production
deployments or migrations. A PR merge grants no deployment authority.
GitHub enforces the PR and check requirements for every writer. The reviewer
and merger enforce the issue-specific owner approval rule.

A PR that waits for CI, approval, or a merge stays in handoff with its URL,
head SHA, next action, and open gates. Keep issue implementation and release
acceptance visible in Linear through the merge.

Use [the product-slice skill](../../.agents/skills/hadithly-product-slice/SKILL.md)
for unclear or broad work. Use [the code guide](../CODE_GUIDE.md) for commands and
[the Native Review skill](../../.agents/skills/hadithly-native-review/SKILL.md)
for device selection. Read [the historical gate matrix](../A6_GATE_MATRIX.md)
when reconciling launch evidence, then check [HAD-5](https://linear.app/hadithly/issue/HAD-5)
for current issue ownership.
