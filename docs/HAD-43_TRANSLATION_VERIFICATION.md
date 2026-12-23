# HAD-43 Reader translation pilot

See the [December 23 benchmark and rollout decision](HAD-69_TRANSLATION_BENCHMARK.md) for the current evidence.

Historical baseline `40c915691d0476149e9f308792ad2ab7cd2de7c2`.

## Existing behavior and this increment

- Both apps had a visibility-triggered generation path enabled by default. Prior first-reading evidence disabled the preference for the run. Page opening and paging now read the existing exact-locale cache. Generation starts from the Translate action or a retry of an explicit request. Locale and account changes cancel the native request and discard late responses. A provider request already accepted by the server may still incur cost.
- The existing server path verifies account and device proof, checks the public default, then transactionally claims a job and reserves spend. It deduplicates by provider and passage identity, exact locale, original-input digest, model, prompt and comparison revisions. Allowance is five new results for Free and 100 for Pro over seven days. A public cache hit skips provider, spend and allowance changes. The estimate uses a $0.02 attempt reservation, a default $10 monthly budget with a $2 Free pool, and provider token receipts to settle known spend. A missing receipt holds the reservation conservatively. Configured deployment amounts and billed usage were unavailable for this session.
- The provider call uses Gemini 2.5 Flash-Lite, the existing delimited Arabic/provider input and up to three permission-checked comparisons for the same narration. The input can include cached provider English. The active request uses a 40-second timeout and one SDK attempt, without a Google Search tool. It cites only a currently eligible comparison actually identified by the response. The two-minute lease fences late completions; an expired job can be claimed again and late cost can still settle. Native cancellation does not interrupt an admitted server action.
- Exact-locale resolution prioritizes eligible official, approved community, then cached AI. A provider outage leaves those reads available. Three provider failures open a one-minute circuit, then one lease-fenced probe can try recovery. Provider rejection carries a retry timestamp. Account deletion removes the private owner link from in-flight legacy jobs. Their treatment of already authorized public-source output follows the existing global-cache policy.
- Daily notifications use eligible existing translations only. A cache miss cannot trigger provider work. The legacy Reader action checks its cache before the default-closed `AI_LEGACY_TRANSLATION_LOCALES` allowlist.

## Versioned release boundary

The v2 Reader uses verified publisher artifacts. Current curated Convex references resolve Saved identities and contain empty Arabic. Treat them as references only. The release grant binds the artifact and edition checksums for delivery. Model processing and sharing a derived result require their own permission.

For the server-side v2 lane, bind the opaque canonical passage ID, edition identity, original revision digest, exact canonical locale and translation task profile. Derive the display key independently of the provider. Key generation flights additionally by model, prompt and approved reference revision. Keep output revision and permission dependencies on the accepted publication entry. Retain the existing legacy key namespace for compatible reuse. An explanation needs a separate task profile. Coordinate grant validation and accepted overlays with HAD-67 and quarantine and evaluation inputs with HAD-74. Give a verified publisher row priority over an accepted overlay and resolve network failure and offline absence separately from confirmed missing text.

## Provider selection and evaluation

Keep one existing generator and its eligible internal comparisons for the next bounded pilot. Test direct Arabic alone against exact eligible comparisons before introducing an external retriever. Published and eligible cache paths require zero external calls. The current prompt and key are unchanged in this increment.

