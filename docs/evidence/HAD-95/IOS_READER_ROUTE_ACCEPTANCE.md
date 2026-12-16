# iOS Reader route acceptance

Record the app commit and tree, build hash, OS, device ID, authorized local
backend revision, UI locale, Reader locale, and whether the owner is guest,
QA account A, or QA account B. Use the assigned device lease and disposable
profiles. Never sign out the owner's physical phone or use production push
credentials. Screen captures and local position receipts stay private.

## Simulator

1. Run `ReaderEntryUITests/testDailyRoutesVerifyTheProviderBeforeOpeningTheReader`
   plus `NotificationTargetTests`, `ContinueWidgetRouteTests`,
   `GuestLayeredReadingPositionTests` and `WidgetSnapshotTests`. The fixture
   gives the push a page with the correct printed number but wrong provider;
   the Reader must show its opening error, not any passage. Fixture success
   does not establish delivery or real corpus coverage.
2. **Daily Today / widget / push.** Use a known Daily row with a complete
   source receipt and an authorized exact translation. Set app UI English and
   Reader Russian. Tap the Today card and save the leading Arabic and Russian
   lines, compact number, Sources edition/grade/citation, and landing frame.
   Home Screen Daily widget and tapped simulated push must open the same
   provider, canonical ID and source details. Send the push with display
   locale Kazakh; it must not change the Reader language or edition.
   Separately, install the exact reviewed alias and disable the local
   transport before opening Daily. The mapped canonical row, index digest
   and source reference must match. The same number with no reviewed alias
   displays unavailable. Run `testColdCanonicalLinkAndDailyRequireExactProtectedInstalledAliases`
   against the existing disposable layered fixture as a repeatable check.
3. **Continue Today / widget, signed in.** Use authorized QA account A.
   Open a passage in a grouped page, scroll to roughly one-quarter passage
   height, immediately close and terminate. Reopen with Today Continue.
   Repeat with a small final scroll and tap the actual Continue widget from
   Home. Compare canonical ID, volume, source revision, translation revision,
   semantic offset, and leading rendered line. Allow at most 8 points at the
   same viewport/type size, or repeat under stable layout. Do not accept a
   neighbor with the same printed identifier or position zero. Account B
   with independent or empty history must never see or reopen A's passage. With a
   newer unresolved anchor and an older usable card, Today and the widget
   must show unavailable, including a tap on a stale widget timeline. The
   original unresolved position stays in A's partition. After a newer
   authorized position exists, it becomes resumable.
4. **Continue Today / widget, guest.** Use a separate, signed-out local
   profile with a downloaded, guest-authorized Arabic edition and exact
   selected translation. Repeat the nonzero-position close and cold open
   twice. Compare the exact install manifest, translation revision, and
   semantic offset from the local receipts. A denied/replaced pack must not
   reopen another edition as though it were the receipt. After signing into
   an authorized QA account, only that account's history may be used.
   Test no-download recent-window Continue separately; do not report it as
   proof of installed-layer Continue or vice versa.
5. **Today shelf / Library tab.** With matching guest history, tap the
   collection from both entry points and confirm the same edition and
   anchor reopen. Explicitly choose another authorized edition in Library;
   the old guest receipt must not change the selected edition or anchor.
   For an exact sparse translation pack, open a known missing passage
   between two translated ones and verify only the eligible exact
   same-locale publisher can fill it. Otherwise the omission stays explicit,
   with Arabic, source label and any supplied grades unchanged. Fawaz
   Bukhari #711/#712/#713 is useful only after its specific source pack and
   omission have been confirmed. Do not use a printed number as cross-edition proof.

## Route fixture inputs

The helper prints input only. Run these commands after installing the intended
local build on the assigned simulator. The runtime URL commands test app
routing, not Home Screen widget rendering or delivery.

```sh
D="$HADITHLY_IOS_SIMULATOR"
xcrun simctl openurl "$D" "$(python3 scripts/ios-reader-route-fixture.py daily-widget --collection bukhari --number 57)"
xcrun simctl openurl "$D" "$(python3 scripts/ios-reader-route-fixture.py continue-widget)"
python3 scripts/ios-reader-route-fixture.py daily-push --collection bukhari --number 57 --display-locale kk > "$QA_DIR/daily.apns"
xcrun simctl push "$D" com.hadithly.app "$QA_DIR/daily.apns"
```

Substitute the actual Daily source number for parity checks. Tap the presented
notification; merely injecting it is not a pass. A fabricated or missing row
is useful to test honest failure only.

## Physical iPhone

On a separately authorized QA phone/profile, verify one real Daily and Continue
widget tap from Home after app termination and the handoff to the expected
passage. If an already authorized QA push environment exists, verify a tap
from Notification Center and the app transition. Otherwise report simulator
push separately as delivered by Simulator only. Use a signed build with its
widget extension and an approved local network path; report reachability and
any build/signing blocker, not a substituted success. Do not use the owner's
personal data to seed or verify the QA account/guest partitions.
