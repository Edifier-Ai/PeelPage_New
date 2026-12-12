# PeelPage Android — R8 / ProGuard keep rules

# Keep line numbers & source files for readable release crash stack traces
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# Kotlin reflection / annotations / metadata
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod,RuntimeVisibleAnnotations,RuntimeVisibleParameterAnnotations,RuntimeVisibleTypeAnnotations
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

# Ktor / OkHttp / Coroutines
-keep class io.ktor.** { *; }
-dontwarn io.ktor.**
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn javax.annotation.**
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
-dontwarn javax.annotation.**

# Google Play Billing 7
-keep class com.android.billingclient.api.** { *; }
-keep class com.android.vending.billing.** { *; }
-dontwarn com.android.billingclient.**

# Jetpack Glance App Widgets & Receivers
-keep class * extends androidx.glance.appwidget.GlanceAppWidget
-keep class * extends androidx.glance.appwidget.GlanceAppWidgetReceiver
-keep class com.peelpage.penguinjournal.widget.** { *; }

# AndroidX Biometric & WorkManager
-keep class androidx.biometric.** { *; }
-keep class * extends androidx.work.CoroutineWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class com.peelpage.penguinjournal.core.platform.notification.PeelNotificationWorker { *; }

# Jetpack Compose
-keep class androidx.compose.runtime.** { *; }
-dontwarn androidx.compose.**

# Coil 3
-dontwarn coil3.**
