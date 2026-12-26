package com.hadithly.app.features.onboarding

import android.content.Context
import com.hadithly.app.BuildConfig
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.SupportedLanguages
import java.net.HttpURLConnection
import java.net.URI
import java.text.Collator
import java.text.Normalizer
import java.util.Locale
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject

internal data class PreviewLanguage(val code: String, val name: String, val flag: String = "🌐")

/** UI language suggestions. Reading/content availability is a separate server policy. */
internal object PreviewLanguagePolicy {
    val languages = listOf(
        PreviewLanguage("en", "English", "🇬🇧"),
        PreviewLanguage("ar", "العربية", "🇸🇦"),
        PreviewLanguage("bn", "বাংলা", "🇧🇩"),
        PreviewLanguage("de", "Deutsch", "🇩🇪"),
        PreviewLanguage("es", "Español", "🇪🇸"),
        PreviewLanguage("es-419", "Español (Latinoamérica)", "🌎"),
        PreviewLanguage("fr", "Français", "🇫🇷"),
        PreviewLanguage("hi", "हिन्दी", "🇮🇳"),
        PreviewLanguage("id", "Bahasa Indonesia", "🇮🇩"),
        PreviewLanguage("it", "Italiano", "🇮🇹"),
        PreviewLanguage("ja", "日本語", "🇯🇵"),
        PreviewLanguage("kk", "Қазақша", "🇰🇿"),
        PreviewLanguage("ko", "한국어", "🇰🇷"),
        PreviewLanguage("ky", "Кыргызча", "🇰🇬"),
        PreviewLanguage("ms", "Bahasa Melayu", "🇲🇾"),
        PreviewLanguage("nl", "Nederlands", "🇳🇱"),
        PreviewLanguage("pt-PT", "Português", "🇵🇹"),
        PreviewLanguage("pt-BR", "Português (Brasil)", "🇧🇷"),
        PreviewLanguage("ru", "Русский", "🇷🇺"),
        PreviewLanguage("sw", "Kiswahili", "🇹🇿"),
        PreviewLanguage("tg", "Тоҷикӣ", "🇹🇯"),
        PreviewLanguage("tk", "Türkmençe", "🇹🇲"),
        PreviewLanguage("tr", "Türkçe", "🇹🇷"),
        PreviewLanguage("uk", "Українська", "🇺🇦"),
        PreviewLanguage("ur", "اردو", "🇵🇰"),
        PreviewLanguage("uz", "O‘zbekcha", "🇺🇿"),
        PreviewLanguage("yue-Hant", "廣東話（繁體）", "🇭🇰"),
        PreviewLanguage("zh-Hans", "简体中文", "🇨🇳")
    )
    private val offered = languages.map { it.code }.toSet()
    private val fixed = mapOf(
        "KZ" to listOf("kk", "ru", "en"),
        "KG" to listOf("ky", "ru", "en"),
        "UZ" to listOf("uz", "ru", "en"),
        "TJ" to listOf("tg", "ru", "en"),
        "TM" to listOf("tk", "ru", "en")
    )
    private val regional = buildMap {
        "AE BH DZ EG IQ JO KW LB LY MA MR OM PS QA SA SD SO SY TN YE".split(" ").forEach {
            put(it, "ar")
        }
        "BD".split(" ").forEach { put(it, "bn") }
        "AT DE LI".split(" ").forEach { put(it, "de") }
        "ES".split(" ").forEach { put(it, "es") }
        "AR BO CL CO CR CU DO EC GT HN MX NI PA PE PR PY SV UY VE".split(" ").forEach {
            put(it, "es-419")
        }
        "BJ BF CD CF CG CI FR GA GN MC ML NE SN TG".split(" ").forEach { put(it, "fr") }
        "IN".split(" ").forEach { put(it, "hi") }
        "ID".split(" ").forEach { put(it, "id") }
        "IT SM".split(" ").forEach { put(it, "it") }
        "JP".split(" ").forEach { put(it, "ja") }
        "KZ".split(" ").forEach { put(it, "kk") }
        "KR".split(" ").forEach { put(it, "ko") }
        "BN MY".split(" ").forEach { put(it, "ms") }
        "NL".split(" ").forEach { put(it, "nl") }
        "BR".split(" ").forEach { put(it, "pt-BR") }
        "PT AO CV GW MZ ST TL".split(" ").forEach { put(it, "pt-PT") }
        "RU".split(" ").forEach { put(it, "ru") }
        "KG".split(" ").forEach { put(it, "ky") }
        "UZ".split(" ").forEach { put(it, "uz") }
        "TJ".split(" ").forEach { put(it, "tg") }
        "TM".split(" ").forEach { put(it, "tk") }
        "UA".split(" ").forEach { put(it, "uk") }
        "KE TZ".split(" ").forEach { put(it, "sw") }
        "TR".split(" ").forEach { put(it, "tr") }
        "PK".split(" ").forEach { put(it, "ur") }
        "HK MO".split(" ").forEach { put(it, "yue-Hant") }
        "CN".split(" ").forEach { put(it, "zh-Hans") }
    }
    private val regionalCandidates = mapOf(
        "BE" to listOf("nl", "fr", "de", "en"),
        "CA" to listOf("en", "fr"),
        "CH" to listOf("de", "fr", "en"),
        "IN" to listOf("hi", "bn", "ur", "en"),
        "KE" to listOf("sw", "en"),
        "LU" to listOf("fr", "de", "en"),
        "MY" to listOf("ms", "en", "zh-Hans"),
        "PK" to listOf("ur", "en"),
        "SG" to listOf("en", "ms", "zh-Hans"),
        "TZ" to listOf("sw", "en"),
        "US" to listOf("en", "es-419")
    )
    private val supplemental = buildMap {
        "AM AZ BY GE RU".split(" ").forEach { put(it, "ru en".split(" ")) }
        "MD".split(" ").forEach { put(it, "ru uk en".split(" ")) }
        "UA".split(" ").forEach { put(it, "uk ru en".split(" ")) }
        "HK".split(" ").forEach { put(it, "yue-Hant en zh-Hans".split(" ")) }
        "MO".split(" ").forEach { put(it, "yue-Hant zh-Hans en".split(" ")) }
        "CN".split(" ").forEach { put(it, "zh-Hans en yue-Hant".split(" ")) }
        "MY SG BN".split(" ").forEach { put(it, "ms en zh-Hans".split(" ")) }
        "IN".split(" ").forEach { put(it, "hi en bn ur".split(" ")) }
        "BD".split(" ").forEach { put(it, "bn en".split(" ")) }
        "PK".split(" ").forEach { put(it, "ur en hi".split(" ")) }
        "ID".split(" ").forEach { put(it, "id en ms".split(" ")) }
        "DZ MA TN".split(" ").forEach { put(it, "ar fr en".split(" ")) }
        "AE BH KW OM QA SA".split(" ").forEach { put(it, "ar en ur".split(" ")) }
        "LB".split(" ").forEach { put(it, "ar fr en".split(" ")) }
        "BE".split(" ").forEach { put(it, "nl fr de en".split(" ")) }
        "CH".split(" ").forEach { put(it, "de fr it en".split(" ")) }
        "LU".split(" ").forEach { put(it, "fr de en".split(" ")) }
        "CA".split(" ").forEach { put(it, "en fr".split(" ")) }
        "US".split(" ").forEach { put(it, "en es-419".split(" ")) }
        "MC".split(" ").forEach { put(it, "fr it en".split(" ")) }
        "BR".split(" ").forEach { put(it, "pt-BR es-419 en".split(" ")) }
        "PT AO CV GW MZ ST TL".split(" ").forEach { put(it, "pt-PT en".split(" ")) }
        "ES".split(" ").forEach { put(it, "es en fr".split(" ")) }
        "KE TZ".split(" ").forEach { put(it, "sw en".split(" ")) }
    }
    fun preferred(preferences: List<String>): String? =
        preferences.firstNotNullOfOrNull { original ->
            val tag = original.replace('_', '-').lowercase(Locale.ROOT)
            if (!tag.matches(Regex("[a-z]{2,3}(-[a-z0-9]{2,8})*"))) return@firstNotNullOfOrNull null
            val base = tag.substringBefore('-')
            val code = when {
                base == "yue" || Regex(
                    "^zh-(hant-)?(hk|mo)(-|$)"
                ).containsMatchIn(tag) -> "yue-Hant"
                tag == "es" || tag == "es-es" -> "es"
                base == "es" -> "es-419"
                base == "pt" -> if (tag == "pt-br" || tag.startsWith("pt-br-")) "pt-BR" else "pt-PT"
                Regex("^zh($|-(hans|cn|sg)(-|$))").containsMatchIn(tag) -> "zh-Hans"
                else -> base
            }
            code.takeIf(offered::contains)
        }

