import com.android.build.api.variant.BuildConfigField
import groovy.json.JsonSlurper
import java.net.URI
import java.nio.file.Files
import java.security.KeyStore
import java.security.cert.X509Certificate
import java.util.Base64
import java.util.Properties

// Secrets live in android/secrets.properties (gitignored). Copy
// secrets.properties.example and fill in the real values.
val secrets = Properties().apply {
    val file = rootProject.file("secrets.properties")
    if (file.exists()) {
        file.inputStream().use { load(it) }
    }
}

val productionSecrets = Properties().apply {
    val file = rootProject.file("production.secrets.properties")
    if (file.exists()) {
        file.inputStream().use { load(it) }
    }
}

fun secret(key: String): String = (
    secrets.getProperty(key) ?: System.getenv(key.replace(".", "_").uppercase())
        ?: "PLACEHOLDER_$key"
    )

fun productionSecret(key: String): String = (
    productionSecrets.getProperty(key)
        ?: System.getenv("PRODUCTION_${key.replace(".", "_").uppercase()}")
        ?: "PLACEHOLDER_production.$key"
    )

// Local QA must opt into a debug-signed APK. Ordinary release compilation
// and unit tests do not require a keystore; packaging a publishable artifact does.
val qaReleaseProperty = providers.gradleProperty("hadithlyQaRelease").orNull
require(qaReleaseProperty == null || qaReleaseProperty in setOf("true", "false")) {
    "hadithlyQaRelease must be true or false"
}
val qaRelease = qaReleaseProperty == "true"
fun releaseSigningSecret(key: String, environment: String): String? =
    (productionSecrets.getProperty(key) ?: System.getenv(environment))
        ?.takeIf { it.isNotBlank() && !it.startsWith("PLACEHOLDER_") }

val releaseStoreFile = releaseSigningSecret(
    "signing.storeFile",
    "PRODUCTION_SIGNING_STORE_FILE"
)?.let {
    rootProject.file(it)
}
val releaseStorePassword =
    releaseSigningSecret("signing.storePassword", "PRODUCTION_SIGNING_STORE_PASSWORD")
val releaseKeyAlias = releaseSigningSecret("signing.keyAlias", "PRODUCTION_SIGNING_KEY_ALIAS")
val releaseKeyPassword =
    releaseSigningSecret("signing.keyPassword", "PRODUCTION_SIGNING_KEY_PASSWORD")
val hasPublishableSigning =
    releaseStoreFile?.isFile == true && releaseStorePassword != null &&
        releaseKeyAlias != null && releaseKeyPassword != null

fun verifyPublishableSigning() {
    check(hasPublishableSigning) {
        "Publishable Android release requires the production signing keystore, alias and " +
            "passwords. " +
            "For local emulator APK only, use -PhadithlyQaRelease=true."
    }
    // Do not accidentally accept a copied standard Android debug certificate.
    // No certificate subject, path, password or private key is printed.
    val certificate = runCatching {
        val store = KeyStore.getInstance(
            requireNotNull(releaseStoreFile),
            requireNotNull(releaseStorePassword).toCharArray()
        )
        store.getCertificate(requireNotNull(releaseKeyAlias)) as? X509Certificate
    }.getOrNull()
    check(
        certificate != null &&
            !certificate.subjectX500Principal.name.contains(
                "CN=Android Debug",
                ignoreCase = true
            ) &&
            !releaseKeyAlias.equals("androiddebugkey", ignoreCase = true)
    ) {
        "Publishable release requires a valid non-debug Android signing certificate."
    }
}

val developmentConvexUrl = providers.exec {
    commandLine("python3", rootProject.file("../scripts/local_convex.py"), "android")
}.standardOutput.asText.map { it.trim() }

val useLocalProfile = System.getenv("CONVEX_URL").isNullOrEmpty()
val isolatedConvexUrl = "http://127.0.0.1:3210"
val layeredEdgeDevSite = providers.gradleProperty("hadithlyLayeredEdgeDevSite").orElse("").get()
require(
    layeredEdgeDevSite.isEmpty() ||
        layeredEdgeDevSite == "https://festive-cobra-664.eu-west-1.convex.site"
)

