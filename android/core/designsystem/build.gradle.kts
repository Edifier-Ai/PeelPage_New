plugins {
    id("peelpage.android.library")
    id("peelpage.android.compose")
    id("peelpage.shared.assets")
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "com.peelpage.penguinjournal.core.designsystem"
}

dependencies {
    api(project(":core:domain"))
    implementation(libs.androidx.core.ktx)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.kotlinx.serialization.json)
    api(libs.coil.compose)
    implementation(libs.coil.network.okhttp)

    testImplementation(libs.junit)
}
