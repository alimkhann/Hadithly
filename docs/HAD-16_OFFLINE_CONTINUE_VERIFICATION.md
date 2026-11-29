# HAD-16 offline Continue

November 29, 2026 · Development Debug builds · Base `b227e36` contains HAD-19. [Linear issue](https://linear.app/hadithly/issue/HAD-16/keep-a-bounded-recent-continue-window-readable-offline)

## Default

Keep the page at the saved position and up to two consecutive unread pages for the most recent eligible collection. The window follows the collection's volume order. Hadithly stores one window per installation and replaces it as reading moves. A different account or guest scope cannot open the previous reader's window.

The two-page trial used Bukhari Volume 1, Page 4, starting at Hadith 7. The first unread page was Volume 2, Page 1, starting at Hadith 8. The second was Volume 2, Page 2, starting at Hadith 16. Bukhari's full development outline was 922,791 bytes with 97 volumes and 3,512 chapters. The final trial saved the volume list and chapters covered by those pages. The window files were 62,980 bytes on iOS and 63,108 on Android, with no active Bukhari download. The third forward turn asked for a connection and kept Hadith 16 visible. This is the basis for keeping the two-page default and a 512 KiB disk limit.

The existing offline store uses the collection manifest's verified provider grant before retaining pages. The cached Arabic and provider English come from the Reader page response. A different selected translation can remain unavailable offline. The Reader explains this and keeps Arabic readable, including in translation-only mode. Full downloads continue through their existing manifest, checksum, and activation path. **Clear temporary cache** removes the recent window and leaves the reading position available.

## iPhone 18 Pro simulator

iOS 27.0, English interface, light appearance, standard system text size. The signed-out journey used development Bukhari. The simulator's app-only socket fixture rejected Hadithly's outbound connections.

- HAD-19 baseline with the collection download out of the way. A terminated and relaunched app showed the saved Continue card for Hadith 3. Tapping it showed “Can't reach Hadithly.” Capture `ios-baseline-continue-failure.png`.
- The two-page candidate restored Hadith 7 from Today after termination. The next two horizontal turns showed Hadith 8 and Hadith 16. The next turn showed “Connect to load this page,” Retry, and Cancel, with Hadith 16 still on screen. Captures `ios-compact-cold-today.png`, `ios-compact-cold-continue.png`, and `ios-compact-offline-turn-1.png` through `-3.png`. The socket log recorded 12 rejected connects.
- English text appeared with Arabic at the cached position. Selecting Arabic as the translation language showed “Selected translation unavailable offline” with Arabic still readable. After another cold launch with Arabic selected, choosing English restored the provider text in that process. Captures `ios-compact-arabic-selection-offline.png`, `ios-final-english-return-settings.png`, and `ios-final-english-return-reader.png`.
- The final build repeated the cold open and all three turns. After the simulator socket fixture restored outbound access, the first Retry kept Hadith 16 on screen. A later Retry opened Volume 2, Page 3 at Hadith 21. The capture is `ios-retry-signal-later-attempt.png`.
- A separate stalled-socket launch showed Loading, then restored the saved Hadith 16. The stalled loopback listener accepted 16 connections and withheld their responses. Captures `ios-final-cold-continue.png`, `ios-final-offline-turn-3.png`, and `ios-final-stall-loading.png` and `-restored.png`.

## Android emulator

Android 16, `emulator-5554`, English interface, light appearance, system font scale 1.0. The signed-out journey used the same development Bukhari target.

- The HAD-19 baseline without a full download retained Hadith 3 on Today through a force-stop. Continue showed “Can't reach Hadithly.” Capture `android-baseline-android-continue-final.png`.
- The final build restored Hadith 7 after a force-stop. The emulator reported Airplane Mode on, Wi-Fi and mobile data off, and no default network. The first two turns showed Hadith 8 and Hadith 16. The third held Hadith 16 and offered Retry and Cancel. After reconnecting, Retry opened Volume 2, Page 3 at Hadith 21. Captures `android-final-cold-continue.xml`, `android-final-offline-turn-1.xml` through `-3.xml`, and `android-final-retry-after-reconnect.xml`. Network evidence is in `android-final-offline-network.txt`.
- A separate run kept an active default network and withheld Hadithly's TCP traffic. Today Continue showed Loading, then restored Hadith 21. Kernel counters recorded 72 dropped packets. Captures `android-final-stall-loading.xml`, `android-final-stall-restored.xml`, and `android-final-stall-network.txt`.
- In one process, choosing Arabic for **Hadith translation** showed the offline translation message and kept Arabic readable. Changing back to English restored the provider English after returning through Today. Captures `android-compact-arabic-selection-offline.xml`, `android-compact-english-return-settings.xml`, and `android-compact-english-return-reader.xml`.

## Account fixtures

The simulator and emulator account tests use the real native library and offline stores with a fixture identity transport. The matching restored session can read its saved Continue position from the existing local partition. Offline restoration cannot obtain a server capability. Switching from account A to account B, and then to guest, invalidates the previous scope. The store tests also reject a different session or deployment when reopening an account partition and clear only the matching account's window after deletion. The real Today taps above used signed-out development reading. Live Clerk account switching remains an owner acceptance check.

## Local checks

- The iOS simulator unit suite ran 461 tests with 9 skipped and zero failures. It included the recent window store and account switch tests. The Debug test build, Release simulator build, and Swift format check passed. Raw results are in `ios-HAD-16-tests.xcresult`.
- Android ran 241 unit tests with zero failures. The Debug and Release builds, Android lint, and Kotlin formatting checks passed. The retained emulator passed the account switch fixture and two verified-download Reader regressions. Raw output is in `android-quality-final.log` and `android-final-connected.log`.

## Physical phones

Skipped at the owner's direction. The screenshots and test logs in this record are from the iOS simulator and Android emulator.

## Taps to try

1. Set **Settings → Hadith translation → English**. Open **Settings → Offline storage**. Use a test installation where Sahih al-Bukhari is absent from the installed downloads. **Clear temporary cache** resets any previous window.
2. While online, open **Library → Sahih al-Bukhari**. If the Reader hides its controls, tap the reading surface first. Tap the page or volume pill, set **Volume 1** and **Page 4**, and tap **Go**. The page begins at Bukhari 7. Give the app a few seconds to cache the next two pages.
3. Enable Airplane Mode and switch off Wi-Fi if it stays on. Force-close Hadithly. Relaunch and tap **Today → Continue reading → Sahih al-Bukhari**. Bukhari 7 opens.
4. Swipe left three times. Bukhari 8 and Bukhari 16 should open. The third swipe should keep Bukhari 16 on screen and offer **Retry** and **Cancel**. Reconnect and tap **Retry** to load Volume 2, Page 3 at Bukhari 21. If the connection is still recovering, wait briefly and tap **Retry** again.
5. To check translation availability, tap the reading surface to show the controls, tap **Close reader** or **Back**, then open **Settings → Hadith translation → العربية**. Return to **Today → Continue reading** while offline and scroll through the hadith. The Reader should keep Arabic visible and explain that the selected translation is unavailable. Select **English** in the same settings and reopen Continue to see provider English.
6. To check account isolation with existing test accounts, seed Hadith 7 online while signed into account A. Before signing out, force-close with the network off and reopen from Today. Reconnect, sign out in **Settings**, and sign into account B. B must only see its own Continue position. Switch back to A before seeding another window to check that its original window can still open.

Local builds, captures, and raw test logs are under `~/Developer/Artifacts/Hadithly/HAD-16`. The retained iOS simulator's earlier offline store was moved to `ios-original-offline-store` under that directory to isolate the recent-window test.
