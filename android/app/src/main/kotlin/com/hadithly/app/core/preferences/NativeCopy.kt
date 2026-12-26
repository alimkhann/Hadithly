package com.hadithly.app.core.preferences

import android.content.Context
import androidx.compose.ui.platform.testTag
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext
import androidx.core.text.BidiFormatter
import com.hadithly.app.R

@Composable
fun nativeText(source: String, vararg arguments: Any): String =
    androidx.compose.ui.platform.LocalResources.current.nativeText(source, *arguments)

@Composable
internal fun authenticityText(scope: String, grade: String?, sourceName: String): String {
    if ((scope != "hadith" && scope != "collection") || grade == null) return nativeText("Authenticity not verified · %@", sourceName)
    val label = grade.replaceFirstChar { it.uppercase() }.let { if (grade in listOf("sahih", "hasan", "daif")) nativeText(it) else it }
    return nativeText(if (scope == "hadith") "%1$@ hadith · %2$@" else "%1$@ collection scope · %2$@", label, sourceName)
}

fun Context.nativeText(source: String, vararg arguments: Any): String = resources.nativeText(source, *arguments)

internal fun android.content.res.Resources.nativeText(source: String, vararg arguments: Any): String {
    val resource = nativeCopyResource(source) ?: return source
    if (arguments.isEmpty()) return getString(resource)
    val locale = configuration.locales[0]
    val bidi = BidiFormatter.getInstance(locale)
    return getString(resource, *arguments.map { if (it is CharSequence) bidi.unicodeWrap(it.toString()) else it }.toTypedArray())
}