    fun suggestions(preferredLanguages: List<String>, region: String?): List<String> {
        val country = region?.uppercase(Locale.ROOT).orEmpty()
        val geographic = regionalCandidates[country]?.firstOrNull() ?: regional[country] ?: "en"
        val candidates =
            fixed[country] ?: (
                listOfNotNull(preferred(preferredLanguages), geographic) +
                    supplemental[country].orEmpty() + "en"
                )
        return candidates.mapNotNull { preferred(listOf(it)) }.distinct().take(3)
    }

    fun ordered(suggestions: List<String>): List<PreviewLanguage> {
        val rank = suggestions.withIndex().associate { it.value to it.index }
        val collation = suggestions.firstOrNull()?.takeUnless { it == "yue-Hant" } ?: "en"
        val collator = Collator.getInstance(Locale.forLanguageTag(collation)).apply {
            strength =
                Collator.PRIMARY
        }
        return languages.sortedWith(
            compareBy<PreviewLanguage> { rank[it.code] ?: Int.MAX_VALUE }
                .thenComparator { a, b ->
                    collator.compare(a.name, b.name).takeUnless { it == 0 }
                        ?: a.code.compareTo(b.code)
                }
        )
    }

    /** Settings and the release-safe picker sort the same supported subset as onboarding. */
    fun releasedOrder(suggestions: List<String>): List<Pair<String, String>> {
        val available = SupportedLanguages.all.toMap()
        return ordered(suggestions).mapNotNull { language ->
            available[language.code]?.let { language.code to it }
        }
    }

