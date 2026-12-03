# Hadithly content

Hadithly identifies provider content and reports authenticity without turning a collection claim into a hadith grade.

## Language

**Canonical hadith identity**:
A stable Hadithly-assigned identity for one registered record in v2. The existing Sunnah.now reader uses its original provider, collection slug, and provider hadith ID contract. Its public links and private references keep that identity.
_Avoid_: Internal ID, database ID

**Edition reference**:
A publisher record address qualified by source, edition, collection, and raw identifier. Source revision and snapshot digest identify the exact bytes used for ingestion. A citation is evidence for a possible relationship and remains separate from the canonical identity register.

**Authenticity claim**:
A sourced statement about either one hadith or a whole collection. The claim includes its scope and verification method.
_Avoid_: Authenticity metadata, confidence

**Hadith grade**:
A normalized grade that a named source assigns to one hadith.
_Avoid_: Collection grade

**Collection scope**:
A documented authenticity classification that applies to a collection. It does not assign a grade to each hadith.
_Avoid_: Hadith grade, inferred grade

**License record**:
The known reuse terms for a content source, including an explicit unverified state when permission has not been established.
_Avoid_: Assumed permission

**Daily selection**:
The eligible hadith persisted for one local date and one IANA timezone.
_Avoid_: Daily hash, UTC pick

**Reading position**:
A private, versioned location in one collection. It combines a disposable page hint with a semantic hadith anchor so the reader can recover after content or layout changes.
_Avoid_: Reading progress, page number

**Semantic hadith anchor**:
A provider, collection slug, and provider hadith ID plus an offset normalized within that hadith. It remains meaningful when page boundaries change.
_Avoid_: Database row ID, scroll position

**Raw page hint**:
A stable page key, one-based display page index, and logical scroll offset that may be reused only when the content and layout signatures still match.
_Avoid_: Authoritative position

**Saved item**:
A private record for one canonical hadith that independently records bookmark, favorite, and note facets. A Saved item appears once even when it has more than one facet.
_Avoid_: Bookmark row, favorite row, note row

**Saved folder**:
A private user-named grouping that an existing Saved item may join at most once. Deleting a folder removes membership, never the Saved item.
_Avoid_: Collection, shared folder

**Saved-removal confirmation**:
A device-local safety preference that asks before removing a bookmark, favorite, or note. It never changes another device's safety behavior.
_Avoid_: Synced reader preference, undo

**Evidence submission**:
A private proposed translation tied to one hadith and language, with one to three evidence items. Receiving evidence does not mean its claim has been checked or published.
_Avoid_: Approved translation, AI verdict

**Evidence item**:
One submitted HTTPS source link or supported file. A file is identified by its private storage record, not a public download URL.
_Avoid_: Citation, license grant

**Quarantine**:
The state of a stored file before malware scanning and extraction. A quarantined file cannot be sent to AI or served publicly.
_Avoid_: Clean evidence, published source

**Provenance**:
The verified connection between a source artifact, its exact text, a canonical hadith, and a language. A familiar website or confident AI answer is insufficient.
_Avoid_: An uploaded file alone

**License assessment**:
A recorded decision about specific permitted uses of a source. Ability to access a source does not establish reuse rights.
_Avoid_: Accessible URL, assumed permission

**Access permission**:
Permission to obtain a source. It does not establish permission to translate,
republish, or disclose the source to an AI service.

**Reuse permission**:
Affirmative rights to adapt, display, or distribute a source under stated terms.

**Review pass**:
An independent assessment of translation meaning and cited evidence. It cannot
grant rights or decide publication.

**Publication revision**:
The retained source facts and decision associated with a published translation.
Contributor scores and reputation are outside the product.

**Source policy**:
A cached assessment of a source's permitted uses, tied to its terms and review date. Unknown sources remain unresolved until permission is established.

**New global generation**:
An AI translation successfully published for one canonical hadith, source revision,
exact locale, model, and translation policy. Reading an existing result is not a
new generation.
_Avoid_: Translation request, provider attempt

**Usage event**:
An immutable success fact for one new global generation. A separate private charge
links that fact to the initiating account until privacy erasure.
_Avoid_: Monthly counter, billable request

**Translation allowance**:
The number of new generations an account can request within a rolling seven-day
window, after its successful charges and active reservations.
_Avoid_: Monthly quota, remaining cached translations

**Generation reservation**:
One pending new generation holding a prospective allowance slot for its initiating
account. Failure or expiry releases the slot without creating usage.
_Avoid_: Successful charge, purchased credit

## Product boundaries

- Keep core corpus reading and downloads free and available signed out where
  source terms permit that audience. Optional subscriptions cover additional
  features. Accounts add private sync and account-specific services.
  Reading time, optional goals, and personal streaks
  are private. Exclude rankings, contributor scores, and public Saved items.
- Convex is the mobile API and control plane. Verify Clerk credentials before
  resolving identity. Broker provider calls and secrets in Convex. Clients may
  fetch immutable licensed bytes through a Convex-authorized artifact manifest.
- Prefer permitted, attributed published translations. Label AI text and ground
  it in permitted source material. Authenticity claims keep the actual source
  and scope. Daily Hadith uses documented collection-level sahih scope or a
  source-verified sahih or hasan grade, with a persisted local-date selection.
- Keep language choice explicit. Store BCP 47 locales. Interface fallback is
  exact, base, then English. Label a reading-language fallback. Arabic and
  translation visibility are independent, with at least one layer visible.
  Use a semantic anchor when a reading position's layout or content changes.
- Preserve canonical provider identity across links, Saved, and offline packs.
  The public route is `https://hadithly.app/hadith/{collectionSlug}/{providerHadithId}`.
  Serve publisher bytes only within their recorded terms and authorized audience.
  Use the [corpus development policy](docs/evidence/HAD-57/README.md#development-and-release)
  for real-source integration and acceptance on all three targets. Verify
  artifact schema and checksums before atomic activation and retain a working rollback.
- New AI generation takes an explicit user action. Cached or approved text
  consumes no new-generation allowance. Keep upgrade paths explicit and core
  reading available. Read the backend and storefront configuration for current
  allowances, prices, ownership, and entitlement state.
- Keep user evidence private until it passes policy. Deterministic controls own
  file safety, provenance, rights, and thresholds. Automated review handles
  routine submissions, reports and rechecks. Leave operator intervention for
  exceptional correction, appeal, or takedown. Preserve the exact thresholds
  in [evidence policy](backend/convex/lib/evidenceReviewPolicy.ts).
- Keep clients at behavioral parity using native conventions. See the
  [architecture map](docs/ARCHITECTURE.md) for current implementation ownership.
