# PeelPage Android Release R8 / ProGuard Rules

# Preserve line numbers and source file names for crash diagnostics
-keepattributes SourceFile,LineNumberTable,Signature,InnerClasses,EnclosingMethod,RuntimeVisibleAnnotations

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

# Room entities and DAOs
-keep class * extends androidx.room.RoomDatabase
-keep @androidx.room.Entity class *
-dontwarn androidx.room.paging.**

# Glance AppWidgets & WorkManager
-keep public class * extends androidx.glance.appwidget.GlanceAppWidgetReceiver
-keep public class * extends androidx.glance.appwidget.GlanceAppWidget
-keep public class * extends androidx.work.CoroutineWorker
-keep public class * extends androidx.work.Worker

# Ktor / OkHttp / SLF4J optional runtime refs
-dontwarn io.ktor.**
-dontwarn org.slf4j.**
-dontwarn java.lang.management.**
-dontwarn javax.naming.**
-dontwarn org.bouncycastle.**
-dontwarn org.conscrypt.**
-dontwarn org.openjsse.**

# Google Tink optional proto/JVM classes
-dontwarn com.google.crypto.tink.**

# Google Play Billing & Firebase optional classes
-dontwarn com.android.billingclient.**
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# JBox2D physics engine
-keep class org.jbox2d.** { *; }
