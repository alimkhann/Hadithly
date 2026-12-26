package com.hadithly.app

import androidx.compose.ui.graphics.luminance
import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.preferences.ReaderAppearance
import com.hadithly.app.core.preferences.ReaderPageTurn
import com.hadithly.app.core.preferences.ReaderPreset
import com.hadithly.app.core.preferences.ReaderStyle
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.ReaderPalettes
import com.hadithly.app.core.theme.ReaderSurroundings
import com.hadithly.app.features.reader.ReaderChapterBoundaries
import com.hadithly.app.features.reader.ReaderGrade
import com.hadithly.app.features.reader.ReaderPagePills
import com.hadithly.app.features.reader.ReaderViewModel
import com.hadithly.app.features.reader.SavedMiniMarker
import com.hadithly.app.features.reader.customActionsFor
import com.hadithly.app.features.reader.gradeDotColor
import com.hadithly.app.features.reader.hadithHeaderText
import com.hadithly.app.features.reader.hadithMenuActions
import com.hadithly.app.features.reader.savedMiniMarkers
import com.hadithly.app.features.reader.shouldShowNarrator
import com.hadithly.app.features.reader.visibleArabicChapterTitle
import com.hadithly.app.features.reader.volumeCornerText
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
/**
 * R6A slice A (quiet page): grade-dot mapping across all four reader themes,
 * the corner-range rule, the volume-cache gate, short names, volume-title
 * parsing, chapter Arabic lookup, and the ICU plural resources.
 */
class ReaderR6ATest {

    // Grade mapping

    @Test
    fun `grade mapping is case-insensitive and trims`() {
        assertEquals(ReaderGrade.SAHIH, ReaderGrade.from("sahih"))
        assertEquals(ReaderGrade.SAHIH, ReaderGrade.from("Sahih"))
        assertEquals(ReaderGrade.SAHIH, ReaderGrade.from(" SAHIH "))
        assertEquals(ReaderGrade.HASAN, ReaderGrade.from("hasan"))
        assertEquals(ReaderGrade.HASAN, ReaderGrade.from("Hasan"))
        assertEquals(ReaderGrade.DAIF, ReaderGrade.from("daif"))
        assertEquals(ReaderGrade.DAIF, ReaderGrade.from("dhaif"))
    }

    @Test
    fun `unknown and absent grades map to other`() {
        assertEquals(ReaderGrade.OTHER, ReaderGrade.from(null))
        assertEquals(ReaderGrade.OTHER, ReaderGrade.from(""))
        assertEquals(ReaderGrade.OTHER, ReaderGrade.from("  "))
        assertEquals(ReaderGrade.OTHER, ReaderGrade.from("sahih-collection"))
        assertEquals(ReaderGrade.OTHER, ReaderGrade.from("mawdou"))
    }

    @Test
    fun `exact publisher assessments agree or remain unknown`() {
        fun grade(
            key: String,
            label: String,
            authority: String = "Publisher assessor",
            url: String = "https://example.org/hadith/1"
        ) = com.hadithly.app.core.offline.LayeredPassageGrade(key, label, authority, url)
        val exact = grade("unknown", "Sahih")
        assertEquals(ReaderGrade.SAHIH, ReaderGrade.consensus(listOf(exact)))
        assertEquals(
            ReaderGrade.SAHIH,
            ReaderGrade.consensus(listOf(exact, grade("unknown", "صحيح", "Other assessor")))
        )
        assertEquals(ReaderGrade.HASAN, ReaderGrade.consensus(listOf(grade("hasan", "Hasan"))))
        assertEquals(ReaderGrade.DAIF, ReaderGrade.consensus(listOf(grade("unknown", "Da’if"))))
        assertEquals(ReaderGrade.OTHER, ReaderGrade.consensus(emptyList()))
        assertEquals(
            ReaderGrade.OTHER,
            ReaderGrade.consensus(listOf(exact, grade("unknown", "Hasan")))
        )
        assertEquals(
            ReaderGrade.OTHER,
            ReaderGrade.consensus(listOf(exact, grade("unknown", "Sahih li ghairihi")))
        )
        assertEquals(ReaderGrade.OTHER, ReaderGrade.consensus(listOf(grade("sahih", "Hasan"))))
        assertEquals(
            ReaderGrade.OTHER,
            ReaderGrade.consensus(listOf(grade("unknown", "Sahih", "")))
        )
        assertEquals(
            ReaderGrade.OTHER,
            ReaderGrade.consensus(
                listOf(grade("unknown", "Sahih", "Reviewer", "file:///tmp/passage"))
            )
        )
    }

