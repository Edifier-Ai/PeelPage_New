// Tier-1 overseas Google Play mediation networks via TopOn Non-China SDK.
// Unneeded regional/child-directed adapters are excluded to minimize APK size,
// manifest permissions, R8 warnings, and Data Safety surface area.
dependencies {
    // AdMob
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-admob:25.5.0.1.3")
    add("runtimeOnly", "com.google.android.gms:play-services-ads:25.5.0")

    // AppLovin
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-applovin:13.7.0.1.0")
    add("runtimeOnly", "com.applovin:applovin-sdk:13.7.0")

    // Meta Audience Network
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-facebook:6.22.1.1.0")
    add("runtimeOnly", "com.facebook.android:audience-network-sdk:6.22.1")

    // Unity Ads
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-unityads:4.21.0.1.1")
    add("runtimeOnly", "com.unity3d.ads:unity-ads:4.21.0")

    // ironSource
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-ironsource:9.6.0.1.1")
    add("runtimeOnly", "com.unity3d.ads-mediation:mediation-sdk:9.6.0")
    add("runtimeOnly", "com.google.android.gms:play-services-appset:16.0.2")

    // Liftoff / Vungle
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-vungle:7.8.0.1.0")
    add("runtimeOnly", "com.vungle:vungle-ads:7.8.0")

    // Mintegral
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-mintegral:17.2.21.1.2")
    add("runtimeOnly", "com.mbridge.msdk.oversea:mbridge_android_sdk:17.2.21")
    add("runtimeOnly", "androidx.recyclerview:recyclerview:1.3.2")

    // Pangle
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-pangle:8.4.0.6.1.0")
    add("runtimeOnly", "com.pangle.global:pag-sdk:8.4.0.6")

    // InMobi
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-inmobi:11.5.1.1.1")
    add("runtimeOnly", "com.inmobi.monetization:inmobi-ads-kotlin:11.5.1")

    // Bigo Ads
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-bigo:6.2.0.1.0")
    add("runtimeOnly", "com.bigossp:bigo-ads:6.2.0")
}
