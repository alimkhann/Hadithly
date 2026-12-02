---
name: hadithly-product-slice
description: Load this when a Hadithly request needs to be narrowed to one verifiable unit.
---

Read the Linear issue and linked evidence using [the tracker workflow](../../../docs/agents/issue-tracker.md).
Use [the release gate audit](https://linear.app/hadithly/issue/HAD-5) when the task intersects launch acceptance.
For corpus work, use the [corpus development policy](../../../docs/evidence/HAD-57/README.md#development-and-release).
Choose the next usable collection, edition, or language. Complete hosted
engineering and acceptance before launch with permitted private content or a
synthetic equivalent. Keep unresolved public rights on the release checklist.

Turn the request into a short task contract:

- Reader problem and exact journey, including platform and language.
- Observed evidence versus assumptions, with one question only if a product
  decision cannot be resolved from the current record.
- One outcome, an explicit scope boundary, and observable acceptance criteria.
- Smallest useful verification on each native platform, or the named parity-only
  exception. Separate fixture, live-service, physical-device and language approval.
- Dependencies, any decision outside the approved scope, and the verification checkpoint.

Aim for a 30–45 minute implementation unit. If it grows, finish the running
check and checkpoint at the next safe boundary. Record what remains so the
next unit preserves the broader goal.

For broad requests such as "fix Android" or "reduce Convex usage", propose the
first diagnostic unit and its measurement before implementation. Planning does
not authorize the backlog. Reuse existing records; create a separate spec only
when the decision needs more than a short checkpoint.

When comparing options, give a recommendation and its tradeoff. Keep product
decisions with the owner and resolve observable technical questions by inspection
or a bounded experiment. Finish with a ready-to-run next-session prompt that
names the outcome, evidence, stop point and remaining gates.

Carry routine implementation through the [verified merge](../../../docs/agents/issue-tracker.md#integrate-through-main).
Record any separate release acceptance in the issue.