val layeredEdgeProductionEnabled = providers.gradleProperty(
    "hadithlyLayeredEdgeProductionEnabled"
).orElse("false").get()
val layeredEdgeProductionSite = providers.gradleProperty(
    "hadithlyLayeredEdgeProductionSite"
).orElse("").get()
val layeredEdgeProductionCohort = providers.gradleProperty(
    "hadithlyLayeredEdgeProductionCohortApproval"
).orElse("").get()
require(layeredEdgeProductionEnabled in setOf("true", "false"))
require(
    if (layeredEdgeProductionEnabled == "true") {
        val productionClerk = "pk_live_" + Base64.getEncoder().withoutPadding()
            .encodeToString("clerk.hadithly.app$".toByteArray(Charsets.US_ASCII))
        !qaRelease && hasPublishableSigning && layeredEdgeDevSite.isEmpty() &&
            layeredEdgeProductionSite == "https://giddy-ox-648.eu-west-1.convex.site" &&
            layeredEdgeProductionCohort.matches(Regex("[0-9a-f]{64}")) &&
            productionSecret("clerk.publishableKey") == productionClerk
    } else {
        layeredEdgeProductionSite.isEmpty() && layeredEdgeProductionCohort.isEmpty()
    }
) { "Production edge requires a publishable release and explicit reviewed cohort." }

abstract class DevelopmentNetwork : DefaultTask() {
    @get:Input abstract val endpoint: Property<String>

    @get:OutputDirectory abstract val resources: DirectoryProperty

    @TaskAction
    fun generate() {
        val url = URI(endpoint.get())
        val hosts = mutableSetOf("127.0.0.1", "localhost", "10.0.2.2")
        if (url.scheme == "http") hosts.add(url.host)
        val output = resources.file("xml/development_network_security.xml").get().asFile
        output.parentFile.mkdirs()
        output.writeText(
            "<network-security-config><domain-config cleartextTrafficPermitted=\"true\">" +
                hosts.joinToString("") { "<domain includeSubdomains=\"false\">$it</domain>" } +
                "</domain-config></network-security-config>"
        )
    }
}

abstract class DebugTopicCatalog : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val catalog: ConfigurableFileCollection

    @get:OutputDirectory abstract val resources: DirectoryProperty

    @TaskAction
    fun generate() {
        val inputs = catalog.files
        require(inputs.size <= 1)
        val source = inputs.singleOrNull()
        require(source == null || !Files.isSymbolicLink(source.toPath()))
        val directory = resources.get().asFile
        if (directory.exists()) check(directory.deleteRecursively())
        check(directory.mkdirs() || directory.isDirectory)
        source?.copyTo(directory.resolve("reading-topics.json"))
    }
}

val hasGoogleServices = file("google-services.json").exists()

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

// Keep local builds working before a Firebase project is provisioned. Once
// app/google-services.json exists, the standard Google Services resource
// generation is enabled automatically.
if (hasGoogleServices) {
    apply(plugin = "com.google.gms.google-services")
}

