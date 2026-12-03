# Hadithly Backend

Convex-only backend. The mobile apps talk **only** to Convex; Sunnah.now and
Gemini are called exclusively from Convex actions with secrets in env vars.

## Layout

```
convex/
  schema.ts            all tables (no votes/ratings/leaderboards by design)
  auth.config.ts       Clerk JWT integration
  users.ts             user upsert from Clerk identity, entitlement sync
  hadiths.ts           cached hadith rows, public search
  collections.ts       cached collections + volume outlines
  translations.ts      translation cache/publish (internal)
  community.ts         submission queue, moderation, audit log (internal)
  library.ts           bookmarks, favorites, notes, reading progress, push tokens
  quotas.ts            AI generation quota (free 20/mo, pro 500/mo)
  actions/hadithData.ts  Sunnah.now proxy: books, outlines, reader pages
  actions/ai.ts          Gemini: grounded translation + submission review
  http.ts               RevenueCat webhook (POST /webhooks/revenuecat)
  crons.ts              monthly quota reset (daily push lands in Phase 3)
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

Set the secret ones with `npx convex env set KEY value`.

## Local development

Use local Convex for everyday changes, full-book and cold cross-volume Reader
tests, global search, performance work, and routine native integration tests.
Run these commands from the backend directory in a development worktree:

```sh
npm ci
npx convex deployment select local
npx convex dev
```

For initial setup, select the local deployment when Convex prompts. Use Node
22. Run `npx convex function-spec` and check that it reports a loopback URL
before running seeds, imports, or mutating test commands. Point the iOS
simulator at the same URL. For Android, use the ignored debug configuration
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

Run the isolated Convex backend on loopback with separate API and HTTP-action
ports. For device testing, advertise `http://<Mac LAN IPv4>:3298` as
`--convex-origin` and port `3299` as `--convex-site`. This keeps returned
file and HTTP-action URLs reachable from the phone. Use the matching device
address in the ignored iOS `Secrets.xcconfig` or pass it as `CONVEX_URL` to
the Debug build. Forward both ports from the repository root, with the
local backend ports first.

```sh
node scripts/forward-convex-lan.mjs "$HADITHLY_LAN_IP" 3210 3211 3298 3299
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

For the December 2 cloud corpus retirement, the migration procedure reconciled native
fixture references against retained IDs, verified a backup with file storage,
and used the announced maintenance window for the single-table import and readback. Keep the upstream corpus refill blocked
while testing hosted app reads. If recovery is needed after resuming, pause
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
