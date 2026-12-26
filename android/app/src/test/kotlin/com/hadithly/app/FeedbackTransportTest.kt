package com.hadithly.app

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FeedbackTransportTest {
    @Test fun exactOriginAndQaGateAreRequired() {
        val key = "a".repeat(64)
        assertEquals(
            "http://127.0.0.1:3211/feedback/v1/report",
            feedbackDestination(
                "http://127.0.0.1:3210",
                key,
                "",
                true,
                false,
                false
            )?.endpoint.toString()
        )
        assertEquals(
            "http://192.168.100.203:3399/feedback/v1/report",
            feedbackDestination(
                "http://192.168.100.203:3398",
                key,
                "",
                true,
                false,
                false
            )?.endpoint.toString()
        )
        for (url in listOf(
            "http://8.8.8.8:3210",
            "http://127.0.0.1:3210?secret=x",
            "http://192.168.100.203:3398/path",
            "https://example.invalid"
        )) {
            assertNull(feedbackDestination(url, key, "", true, false, false))
        }
        assertNull(feedbackDestination("http://127.0.0.1:3210", key, "", true, true, false))
        assertNull(feedbackDestination("http://127.0.0.1:3210", key, "", false, false, false))
        assertNull(
            feedbackDestination(
                "https://example.invalid",
                "",
                "https://feedback.hadithly.app.evil.invalid",
                false,
                false,
                true
            )
        )
        assertNull(
            feedbackDestination(
                "https://example.invalid",
                "",
                "https://feedback.hadithly.app",
                false,
                false,
                false
            )
        )
        assertEquals(
            "https://feedback.hadithly.app/feedback/v1/report",
            feedbackDestination(
                "https://example.invalid",
                "",
                "https://feedback.hadithly.app",
                false,
                false,
                true
            )?.endpoint.toString()
        )
    }

    @Test fun attachmentsLimitAndRetriesAreStableForSameDraftOnly() {
        val a = FeedbackMedia(File("a"), FeedbackKind.Image, "image/jpeg", FEEDBACK_IMAGE_LIMIT)
        val b = FeedbackMedia(File("b"), FeedbackKind.Video, "video/mp4", FEEDBACK_VIDEO_LIMIT)
        assertTrue(feedbackMediaAllowed(listOf(a, b), 19L * 1024 * 1024))
        assertFalse(feedbackMediaAllowed(listOf(a, a, b), 19L * 1024 * 1024))
        assertFalse(feedbackMediaAllowed(listOf(a, a, a, a), 25L * 1024 * 1024))
        assertFalse(feedbackMediaAllowed(listOf(b, b), 25L * 1024 * 1024))
        assertFalse(
            feedbackMediaAllowed(listOf(a.copy(mimeType = "image/heic")), 25L * 1024 * 1024)
        )
        val attempt = FeedbackAttemptIdentity()
        val first = attempt.requestId("text", listOf(a))
        assertEquals(first, attempt.requestId("text", listOf(a)))
        assertNotEquals(first, attempt.requestId("changed", listOf(a)))
        assertNotEquals(first, attempt.requestId("text", listOf(a, b)))
    }

    @Test fun multipartUsesOnlyExplicitMetadataAndIndexedAttachments() {
        val file = File.createTempFile("feedback-test", ".jpg")
        try {
            file.writeBytes(byteArrayOf(1, 2, 3))
            val media = FeedbackMedia(file, FeedbackKind.Image, "image/jpeg", 3)
            val body =
                feedbackMultipartBody("req", "install", "0.1.1", "test feedback", listOf(media))
            val metadata = body.part(0)
            assertTrue(
                metadata.headers?.get("Content-Disposition")?.contains("name=\"metadata\"") == true
            )
            val buffer = okio.Buffer()
            metadata.body.writeTo(buffer)
            val json = kotlinx.serialization.json.Json.parseToJsonElement(
                buffer.readUtf8()
            ).toString()
            for (field in listOf(
                "\"version\":1",
                "\"platform\":\"android\"",
                "\"consent\":true",
                "\"kind\":\"image\"",
                "\"byteSize\":3"
            )) {
                assertTrue(json.contains(field))
            }
            assertFalse(json.contains("email"))
            val attachment = body.part(1)
            assertTrue(
                attachment.headers?.get("Content-Disposition")?.contains("name=\"attachment0\"") ==
                    true
            )
            assertEquals("image/jpeg", attachment.body.contentType().toString())
            assertEquals(3L, attachment.body.contentLength())
            assertEquals(2, body.size)
            val id = "11111111-1111-4111-8111-111111111111"
            val receipt = "{\"status\":\"accepted\",\"reportId\":\"$id\"}"
            assertEquals(id, acceptedFeedbackReceipt(201, receipt))
            assertEquals(id, acceptedFeedbackReceipt(200, receipt))
            assertTrue(runCatching { acceptedFeedbackReceipt(401, receipt) }.isFailure)
            assertTrue(
                runCatching {
                    acceptedFeedbackReceipt(201, "{\"status\":\"accepted\",\"reportId\":\"fake\"}")
                }.isFailure
            )
        } finally {
            file.delete()
        }
    }

    @Test fun manualMetadataIsSeparateTextOnlyAndIssueShapeDoesNotChange() {
        fun metadata(body: okhttp3.MultipartBody): String {
            val buffer = okio.Buffer()
            body.part(0).body.writeTo(buffer)
            return buffer.readUtf8()
        }
        val general =
            feedbackMultipartBody("req", "install", "0.1.1", " Message ", emptyList(), " Subject ")
        assertEquals(1, general.size)
        val json = metadata(general)
        for (field in listOf(
            "\"kind\":\"general\"",
            "\"subject\":\"Subject\"",
            "\"text\":\"Message\"",
            "\"attachments\":[]"
        )) {
            assertTrue(json.contains(field))
        }
        val issue = metadata(feedbackMultipartBody("req", "install", "0.1.1", "Issue", emptyList()))
        assertFalse(issue.contains("\"kind\""))
        assertFalse(issue.contains("\"subject\""))
        val media = FeedbackMedia(File("sample"), FeedbackKind.Image, "image/jpeg", 3)
        assertTrue(
            runCatching {
                feedbackMultipartBody(
                    "req",
                    "install",
                    "0.1.1",
                    "Message",
                    listOf(media),
                    "Subject"
                )
            }.isFailure
        )
    }

    @Test fun translationReferenceWireRequiresBoundedExactIdentifiersAndNoAttachments() {
        val manual = TranslationFeedbackReference.Manual("Sahih al-Bukhari", "1", "pt-BR")
        val layered = TranslationFeedbackReference.Layered(
            "fawaz-bukhari",
            "abc-1",
            "ru",
            "a".repeat(64),
            "b".repeat(64)
        )
        val legacy = TranslationFeedbackReference.Legacy("abc123", "en")
        for ((target, fields) in listOf(
            manual to listOf("collection", "reference"),
            layered to
                listOf(
                    "collectionId",
                    "canonicalId",
                    "arabicManifestSHA256",
                    "translationManifestSHA256"
                ),
            legacy to listOf("translationId")
        )) {
            val body =
                feedbackMultipartBody(
                    "req",
                    "install",
                    "0.1.1",
                    " Reason ",
                    emptyList(),
                    translation = target
                )
            val buffer = okio.Buffer()
            body.part(0).body.writeTo(buffer)
            val metadata = buffer.readUtf8()
            assertTrue(metadata.contains("\"kind\":\"translation\""))
            assertTrue(metadata.contains("\"text\":\"Reason\""))
            assertTrue(metadata.contains("\"attachments\":[]"))
            assertFalse(metadata.contains("subject"))
            assertFalse(metadata.contains("email"))
            fields.forEach { assertTrue(metadata.contains("\"$it\"")) }
            assertEquals(1, body.size)
        }
        assertNull(manual.copy(collection = "a".repeat(121)).wire())
        assertNull(manual.copy(reference = "1\n2").wire())
        assertNull(manual.copy(language = "pt-br").wire())
        assertNull(layered.copy(translationManifestSHA256 = "wrong").wire())
        assertNull(legacy.copy(translationId = "private:id").wire())
        assertNull(translationFeedbackReason("reason\u000b"))
        assertNull(translationFeedbackReason("a".repeat(2001)))
        assertEquals("😀", translationFeedbackReason(" 😀 "))
        val attachment = FeedbackMedia(File("sample"), FeedbackKind.Image, "image/jpeg", 3)
        assertTrue(
            runCatching {
                feedbackMultipartBody(
                    "req",
                    "install",
                    "0.1.1",
                    "Reason",
                    listOf(attachment),
                    translation = manual
                )
            }.isFailure
        )
    }

    @Test fun referenceFallbackRequiresExactDefinitiveRejection() {
        val rejection = "{\"status\":\"rejected\",\"code\":\"reference_unavailable\"}"
        assertTrue(isFeedbackReferenceUnavailable(422, rejection))
        for (status in listOf(200, 201, 400, 401, 403, 404, 409, 429, 500, 503)) {
            assertFalse(isFeedbackReferenceUnavailable(status, rejection))
        }
        for (body in listOf(
            "",
            "not json",
            "{\"code\":\"reference_unavailable\"}",
            "{\"status\":\"accepted\",\"code\":\"reference_unavailable\"}",
            rejection.dropLast(1) + ",\"extra\":true}",
            rejection + " ".repeat(2049)
        )) {
            assertFalse(isFeedbackReferenceUnavailable(422, body))
        }
    }

    @Test fun validatesVideoContainerAndTextCodePoints() {
        assertEquals(
            "video/mp4",
            videoContainerMime(byteArrayOf(0, 0, 0, 24) + "ftypmp42".toByteArray())
        )
        assertEquals(
            "video/quicktime",
            videoContainerMime(byteArrayOf(0, 0, 0, 24) + "ftypqt  ".toByteArray())
        )
        assertNull(videoContainerMime(byteArrayOf(0, 0, 0, 24) + "ftypheic".toByteArray()))
        val emoji = truncateFeedbackText("😀".repeat(2001))
        assertEquals(2000, emoji.codePointCount(0, emoji.length))
    }
}
