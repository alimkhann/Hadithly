# App Store Connect handoff

This directory contains the English (U.S.) launch metadata draft for iOS
0.1.0. It intentionally contains no screenshots.

## App record

- Name: Hadithly
- Bundle ID: `com.hadithly.app`
- SKU: `hadithly-ios` (the immutable value in App Store Connect)
- Primary language: English (U.S.)
- Primary category: Reference
- Secondary category: Books
- Price: Free, with monthly and annual auto-renewable subscriptions for
  additional AI translations
- Version: 0.1.0
- Copyright: `2026 [LEGAL NAME REQUIRED]`

Apple currently limits the name and subtitle to 30 characters, promotional
text to 170 characters, description to 4,000 characters, and keywords to 100
bytes. The files in `en-US/` are checked by `scripts/check-app-store-metadata.sh`.

## Required before submission

1. Enter the published support and privacy-policy URLs in App Store Connect.
2. Finish agreements, tax, and banking, then connect the existing
   `com.hadithly.app.pro.monthly` and `com.hadithly.app.pro.annual` products to
   RevenueCat's `pro` entitlement and current offering. Do not add a weekly
   production product.
3. Supply an App Review account that can reach the quota paywall, plus exact
   product IDs and subscription durations in `en-US/review_notes.txt`.
4. Complete the privacy questionnaire from `app-privacy.md`, checking the
   shipped Clerk and RevenueCat SDK privacy manifests before publishing.
5. Complete age rating, content rights, and encryption/export-compliance. The
   app is already free, available in all regions, and set to manual release.
6. Add screenshots in the dedicated later design session. None are prepared or
   included here by request.

Placeholders are written in square brackets and must never be submitted.

## URLs

- Privacy policy: `https://hadithly.app/privacy/`
- Support: `https://hadithly.app/support/`
- Marketing: `https://hadithly.app/`
- Terms of Use: Apple's standard EULA unless a custom EULA is adopted

## External TestFlight on the approved sandbox backend

`Hadithly` still archives production-only `Release`. For an approved beta
that tests purchases, archive with `HadithlyExternalBeta` instead. Its
non-Debug `TestFlightBeta` configuration requires the named Cloud Development
HTTPS origin, a matching Development Clerk issuer/key pair and an approved public
RevenueCat iOS key. Copy `ios/TestFlightSecrets.xcconfig.example` into the
ignored `ios/TestFlightSecrets.xcconfig`. Do not copy production or LAN
credentials. This checks build inputs; it does not grant a tester corpus
access or prove the vendor project mapping. Confirm the Clerk issuer and
RevenueCat project against the deployed beta environment before the archive.
Built-in aggregate usage analytics and Clerk telemetry are disabled in this
beta without changing the device's stored sharing preference.

Before upload, authorize the exact test audience and cloud environment. Use
only releases and language packs cleared for that audience; keep private QA
content and live AI spending off. Check the exported app and widget signatures,
App Store provisioning, matching unique build numbers, App Groups, production
APNs and App Attest, and confirm the app's `Info.plist` has the
`testflight-beta` release-channel marker and no LAN access key. The beta
feedback draft is available; optional dictation requests microphone and speech
permission and requires on-device recognition. Verify the exported permission
strings, the chosen feedback route and what is actually transmitted before
inviting testers. Never promote a sandbox-backed archive to a public App Store
release.

First validate on a spare device/account: this beta uses the same bundle
identifier and app group as the normal app and can replace a private LAN
build. Supply current beta test information and a dedicated reviewer account
if sign-in is needed. Do not use the Internal Only upload option for an
external group. Submit to Beta App Review only with approval, then confirm
an actual TestFlight install outside the LAN and compare purchase and restore
with the server's entitlement. A simulator run is not store acceptance.

### Apple Sandbox subscription acceptance

On the dedicated iPhone, sign in to an eligible Free beta account and open
**Settings → Subscription → See plans**. Verify the sheet shows both App Store
products, `com.hadithly.app.pro.monthly` and `com.hadithly.app.pro.annual`, with
their store prices. This entry works without opening a passage or requesting
an AI translation. Record the app version, build number, source SHA, and
the app and widget signatures before the device run.

Use the dedicated Apple Sandbox account to test a purchase without a charge.
Verify server-confirmed Pro and its 100-translation allowance. Reinstall the
same build and use **Restore purchases** in **Settings → Subscription** while
signed into the original Hadithly and Apple Sandbox accounts. Verify another
Hadithly account remains Free, then verify the original account returns to Free
after Sandbox expiry. Use separate Sandbox purchase histories for the monthly
and annual purchase and restore cases.
