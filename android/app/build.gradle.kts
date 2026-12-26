import com.android.build.api.variant.BuildConfigField
import groovy.json.JsonSlurper
import java.net.URI
import java.nio.file.Files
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

fun secret(key: String): String =
    (secrets.getProperty(key) ?: System.getenv(key.replace(".", "_").uppercase()) ?: "PLACEHOLDER_$key")

fun productionSecret(key: String): String =
    (productionSecrets.getProperty(key)
        ?: System.getenv("PRODUCTION_${key.replace(".", "_").uppercase()}")
        ?: "PLACEHOLDER_production.$key")

val developmentConvexUrl = providers.exec {
    commandLine("python3", rootProject.file("../scripts/local_convex.py"), "android")
}.standardOutput.asText.map { it.trim() }

val useLocalProfile = System.getenv("CONVEX_URL").isNullOrEmpty()
val isolatedConvexUrl = "http://127.0.0.1:3210"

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
        buildConfigField("String", "HADITHLY_LAYERED_EDGE", "\"\"")
        buildConfigField("String", "CONVEX_URL", "\"$isolatedConvexUrl\"")
        buildConfigField("String", "CLERK_PUBLISHABLE_KEY", "\"${secret("clerk.publishableKey")}\"")
        buildConfigField("String", "REVENUECAT_API_KEY", "\"${secret("revenuecat.apiKey")}\"")
        buildConfigField("String", "PRIVACY_POLICY_URL", "\"${secret("privacy.url")}\"")
        buildConfigField("String", "TERMS_OF_USE_URL", "\"${secret("terms.url")}\"")
        buildConfigField("boolean", "FIREBASE_CONFIGURED", hasGoogleServices.toString())
        buildConfigField("boolean", "AUTOMATION", "false")
        val betaFeedback = providers.gradleProperty("hadithlyChannel").orNull == "external-beta"
        buildConfigField("boolean", "BETA_FEEDBACK", betaFeedback.toString())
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

    buildTypes {
        create("automation") {
            initWith(getByName("debug"))
            matchingFallbacks += listOf("debug")
            buildConfigField("boolean", "AUTOMATION", "true")
        }
        release {
            buildConfigField("String", "DIAGNOSTICS_DSN", "\"${productionSecrets.getProperty("diagnostics.dsn", "")}\"")
            buildConfigField("String", "DIAGNOSTICS_ENVIRONMENT", "\"production\"")
            // Local release evidence runs on the emulator, which requires a
            // signed APK; signing with the debug key matches the SHA-1
            // registered with Google for local release testing.
            signingConfig = signingConfigs.getByName("debug")
            buildConfigField("String", "CONVEX_URL", "\"https://giddy-ox-648.eu-west-1.convex.cloud\"")
            buildConfigField("String", "CLERK_PUBLISHABLE_KEY", "\"${productionSecret("clerk.publishableKey")}\"")
            buildConfigField("String", "REVENUECAT_API_KEY", "\"${productionSecret("revenuecat.apiKey")}\"")
            buildConfigField("String", "PRIVACY_POLICY_URL", "\"${productionSecret("privacy.url")}\"")
            buildConfigField("String", "TERMS_OF_USE_URL", "\"${productionSecret("terms.url")}\"")
            isMinifyEnabled = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
        create("diagnosticsVerification") {
            initWith(getByName("release"))
            matchingFallbacks += listOf("release")
            buildConfigField("boolean", "AUTOMATION", "true")
            buildConfigField("String", "CONVEX_URL", "\"$isolatedConvexUrl\"")
            buildConfigField("String", "CLERK_PUBLISHABLE_KEY", "\"${secret("clerk.publishableKey")}\"")
            buildConfigField("String", "REVENUECAT_API_KEY", "\"${secret("revenuecat.apiKey")}\"")
            buildConfigField("String", "DIAGNOSTICS_DSN", "\"${secrets.getProperty("diagnostics.dsn", "")}\"")
            buildConfigField("String", "DIAGNOSTICS_ENVIRONMENT", "\"development\"")
        }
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

androidComponents.onVariants { variant ->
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
            val edge = System.getenv("HADITHLY_LAYERED_EDGE")?.takeIf {
                debug && it.startsWith("$url|") &&
                    it.substringAfter('|').matches(Regex("[0-9a-f]{64}"))
            }.orEmpty()
            mapOf(
                "HADITHLY_LAYERED_EDGE" to BuildConfigField("String", "\"$edge\"", null),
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
