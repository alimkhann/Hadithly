# Collection opening verification

November 5, 2026. Debug, guest, English UI, default type. iPhone 18 Pro
simulator on iOS 27.0 and `emulator-5554` on Android 16.

Library covers, the Today shelf and daily card, Continue cards, Saved rows,
and onboarding references supply a visible origin. Widget, notification,
and canonical link opens use a short fade. iOS uses the native
zoom on iOS 18 and later and a fade on iOS 17. Android expands the reader from
the source's visible bounds in 250 ms and fades in 150 ms without a source.
Reduce Motion skips the spatial transition. The cold screen shows the cover
and collection name with Close available. Recovery keeps that identity and
adds Retry. Empty first responses reach recovery and can be requested again.
Both apps still use the bounded page store and shared flights.

## Tap to readable text

Each pair used the same production Library route before and after the change.
Cold means the first open after a process relaunch. Warm means reopen in the
same process. Entry prefetch can run in both conditions. The samples do not
identify page cache hits.

| Platform and entry | Before, seconds | After, seconds |
| --- | --- | --- |
| iOS Muslim, cold | 4.099, 2.595, 1.881 | 5.359, 1.634, 2.602 |
| iOS Muslim, warm | 2.076, 1.959, 2.025 | 2.534, 2.474, 2.365 |
| Android Bukhari, cold | 3.064, 3.284 | 1.801, 1.997 |
| Android Bukhari, warm | 2.421, 1.731 | 1.307, 1.260 |

iOS measured from immediately before the XCTest tap to the first nonempty
`reader.arabic` element. This includes XCTest event and polling time. Android
measured from the input dispatcher tap-up to the first video frame with
readable Arabic. Variable-rate recordings bound the first readable frame by
the capture interval. The builds used development data. Live network variation,
simulator load, and the small samples limit speed claims.

The recorded iOS cover expansion settled in about 0.27 seconds in the sampled
cold open, while the cover remained visible during the remaining wait.
Android's 250 ms and 150 ms are configured durations at animator scale 1.
With Reduce Motion enabled on iOS and animator scale 0 on Android, the first
changed frame was already full screen.
These motion measurements are separate from the text timings.

## Native checks

- iOS Library grid and list opened real text. Today Continue reopened the
  same reference. Short and tall fixture rows restored their saved offsets.
- iOS stalled entry kept the name visible and accepted Close and reopen
  twice. Outline and first-page errors offered Close and retried the original
  hadith and fraction. The installed-data fixture rendered Arabic and turned
  both ways without a live page fetch. A separate cold relaunch with the
  reader transport forced offline rendered Arabic from a real Bukhari download.
- Android outline and first-page failures retried the original target.
  Close canceled a stalled outline before it requested a page. Reopening
  loaded the saved target. The offline fixture turned forward and back.
- Both page stores shared a request across callers and fetched again after an
  empty response.

Android downloaded Bukhari through Offline storage. With airplane mode on
and Wi-Fi and mobile data off, separate cold launches from Library and Today
Continue rendered Bukhari 1 in Arabic. The network settings were restored.
The separate offline goal still covers iOS airplane mode, more saved offsets,
cross-volume turns, other languages, and missing or corrupt downloads.

Native recordings, frame samples, timing scripts, and logs are under
`/Users/alim/Developer/Artifacts/Hadithly/collection-opening-20261105`.
`ios-after-cold-and-warm.mp4` and `android-after-1.mp4` each include both opens.


## Opening action proportions

Close and Retry use the progress wheel's Go treatment in a compact row.
The minimum touch height is 44 points on iOS and 48 dp on Android.
The loading screen uses the same Close control.

A connection failure shows “Can't reach Hadithly.” Other failures identify
the collection contents or reading page, or say when the response had no
volumes or hadiths. Fixtures exercise both a connection failure and a
first-page service failure.

English Debug fixtures checked equal widths, row alignment, and minimum
touch height on iPhone 18 Pro with iOS 27 and on the Android 16 emulator.
The outline and first-page recovery journeys and the stalled-opening Close
and reopen checks passed on both apps. The screenshots and test logs are
in the `action-buttons` subdirectory of the artifact folder above.
