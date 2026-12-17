# HAD-67 local overlay lifecycle

The schema 2 correction test uses two authenticated fixture identities to exercise author-only draft and evidence,
rejection and appeal, two independent reviews, and a separate approval bound
to the correction packet. The second reader sees the resulting public revision
and can reuse it without generation, reservations, or charges. An independently
approved offline overlay carries the same revision and text digest without
private evidence or contributor identity. An evidence withdrawal makes the
active online row and the conditional overlay unavailable.

Both native store regression tests use the real store and disk format with an
authored fixture. They reopen the store between reads and distinguish three
states: ordinary transport loss keeps a still-valid approved copy; the server
reporting a changed version removes the stale copy even if the replacement
transfer fails; and authoritative absence removes the newly downloaded
community correction. The tests check revision, text, source kind, and the
conditional version sent by the client.

Use `convex/v2Translations.test.ts` for the signed correction path,
`OfflineStoreTests/testSharedOverlayReplacementAndWithdrawalSurviveReopen`
for iOS, and `OfflineStoreTest.sharedOverlayReplacementAndWithdrawalSurviveReopen`
for Android. The archived signed loopback receipt is separate from these mocked-auth and native store checks. Store tests do not substitute for the rendered Reader or a release
readback. Modern layered schema 3 offline distribution, release rights, external
review and publication, production clients, and physical offline behavior are
separate. These fixtures do not authorize publication or a worker rollout.
