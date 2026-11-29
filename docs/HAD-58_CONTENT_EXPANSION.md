# HAD-58 HadeethEnc expansion

This is the development vertical slice following the [three-entry pilot](HAD-45_CONTENT_PILOT.md). It uses the existing Reader, Saved links, and offline installer with publisher data in a private local artifact directory. The backend and clients enable it only in their local development setup. [Linear issue](https://linear.app/hadithly/issue/HAD-58)

## Editions and permitted use

| Edition | Publisher release | Exact accepted entries |
| --- | --- | ---: |
| Arabic | v1.8.0 | 3,581 |
| English | v1.25.0 | 2,326 |
| Russian | v2.25.0 | 2,222 |
| Japanese (expansion trial) | v1.8.0 | 179 |
| Urdu (expansion trial) | v1.36.0 | 2,091 |
| Chinese (expansion trial) | v1.16.0 | 680 |

The core import has 2,221 entries with all three editions. The archive hash,
original Arabic wording, and Arabic revision must agree before a translation
joins the shared original. Unavailable translations stay sparse. A rejected
edition is recorded with its reason in the validation report. Ingestion
round-trips the publisher's fields, including explanation, grade, attribution,
revision, and taxonomy. The publisher supplies the attribution in these exports.
The Reader displays HadeethEnc.com and the selected edition's version. The
collection keeps the three pilot positions and UUIDs and appends the other
source IDs. It is the curated HadeethEnc encyclopedia.

The scope is free attributed native display and offline redistribution of the
exact pinned, unchanged editions. Cite the publisher and retain the edition
version and source metadata. Preserve the full text of every displayed excerpt
or passage and label a curated selection accurately. Send corrections upstream
and ingest a verified new publisher edition. Review publisher updates and
advertising conditions before releasing a catalog. Public web, paid digital
access and broader reuse remain separate release decisions. [Publisher download terms](https://hadeethenc.com/en/home) · [Pinned developer policy](https://github.com/IslamHouse-API/multilingual-quran-hadith-islamic-content-database-api-hub/blob/2d8afef6ad3b994f2e21f06671497157b0b8cf1e/README.md) · [Rights decision](https://linear.app/hadithly/issue/HAD-21)

## Reproduce the local catalog

From the worktree root, set `raw` to the archived SQLite ZIP directory,
`out` to a private scratch directory, and `local_convex` to the isolated
anonymous development project described in [HAD-45](HAD-45_CONTENT_PILOT.md).
The [core pins](../scripts/content/hadeethenc-pilot.json) and
[trial pins](../scripts/content/hadeethenc-expansion.json) record the archive
receipts. The local Convex selection must use a loopback URL and no auth or
scheduled jobs. Keep the raw exports and generated artifacts out of Git.

```sh
python3 -B scripts/content/ingest.py "$raw" "$out" --expanded --sequence 2
python3 -B scripts/content/seed-references.py \
  "$local_convex" "$out/references.json" "$out/saved-references.json"
python3 -B scripts/content/ingest.py "$raw" "$out" --expanded --sequence 2 \
  --saved-references "$out/saved-references.json"
cp "$out/manifest.json" "$out/core.json"
python3 -B scripts/content/ingest.py "$raw" "$out" --expanded --sequence 3 \
  --saved-references "$out/saved-references.json" --locale ja --locale ur --locale zh
cp "$out/manifest.json" "$out/extra.json"
python3 -B scripts/content/serve.py "$out"
```

Set `HADITHLY_DEVELOPMENT_CONTENT` on that isolated Convex deployment to the
selected manifest. Stream the immutable objects from the loopback server.
Convex supplies the authorization and index receipt from configuration. It
does zero per-passage lookups for the indexed catalog. Both apps verify the
index, compare existing canonical identities, and pin the chosen snapshot
while reading. The origin sends a gzip index and chunks and an
identity-encoded, range-capable installable pack. Installed reads verify one
JSON passage by byte offset. Installation verifies the whole file and every
range before activation. Automatic reading downloads use a separate
64-chunk evictable cache. The registry keeps a recovery copy of its pointers.

Immutable chunks can be reused across generation changes when the passage is
unchanged. To correct or expand the catalog, pin new source bytes and version,
review the validation report and stable identities, generate a new
manifest, and verify it before switching the pointer. Keep the preceding
manifest and immutable files available during validation. Roll back by
reselecting a verified preceding manifest or by using the previously verified
installed pack when the active file fails verification. Set the local manifest
to `withdrawn` to simulate confirmed withdrawal. A disconnected device uses
its last verified grant. A time-bound policy for disconnected devices is a
release decision.

## Measurements and release steps

| Core catalog | Local measurement |
| --- | ---: |
| Convex manifest body | 1,313 bytes |
| Expanded six-edition manifest body | 1,463 bytes |
| Expanded manifest cold Convex reads | 0 rows, 0 I/O bytes |
| Core index, decoded / gzip | 1,219,499 / 523,325 bytes |
| Core JSON pack, identity transport | 44,221,112 bytes |
| Six-edition JSON pack, identity transport | 57,182,763 bytes |
| Combined passage, mean gzip | 3,901 bytes |
| Arabic-only / English-only / Russian-only payload means | 2,446 / 1,391 / 1,917 bytes |

The [benchmark](../scripts/content/benchmark.py) compares three fresh
processes per format with the same 3,581 passages. Cold includes opening and
initial parsing. Warm is the mean of the next 100 passages. Peak RSS is for
the Python process on the Mac.

| Format | Median first read | Warm mean | Peak RSS |
| --- | ---: | ---: | ---: |
| Whole-file JSON | 154 ms | <0.001 ms | 220 MB |
| Indexed SQLite | 0.40 ms | 0.054 ms | 27 MB |
| Indexed JSON with range digest | 6.50 ms | 0.070 ms | 33 MB |

The core catalog passed the iOS 27 iPhone 18 Pro and Android 16 emulator
Reader and Settings journeys. Both rendered the English and Russian publisher
editions and installed the 44 MB core pack. Both updated to the 57 MB
six-edition pack, reopened a late entry with the origin offline and the
reading cache held aside, and used the previous pack with an unreadable
primary registry and the active pack unavailable. The local control plane
returned a null manifest on confirmed withdrawal.

The Android install test took 5.4 seconds for the core pack and 5.5 seconds
for the update. The iOS test took 25.4 and 36.2 seconds respectively. These
times include automation and Settings navigation. Matching iOS test steps
from Library tap to the first Arabic visibility check were 1.6 seconds from
the local origin and 2.3 seconds from the installed pack. The Android
Reader and language-switch test took 3.4 seconds in the core suite and
4.4 seconds in a later installed-pack run. These single-run timings include
test polling and use the simulator or emulator. They do not show a native
speedup. The installed Reader process reached roughly 608 MiB RSS on iOS
and 436 MiB on Android in half-second samples. This includes the app and
runtime. The format benchmark above isolates the passage lookup.

Indexed JSON keeps the current installer and avoids a second storage engine.
SQLite remains a candidate for search in [HAD-64](https://linear.app/hadithly/issue/HAD-64).
Combined chunks share Arabic and let a passage switch language after one
fetch. A locale-sharded layout may save bytes for Arabic-only or warm
translation reads, with additional requests and version boundaries. The
measurement above uses the local corpus and excludes CDN latency and charges.

Retain [HAD-16](https://linear.app/hadithly/issue/HAD-16) for bounded Continue
ownership, exact grants, and account transitions. [HAD-17](https://linear.app/hadithly/issue/HAD-17)
uses its own approved Bukhari edition. The development origin can be an
explicit HTTPS origin on the isolated Convex backend. Before a hosted test,
[HAD-63](https://linear.app/hadithly/issue/HAD-63) must approve the development
hostname and caps, keep deployment-local Saved IDs out of the public
artifact set, and verify HTTPS, cache and withdrawal behavior. Owner approval
still gates production.
