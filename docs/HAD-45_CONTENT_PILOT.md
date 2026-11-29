# HAD-45 curated content pilot

The development catalog adds a free HadeethEnc collection with entries #1751, #4303, and #4560 in Arabic, English, and Russian. The source exports and generated text live outside Git. The pilot uses a local Convex deployment and a loopback static origin. [HAD-45](https://linear.app/hadithly/issue/HAD-45) · [HAD-41 source audit](evidence/HAD-41/README.md)

## Identity, source and rights

The [identity register](../backend/convex/lib/developmentContentIdentities.json) assigns each entry a stable UUID. The curated collection's route number is a compatibility address for the existing Reader. Each edition reference independently records a publisher, edition, collection, original identifier, publisher release, entry URL, and source archive checksum. The pilot creates no equivalence links to Sunnah.now or other editions. For example, the distinct numbers cited in #1751 remain in the Arabic publisher reference.

The importer verifies the pinned archive bytes and queries SQLite read-only. It requires one current original, validates IDs and confirms exact Arabic and revision equality before sharing the original between locales. It reconstructs the publisher row from the emitted fields and checks exact equality. The artifacts preserve title, explanation, benefits, wording, attribution, the Arabic record's bibliographic reference, grade wording and scope, category membership, and raw revision fields. Each edition carries the free display and offline grant and links to the terms. The audited SQLite exports give publisher credit and provide no named translator field. The Reader shows the publisher and translation version.

