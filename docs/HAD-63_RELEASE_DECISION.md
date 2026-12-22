# HAD-63 catalog release decision

December 2, 2026. [HAD-63](https://linear.app/hadithly/issue/HAD-63)

The dormant schema 2 catalog
deployed later that day. The December 3 loopback replay reused the sealed
Arabic, English, and Russian artifacts. It provisioned and verified 3,581
target-local Saved references, reused all IDs on retry, and passed catalog,
manifest, pack range, and withdrawal checks. The temporary deployment was
discarded. Hosted target bindings and signed-device acceptance remain separate.
Use the [corpus development policy](evidence/HAD-57/README.md#development-and-release)
for covered integration on each target. The hosted acceptance checks are in the
[5C.1 packet](https://linear.app/hadithly/document/5c1-hadeethenc-staging-decision-d9ea79a83b16).

Finish Cloud Development and pre-release Production acceptance with real
HadeethEnc artifacts. Verify registration, target authorization, native
installs, updates, withdrawal, and recovery over the real transport.

| Decision | Recommendation |
| --- | --- |
| Dormant catalog code | The five-file candidate deployed with its delivery flag and origin unset. Retain the read-only preflight and rollback procedure below. |
| Publisher artifact staging | Stage the core Arabic, English and Russian editions within the covered scope. Verify current publisher hashes, free-plan headroom and scoped credentials. |
| Content activation | Verify target Saved references, audience controls and publisher-scale Worker streaming. Rehearse install and withdrawal against the configured origin. |

## Production and rollback

Production returned 62 exports, of which 39 are public queries, mutations or actions, 22 internal and one HTTP. It has 17 declared tables and 27 ordinary declared indexes. Cloud development returned 230 exports and 74 tables with 162 declared ordinary indexes. Neither environment exposed the v2 catalog or translation endpoints. Production showed Convex function runtime 1.45.0 and an unset Node override. Guest reads found all seven legacy collections, the 97-volume Bukhari outline, the existing Bukhari 57 exact target, and working v1 list, base and pack manifest reads with no eligible production downloads. Cloud development still returned seven v1 base manifests. [HAD-55 deployment receipt](HAD-55_OFFLINE_MANIFEST_VERIFICATION.md)

The HAD-55 receipt identifies `3e7d4fa408acd443866ba71251f26cacb5bdf937`. Authenticated Convex metadata and a read-only configuration retrieval recovered all 50 production modules. Every recovered source and source-map hash matched the live inventory. Rebuilding the documented checkout produced the same executable code after normalizing two generated chunk names and their references. Source-map differences prevent a byte-exact source rebuild. Retain the recovered compiled bundle and its verified checksum for rollback.

The catalog candidate is tree `4526e273855ea1ea9c350a8d09901f7c0db441fd`. Its full-index patch SHA-256 is `e441695ca6b47fccca1b346aecb43dec6a3606cc82a352667a7f682272d3c47f`. It adds three public reads, seven internal functions, three tables and three indexes. It preserves the legacy routes, auth and cron configuration. The bundle excludes the v2 translation generation and moderation changes on current main.

The isolated rollback used the same database for the exact recovered bundle, candidate and exact recovered bundle again. Exports were 62, 72 and 62. Tables and indexes were 17/27, 20/30 and 17/27. Each phase verified guest Library discovery, opening all seven legacy collections, pagination and exact targets, owner Saved and Continue, wrong-account rejection, and a seeded v1 manifest and checksum-verified storage download. The three candidate tables stayed empty. The candidate returned an empty guest v2 catalog and null manifest and access results. The prior staging rehearsal also rejected a wrong Saved digest and a withdrawn release. The compatibility procedure exercised API contracts with synthetic data. It did not require an app upgrade.

## HadeethEnc release

The core set is a curated encyclopedia. The collection contains 3,581 Arabic entries, with 2,326 aligned English and 2,222 aligned Russian entries. All three share 2,221 entries. The six-edition trial adds 179 Japanese, 2,091 Urdu and 680 Chinese entries. Their source versions and ZIP hashes match the existing repository pins. The last successful upstream comparison was December 1. A fresh publisher download check timed out on December 2. [Core pins](../scripts/content/hadeethenc-pilot.json) · [Expanded pins](../scripts/content/hadeethenc-expansion.json)

| Release | Core | Six-edition trial |
| --- | --- | --- |
| Release ID | `od2:aeaeb1b56b6bdb1f7468dfd2c192a84b37633482aa0965c309186ec726ede610` | `od2:fa6dd1bf4937e0e232966ca2b6cbfb12bfbcaff6c6b750181f644b662360aa51` |
| Portable objects and wire bytes | 3,583 / 59,315,432 | 3,583 / 75,677,265 |
| Pack bytes | 44,221,112 | 57,182,763 |
| Pack SHA-256 | `bfefdfac01e6c77aef472881fb953f6c4fd8f6bf850455d52027fb0802589de3` | `245a826919c50e4754ef948627e305bbc19a6d0b463dadcbb3586a14a75696b8` |
| Decoded index SHA-256 | `72f35631ddf4c0b734efa049db21fefbc006d4b6cbaf112316b6ae0cbb8f8995` | `c5508b853c21dd89fba8203881a9bee20b25d4349369a90d48eeff174eba25b5` |
| Local Saved reference file SHA-256 | `b89c790cd7aa13ea86b70f7c55d2f7b0156f50a95cdbbbc1ed33e82e9fc513d3` | `950952050f9202a5545d0bb1fdcdbd8b1b5a418a0816b6288d7588bc11ba4ab7` |

Core versions are Arabic v1.8.0, English v1.25.0 and Russian v2.25.0. Trial versions are Japanese v1.8.0, Urdu v1.36.0 and Chinese v1.16.0. The publisher's download terms permit republication with attribution, unchanged content, retained source version, updates to the latest edition, reporting translation issues and appropriate advertising. The publisher-authored developer policy also permits app and offline use and format changes that preserve text and metadata. The [pre-launch rights review](OPEN_GATES.md#corpus-rights-review) tracks public use of the aligned selection and hosted audience. The selection excludes one Arabic row with missing source fields and two English and 27 Russian rows without a verified current Arabic match. The owner’s Bukhari permission is for its own grant. [Publisher terms](https://hadeethenc.com/en) · [Pinned publisher developer policy](https://github.com/IslamHouse-API/multilingual-quran-hadith-islamic-content-database-api-hub/blob/2d8afef6ad3b994f2e21f06671497157b0b8cf1e/README.md#-what-is-allowed)

All portable objects passed inventory and digest checks. Each 125,425-byte Saved reference file had 3,581 unique ordered IDs bound to the release's decoded index digest. Keep those files on the deployment's Convex origin. The candidate validates the uploaded file’s bytes and SHA-256 but does not allocate target IDs. Build or approve a bounded idempotent way to provision the target's reference IDs. Verify each ID against the exact collection and number before attaching that target's file to the staged release. Preserve existing private Saved keys. [HAD-58 content receipt](HAD-58_CONTENT_EXPANSION.md)

## Origin and serving budget

The Standard development bucket is private and has no managed public URL or custom domain. The Worker owns the custom hostname, binds the private bucket and has no workers.dev or preview URLs. TLS and `/health` passed with `servingContent:false`. The bucket contains 258 synthetic objects and 548,860 payload bytes. The live account inventory showed 265 Standard objects, 3,353,658 payload bytes and 25,621 metadata bytes. The partial December 2 UTC telemetry recorded 32,547 account Worker requests. Billing and subscriptions returned HTTP 403. Account plan and metered headroom remain open.

Keep checksum-addressed keys. Serve the compressed index and chunks as JSON with gzip encoding and the pack as identity-encoded JSON. Check checksum ETags, Range and conditional GET, warm and cold reads, bounded streaming, and purge before activation. The rehearsal Worker buffers full packs in memory. Stream the full response and verify it at publisher size before enabling delivery. If the audience is controlled, require matching Convex authorization and an exact release grant before every Worker cache lookup or response, including HEAD, 304 and 206. Keep controlled responses out of shared caches unless the cache sits behind the same grant check. On withdrawal, revoke the grant and manifest first, deny the release at the origin, purge the host cache and verify a warm request fails. An offline copy can remain readable until reconnect or the local grant expires.

The model uses guest sessions with a cold 431,679-byte gzipped index, ten 3,901-byte gzipped chunks, and a 25% core pack install rate. Ten percent of installs retry once after a quarter of the pack. For estimated R2 misses, use 90% cache hits on indexes and chunks, 50% on packs, and bypass the cache for Range. Each cold session uses four Convex requests and 15 document reads.

| Monthly workload | 100 sessions | 1,000 sessions | 10,000 sessions |
| --- | ---: | ---: | ---: |
| Worker requests, including retry | 1,128 | 11,275 | 112,750 |
| R2 Class B reads at modeled hit rates | ~125 | ~1,250 | ~12,500 |
| Convex requests and document reads | 400 / 1,500 | 4,000 / 15,000 | 40,000 / 150,000 |
| Convex database read bytes | 0.965 MB | 9.65 MB | 96.46 MB |
| Convex Saved file egress | 0.0125 GB | 0.125 GB | 1.254 GB |
| CDN payload to apps / R2 origin | 1.15 / 0.64 GB | 11.53 / 6.40 GB | 115.26 / 64.04 GB |
| Extra app transfer if every interrupted install restarts | 0.028 GB | 0.276 GB | 2.764 GB |

Core storage adds 0.0593 GB while retained. One core upload adds 3,583 Class A writes plus lists and retries. One HEAD per object would add 3,583 Class B reads, exceeding the proposed 1,000-read pilot cap. Standard R2 includes 10 GB-month, one million Class A and ten million Class B operations per month. Overage rates are $0.015 per GB-month, $4.50 per million Class A and $0.36 per million Class B, with free direct egress. The Workers Free limit is 100,000 requests a day account-wide. The large scenario exceeds that limit if concentrated in one day and exceeds 1 GB of Convex Starter file egress if every session refetches the Saved map. Paid Worker pricing starts at $5 per month. These are projections and published allowances. Verify billable headroom before approving traffic. [R2 pricing](https://developers.cloudflare.com/r2/pricing/) · [Workers pricing](https://developers.cloudflare.com/workers/platform/pricing/) · [Convex limits](https://docs.convex.dev/production/state/limits)

For a named pilot, the prior proposed caps were 24 hours, 64 MB storage, 4,000 Class A operations, 1,000 Class B operations, 1,000 Worker requests and 512 MB delivered, with zero extra spend. Confirm the account and revised staging read budget first. At most 11 full core packs fit inside the payload cap before index and chunk traffic. The six-edition object set exceeds the storage cap.

## Measured split-route rehearsal (Goal 12)

December 21, 2026, `fef55a4f`. A fresh loopback Convex instance returned the
actual v2 catalog and manifest for a 40-entry synthetic edition. The unchanged
Worker ran with a separate local Miniflare R2 binding and a cold edge cache.
The client checked exact passage, object digest and size. These are HTTP
response-body bytes, not billable egress, and exclude setup, backup, headers
and framing.

| Scenario | Convex calls / bytes | Worker requests / bytes | Local R2 reads / bytes |
| --- | ---: | ---: | ---: |
| Cold catalog to first passage | 2 / 1,739 | 2 / 2,728 | 2 / 2,728 |
| Immediate warm edge, same passage | 2 / 1,739 | 2 / 2,728 | 0 / 0 |
| Download for offline | 1 / 1,391 | 2 / 15,025 | 1 / 12,413 |
| Reopen installed, with access recheck | 1 / 228 | 0 / 0 | 0 / 0 |
| Revalidate index (304) | 0 / 0 | 1 / 0 | 1 HEAD / 0 |
| Resume pack range (206) | 0 / 0 | 1 / 200 | 1 / 200 |
| Read verified installed bytes without transport | 0 / 0 | 0 / 0 | 0 / 0 |

Six matching Convex completion events included three query cache hits and
5,732 bytes of database reads. The warm index and chapter chunk hit the edge;
the full pack streamed from storage. A 304 avoids body bytes, not every R2 read.
This proves the local v2 split, not hosted schema 3 direct delivery or signed
native offline acceptance.

At **1,000 repetitions of each of the first four rows**, those same synthetic
sizes and cache states would give 6,000 Convex requests, 6,000 Worker requests,
and 3,000 R2 reads. This is a projection, not an invoice or a capacity claim.
Keep Worker-to-client and R2-to-Worker bytes separate; they can be the same
artifact crossing two boundaries. Hosted acceptance still needs an approved
isolated synthetic Convex/R2 lane, matched workload windows and dated provider
billable-usage access. Keep backup/export/restore traffic separate. Do not
change the shared origin, copy production data, or upgrade a plan.

## Operator checks

The private deployment packet is at `/Users/alim/Developer/Artifacts/Hadithly/HAD-63/baseline-rollback-20261202/README.md`. It carries the exact inspection, isolated replay, deploy and rollback commands. Run the inspection and isolated replay with Node 22 and check `SHA256SUMS` first.

| Artifact | SHA-256 |
| --- | --- |
| Exact recovered production bundle | `43d941af693cdbce13c53f8f9a3e041b4d365e79dc476e33636bfe11ca75f2b5` |
| Tested compiled rollback template | `7ed837f19cb173ec5bfa1e0cc8a4e495310cbd0d83d2ca90e91ccc247312a6ef` |
| Candidate source archive | `4f7988baf8a0e630842b9766a66adb6045b0225cacd2b3b7b70244f00de3ac8b` |
| Candidate compiled request | `de964ed903e956024e19954d8587f0571a246911588e5adbb5796dd1f9c16b90` |

1. Recheck the live module hashes, function declarations, flags, and active and in-progress schemas against the packet. Production reports a 20-table in-progress schema and the expected 17-table active schema. The API did not identify who created the in-progress entry. Investigate any unexplained change before an approved push.
2. After separate dormant rollout approval, deploy the pinned candidate source archive through the stock Convex CLI. Confirm the exact target and check the deploy plan for the three additive indexes. Supply the existing operator session and keep both catalog environment variables absent.
3. Verify 72 exports, the unchanged v1 operations, all three indexes ready and an empty signed-out v2 catalog. If the dormant rollout fails after finalization, use the pinned `3e7d4fa` source fallback while all three new tables remain empty. Confirm the plan removes exactly their three indexes and no v1 functionality. The compiled template is byte-exact and passed the isolated push protocol. Hosted use of that exact template requires the supported operator path.
4. If a release has already been staged, preserve the schema and withdraw exposure first. Moving populated tables or restoring database data requires its own reviewed recovery plan. The older HAD-55 fallback `4fc3151` predates the working v1 manifest reads.
5. Re-run the local [portable inventory procedure](HAD-58_CONTENT_EXPANSION.md), confirm current publisher export hashes, budget the scoped writes and verify object properties on the private origin. Keep the grant unserved until target Saved binding, audience controls and withdrawal pass.

## Provision hosted Saved references

Take the decoded HadeethEnc membership index from the exact sealed release.
Generate the [operator plan](../scripts/content/publisher-reference-plan.py)
with the decoded index file and its SHA-256 from the sealed release. Set
`HADITHLY_PUBLISHER_REFERENCE_PLAN` to the resulting JSON on the selected
deployment. Upload those same index bytes through
`contentReleases:prepareSavedReferenceUpload` and pass the resulting storage ID
to the internal `publisherReferences:prepare` action. It verifies the bytes
before writing bounded batches and returns the target IDs in membership
order. Repeating it returns the same IDs. A conflicting identity stops the
affected batch. The batch digests bind the writes to the approved membership.
Hosted guest exact links do not expose these Saved anchors.

Verify the returned IDs against the deployment and bind the ordered Saved
map to the same index digest. Upload that map to the same Convex deployment
and attach its storage ID, size and SHA-256 when staging the release. Unset
`HADITHLY_PUBLISHER_REFERENCE_PLAN` when provisioning finishes.

## Native download recovery

On the iPhone 18 Pro simulator the old transport discarded the 14,295,690 received bytes and made a full second request. On this Android 16 emulator the old transport already retained and resumed those bytes, although a desktop JVM preflight had reported successful early EOF. The Android app did accept a malformed `Content-Range` and activate the replacement when its body happened to pass the digest.

Both app builds now retained the 14,295,690 bytes and requested only 42,887,073 after the same drop. The fixture verified the complete 57,182,763-byte SHA-256 `0ff20c354b1f28bbdaeb2515805f5b46df1c3148580235e6fc88551aed90acbf`. Both accepted the case-insensitive HTTP byte-range unit and rejected a bad range, changed or weak ETag and damaged partial. A rejected range clears the staging file so a later retry can start fresh. A server returning 200 to a Range request restarted the staged file and installed the verified replacement. Pausing retained the partial and explicit cancellation removed it. The older installed copy stayed readable until verification and activation succeeded. Retries are user-initiated and check the current manifest once per attempt. The storage preflight reserves the remaining bytes plus 8 MiB of headroom and rejects invalid lengths.

The large fault matrix uses a padded synthetic v1 envelope through the real app stores and transports. The separate v2 test reopened a queued app store, refreshed the published manifest and verified the index and a 313,438-byte synthetic pack. Full publisher-size v2 parser memory, physical devices and the final hosted Worker still need release verification. The native fixture and the exact run commands are at `/Users/alim/Developer/Artifacts/Hadithly/HAD-63/native-recovery-20261202/README.md`.

Force-stop tests terminated each app while its partial file was open. On relaunch the download moved from downloading to paused. iOS retained 2,228,224 bytes and fetched 54,954,539, while Android retained 1,507,328 and fetched 55,675,435. Each resumed app validated the final digest. The start and resume logs identify distinct process IDs.

Sampled whole-process RSS reached about 391 MiB during the iOS restart run and 606 MiB during the longer Android fault matrix. The windows and workloads differ. Measure structured, publisher-sized v2 content with existing Saved anchors before activation.
