# Reader Curl verification checkpoint

November 28, 2026. Curl is selectable in Page Turn on both native apps and
the selection persists locally. iOS uses its native page-curl controller;
Android uses the finger-driven mesh. Reduce Motion uses the non-curl fallback.

- Android release build and iOS arm64 simulator release build passed. The
  Android emulator verified selection, RTL, edge taps, scrolled return,
  delayed-page and canceled-turn fixtures, reduced motion and RTL accessibility
  actions. The motion fixtures passed at their required animator scales.
- The iOS simulator verified selection, forward/reverse turns in LTR/RTL,
  Reduce Motion in large-text RTL, an unprepared neighbor, a cross-volume turn,
  and a live dark-to-light switch followed by an edge tap.
- Physical-phone frame pacing, memory and appearance, Android fold quality,
  spoken accessibility, and loading interruption outside fixtures remain open.

Earlier debug-only renderers and discarded geometry trials are preserved in
the [pinned experiment record](https://github.com/alimkhann/Hadithly/blob/70ef652e16138af7ad66a61af4ec28afc553738d/docs/READER_CURL_PROTOTYPE.md).
They do not describe the current menu or establish physical-device acceptance.
