# Sunnah.com v1 private import

Use a saved response capture, not a database dump, Sunnah.now export, or HTTP
trace with request headers. See the [v1 response schema](https://github.com/sunnah-com/api/blob/master/spec.v1.yml),
[serializer](https://github.com/sunnah-com/api/blob/master/models.py) and
[pagination](https://github.com/sunnah-com/api/blob/master/main.py).

Prepare one JSON object per collection outside Git:

- `collection`: the provider slug, e.g. `bukhari` or `muslim`.
- `books`: the ordered book objects from the collection's books endpoint,
  concatenating the pages' `data` arrays. Include the localized names.
- `pages`: an array of the unmodified JSON responses from
  `/v1/collections/{collection}/books/{bookNumber}/hadiths`, grouped in that
  same book order, starting each book at page 1. Include empty book responses.
  Do not combine requests with different language filters or revisions.

Pin the exact capture bytes at acquisition. Supply that recorded hash when
replaying. Use a new private output directory for every run.

```sh
python3.12 -B scripts/content/ingest_sunnah_com.py "$CAPTURE" "$OUTPUT" \
  --sha256 "$CAPTURE_SHA256" --name 'Sahih al-Bukhari' --min-app-version 1.0.0
python3.12 -B -m unittest discover -s scripts/content -p 'test_ingest_sunnah_com.py'
```

The importer verifies each supplied book's page chain, row counts and identity.
It checks that known English URNs increase within each book, as the API
orders the response by English URN. It does not infer order from Arabic URNs.
The receipt records `catalogCompleteness: unverified`: a flattened catalogue
cannot prove that it contains every published book. Compare it with the
collection listing, including `bookCountDifferences`.
The API describes books, not a separate volume tier. The schema's single
edition container uses the supplied collection name. The original book labels,
printed ordinals, localized chapter numbers and titles, URNs, raw grades and
body hashes remain in `mapping-candidates.json`. Unrecognized capture fields
are not copied into the output. Chapters with titles beyond schema bounds or
noncontiguous source runs stay in evidence but are not added to the candidate
outline. Their passages still appear in the book in original order. The receipt
counts omitted chapters and passage memberships. This capture does not query
the separate chapter catalogue, so it cannot establish outline completeness.

Packs contain reader text, not publisher HTML. Paragraphs and line breaks
remain separate, entities are decoded, and link labels stay in the text.
The evidence carries the original body hash, the resulting text hash, and
reference labels and targets (unsupported targets are hashed only). The
original HTML and localized headings remain in the pinned capture. An
unrecognized or malformed HTML fragment stops the import.

A missing Arabic body withholds
that record from every pack. A missing translation leaves a gap in its pack.

Only explicitly attributed Arabic grades enter the Arabic candidate, with
their original wording and no inferred classification. English grades and
grade labels without a named grader stay in evidence. Receipt counts distinguish
null, blank, missing, and named grader fields. The receipt also counts named
assertions per locale and the passages where they fit the schema. Oversized
grade labels or authorities stay verbatim in evidence only. If a passage
exceeds the schema's assertion count, do not choose which named grades to
silently keep.

English grade evidence does not enter the Arabic passage layer by default.
For an explicit private review candidate, pass
`--include-same-record-english-grades`. This uses bounded named English
assertions only when the exact same official response row has valid Arabic and
English identities and readable text, and its Arabic side has no grade label.
Labels and graders are copied as written and not classified. The receipt counts
these candidate passages separately and evidence records the assertion source
locale and English URN. It does not join across source editions, replace an
Arabic label, or change Daily selection rules. Each translation uses its own URN and only shares a canonical ID
with the Arabic entry from the same response record. Review the per-language
alignment candidates before any use. Translated headings stay in evidence
because the current release verifier accepts only the pinned Sunnah.now
Bukhari edition for translated outlines.

All outputs are local candidates with unverified license descriptors. Nothing
here contacts the service, grants access, modifies existing content, or
publishes a pack. Synthetic test records do not count toward coverage.

## Acquire a private capture

Run only with authorized API access and a budget that fits the provider's key
quota. Set `SUNNAH_COM_API_KEY` in the environment via your approved secret
store. Do not paste the key into the command or copy it into a capture.
Start with Bukhari and Muslim:

```sh
python3.12 -B scripts/content/capture_sunnah_com.py "$PRIVATE_NEW_OUTPUT" \
  --collection bukhari --collection muslim --max-pages 400 --max-records 22000
```

The request budget counts both catalogue and hadith pages across both
collections; the record budget counts hadith rows. Raw responses are capped
at 8 MiB each and 128 MiB total by default (`--max-bytes`, at most 256 MiB).
Those are ceilings, not a claim about current corpus size. Requests begin at least one second apart.
The helper contacts only the official HTTPS host. It does not follow redirects,
use proxy settings, retry, or leave an incomplete capture on a handled failure.
Use `capture-receipt.json` for each collection's input hash. It records the
fixed request URLs and SHA-256 of the raw responses, without storing headers or
unknown fields. The separate catalogue file retains the validated pagination.
That proves which book listing was captured, not that the provider serves every
published book or that the capture is eligible for release.

## Recover a missing book catalogue or diagnose pagination

Use the normal book endpoint first. A book-catalogue response with zero rows
does not establish that the publisher has no hadiths for the collection. The
[official server](https://github.com/sunnah-com/api/blob/master/main.py) filters
the published catalogue and the hadith table separately. The publisher's
[Muwatta Malik page](https://sunnah.com/malik/36) uses `malik`. The server does
not define a Muwatta alias.

If access and the rate budget allow, this command checks the filtered hadith
table instead of guessing a slug:

```sh
python3.12 -B scripts/content/capture_sunnah_com.py "$PRIVATE_NEW_OUTPUT" \
  --collection malik --collection-scan --max-pages 40 --max-records 3000
```

This path requires one explicit collection and a complete page chain. It uses
publisher book identifiers in sequence, without inventing book names or claiming
a catalogue from the book endpoint. Interleaved books and out-of-order known
English URNs are rejected instead of rearranged. The receipt marks these books
`passage-groups` and catalogue completeness remains unverified. An empty scan
is not a pack and is not proof of website-wide coverage.

For a failed Tirmidhi run, the error reports which endpoint and page violated
pagination, without logging the response or credentials. If authorized, a
separate run with `--page-size 25` can distinguish a smaller response from
the original failure. Keep explicit request and record ceilings; the helper
does not automatically switch endpoints or retry.

### Observed fallback outcomes

The publisher's Malik collection scan returned HTTP 403, and the pinned SQL
archive inventory has no Malik collection. Do not retry it or substitute
another collection or edition. Keep the existing reviewed Fawaz/Samt Malik
variants separate as available on the local backend.

The bounded Tirmidhi API recovery stopped on invalid pagination for book 25,
page 2. It produced no complete receipt. The pinned official 2026-06-19 SQL
export can be staged as a **different private edition**:

```sh
python3.12 -B scripts/content/ingest_sunnah_com_sql.py "$PINNED_GZIP" "$PRIVATE_NEW_OUTPUT" \
  --min-app-version 0.1.1
```

The adapter parses, but does not execute, SQL. It preserves physical INSERT
order only after verifying contiguous book groups and strict agreement within
each book among the publisher's `ourHadithNumber`, Arabic URN, and English URN.
The numbered book boundaries come from SQL and have no invented titles.
The archive renderer preserves visible Quran spans and text around surplus or
omitted paragraph ends and an unclosed trailing bold wrapper. This narrowly
scoped compatibility path does not relax API HTML validation or discard
source fragment hashes. The archive holds grade labels, not named graders;
labels are evidence only.
The snapshot is pinned, reading IDs are namespaced `sunnah-com-sql`, and
`apiParity` remains `unverified`. The archive candidate must not be mixed
with, passed off as, or promoted over the live API edition.
