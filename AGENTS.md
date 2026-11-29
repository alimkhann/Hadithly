# Hadithly

- Start from the owner's request and the [HAD issue tracker](docs/agents/issue-tracker.md).
  For “continue Hadithly”, resume the matching checkpoint or select the highest-priority
  unblocked issue. Use the same issue from claim through verified integration.
- Use the approved GPT model and one primary agent. Delegate only when requested
  or required. Isolate writers and device runs, then verify their work personally.
- Read the [code guide](docs/CODE_GUIDE.md) before changing code and the
  [design contract](DESIGN.md) before changing UI. Update the
  [architecture map](docs/ARCHITECTURE.md) when ownership or call flow changes.
- Preserve signed-out reading and private progress. Private reading time,
  optional goals, and personal streaks are allowed. Keep progress and Saved
  private. Exclude competitive mechanics and mandatory editorial queues.
- Use the [product boundaries](CONTEXT.md#product-boundaries). One authorized
  API serves both apps, brokers providers, and authorizes verified immutable
  offline downloads. Resolve identity from verified credentials. Keep secrets
  out of version control and output.
- An implementation request authorizes routine changes through verified merge
  and safe cleanup. Follow the [integration workflow](docs/agents/issue-tracker.md#integrate-through-main).
  Ask before significant unapproved architecture, breaking or security-sensitive
  changes, destructive operations, spending, or production deployment.
- Keep routine HAD updates within the private workspace. Obtain approval for
  other cloud or account changes and external messages.
- Keep payloads platform-neutral. Verify affected journeys and platforms.
  Include both apps for shared behavior.
  Reproduce defects before editing and repeat the same journey for performance
  or cost changes.
- Keep Relay out of Hadithly work.
