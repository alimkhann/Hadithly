# HAD-70 private meaning search

The owner-local beta covers the 42 Arabic entries of [Nawawi in Fawaz Hadith API](https://github.com/fawazahmed0/hadith-api/blob/df57907be35291c91ad6a6691180e22ca9920784/editions/ara-nawawi.min.json). In the Reader, submit a topic in English, Russian or Spanish using the corresponding interface locale. A strong match adds one result with a source, printed number and original Arabic preview. Opening it requires a fresh server check. Arabic and Kazakh keep ordinary search.

## Decision on December 24, 2026

| Locale | Correct / shown | Recall@5 | Precision | Coverage | Gain over installed | Decision |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Arabic | 6/8 | 60% | 75% | 57% | +60 pp | Off |
| English | 7/7 | 70% | 100% | 50% | +70 pp | On |
| Russian | 8/10 | 80% | 80% | 71% | +80 pp | On |
| Kazakh | 4/4 | 40% | 100% | 29% | +40 pp | Off |
| Spanish | 8/9 | 80% | 89% | 64% | +80 pp | On |

A separate fresh-context author read the source and wrote [70 new cases](../../../testdata/nawawi-blind-v3.tsv) without seeing the ranker or its output. Each language has ten distinct positive targets and four hard negatives. Three negatives per language concern material outside the collection and one introduces an unsupported condition. These are synthetic judgments with no independent linguistic or religious review. The holdout digest is `ade70952a041fad8ccf34dd02286114986813d4df3e7547be1a878e2cd80346f`. Use it for regression only from now on.

Count the expected source record among the first five **displayed** results. This build shows at most one. Precision divides correct rows by all shown rows, including negative cases. Coverage divides answered queries by all 14. Gain is the absolute recall change over the same edition's exact aliases, Arabic FTS4 and installed topic fallback. The baseline found zero positive targets. All 42 printed references resolved exactly in the portable baseline and 43 abstained. The release thresholds per language are 60% recall, 80% precision, 50% coverage and 15 percentage points of gain. Russian met the precision threshold exactly, including one false hit on a negative. The result cannot establish support for a religious claim.

## Model sequence

1. [EmbeddingGemma 2](cloudflare-semantic-research.md) ran first with cosine at 256 dimensions. Each row used `title: none | text: {Arabic topics}` and each query used `task: search result | query: {query}`. On the [first set](../../../testdata/nawawi-calibration-v2.tsv), require score ≥0.70 and gap ≥0.028, or score ≥0.785 and gap ≥0.010. In AR, EN, RU, KK, ES order the correct/shown counts were 5/7, 2/4, 4/7, 1/2 and 1/4. Each language had ten positives.
2. Rebuild with the English topic title in the title slot. Freeze score ≥0.705 and gap ≥0.027 on the first set. The [second set](../../../testdata/nawawi-holdout-v2.tsv) had 12 positives and five negatives per language. Counts were 6/7, 5/8, 2/5, 0/0 and 7/9. No language passed all gates.
3. Only then test [BGE-M3](https://developers.cloudflare.com/workers-ai/models/bge-m3/). Workers AI returned 1,024 dimensions. Compare Arabic tags, English titles and their concatenation on the two earlier sets. Use the concatenation in [record order](../../../testdata/nawawi-discovery.json), with a single space, and the plain query. Freeze cosine ≥0.505 and top-two gap ≥0.035 before scoring the third set. Verify that Vectorize reports all 42 rows before querying. The first indexing probe returned no matches while ingestion was pending.

[Rankings](rankings.tsv) follow TSV order within each run. Timings for embedding batches and individual Vectorize calls are separate. The last three columns record the installed baseline and a separate replay through local Convex and the authenticated Worker with disabled languages excluded. This replay verified every returned digest and ID. Its median round trips were 889 ms EN, 889 ms RU and 793 ms ES. A sequential repeat after adding the language and quota check measured 890, 851 and 893 ms respectively. These observations exclude keyboard, page rendering and navigation.

## Rights and operation

The live owner-local grant and registered search index bind manifest `0e74c1d617a6ebeeb5b03dc33346b5ccdca620e33417cb8f64198a685cc37ef7`. The verified Arabic pack is `302d764d76a39a90d9aca8fe9006111eb83d21703936d6d153818e2df1cde10a`. The separate [private benchmark](../../HAD-70_HELD_OUT.md) reproduces the identical pack with unverified distribution terms. Only the live manifest may authorize service. External distribution remains subject to [rights review](../../OPEN_GATES.md#corpus-rights-review).

Use one private loopback Convex deployment. The [indexer](../../../backend/tools/semantic/index.mjs) checks the live registered grant, pack digest and ordinal mapping. It sends only original retrieval labels to inference. Vectorize stores passage vectors and the 64-character canonical suffixes. Never put the publisher text, history, account identity or user queries into the index. Check account headroom and the recorded permission before any rebuild.

- Set operator-only Cloudflare credentials in the environment for the indexer. Run `node backend/tools/semantic/index.mjs 18770` on a fresh authorized deployment with a 1,024-dimensional cosine index named `had70-nawawi-302d764d-bge`. The optional local QA key stays on loopback. Wait for the returned mutation and 42 visible vectors.
- Bind the [Worker](../../../backend/tools/semantic/worker.mjs) to Workers AI as `AI` and that index as `INDEX`. Set a unique random bearer secret as `ACCESS`. Disable invocation logs, traces, gateway logging and previews. Set `HADITHLY_MEANING_HOST` and `HADITHLY_MEANING_TOKEN` in the private Convex environment only. Remove the token to disable. No client holds this key.
- Opening search on this edition makes one language and quota check. The sheet identifies online meaning search before submission, even with downloaded text. A submitted search uses one HTTP action, one authorized reservation and at most one resolution query. A single aggregate counter bounds the deployment to 250 attempts per UTC day. No query text enters a Convex function argument, database, cache or telemetry event. The authenticated Worker receives the POST body and passes only a vector to Vectorize. Missing configuration, denial, offline errors and quota failures yield no extra result.
- Withdraw the search registration or revoke the source grant to prevent new results and opens. Remove withdrawn vectors from the private index separately. A previously displayed row expires within 30 seconds, disappears on a confirmed denial or edit, and cannot authorize a tap on its own.

For replay, use the pinned Arabic source in the private folder described in [local discovery](../../HAD-70_DISCOVERY.md) and run `python3 -B scripts/content/benchmark_meaning.py "$D"` against an isolated authorized server on ports 18770 and 18771. This sends the fixed synthetic cases only. Production, public distribution, physical phones and billed Convex usage are outside this evidence.

## Hosted account-only preparation (disabled)

Hosted requests require the existing hosted account-only layered configuration, an authenticated reader with the exact active account grant, and a separate server-owned semantic approval. The local QA header is rejected on hosted requests. A lexical index permit alone is insufficient. Successful POST responses now include an opaque meaningReceipt; the native tap must recheck validateMeaningAccess with exact manifest, locale and receipt (no query text, no Worker, no dependency on remaining quota). Ordinary exact passage access still applies.

The optional server environment HADITHLY_HOSTED_MEANING_APPROVALS accepts at most two exact objects:

- manifestSHA256, grantId, indexSHA256 (registered lexical index digest), permissionRef (HTTPS reference to separately recorded embedding/query-processing approval), approvalRevision (SHA-256 of that immutable approval receipt), locales (subset of evaluated locales), expiresAt (integer milliseconds).
- Optional invitedGrantIds lists up to 100 explicitly approved effective invitation grant IDs; absent or unmatched denies meaning for invited accounts. This does not grant AI generation.
- workerHost, workerVersion (actual Cloudflare version ID), vectorMutation (exact last processed Vectorize v2 mutation UUID), vectorCount (evaluated corpus count), modelRevision (SHA-256 of the immutable evaluated model/index build receipt).

The operator must separately verify deployed [Worker version and bindings](https://developers.cloudflare.com/workers/versions-and-deployments/) and the pinned binding's actual Vectorize v2 mutation and count. A hosted Worker requires HADITHLY_MEANING_BINDINGS, keyed by existing edition alias, holding model, modelRevision, vectorMutation and vectorCount, plus the [CF_VERSION_METADATA](https://developers.cloudflare.com/workers/runtime-apis/bindings/version-metadata/) binding. Its authenticated HEAD verifies exact runtime version and actual Vectorize describe() metadata without sending the search query. The POST repeats checks before and after the one embedding and vector retrieval. A missing, replaced or incompatible Worker fails closed. Convex rechecks the exact approval fingerprint after preflight and after the response; a replacement requires a new approvalRevision, never reuse a revoked approval revision. The local-only pilot retains its previous unbound Worker compatibility, but is not hosted acceptance.

Missing, expired, mismatched or withdrawn approval denies service. The aggregate cap remains 250 attempts per UTC day; hosted adds at most one HEAD and one POST, one embedding/vector query and bounded metadata reads per attempt. The query stays at 512 bytes, result JSON at 2 KiB; the result must still resolve an exact active canonical passage. Never infer hosted semantic permission from API access, reading/offline permission or the local QA scope.

No hosted grant, semantic approval, worker credentials, deployment or new corpus was activated. The model alias itself does not attest immutable provider weights: the modelRevision is an approved build/evaluation receipt, not a provider weight hash. Do not configure real hosted access until actual deployed version, Vectorize mutation, model/evaluation receipt, rights and privacy, approved cost headroom and native acceptance are verified. New content manifests require a reviewed pinned index and evaluation; public/anonymous access requires separate product, rights, privacy and abuse review. Remove withdrawn vectors from the private index separately. Exact, lexical and offline topic search remain independent.

## Account checks

Cloudflare returned the requested model, a 256-float probe for 14 input tokens and a measured 0.00215138 neurons. Before the run, both index lists and the current UTC day AI and month-to-date Vectorize query groups were empty. No subscription was changed. The Billing API denied subscription and billing-usage reads with HTTP 403. Treat [Free allowances](cloudflare-semantic-research.md#free-capacity) as comparison limits. At 15:06 UTC, GraphQL reported 19.6904 neurons against 10,000 daily, 425,984 queried dimensions against 30 million monthly and 96 Worker invocations with no errors. These delayed counters are account-wide. Both indexes held 42 records, or 53,760 dimensions against 5 million. The private Worker has AI, Vectorize and secret bindings only. Logpush is off.

## Native reproduction

Use an isolated owner-local registry on ports 18770 and 18771 with the pinned edition, search index and worker configuration. Use the same Debug Convex URL on both platforms. For Android, reverse both ports on the selected emulator and run the connected checks from the root.

```sh
python3 scripts/run-android-ui-tests.py --serial emulator-5554 \
  --class com.hadithly.app.DevelopmentContentJourneyTest#submittedMeaningOpensNawawi \
  --class com.hadithly.app.LayeredSearchAcceptanceTest#nawawiMeaningRequiresLiveAccessOnOpen
```

For iOS set `HAD70_MEANING=1` in both test runners and `HAD45_CONTENT_PILOT=1` in the UI runner. Run `DevelopmentContentUITests/testSubmittedMeaningOpensNawawi` and `LayeredSearchTests/testNawawiMeaningRequiresLiveAccessOnOpen`. The sheet checks submission and cancellation. The session checks the exact number, retains withdrawal tracking through a late lexical miss and refuses the retained hit after loss of network or confirmed local denial. `backend/convex/semantic.test.ts` covers server withdrawal and quota. Run `npm --prefix backend test -- tools/semantic/worker.test.mjs` for the binding boundary.
