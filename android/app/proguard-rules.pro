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
