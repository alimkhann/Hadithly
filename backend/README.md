# Hadithly Backend

Convex-only backend. The mobile apps talk **only** to Convex; Sunnah.now and
Gemini are called exclusively from Convex actions with secrets in env vars.

## Layout

```
convex/
  schema.ts            all tables (no votes/ratings/leaderboards by design)
  auth.config.ts       Clerk JWT integration
  users.ts             Clerk account, export and deletion
  subscriptions.ts     RevenueCat delivery queue and account status
  hadiths.ts           cached hadith rows, public search
  collections.ts       cached collections + volume outlines
  translations.ts      translation cache/publish (internal)
  community.ts         submission queue, moderation, audit log (internal)
  library.ts           bookmarks, favorites, notes, reading progress, push tokens
  quotas.ts            rolling seven-day AI allowance (5 Free, 100 Pro)
  actions/hadithData.ts  Sunnah.now proxy: books, outlines, reader pages
  actions/ai.ts          Gemini: grounded translation + submission review
  http.ts               RevenueCat webhook (POST /webhooks/revenuecat)
  crons.ts              recurring maintenance and stalled delivery recovery
  lib/sunnahNow.ts      provider adapter (ported from legacy hadith-provider)
  lib/grounding.ts      Gemini JSON/citation parsing (ported from legacy web)
  lib/identity.ts       Clerk identity helpers (subject = clerkId)
```

## Env vars

| Variable | Purpose |
| --- | --- |
| `CONVEX_DEPLOYMENT` | set automatically by `npx convex dev` |
| `CLERK_FRONTEND_API_URL` | Clerk Frontend API domain (auth.config.ts) |
| `SUNNAH_NOW_API_KEY` | Sunnah.now early-access API key |
| `GEMINI_API_KEY` | Google AI Studio key (translation + review) |
| `REVENUECAT_WEBHOOK_SECRET` | Authorization secret required by `/webhooks/revenuecat` |
| `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY` | Apple push provider credentials |
| `APNS_ENVIRONMENT`, `APNS_TOPIC` | `production` at launch and `com.hadithly.app` |
| `FCM_PROJECT_ID`, `FCM_CLIENT_EMAIL`, `FCM_PRIVATE_KEY` | Firebase HTTP v1 service account credentials |

Pass secret values through stdin. Keep them out of shell history and logs.
Use the [subscription template](subscriptions.env.example) for app IDs, store
products, environment and subscriber read access. Deploy the backend before
clients that send the optional `expectedAccountId` guard. The verified token
still determines the account.

The monthly defaults are 25,000 attempts, $10 total and $2 for Free within
that total. Explicit zero or invalid values block new spend in the affected
pool. Set `AI_MONTHLY_ATTEMPT_LIMIT` as an integer and `AI_MONTHLY_BUDGET_USD`
and `AI_FREE_MONTHLY_BUDGET_USD` as decimal dollars with up to six fractional
digits. Incomplete token receipts retain the reservation.

### Rehearse a subscription locally

From the repository root with Node 22 and the locked backend dependencies,
run `HADITHLY_FIXTURE_CONVEX_BINARY=/absolute/path/to/convex-local-backend node backend/scripts/verify-v2-entitlements.mjs 34470` on a committed
checkout. Leave that port and the next port free. The rehearsal runs the
committed backend in disposable Convex with two signed fixture identities.
It replaces the subscriber URL and model transport only in the temporary copy.
It checks webhook authentication, replay, paid and grace deadlines, refund,
cross-session restore, rolling usage after downgrade and deletion retry.
Run `bash scripts/verify-q2-purchase-queue.sh` on macOS for the Swift manager
with deterministic SDK callbacks. Keep the [store gates](../docs/Q2_VERIFICATION.md)
open until real sandbox transactions and provider configuration are verified.

## Local development

