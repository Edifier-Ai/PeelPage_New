plugins {
    id("peelpage.android.library")
    id("peelpage.android.compose")
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "com.peelpage.penguinjournal.widget"
}

dependencies {
    implementation(project(":core:domain"))
    implementation(project(":core:data"))
    implementation(project(":core:designsystem"))
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.glance.appwidget)
    implementation(libs.androidx.glance.material3)
    implementation(libs.kotlinx.serialization.json)
}
