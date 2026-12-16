# Sunnah.com API vs official SQL export

Run the audit locally with a complete capture directory and the directly
publisher-supplied 2026-06-19 HadithTable.sql.gz. Pass additional complete
capture directories as further arguments. Do not add publisher content or
capture receipts to Git.

```sh
umask 077
python3 -B scripts/content/compare_sunnah_com_sql.py \
  "$PINNED_GZIP" "$API_CAPTURE_DIR" > private-parity.json
python3 -B -m unittest discover -s scripts/content -p test_compare_sunnah_com_sql.py
```

The program does not execute SQL, call an API, or print corpus text, grades or
grader names. It verifies the pinned gzip digest, validates the named table
column order and complete INSERT batches, and checks each assembled API
snapshot against the capture receipt SHA-256. Reports contain immutable input
hashes, counts and bounded missing/extra public URNs. Exit 0 means the audit
completed, not that the two editions matched; exit 2 means invalid input.

Records are joined only on language and publisher URN within an exact
collection. Body and chapter title have strict raw and conservative HTML
rendered-text comparisons (entity decoding, element spacing and whitespace,
without stripping diacritics or punctuation). Printed and chapter numbers keep
their strings. SQL's decimal chapter ID and the API's numeric ID are compared
numerically. The SQL table does not include the API's localized book catalogue.
Physical SQL insertion order and API capture sequence are reported separately;
a mismatch does not select a canonical reading order.

The SQL stores at most one grade label per language and no taxonomy of
graders. The comparison preserves API label order and the distinction between
null, empty and named API graders. It can compare the first label and compare
the complete API label sequence to the SQL singleton, but a matching label
does not establish equal grade authority. If API has a named grader, that
assertion cannot be recovered from this SQL table. Neither source is modified.

The report inventories every archive collection by published book number and
locale. It also inventories captured API records by book and locale, with
counts for nonblank bodies, chapter information, grade labels and named
grader assertions. Book coverage is not a count of unique hadith across
editions, a claim of licensing, or a statement that a locale is enabled in
the app. Uncaptured archive collections are inventory only, not API parity.

The published API splits Nawawi 40 and Qudsi 40 into its own collection IDs.
In the pinned archive only, these correspond to `forty` books 1 and 2. The
audit permits each scope only if the Arabic and English language+URN keysets
are completely equal and API book numbers agree. It does not use matching
texts or printed numbers to authorize the scope, does not include book 3, and
does not create app-level aliases. If the scope proof fails, the audit
reports the candidate as unconfirmed and leaves the editions unmapped.
