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

    static var handwrittenNote: Font {
        playfulNote(size: 18, relativeTo: .body, uiStyle: .body, fallbackWeight: .medium)
    }

    static var bubbleText: Font {
        handwritten(size: 17, relativeTo: .callout, uiStyle: .callout, fallbackWeight: .medium)
    }

    static var body: Font {
        .system(.body, design: .rounded)
    }

    static var caption: Font {
        .system(.caption, design: .rounded)
    }

    static var fishDigits: Font {
        .system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit()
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

    static func body(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func fishDigits(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }

    // MARK: - Cascaded Font Construction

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

        let resolvedPrimary: String? = {
            if UIFont(name: postScriptName, size: size) != nil { return postScriptName }
            if UIFont(name: secondaryName, size: size) != nil { return secondaryName }
            return nil
        }()

        guard let primaryName = resolvedPrimary else {
            return .system(textStyle, design: .rounded).weight(swiftUIWeight(fallbackWeight))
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
        let scaledFont = UIFontMetrics(forTextStyle: uiStyle).scaledFont(for: baseFont)
        return Font(scaledFont)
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