    @Test
    fun `publisher marks distinguish source names`() {
        fun mark(source: String) = com.hadithly.app.features.reader.publisherProvenanceMark(source)
        assertEquals("F", mark("Fawaz Hadith API"))
        assertEquals("SN", mark("Sunnah.now"))
        assertEquals("SC", mark("Sunnah.com"))
        assertEquals("ST", mark("samt-qa"))
        assertEquals("HE", mark("HadeethEnc.com"))
        assertEquals("RT", mark("Rowad Translation Center"))
        assertEquals("SP", mark("Sample Publisher"))
    }

    @Test
    fun `grade dots contrast on Reader and Today surfaces for every preset and appearance`() {
        for (preset in ReaderPreset.entries) {
            for (appearance in ReaderAppearance.entries) {
                for (systemDark in listOf(false, true)) {
                    for (ambientDark in listOf(null, false, true)) {
                        val palette = ReaderPalettes.resolved(
                            ReaderStyle(preset, appearance, ReaderTheme.SYSTEM),
                            ReaderTheme.SYSTEM,
                            systemDark,
                            ReaderSurroundings(dark = ambientDark, available = ambientDark != null)
                        )
                        for (surface in listOf(
                            palette.background,
                            palette.surface,
                            palette.surfaceElevated
                        )) {
                            val inks = ReaderGrade.entries.map { gradeDotColor(it, surface) }
                            assertEquals(4, inks.toSet().size)
                            inks.forEach { ink ->
                                val limits = listOf(surface.luminance(), ink.luminance()).sorted()
                                val contrast = (limits.last() + 0.05) / (limits.first() + 0.05)
                                assertTrue(
                                    "$preset / $appearance / $surface / $ink: $contrast",
                                    contrast >= 3.0
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    // Corner range rule

    private fun outline() = listOf(
        OutlineVolume(volumeId = "1", title = "Volume 1", hadithCount = 58.0),
        OutlineVolume(volumeId = "2", title = "Volume 2", hadithCount = 44.0),
    )

    @Test
    fun `range accumulates across volumes from outline counts`() {
        assertEquals(1 to 58, ReaderViewModel.volumeHadithRange(outline(), "1"))
        assertEquals(59 to 102, ReaderViewModel.volumeHadithRange(outline(), "2"))
    }

    @Test
    fun `range is null when not computable`() {
        assertNull(ReaderViewModel.volumeHadithRange(emptyList(), "1"))
        assertNull(ReaderViewModel.volumeHadithRange(outline(), "9"))
        assertNull(
            ReaderViewModel.volumeHadithRange(
                listOf(OutlineVolume(volumeId = "1", title = "Volume 1", hadithCount = 0.0)),
                "1",
            ),
        )
        assertNull(
            ReaderViewModel.volumeHadithRange(
                outline() + OutlineVolume(volumeId = "3", title = "Volume 3", hadithCount = -2.0),
                "3",
            ),
        )
    }
    @Test
    fun `fully cached gate needs every page loaded`() {
        assertFalse(ReaderViewModel.isVolumeFullyCached(emptyList()))
        assertFalse(
            ReaderViewModel.isVolumeFullyCached(
                listOf(ReaderPageResult(items = emptyList(), page = 1.0, hasMore = true)),
            ),
        )
        assertFalse(
            ReaderViewModel.isVolumeFullyCached(
                listOf(
                    ReaderPageResult(items = emptyList(), page = 1.0),
                    ReaderPageResult(items = emptyList(), page = 2.0, hasMore = true),
                ),
            ),
        )
        // Skipped-by-jump placeholders (page == 0) are not a full cache.
        assertFalse(
            ReaderViewModel.isVolumeFullyCached(
                listOf(
                    ReaderPageResult(items = emptyList(), page = 0.0),
                    ReaderPageResult(items = emptyList(), page = 3.0),
                ),
            ),
        )
        assertTrue(
            ReaderViewModel.isVolumeFullyCached(
                listOf(
                    ReaderPageResult(items = emptyList(), page = 1.0),
                    ReaderPageResult(items = emptyList(), page = 2.0),
                ),
            ),
        )
    }

    // Short names and volume titles

    @Test
    fun `short names cover every collection slug`() {
        val cases = mapOf(
            "bukhari" to "Bukhari",
            "muslim" to "Muslim",
            "sunan-nasai" to "Nasa'i",
            "abu-dawood" to "Abu Dawood",
            "tirmidhi" to "Tirmidhi",
            "ibn-majah" to "Ibn Majah",
            "mishkat-al-masabih" to "Mishkat",
        )
        for ((slug, short) in cases) {
            assertEquals(short, ReaderViewModel.shortCollectionName(slug, "Full Name"))
        }
        assertEquals("Full Name", ReaderViewModel.shortCollectionName("unknown", "Full Name"))
    }

    @Test
    fun `volume title number parses only the Volume N shape`() {
        assertEquals(2, ReaderViewModel.volumeTitleNumber("Volume 2"))
        assertEquals(10, ReaderViewModel.volumeTitleNumber("  Volume 10  "))
        assertNull(ReaderViewModel.volumeTitleNumber("Volume"))
        assertNull(ReaderViewModel.volumeTitleNumber("Kitab al-Iman"))
        assertNull(ReaderViewModel.volumeTitleNumber("Volume Two"))
        assertNull(ReaderViewModel.volumeTitleNumber("My Volume 2"))
    }

    // Chapter Arabic lookup

    @Test
    fun `arabic title returns only when present and different`() {
        val chapters = listOf(
            OutlineChapter(title = "Revelation", arabicTitle = "الوحي", hadithCount = 7.0, firstProviderHadithId = "1"),
            OutlineChapter(title = "Belief", hadithCount = 51.0, firstProviderHadithId = "8"),
            OutlineChapter(title = "Same", arabicTitle = "Same", hadithCount = 1.0, firstProviderHadithId = "9"),
        )
        assertEquals("الوحي", ReaderChapterBoundaries.arabicTitleFor(chapters, "Revelation"))
        assertNull(ReaderChapterBoundaries.arabicTitleFor(chapters, "Belief"))
        assertNull(ReaderChapterBoundaries.arabicTitleFor(chapters, "Same"))
        assertNull(ReaderChapterBoundaries.arabicTitleFor(chapters, "Unknown"))
        assertNull(ReaderChapterBoundaries.arabicTitleFor(emptyList(), "Revelation"))
        val repeated = listOf(
            chapters.first().copy(chapterId = "a"),
            chapters.first().copy(chapterId = "b", arabicTitle = "باب الوحي")
        )
        assertNull(ReaderChapterBoundaries.arabicTitleFor(repeated, "Revelation"))
        val second = ReaderChapterBoundaries.arabicTitleFor(repeated, "Revelation", "b")
        assertEquals("باب الوحي", second)
    }

    // Plural resources

    private fun pluralQuantities(dir: String, pluralName: String): Set<String> {
        val file = File("src/main/res/$dir/strings.xml")
        assertTrue("missing ${file.path}", file.exists())
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val plurals = doc.getElementsByTagName("plurals")
        for (i in 0 until plurals.length) {
            val node = plurals.item(i)
            if (node.attributes.getNamedItem("name").nodeValue != pluralName) continue
            val quantities = mutableSetOf<String>()
            val items = node.childNodes
            for (j in 0 until items.length) {
                items.item(j).attributes?.getNamedItem("quantity")?.nodeValue?.let {
                    quantities.add(it)
                }
            }
            return quantities
        }
        error("missing plural $pluralName in $dir")
    }

    private fun stringValue(dir: String, name: String): String {
        val file = File("src/main/res/$dir/strings.xml")
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val nodes = doc.getElementsByTagName("string")
        for (i in 0 until nodes.length) {
            val node = nodes.item(i)
            if (node.attributes.getNamedItem("name").nodeValue == name) return node.textContent
        }
        error("missing string $name in $dir")
    }

    @Test
    fun `hadith count plurals cover en, ar, and ur`() {
        assertEquals(setOf("one", "other"), pluralQuantities("values", "reader_hadith_count"))
        assertEquals(
            setOf("zero", "one", "two", "few", "many", "other"),
            pluralQuantities("values-ar", "reader_hadith_count"),
        )
        assertEquals(setOf("one", "other"), pluralQuantities("values-ur", "reader_hadith_count"))
    }

    @Test
    fun `volume title string is localized and formatted`() {
        for ((dir, language) in listOf("values" to "en", "values-ar" to "ar", "values-ur" to "ur")) {
            val template = stringValue(dir, "reader_volume_title")
            assertTrue("$dir template is blank", template.isNotBlank())
            assertTrue("$dir template needs a number slot: $template", template.contains("%d") || template.contains("%1\$d"))
            val locale = java.util.Locale.forLanguageTag(language)
            val number = java.text.NumberFormat.getIntegerInstance(locale).format(7)
            assertEquals(template.replace("%1\$d", "%d").replace("%d", number), String.format(locale, template, 7))
        }
    }

    // Menu actions and TalkBack equivalence

    private fun menuActions(
        isBookmarked: Boolean = false,
        isFavorite: Boolean = false,
        hasNote: Boolean = false,
        loadedTranslation: ReaderTranslation? = null,
        calls: MutableList<String> = mutableListOf(),
        support: (() -> Unit)? = null,
        shared: (() -> Unit)? = null
    ) = hadithMenuActions(
        isBookmarked = isBookmarked,
        isFavorite = isFavorite,
        hasNote = hasNote,
        loadedTranslation = loadedTranslation,
        onToggleBookmark = { calls.add("bookmark") },
        onToggleFavorite = { calls.add("favorite") },
        onEditNote = { calls.add("note") },
        onCopy = { calls.add("copy") },
        onShare = { calls.add("share") },
        onReport = { calls.add("report") },
        onSuggest = { calls.add("suggest") },
        onReportSupport = support,
        onReportShared = shared
    )

    private fun loadedTranslation() = ReaderTranslation(
        translationId = "t1",
        translation = "Kazakh rendering",
        source = "gemini_ai",
        sourceLabel = "AI"
    )

    @Test
    fun `menu carries all seven actions with stable tags`() {
        val actions = menuActions(loadedTranslation = loadedTranslation())
        assertEquals(
            listOf(
                "reader.bookmark",
                "reader.favorite",
                "reader.note",
                "reader.copy",
                "reader.share",
                "reader.reportTranslation",
                "reader.suggestTranslation"
            ),
            actions.map { it.testTag }
        )
    }

    @Test
    fun `translation report uses unified support once and preserves moderation fallback`() {
        val calls = mutableListOf<String>()
        val supported = menuActions(
            loadedTranslation = loadedTranslation(),
            calls = calls,
            support = { calls.add("support") },
            shared = { calls.add("shared") }
        )
        supported.single { it.testTag == "reader.reportTranslation" }.onInvoke()
        assertEquals(listOf("support"), calls)
        calls.clear()
        val fallback =
            menuActions(loadedTranslation = loadedTranslation(), calls = calls, shared = {
                calls.add("shared")
            })
        fallback.single { it.testTag == "reader.reportTranslation" }.onInvoke()
        assertEquals(listOf("shared"), calls)
    }

    @Test
    fun `menu labels follow saved state`() {
        val actions = menuActions(
            isBookmarked = true,
            isFavorite = true,
            hasNote = true,
            loadedTranslation = loadedTranslation(),
        )
        assertEquals(
            listOf(
                "Remove bookmark",
                "Remove from favorites",
                "Edit note",
                "Copy",
                "Share",
                "Report translation",
                "Suggest translation",
            ),
            actions.map { it.label },
        )
        val fresh = menuActions()
        assertEquals("Bookmark", fresh[0].label)
        assertEquals("Add to favorites", fresh[1].label)
        assertEquals("Add note", fresh[2].label)
    }

    @Test
    fun `report is gated on a loaded translation`() {
        val without = menuActions(loadedTranslation = null)
        assertEquals(6, without.size)
        assertTrue(without.none { it.testTag == "reader.reportTranslation" })
        assertTrue(without.any { it.testTag == "reader.suggestTranslation" })
    }

    @Test
    fun `menu invocations delegate to the right callbacks`() {
        val calls = mutableListOf<String>()
        val actions = menuActions(loadedTranslation = loadedTranslation(), calls = calls)
        actions.forEach { it.onInvoke() }
        assertEquals(
            listOf("bookmark", "favorite", "note", "copy", "share", "report", "suggest"),
            calls,
        )
    }

    @Test
    fun `talkback actions mirror the menu label for label`() {
        val actions = menuActions(loadedTranslation = loadedTranslation())
        val custom = customActionsFor(actions)
        assertEquals(actions.map { it.label }, custom.map { it.label })
    }

    @Test
    fun `talkback invocation delegates and returns true`() {
        val calls = mutableListOf<String>()
        val actions = menuActions(calls = calls)
        val custom = customActionsFor(actions)
        for (action in custom) {
            assertTrue(action.action())
        }
        assertEquals(listOf("bookmark", "favorite", "note", "copy", "share", "suggest"), calls)
    }

    // R6A owner fixes: corner text, narrator gating, saved mini markers

    private fun cachedPages(): List<ReaderPageResult> = listOf(
        ReaderPageResult(items = emptyList(), page = 1.0),
        ReaderPageResult(items = emptyList(), page = 2.0),
    )

    @Test
    fun `corner text shows the whole volume range only when fully cached`() {
        // Volume 2 of the fixture outline spans 59–102.
        assertEquals(
            "Volume 2: 59–102",
            volumeCornerText("Volume 2", outline(), "2", cachedPages()),
        )
        assertEquals(
            "Volume 1: 1–58",
            volumeCornerText("Volume 1", outline(), "1", cachedPages()),
        )
    }

    @Test
    fun `corner text is title-only until computable`() {
        // Still loading: hasMore outstanding.
        assertEquals(
            "Volume 2",
            volumeCornerText(
                "Volume 2",
                outline(),
                "2",
                listOf(ReaderPageResult(items = emptyList(), page = 1.0, hasMore = true)),
            ),
        )
        // No pages yet.
        assertEquals("Volume 2", volumeCornerText("Volume 2", outline(), "2", emptyList()))
        // Unknown volume.
        assertEquals("Volume 9", volumeCornerText("Volume 9", outline(), "9", cachedPages()))
        // No volume selected.
        assertEquals("Volume 2", volumeCornerText("Volume 2", outline(), null, cachedPages()))
        // Uncomputable counts.
        assertEquals(
            "Volume 1",
            volumeCornerText(
                "Volume 1",
                listOf(OutlineVolume(volumeId = "1", title = "Volume 1", hadithCount = 0.0)),
                "1",
                cachedPages(),
            ),
        )
    }

    @Test
    fun `narrator shows in every valid visibility mode`() {
        assertTrue(shouldShowNarrator("Narrated Abu Huraira:", arabicVisible = true, translationVisible = true))
        assertTrue(shouldShowNarrator("Narrated Abu Huraira:", arabicVisible = true, translationVisible = false))
        assertTrue(shouldShowNarrator("Narrated Abu Huraira:", arabicVisible = false, translationVisible = true))
        assertFalse(shouldShowNarrator("Narrated Abu Huraira:", arabicVisible = false, translationVisible = false))
        assertFalse(shouldShowNarrator(null, arabicVisible = true, translationVisible = true))
        assertFalse(shouldShowNarrator("", arabicVisible = true, translationVisible = true))
        assertFalse(shouldShowNarrator("  ", arabicVisible = true, translationVisible = true))
    }

    @Test
    fun `two page pills use neighbor pages volume titles and absolute ends`() {
        val volumes = listOf(
            OutlineVolume(volumeId = "1", title = "Sahih al-Bukhari: Revelation", hadithCount = 1.0),
            OutlineVolume(volumeId = "2", title = "Sahih al-Bukhari: Belief", hadithCount = 3.0),
            OutlineVolume(volumeId = "3", title = "Sahih al-Bukhari: Knowledge", hadithCount = 1.0),
        )
        val first = ReaderPagePills.state(
            pageIndex = 0, hasPreviousPage = false, hasNextPage = true,
            atLoadedPage = true, volumes = volumes, selectedVolumeId = "2",
        )
        assertEquals("Sahih al-Bukhari: Revelation", first.previous?.label)
        assertEquals(ReaderPagePills.Target.VolumeLast("1"), first.previous?.target)
        assertEquals(ReaderPageTurn.PREVIOUS, first.previous?.turn)
        assertEquals("Page 2", first.next?.label)
        assertEquals(ReaderPagePills.Target.Page(1), first.next?.target)

        val last = ReaderPagePills.state(
            pageIndex = 1, hasPreviousPage = true, hasNextPage = false,
            atLoadedPage = true, volumes = volumes, selectedVolumeId = "2",
        )
        assertEquals("Page 1", last.previous?.label)
        assertEquals("Sahih al-Bukhari: Knowledge", last.next?.label)
        assertEquals(ReaderPagePills.Target.VolumeFirst("3"), last.next?.target)

        val absoluteStart = ReaderPagePills.state(
            pageIndex = 0, hasPreviousPage = false, hasNextPage = false,
            atLoadedPage = true, volumes = volumes, selectedVolumeId = "1",
        )
        assertNull(absoluteStart.previous)
        assertEquals("Sahih al-Bukhari: Belief", absoluteStart.next?.label)
    }

    @Test
    fun `header label is short name and id without brackets`() {
        assertEquals("Bukhari – 57", hadithHeaderText("bukhari", "Sahih al-Bukhari", "57"))
        assertEquals("Muslim – 4.5", hadithHeaderText("muslim", "Sahih Muslim", "4.5"))
        assertEquals("Forty Nawawi – 1", hadithHeaderText("forty-nawawi", "Forty Nawawi", "1"))
    }

    @Test
    fun `Arabic chapter name follows Arabic text visibility`() {
        assertEquals(
            "كتاب الإيمان",
            visibleArabicChapterTitle(true, "Belief", "كتاب الإيمان"),
        )
        assertNull(visibleArabicChapterTitle(false, "Belief", "كتاب الإيمان"))
        assertNull(visibleArabicChapterTitle(true, "Belief", "Belief"))
        assertNull(visibleArabicChapterTitle(true, "Belief", null))
    }

    @Test
    fun `grade display names mirror the source label`() {
        assertEquals("Sahih", ReaderGrade.SAHIH.displayName)
        assertEquals("Hasan", ReaderGrade.HASAN.displayName)
        assertEquals("Daif", ReaderGrade.DAIF.displayName)
        assertEquals("Unverified", ReaderGrade.OTHER.displayName)
    }

    @Test
    fun `saved mini markers follow bookmark favorite and note`() {
        assertEquals(listOf(SavedMiniMarker.BOOKMARK), savedMiniMarkers(true, false, false))
        assertEquals(listOf(SavedMiniMarker.FAVORITE), savedMiniMarkers(false, true, false))
        assertEquals(listOf(SavedMiniMarker.NOTE), savedMiniMarkers(false, false, true))
        assertEquals(
            listOf(SavedMiniMarker.BOOKMARK, SavedMiniMarker.FAVORITE),
            savedMiniMarkers(true, true, false),
        )
        assertEquals(
            listOf(SavedMiniMarker.BOOKMARK, SavedMiniMarker.FAVORITE, SavedMiniMarker.NOTE),
            savedMiniMarkers(true, true, true),
        )
        assertTrue(savedMiniMarkers(false, false, false).isEmpty())
        // Bookmark and favorite keep their order; the green note dot trails.
    }
}