private fun nativeCopyResource(source: String): Int? = when (source) {
    "Goal reminders" -> R.string.notification_goal_reminders
    "Smart timing" -> R.string.notification_smart_timing
    "Smart" -> R.string.notification_smart
    "Set a reading goal on Home to use reminders." -> R.string.notification_goal_required
    "Could not load notification settings." -> R.string.notification_load_failed
    "Profile photo" -> R.string.profile_avatar_title
    "Initials" -> R.string.profile_avatar_initials
    "Default icon" -> R.string.profile_avatar_default
    "Choose photo" -> R.string.profile_avatar_choose
    "Google photo" -> R.string.profile_avatar_google

    "Community" -> R.string.reader_community_source
    "Text and translations" -> R.string.unified_text_and_translations
    "Reading language" -> R.string.unified_reading_language
    "Main translation" -> R.string.unified_main_translation
    "Show publisher explanations" -> R.string.reader_show_publisher_explanations
    "Published source" -> R.string.unified_published_source
    "Available verified translations" -> R.string.unified_verified_translations
    "Selected edition unavailable" -> R.string.unified_selected_unavailable
    "Fill missing translations" -> R.string.unified_fill_missing_translations
    "Only a verified translation of the same passage can fill missing text." ->
        R.string.unified_fallback_policy
    "Comparison" -> R.string.unified_comparison
    "Second translation" -> R.string.unified_second_translation
    "No other verified translation for this edition." ->
        R.string.unified_no_other_verified_translation
    "Source edition" -> R.string.unified_source_edition
    "This edition sets the passage order and numbering." -> R.string.unified_source_edition_order
    "Open another edition?" -> R.string.unified_open_another_edition
    "It opens at its own beginning. Your place in this edition stays saved." ->
        R.string.unified_start_another_edition
    "Open edition" -> R.string.unified_open_edition
    "Translation type" -> R.string.unified_translation_type
    "Offline downloads" -> R.string.unified_offline_downloads
    "Published passages: %1\$s" -> R.string.unified_published_passages
    "Up to %1\$s, including the required Arabic text." -> R.string.unified_download_estimate
    "This exact download is unavailable." -> R.string.unified_exact_download_unavailable
    "Download started." -> R.string.unified_download_started
    "The selected source has no translation for this passage." -> R.string.unified_missing_text
    "No verified translation in this language." -> R.string.unified_no_verified_translation
    "Translation not downloaded." -> R.string.unified_not_downloaded
    "Offline. Connect to check for this translation." -> R.string.unified_offline_translation
    "Translation access expired or was withdrawn." -> R.string.unified_translation_withdrawn
    "Couldn’t load this translation." -> R.string.unified_translation_transport_failure
    "This translation isn’t verified for this edition." ->
        R.string.unified_translation_mapping_unverified
    "Matched in search" -> R.string.unified_matched_in_search
    "From another verified edition" -> R.string.unified_fallback_source
    "Multiple assessments" -> R.string.unified_multiple_assessments
    "No assessment supplied" -> R.string.unified_no_assessment
    "Verifying source" -> R.string.native_15a7460d7712
    "Describe a meaning, wording, or attribution concern. Reports are private and are not votes or ratings." -> R.string.native_004e9ce2b80f
    "Save username" -> R.string.native_00cb857374a6
    "Start a new suggestion" -> R.string.native_03c47f10db6d
    "Export your profile, preferences, Saved items, folders, reading progress, and your own contributions as JSON." -> R.string.native_099cd53b4147
    "Add one to three source links or files. Evidence stays private while checked." -> R.string.native_0ab48e787f8a
    "Close settings" -> R.string.native_0ccfef828950
    "Sign in from Settings to suggest a translation with evidence." -> R.string.native_102b5d6815d5
    "Done" -> R.string.native_11a6767d5674
    "AI translation…" -> R.string.native_12d8c4057f56
    "Save" -> R.string.native_1509f561f241
    "The private files were removed before processing. You can start a new suggestion." -> R.string.native_161faa795821
    "EDIT" -> R.string.native_18a0c098c7fb
    "Cancel" -> R.string.native_19766ed6ccb2
    "Bookmark" -> R.string.native_1bac4007880b
    "Private reason" -> R.string.native_1ddc2d9a1a21
    "Avatar is set by your sign-in method." -> R.string.native_21d749165449
    "VOLUMES" -> R.string.native_258de606097f
    "Share" -> R.string.native_29887a5ff984
    "Processing evidence. Your suggestion stays private and has not been reviewed or published." -> R.string.native_2f4412f8bb6a
    "Send me a hadith every day" -> R.string.native_30b8238e7f5b
    "Forgot password?" -> R.string.native_30c1d8d3e912
    "Cancel upload" -> R.string.native_326d9c957d5a
    "Time" -> R.string.native_33b93476cf59
    "Could not open this collection" -> R.string.native_3740fd6cbdff
    "Clear temporary cache" -> R.string.native_3bad88c3376c
    "Suggest translation" -> R.string.native_3c707d34de67
    "Sign in to receive the daily hadith on this device." -> R.string.native_3ea7835d6d78
    "Contents" -> R.string.native_437aea62a5bd
    "Delete draft" -> R.string.native_46495379257b
    "Text layers" -> R.string.native_4814c85aa23d
    "The file contains only your portable data. You must be signed in; an expired session signs you in again first." -> R.string.native_483dc4ca0c62
    "Sign out" -> R.string.native_48f0d3d397d4
    "No %1\$s translation is available yet." -> R.string.native_49103f50966a
    "Search" -> R.string.native_49c266baaaa7
    "Reference: %1\$s" -> R.string.native_4dc42835fbc3
    "Hadithly Pro is active" -> R.string.native_4f543e452064
    "Remove and don't ask again" -> R.string.native_4fa960716706
    "Sign in to see your subscription. Purchases stay attached to your Hadithly account across devices." -> R.string.native_50deba1f29ea
    "Evidence expired" -> R.string.native_51da6060f286
    "No matches in Sunnah.now English text." -> R.string.native_540ec6e92d83
    "No English translation available yet." -> R.string.native_5457393ebfcc
    "Select again" -> R.string.native_5474755405da
    "OK" -> R.string.native_565339bc4d33
    "A quiet reader for the seven major hadith collections. Arabic text is licensed from its sources; AI translations are always labeled." -> R.string.native_58d330f27985
    "Opening %1\$s…" -> R.string.native_5a22ad9780f1
    "Account deletion failed" -> R.string.native_5d69219595e8
    "Close contents" -> R.string.native_5f8fefc620cb
    "AI translation unavailable · retry" -> R.string.native_61c2709f9d99
    "End of page" -> R.string.native_63624455a1b0
    "Usernames start with a letter and use letters, numbers, and underscores." -> R.string.native_657e34fbabb2
    "Report sent privately" -> R.string.native_6a77e7691626
    "Add image or PDF" -> R.string.native_6aeba22b0308
    "Passwords do not match." -> R.string.native_6c6e178ad2a8
    "Go" -> R.string.native_6cc8519b9158
    "Licenses" -> R.string.native_6d5d90047973
    "No eligible hadith is cached yet" -> R.string.native_6ef998ee12f7
    "First name" -> R.string.native_702ef921ed1d
    "At least one layer stays visible." -> R.string.native_709e31254bdd
    "Suggest a translation" -> R.string.native_71223a24948d
    "or" -> R.string.native_7175517a370b
    "At least one text layer stays visible." -> R.string.native_71c7158ec4ea
    "Settings" -> R.string.native_74a883a037bc
    "Back" -> R.string.native_76900f1bfd16
    "HTTPS source link" -> R.string.native_76a282009ba8
    "Bookmarks & Notes" -> R.string.native_77889b3bab7e
    "Create account" -> R.string.native_798ca2ce18bf
    "Last name" -> R.string.native_7b4888049459
    "Delete account and data" -> R.string.native_7b503321357a
    "Write a private note…" -> R.string.native_7d94fc6f0852
    "Close" -> R.string.la2_close
    "Open a collection in the Library and Today will prepare one from verified content." -> R.string.native_82095f5cb9a4
    "Evidence received; awaiting checks." -> R.string.native_82c66ec1be55
    "Choose location" -> R.string.native_83bbbb83cfbe
    "Pause" -> R.string.native_858e4ba7a29f
    "Today's hadith could not load" -> R.string.native_8809dd9048f8
    "How offline works" -> R.string.native_892ffa345a39
    "Sign in to export your synced data. Guest data never leaves this device." -> R.string.native_8ba1f434afb9
    "You can undo this action from the message at the top." -> R.string.native_8e3a83b3d254
    "Downloads: %1\$s · Free: %2\$s" -> R.string.native_8f6ca5461ed2
    "Manage subscription" -> R.string.native_9041c6aa2c3d
    "Active" -> R.string.native_92340695899b
    "Nothing saved here yet." -> R.string.native_9361eac22a4e
    "Retry" -> R.string.native_942087cc2d41
    "Include the collection and hadith number." -> R.string.native_9449e60a6bd1
    "Open device storage" -> R.string.native_96b3b31d45ab
    "Arabic type" -> R.string.native_96be15d18327
    "Evidence checks complete" -> R.string.native_98770753608c
    "Retry evidence" -> R.string.native_9c2816aadb36
    "Collections" -> R.string.native_9f9feade761d
    "Offline" -> R.string.native_a1794783aab7
    "Search is unavailable offline." -> R.string.native_a1a6ea9533fa
    "Bringing today's hadith…" -> R.string.native_a4194ff09706
    "By meaning" -> R.string.native_f9a00edd1208
    "Search downloaded text" -> R.string.native_7dd48750a7fe
    "Download this collection to search its text." -> R.string.native_7e706061399a
    "Find a word, phrase, or printed number." -> R.string.native_72a68ca0d46f
    "Search English text" -> R.string.native_b01111be1821
    "Base Arabic files plus a translation pack for your language. Every file is checksummed and licensed before it activates. The previous copy stays readable until the replacement and your saved positions check out." -> R.string.native_b5a1c683ff49
    "Sunnah.now English text" -> R.string.native_b67dee925588
    "Save name" -> R.string.native_b7297226fd1f
    "Use a different email" -> R.string.native_b7337027ef1f
    "Withdraw suggestion" -> R.string.native_b7bd92f57552
    "Clearing never deletes bookmarks, favorites, notes, reading progress, or downloaded collections." -> R.string.native_b7d74756ff3b
    "Resend code" -> R.string.native_b97457409ab5
    "Your suggestion remains private. Withdraw it and submit different evidence if needed." -> R.string.native_b9c98d6ecdf1
    "Hadith number" -> R.string.native_bdd5c6b7f515
    "Hadithly ships versioned offline collections: a base Arabic dump plus translation packs, each checksummed and licensed. Downloads validate before activating and keep your Saved items and reading positions intact. Deleting a download removes files only — your bookmarks, notes, and positions stay." -> R.string.native_bf948705a783
    "Sign in" -> R.string.native_bfd402b2f6f3
    "Update" -> R.string.native_c1c1009d3f37
    "Searching…" -> R.string.native_c31723ab3302
    "Remove" -> R.string.saved_remove
    "Grounding citations" -> R.string.native_c4bbcbb7a6a7
    "Wi-Fi only" -> R.string.native_ca99bb9196aa
    "Sources" -> R.string.e3_sources
    "Type above to search the English text." -> R.string.native_d0dc72eadb20
    "Resume" -> R.string.native_d640c7421da0
    "Download" -> R.string.native_d6eafe823591
    "Try again" -> R.string.native_d8b8392e2c54
    "Note" -> R.string.native_d8da2c49df39
    "See Hadithly's total device storage from the system settings page." -> R.string.native_d96ad3ca286c
    "Sign in with a code instead" -> R.string.native_d9a85e0a70d8
    "Name" -> R.string.native_dcd1d5223f73
    "Remove saved item?" -> R.string.saved_remove_title
    "%1\$s pt" -> R.string.native_de60e9e3043d
    "Add link" -> R.string.native_dfe9ca4d0f96
    "Download translation" -> R.string.native_e05372bd9e28
    "Copy" -> R.string.native_e21f935f11d7
    "Username" -> R.string.native_e3b89e9d33f8
    "Reading as a guest" -> R.string.native_e820440bb043
    "Temporary cache" -> R.string.native_ec0c8dea1a19
    "Checking…" -> R.string.native_ec963ffc911b
    "Export your data?" -> R.string.native_ecdba5aa3ba4
    "Your data" -> R.string.native_ee5ef73aae18
    "Report translation" -> R.string.native_f038ae10080f
    "Offline collections" -> R.string.native_f5a77522b1ba
    "Everything you need to read works without an account. Sign in to carry your bookmarks, favorites, and notes across devices." -> R.string.native_fa8a45b3662d
    "Applies across the app. The reader previews each theme live." -> R.string.native_ff6c3270c09d
    "Loading…" -> R.string.native_ba3bbbe10d8b
    "Loading page" -> R.string.native_91bf928d3527
    "Loading reading progress" -> R.string.native_dacaf10d67cb
    "Loading saved items" -> R.string.native_ff5b3391a8bb
    "Saved items could not load" -> R.string.native_5499da335be2
    "Loading subscription" -> R.string.native_af0a04c700a8
    "Subscription details could not load" -> R.string.native_6333ae18362e
    "Reader appearance" -> R.string.native_b226874c014f
    "Text size" -> R.string.native_d68761cc1eb2
    "Preview" -> R.string.native_324b134f57c7
    "Automatic translation" -> R.string.native_2981c4cfc618
    "Translate missing text automatically, within your allowance. Turn off to translate on request." -> R.string.native_5423d44a5cf5
    "Touch and hold a hadith to bookmark, add a note or share." -> R.string.native_fa05769818e1
    "Dismiss hint" -> R.string.native_279166910494
    "Sync bookmarks and notes across devices." -> R.string.native_9ad22124e012
    "Translation sources" -> R.string.e3_translation_sources
    "No translation yet" -> R.string.native_4a4cd514fe4b
    "Translation couldn’t finish" -> R.string.native_2f5022ad8edc
    "Translation temporarily unavailable" -> R.string.native_ca64b6451ae0
    "Translation allowance used" -> R.string.native_a42c1535d011
    "Existing translations are still available." -> R.string.native_243fba2c148c
    "Sign in from Settings to translate this hadith." -> R.string.native_32735d17694d
    "Translate" -> R.string.native_8fe147696fbf
    "See plans" -> R.string.native_d989893356ee
    "Preparing translation…" -> R.string.native_2d8e5d8cbd80
    "%1$@ of %2$@ translations left" -> R.string.native_0dce590c7d31
    "Try again %@" -> R.string.native_7dcb57998fb9
    "No reading in this language is available yet." -> R.string.native_7e8170072c4e
    "Choose another language" -> R.string.native_1c746ab84cb5
    "Reading could not load" -> R.string.native_4843ce39f2af
    "Original source" -> R.string.native_fdf375c74f9a
    "AI translation" -> R.string.native_0664919185ad
    "Translation source" -> R.string.native_4ba5c6645965
    "A first reading" -> R.string.native_b36c60cec0e0
    "Today's hadith" -> R.string.native_cb3d1f6647e3
    "No external sources were cited for this translation." -> R.string.native_f911dbe90e58
    "This translation was generated by AI (%@). It is not an authoritative rendering; verify important meanings against a qualified source." -> R.string.native_a6e3a22758a8
    "Google sign-in opens in your browser and returns here." -> R.string.native_da68e1baec08
    "Your daily reading" -> R.string.native_459d0f50351d
    "Today’s hadith is not available yet. Choose a collection below to keep reading." -> R.string.native_7e4dd3540ed0
    "Not started" -> R.string.native_ba35f0c47d86
    "Hadith %1\$@ of %2\$@" -> R.string.native_60e6d46736d7
    "Complete" -> R.string.native_143b270a3260
    "Position unavailable" -> R.string.native_fefb28790fd7
    "Progress unavailable" -> R.string.native_563b460c3f26
    "About & legal" -> R.string.settings_about_legal
    "All folders" -> R.string.native_226fd0e51f77
    "Appearance" -> R.string.settings_appearance
    "Arabic text" -> R.string.settings_visibility_arabic
    "Arabic type size" -> R.string.settings_arabic_type_size
    "Automatic" -> R.string.direction_automatic
    "Bookmark removed" -> R.string.saved_bookmark_removed
    "Bookmark, favorite, or add a note while reading to keep a hadith here." -> R.string.saved_empty_message
    "Choose your language" -> R.string.onboarding_choose_language_title
    "Confirm before removing saved items" -> R.string.saved_confirm_removal
    "Continue" -> R.string.action_continue
    "Continue reading" -> R.string.native_66e7853ca34f
    "Daily hadith" -> R.string.app_daily_hadith
    "Delete folder" -> R.string.saved_delete_folder
    "Delete note" -> R.string.saved_delete_note
    "Favorite removed" -> R.string.saved_favorite_removed
    "Help & support" -> R.string.settings_help_support
    "Hide hadith preview" -> R.string.saved_hide_preview
    "Left to right" -> R.string.direction_left_to_right
    "Move to folder" -> R.string.saved_move_folder
    "No folder" -> R.string.saved_no_folder
    "Note deleted" -> R.string.saved_note_deleted
    "Notifications" -> R.string.settings_notifications
    "Offline storage" -> R.string.settings_offline_storage
    "Optional. Sends redacted failures and build information to Sentry. No reading text or account details. Reports expire after 30 days. Turning off clears pending reports on this device." -> R.string.diagnostics_privacy
    "Privacy & data" -> R.string.settings_privacy_data
    "Profile" -> R.string.settings_profile
    "Reading" -> R.string.native_463816d07097
    "Reading & type" -> R.string.settings_reading_type
    "Reading direction" -> R.string.settings_reading_direction
    "Right to left" -> R.string.direction_right_to_left
    "Saved" -> R.string.saved_title
    "Send crash reports" -> R.string.diagnostics_consent
    "Show hadith preview" -> R.string.saved_show_preview
    "Subscription" -> R.string.settings_subscription
    "Translation" -> R.string.settings_visibility_translation
    "Undo" -> R.string.saved_undo
    "You can change this any time in Settings." -> R.string.onboarding_choose_language_subtitle
    "e3.community_sources_message" -> R.string.e3_community_sources_message
    "e3.consent" -> R.string.e3_consent
    "e3.contributor_label" -> R.string.e3_contributor_label
    "e3.exception" -> R.string.e3_exception
    "e3.exception_message" -> R.string.e3_exception_message
    "e3.published" -> R.string.e3_published
    "e3.published_message" -> R.string.e3_published_message
    "e3.rejected" -> R.string.e3_rejected
    "e3.rejected_message" -> R.string.e3_rejected_message
    "e3.report_saved_detail" -> R.string.e3_report_saved_detail
    "e3.reviewing" -> R.string.e3_reviewing
    "e3.reviewing_message" -> R.string.e3_reviewing_message
    "e3.unavailable" -> R.string.e3_unavailable
    "e3.unavailable_message" -> R.string.e3_unavailable_message
    "e3.waiting" -> R.string.e3_waiting
    "e4.appeal" -> R.string.e4_appeal
    "e4.appeal_error" -> R.string.e4_appeal_error
    "e4.appeal_processing" -> R.string.e4_appeal_processing
    "e4.appeal_reason" -> R.string.e4_appeal_reason
    "e4.appeal_resolved" -> R.string.e4_appeal_resolved
    "e4.appeal_window" -> R.string.e4_appeal_window
    "e4.revoked" -> R.string.e4_revoked
    "e4.revoked_message" -> R.string.e4_revoked_message
    "q1.generate" -> R.string.q1_generate
    "q1.remaining" -> R.string.q1_remaining
    "q1.retry_at" -> R.string.q1_retry_at
    "q2.devices" -> R.string.q2_devices
    "q2.manage" -> R.string.q2_manage
    "q2.quota" -> R.string.q2_quota
    "q2.wait" -> R.string.q2_wait
    "Create" -> R.string.saved_create
    "Create saved folder" -> R.string.saved_create_folder
    "Folder name" -> R.string.saved_folder_name
    "New folder" -> R.string.saved_new_folder
    "Saved folders" -> R.string.native_c3f1f692d679
    "Remove bookmark" -> R.string.native_b4836106f489
    "Remove favorite" -> R.string.native_5bc0aa08d678
    "Folder %@ deleted" -> R.string.saved_folder_deleted
    "Jump to hadith number" -> R.string.native_235f71ee67ab
    "Enter a hadith number like 57 or 4.5." -> R.string.native_c6e7ce247beb
    "Jump to a hadith number, e.g. 57." -> R.string.native_562f06676a2c
    "Volumes" -> R.string.native_53a480e304c0
    "Share basic app statistics to help improve Hadithly. Your reading text, notes and account details are never included. Turning this off clears pending statistics." -> R.string.native_fba6263be0f6
    "Crash reports help us fix problems. They never include your reading text, notes or account details. Turning this off clears pending reports on this device." -> R.string.native_ee2e3b7fe3e2
    "Policies" -> R.string.native_d3ad1f1f8c9c
    "Download your profile, settings, saved items, folders, reading progress and contributions. Guest data stays on this device." -> R.string.native_2ffb8f52f5a9
    "la2.usage" -> R.string.la2_usage
    "Privacy Policy" -> R.string.native_506ff3946215
    "Terms of Use" -> R.string.native_12a0015fa322
    "How deletion works" -> R.string.native_c79509dcb6e9
    "AI translations are labeled and may contain errors. Source details appear when available." -> R.string.native_1023845bcf1b
    "Reader settings" -> R.string.native_b079c84f2b8b
    "Arabic" -> R.string.native_bafb66f32cd7
    "Arabic font" -> R.string.native_c0de41db567b
    "Arabic type preview" -> R.string.native_c74978a37927
    "Translation type size" -> R.string.native_a3d74fbb5612
    "Use a separate reader appearance" -> R.string.native_00b394d2c9c4
    "When off, the reader follows app appearance." -> R.string.native_b5e18946b85c
    "Smaller type" -> R.string.native_7947ab560e18
    "Larger type" -> R.string.native_479286af6c73
    "System" -> R.string.native_6725e7bbcd28
    "Light" -> R.string.native_dbcd5e7bb7a0
    "Dark" -> R.string.native_60acc53f13a5
    "Paper" -> R.string.native_35045eff549e
    "App appearance" -> R.string.native_46821f0b7acc
    "%@ pt" -> R.string.native_2ccb1be6d319
    "Add note" -> R.string.native_63565c0485fe
    "Edit note" -> R.string.native_299e604ccff3
    "Open in reader" -> R.string.native_4c546858a6a6
    "Show Library list" -> R.string.native_86524e24e26a
    "Show Library grid" -> R.string.native_fea264d716d3
    "Bookmarked" -> R.string.native_aa69cfa701a6
    "Favorited" -> R.string.native_86f5562ff32e
    "Has note" -> R.string.native_5bfefd244c17
    "Saved filter" -> R.string.native_47ce7f7fb0dd
    "Saved item actions" -> R.string.native_642030cddde8
    "Shows source details" -> R.string.native_94be6a7413a9
    "Opens this hadith in the reader" -> R.string.native_183b1d17b908
    "Opens this folder. Long press for folder actions." -> R.string.native_cfca7a6fc552
    "Continue with Apple" -> R.string.native_340ac4c3fd1f
    "Continue with Google" -> R.string.native_cce937e89144
    "Keep reading as a guest" -> R.string.native_e60c048be6a6
    "Email or username" -> R.string.native_2a347f1933d4
    "Password" -> R.string.native_e7cf3ef4f17c
    "Repeat password" -> R.string.native_b74070f90e8c
    "New password" -> R.string.native_3dd9df4441fb
    "Evidence upload progress" -> R.string.native_a9ebb3cce9a6
    "Processing evidence" -> R.string.native_c0c4fe024690
    "Proposed translation" -> R.string.native_a2d52ca90888
    "Export after device check" -> R.string.native_d31378346c4b
    "FAQ & guides" -> R.string.native_c00e66e2395d
    "Contact support" -> R.string.native_814f4ed2d5bd
    "Report a translation issue" -> R.string.native_5221d9b4843b
    "Share Hadithly" -> R.string.native_399914d1ad28
    "Folder" -> R.string.native_74ccd4330384
    "No collections available" -> R.string.native_79ffdedd4cc0
    "No results" -> R.string.native_a43619f32117
    "Search is unavailable" -> R.string.native_ca3f2b79e2c1
    "Search this collection" -> R.string.native_24987507acda
    "Start of page" -> R.string.native_e1b6f1196ef1
    "Open app settings" -> R.string.native_df2cdb48632f
    "Pro is active for this account" -> R.string.native_34afebd0f332
    "Share export file" -> R.string.native_a8103c04d748
    "Legal" -> R.string.native_4787eaf7c938
    "Unverified" -> R.string.native_33c8e8de41c3
    "Email" -> R.string.native_969ccbd3cf63
    "Verification code" -> R.string.native_3ee75029c70e
    "Add to favorites" -> R.string.native_7f3c0782afd7
    "By continuing, you agree to our %1\$@. Read our %2\$@." -> R.string.native_legal_placeholder
    "You can undo this action from the message below." -> R.string.saved_remove_message
    "Carry your bookmarks and notes across devices." -> R.string.native_1d4f1035e674
    "Check your email" -> R.string.native_7732287944e2
    "Choose a new password" -> R.string.native_833b8512168f
    "Continue with email" -> R.string.native_8c99a08652d2
    "Create your account" -> R.string.native_9e709348f582
    "Reset your password" -> R.string.native_59fa4379be1f
    "Send code" -> R.string.native_66a5b4090d14
    "Set new password" -> R.string.native_6ee6d9db4278
    "Sign in with your email or username." -> R.string.native_a7b099976a02
    "Verify" -> R.string.native_eea2745e2867
    "We'll send a code to your email address." -> R.string.native_20643ec400c0
    "We'll send a six-digit sign-in code." -> R.string.native_fbb9f4cfc680
    "Welcome back" -> R.string.native_6621249514b7
    "What's your email?" -> R.string.native_71da039c290f
    "Enter the code we sent to %@." -> R.string.native_ecf41b32aac1
    "Enter the code sent to %@ and your new password." -> R.string.native_8983aa13bee3
    "Include the collection and hadith number" -> R.string.native_fad91b01d03b
    "page" -> R.string.native_3660315a9af3
    "volume" -> R.string.reader_volume_pill_suffix
    "Page %1\$@" -> R.string.native_482a6cdaa409
    "Page %1\$@ of %2\$@" -> R.string.native_8b9ffadf4985
    "Volume %1\$@ of %2\$@" -> R.string.native_2eb7a0c86071
    "Previous page" -> R.string.native_1208ec01f223
    "Next page" -> R.string.native_c08ac736a5e2
    "Previous page, %1\$@" -> R.string.native_3fe5c60e33ce
    "Next page, %1\$@" -> R.string.native_ead66af2903d
    "Show reader controls" -> R.string.native_2e0e724ea48c
    "Hide reader controls" -> R.string.native_6f21989e4e53
    "Volume %lld" -> R.string.reader_volume_title
    "Delete account permanently?" -> R.string.native_eeb9423c79ba
    "This removes your synced bookmarks, favorites, notes, reading progress, submissions, and sign-in. It cannot be undone." -> R.string.native_67b48f7a2b18
    "Your App Store subscription is separate: deleting your Hadithly account does not cancel it. Manage or cancel it in your Apple Account subscriptions first if you do not want to keep paying." -> R.string.native_fd2c53986113
    "Your Play Store subscription is separate: deleting your Hadithly account does not cancel it. Manage or cancel it in your Google Play subscriptions first if you do not want to keep paying." -> R.string.native_c569fb27d547
    "Evidence" -> R.string.native_03867aea70ac
    "Waiting for upload" -> R.string.native_b99e63e52398
    "Checking upload" -> R.string.native_01f768539483
    "Waiting for safety checks" -> R.string.native_21a6f4374e26
    "Waiting for source checks" -> R.string.native_d95d127e8a1f
    "Evidence status unavailable" -> R.string.native_ad0033122f6d
    "Evidence cannot be used" -> R.string.native_4761bd4f5310
    "Evidence processing failed" -> R.string.native_6fa460e75faa
    "Remove %1\$@" -> R.string.native_86a053fe90ee
    "%1\$@, Sunnah.now English text" -> R.string.native_0ba76ea2a8ee
    "Current hadith %1\$@" -> R.string.native_f722b046be62
    "model unavailable" -> R.string.native_9bbe267eee43
    "Current hadith" -> R.string.native_e03c8e3bc5f0
    "Sunnah.now English (%@)" -> R.string.native_f97dc29342bb
    "This action could not be completed. Please try again." -> R.string.native_e649544b2c18
    "The password is incorrect. Try again or reset it." -> R.string.native_bc51292ade1f
    "That code is incorrect. Try again." -> R.string.native_3ae6238bbdba
    "This code has expired. Request a new one." -> R.string.native_14b8a6a1513f
    "Use a longer password." -> R.string.native_c8963885a92e
    "Choose a stronger password." -> R.string.native_148022f301c0
    "Choose a different password. This one appears in a data breach." -> R.string.native_70b7249272c4
    "An account already uses that email or username. Try signing in." -> R.string.native_2b73b51f1f4e
    "Too many attempts. Wait a moment and try again." -> R.string.native_c89b2e83fcbe
    "Check your connection and try again." -> R.string.native_481859b689b0
    "This session expired. Please start again." -> R.string.native_2e1f26571187
    "Another sign-in step is required. Use another sign-in method." -> R.string.native_a8344c74d8b7
    "No account found for that identifier. Create an account first." -> R.string.native_60674257fc54
    "This code was already used. Please request a new one." -> R.string.native_ea0752e5687d
    "As-salamu alaykum" -> R.string.native_0a5150029cc7
    "As-salamu alaykum, %@" -> R.string.native_abbb755ac1ef
    "All" -> R.string.saved_all
    "Bookmarks" -> R.string.saved_bookmarks
    "Favorites" -> R.string.saved_favorites
    "Notes" -> R.string.saved_notes
    "Nothing saved yet" -> R.string.saved_empty_title
    "No bookmarks yet" -> R.string.native_dac0e576bdef
    "No favorites yet" -> R.string.native_95c91385659e
    "No notes yet" -> R.string.native_a092ad6b8be0
    "Hold a hadith while reading to bookmark it, favorite it, or add a note." -> R.string.native_43fded2224ed
    "Hold a hadith and choose Bookmark to keep your place here." -> R.string.native_8d2542a48de4
    "Hold a hadith and choose Favorite to find it here." -> R.string.native_7dd1e36d2bc3
    "Hold a hadith and choose Add note to keep your thoughts here." -> R.string.native_117d7d125729
    "Preview unavailable. Tap to retry." -> R.string.saved_preview_retry
    "You can undo this action for five seconds from the message at the bottom." -> R.string.saved_removal_undo_message
    "This folder is empty" -> R.string.native_3043f9fa4d31
    "Move saved hadiths into this folder from their menu." -> R.string.native_d251a8332a0e
    "Name saved." -> R.string.native_555c2551ec77
    "Could not save your name. Please try again." -> R.string.native_0facc6aa83d5
    "Usernames need at least 3 characters." -> R.string.native_d6e623ac7380
    "Username saved." -> R.string.native_c3d0112b1713
    "That username is not available." -> R.string.native_a78d77ebb496
    "Temporary cache cleared." -> R.string.native_8056d31c4182
    "Deleted the %@ files. Your saved items and positions stay." -> R.string.native_034bb5f1d067
    "Not downloaded" -> R.string.native_5569a4e0a4ce
    "Waiting to download…" -> R.string.native_1573e614813b
    "Downloading… %lld%%" -> R.string.native_1be1bfcc2db0
    "Paused — resumes where it stopped." -> R.string.native_6a28117a6b2c
    "Checking the file…" -> R.string.native_9fd57213b23b
    "Downloaded" -> R.string.native_f0b0738f75b8
    "update available" -> R.string.native_a193f8190f89
    "translation outdated" -> R.string.native_8181e7405f85
    "%@ translation available" -> R.string.native_a437a82b8990
    "Needs Hadithly %@ or newer." -> R.string.native_211cd35d567e
    "You're offline. Showing your downloaded content." -> R.string.native_27f3dca76cba
    "Could not check for updates. Your downloads keep working offline." -> R.string.native_9e1f197ad752
    "Pick a translation language first." -> R.string.native_8f8cecdaca26
    "No offline file is published for this collection yet." -> R.string.native_6d9f1e03a704
    "Update Hadithly to download this collection." -> R.string.native_fe0786458526
    "The server offers an older file than your installed copy. Your copy stays active." -> R.string.native_c9f3c1ce7dba
    "Not enough storage: need %@, %@ free." -> R.string.native_f888f0384426
    "You're offline. Reconnect and retry — your installed copy still works." -> R.string.native_a1835fe5b324
    "Could not reach the server. Try again when you are online." -> R.string.native_e0ab905c4257
    "The download link is invalid. Try again." -> R.string.native_199185e21e5b
    "The download was interrupted. Your installed copy still works." -> R.string.native_803ecf06d728
    "The new file is missing %lld of your saved hadiths. Your copy stays active." -> R.string.native_036ea3c2e64b
    "The file failed its checksum. Your installed copy still works." -> R.string.native_1ad300dda173
    "This file needs a newer Hadithly. Update the app and try again." -> R.string.native_b3e1f11052f4
    "This translation does not match the installed Arabic file." -> R.string.native_5fb1ab56889b
    "This file's license could not be verified." -> R.string.native_4e46b5060c34
    "This file failed validation. Your installed copy still works." -> R.string.native_0036733fa321
    "Download failed." -> R.string.native_22edbe1fbf15
    "Could not read that photo." -> R.string.native_b8ee348d475f
    "Profile photo updated." -> R.string.native_8df1b37d7485
    "Could not update your photo. Please try again." -> R.string.native_a522262150fb
    "Export is unavailable right now." -> R.string.native_ca70de723b2b
    "Export cancelled: device check did not pass." -> R.string.native_18885decd18a
    "Export failed. Please try again." -> R.string.native_b3fd59293017
    "Export saved. Saved items: %lld. Reading positions: %lld." -> R.string.native_866149828181
    "Use your original Hadithly account to finish or restore this purchase." -> R.string.native_ba45fbd4965b
    "Sign in to your Hadithly account before purchasing or restoring." -> R.string.native_cabfb05e7965
    "Plans could not be loaded. Try again." -> R.string.native_62b98d8b7580
    "No subscription plans are available right now." -> R.string.native_22c5a063d631
    "Purchase could not be completed. Try again." -> R.string.native_c8496fa28c59
    "Restore failed. Use the original Hadithly account and store account, then try again." -> R.string.native_92fdb74afecf
    "No active Hadithly+ purchase was found for this Hadithly account. " +
        "Use the account that purchased Hadithly+." -> R.string.native_11825b8342af
    "No active Pro purchase was found for this Hadithly account. Use the account that purchased Pro." -> R.string.native_11825b8342af
    "Your subscription could not be checked. Try Restore purchases again shortly." -> R.string.native_76d71b7e58ff
    "Purchase state could not be read. Contact support; reading remains available." -> R.string.native_ccc99c31e5d2
    "Subscriptions are not configured for this build." -> R.string.native_8f225162c5a6
    "Notifications are not allowed in system settings." -> R.string.native_8c35068a83c2
    "Registering this device…" -> R.string.native_a5301f62f31c
    "This device is registered." -> R.string.native_6fae3dfb454b
    "Could not save notification settings." -> R.string.native_543b256ddc64
    "Could not register this device. Check your connection and try again." -> R.string.native_036f9512f597
    "Choose no more than three evidence items." -> R.string.native_b7c6d1d0fa20
    "Each file must be 10 MB or smaller." -> R.string.native_5ed9f28d77f4
    "Choose a JPEG, PNG, WebP, or PDF." -> R.string.native_e786c341c703
    "Select this file again to retry the upload." -> R.string.native_792abfe7e9b8
    "Evidence could not be submitted. Please retry." -> R.string.native_8739873a8669
    "Upload paused. Retry when you are ready." -> R.string.native_dd583b3d0c06
    "Enter an HTTPS source link without a username or password." -> R.string.native_98bd5a460fdb
    "This draft could not be loaded. Retry after the connection returns." -> R.string.native_f983f16dffba
    "Evidence status is unavailable. Try again when connected." -> R.string.native_5eb9f3a3450e
    "Evidence could not be retried right now." -> R.string.native_64c5c59d8d4e
    "Could not withdraw this suggestion." -> R.string.native_545610d5c266
    "Could not delete this draft." -> R.string.native_be54b4b25c7a
    "Sign in again to upload evidence." -> R.string.native_108342f648f2
    "Upload endpoint is unavailable." -> R.string.native_0a72668f5d1f
    "Could not add this file." -> R.string.native_0a2632d6ec98
    "Delete download" -> R.string.native_15c7d5fc55c7
    "Preparing…" -> R.string.native_5d1fa38bcf0d
    "Restoring…" -> R.string.native_5a4918e0201c
    "Deleting…" -> R.string.native_43b5894c3e4e
    "Sending…" -> R.string.native_b8ed5279e897
    "Export my data" -> R.string.native_fddb7f9c69fe
    "Submit with evidence" -> R.string.native_a23a24484b10
    "Retry evidence upload" -> R.string.native_5ddb26291449
    "Send private report" -> R.string.native_b74e53451109
    "View profile, picture, and name" -> R.string.native_5d5c3f64367e
    "On" -> R.string.native_130011756125
    "Off" -> R.string.native_ca7981b46ecf
    "Show less" -> R.string.native_94ea9b1d33a0
    "Read more" -> R.string.native_83b794145c0c
    "Free" -> R.string.native_f411a1fb6275
    "Pro trial", "Hadithly+ trial" -> R.string.native_4324e45c8fce
    "Account" -> R.string.native_7e1b0d5641f2
    "Confirm it is you before exporting your data." -> R.string.native_babf2e231130
    "Notifications are not configured for this build." -> R.string.native_8feb4f467a2d
    "la2.restore" -> R.string.la2_restore
    "Hadith" -> R.string.native_7c0687eee9a4
    "Add bookmark" -> R.string.native_b5255f4dadf0
    "Not bookmarked" -> R.string.native_85274c1bb397
    "Bookmark %@" -> R.string.native_0c7230d914bf
    "Bookmark current hadith" -> R.string.native_d374d9f1feb4
    "Bookmark positioned hadith" -> R.string.native_644f142a1e34
    "Remove bookmark for positioned hadith" -> R.string.native_a93ab5779049
    "Expand chapters in %@" -> R.string.native_efb40625e113
    "Collapse chapters in %@" -> R.string.native_5ef45beba417
    "Volumes and chapters" -> R.string.native_6ec2652bc24c
    "Your private saved reading" -> R.string.native_086fccaefc56
    "Type, appearance, and text" -> R.string.native_f2e27a5a504b
    "This page" -> R.string.native_ebf2023c7ca0
    "Positioned hadith" -> R.string.native_d8a1f2dac6b3
    "Close reader" -> R.string.native_99a9610178ce
    "Close reader menu" -> R.string.native_2c1364b40d55
    "Open reader menu" -> R.string.native_92885473ab8f
    "Sahih" -> R.string.native_25cc13987a9c
    "Hasan" -> R.string.native_003925188bc7
    "Daif" -> R.string.native_18c060b336af
    "Library" -> R.string.native_dc20b3d5d2cd
    "Support" -> R.string.native_be91940b79f4
    "%1\$@ hadith · %2\$@" -> R.string.native_0a7d4ed72060
    "%1\$@ collection scope · %2\$@" -> R.string.native_483c235d8e7c
    "Authenticity not verified · %@" -> R.string.native_70958858fdfc
    "Page turn" -> R.string.native_aa05517ef9d1
    "Slide" -> R.string.native_6bb4c1177681
    "Fast Fade" -> R.string.native_827deb019d72
    "Translation Font" -> R.string.native_897e039baa99
    "Translation Language" -> R.string.native_1e72c162a87d
    "Start of volume" -> R.string.native_c4e9f951bb4c
    "Expanded" -> R.string.native_e72d5d8d0b16
    "Collapsed" -> R.string.native_b322b65227bc
    "System Serif" -> R.string.native_ddde261f3959
    "Monospace" -> R.string.native_64c223c2036f
    "Reset" -> R.string.native_daee7606b339
    "Bold text" -> R.string.native_235024e00fcf
    "Match device" -> R.string.native_5e4aca65d4a4
    "Match surroundings" -> R.string.native_a81a9c171186
    "Customize" -> R.string.native_c5276e27afba
    "Show on page" -> R.string.native_333d83a46059
    "Translation coverage" -> R.string.native_3d73481973ad
    "Published" -> R.string.native_2ef42ec21d93
    "Missing" -> R.string.native_6be36ca49ee8
    "Not measured" -> R.string.native_040f7884d3b5
    "Installed editions only" -> R.string.native_ddd64032da29
    "AI and missing coverage are not measured yet." -> R.string.native_616a1367be8c
    "Coverage unavailable" -> R.string.native_0a02c301535c
    "Collection actions" -> R.string.native_06a9e89d2ef3
    "Manage downloads" -> R.string.native_db077d9d40ed
    "Removing Arabic also removes all downloaded translations for this edition." ->
        R.string.native_a19be0d43434
    else -> null
}