    fun matching(
        query: String,
        options: List<PreviewLanguage>,
        locale: Locale
    ): List<PreviewLanguage> {
        val term = searchKey(query)
        if (term.isEmpty()) return options
        return options.filter { language ->
            val named = Locale.forLanguageTag(language.code)
            val terms = listOf(
                language.code,
                language.name,
                named.getDisplayName(locale),
                named.getDisplayName(Locale.ENGLISH)
            ) +
                if (language.code ==
                    "yue-Hant"
                ) {
                    listOf("Cantonese", "粵語", "香港", "澳門")
                } else {
                    emptyList()
                }
            terms.any { searchKey(it).contains(term) }
        }
    }

    private fun searchKey(value: String): String = Normalizer.normalize(value, Normalizer.Form.NFKD)
        .replace(Regex("[\\p{M}\\p{Cc}ـʻʼ‘’']"), "").replace('_', '-').lowercase(Locale.ROOT).trim()

    private const val RECOMMENDATION_CACHE = "onboarding.languageRegion.preview"
    private const val RECOMMENDATION_TTL = 24 * 60 * 60 * 1000L

    internal fun cachedSuggestions(
        context: Context?,
        preferred: List<String>,
        fallbackRegion: String?
    ): List<String> {
        if (context == null) return suggestions(preferred, fallbackRegion)
        val cache = context.getSharedPreferences(RECOMMENDATION_CACHE, Context.MODE_PRIVATE)
        val age = System.currentTimeMillis() - cache.getLong("resolvedAt", 0L)
        if (age in 0L..RECOMMENDATION_TTL) {
            val country = cache.getString("country", null)
                ?.takeIf { it != "XX" && it.matches(Regex("[A-Z]{2}")) }
            if (country != null) return suggestions(preferred, country)
            if (cache.getString("deviceLanguages", null) == preferred.take(5).joinToString(",")) {
                val hints = cache.getString(
                    "suggestions",
                    null
                )?.split(',').orEmpty().filter(offered::contains).distinct().take(3)
                if (hints.isNotEmpty()) return hints
            }
        }
        return suggestions(preferred, fallbackRegion)
    }