Multiple edition records can occupy one locale in the wire format. Their order identifies the first edition the current Reader presents. An absent locale has no translation. The development import requires the three pinned editions for every selected entry. Structural or alignment failures produce a quarantine reason in `validation.json` and stop that build. Text equality never creates a cross-provider mapping. The import does not adjudicate translation meaning, grade claims, or religious authenticity. [Publisher terms](https://hadeethenc.com/en/home) · [Publisher developer policy](https://github.com/IslamHouse-API/multilingual-quran-hadith-islamic-content-database-api-hub/blob/2d8afef6ad3b994f2e21f06671497157b0b8cf1e/README.md)

## Version 2 delivery

The operator supplies the generated manifest to the local Convex deployment and prepares three reference-only rows for the existing private library. These rows bind the opaque UUIDs to the local deployment's existing bookmark and position record IDs. They contain no source passages. The manifest uses three indexed reference lookups. It serves no passage from Convex. Convex validates the collection, grant, format, sizes, digests and ordered identities before issuing artifact URLs. Hosted deployments return an empty pilot response. Release builds do not request it. The existing v1 manifest endpoints and translation-pack policy remain in force.

Each chunk carries one ordered entry across the three locales. The origin sends gzip with a checksum-addressed URL and long-lived HTTP caching. The manifest digest and byte size describe the decoded JSON. The Reader reads one chunk for the requested page and can prefetch its next page. It reuses the same manifest order for an exact reference jump, downloaded paging, and semantic restoration. Current chunks include all pilot languages so switching is local and Arabic is stored once. Larger collections will need bounded indexes and measurement of locale-specific sharding.

The permanent pack stores the same records as ordered JSON. An 88 KB pack fits the existing mobile installer with no additional storage engine or database migration. Settings downloads into the existing offline location. Both apps compare its manifest digest, schema, ordered identities, content version, and grant before activating it. The registry retains the prior validated version so cold corruption of the active pack can fall back. The separate evictable cache keeps at most the current manifest's chunks. A confirmed withdrawal invalidates the local manifest and deletes its copies. While disconnected, the clients rely on the last verified local decision. A production release needs an explicit expiry and withdrawal policy.

## Reproduce locally

1. Locate the three pinned SQLite archives named in the [source pins](../scripts/content/hadeethenc-pilot.json). Verify their hashes against the register. The publisher URLs roll forward.
2. From the root, generate both delivery revisions into your own temporary directory. Keep the first manifest before the second run so you can publish each revision in order.

   ```sh
   python3 scripts/content/ingest.py /path/to/hadeethenc /tmp/had45-content
   cp /tmp/had45-content/manifest.json /tmp/had45-sequence-1.json
   python3 scripts/content/ingest.py /path/to/hadeethenc /tmp/had45-content --sequence 2
   python3 scripts/content/serve.py /tmp/had45-content
   ```

3. Use a project-local anonymous Convex deployment. Start it in an isolated scratch copy with scheduled jobs disabled and synthetic or absent auth configuration. For the guest run, point the debug builds at its loopback port. From that deployment's project directory, set `HADITHLY_DEVELOPMENT_CONTENT` to the contents of `had45-sequence-1.json` and invoke `convex run offlineDumps:prepareDevelopmentContentReferences '{}'` on that local deployment. Set the manifest value to `withdrawn` to simulate a confirmed withdrawal. For the Android emulator, use `adb -s emulator-5554 reverse` for both the Convex port and port 8745.
4. In Library, open **HadeethEnc · Curated pilot**. Read a passage, change the translation, end the process, stop both local servers, and reopen the cached passage. With the origin available again, use **Settings → Offline storage** to install the pack. Disable delivery again and reopen an entry which was never cached. Repeat with the second manifest to exercise replacement and the retained prior copy.
5. Run the iOS `DevelopmentContentUITests` on the `Phase4Live` scheme with `TEST_RUNNER_HAD45_CONTENT_PILOT=1`. Run Android's `com.hadithly.app.DevelopmentContentJourneyTest` with the guarded emulator runner. Run the read and install methods in separate invocations when changing server state between them.

## Native verification

The iPhone 18 Pro simulator on iOS 27 and the explicitly targeted Android 16 emulator both opened the pilot from Library, rendered Russian with the publisher's v2.25.0 attribution, reopened the automatic cache after process termination, installed through Settings, and activated a second pack revision. The two delivery revisions use the same pinned publisher records and exercise the version transition.

Android rejected corrupt active bytes, selected the retained prior pack, and landed on #4560 through Contents with both loopback forwards removed and the reading cache held aside. On iOS, a cold Reader selected the prior pack after corruption. The follow-up Contents test opened #4560 from that pack with both servers suspended. The iOS update test also caught a shared List row action activating Update and Delete together. The separate button actions passed the repeated install and update.

The HAD-41 replay checked the existing Bukhari link, bookmark, Contents, and semantic restoration. The isolated backend test used two synthetic owners and verified that the pilot bookmark and position were visible only to their owner. Android account-switch regression fixtures checked stale reads, writes, and undo. Native Clerk sign-in against two real accounts and recovery from an unreadable registry remain separate acceptance checks.

## Delivery measurements

| Local artifact | HTTP body | Decoded bytes |
| --- | ---: | ---: |
| #1751 | 7,412 | 28,565 |
| #4303 | 12,600 | 44,153 |
| #4560 | 5,121 | 16,527 |
| Permanent pack | 88,003 | 88,003 |

Both native apps requested two chunks on first open, including the forward prefetch. The third chunk and the pack were absent from that request trace. Two offline cache files took 72,718 decoded bytes. A permanent install takes 88,003 bytes plus its manifest and any retained prior version. A loopback request returned HTTP 200 with the immutable cache header, and a matching conditional request returned HTTP 304 without a body. The generated JSON and gzip outputs reproduced byte-for-byte on the same toolchain. Loopback request latency and the sizes above exclude TLS, CDN traversal and native rendering.

HAD-10 measured 823 Convex documents and 1,259,807 DB bytes on Android's cold Bukhari open, with 34,022 bytes sent to the client and 815 ms to visible text. An uncached HadeethEnc manifest read three reference documents and 1,188 database I/O bytes in 4.3 ms of Convex execution. A cached execution recorded zero database documents and bytes. The HTTP control response was 1,924 bytes. The manifest reads no passage text. Content transfers use static HTTP and cache hits use the device. These are different collections and page sizes. They show the removal of volume I/O from this path and do not establish a matched cloud latency or savings percentage. [HAD-10 baseline](HAD-10_READER_COST_BASELINE.md)

For a cost scenario, 100,000 cold opens with one forward prefetch produce 200,000 chunk requests before edge caching. At a 95% edge hit rate, that is 10,000 origin reads. At the documented Standard rate of $0.36 per million Class B requests, the modeled requests fit the 10 million monthly allowance if it is unused. The figures exclude other account traffic and Convex control-plane, user data, and AI costs. To measure this live, obtain access to an approved development R2 bucket with a cache-enabled custom domain, permission to upload the three immutable chunks and pack, and approval for any billable usage. Authorize that HTTPS origin in the development manifest and client transport, then compare identical flows and record origin request and edge hit counters. [R2 pricing](https://developers.cloudflare.com/r2/pricing/) · [R2 public bucket caching](https://developers.cloudflare.com/r2/data-access/public-buckets/)

HAD-17 keeps the separately authorized English Bukhari pack on its own release path. That release needs its exact covered edition and entries plus native verification. [HAD-17](https://linear.app/hadithly/issue/HAD-17)