internal val runtimeCopyKeys = listOf(
    "Could not read that photo.",
    "Profile photo updated.",
    "Could not update your photo. Please try again.",
    "Export is unavailable right now.",
    "Export cancelled: device check did not pass.",
    "Export failed. Please try again.",
    "Export saved. Saved items: %lld. Reading positions: %lld.",
    "Use your original Hadithly account to finish or restore this purchase.",
    "Sign in to your Hadithly account before purchasing or restoring.",
    "Plans could not be loaded. Try again.",
    "No subscription plans are available right now.",
    "Purchase could not be completed. Try again.",
    "Restore failed. Use the original Hadithly account and store account, then try again.",
    "No active Hadithly+ purchase was found for this Hadithly account. Use the account that purchased Hadithly+.",
    "No active Pro purchase was found for this Hadithly account. Use the account that purchased Pro.",
    "Your subscription could not be checked. Try Restore purchases again shortly.",
    "Purchase state could not be read. Contact support; reading remains available.",
    "Subscriptions are not configured for this build.",
    "Notifications are not allowed in system settings.",
    "Registering this device…",
    "This device is registered.",
    "Could not save notification settings.",
    "Could not register this device. Check your connection and try again.",
    "Choose no more than three evidence items.",
    "Each file must be 10 MB or smaller.",
    "Choose a JPEG, PNG, WebP, or PDF.",
    "Select this file again to retry the upload.",
    "Evidence could not be submitted. Please retry.",
    "Upload paused. Retry when you are ready.",
    "Enter an HTTPS source link without a username or password.",
    "This draft could not be loaded. Retry after the connection returns.",
    "Evidence status is unavailable. Try again when connected.",
    "Evidence could not be retried right now.",
    "Could not withdraw this suggestion.",
    "Could not delete this draft.",
    "Sign in again to upload evidence.",
    "Upload endpoint is unavailable.",
    "Could not add this file.",
    "Delete download",
    "Preparing…",
    "Restoring…",
    "Deleting…",
    "Sending…",
    "Export my data",
    "Submit with evidence",
    "Retry evidence upload",
    "Send private report",
    "View profile, picture, and name",
    "On",
    "Off",
    "Show less",
    "Read more",
    "Free",
    "Pro trial",
    "Account",
    "Confirm it is you before exporting your data.",
    "Notifications are not configured for this build."
)
private val runtimeCopyAliases = mapOf(
    "A store operation is pending for another Hadithly account. Sign in to the account that started it, then restore." to "Use your original Hadithly account to finish or restore this purchase.",
    "Sign in to your original Hadithly account to use this purchase." to "Use your original Hadithly account to finish or restore this purchase.",
    "Finish or restore the pending purchase with your original Hadithly account first." to "Use your original Hadithly account to finish or restore this purchase.",
    "Sign in to your original Hadithly account before restoring." to "Use your original Hadithly account to finish or restore this purchase.",
    "Could not save notification settings. Please try again." to "Could not save notification settings.",
    "Enter an HTTPS source link without credentials." to "Enter an HTTPS source link without a username or password.",
    "Draft status is unavailable. Retry when connected." to "This draft could not be loaded. Retry after the connection returns.",
    "Draft status is unavailable" to "This draft could not be loaded. Retry after the connection returns.",
    "Select this file again to retry." to "Select this file again to retry the upload.",
    "Could not open the selected file." to "Could not add this file.",
    "Sign-in is reconnecting. Retry in a moment." to "Sign in again to upload evidence.",
    "Add Firebase configuration to enable FCM in this build." to "Notifications are not configured for this build.",
    "Restore purchases" to "la2.restore"
)

internal fun android.content.res.Resources.runtimeNoticeText(source: String, fallback: String = "This action could not be completed. Please try again."): String {
    if (source == "e4.appeal_error") return getString(R.string.e4_appeal_error)
    runtimeCopyAliases[source]?.let { return nativeText(it) }
    if (source in runtimeCopyKeys && "%lld" !in source) return nativeText(source)
    Regex("""^Export saved: ([0-9]+) saved items, ([0-9]+) reading positions\.$""").matchEntire(source)?.let {
        val saved = it.groupValues[1].toLongOrNull()
        val positions = it.groupValues[2].toLongOrNull()
        if (saved != null && positions != null) return nativeText("Export saved. Saved items: %lld. Reading positions: %lld.", saved, positions)
    }
    return nativeText(fallback)
}

@Composable
internal fun runtimeNoticeText(source: String, fallback: String = "This action could not be completed. Please try again."): String =
    androidx.compose.ui.platform.LocalResources.current.runtimeNoticeText(source, fallback)

@Composable
internal fun RuntimeStatusNotice(source: String) {
    androidx.compose.material3.Text(runtimeNoticeText(source), modifier = androidx.compose.ui.Modifier.testTag("runtimeAudit.notice"))
}