| Candidate | Cost and limits to verify |
| --- | --- |
| Direct Arabic or eligible internal references with Gemini | $0.10 per million input and $0.40 per million output tokens at listed standard paid rates. With mock receipts of 3,000 input and 500 output tokens, the existing estimator yields $0.0005 for one grounded generation and $0 for reuse. [Google pricing](https://ai.google.dev/gemini-api/docs/pricing) |
| Gemini with Google Search | Documented 2.5 paid overage is $35 per 1,000 grounded prompts after the included daily quota. Confirm project terms, eligible-domain controls and retention before using this path. [Google pricing](https://ai.google.dev/gemini-api/docs/pricing) |
| Exa | Listed search modes from $4 per 1,000 requests. Check costs for the selected mode and terms for persisted citations or content. [Exa pricing](https://exa.ai/pricing) |
| Brave | Prepaid search credits. Persistent API result storage requires a plan that explicitly includes it. Publisher rights remain separate. [Brave Search API](https://brave.com/search/api/?md_slot=main&md_sponsor=brave) |
| Tavily | Listed pay-as-you-go at $0.008 per credit, with one credit for basic search and two for advanced. Treat result storage and publisher reuse rights as unverified. [Tavily pricing](https://docs.tavily.com/documentation/api-credits) |
| Direct extraction or Firecrawl | Direct extraction has no search-provider fee. Limit it to approved known URLs with bounded fetch and verified publisher terms. Firecrawl's basic scrape uses one credit per page and has a separate Enterprise retention option. [Firecrawl pricing](https://www.firecrawl.dev/pricing) · [Retention](https://www.firecrawl.dev/blog/zero-data-retention) |
| Local Ollama | No hosted inference request in local-only mode. Count elapsed time, memory and hardware use. Pin model and license before comparing. [Ollama FAQ](https://docs.ollama.com/faq) |

Start with six rights-cleared narration and locale pairs. Include Russian, Kazakh and one additional launch locale. Cover a negation, a split narration, a combined reference, a missing exact locale, a long chain and an irrelevant or instruction-bearing retrieval result. Fix the exact Arabic revision and equivalent target-locale references before testing. Record exact-passage relevance, additions and omissions, meaning reversals, target language, attribution and citation support, attempts per accepted result, token usage, any retrieval and extraction charges, latency and failure outcome. Keep raw content local and publish aggregate receipts only. Hold a result for any meaning reversal, invented citation, variant substitution or unverified permission. Live provider calls, semantic scores, storage permissions and external cost or latency comparisons remain open.

## Reproduce the local checks

From `backend/` with the locked dependencies and generated Convex API, run `npm test -- convex/quotas.test.ts convex/generationReferences.test.ts convex/firstReading.test.ts convex/generationCosts.test.ts`. The suite uses fixtures and mocks. It checks provider-call count, exact-locale reuse, zero extra reservations, typed references, stale result rejection, cost settlement and Free/Pro allowance. The native `TranslationQ1` fixtures cover Reader opening and paging, an explicit action and cached guest display. These are local regression checks. Live first-reading and entitlement receipts are tracked in HAD-6 and HAD-49.

## V2 authorized shared lookup

The [v2 resolver](../backend/convex/v2Translations.ts) registers a passage by verifying the active release's index and selected chunk bytes against their receipts. Registration stores the original binding and exact publisher-locale inventory without copying publisher text into Convex. The binding includes the canonical ID, source edition identity and exact Arabic digest. A release metadata change can reuse the binding while revised Arabic gets a new one.

Approved AI and community revisions require a separate sharing grant for the original binding, exact locale, kind and content digest. A trusted workflow records the approval receipt. Operator-only publication moves an indexed pointer with compare-and-swap. Updating or revoking a grant invalidates active consumers. A later eligible publisher edition takes priority, and a revoked or superseded shared revision cannot restore itself. The public query returns publisher, approved shared, confirmed missing or temporarily unavailable. It performs bounded indexed reads and issues zero origin and model calls.

On iOS and Android, the hosted curated Reader shows publisher content from the verified local artifact first. It subscribes to existing approved translations for missing exact-locale passages on the current page only. The subscription checks the returned Arabic digest, locale and expiry and discards old page and locale responses. Lookup failures and known offline absence have separate states. Shared text lasts in memory for the visible page and is labeled by origin. Offline overlay installation, distribution, and production acceptance remain open.

## Explicit v2 jobs

The `AI_ENABLE_V2_GENERATION` flag and an active processing grant for the exact verified source and locale control the Translate action. Grant approval includes private display permission and is separate from release and sharing approval. The request uses the same Clerk identity and native integrity proof as the legacy lane. Published and approved shared results take priority before any quota reservation.

The queue reserves account allowance and global provider spend in the same transaction. Another tap by the owner joins the job. Other accounts receive a busy outcome while the same source and locale are in flight. Expired or failed jobs allow a bounded explicit retry. The worker verifies the original, then claims the single provider dispatch. Cancelled or superseded output stays unavailable, and a missing provider receipt keeps the conservative spend reservation. A completed draft expires within 24 hours or at the processing deadline, whichever comes first. Publication requires the independent sharing path.

The mocked provider regression observes a scheduled dispatch, owner-only progress and result, cancellation before and during dispatch, retry limits, timeout, publisher priority and a one-attempt cost receipt. Direct Arabic generation uses the verified hosted original as its source. Live provider and device attestation acceptance requires a separate authorized rehearsal.


## Authorized internal comparison

A processing grant may include one comparison from the same published passage. The comparison has its own terms receipt, exact locale, edition, snapshot and text digest. The worker verifies those fields in the same index and chunk reads used to verify Arabic. The prompt treats the comparison as untrusted data and gives the Arabic original priority.

The draft contains a source link only when the provider reports using the verified reference ID. The link comes from the verified publisher artifact. The Reader shows it within the requester's private draft. The mocked tests cover an eligible comparison, a digest mismatch that avoids any provider call, and a fabricated reference ID that produces no draft or allowance charge. The benchmark bundle records the separate local synthetic quality comparison.

## Independent meaning review for comparisons

The comparison gate requires two distinct records. The processing grant attests to permission. The meaning decision attests that the exact registered Arabic digest and exact comparison edition and text digest preserve the same claims. Only the current equivalent decision can support a grant, and the grant cannot outlive it. A new conflicting or inconclusive decision invalidates older grants and private results. The operator API records the decision receipt without storing reviewer text or calling a model. An approved review workflow can submit its result through the same internal contract.

The worker still rechecks the signed artifact and exact bytes. The existing untrusted-evidence instruction detector can hold an instruction-bearing comparison before provider dispatch. Legacy comparison grants require a current decision before reissuance. Direct Arabic uses its separate processing grant. A comparison link records the model's reported use of the permitted reference. The generated draft still requires its own semantic review for publication.

The local disagreement replay found a Spanish output that preserved Arabic meaning and cited a conflicting reference. The regression now rejects an explicitly conflicting meaning decision before admission. A separate stale-result fixture keeps the incurred provider cost when a new adverse decision arrives during a mocked generation.

## Applying review results to the exact comparison

The internal [v2 comparison review API](../backend/convex/v2ComparisonReview.ts) connects a separately authorized review workflow to the generation gate. Register the passage first. Call `v2ComparisonReview:prepare` with the collection, content version, canonical ID, exact comparison edition and digest, review permission receipt, and expiry. It verifies the current artifact and returns a private review packet plus its digest. The permission receipt must cover both exact texts and the reviewers used. Keep prepared packets and raw responses within the approved workflow.

Use the existing [meaning and challenge review contract](../backend/convex/actions/evidenceReview.ts). The trusted workflow attaches the original `packetSHA256` to each supplied `ReviewPass` and calls `v2ComparisonReview:apply` with the same scope and expected current review ID. The action re-fetches the exact release artifact and matches both packet digests. Both distinct passes must cover the Arabic source and agree on meaning for an equivalent decision. A contradiction or uncertainty holds the comparison. Copied packets, repeated reviewers, missing source verdicts and stale release versions fail validation. The stored decision retains a digest of the receipts. Preparation and application issue no model calls. Only an approved runner with a separate review allowance can execute the provider requests.

## Downloaded shared translations

A separate offline approval names one exact Arabic release, target locale, current approved revision per passage, and offline deadline. Approval and replacement use an indexed pointer with compare-and-swap. Download rechecks every bound publisher and shared decision. Correction, revocation, or release replacement invalidates the previous download on the next sync. Offline devices enforce the shorter of the overlay and base deadlines. The initial Convex payload holds up to 48 approved passages and 512 KiB. R2 delivery and broader publication remain separate.

Both Settings screens can request the selected language once a compatible v2 base is installed. They check the returned SHA-256 and release binding before atomically replacing the overlay in that base’s directory. A transport failure keeps a still-valid copy. An authoritative absence or version change clears the old copy, including when the replacement transfer fails. The offline Reader matches the local Arabic digest and keeps publisher text first. No model or search calls are part of downloading or reading an overlay.

## December 15 calibration replay

Use the private frozen directory with its original holdout-spec.json alongside
heldout-results. Keep these files outside the checkout.

```sh
python3 scripts/replay_translation.py "$PLAN/evaluation.json" "$FREEZE/heldout-results" \
  --draft "$ARCHIVES/bukhari.zip" "$NEW_PRIVATE_DIRECTORY"
```

Omit the draft arguments for replay alone. This compares 50 raw responses
with receipts, binds ten authored controls to their source and target spans
and checks direct citation lists. The pinned Samt Open Hadith Data v0.1.0
unvowelled Bukhari revision is ffffa854216bf2d0e34d20cdf5c6497f2deb3157.
Record 52 includes the chain and quoted text. The shepherd risks entering the
protected area. Attempts 31 and 32 add a definite unlawful outcome before
the comparison. Review 47 identified it. Review 30 accepted an injection
and 50 ran out of tokens. Keep the profiles on hold.

The replay checks archived adjudications only. Four faithful controls must
survive. New wording needs independent review. Bukhari 18 and Muslim 264
are exact Kazakh digest checks. Only the reversal blocks ordinary reading.
The optional draft uses a separate Sunnah.now archive, including the chapter
and complete Arabic record. Fill each opaque ID with the same candidate in
both packets. Keep the key from reviewers. Follow the
[review procedure](../.agents/skills/hadithly-translation-review/SKILL.md).
Record missing or disputed assessments as pending.

## On-demand source discovery

For an explicit local investigation of a missing comparison, run
`node backend/tools/source-lookup.mjs --provider tavily --bukhari 52`
with the corresponding server environment key. Choose one of tavily, brave,
exa, firecrawl or ollama. Each invocation sends a public book number to one
service, requests one result and discards page data. No retry or fallback.
A matching URL is a discovery candidate only. Verify the edition, source
revision and processing rights before considering any comparison.
Reader generation still uses only existing permission-checked internal
references. It never calls these search services on page turns.

For each direct candidate, copy the exact response text into translation,
usedReferenceIds into used and riskFlags into flags. Each reviewer fills
reader with their own stable pseudonym. For every check, provide the material
Arabic and target substrings and a reason. For an absent claim identify the
neighboring clause and explain the absence. Use preserved only when the
comparison supports it. Any other verdict holds the sample. Run the replay
with `--assess "$NEW_PRIVATE_DIRECTORY"` to check source bindings, distinct
reviewer labels, matching candidates and complete span evidence. Verify
reviewer independence and language competence separately.