    private fun cacheRecommendation(
        context: Context?,
        preferred: List<String>,
        country: String?,
        hints: List<String>
    ) {
        // Keep the coarse country and recommendation only, never the IP, trace or external response.
        if (context == null || hints.isEmpty()) return
        context.getSharedPreferences(RECOMMENDATION_CACHE, Context.MODE_PRIVATE).edit()
            .putLong("resolvedAt", System.currentTimeMillis())
            .putString("country", country)
            .putString("deviceLanguages", preferred.take(5).joinToString(","))
            .putString("suggestions", hints.joinToString(","))
            .apply()
    }

    /** Country only from our own first-party endpoints. Never persist trace/IP. */
    suspend fun lookup(
        preferred: List<String>,
        fallbackRegion: String?,
        context: Context? = null
    ): List<String> = withContext(Dispatchers.IO) {
        // Cold Android DNS/TLS may take longer than the Mac's warm request.
        // Resolve during the welcome animation rather than silently replacing a
        // known-country order with a device-only guess after 425ms.
        val deadline = System.nanoTime() + 4_000_000_000L
        fun remainingMillis() =
            ((deadline - System.nanoTime()) / 1_000_000L).coerceAtLeast(0).toInt()
        fun fetch(url: String, accept: String, languages: String? = null, maxMillis: Int): String? =
            runCatching {
                val budget = minOf(remainingMillis(), maxMillis)
                if (budget < 100) return@runCatching null
                val connection = URI(url).toURL().openConnection() as HttpURLConnection
                try {
                    val connectBudget = (budget * .6).toInt().coerceAtLeast(50)
                    connection.connectTimeout = connectBudget
                    connection.readTimeout = (budget - connectBudget).coerceAtLeast(50)
                    connection.instanceFollowRedirects = false
                    connection.useCaches = false
                    connection.setRequestProperty("Accept", accept)
                    languages?.let { connection.setRequestProperty("Accept-Language", it) }
                    if (connection.responseCode != 200 || remainingMillis() < 50) {
                        null
                    } else {
                        connection.readTimeout =
                            minOf(connection.readTimeout, remainingMillis()).coerceAtLeast(50)
                        connection.inputStream.use { input ->
                            input.readBytesBounded(4096)?.toString(Charsets.UTF_8)
                        }
                    }
                } finally {
                    connection.disconnect()
                }
            }.getOrNull()
        fun validCountry(code: String?) =
            code?.takeIf { it != "XX" && it.matches(Regex("[A-Z]{2}")) }
        val trace =
            fetch("https://assets.hadithly.app/cdn-cgi/trace", "text/plain", maxMillis = 2_400)
        val country =
            validCountry(
                trace?.lineSequence()?.firstOrNull {
                    it.startsWith("loc=")
                }?.removePrefix("loc=")
            )
        if (country != null) {
            return@withContext suggestions(preferred, country).also {
                cacheRecommendation(context, preferred, country, it)
            }
        }
        val header = preferred.filter { it.matches(Regex("[A-Za-z0-9-]{2,35}")) }.take(5)
            .mapIndexed { index, tag ->
                if (index ==
                    0
                ) {
                    tag
                } else {
                    "$tag;q=0.${10 - index}"
                }
            }.joinToString(",")
        val fallback = fetch(
            "https://hadithly.app/api/site-language",
            "application/json",
            header,
            maxMillis = remainingMillis()
        )
            ?.let { runCatching { JSONObject(it) }.getOrNull() }
        val fallbackCountry = validCountry(fallback?.optString("country"))
        if (fallbackCountry !=
            null
        ) {
            return@withContext suggestions(preferred, fallbackCountry).also {
                cacheRecommendation(context, preferred, fallbackCountry, it)
            }
        }
        // The fallback response can omit its country (older deployment). It
        // cannot contradict a recently verified physical country in that case.
        val verifiedCache = context?.getSharedPreferences(
            RECOMMENDATION_CACHE,
            Context.MODE_PRIVATE
        )
        val cachedCountry = validCountry(verifiedCache?.getString("country", null))
        val cachedAge =
            System.currentTimeMillis() - (verifiedCache?.getLong("resolvedAt", 0L) ?: 0L)
        if (cachedCountry != null && cachedAge in 0L..RECOMMENDATION_TTL) {
            return@withContext suggestions(preferred, cachedCountry)
        }
        val language = fallback?.optString("language")?.takeIf { it.isNotEmpty() }
        if (language != null) {
            val countryFirst = fallback?.optBoolean("countryFirst") == true
            if (countryFirst && language == "ru" &&
                fallbackRegion in listOf("KG", "UZ", "TJ", "TM")
            ) {
                return@withContext suggestions(preferred, fallbackRegion)
            }
            val device = this@PreviewLanguagePolicy.preferred(preferred)
            val recommendations = fallback?.optJSONArray("suggestions")
            val candidates = listOfNotNull(if (countryFirst) language else device ?: language) +
                (0 until (recommendations?.length() ?: 0)).mapNotNull {
                    recommendations?.optString(it)
                } +
                listOfNotNull(device, language, "en")
            val hints = candidates.mapNotNull {
                this@PreviewLanguagePolicy.preferred(listOf(it))
            }.distinct().take(3)
            // Older first-party responses can supply authoritative country-first
            // suggestions without naming the country; retain the hints but no inferred country.
            cacheRecommendation(context, preferred, null, hints)
            return@withContext hints
        }
        cachedSuggestions(context, preferred, fallbackRegion)
    }

