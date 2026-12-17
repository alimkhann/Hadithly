package com.hadithly.app

import com.hadithly.app.core.links.CanonicalHadithLink
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * F3 gate: canonical App Link parsing on the Android boundary. Mirrors
 * `backend/convex/lib/canonicalLinks.ts` and the iOS CanonicalLinkTests so
 * all three surfaces accept and reject the same links.
 */
class CanonicalLinkTest {

    @Test
    fun qualifiedPathAcceptsMuslimIntroductionAndRejectsAmbiguousSources() {
        val path = "/hadith/sunnah_com/muslim/0"
        assertEquals(
            CanonicalHadithLink("muslim", "0", "sunnah_com"),
            CanonicalHadithLink.parse("https", "hadithly.app", path)
        )
        assertNull(
            CanonicalHadithLink.parse(
                "https",
                "hadithly.app",
                path,
                encodedQuery = "provider=sunnah_now"
            )
        )
        assertNull(CanonicalHadithLink.parse("https", "hadithly.app", "/hadith/unknown/bukhari/9"))
    }

    @Test
    fun rejectsInvalidAndRepeatedProvidersWithoutDroppingToLegacy() {
        fun parse(query: String) = CanonicalHadithLink.parse(
            "https",
            "hadithly.app",
            "/hadith/bukhari/9",
            encodedQuery = query
        )
        for (query in listOf(
            "provider",
            "provider=",
            "provider=unknown",
            "provider=%",
            "provider=sunnah_now&%70rovider=sunnah_com",
            "provider=sunnah_now&provider=sunnah_now"
        )) {
            assertNull(query, parse(query))
        }
        assertEquals("local_dump", parse("locale=ar&%70rovider=local%5Fdump")?.provider)
        assertNull(parse("locale=ar&pos=v3")?.provider)
    }

    @Test
    fun parsesCanonicalLink() {
        val link = CanonicalHadithLink.parse("https", "hadithly.app", "/hadith/bukhari/57")
        assertEquals("bukhari", link?.collectionSlug)
        assertEquals("57", link?.providerHadithId)
        assertEquals("Sahih al-Bukhari", link?.collectionName)
    }

    @Test
    fun readsMuslimIntroductionLink() {
        val link = CanonicalHadithLink.parse("https", "hadithly.app", "/hadith/muslim/0")
        assertEquals("0", link?.providerHadithId)
        assertNull(CanonicalHadithLink.parse("https", "hadithly.app", "/hadith/muslim/0.1"))
    }

    @Test
    fun parsesDottedSubreferenceAndKeepsQueryStringOut() {
        val link = CanonicalHadithLink.parse("https", "hadithly.app", "/hadith/muslim/4.5")
        assertEquals("muslim", link?.collectionSlug)
        assertEquals("4.5", link?.providerHadithId)
    }

    @Test
    fun toleratesTrailingSlashOnly() {
        val link = CanonicalHadithLink.parse("https", "hadithly.app", "/hadith/nasai/1000/")
        assertEquals("nasai", link?.collectionSlug)
        assertEquals("1000", link?.providerHadithId)
    }

    @Test
    fun fallsBackToSlugForUnknownCollection() {
        val link = CanonicalHadithLink.parse("https", "hadithly.app", "/hadith/muwatta/7")
        assertEquals("muwatta", link?.collectionName)
    }

    @Test
    fun rejectsForeignHostAndScheme() {
        assertNull(CanonicalHadithLink.parse("http", "hadithly.app", "/hadith/bukhari/57"))
        assertNull(CanonicalHadithLink.parse("https", "evil.example", "/hadith/bukhari/57"))
        assertNull(
            CanonicalHadithLink.parse("https", "hadithly.app.evil.example", "/hadith/bukhari/57"),
        )
    }

    @Test
    fun rejectsMalformedShapes() {
        val malformed = listOf(
            "/hadith/bukhari",
            "/hadith/bukhari/57/extra",
            "/hadith//57",
            "/hadith//bukhari/57",
            "/hadith/bukhari/57//",
            "/hadith/bukhari/",
            "/hadith/Bukhari/57",
            "/hadith/bukhari/57abc",
            "/hadith/bukhari/57.",
            "/hadith/bukhari/.5",
            "/hadith/bukhari/0",
            "/reader/bukhari/57",
            "/privacy/",
            "/",
            "",
        )
        for (path in malformed) {
            assertNull(
                "should reject $path",
                CanonicalHadithLink.parse("https", "hadithly.app", path),
            )
        }
        assertNull(CanonicalHadithLink.parse("https", "hadithly.app", null))
    }

    @Test
    fun rejectsPercentEncodedPathSegments() {
        assertNull(
            CanonicalHadithLink.parse(
                "https",
                "hadithly.app",
                "/hadith/bukhari/57",
                "/hadith/bukhari/%35%37",
            ),
        )
        assertNull(
            CanonicalHadithLink.parse(
                "https",
                "hadithly.app",
                "/hadith/bukhari/57",
                "/hadith/bukhari%2F57",
            ),
        )
    }

    @Test
    fun linkDataClassCarriesIdentity() {
        val link = CanonicalHadithLink("bukhari", "57")
        assertEquals(CanonicalHadithLink("bukhari", "57"), link)
        assertNotNull(link)
    }
}
