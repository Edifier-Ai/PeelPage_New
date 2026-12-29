pluginManagement {
    includeBuild("build-logic")
    val isCI = System.getenv("CI") == "true"
    repositories {
        google()
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        mavenCentral()
        gradlePluginPortal()
        if (!isCI) {
            maven("https://maven.aliyun.com/repository/gradle-plugin")
            maven("https://maven.aliyun.com/repository/google")
            maven("https://maven.aliyun.com/repository/public")
            maven("https://mirrors.cloud.tencent.com/nexus/repository/maven-public/")
        }
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    val isCI = System.getenv("CI") == "true"
    repositories {
        google()
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        mavenCentral()
        if (!isCI) {
            maven("https://maven.aliyun.com/repository/google")
            maven("https://maven.aliyun.com/repository/public")
            maven("https://mirrors.cloud.tencent.com/nexus/repository/maven-public/")
        }
        maven("https://jfrog.anythinktech.com/artifactory/overseas_sdk") {
            content {
                includeGroupByRegex("com\\.anythink\\..*")
                includeGroupByRegex("com\\.aggregatortech\\..*")
                includeGroupByRegex("com\\.secmtp\\..*")
                includeGroupByRegex("com\\.tramini\\..*")
            }
        }
        maven("https://dl-maven-android.mintegral.com/repository/mbridge_android_sdk_oversea") {
            content { includeGroupByRegex("com\\.mbridge\\..*") }
        }
        maven("https://artifact.bytedance.com/repository/pangle") {
            content { includeGroupByRegex("com\\.pangle\\..*") }
        }
        maven("https://android-sdk.is.com/") {
            content {
                includeGroupByRegex("com\\.ironsource\\..*")
                includeGroup("com.unity3d.ads-mediation")
            }
        }
    }
}

rootProject.name = "PeelPageAndroid"

include(":app")
include(":core:domain")
include(":core:data")
include(":core:designsystem")
include(":core:platform")
include(":feature:journal")
include(":feature:calendar")
include(":feature:penguin")
include(":feature:market")
include(":feature:social")
include(":widget")
