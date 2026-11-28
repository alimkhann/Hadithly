# Hadithly

- Start from the owner's request and the [HAD issue tracker](docs/agents/issue-tracker.md).
  For “continue Hadithly”, resume the matching checkpoint or select the highest-priority
  unblocked issue in Linear. Use the same issue to claim work, record evidence, and hand off.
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
- Keep routine HAD updates within the authorized work and the private workspace.
  Obtain approval at the action boundary for other cloud changes, account
  settings, credentials, paid models, deployments, migrations, publication, and
  external messages.
- Keep payloads platform-neutral. Verify both native apps unless the issue
  names a parity-only check. Reproduce defects before editing. Measure the same
  journey before and after a performance or cost change.
- Commit and push completed units to the matching branch on Hadithly's GitHub
  remote by default. Check outgoing commits for secrets and private artifacts.
  Preserve incoming work and report the pushed commit and open verification gates.
- Run relevant quality checks locally. Keep GitHub CI disabled until the owner
  asks to re-enable it.
- Keep Relay out of Hadithly work.
