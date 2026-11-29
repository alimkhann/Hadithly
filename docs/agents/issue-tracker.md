# Working from Linear

Use Linear's HAD team for roadmap, decisions, issue status, and dependencies. Work in the private Hadithly workspace. The repository holds code, contracts, runbooks, and durable evidence. Use one primary agent and one active implementation unit.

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
4. Use the issue ID in the branch or commit. Link it from a PR if the owner
   authorizes a PR. Work on the owner's current branch when requested and keep
   local-only evidence addressable by commit and repo path.

## Finish or hand off

- Reproduce before editing. Verify the actual journey on each affected app.
  Use the same workload for cost and performance comparisons. State which
  environments, devices, languages, and accessibility checks passed.
- Commit and push the verified unit to Hadithly's GitHub remote. Link the
  pushed commit and evidence from the issue. Move it to **In Review** when a
  review is needed and mark **Done** after acceptance. Keep missing production,
  store, device, or language gates open on a named issue.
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

Use [the product-slice skill](../../.agents/skills/hadithly-product-slice/SKILL.md)
for unclear or broad work. Use [the code guide](../CODE_GUIDE.md) for commands and
[the Native Review skill](../../.agents/skills/hadithly-native-review/SKILL.md)
for device selection. Read [the historical gate matrix](../A6_GATE_MATRIX.md)
when reconciling launch evidence, then check [HAD-5](https://linear.app/hadithly/issue/HAD-5)
for current issue ownership.
