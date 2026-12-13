plugins {
    id("peelpage.android.library")
    id("peelpage.android.compose")
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "com.peelpage.penguinjournal.feature.calendar"
}

dependencies {
    implementation(project(":core:domain"))
    implementation(project(":core:data"))
    implementation(project(":core:designsystem"))
    implementation(project(":core:platform"))
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.jbox2d)

    testImplementation(libs.junit)
}
