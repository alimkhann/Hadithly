# Schema 3 private AI translation

Library, prefetch, comparison and downloads never enqueue translation. The
Reader uses one global reading locale independently of interface language.
A new work opens through the existing edition selector. Pins, reviewed links
and saved positions retain their exact reference. Automatic translation is
on by default in onboarding. Until disclosure or a deliberate choice, the
Reader only checks existing results. The local switch survives a restart and
is available in reading settings.

## Resolving an opened passage

Only the settled visible passage with an absent translation qualifies.
Changing the passage, revision, account, visibility or locale invalidates
in-flight presentation. A pinned edition with fallback disabled stays pinned.
The passive action `layeredTranslation:resolveOpened` takes the exact target
below and the captured subject when signed in. The optional local Debug key
permits read-only lookup of reviewed delivery layers. It never reaches
processing approval, job admission, quotas or administration.

The action returns a publisher manifest digest, an existing approved shared
revision and its validity deadline, or an owner-only job reference. A missing
result can require sign-in, be ineligible, wait for allowance or qualify for a
request. Recheck publisher membership, current grant and exact revision before
use. A revoked default is an access failure. Only the published Reader
may substitute an eligible alternative under the chosen fallback policy.
Guest options and reading languages outside the generation list use the
same read-only lookup, without substituting English or requesting a job. Shared publication remains disabled. Tests seed a preexisting approved
head and exercise withdrawal.

The optional `AI_LAYERED_OPENED_R2_CACHE=true` optimization is off by default.
It serves only finished Arabic-direct results against registered, exact R2
artifacts. The server rechecks the active Arabic release and delivery grant,
the verified original, and either the current sharing approval with no
publisher candidate or the current account, processing grant, publisher gap
and unexpired versioned private result. It performs no writes or provider
calls. A miss, pinned publisher, local QA key or explanation uses the full
verified-byte path. Generation itself still requires the bytes.

Before enabling on a hosted environment, confirm that the published
content-addressed originals and publisher candidates stay immutable and
retained until their delivery authorization is removed. A cached observation
does not probe for out-of-band object corruption or deletion. Measure warm
and cold routes separately there: probing on a miss may add Convex reads
before falling back. Mocked hosted fixtures avoid three R2 GETs on a private
hit with a sparse publisher and two on a shared hit with none. These are
request counts from tests, not a billing or rollout result.

Automatic challenges and starts carry `automatic: true`. Only isolated
loopback instances with `AI_ENABLE_V2_GENERATION=true`,
`AI_ALLOW_UNATTESTED_DEV=true` and `AI_LAYERED_AUTOMATIC_FIXTURE=true` can
admit a new automatic attempt. Use synthetic accounts, exact processing
approvals, configured local budgets and no provider key. The challenge is
bound to fixture mode. The worker checks the mode again and returns a labeled
deterministic marker. The existing job, entitlement, reservation, settlement
and expiry paths still apply. There is no automatic live provider fallback.
Run `npm --prefix backend test -- convex/layeredTranslation.test.ts` after
local API generation.

## Native contract

Build the following target from the Arabic side of the selected schema 3 Reader session.

| Field | Source |
| --- | --- |
| `schemaVersion` | `3` |
| `collectionId` | Arabic manifest collection |
| `editionId` | Arabic manifest edition |
| `arabicManifestSHA256` | Arabic access manifest digest, the exact release revision |
| `canonicalId` | Current Arabic passage's canonical ID |
| `locale` | Exact target locale |
| `profile` | `arabic-direct-v1` |

The server resolves the passage in the selected release's locator and checks the registered artifact hashes. It does not accept text in the target. Display and download access never imply AI-processing permission. The current private processing grant must cover the authenticated account, exact Arabic revision and passage, target locale, and model.

