dependencies {
    // Smaato
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-smaato:22.7.2.1.3")
    add("runtimeOnly", "com.smaato.android.sdk:smaato-sdk:22.7.2")
    add("runtimeOnly", "com.smaato.android.sdk:smaato-sdk-banner:22.7.2")
    add("runtimeOnly", "com.smaato.android.sdk:smaato-sdk-interstitial:22.7.2")
    add("runtimeOnly", "com.smaato.android.sdk:smaato-sdk-rewarded-ads:22.7.2")
    add("runtimeOnly", "com.smaato.android.sdk:smaato-sdk-native:22.7.2")
    add("runtimeOnly", "com.smaato.android.sdk:smaato-sdk-in-app-bidding:22.7.2")
    add("runtimeOnly", "com.google.android.gms:play-services-ads-identifier:18.2.0")

    // Xiaomi
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-xiaomi:5.1.0.5.1.0")
    add("runtimeOnly", "com.mi.ads:columbus-sdk:5.1.0.5")

    // Taurusx
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-taurusx:1.21.1.1.0")
    add("runtimeOnly", "com.taurusx.tax:ads:1.21.1")

    // Yandex
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-yandex:8.6.0.1.2")
    add("runtimeOnly", "com.yandex.android:mobileads:8.6.0")

    // Opos (keep all excludes per TopOn integration spec)
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-opos:3.26.0.1.1")
    add("runtimeOnly", "com.opos.ad:external-overseas-ad-global-pub:3.26.0") {
        exclude(group = "com.google.android.gms", module = "play-services-ads")
        exclude(group = "com.google.android.gms", module = "play-services-basement")
        exclude(group = "com.google.android.gms", module = "play-services-ads-identifier")
        exclude(group = "com.google.protobuf", module = "protobuf-javalite")
        exclude(group = "com.pangle.global", module = "pag-sdk-ad")
        exclude(group = "com.pangle.global", module = "pag-sdk")
        exclude(group = "com.pangle.global", module = "pag-sdk-m")
        exclude(group = "com.pangle.global", module = "tiktok-business-android-sdk-comp")
        exclude(group = "com.applovin", module = "applovin-sdk")
        exclude(group = "com.vungle", module = "vungle-ads")
        exclude(group = "com.facebook.android", module = "audience-network-sdk")
    }

    // Ogury
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-ogury:5.2.0.1.1")
    add("runtimeOnly", "co.ogury:ogury-sdk:5.2.0")

    // Zmaticoo
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-zmaticoo:2.0.7.1.1.3")
    add("runtimeOnly", "io.github.maticooads:maticoo-android-sdk:2.0.7.1")

    // Fyber
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-fyber:8.5.0.1.1")
    add("runtimeOnly", "com.fyber:marketplace-sdk:8.5.0")
    add("runtimeOnly", "com.google.android.gms:play-services-basement:18.9.0")

    // Mytarget
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-mytarget:5.47.1.1.1")
    add("runtimeOnly", "com.my.target:mytarget-sdk:5.47.1")

    // Huawei
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-huawei:13.4.90.300.1.0")
    add("runtimeOnly", "com.huawei.hms:ads-lite:13.4.90.300")

    // Pubnative
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-pubnative:3.9.3.1.1")
    add("runtimeOnly", "net.pubnative:hybid.sdk:3.9.3")

    // Chartboost
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-chartboost:9.14.1.1.1")
    add("runtimeOnly", "com.chartboost:chartboost-sdk:9.14.1")
    add("runtimeOnly", "com.chartboost:chartboost-mediation-sdk:5.3.0")
    add("runtimeOnly", "com.chartboost:chartboost-core-sdk:1.1.0")
    add("runtimeOnly", "com.chartboost:chartboost-mediation-adapter-chartboost:5.9.14.1.0")
    add("runtimeOnly", "androidx.media3:media3-exoplayer:1.4.1")
    add("runtimeOnly", "androidx.media3:media3-ui:1.4.1")
    add("runtimeOnly", "com.jakewharton.retrofit:retrofit2-kotlinx-serialization-converter:1.0.0")
    add("runtimeOnly", "com.squareup.okhttp3:logging-interceptor:4.11.0")
    add("runtimeOnly", "com.squareup.okhttp3:okhttp:4.12.0")
    add("runtimeOnly", "com.squareup.retrofit2:converter-scalars:2.9.0")
    add("runtimeOnly", "com.squareup.retrofit2:retrofit:2.9.0")

    // Bigo
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-bigo:6.2.0.1.0")
    add("runtimeOnly", "com.bigossp:bigo-ads:6.2.0")

    // Mintegral
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-mintegral:17.2.21.1.2")
    add("runtimeOnly", "com.mbridge.msdk.oversea:mbridge_android_sdk:17.2.21")
    add("runtimeOnly", "androidx.recyclerview:recyclerview:1.3.2")

    // AppLovin
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-applovin:13.7.0.1.0")
    add("runtimeOnly", "com.applovin:applovin-sdk:13.7.0")

    // Inmobi
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-inmobi:11.5.1.1.1")
    add("runtimeOnly", "com.inmobi.monetization:inmobi-ads-kotlin:11.5.1")

    // Admob
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-admob:25.5.0.1.3")
    add("runtimeOnly", "com.google.android.gms:play-services-ads:25.5.0")

    // Pangle
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-pangle:8.4.0.6.1.0")
    add("runtimeOnly", "com.pangle.global:pag-sdk:8.4.0.6")

    // Facebook
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-facebook:6.22.1.1.0")
    add("runtimeOnly", "com.facebook.android:audience-network-sdk:6.22.1")

    // Amazon
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-amazon:11.0.1.1.2")
    add("runtimeOnly", "com.amazon.android:aps-sdk:11.0.1")
    add("runtimeOnly", "com.iabtcf:iabtcf-decoder:2.0.10")

    // Kwai
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-kwai:1.2.26.1.1")
    add("runtimeOnly", "io.github.kwainetwork:adApi:1.2.26")
    add("runtimeOnly", "io.github.kwainetwork:adImpl:1.2.26")
    add("runtimeOnly", "com.google.android.material:material:1.12.0")

    // StartApp
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-startapp:5.3.0.1.1")
    add("runtimeOnly", "com.startapp:inapp-sdk:5.3.0")

    // Maio
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-maio:1.1.16.1.1")
    add("runtimeOnly", "com.maio:android-sdk:1.1.16@aar")

    // Kidoz
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-kidoz:8.9.7.1.2")
    add("runtimeOnly", "net.kidoz.sdk:kidoz-android-native:8.9.7")
    add("runtimeOnly", "org.greenrobot:eventbus:3.3.1")

    // Magnite
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-magnite:0.0.13.1.1")
    add("runtimeOnly", "com.magnite.sdk:ads-sdk:0.0.13")

    // Moloco
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-moloco:4.14.1.1.0")
    add("runtimeOnly", "com.moloco.sdk:moloco-sdk:4.14.1")

    // UnityAds
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-unityads:4.21.0.1.1")
    add("runtimeOnly", "com.unity3d.ads:unity-ads:4.21.0")

    // Vungle
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-vungle:7.8.0.1.0")
    add("runtimeOnly", "com.vungle:vungle-ads:7.8.0")

    // Ironsource
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-ironsource:9.6.0.1.1")
    add("runtimeOnly", "com.unity3d.ads-mediation:mediation-sdk:9.6.0")
    add("runtimeOnly", "com.google.android.gms:play-services-appset:16.0.2")

    // Bidmachine
    add("runtimeOnly", "com.anythink.sdk:adapter-tpn-bidmachine:3.8.0.1.2")
    add("runtimeOnly", "io.bidmachine:ads:3.8.0")
}
