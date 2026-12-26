# Reader translation benchmark · December 23, 2026

**Hold all new generation routes.** No candidate met the zero-critical target. Keep publisher text and approved shared results first. No locale qualifies for activation from this run.

## What changed

On main `2ae7b490`, the [schema 3 Reader](HAD-92_PRIVATE_LAYERED_TRANSLATION.md) could translate a hadith privately. It could display a publisher explanation, but had no distinct way to translate one. The manual sheet now offers the explanation choice only for an existing nonblank original. Selecting a task checks availability. Generate is a separate action. Private drafts carry the Hadithly AI label.

The server reads the exact original `publisherDetails.explanation` from the verified Arabic pack. It checks the actual field in the target publisher pack when an index matches. A translated hadith alone cannot satisfy an explanation request. An explanation cannot consume a shared hadith overlay. The original remains available under its publisher and version. No grade, hints, normalization, unrelated narration or external search enters the explanation prompt.

The owner approved translating existing explanations. The [publisher policy](https://github.com/IslamHouse-API/multilingual-quran-hadith-islamic-content-database-api-hub/blob/2d8afef6ad3b994f2e21f06671497157b0b8cf1e/README.md#-summaries-abridgements-and-edits) permits independent adaptations and AI use. Its [preservation conditions](https://github.com/IslamHouse-API/multilingual-quran-hadith-islamic-content-database-api-hub/blob/2d8afef6ad3b994f2e21f06671497157b0b8cf1e/README.md#-islamhouse-and-hadeethenc) still govern the official work. Never overwrite it, imply endorsement or charge for the publisher text. Keep its credit, metadata and update path. This decision covers private translation of permitted source fields only. It grants no publication, offline redistribution, other provider rights or new commentary. Explicit contrary terms exclude a source. [Public rights review](OPEN_GATES.md#corpus-rights-review) stays open.

Keep `AI_ENABLE_V2_GENERATION` off for unvalidated builds. Even with it on, new schema 2 and 3 hadith requests require the exact target in `AI_V2_TRANSLATION_LOCALES`. The private `publisher-explanation-v1` profile additionally requires the exact locale in `AI_EXPLANATION_TRANSLATION_LOCALES` and its own account, source, locale, processor and expiry approval through `layeredTranslation:approveProcessing`. The receipt must cover that explanation and private display. A hadith grant cannot substitute. Revocation uses the existing processing grant operation. A different explanation digest, original, grant, task, model, prompt, provider settings, account or locale cannot reuse the job. No explanation auto-request is allowed. The legacy Reader checks existing defaults before the separate `AI_LEGACY_TRANSLATION_LOCALES` list. All three comma-separated lists default to empty. No deployment setting changed.

The opened-passage automatic lane uses a separate, default-off `AI_ENABLE_V2_BACKGROUND_GENERATION=true` gate and the normal native integrity challenge. It accepts only the explicitly enabled device preference and exact missing Arabic-direct passage/locale; no automatic explanation requests. A reviewed policy and current access/processing grants, quota, provider, spend reservation and safety checks remain necessary. The old `automatic:true` transport is a local synthetic fixture, never the shipping lane. Existing valid private results remain readable if automatic dispatch is disabled, until their ordinary rights and expiry gates close. HadeethEnc and IslamHouse-derived sources are blocked from AI processing; their publisher reading permissions are unchanged.

## Frozen comparison

The archive matches [HadeethEnc Arabic v1.8.0](../scripts/content/hadeethenc-pilot.json). The [freeze](../scripts/freeze_translation.py) binds one current Arabic row per ID, its exact text, explanation, attribution, title, reference and source revision. Six development and 30 holdout narrations are disjoint. Both fields and all locales of each narration stay together. One edition only. No cross-edition match was asserted or used. The selection covers negation, alternatives, uncertainty, names, long passages and quantities. It is a targeted sample, not a random corpus estimate. The [old replay](HAD-43_TRANSLATION_VERIFICATION.md#december-15-calibration-replay) matched all 50 receipts separately. Bukhari 52, the Kazakh reversal at Bukhari 18, the standalone restriction at Muslim 264 and authored controls remain calibration only.

The first candidate used a locale code alone. Fourteen of 24 Russian and Kazakh development outputs lacked Cyrillic. Spelling out target names and scripts reduced that to 0/24. A new worker check rejects obvious script mismatches before caching or charging allowance. It cannot tell Russian from Kazakh or validate meaning.

A is the original Gemini 2.5 Flash-Lite v2 direct prompt. For explanations only, A replaces “this hadith” with “this existing publisher explanation” because no prior explanation task existed. B uses the revised source-only prompt on the same model. C uses that prompt on Gemini 3.5 Flash-Lite with low thinking. C followed inspection of A/B, so A/C is a diagnostic rerun on the same cases. A responses were reused. No external retrieval or reference comparisons. The app retains A for hadith and uses B for gated explanations. No model upgrade shipped.

The owner replaced bilingual review with AI review plus source checks. **Zero human assessments.** Gemini 3.1 Flash-Lite saw anonymous, randomly ordered pairs and original Arabic. It assigned the worst MQM-style severity per output with source and target evidence. Missing or unmatched error spans count as pending. The reviewer could mistake a literal rendering for a doctrinal error and changed some ratings of identical A responses. Treat counts as screening signals. [WMT25 evaluation findings](https://aclanthology.org/2025.wmt-1.24/) motivate checking metrics across languages and against sources.

Each cell is **critical / major / pending / held by the worker** out of 30. Held is independent of review severity. All outputs, including holds, stayed in the denominator. The two A columns measure repeatability.

| Target and task | A vs B | B | A vs C | C |
| --- | --- | --- | --- | --- |
| ru hadith | 0/8/1/1 | 1/10/4/0 | 0/13/1/1 | 0/7/2/1 |
| ru explanation | 0/9/1/4 | 0/5/0/7 | 0/10/1/4 | 0/6/1/0 |
| kk hadith | 4/8/3/2 | 2/6/2/0 | 4/9/2/2 | 4/3/6/4 |
| kk explanation | 3/9/3/3 | 2/8/0/1 | 2/11/6/3 | 0/6/5/3 |
| es-419 hadith | 0/9/1/2 | 0/6/0/0 | 0/10/1/2 | 1/3/0/0 |
| es-419 explanation | 0/6/4/2 | 0/3/0/1 | 0/6/1/2 | 0/3/1/0 |

Direct source checks corroborated attribution changes in A (Kazakh 6093) and B (Kazakh 65390), the lost negation in B (Kazakh explanation 65740), the beverage substitution in B (Russian 66038) and the changed narrator in C (Spanish 64600). C corrected the beverage but introduced an oath. These targeted checks do not certify the remaining outputs. Keep these examples out of future fresh validation.

C also ran on all 14 non-Arabic Reader targets in development, six texts and six explanations each. Four of 168 outputs were held, one Kazakh text, one Hindi explanation and two Bengali explanations. English, Kyrgyz, Uzbek, Turkish, Indonesian, Urdu, French, Brazilian Portuguese, Swahili, Hindi and Bengali have no held-out scores. Arabic is the original.

## Provider receipts

| Workload | Calls | Input | Output | Thinking | Median / p95 ms | Estimated USD |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| A | 180 | 68,838 | 50,058 | 18 | 1,409.5 / 3,239 | 0.026997 |
| B | 180 | 75,258 | 49,156 | 198 | 1,413.5 / 3,171 | 0.027352 |
| C | 180 | 75,258 | 50,262 | 0 | 1,312 / 2,532 | 0.148312 |
| A/B reviewer | 180 | 146,942 | 32,158 | 24,944 | 1,795 / 2,692 | 0.122457 |
| A/C reviewer | 180 | 148,235 | 31,647 | 28,218 | 1,773 / 2,490 | 0.126928 |

Provider wall time excludes Reader, network to Convex and queue work. Estimates round each call up to a microdollar at [standard rates](https://ai.google.dev/gemini-api/docs/pricing) per million input/output tokens of $0.10/$0.40 for 2.5 Flash-Lite, $0.30/$2.50 for 3.5 Flash-Lite and $0.25/$1.50 for 3.1 Flash-Lite. Thinking counts as output. These are token-based estimates, not invoices. Local benchmark calls bypass app quota accounting. No live app receipt, Convex bandwidth or billed database measurement was obtained.

Development consumed $0.009123 for the first 72 A/B calls, $0.005003 for 36 revised B calls and $0.119692 for 168 C calls. A final 36-call Gemini 3.1 Pro Preview development probe used 13,815 input, 9,130 output and 44,782 thinking tokens. At $2/$12 per million it cost $0.674574, with 9,665 ms median and 16,744 ms p95. Fourteen calls exceeded the app’s $0.02 attempt reservation. One output was held. The Pro sample preserved the possibility in 3126 and both alternatives in 65494 in Russian. It did not receive held-out grading or qualify for the current spend policy.

All 1,212 requests together cost an estimated **$1.260438**, including 360 review calls. A cached private result in the duplicate-device test still had one provider dispatch, one allowance charge and one reservation across both requests and reuse. In the isolated signed entitlement rehearsal, five Free completions exhausted Free, the Pro boundary held at 100 with 98 seeded charges and two completions, and seven fixture completions totaled 3,500 simulated microdollars. Those tests used synthetic transport. Scheduled notifications made no new translation request. A previously admitted provider request can still cost money after a user cancels.

## Reproduce

Use Node 22, locked backend dependencies, Python 3.12 and a new private directory outside Git. The saved archive and response files stay private. The freeze digest must equal `7d081eaab0f328b268a5929ae8bcd397e9679520c63949e3e53e3efa772ec014`.

```sh
umask 077
python3 scripts/freeze_translation.py "$ARCHIVE" "$RUN/freeze.json"
python3 scripts/score_translation.py "$RUN"
python3 scripts/score_translation.py "$RUN/strong"
```

Scoring uses the existing receipts without network access. The columns for each arm are critical, major, minor, none, pending, held and accepted with a critical or major flag. Scores reject changed pairs. Replaying an archived run requires its original frozen file. A new paid run will generate different outputs.

For a separately authorized Development rerun, check the budget first. From `backend/`, set `CONVEX_DEPLOYMENT` to the approved Development target. Build the local TypeScript runner, then pipe the Development provider key to stdin without logging it. Run development first. The commands below perform paid calls.

```sh
node_modules/.bin/esbuild tools/translation-benchmark.ts --bundle --platform=node --packages=external --outfile=node_modules/.cache/benchmark.cjs
node_modules/.bin/convex env get GEMINI_API_KEY | node node_modules/.cache/benchmark.cjs "$RUN" dev ru kk es-419
node_modules/.bin/convex env get GEMINI_API_KEY | node node_modules/.cache/benchmark.cjs "$RUN" holdout ru kk es-419
node_modules/.bin/convex env get GEMINI_API_KEY | node tools/translation-review.mjs "$RUN" ru kk es-419
mkdir -p "$RUN/strong/holdout"
cp "$RUN/freeze.json" "$RUN/strong/"
cp "$RUN"/holdout/*.0.json "$RUN/strong/holdout/"
node_modules/.bin/convex env get GEMINI_API_KEY | BENCHMARK_MODEL=gemini-3.5-flash-lite node node_modules/.cache/benchmark.cjs "$RUN/strong" holdout ru kk es-419
node_modules/.bin/convex env get GEMINI_API_KEY | node tools/translation-review.mjs "$RUN/strong" ru kk es-419
```

Use the same stronger-model command with `dev` and the frozen targets for the expansion. For the development-only Pro probe, use a separate directory containing the same freeze and `BENCHMARK_MODEL=gemini-3.1-pro-preview`. The original exploratory B prompt used the locale code in place of the named-language instruction. Only the revised prompt is in the runner. Never resubmit an unknown receipt as a free retry.
