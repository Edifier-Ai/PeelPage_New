import CoreText
import SwiftUI
import UIKit

enum PeelTypography {
    static let patrickHandName = "PatrickHand-Regular"
    static let gaeguBoldName = "Gaegu-Bold"

    private static let bundledFontResources: [(resource: String, ext: String)] = [
        ("PatrickHand-Regular", "ttf"),
        ("Gaegu-Bold", "ttf")
    ]

    private static var didRegister = false
    private(set) static var registeredFontNames: Set<String> = []

    static func registerBundledFonts(in bundle: Bundle = .main) {
        guard !didRegister else { return }
        didRegister = true

        for item in bundledFontResources {
            guard let url = locateFontURL(resource: item.resource, ext: item.ext, in: bundle) else {
                continue
            }
            var errorRef: Unmanaged<CFError>?
            let ok = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &errorRef)
            if ok || isAlreadyRegistered(errorRef?.takeRetainedValue()) {
                if let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] {
                    for descriptor in descriptors {
                        if let psName = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String {
                            registeredFontNames.insert(psName)
                        }
                    }
                }
            }
        }
    }

    private static func locateFontURL(resource: String, ext: String, in bundle: Bundle) -> URL? {
        if let url = bundle.url(forResource: resource, withExtension: ext, subdirectory: "Fonts") {
            return url
        }
        if let url = bundle.url(forResource: resource, withExtension: ext, subdirectory: "Resources/Fonts") {
            return url
        }
        return bundle.url(forResource: resource, withExtension: ext)
    }

    private static func isAlreadyRegistered(_ error: CFError?) -> Bool {
        guard let error else { return false }
        let code = CFErrorGetCode(error)
        return code == CTFontManagerError.alreadyRegistered.rawValue
    }

    // MARK: - Active Locale Script Detection

    static var activeLanguageCode: String {
        let raw = UserDefaults.standard.string(forKey: "peel.language")
            ?? Locale.current.language.languageCode?.identifier
            ?? "en"
        let lower = raw.lowercased()
        if lower.hasPrefix("zh") { return "zh" }
        if lower.hasPrefix("ja") { return "ja" }
        if lower.hasPrefix("ko") { return "ko" }
        return lower
    }

    static var isActiveLanguageCJK: Bool {
        let code = activeLanguageCode
        return code == "zh" || code == "ja" || code == "ko"
    }

    // MARK: - Core Semantic Styles

    static var displayTitle: Font {
        handwritten(size: 32, relativeTo: .largeTitle, uiStyle: .largeTitle, fallbackWeight: .bold)
    }

    static var pageTitle: Font {
        handwritten(size: 28, relativeTo: .title, uiStyle: .title1, fallbackWeight: .bold)
    }

    static var sectionTitle: Font {
        handwritten(size: 23, relativeTo: .title2, uiStyle: .title2, fallbackWeight: .semibold)
    }

    static var cardTitle: Font {
        handwritten(size: 20, relativeTo: .title3, uiStyle: .title3, fallbackWeight: .semibold)
    }

    static var handwrittenDate: Font {
        handwrittenDate(size: 22, relativeTo: .title2, uiStyle: .title2, fallbackWeight: .semibold)
    }

    static var handwrittenStat: Font {
        handwrittenStat(size: 27, relativeTo: .title2, uiStyle: .title2, fallbackWeight: .bold)
    }

    static var handwrittenNote: Font {
        playfulNote(size: 18, relativeTo: .body, uiStyle: .body, fallbackWeight: .medium)
    }

    static var bubbleText: Font {
        handwritten(size: 17, relativeTo: .callout, uiStyle: .callout, fallbackWeight: .medium)
    }

    static var body: Font {
        scaledRoundedSystemFont(size: 16.5, weight: .regular, uiStyle: .body, monospacedDigits: false, maxPointSize: 23.5)
    }

    static var caption: Font {
        scaledRoundedSystemFont(size: 12.5, weight: .regular, uiStyle: .caption1, monospacedDigits: false, maxPointSize: 17.5)
    }

    static var fishDigits: Font {
        scaledRoundedSystemFont(size: 15, weight: .semibold, uiStyle: .subheadline, monospacedDigits: true, maxPointSize: 21)
            .monospacedDigit()
    }

    // MARK: - Parameterized Helpers

    static func handwritten(
        size: CGFloat,
        relativeTo textStyle: Font.TextStyle = .title3,
        uiStyle: UIFont.TextStyle = .title3,
        fallbackWeight: UIFont.Weight = .semibold
    ) -> Font {
        customWithRoundedFallback(
            postScriptName: patrickHandName,
            secondaryName: gaeguBoldName,
            size: size,
            textStyle: textStyle,
            uiStyle: uiStyle,
            fallbackWeight: fallbackWeight
        )
    }

    static func handwrittenDate(
        size: CGFloat,
        relativeTo textStyle: Font.TextStyle = .title2,
        uiStyle: UIFont.TextStyle = .title2,
        fallbackWeight: UIFont.Weight = .semibold
    ) -> Font {
        if isActiveLanguageCJK {
            return scaledRoundedSystemFont(size: size, weight: fallbackWeight, uiStyle: uiStyle, monospacedDigits: false)
        }
        return handwritten(size: size, relativeTo: textStyle, uiStyle: uiStyle, fallbackWeight: fallbackWeight)
    }

    static func handwrittenStat(
        size: CGFloat,
        relativeTo textStyle: Font.TextStyle = .title2,
        uiStyle: UIFont.TextStyle = .title2,
        fallbackWeight: UIFont.Weight = .bold
    ) -> Font {
        if isActiveLanguageCJK {
            return scaledRoundedSystemFont(size: size, weight: fallbackWeight, uiStyle: uiStyle, monospacedDigits: true)
        }
        return handwritten(size: size, relativeTo: textStyle, uiStyle: uiStyle, fallbackWeight: fallbackWeight)
    }

    static func playfulNote(
        size: CGFloat,
        relativeTo textStyle: Font.TextStyle = .body,
        uiStyle: UIFont.TextStyle = .body,
        fallbackWeight: UIFont.Weight = .medium
    ) -> Font {
        customWithRoundedFallback(
            postScriptName: gaeguBoldName,
            secondaryName: patrickHandName,
            size: size,
            textStyle: textStyle,
            uiStyle: uiStyle,
            fallbackWeight: fallbackWeight
        )
    }

    static func body(
        size: CGFloat,
        weight: Font.Weight = .regular,
        relativeTo uiStyle: UIFont.TextStyle? = nil
    ) -> Font {
        scaledRoundedSystemFont(
            size: size,
            weight: uiFontWeight(weight),
            uiStyle: uiStyle ?? inferredTextStyle(for: size),
            monospacedDigits: false
        )
    }

    static func fishDigits(
        size: CGFloat,
        weight: Font.Weight = .semibold,
        relativeTo uiStyle: UIFont.TextStyle? = nil
    ) -> Font {
        scaledRoundedSystemFont(
            size: size,
            weight: uiFontWeight(weight),
            uiStyle: uiStyle ?? inferredTextStyle(for: size),
            monospacedDigits: true
        )
        .monospacedDigit()
    }

    // MARK: - Cascaded & Dynamic-Type-Scaled Font Construction

    private static func cappedMaxPointSize(for baseSize: CGFloat, isHandwritten: Bool = false) -> CGFloat {
        if baseSize >= 30 { return 44 }
        if baseSize >= 26 { return 39 }
        if baseSize >= 22 { return 33 }
        if baseSize >= 19 { return 28.5 }
        if baseSize >= 16.5 { return 24 }
        if baseSize >= 14.5 { return 21 }
        if baseSize >= 13 { return 19 }
        return min(17.5, baseSize * 1.42)
    }

    private static func scaledRoundedSystemFont(
        size: CGFloat,
        weight: UIFont.Weight,
        uiStyle: UIFont.TextStyle,
        monospacedDigits: Bool,
        maxPointSize: CGFloat? = nil
    ) -> Font {
        let sysFont = UIFont.systemFont(ofSize: size, weight: weight)
        var descriptor = sysFont.fontDescriptor.withDesign(.rounded) ?? sysFont.fontDescriptor
        if monospacedDigits {
            let monoFeature: [UIFontDescriptor.FeatureKey: Int] = [
                .type: kNumberSpacingType,
                .selector: kMonospacedNumbersSelector
            ]
            descriptor = descriptor.addingAttributes([
                .featureSettings: [monoFeature]
            ])
        }
        let baseFont = UIFont(descriptor: descriptor, size: size)
        let cap = maxPointSize ?? cappedMaxPointSize(for: size)
        let scaledFont = UIFontMetrics(forTextStyle: uiStyle).scaledFont(for: baseFont, maximumPointSize: cap)
        return Font(scaledFont)
    }

    private static func inferredTextStyle(for size: CGFloat) -> UIFont.TextStyle {
        if size >= 28 { return .title1 }
        if size >= 22 { return .title2 }
        if size >= 19 { return .title3 }
        if size >= 16.5 { return .body }
        if size >= 15 { return .callout }
        if size >= 13.5 { return .subheadline }
        if size >= 12 { return .footnote }
        return .caption1
    }

    private static func customWithRoundedFallback(
        postScriptName: String,
        secondaryName: String,
        size: CGFloat,
        textStyle: Font.TextStyle,
        uiStyle: UIFont.TextStyle,
        fallbackWeight: UIFont.Weight
    ) -> Font {
        if !didRegister {
            registerBundledFonts()
        }

        // Avoid jarring Latin-only PatrickHand digits/letters clashing next to CJK rounded glyphs
        if isActiveLanguageCJK {
            return scaledRoundedSystemFont(
                size: size,
                weight: fallbackWeight,
                uiStyle: uiStyle,
                monospacedDigits: false
            )
        }

        let resolvedPrimary: String? = {
            if UIFont(name: postScriptName, size: size) != nil { return postScriptName }
            if UIFont(name: secondaryName, size: size) != nil { return secondaryName }
            return nil
        }()

        guard let primaryName = resolvedPrimary else {
            return scaledRoundedSystemFont(
                size: size,
                weight: fallbackWeight,
                uiStyle: uiStyle,
                monospacedDigits: false
            )
        }

        let roundedFallback = UIFont.systemFont(ofSize: size, weight: fallbackWeight)
            .fontDescriptor
            .withDesign(.rounded) ?? UIFont.systemFont(ofSize: size, weight: fallbackWeight).fontDescriptor

        var cascade: [UIFontDescriptor] = []
        if primaryName == patrickHandName, UIFont(name: gaeguBoldName, size: size) != nil {
            cascade.append(UIFontDescriptor(fontAttributes: [.name: gaeguBoldName]))
        }
        cascade.append(roundedFallback)

        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: primaryName,
            .cascadeList: cascade
        ])

        let baseFont = UIFont(descriptor: descriptor, size: size)
        let maxPointSize = cappedMaxPointSize(for: size, isHandwritten: true)
        let scaledFont = UIFontMetrics(forTextStyle: uiStyle).scaledFont(for: baseFont, maximumPointSize: maxPointSize)
        return Font(scaledFont)
    }

    private static func uiFontWeight(_ weight: Font.Weight) -> UIFont.Weight {
        switch weight {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        default: return .regular
        }
    }

    private static func swiftUIWeight(_ weight: UIFont.Weight) -> Font.Weight {
        switch weight {
        case .bold, .heavy, .black: return .bold
        case .semibold: return .semibold
        case .medium: return .medium
        default: return .regular
        }
    }
}
