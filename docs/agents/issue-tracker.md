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
   that needs an unavailable device, permission, or owner decision is actionable
   only for work that can proceed independently. Continue corpus work
   under the [corpus development policy](../evidence/HAD-57/README.md#development-and-release).
3. Read the issue, its evidence, and the relevant code. Check for an existing
   writer before claiming it **In Progress**. Set one outcome, acceptance
   checks, and a stop point. Name the exact platform and journey.
4. Fetch `origin/main`. Create an isolated issue branch and worktree from its
   latest commit, or validate and resume the existing issue worktree. Record
   the base SHA and any approved stacked dependency in Linear. Preserve local
   changes and check both GitHub and Linear for overlapping work.

## Wait for a running command

For a build, test, push or remote check, keep the command attached. Let it
yield while you do independent work. When the result is needed, wait on the
original session. With Codex, resume a yielded cell with `functions.wait`
or a command session with `write_stdin` and empty input. Use a longer
yield interval for a long build. It returns early when the command exits.

Keep SSH attached to the remote process and preserve its exit code. If a
shell starts a background job, save `$!` and use `wait "$pid"` in that
same shell. Read the log on failure or when it helps diagnose a stall.
A quiet log or a missing PID alone cannot prove success.

For a detached external job, use its completion event when available.
Otherwise check immediately, back off between reads and stop at a defined
deadline. Preserve explicit monitoring schedules, user approvals and
the final head and base checks.

## Finish or hand off

- Reproduce before editing. Verify the actual journey on each affected app.
  Use the same workload for cost and performance comparisons. State which
  environments, devices, languages, and accessibility checks passed.
- Use **In Review** when approval or acceptance is pending. Mark the issue
  **Done** after verified integration and issue acceptance.
  Keep any separate production, store, device, or language gates open on a named
  issue. Keep private evidence in Linear or in the owner's local artifact folder.
- Link unresolved public corpus uses to the
  [pre-launch rights review](../OPEN_GATES.md#corpus-rights-review).
  Reuse the existing evidence and keep correspondence private.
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

## Inspect multiple pull requests

For overlap and cleanup checks, get the relevant PRs together. Select
the fields once and filter locally. For example, inspect the open queue
or replace `open` with `merged` for recent history.

```sh
gh pr list --state open --limit 100 --json number,title,state,headRefName,baseRefName,headRefOid
```

Check the result covers every expected PR. Use pagination or a targeted
lookup for missing entries, older history or details such as review threads.
A limited list cannot establish that a branch has no dependencies.

When only remote ref IDs are needed, pass the full names in one request.
For example, check the main branch and two PR heads together.

```sh
git ls-remote origin refs/heads/main refs/pull/264/head refs/pull/265/head
```

Match output by ref name and verify each expected name is present. Git can
return success with partial results. For commit objects, fetch the needed
refs together. Still fetch current main and verify the exact PR head before
merging. Refresh any ref used for a deletion lease immediately before use.

## Integrate through main

1. Review the combined diff against the issue and run the smallest checks
   that cover the change. Inspect outgoing commits for secrets, private
   artifacts and unlicensed content. Push the branch and open a ready PR
   against `main`. Put the HAD ID in the title and link it in Linear. Use a
   draft for incomplete work or work waiting on an owner decision.
2. Fetch `origin/main` and synchronize the branch. Resolve overlaps by
   preserving verified behavior. Repeat the diff review and run
   [local CI](../CODE_GUIDE.md#run-local-ci-for-a-pull-request) on the pushed
   head. Confirm the required status records the checks that ran and why
   other suites were skipped. Resolve review threads before merging.
3. Check for stacked PRs and preserve required source and evidence refs.
   Squash-merge routine PRs using the reviewed head SHA. Record its reviewed
   tree with `git rev-parse "<reviewed-head>^{tree}"`. Validate the exact
   explicit title and body together, saved as a plain UTF-8 file (title,
   blank line, body):

   ```sh
   python3 scripts/local-ci.py --check-squash-message /path/to/squash-message.txt
   ```

   Submit that same title and body; do not use the generated squash description
   or auto-merge for this workflow. Use only the project owner's GitHub no-reply
   author email. The topic check does not validate the message GitHub ultimately
   stores. Strict status checks still require a current base; if another PR
   lands first, update the branch and repeat review and checks.
4. Fetch the merged result and validate it against the previously recorded tree:

   ```sh
   python3 scripts/local-ci.py --verify-squash <fetched-squash-sha> <reviewed-tree-id>
   ```

   This checks raw author, permitted committer, full message, and tree. It does
   not replace signature verification or GitHub approvals. On failure, stop
   before branch cleanup or reporting success and notify the maintainer.
   On success, record the merge SHA, PR, checks and open acceptance in Linear,
   then run the [cleanup procedure](#clean-up-a-merged-branch).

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
   and verified redundant issue refs as part of routine integration.
   Guard manual remote deletion with a lease on the verified tip. Ask before
   deleting anything with unique work, unpreserved evidence, or uncertain
   ownership.

### Merge authority

An instruction to implement an issue authorizes its routine implementation,
review, testing, PR, merge and safe cleanup. Use your own diff review for routine
changes. Use independent review when requested or when the risk warrants it.

Ask only when the work needs a significant architectural decision, breaking
change, security-sensitive change, destructive operation or spending outside
the owner's authorization. Record the approved scope in Linear. However, no need to obtain
separate approval before a production deployment or migration. Routine private
corpus staging and acceptance within an authorized target and the published
terms use the [corpus development policy](../evidence/HAD-57/README.md#development-and-release).

Use [the product-slice skill](../../.agents/skills/hadithly-product-slice/SKILL.md)
for unclear or broad work. Use [the code guide](../CODE_GUIDE.md) for commands and
[the Native Review skill](../../.agents/skills/hadithly-native-review/SKILL.md)
for device selection. Read [the historical gate matrix](../A6_GATE_MATRIX.md)
when reconciling launch evidence, then check [HAD-5](https://linear.app/hadithly/issue/HAD-5)
for current issue ownership.