1. Keep an already rendered publisher translation. Otherwise the Reader and its options sheet call `layeredTranslation:resolveOpened`. For an explicit options lookup send `manual: true` and, if selected, `expectedTranslationManifestSHA256`. The server checks that exact edition and its grant before and after reading the indexes. A wrong or inaccessible digest stops lookup. An ordinary passive lookup may return the default publisher only. The published Reader owns any verified fallback to another edition.
2. The action returns an eligible shared translation with its original revision, attribution and expiry before checking generation eligibility. It uses `v2TranslationJobs:inspectLayered` for private state without forwarding the local delivery key. Approved shared text remains readable with generation disabled. Private job status and generation retain their separate controls. Inspection performs no writes. An inaccessible release returns `source_missing`. A held or temporarily failed attempt may have a retry time.
3. After an explicit Generate action, pass `target` and the captured Clerk `expectedSubject` to `generationIntegrity:beginV2Challenge`. Supply the challenge and the existing device proof to `actions/v2TranslationGeneration:start`, with the same target and subject. If the challenge endpoint returns `existing`, observe that job directly. The server rechecks authorization and atomically admits or reuses the exact private job. New reservations go through the same Free or Pro allowance and monthly provider budget as schema 2. An already authorized owner-only pending job or cached result remains reusable without a new provider request.
4. Observe the owner-only `v2TranslationJobs:status` using the returned ID. The response repeats the target and the exact original text digest. Ignore a response after the account, source, passage, or locale changes. A completed result is private AI text. Keep it separate from publisher translations and attributed grades. Use `v2TranslationJobs:cancel` for a pending job. No shared publication or offline publisher pack is created.

## Processing approval and integration

The operator action `layeredTranslation:approveProcessing` accepts the exact target, verified account token identifier, the SHA-256 reference to the applicable processing permission record, expiry, and the expected prior grant ID and revocation timestamp, with null for an absent value. A revoked or expired approval requires a fresh receipt. Record only a reviewed approval that covers private display and processing by the pinned Gemini model for this exact material. The action verifies the Arabic bytes, checks publisher membership for the target locale, then binds the receipt to the existing processing-grant table. Changes to authorized publisher candidates invalidate the prior binding until it is reviewed for the same exact target. Use the existing processing-grant revocation operation.

The runtime remains `gemini-2.5-flash-lite` with the existing temperature, output cap, and disabled thinking. The December 2 generator evaluation remains a separate evidence set. The bridge does not add a provider fallback or enable shared AI publication. Live signed native acceptance needs Dot's coordinated runtime integration. Live provider acceptance needs a separately recorded, applicable authorization and verified unspent budget.

## Reviewed processing policy

Operators can use `layeredTranslation:approveProcessingPolicy` instead of issuing
a separate manual grant for each reader. Supply the same exact schema 3 target,
`audience: "signed_in_readers"`, the review receipt SHA-256, expiry and expected
prior policy ID/revocation time (null for a new policy). For account-only
delivery, also supply the authorized verification account token identifier;
omit it only for an already public delivery grant. The operator action verifies
the actual field and publisher gap, and pins the policy to the exact delivery
grant, release, source record, profile, locale, model and publisher candidates.
A policy must have an applicable, reviewed processing and private-display
permission record. It cannot extend corpus access or authorize a whole
collection by inference.

Passive inspection can report eligibility without issuing a grant. The existing
explicit signed-in generation challenge issues a scoped private grant from the
policy; device proof and spend reservation remain required before dispatch.
Use `layeredTranslation:revokeProcessingPolicy` to revoke a policy. Linked grants,
pending jobs and cached private results then become ineligible on their next
authorization check. Delivery grant replacement, policy replacement or a
changed source/publisher also invalidates the previous policy binding. Existing
manual grants remain separate; the policy does not override an account's
revoked grant. Policy issuance never generates content, enables a locale,
modifies publisher text or changes hosted delivery audience.

## Invited hosted readers

A hosted reading invitation is not an AI processor approval. An invited
reader needs a separately reviewed `layeredTranslation:approveProcessing`
grant for the exact account, passage, target locale, field and processor.
The original anchor's `signed_in_readers` policy is not inherited. New AI
grants pin the effective delivery-grant ID; invitation withdrawal, expiry,
approval revocation or reinvitation invalidates private generation and
cache reuse, including queued requests. Existing invitations without the
account-digest index can be idempotently reissued by the operator at their
existing expiry; that backfills the index without extending access.

A physical debug-signed Apple device can use genuine development App Attest
with `AI_ALLOW_LOCAL_DEVELOPMENT_APP_ATTEST=true` on a loopback-only local
deployment. Default is off. Apple certificate-chain, app ID, nonce, key
and assertion-counter verification remain mandatory. The separate
unattested-development exception is not enabled. Verified development
credentials are tagged and fail again when this opt-in is removed; production
credentials retain the normal path. This does not configure a provider,
authorize source processing, grant a budget or enable generation.