    val requestCodes: Set<String> = """
        aa ab ace ach ada ady ae aeb af afh agq ain ak akk akz ale aln alt am an ang anp ar arc
        arn aro arp arq ars arw ary arz as asa ase ast av avk awa ay az ba bal ban bar bas bax bbc
        bbj be bej bem bew bez bfd bfq bg bgc bgn bho bi bik bin bjn bkm bla blo bm bn bo bpy bqi
        br bra brh brx bs bss bua bug bum byn byv ca cad car cay cch ccp ce ceb cgg ch chb chg chk
        chm chn cho chp chr chy cic ckb co cop cps cr crh crj crk crl crm cs csb csw cu cv cy da
        dak dar dav de del den dgr din dje doi dsb dtp dua dum dv dyo dyu dz dzg ebu ee efi egl egy
        eka el elx en enm eo es esu et eu ewo ext fa fan ff fi fil fit fj fo fon fr frc frm
        fro frp frr frs fur fy ga gaa gag gan gay gba gbz gd gez gil gl glk gmh gn goh gon gor got
        grb grc gsw gu guc gur guz gv gwi ha hai hak haw he hi hif hil hit hmn ho hr hsb hsn ht
        hu hup hy hz ia iba ibb id ie ig ii ik ilo inh io is it iu izh ja jam jbo jgo jmc
        jpr jrb jut jv ka kaa kab kac kaj kam kaw kbd kbl kcg kde kea ken kfo kg kgp kha kho khq khw
        ki kiu kj kk kkj kl kln km kmb kn ko koi kok kos kpe kr krc kri krj krl kru ks ksb ksf
        ksh ku kum kut kv kw kxv ky la lad lag lah lam lb lez lfn lg li lij liv lkt lmo ln lo
        lol loz lrc lt ltg lu lua lui lun luo lus luy lv lzh lzz mad maf mag mai mak man mas mde mdf
        mdr men mer mfe mg mga mgh mgo mh mi mic min mk ml mn mnc mni moh mos mr mrj ms mt mua
        mus mwl mwr mwv my mye myv mzn na nan nap naq nb nd nds ne new ng nia niu njo nl nmg nn
        nnh no nog non nov nqo nr nso nus nv nwc ny nym nyn nyo nzi oc oj om or os osa ota pa
        pag pal pam pap pau pcd pcm pdc pdt peo pfl phn pi pl pms pnt pon pqm prg pro ps pt qu quc
        qug raj rap rar rgn rhg rif rm rn ro rof rom rtm ru rue rug rup rw rwk sa sad sah sam saq
        sas sat saz sba sbp sc scn sco sd sdc sdh se see seh sei sel ses sg sga sgs shi shn shu si
        sid sk sl sli sly sm sma smj smn sms sn snk so sog sq sr srn srr ss ssy st stq su suk
        sus sux sv sw swb syc syr szl ta tcy te tem teo ter tet tg th ti tig tiv tk tkl tkr tlh
        tli tly tmh tn to tog tok tpi tr tru trv ts tsd tsi tt ttt tum tvl tw twq ty tyv tzm udm
        ug uga uk umb ur uz vai ve vec vep vi vls vmf vmw vo vot vro vun wa wae wal war was wbp
        wo wuu xal xh xmf xnr xog yao yap yav ybb yi yo yrl yue za zap zbl zea zen zgh zh zu zun
        zza
    """.trimIndent().split(Regex("\\s+")).toSet()
    private val excluded = offered.map { it.substringBefore('-') }.toSet()
    fun requestOptions(query: String, locale: Locale): List<PreviewLanguage> {
        val term = searchKey(query)
        val collator = Collator.getInstance(locale)
        return requestCodes.asSequence().filterNot(excluded::contains).mapNotNull { code ->
            val language = Locale.forLanguageTag(code)
            val english =
                language.getDisplayLanguage(Locale.ENGLISH).takeIf { it != code && it.isNotBlank() }
                    ?: return@mapNotNull null
            val native =
                language.getDisplayLanguage(language).takeIf { it != code && it.isNotBlank() }
                    ?: english
            val local = language.getDisplayLanguage(locale)
            if (term.isEmpty() ||
                listOf(code, english, native, local).any { searchKey(it).contains(term) }
            ) {
                PreviewLanguage(code, native)
            } else {
                null
            }
        }.sortedWith(
            compareBy<PreviewLanguage> { if (it.code == term) 0 else 1 }
                .thenComparator { a, b ->
                    collator.compare(
                        Locale.forLanguageTag(a.code).getDisplayLanguage(locale),
                        Locale.forLanguageTag(b.code).getDisplayLanguage(locale)
                    )
                }
        ).toList()
    }
}