Use the shared local backend for normal Debug reading. Keep imports, withdrawal,
fault injection and destructive tests on disposable instances. Coordinate the
persistent service, listener and approved audience with the deployment owner in
[HAD-91](https://linear.app/hadithly/issue/HAD-91).

### Configure a build host once

The owner supplies a trusted private IPv4 API origin and a private 32-byte
random capability encoded as 64 lowercase hex characters. From any checkout run

```sh
python3 scripts/local_convex.py configure "http://$HADITHLY_LAN_IP:3298"
```

Enter the capability at the hidden prompt. Both Debug builds read
`~/.config/hadithly/local-convex.json` with owner-only permissions on each
build. This replaces the former per-checkout endpoint setting. Keep the
development Clerk key in the existing ignored configuration. A missing
profile selects loopback. An explicit Android environment or Xcode command-line
`CONVEX_URL` overrides the profile and omits the capability, even for the
same URL. Release uses the pinned production endpoint.

Use a trusted, isolated development network. The local HTTP transport carries
the capability and signed-in requests in cleartext. Treat the profile and
Debug artifacts as private. Restrict the listener to authorized test devices,
keep it off public interfaces and rotate the key when a build leaves the group.
The network address alone gives no corpus rights.

### Configure the shared service

Keep the backend's own `CONVEX_CLOUD_URL` on loopback. Forward the paired
API and HTTP actions ports from the approved LAN interface. Both apps derive
the actions port as API port plus one. Verify the advertised site address and
listener after DHCP changes. Preserve any existing device-specific listener
until its owner approves cutover.

On the verified local instance only, the operator sets
`HADITHLY_LAYERED_CONTENT_ENABLED=true`, leaves
`HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY` unset, and configures these values.

- `HADITHLY_LOCAL_QA_KEY_SHA256` is the SHA-256 hex digest of the exact ASCII
  capability without a newline. Keep the raw value out of commands and logs.
- `HADITHLY_LOCAL_QA_GRANTS` is a comma-separated list of
  `collectionId:grantId` entries from reviewed QA releases, one per approved
  Arabic or translation layer. Include only releases permitted for the whole
  test audience. Never infer permission from an existing account grant.
  Translated outlines stay account-only. Replacing a grant requires review of
  the replacement. Removing either setting disables new QA reads.

Verify catalog pagination, a manifest and an artifact as guest and two test
accounts. Repeat without the capability. Check the existing grant expiry,
license and withdrawal rules. Installed offline bytes retain their original
lease. Private data, processing permission, quota and administration continue
to use their own credentials. The isolated regression command is
`node scripts/verify-layered-content-local.mjs`.

### Isolated local development

Run these commands from the backend directory in a development worktree:

```sh
npm ci
npx convex deployment select local
npx convex dev
```

For initial setup, select the local deployment when Convex prompts. Use Node
22. Run `npx convex function-spec` and check that it reports a loopback URL
before running seeds, imports, or mutating test commands. Point the iOS
simulator at the same URL. For Android, use an explicit loopback `CONVEX_URL`
and `adb reverse` for both the Convex API and HTTP-action ports. Use the
[local recovery drill](../scripts/drill-convex-recovery.mjs) or the existing
[native loopback test harness](../scripts/verify-v2-native-correction.mjs)
for isolated data or authenticated test runs.

Use test-only issuer settings and provider fixtures. Keep hosted deploy keys,
live webhook secrets, and provider credentials outside the local replay
environment. The Convex CLI's local selection does not apply to
`convex deploy`. Use the separate approved deployment process for that command.

## Physical iPhone on the Mac's LAN

Use the existing iOS Debug configuration and your Mac's private IPv4 address.
The following table identifies the three targets.

| Profile | Convex URL |
| --- | --- |
| Local Debug | `http://127.0.0.1:3210` on the simulator or `http://<Mac LAN IPv4>:3298` on an iPhone |
| Hosted development Debug | `https://festive-cobra-664.eu-west-1.convex.cloud` for explicit hosted acceptance |
| Production Release | The endpoint fixed in `ios/Production.xcconfig` or the Android release configuration |

For a separate disposable instance use an unused port pair and an explicit
Debug build override. The raw TCP forwarder below is for an isolated,
firewalled test network. It forwards every route on those ports. Keep the
persistent listener under its existing owner.

```sh
node scripts/forward-convex-lan.mjs "$HADITHLY_LAN_IP" 3410 3411 3498 3499
```

Keep this process on a trusted LAN and stop it when done. Permit Local
Network access when the Debug app prompts. Run
`ConvexLANVerificationTests/testPhysicalDebugBuildReadsFromPrivateLAN` on
the selected iPhone to verify the bundled URL and Bukhari 57.
See the [Convex self-hosted configuration](https://github.com/get-convex/convex-backend/tree/main/self-hosted).

## Hosted integration checks

Use Cloud Development (`festive-cobra-664`) for provider-originated HTTPS
callbacks, hosted attestation and store acceptance, and deliberately scoped
warm smoke tests. The 168-row fixture keeps Bukhari volumes 1 and 2 and
the referenced hadith IDs. The Cloud Development upstream override keeps
cold misses from refilling the corpus. Run bulk seeds and uncached journeys
locally. Keep hosted test wrappers on their explicit target when exercising
real providers. For corpus acceptance, stage a bounded real-source release in
Cloud Development and pre-release Production using the shared delivery path.
Follow the [corpus development policy](../docs/evidence/HAD-57/README.md#development-and-release).

The December 2 cloud corpus retirement reconciled native fixture references
against retained IDs, verified a backup with file storage, and used the
announced maintenance window for the single-table import and readback. Keep
the upstream corpus refill blocked while testing hosted app reads. If recovery is needed after resuming, pause
again and reconcile the exact current corpus before restoring only that table.
See the current [HAD-63 migration record](https://linear.app/hadithly/issue/HAD-63).

## Auth model

Clients send Clerk JWTs; Convex validates them via `auth.config.ts`.
`requireIdentity()` returns `clerkId = identity.subject`. **Users never pass
their own userId** — rows are always resolved from the verified identity.

## Removed vs legacy (ethical/product decisions)

- No `translationVotes`, no upvotes/downvotes/ratingPercent anywhere
- No leaderboards, streaks, badges, or reputation
- Community submissions go through AI review + admin approval; nothing is
  publicly ranked
- Reading progress is private per user and never surfaced to others

See [the separate launch test-data reset plan](../docs/LAUNCH_TEST_DATA_RESET.md).

### In-app feedback (disabled until explicitly configured)

- Native POST `/feedback/v1/report` uses multipart `metadata` (version 1 JSON, explicit consent, request/install UUIDs) and contiguous `attachment0…3` parts. One or more text characters (up to 2,000); up to 3 PNG/JPEG images (4 MiB each), one supported nonfragmented H.264/HEVC MP4/MOV (15 MiB, 30 seconds). Total media: 19 MiB local, 25 MiB hosted. The server checks actual image/container bytes and sample timings; files remain untrusted and must not be rendered inline.
- General feedback uses the same multipart endpoint without media: add exactly `kind: "general"` and `subject`, keep only the message in `text`, and send `attachments: []`. Both are trimmed and must be nonempty. Subject is a single line, maximum 120 Unicode code points; subject + message + two separator characters must be at most 2,000 code points. General and legacy issue reports share the same account/install quotas, explicit consent, owner-scoped idempotency and private retention. Legacy clients send neither field and remain compatible.
- Local self-hosted action: `FEEDBACK_LOCAL_ENABLED=1`, loopback Convex only; verified Clerk account or exact existing native local-QA key. Uses private Convex file storage and never contacts a hosted service.
- Hosted: use a dedicated Worker with `workers/feedback/index.ts`; first-party `https://feedback.hadithly.app` only, explicit `FEEDBACK_ENABLED=1`, `FEEDBACK_CONVEX_ORIGIN` set to the intended HTTPS Convex site origin, and a private 64-hex `FEEDBACK_WORKER_SECRET` shared with that deployment (`FEEDBACK_HOSTED_ENABLED=1`). Bind `FEEDBACK_MEDIA` to a private R2 bucket; disable public bucket URLs and enable 30-day lifecycle expiry on `feedback/v1/` **before enabling**. Do not forward media to Convex. Configure edge abuse controls and keep request/body logging off.
- Convex retains only private report metadata and the exact immutable per-attempt object keys (derived from report/attempt IDs), with no public media route or email requirement. Account/install quotas and global daily report/byte caps are transactional. Accepted metadata/local media expire after 30 days; pending local attempts expire within 24 hours, orphan storage is swept, failed R2 attempts are deleted when safely known and ambiguous/crashed uploads expire by lifecycle. Review and document support-feedback retention/account-deletion semantics in the privacy notice before external enablement. Access operator inbox and private media through restricted service consoles, never public URLs.
