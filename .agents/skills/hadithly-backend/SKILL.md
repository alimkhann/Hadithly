---
name: hadithly-backend
description: Load this when editing Hadithly Convex functions or provider integrations.
---

Read [the product boundaries](../../../CONTEXT.md#product-boundaries) for the API,
provider, and offline distribution rules. Follow the backend configuration
and neighboring functions for module layout and runtime conventions.

For corpus adapters and offline delivery, follow the
[corpus development policy](../../../docs/evidence/HAD-57/README.md#development-and-release).
Keep source snapshots and fields intact. Quarantine invalid rows or unmatched
editions. Keep hosted license and grant checks in the delivery path.
Verify the registry, origin, and recovery with real source artifacts on each
target in the corpus policy.

Give Convex action handlers explicit return types to avoid circular API inference.

Record shared API, schema and auth changes under [merge authority](../../../docs/agents/issue-tracker.md#merge-authority).
Use the shared quality suite with local generated Convex references for PR checks.
