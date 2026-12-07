# Reset test data before public launch

Prepare a separate reset decision for Production before opening access. Use
the owner's test-only classification as a starting point. Confirm the target,
scope, time window, and backup with the owner before execution.

| Data | Reset scope |
| --- | --- |
| Test accounts and authentication | Identify disposable Convex users and their exact Clerk identities. Revoke test sessions and clear test bindings, notification tokens, quotas, and sandbox entitlement links. Retain approved operator access. Verify RevenueCat ownership and active purchases before disconnecting an identity. |
| Private reading state | Remove disposable Saved items, folders, bookmarks, favorites, notes, Continue positions, private reading statistics, and their sync state. Clear the corresponding device fixtures and prove that replay cannot restore them. |
| AI translations | Withdraw test-generated or fixture-only publications and remove their cached defaults and pending work. Keep source evidence and approved editorial translations. Review quota, billing, and audit retention before removing test job links. |
| Moderation and uploads | Cancel test work and resolve test submissions, appeals, review cases, jobs, and file references before removing disposable records. Preserve required audit facts. Check that withdrawn test content cannot be served from caches. |
| Content and delivery | Preserve canonical hadith IDs, source and edition metadata, license records, approved editorial text and artifacts, manifest compatibility, and provider endpoints. Confirm that publishing and processing gates stay closed during the reset. |

1. Inventory the exact records by target and provenance. Count each proposed
   deletion and report dependent IDs and files with the owner.
2. Export data with file storage to a private, checksummed backup. Record code,
   schema, integration configuration and environment variable names. Keep
   credentials in their current secret stores.
3. Rehearse the narrow reset and restore on isolated local Convex. Verify guest
   Reader, exact links, Saved and Continue isolation, manifests, and rollout
   gates. Use the existing account-deletion and withdrawal paths where they
   cover the intended operation.
4. After separate approval, hold relevant test writers through execution.
   Capture a fresh inventory and verify the target again. Record deletions,
   retained data, deployment settings and rollback evidence. Apply approved
   privacy deletions before reopening a restored environment.

This document records the launch classification only. The Cloud Development
fixture cutover does not perform a Production reset.
