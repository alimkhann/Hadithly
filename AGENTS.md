# Hadithly

- Start from the owner's request and the [HAD issue tracker](docs/agents/issue-tracker.md).
  For “continue Hadithly”, resume the matching checkpoint or select the highest-priority
  unblocked issue. Use the same issue from claim through verified integration.
- Use the approved GPT model and one primary agent. Delegate only when requested
  or required. Isolate writers and device runs, then verify their work personally.
- [Split verification by host](docs/CODE_GUIDE.md#choose-the-verification-host).
  Default to Linux (`ssh omarchy` from the Mac) for shared checks, backend
  work, Android builds and emulator tests. Use the Mac (`ssh mac` from Linux)
  for Xcode, Apple devices and the full PR gate. Run independent checks on
  both hosts against the same commit. Avoid duplicate builds and keep one
  device run per host.
- On both hosts, [batch PR and ref reads](docs/agents/issue-tracker.md#inspect-multiple-pull-requests)
  and [group remote checks](docs/CODE_GUIDE.md#group-remote-checks) by default.
  Reuse a short-lived SSH connection for dependent reads. Check for missing
  results and refresh the exact refs before a merge or deletion.
- [Wait on the original command](docs/agents/issue-tracker.md#wait-for-a-running-command)
  and collect its exit status. Do independent work while it runs. Use bounded
  polling only when no completion signal is available. Honor requested schedules.
- Use the [code guide](docs/CODE_GUIDE.md) for project conventions and checks.
  Read the [design contract](DESIGN.md) before changing UI. Update the
  [architecture map](docs/ARCHITECTURE.md) when ownership or call flow changes.
- Keep core corpus reading and downloads free, including for signed-out
  readers. Optional subscriptions cover additional features. Private reading time,
  optional goals, and personal streaks are allowed. Keep progress and Saved
  private. Exclude competitive mechanics and mandatory editorial queues.
- Use the [product boundaries](CONTEXT.md#product-boundaries). One authorized
  API serves both apps, brokers providers, and authorizes verified immutable
  offline downloads. Resolve identity from verified credentials. Keep secrets
  out of version control and output.
- Use the [corpus development policy](docs/evidence/HAD-57/README.md#development-and-release)
  for source ingestion, adapters, Reader, search, offline, and release work.
  Integrate and verify real source editions locally, in Cloud Development, and
  in pre-release Production. Apply published permissions directly and route
  unresolved public uses to the [pre-launch review](docs/OPEN_GATES.md#corpus-rights-review).
- An implementation request authorizes routine changes through verified merge
  and safe cleanup. Follow the [integration workflow](docs/agents/issue-tracker.md#integrate-through-main).
  Ask before significant unapproved architecture, breaking or security-sensitive
  changes, destructive operations, spending, or production deployment.
- Keep routine HAD updates within the private workspace. Send external
  messages only when authorized.
- Apply Poteto mode and its relevant playbooks. Set the outcome, scope, and
  acceptance evidence first. Resolve testable choices with small probes;
  escalate only real product or approval decisions. Model the domain in types
  and enforce invariants at boundaries. Remove dead paths before adding layers.
  Keep changes reversible, checkpoint long work, and verify each slice.
- No explanatory code comments. Remove them and express constraints in names,
  types, lints, or tests. Keep only required legal notices, generated markers,
  and directives with verified tool or runtime effects.
- Keep payloads platform-neutral. Reproduce defects, trace the cause, and
  verify the fix through the real entry point on affected platforms. Use the
  same workload for performance or cost comparisons. Run the
  [diff-based local gate](docs/CODE_GUIDE.md#run-local-ci-for-a-pull-request);
  report observed results and open checks. Review the exact diff before merge.
- Keep Relay out of Hadithly work.
