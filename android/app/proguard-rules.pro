# PeelPage Android — R8 / ProGuard keep rules

# Preserve line numbers and source file names for crash diagnostics
-keepattributes SourceFile,LineNumberTable,Signature,InnerClasses,EnclosingMethod,RuntimeVisibleAnnotations,RuntimeVisibleParameterAnnotations,RuntimeVisibleTypeAnnotations
-renamesourcefileattribute SourceFile
-keep class kotlin.Metadata { *; }

# kotlinx.serialization
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.AnnotationsKt
-keepclassmembers class kotlinx.serialization.json.** {
    *** Companion;
}
-keepclasseswithmembers class kotlinx.serialization.json.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class com.peelpage.penguinjournal.**$$serializer { *; }
-keepclassmembers class com.peelpage.penguinjournal.** {
    *** Companion;
}
-keepclasseswithmembers class com.peelpage.penguinjournal.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep @kotlinx.serialization.Serializable class com.peelpage.penguinjournal.** { *; }
-keep class * implements kotlinx.serialization.KSerializer { *; }

# Room entities, DAOs, and generated database implementations
-keep class * extends androidx.room.RoomDatabase
-keep @androidx.room.Entity class com.peelpage.penguinjournal.** { *; }
-keep @androidx.room.Dao interface com.peelpage.penguinjournal.** { *; }
-keep class com.peelpage.penguinjournal.core.data.db.**_Impl { *; }
-dontwarn androidx.room.paging.**

# Ktor / OkHttp / Coroutines / SLF4J
-keep class io.ktor.** { *; }
-dontwarn io.ktor.**
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn javax.annotation.**
-dontwarn java.lang.management.**
-dontwarn javax.naming.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
-dontwarn org.slf4j.**
-keepnames class kotlinx.coroutines.internal.MainDispatcherFactory {}
-keepnames class kotlinx.coroutines.CoroutineExceptionHandler {}

# Google Tink (tink-android)
-keep class com.google.crypto.tink.** { *; }
-dontwarn com.google.crypto.tink.**
-dontwarn com.google.errorprone.annotations.**

# Google Play Billing 7 & Firebase optional classes
-keep class com.android.billingclient.api.** { *; }
-keep class com.android.vending.billing.** { *; }
-dontwarn com.android.billingclient.**
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# Jetpack Glance App Widgets & Receivers
-keep public class * extends androidx.glance.appwidget.GlanceAppWidget
-keep public class * extends androidx.glance.appwidget.GlanceAppWidgetReceiver
-keep class com.peelpage.penguinjournal.widget.** { *; }

# AndroidX Biometric & WorkManager
-keep class androidx.biometric.** { *; }
-keep public class * extends androidx.work.Worker
-keep public class * extends androidx.work.CoroutineWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class com.peelpage.penguinjournal.core.platform.notification.PeelNotificationWorker { *; }

# Jetpack Compose & Coil 3
-keep class androidx.compose.runtime.** { *; }
-dontwarn androidx.compose.**
-dontwarn coil3.**

# JBox2D physics engine
-keep class org.jbox2d.** { *; }
# TopOn Non-China SDK & Mediation Adapters
-dontwarn com.secmtp.**
-keep class com.secmtp.** { *; }
-keep public class * extends com.secmtp.sdk.core.api.ATBaseAdAdapter { *; }
-dontwarn com.anythink.**
-keep class com.anythink.** { *; }
-dontwarn com.tramini.**
-keep class com.tramini.** { *; }
-dontwarn com.aggregatortech.**
-keep class com.aggregatortech.** { *; }

# Adjust v5 SDK & Google Play Install Referrer / Ads Identifier
-keep class com.adjust.sdk.** { *; }
-keep class com.google.android.gms.common.ConnectionResult {
    int SUCCESS;
}
-keep class com.google.android.gms.ads.identifier.AdvertisingIdClient {
    com.google.android.gms.ads.identifier.AdvertisingIdClient$Info getAdvertisingIdInfo(android.content.Context);
}
-keep class com.google.android.gms.ads.identifier.AdvertisingIdClient$Info {
    java.lang.String getId();
    boolean isLimitAdTrackingEnabled();
}
-keep public class com.android.installreferrer.** { *; }

-keepclassmembers class * implements android.os.Parcelable {
    public static final ** CREATOR;
}

# Strip verbose/debug/info logs from release builds
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
}