private fun java.io.InputStream.readBytesBounded(limit: Int): ByteArray? {
    val output = java.io.ByteArrayOutputStream()
    val buffer = ByteArray(1024)
    while (true) {
        val count = read(buffer)
        if (count < 0) return output.toByteArray()
        if (output.size() + count > limit) return null
        output.write(buffer, 0, count)
    }
}

internal enum class PreviewLanguageRequestResult(val copy: String) {
    Accepted("Request sent"),
    Duplicate("Language already requested"),
    Limited("Too many requests. Try again later."),
    Disabled("Requests are unavailable right now."),
    Failed("Could not send request");

    val complete: Boolean get() = this == Accepted || this == Duplicate
}

/** Explicit language request: owner builds only use the guarded local endpoint;
 * shipping builds use the flag-gated public mutation on their configured Convex client. */
internal object PreviewLanguageRequests {
    private val STORE get() =
        if (BuildConfig.DEBUG) "languageRequests.preview" else "languageRequests"
    fun completed(context: Context, session: String): Boolean =
        context.getSharedPreferences(STORE, Context.MODE_PRIVATE).getString("completed", null) ==
            session

    private fun localEndpoint(): URI? = runCatching {
        if (!BuildConfig.DEBUG) return null
        val origin = URI(BuildConfig.CONVEX_URL)
        if (origin.scheme != "http" || origin.port !in 1024..65534 ||
            origin.userInfo != null || origin.query != null || origin.fragment != null ||
            !origin.path.orEmpty().let { it.isEmpty() || it == "/" }
        ) {
            return null
        }
        val host = origin.host ?: return null
        val octets = host.split('.').map { it.toIntOrNull() ?: return null }
        if (octets.size != 4 || octets.any { it !in 0..255 } ||
            octets.joinToString(".") != host
        ) {
            return null
        }
        if (!(
                host == "127.0.0.1" || octets[0] == 10 || octets[0] == 172 && octets[1] in 16..31 ||
                    octets[0] == 192 && octets[1] == 168
                )
        ) {
            return null
        }
        URI("http", null, host, origin.port, "/api/mutation", null, null)
    }.getOrNull()

