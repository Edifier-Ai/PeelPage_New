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
                includeGroup("com.mi.ads")
            }
        }
        maven("https://s3.amazonaws.com/smaato-sdk-releases/") {
            content { includeGroupByRegex("com\\.smaato\\..*") }
        }
        maven("https://artifact.taurusx.com/artifactory/taurusx-sdk") {
            content { includeGroupByRegex("com\\.taurusx\\..*") }
        }
        maven("https://maven.columbus.heytapmobi.com/repository/Releases_ad") {
            credentials {
                username = "adUser"
                password = "5f83c8812d984d58875fee1614d7f9de"
            }
            content {
                includeGroupByRegex("com\\.opos\\..*")
                includeGroupByRegex("com\\.oplus\\..*")
                includeGroupByRegex("com\\.nearme.*")
                includeGroupByRegex("com\\.heytap\\..*")
            }
        }
        maven("https://maven.columbus.heytapmobi.com/repository/maven-public/") {
            credentials {
                username = "cmuser"
                password = "c0b08da17ery566c3870fed67789bcb36abc2e32"
            }
            content {
                includeGroupByRegex("com\\.opos\\..*")
                includeGroupByRegex("com\\.oplus\\..*")
                includeGroupByRegex("com\\.nearme.*")
                includeGroupByRegex("com\\.heytap\\..*")
            }
        }
        maven("https://maven.ogury.co") {
            content { includeGroupByRegex("co\\.ogury.*") }
        }
        maven("https://developer.huawei.com/repo/") {
            content { includeGroupByRegex("com\\.huawei\\..*") }
        }
        maven("https://verve.jfrog.io/artifactory/verve-gradle-release") {
            content {
                includeGroupByRegex("net\\.pubnative.*")
                includeGroupByRegex("com\\.verve.*")
            }
        }
        maven("https://cboost.jfrog.io/artifactory/chartboost-ads") {
            content {
                includeGroupByRegex("com\\.chartboost.*")
                includeGroupByRegex("com\\.iab\\.omid.*")
            }
        }
        maven("https://cboost.jfrog.io/artifactory/chartboost-mediation") {
            content { includeGroupByRegex("com\\.chartboost.*") }
        }
        maven("https://cboost.jfrog.io/artifactory/chartboost-core") {
            content { includeGroupByRegex("com\\.chartboost.*") }
        }
        maven("https://dl-maven-android.mintegral.com/repository/mbridge_android_sdk_oversea") {
            content { includeGroupByRegex("com\\.mbridge\\..*") }
        }
        maven("https://artifact.bytedance.com/repository/pangle") {
            content { includeGroupByRegex("com\\.pangle\\..*") }
        }
        maven("https://imobile-maio.github.io/maven") {
            content { includeGroupByRegex("com\\.maio.*") }
        }
        maven("https://android-sdk.is.com/") {
            content {
                includeGroupByRegex("com\\.ironsource\\..*")
                includeGroup("com.unity3d.ads-mediation")
            }
        }
        maven("https://artifactory.bidmachine.io/bidmachine") {
            content {
                includeGroupByRegex("io\\.bidmachine.*")
                includeGroupByRegex("com\\.explorestack.*")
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
