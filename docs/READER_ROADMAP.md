# Hadithly reader roadmap

November 5, 2026. The owner considers all five reader polish sessions done and
has deferred follow-up polish. [The closeout](SESSION_PROMPTS.md#completed-reader-polish-sessions)
links each result to its evidence. The order below starts with quick fixes and
puts correctness ahead of new reader modes.

## Order of work

| Order | Session | Result | Dependency |
| --- | --- | --- | --- |
| 0 | Linear pilot | Confirm the workspace and team. Use the ready queue to seed a small project, then verify the issues and links in Linear. | Workspace access and approval for the proposed writes. This can run independently of the fixes. |
| 1 | Reader exit | Complete. The reader stays open on an iOS dismissal drag and Android system Back. See [verification](READER_EXIT_VERIFICATION.md). | Physical-device and spoken screen-reader acceptance remain open. |
| 2 | Suggest a translation | Complete at the UI and fixture checkpoint. See [verification](SUGGEST_TRANSLATION_UI_VERIFICATION.md). | Live submission, draft restoration, physical devices, spoken accessibility, and native-language review remain open. |
| 3 | Apple Books reference | Native recordings, frame sheets, and Library observations are in [reference notes](APPLE_BOOKS_REFERENCE.md). Finish the listed capture gaps and specs. | A usable Books installation and a sample book. Books was absent from the retained iPhone simulator's installed apps. Use the owner's iPhone for the reference pass. |
| 4 | iOS tab headers | Apply the observed title fade and button placement to Today, Library, Saved, and Settings. | Complete the header capture and spec in session 3. |
| 5 | Offline base collections | Cold airplane-mode Library and Continue open installed content and turn across a volume boundary. Close the remaining proof from collection opening. | None. Prioritize this before changing the pager or adding reader preferences. |
| 5a | Library status and layout review | Check the seven collection entries, grid/list control, progress, download state, and opening on both apps. Keep fixed-order browsing unless a real need for more organization is demonstrated. | Offline base check and the Library notes from session 3. |
| 6 | Reader Settings and type | First ship the Settings layout. Then add a short list of licensed translation typefaces and the agreed advanced controls. | Complete the Settings and typography capture and spec in session 3. Finish the offline base check before adding preferences that change layout. |
| 7 | Slide, Fast Fade, and Curl | Match observed Slide behavior first. Verify Fast Fade and Curl separately using the same page-turn and landing rules. | Complete the motion capture and spec in session 3 and the offline base check. |
| 8 | Offline continuation | Cold Continue reaches unread pages in a bounded window and shows the selected language where rights allow. | Offline base check and the O2 rights and attribution gate for packs. |

Use the [active session prompts](SESSION_PROMPTS.md#active-reader-roadmap) for
scope and checks. Keep the reference pass separate from implementation so a
single set of captures serves the headers, Settings, and motion sessions.

## Reading goals and retention

The owner proposed Apple Books-style streaks as a separate retention feature.
The current [repository rules](../AGENTS.md#non-negotiable-rules) prohibit
streaks and keep reading progress private. Observe Books' available goal UI in
session 3. A streak implementation spec requires an explicit owner decision to
change that rule. A later feature spec must define qualifying reading,
local dates and timezone changes, offline behavior, and privacy. Any claim that
it improves retention needs separate evidence.

## After the reader roadmap

Bring remaining original acceptance work forward when its dependencies are
available. The [product program](PRODUCT_PROGRAM.md) and [open gates](OPEN_GATES.md)
own A1/A3 content, A4 language and accessibility acceptance, release checks,
and the final independent audit. A7 remains deferred. Revisit later reader
polish and the other [backlog items](POST_GOAL_BACKLOG.md) as separate units.