    internal fun hostedAvailable(origin: String, enabled: Boolean): Boolean =
        enabled && runCatching {
            URI(origin).let {
                it.scheme == "https" && it.host?.endsWith(".convex.cloud") == true &&
                    it.host != ".convex.cloud" && it.port == -1 && it.userInfo == null &&
                    it.query == null && it.fragment == null && it.path.orEmpty() in setOf("", "/")
            }
        }.getOrDefault(false)

    val available: Boolean get() = if (BuildConfig.DEBUG) {
        localEndpoint() != null
    } else {
        hostedAvailable(BuildConfig.CONVEX_URL, BuildConfig.LANGUAGE_REQUESTS_ENABLED)
    }

    internal fun requestResult(status: String?): PreviewLanguageRequestResult = when (status) {
        "accepted" -> PreviewLanguageRequestResult.Accepted
        "duplicate", "onboardingComplete" -> PreviewLanguageRequestResult.Duplicate
        "limited" -> PreviewLanguageRequestResult.Limited
        "disabled" -> PreviewLanguageRequestResult.Disabled
        else -> PreviewLanguageRequestResult.Failed
    }

    suspend fun send(
        context: Context,
        code: String,
        session: String
    ): PreviewLanguageRequestResult = withContext(Dispatchers.IO) {
        val uuid = runCatching { UUID.fromString(session).toString() }.getOrNull()
            ?: return@withContext PreviewLanguageRequestResult.Failed
        if (code !in
            PreviewLanguagePolicy.requestCodes
        ) {
            return@withContext PreviewLanguageRequestResult.Failed
        }
        if (!available) return@withContext PreviewLanguageRequestResult.Disabled
        val preferences = context.getSharedPreferences(STORE, Context.MODE_PRIVATE)
        val token =
            preferences.getString("token.$code", null) ?: UUID.randomUUID().toString().also {
                preferences.edit().putString("token.$code", it).commit()
            }
        if (!BuildConfig.DEBUG) {
            // This is the configured app's Convex SDK, not the owner-preview HTTP endpoint.
            // The server owns authorization, opt-in enablement, validation and rate limits.
            val app = context.applicationContext as HadithlyApplication
            val status = try {
                withTimeoutOrNull(8_000) {
                    app.repository.convex.mutation<String>(
                        "languageRequests:request",
                        mapOf("code" to code, "requestId" to token, "onboardingRequestId" to uuid)
                    )
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                null
            }
            val result = requestResult(status)
            if (result.complete) preferences.edit().putString("completed", session).commit()
            return@withContext result
        }
        val endpoint = localEndpoint() ?: return@withContext PreviewLanguageRequestResult.Disabled
        val result = runCatching {
            val connection = endpoint.toURL().openConnection() as HttpURLConnection
            try {
                connection.connectTimeout = 5000
                connection.readTimeout = 5000
                connection.instanceFollowRedirects = false
                connection.useCaches = false
                connection.requestMethod = "POST"
                connection.doOutput = true
                connection.setRequestProperty("Content-Type", "application/json")
                connection.outputStream.use {
                    it.write(
                        JSONObject().put("path", "languageRequests:request")
                            .put(
                                "args",
                                JSONObject().put(
                                    "code",
                                    code
                                ).put("requestId", token).put("onboardingRequestId", uuid)
                            )
                            .put("format", "json").toString().toByteArray(Charsets.UTF_8)
                    )
                }
                if (connection.responseCode != 200) {
                    PreviewLanguageRequestResult.Failed
                } else {
                    val envelope = connection.inputStream.use { it.readBytesBounded(4096) }
                        ?.let { JSONObject(it.toString(Charsets.UTF_8)) }
                    if (envelope?.optString("status") !=
                        "success"
                    ) {
                        PreviewLanguageRequestResult.Failed
                    } else {
                        requestResult(envelope.optString("value"))
                    }
                }
            } finally {
                connection.disconnect()
            }
        }.getOrDefault(PreviewLanguageRequestResult.Failed)
        if (result.complete) preferences.edit().putString("completed", session).commit()
        result
    }
}
