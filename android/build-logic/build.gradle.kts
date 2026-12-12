import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    `kotlin-dsl`
}

layout.buildDirectory.set(file("/tmp/PeelPageAndroidBuild/build_logic"))

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

dependencies {
    compileOnly(libs.android.gradlePlugin)
    compileOnly(libs.kotlin.gradlePlugin)
    compileOnly(libs.compose.gradlePlugin)
    compileOnly(libs.detekt.gradlePlugin)
}

gradlePlugin {
    plugins {
        register("peelJvmLibrary") {
            id = "peelpage.jvm.library"
            implementationClass = "PeelJvmLibraryPlugin"
        }
        register("peelAndroidLibrary") {
            id = "peelpage.android.library"
            implementationClass = "PeelAndroidLibraryPlugin"
        }
        register("peelAndroidCompose") {
            id = "peelpage.android.compose"
            implementationClass = "PeelAndroidComposePlugin"
        }
        register("peelSharedAssets") {
            id = "peelpage.shared.assets"
            implementationClass = "PeelSharedAssetsPlugin"
        }
    }
}
