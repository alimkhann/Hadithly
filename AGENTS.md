# Hadithly

- Start from the owner's request and the [HAD issue tracker](docs/agents/issue-tracker.md).
  For “continue Hadithly”, resume the matching checkpoint or select the highest-priority
  unblocked issue. Use the same issue from claim through verified integration.
- Use the approved GPT model and one primary agent. Delegate only when requested
  or required. Isolate writers and device runs, then verify their work personally.
- Read the [code guide](docs/CODE_GUIDE.md) before changing code and the
  [design contract](DESIGN.md) before changing UI. Update the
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
  Complete local, Cloud Development, and pre-release acceptance before launch.
  When source terms limit an operation, use a permitted private test or a
  synthetic equivalent. Use published permissions directly and record remaining
  public release questions once in the [pre-launch review](docs/OPEN_GATES.md#corpus-rights-review).
- An implementation request authorizes routine changes through verified merge
  and safe cleanup. Follow the [integration workflow](docs/agents/issue-tracker.md#integrate-through-main).
  Ask before significant unapproved architecture, breaking or security-sensitive
  changes, destructive operations, spending, or production deployment.
- Keep routine HAD updates within the private workspace. Send external
  messages only when authorized.
- Keep payloads platform-neutral. Verify affected journeys and platforms.
  Run targeted regressions for routine changes and both apps for shared behavior.
  Use the [diff-based local gate](docs/CODE_GUIDE.md#run-local-ci-for-a-pull-request).
  Reproduce defects before editing and repeat the same journey for performance
  or cost changes.
- Keep Relay out of Hadithly work.