android {
    // The same final authored scenery package is shared with iOS. Only this
    // directory and the already credited site audio are shipped; no owner preview directory.
    sourceSets.getByName("main").assets.srcDirs(
        rootProject.file("../shared/onboarding-media"),
        rootProject.file("../shared/book-jackets"),
        rootProject.file("../shared/paywall-hero"),
        rootProject.file("../site/assets/audio")
    )
    androidResources.noCompress.addAll(listOf("mp4", "m4a"))
    namespace = "com.hadithly.app"
    compileSdk { version = release(36) }

    defaultConfig {
        applicationId = "com.hadithly.app"
        minSdk = 26
        targetSdk = 36
        testInstrumentationRunner = "com.hadithly.app.HadithlyVerificationRunner"
        versionCode = 1
        versionName = "0.1.1"

        buildConfigField("String", "LOCAL_QA_KEY", "\"\"")
        buildConfigField("String", "LAYERED_EDGE_DEV_SITE", "\"$layeredEdgeDevSite\"")
        buildConfigField("String", "LAYERED_EDGE_PRODUCTION_SITE", "\"\"")
        buildConfigField("boolean", "LAYERED_EDGE_PRODUCTION_ENABLED", "false")
        buildConfigField("String", "CONVEX_URL", "\"$isolatedConvexUrl\"")
        buildConfigField("String", "CLERK_PUBLISHABLE_KEY", "\"${secret("clerk.publishableKey")}\"")
        buildConfigField("String", "REVENUECAT_API_KEY", "\"${secret("revenuecat.apiKey")}\"")
        buildConfigField("String", "PRIVACY_POLICY_URL", "\"${secret("privacy.url")}\"")
        buildConfigField("String", "TERMS_OF_USE_URL", "\"${secret("terms.url")}\"")
        buildConfigField("boolean", "FIREBASE_CONFIGURED", hasGoogleServices.toString())
        buildConfigField("boolean", "AUTOMATION", "false")
        val betaFeedback = providers.gradleProperty("hadithlyChannel").orNull == "external-beta"
        buildConfigField("boolean", "BETA_FEEDBACK", betaFeedback.toString())
        // Opt-in shipping capability; server LANGUAGE_REQUESTS_ENABLED is independently required.
        val languageRequests = providers.gradleProperty("hadithlyLanguageRequests").orNull == "true"
        buildConfigField("boolean", "LANGUAGE_REQUESTS_ENABLED", languageRequests.toString())
        val feedbackOrigin = providers.gradleProperty("hadithlyFeedbackOrigin").orElse("").get()
        require(feedbackOrigin.isEmpty() || feedbackOrigin == "https://feedback.hadithly.app")
        buildConfigField("String", "FEEDBACK_ORIGIN", "\"$feedbackOrigin\"")
        buildConfigField(
            "boolean",
            "PROTECTED_CORPUS_ENABLED",
            (
                System.getenv("HADITHLY_PROTECTED_CORPUS_ENABLED") ==
                    "YES"
                ).toString()
        )
        buildConfigField(
            "String",
            "DIAGNOSTICS_DSN",
            "\"${secrets.getProperty("diagnostics.dsn", "")}\""
        )
        buildConfigField("String", "DIAGNOSTICS_ENVIRONMENT", "\"development\"")
    }

    if (hasPublishableSigning) {
        signingConfigs.create("publishableRelease") {
            storeFile = releaseStoreFile
            storePassword = releaseStorePassword
            keyAlias = releaseKeyAlias
            keyPassword = releaseKeyPassword
        }
    }
    buildTypes {
        create("automation") {
            initWith(getByName("debug"))
            matchingFallbacks += listOf("debug")
            buildConfigField("boolean", "AUTOMATION", "true")
        }
        release {
            buildConfigField(
                "String",
                "LAYERED_EDGE_PRODUCTION_SITE",
                "\"$layeredEdgeProductionSite\""
            )
            buildConfigField(
                "boolean",
                "LAYERED_EDGE_PRODUCTION_ENABLED",
                layeredEdgeProductionEnabled
            )
            buildConfigField(
                "String",
                "DIAGNOSTICS_DSN",
                "\"${productionSecrets.getProperty("diagnostics.dsn", "")}\""
            )
            buildConfigField("String", "DIAGNOSTICS_ENVIRONMENT", "\"production\"")
            // The debug certificate is never the normal release signing configuration.
            signingConfig = if (qaRelease) {
                signingConfigs.getByName("debug")
            } else {
                signingConfigs.findByName("publishableRelease")
            }
            buildConfigField(
                "String",
                "CONVEX_URL",
                "\"https://giddy-ox-648.eu-west-1.convex.cloud\""
            )
            buildConfigField(
                "String",
                "CLERK_PUBLISHABLE_KEY",
                "\"${productionSecret("clerk.publishableKey")}\""
            )
            buildConfigField(
                "String",
                "REVENUECAT_API_KEY",
                "\"${productionSecret("revenuecat.apiKey")}\""
            )
            buildConfigField(
                "String",
                "PRIVACY_POLICY_URL",
                "\"${productionSecret("privacy.url")}\""
            )
            buildConfigField("String", "TERMS_OF_USE_URL", "\"${productionSecret("terms.url")}\"")
            isMinifyEnabled = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
        create("diagnosticsVerification") {
            initWith(getByName("release"))
            // Explicitly non-publishable diagnostics/automation variant.
            signingConfig = signingConfigs.getByName("debug")
            matchingFallbacks += listOf("release")
            buildConfigField("boolean", "AUTOMATION", "true")
            buildConfigField("String", "CONVEX_URL", "\"$isolatedConvexUrl\"")
            buildConfigField("String", "CLERK_PUBLISHABLE_KEY", "\"${secret("clerk.publishableKey")}\"")
            buildConfigField("String", "REVENUECAT_API_KEY", "\"${secret("revenuecat.apiKey")}\"")
            buildConfigField("String", "DIAGNOSTICS_DSN", "\"${secrets.getProperty("diagnostics.dsn", "")}\"")
            buildConfigField("String", "DIAGNOSTICS_ENVIRONMENT", "\"development\"")
        }
    }
    // Owner-only sample implementation exists only in src/debug. All other
    // variants compile the same fail-closed stub, never the pin or fetcher.
    listOf("release", "automation", "diagnosticsVerification").forEach { name ->
        sourceSets.getByName(name).kotlin.srcDir("src/nonOwner/kotlin")
    }
    listOf("debug", "release", "diagnosticsVerification").forEach { name ->
        sourceSets.getByName(name).kotlin.srcDir("src/nonAutomation/kotlin")
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlin {
        jvmToolchain(21)
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
}

// Fail only when packaging the real release APK/AAB, not when compiling or
// running release unit tests. A QA artifact must never be an uploadable AAB.
val verifyReleaseApkSigning = tasks.register("verifyReleaseApkSigning") {
    doLast { if (!qaRelease) verifyPublishableSigning() }
}
val verifyReleaseBundleSigning = tasks.register("verifyReleaseBundleSigning") {
    doLast {
        check(!qaRelease) {
            "QA release is an emulator APK only; remove hadithlyQaRelease to package a publishable AAB."
        }
        verifyPublishableSigning()
    }
}
// A prerequisite with no outputs runs even when a previous package task is up-to-date.
tasks.configureEach {
    when (name) {
        "assembleRelease", "packageRelease" -> dependsOn(verifyReleaseApkSigning)
        "bundleRelease", "packageReleaseBundle", "signReleaseBundle" -> dependsOn(
            verifyReleaseBundleSigning
        )
    }
}

androidComponents.onVariants { variant ->
    if (variant.buildType == "release" && qaRelease) {
        variant.outputs.forEach { output -> output.outputFileName.set("hadithly-qa-release.apk") }
    }
    val debug = variant.buildType == "debug"
    if (variant.buildType == "release" || (!debug && useLocalProfile)) return@onVariants

    val localProfile = File(System.getenv("HOME"), ".config/hadithly/local-convex.json")
    requireNotNull(variant.buildConfigFields).putAll(
        developmentConvexUrl.map { url ->
            val key = if (useLocalProfile && localProfile.exists()) {
                val profile = JsonSlurper().parse(localProfile) as Map<*, *>
                require(profile["url"] == url)
                (profile["localQaKey"] as String).also {
                    require(it.matches(Regex("[0-9a-f]{64}")))
                }
            } else {
                ""
            }
            mapOf(
                "CONVEX_URL" to BuildConfigField("String", "\"$url\"", null),
                "LOCAL_QA_KEY" to BuildConfigField("String", "\"$key\"", null)
            )
        }
    )
    if (!debug) return@onVariants
    val network = tasks.register<DevelopmentNetwork>("generateDebugNetwork") {
        endpoint.set(developmentConvexUrl)
    }
    variant.sources.res?.addGeneratedSourceDirectory(network, DevelopmentNetwork::resources)
    val topics = tasks.register<DebugTopicCatalog>("stageDebugTopicCatalog") {
        catalog.from(rootProject.fileTree("../catalog/private") { include("reading-topics.json") })
    }
    variant.sources.resources?.addGeneratedSourceDirectory(topics, DebugTopicCatalog::resources)
}

dependencies {
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.lifecycle.runtime.ktx)
    implementation(libs.androidx.lifecycle.viewmodel.ktx)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.activity.compose)
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.ui)
    implementation(libs.androidx.ui.graphics)
    implementation(libs.androidx.ui.tooling.preview)
    implementation(libs.androidx.material3)
    implementation(libs.androidx.material.icons.extended)
    implementation(libs.androidx.navigation.compose)
    implementation("androidx.glance:glance-appwidget:1.1.1")
    implementation(libs.kotlinx.coroutines)
    implementation(libs.kotlinx.serialization)
    implementation(libs.clerk.api)
    implementation(libs.clerk.convex)
    implementation(libs.convex.mobile)
    implementation(platform(libs.firebase.bom))
    implementation(libs.firebase.messaging)
    implementation("io.sentry:sentry-android-core:8.60.0")
    implementation("com.squareup.okhttp3:okhttp:5.4.0")
    implementation("com.google.android.play:integrity:1.6.0")
    implementation(libs.revenuecat.purchases)

    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
    androidTestImplementation(platform(libs.androidx.compose.bom))
    androidTestImplementation(libs.androidx.compose.ui.test.junit4)
    androidTestImplementation(libs.androidx.test.ext.junit)
    androidTestImplementation(libs.androidx.test.runner)

    debugImplementation(libs.androidx.ui.tooling)
    debugImplementation(libs.androidx.compose.ui.test.manifest)
}
