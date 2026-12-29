plugins {
    id("peelpage.android.library")
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "com.peelpage.penguinjournal.core.platform"
}

dependencies {
    api(project(":core:domain"))
    implementation(project(":core:data"))
    implementation(project(":core:designsystem"))
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.appcompat)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.androidx.biometric)
    implementation(libs.androidx.work.runtime.ktx)
    implementation(libs.billing.ktx)
    implementation(libs.androidx.credentials)
    implementation(libs.androidx.credentials.play.services.auth)
    implementation(libs.google.id)
    implementation(platform(libs.firebase.bom))
    implementation(libs.firebase.analytics)
    implementation(libs.firebase.crashlytics)

    // TopOn Non-China SDK v6.6.45.1 core and Adx/Tramini plugins
    implementation("com.anythink.sdk:core-tpn:6.6.45.1")
    implementation("androidx.browser:browser:1.8.0")
    implementation("com.anythink.sdk:adapter-tpn-agt:6.5.87.1.0")
    implementation("com.aggregatortech.sdk:agt-ovsdk:6.5.87")
    implementation("com.anythink.sdk:tramini-plugin-tpn:6.6.45.1")

    // Adjust v5 attribution and Google UMP GDPR consent SDK
    implementation("com.adjust.sdk:adjust-android:5.8.1")
    implementation("com.android.installreferrer:installreferrer:2.2")
    implementation("com.google.android.gms:play-services-ads-identifier:18.2.0")
    implementation("com.google.android.ump:user-messaging-platform:4.0.0")

    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
}
