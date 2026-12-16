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
are not copied into the output. A missing Arabic body withholds
that record from every pack. A missing translation leaves a gap in its pack.

Only explicitly attributed Arabic grades enter the Arabic candidate, with
their original wording and no inferred classification. English grades stay in
the evidence. Each translation uses its own URN and only shares a canonical ID
with the Arabic entry from the same response record. Review the per-language
alignment candidates before any use. Translated headings stay in evidence
because the current release verifier accepts only the pinned Sunnah.now
Bukhari edition for translated outlines.

All outputs are local candidates with unverified license descriptors. Nothing
here contacts the service, grants access, modifies existing content, or
publishes a pack. Synthetic test records do not count toward coverage.
