# HAD-70 · Private search in Muwatta Malik

Reviewed 2026-12-24. The [Samt extraction report](https://github.com/samt-qa/open-hadith-data/blob/ffffa854216bf2d0e34d20cdf5c6497f2deb3157/reports/malik-AB-report.md)
identifies the Yahya recension, Muhammad Fu'ad Abd al-Baqi edition, Shamela
1699. Use the 1,903 records in the [verified v0.1.0 export](../../HAD-61_SAMT_PREPARATION.md#source-and-rights).

## Embedding inputs

The [Samt data license](https://github.com/samt-qa/open-hadith-data/blob/ffffa854216bf2d0e34d20cdf5c6497f2deb3157/LICENSE-DATA.md)
describes classical isnad and matn as public domain. It licenses Samt's
structure, collation, corrections and documentation under CC BY 4.0.
The following selection applies those terms to private search.

- Embed the unvocalized Arabic `text` or its separate normalized `text_plain`
  from the [verified adapter](../../../scripts/content/ingest_samt.py).
  Preserve the original. The [release](https://github.com/samt-qa/open-hadith-data/releases/tag/v0.1.0)
  splits Malik's `isnad` and `matn` heuristically. Confidence measures the
  split, and the latter field can include the compiler's closing remarks.
- Exclude modern vocalization, numbering, notes, commentary and grades.
  Keep `id`, `number`, `numbers`, `refs` and `loc` in the private receipt.
  Keep the [Shamela and Turath source files](https://github.com/samt-qa/open-hadith-data/blob/ffffa854216bf2d0e34d20cdf5c6497f2deb3157/PROVENANCE.md)
  out of inference. Store only vectors and opaque IDs in Vectorize.
  Resolve hits against the authorized edition. Public display and downloads
  remain separate [rights decisions](../../OPEN_GATES.md#corpus-rights-review).

Suggested [credit and change notice](https://creativecommons.org/licenses/by/4.0/legalcode.en#s3)

> [open-hadith-data](https://github.com/samt-qa/open-hadith-data) by samt-qa,
> © 2026 samt-qa. Samt contributions under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
> Hadithly selected Arabic narrations from v0.1.0 and generated search embeddings.

## Cloudflare budget

[Workers AI pricing](https://developers.cloudflare.com/workers-ai/platform/pricing/)
lists 1,075 neurons per million input tokens for [BGE-M3](https://developers.cloudflare.com/workers-ai/models/bge-m3/),
about $0.012. Count passages and queries. Both plans include 10,000 neurons
daily, resetting at midnight UTC. Free stops at the limit. Paid charges
$0.011 per 1,000 additional neurons.

| [Vectorize meter](https://developers.cloudflare.com/vectorize/platform/pricing/) | Free | Paid included | Paid overage |
| --- | ---: | ---: | ---: |
| Stored dimensions | 5 million | 10 million | $0.05 per 100 million |
| Queried dimensions per month | 30 million | 50 million | $0.01 per million |

At one [1,024-dimensional vector](https://huggingface.co/BAAI/bge-m3) per
record, storage is **1,948,672 dimensions**. For a fixed index with `Q > 0`
monthly queries, budget `(1,903 + Q) × 1,024` queried dimensions. An idle index
incurs zero queried dimensions. With no other usage this allows **27,393**
queries per month on Free. These estimates exclude additional chunks, other
indexes and retries. Remaining account quota was outside this review.

## Owner-only expansion decision

This follow-up keeps #259's BGE-M3 1,024d, one-result threshold (cosine
≥0.505, top-two gap ≥0.035), exact-match priority and submitted-only online
request. It operates on 1,903 eligible Samt passages, for 1,945 total active
passage vectors with the original Nawawi trial. The Samt release grant and
registered index in the owner-local environment are tied to Arabic manifest
`653769abcf01d4717904256a1c1c19ee291a427b44df10dde89e807cb66100a9`.
The fixture contains no printed numbers, so the global ordinal identifies the
signed shard and row internally; the result must never invent a printed
reference. A canonical ID, actual volume/row and source remain the authority.
The verified local grant is not external redistribution or public approval.

The expanded objective asks for an available meaning-search option across all
15 UI languages, with conservative abstention and actual measured quality. The
earlier #259 evaluation criteria (60% recall, 80% precision, 50% coverage)
remain the historical comparator; this Samt pilot does not meet recall or
coverage at that bar. It is an owner-only low-coverage experiment, not a
release qualification or evidence of broad accuracy across languages.

A fresh-context author selected eight unnumbered positive targets and four
absent intents from the source before seeing scores, then localized the same
12 intents into 15 locales. The [frozen synthetic queries](../../../testdata/samt-malik-blind-v1.tsv)
digest is `5b6a2e1999dd2f6b9f9bd47ebf446d3f3e488d4236b326a44add9f4fe8f0d8e2`.
Their [rankings](samt-malik-rankings.tsv) use actual bundle ordinals, not
printed numbers; no source text or private user queries are included. Arabic
FTS matched zero of these selected positives at top five. This is a synthetic
AI-authored evaluation with no independent linguistic or religious review and
only eight shared positive intents across locales. It cannot establish a
population precision or false-positive rate.

| Locale | Correct / positives | Correct / shown | Coverage | False hard-negative hits | p95 worker ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| English | 3/8 | 3/3 | 3/12 | 0/4 | 1210 |
| Arabic | 4/8 | 4/4 | 4/12 | 0/4 | 1511 |
| Russian | 3/8 | 3/3 | 3/12 | 0/4 | 1295 |
| Kazakh | 3/8 | 3/3 | 3/12 | 0/4 | 961 |
| Kyrgyz | 1/8 | 1/1 | 1/12 | 0/4 | 1344 |
| Uzbek | 2/8 | 2/2 | 2/12 | 0/4 | 1587 |
| Turkish | 3/8 | 3/3 | 3/12 | 0/4 | 1022 |
| Indonesian | 3/8 | 3/3 | 3/12 | 0/4 | 948 |
| Urdu | 3/8 | 3/3 | 3/12 | 0/4 | 2140 |
| French | 3/8 | 3/3 | 3/12 | 0/4 | 1370 |
| Spanish | 3/8 | 3/3 | 3/12 | 0/4 | 1025 |
| Portuguese | 4/8 | 4/4 | 4/12 | 0/4 | 1232 |
| Swahili | 2/8 | 2/2 | 2/12 | 0/4 | 2952 |
| Hindi | 3/8 | 3/3 | 3/12 | 0/4 | 1213 |
| Bengali | 2/8 | 2/2 | 2/12 | 0/4 | 1072 |

Total: 42/120 positives retrieved, all 42 shown correct, and zero shown among
60 hard negatives. Coverage was 42/180; Samt abstained in 138/180 cases,
including 78 positive ones. Reuse these queries only as regressions, not as a
new holdout. The separate [live controls](samt-malik-live-controls.tsv) select
one previously successful positive per language plus all four negatives per
language: 75/75 expected outcomes, 15 exact canonical IDs and 60 abstentions.
The replay checked each returned digest, the canonical shard location, and
`Cache-Control: no-store`. Round-trip p50 775 ms, p95 1,022 ms, max 1,269 ms;
these timings do not cover device page rendering. This selected positive
subset validates routing, not independent retrieval accuracy.

### Original Nawawi index

The [new 168 synthetic queries](../../../testdata/nawawi-language-expansion-v1.tsv)
and [rankings](nawawi-language-rankings.tsv) cover twelve additional locale
checks of ten positive and four absent intents each. The original English,
Russian and Spanish results are preserved in [#259](README.md). The new sample
is separately authored using the same intents across locales; it is not a
replacement for the original Arabic and Kazakh failed holdout.

| Locale | Correct / positives | Correct / shown | False hard-negative hits | p95 worker ms |
| --- | ---: | ---: | ---: | ---: |
| Arabic | 6/10 | 6/7 | 1/4 | 1410 |
| Kazakh | 7/10 | 7/7 | 0/4 | 1672 |
| Kyrgyz | 5/10 | 5/6 | 0/4 | 1316 |
| Uzbek | 5/10 | 5/6 | 1/4 | 1243 |
| Turkish | 6/10 | 6/7 | 1/4 | 1641 |
| Indonesian | 6/10 | 6/7 | 1/4 | 976 |
| Urdu | 6/10 | 6/8 | 2/4 | 964 |
| French | 5/10 | 5/7 | 1/4 | 1839 |
| Portuguese | 6/10 | 6/6 | 0/4 | 1159 |
| Swahili | 5/10 | 5/5 | 0/4 | 1271 |
| Hindi | 6/10 | 6/7 | 1/4 | 2126 |
| Bengali | 6/10 | 6/7 | 1/4 | 1715 |

Retain separate locale admission per manifest: the narrower Nawawi gate
retains existing English/Russian/Spanish and admits additional Turkish,
Indonesian, Hindi and Bengali from this sample (60% recall, 85.7% precision and
50% displayed coverage). Arabic and Kazakh have inconsistent results across
the old and new independent evaluations, and remain unavailable on Nawawi.
Other locales do not meet the original comparable thresholds. The expansion
does not silently enable those locales on Nawawi. Samt has its separate,
explicit owner-only low-coverage choice above.

### Observed quota, storage and updating

The original run's 51 successful mutation receipts covered exactly all 1,903
rows (no gaps). Cloudflare readback at 16:30:33 UTC and 16:30:35 UTC on Dec 24
confirmed 1,903 visible Samt vectors. The 16:34:28 UTC account-wide GraphQL
readback reported 1,045,590 daily input tokens, 1,114.661148 daily neurons, and
487,424 queried dimensions so far this month. Analytics are delayed and shared.
The prior plan/billing endpoint could not be verified. No paid-plan change
was requested or made by this work.

Including the existing 42 BGE-M3 Nawawi vectors and 42 256d trial vectors,
observed index counts imply 2,002,432 stored dimensions. Projected query use
with the shared cap of 250/day and one new insertion of both BGE-M3 indexes
is 9,927,680 dimensions per 31-day month before other traffic or writes. Those
are free allowance comparisons, not bills. Before replacing an immutable
revision, check actual account counters and the exact grant; the two active BGE
editions duplicated during a revision plus the old trial would use 3,994,112
stored dimensions before any other account use. Do not build duplicate indexes
if shared headroom is insufficient. Bind a new index only after its expected
count and exact identities pass; withdraw stale authorization immediately and
retire old private vectors separately. Do not expand to another corpus solely
because storage arithmetic fits. The operator-only [indexer](../../../backend/tools/semantic/index.mjs)
does not independently verify subscription or available account quota. Rerunning
it starts at offset zero, which can resend all input and upsert all vectors
even when an ID exists. Check the actual account's plan and quota, index
visibility, and retained mutation receipts before any explicitly authorized
rerun; the present verified index is not a reason to resend it. Preserve
offline search unchanged, require fresh access at output and open, and keep
query text out of application storage, cache, telemetry and logs. See
source-specific licensing above and [#259's operation boundary](README.md#rights-and-operation).

Native build, UI and exact-head integration receipts remain separate from
these pre-existing ranking and live API controls.
