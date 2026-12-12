import PenguinCore
import SwiftUI
import UIKit

enum ImageSizing {
    static func thumbnail(_ image: UIImage, maxEdge: CGFloat = 480) -> Data? {
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, maxEdge / max(longest, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.jpegData(withCompressionQuality: 0.72) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

enum FreeTextBackdropStyle: String, CaseIterable, Identifiable {
    case plain = "plain"
    case paperCard = "paper_card"
    case tapeLabel = "tape_label"
    case stickyButter = "sticky_butter"

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .plain: return "editor.textBox.style.plain"
        case .paperCard: return "editor.textBox.style.card"
        case .tapeLabel: return "editor.textBox.style.tape"
        case .stickyButter: return "editor.textBox.style.sticky"
        }
    }

    var iconName: String {
        switch self {
        case .plain: return "textformat"
        case .paperCard: return "doc.plaintext"
        case .tapeLabel: return "tag"
        case .stickyButter: return "note.text"
        }
    }

    static func resolved(for item: CanvasItem) -> FreeTextBackdropStyle {
        if let raw = item.frameStyleId, let style = FreeTextBackdropStyle(rawValue: raw) {
            return style
        }
        return item.type == "sticky_note" ? .stickyButter : .plain
    }

    func contentInsets(scale: CGFloat = 1.0) -> UIEdgeInsets {
        switch self {
        case .plain:
            return UIEdgeInsets(top: 6 * scale, left: 8 * scale, bottom: 6 * scale, right: 8 * scale)
        case .paperCard:
            return UIEdgeInsets(top: 10 * scale, left: 12 * scale, bottom: 10 * scale, right: 12 * scale)
        case .tapeLabel:
            return UIEdgeInsets(top: 7 * scale, left: 12 * scale, bottom: 7 * scale, right: 12 * scale)
        case .stickyButter:
            return UIEdgeInsets(top: 12 * scale, left: 11 * scale, bottom: 11 * scale, right: 11 * scale)
        }
    }
}

enum FreeTextInkToken: String, CaseIterable, Identifiable {
    case ink
    case lavender
    case sage
    case coral
    case polar
    case wood

    var id: String { rawValue }

    static func resolved(for item: CanvasItem) -> FreeTextInkToken {
        item.textColorToken.flatMap(FreeTextInkToken.init(rawValue:)) ?? .ink
    }

    var uiColor: UIColor {
        switch self {
        case .ink:
            return UIColor(named: "inkPrimary") ?? .label
        case .lavender:
            return UIColor(named: "accentLavender") ?? UIColor(red: 0.48, green: 0.41, blue: 0.67, alpha: 1.0)
        case .sage:
            return UIColor { traits in
                if traits.userInterfaceStyle == .dark {
                    return UIColor(named: "waxSage")?.resolvedColor(with: traits)
                        ?? UIColor(red: 0.745, green: 0.886, blue: 0.753, alpha: 1.0)
                }
                return UIColor(red: 0.212, green: 0.396, blue: 0.243, alpha: 1.0)
            }
        case .coral:
            return UIColor(named: "accentCoralSoft") ?? UIColor(red: 0.78, green: 0.36, blue: 0.31, alpha: 1.0)
        case .polar:
            return UIColor(named: "accentPolarBlue") ?? UIColor(red: 0.30, green: 0.50, blue: 0.68, alpha: 1.0)
        case .wood:
            return UIColor(named: "woodDark") ?? UIColor(red: 0.42, green: 0.30, blue: 0.21, alpha: 1.0)
        }
    }

    var swiftUIColor: Color {
        switch self {
        case .ink: return Palette.ink
        case .lavender: return Palette.lavender
        case .sage: return Color(uiColor: Self.sage.uiColor)
        case .coral: return Palette.coral
        case .polar: return Palette.polar
        case .wood: return Palette.woodDark
        }
    }
}

enum FreeTextAlignment: String, CaseIterable, Identifiable {
    case leading
    case center
    case trailing

    var id: String { rawValue }

    static func resolved(for item: CanvasItem) -> FreeTextAlignment {
        item.textAlignment.flatMap(FreeTextAlignment.init(rawValue:)) ?? .leading
    }

    var nsTextAlignment: NSTextAlignment {
        switch self {
        case .leading: return .left
        case .center: return .center
        case .trailing: return .right
        }
    }

    var swiftUIAlignment: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var frameAlignment: Alignment {
        switch self {
        case .leading: return .topLeading
        case .center: return .top
        case .trailing: return .topTrailing
        }
    }

    var iconName: String {
        switch self {
        case .leading: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .trailing: return "text.alignright"
        }
    }

    var next: FreeTextAlignment {
        switch self {
        case .leading: return .center
        case .center: return .trailing
        case .trailing: return .leading
        }
    }
}

enum FreeTextMetrics {
    static func isTextItem(_ item: CanvasItem) -> Bool {
        item.type == "text_box" || item.type == "sticky_note"
    }

    static func lineSpacing(scale: CGFloat = 1.0) -> CGFloat {
        4.0 * scale
    }

    static func resolvedFont(
        for item: CanvasItem,
        defaultFace: JournalTypeface,
        defaultSize: Double,
        scale: CGFloat = 1.0
    ) -> UIFont {
        var traits: UIFontDescriptor.SymbolicTraits = []
        if item.isBold == true { traits.insert(.traitBold) }
        if item.isItalic == true { traits.insert(.traitItalic) }

        if item.type == "sticky_note", item.fontID == nil {
            let size = max(10.0, (item.fontSize ?? 15.0) * Double(scale))
            if traits.isEmpty,
               !PeelTypography.isActiveLanguageCJK,
               let patrick = UIFont(name: PeelTypography.patrickHandName, size: size) {
                return patrick
            }
            return ComposerView.font(face: .rounded, size: size, traits: traits)
        }

        let face = item.fontID.flatMap(JournalTypeface.init(rawValue:)) ?? defaultFace
        let size = max(10.0, (item.fontSize ?? defaultSize) * Double(scale))
        return ComposerView.font(face: face, size: size, traits: traits)
    }

    static func paragraphStyle(for item: CanvasItem, scale: CGFloat = 1.0) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing(scale: scale)
        style.alignment = FreeTextAlignment.resolved(for: item).nsTextAlignment
        return style
    }

    static func measureHeight(
        for item: CanvasItem,
        width: CGFloat,
        defaultFace: JournalTypeface,
        defaultSize: Double,
        placeholder: String,
        scale: CGFloat = 1.0
    ) -> CGFloat {
        let backdrop = FreeTextBackdropStyle.resolved(for: item)
        let insets = backdrop.contentInsets(scale: scale)
        let textWidth = max(24, width - insets.left - insets.right)
        let font = resolvedFont(for: item, defaultFace: defaultFace, defaultSize: defaultSize, scale: scale)
        let pStyle = paragraphStyle(for: item, scale: scale)

        let raw = item.caption ?? ""
        let sample: String
        if raw.isEmpty {
            sample = placeholder.isEmpty ? "Ag" : placeholder
        } else if raw.hasSuffix("\n") {
            sample = raw + " "
        } else {
            sample = raw
        }

        let rect = (sample as NSString).boundingRect(
            with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font, .paragraphStyle: pStyle],
            context: nil
        )
        let textHeight = max(ceil(font.lineHeight), ceil(rect.height))
        let total = textHeight + insets.top + insets.bottom + 4 * scale

        if item.type == "sticky_note" {
            return max(width * 0.88, 96 * scale, total)
        }
        if backdrop == .stickyButter {
            return max(width * 0.68, 82 * scale, total)
        }
        return max(38 * scale, total)
    }
}

struct SelectionAccessibilityLabels: Equatable {
    var delete: String = "Delete"
    var bringToFront: String = "Bring to front"
    var resizeRotate: String = "Drag to resize and rotate"
    var edit: String = "Edit text"
}

final class ComposerBridge: ObservableObject {
    weak var view: ComposerView?
    var onChange: (() -> Void)?
    var onBeforeCanvasMutation: (() -> Void)?
    var onDeletePiece: ((CanvasItem) -> Void)?
    var onTextActivity: (() -> Void)?
    var onPieceDropped: (() -> Void)?
    var onEditingChanged: ((Bool) -> Void)?
    var onFormattingChanged: ((Bool, Bool) -> Void)?
    var onSelectionChanged: ((String?) -> Void)?
    var onFreeTextEditingChanged: ((String?) -> Void)?
    var onPlaceTextAtPoint: ((CGPoint) -> Void)?
    var isDirty = false

    func replace(canvas: CanvasDocument) { view?.setCanvas(canvas) }
    func rtf() -> Data? { view?.rtfData() }
    func plain() -> String { view?.textView.text ?? "" }
    func currentCanvas() -> CanvasDocument { view?.canvas ?? .empty }
    func toggleChecklist() { view?.toggleChecklist() }
    func toggleBold() { view?.toggleBold() }
    func toggleItalic() { view?.toggleItalic() }
    func insert(_ text: String) { view?.insert(text) }
    func applyTypography(face: JournalTypeface, size: Double, spacing: Double) {
        view?.applyTypography(face: face, size: size, spacing: spacing)
    }
    func bouncePiece(id: String) { view?.bouncePiece(id: id) }
    func selectPiece(id: String?) { view?.selectPiece(id: id) }
    func beginEditingTextBox(id: String) { view?.beginEditingFreeText(id: id) }
    func endEditingTextBox(removeIfEmpty: Bool = true, clearSelection: Bool = true) {
        view?.endEditingFreeText(removeIfEmpty: removeIfEmpty, clearSelection: clearSelection)
    }
    func syncActiveFreeTextIfNeeded() { view?.syncActiveFreeTextCaption() }
    func setPlacingTextMode(_ active: Bool) { view?.setPlacingTextMode(active) }
    var canUndoBodyText: Bool {
        guard let view, view.textView.isFirstResponder else { return false }
        return view.textView.undoManager?.canUndo == true
    }

    @discardableResult
    func undoBodyText() -> Bool {
        guard let view, view.textView.isFirstResponder,
              let manager = view.textView.undoManager,
              manager.canUndo else {
            return false
        }
        manager.undo()
        view.didPerformProgrammaticTextUndo()
        return true
    }

    func updateTextBox(id: String, recordUndo: Bool = true, mutate: (inout CanvasItem) -> Void) {
        view?.updateFreeTextItem(id: id, recordUndo: recordUndo, mutate: mutate)
    }

    /// Computes a viewport-centered normalized `item.y` (relative to `refPageHeight`)
    /// so newly added stickers, Polaroids, and sticky notes land in the currently visible scroll region.
    func suggestedViewportY(visibleBottomInset: CGFloat = 0) -> Double {
        guard let view else { return 0.36 }
        return view.suggestedViewportY(visibleBottomInset: visibleBottomInset)
    }

    /// Converts a global (window) drop point into long-strip canvas coordinates
    /// (`x` in `0.12...0.88` of `pageWidth`, `y >= 0.08` relative to `refPageHeight`),
    /// returning `nil` if the finger released outside the visible paper area.
    func normalizedCanvasPoint(fromGlobal globalPoint: CGPoint, visibleBottomInset: CGFloat = 0) -> CGPoint? {
        guard let view, view.bounds.width > 1, view.bounds.height > 1 else { return nil }
        let localInComposer = view.convert(globalPoint, from: nil)
        let maxVisibleY = max(56, view.bounds.height - visibleBottomInset)
        guard localInComposer.x >= -20,
              localInComposer.x <= view.bounds.width + 20,
              localInComposer.y >= -14,
              localInComposer.y <= maxVisibleY else {
            return nil
        }
        let ptInHost = view.host.convert(globalPoint, from: nil)
        let pageW = view.currentPageWidth
        let refH = view.currentRefPageHeight
        let clampedX = min(0.88, max(0.12, ptInHost.x / pageW))
        let normalizedY = min(CGFloat(CanvasDocument.maxLongStripNormalizedY), max(0.08, ptInHost.y / refH))
        return CGPoint(x: clampedX, y: normalizedY)
    }
}

struct ComposerRepresentable: UIViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme

    let bridge: ComposerBridge
    let canvas: CanvasDocument
    let entry: JournalEntry
    let images: [String: UIImage]
    let placeholder: String
    var freeTextPlaceholder: String = "Write here…"
    var isPlacingText: Bool = false
    var bottomOverlayInset: CGFloat = 204
    var reduceMotion: Bool = false
    var quietMode: Bool = false
    var selectionLabels: SelectionAccessibilityLabels = SelectionAccessibilityLabels()

    func makeUIView(context: Context) -> ComposerView {
        let view = ComposerView()
        view.reduceMotion = reduceMotion
        view.quietMode = quietMode
        view.baseBottomInset = bottomOverlayInset
        view.images = images
        view.placeholder.text = placeholder
        view.freeTextPlaceholder = freeTextPlaceholder
        view.setPlacingTextMode(isPlacingText)
        view.selectionGizmo.applyAccessibilityLabels(selectionLabels)
        view.load(
            rtf: entry.bodyRichData,
            fallback: entry.plainTextPreview,
            canvas: canvas,
            face: JournalTypeface(rawValue: entry.fontID) ?? .rounded,
            size: entry.fontSize,
            spacing: entry.lineSpacing
        )
        view.onChange = {
            bridge.isDirty = true
            bridge.onChange?()
        }
        view.onBeforeCanvasMutation = {
            bridge.onBeforeCanvasMutation?()
        }
        view.onDeletePiece = { removed in
            bridge.onDeletePiece?(removed)
        }
        view.onTextActivity = {
            bridge.onTextActivity?()
        }
        view.onPieceDropped = {
            bridge.onPieceDropped?()
        }
        view.onEditingChanged = { isEditing in
            bridge.onEditingChanged?(isEditing)
        }
        view.onFormattingChanged = { isBold, isItalic in
            bridge.onFormattingChanged?(isBold, isItalic)
        }
        view.onSelectionChanged = { selectedID in
            bridge.onSelectionChanged?(selectedID)
        }
        view.onFreeTextEditingChanged = { editingID in
            bridge.onFreeTextEditingChanged?(editingID)
        }
        view.onPlaceTextAtPoint = { point in
            bridge.onPlaceTextAtPoint?(point)
        }
        bridge.view = view
        return view
    }

    func updateUIView(_ uiView: ComposerView, context: Context) {
        uiView.reduceMotion = reduceMotion
        uiView.quietMode = quietMode
        uiView.baseBottomInset = bottomOverlayInset
        uiView.freeTextPlaceholder = freeTextPlaceholder
        uiView.setPlacingTextMode(isPlacingText)
        uiView.selectionGizmo.applyAccessibilityLabels(selectionLabels)
        let targetInterfaceStyle: UIUserInterfaceStyle = (colorScheme == .dark) ? .dark : .light
        if uiView.lastAppliedColorScheme != targetInterfaceStyle {
            uiView.lastAppliedColorScheme = targetInterfaceStyle
            uiView.refreshInkColors()
        }
        let changedImages = uiView.images != images
        uiView.images = images
        if !uiView.gestureActive, uiView.editingTextBoxID == nil, uiView.canvas != canvas || changedImages {
            uiView.setCanvas(canvas)
        }
    }
}

final class ComposerView: UIView, UITextViewDelegate, UIGestureRecognizerDelegate {
    let textView = UITextView(usingTextLayoutManager: true)
    let host = PassThroughView()
    let placeholder = UILabel()
    let selectionGizmo = PieceSelectionGizmoView()

    static let uncheckedPrefix = "☐ "
    static let checkedPrefix = "☑ "

    var canvas = CanvasDocument.empty
    var onChange: (() -> Void)?
    var onBeforeCanvasMutation: (() -> Void)?
    var onDeletePiece: ((CanvasItem) -> Void)?
    var onTextActivity: (() -> Void)?
    var onPieceDropped: (() -> Void)?
    var onEditingChanged: ((Bool) -> Void)?
    var onFormattingChanged: ((Bool, Bool) -> Void)?
    var onSelectionChanged: ((String?) -> Void)?
    var onFreeTextEditingChanged: ((String?) -> Void)?
    var onPlaceTextAtPoint: ((CGPoint) -> Void)?
    var gestureActive = false
    var images: [String: UIImage] = [:]
    var freeTextPlaceholder: String = "Write here…"
    private var pieces: [String: UIView] = [:]
    private(set) var selectedPieceID: String?
    private(set) var editingTextBoxID: String?
    private(set) var isPlacingText = false
    private var didRecordUndoForCurrentFreeEdit = false
    private let placementBorderLayer = CAShapeLayer()
    var reduceMotion = false
    var quietMode = false
    var lastAppliedColorScheme: UIUserInterfaceStyle = .unspecified

    private var currentFace: JournalTypeface = .rounded
    private var currentFontSize: Double = 17
    private var currentLineSpacing: Double = 8
    private var keyboardOverlap: CGFloat = 0

    // Single-finger corner handle drag state
    private var handleStartDistance: CGFloat = 1
    private var handleStartAngle: CGFloat = 0
    private var handleStartWidthRatio: Double = 0.26
    private var handleStartRotationDeg: Double = 0

    private lazy var backgroundTap: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        return tap
    }()

    private lazy var checkboxTap: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleCheckboxTap(_:)))
        tap.cancelsTouchesInView = true
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        return tap
    }()

    private lazy var placeTextTap: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handlePlaceTextTap(_:)))
        tap.cancelsTouchesInView = true
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.isEnabled = false
        tap.delegate = self
        return tap
    }()

    var baseBottomInset: CGFloat = 204 {
        didSet {
            guard abs(oldValue - baseBottomInset) > 0.5 else { return }
            updateScrollableMetrics()
        }
    }

    var currentPageWidth: CGFloat {
        max(320, textView.bounds.width > 1 ? textView.bounds.width : bounds.width)
    }

    var currentRefPageHeight: CGFloat {
        max(440, currentPageWidth * 1.38)
    }

    private var skipMotion: Bool {
        reduceMotion || quietMode || UIAccessibility.isReduceMotionEnabled
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false

        textView.backgroundColor = .clear
        textView.isOpaque = false
        textView.delegate = self
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive
        textView.font = Self.font(face: .rounded, size: 17)
        textView.textColor = UIColor(named: "inkPrimary") ?? .label
        textView.tintColor = UIColor(named: "accentLavender")
        textView.textContainerInset = UIEdgeInsets(top: 10, left: 14, bottom: 204, right: 14)
        textView.adjustsFontForContentSizeCategory = true
        textView.addGestureRecognizer(backgroundTap)
        textView.addGestureRecognizer(checkboxTap)
        addGestureRecognizer(placeTextTap)
        addSubview(textView)

        placementBorderLayer.fillColor = UIColor.clear.cgColor
        placementBorderLayer.strokeColor = (UIColor(named: "accentLavender") ?? UIColor(red: 0.50, green: 0.43, blue: 0.68, alpha: 1.0)).withAlphaComponent(0.70).cgColor
        placementBorderLayer.lineWidth = 1.6
        placementBorderLayer.lineDashPattern = [6, 4]
        placementBorderLayer.isHidden = true
        layer.addSublayer(placementBorderLayer)

        placeholder.textColor = UIColor(named: "inkTertiary") ?? .secondaryLabel
        placeholder.font = Self.font(face: .rounded, size: 17)
        placeholder.adjustsFontForContentSizeCategory = true
        placeholder.numberOfLines = 0
        placeholder.isAccessibilityElement = false
        placeholder.isUserInteractionEnabled = false
        textView.addSubview(placeholder)

        // Mount `host` directly inside `textView` so Polaroids, stickers & sticky notes scroll WITH text!
        host.backgroundColor = .clear
        textView.addSubview(host)

        selectionGizmo.isHidden = true
        selectionGizmo.onDelete = { [weak self] in
            self?.deleteSelectedPiece()
        }
        selectionGizmo.onBringToFront = { [weak self] in
            self?.bringSelectedPieceToFront()
        }
        selectionGizmo.onEdit = { [weak self] in
            guard let self, let id = self.selectedPieceID else { return }
            self.beginEditingFreeText(id: id)
        }
        let transformPan = UIPanGestureRecognizer(target: self, action: #selector(handleTransformPan(_:)))
        transformPan.delegate = self
        selectionGizmo.transformHandle.addGestureRecognizer(transformPan)
        host.addSubview(selectionGizmo)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.refreshInkColors()
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboard(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        textView.frame = bounds
        placementBorderLayer.frame = bounds
        placementBorderLayer.path = UIBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 4), cornerRadius: 16).cgPath
        let availableWidth = max(0, textView.bounds.width - 38)
        let fitting = placeholder.sizeThatFits(CGSize(width: availableWidth, height: .greatestFiniteMagnitude))
        placeholder.frame = CGRect(x: 19, y: 10, width: availableWidth, height: fitting.height)
        if !gestureActive && editingTextBoxID == nil {
            placePieces()
            updateScrollableMetrics()
        }
        textView.bringSubviewToFront(host)
    }

    func setPlacingTextMode(_ active: Bool) {
        guard isPlacingText != active else { return }
        isPlacingText = active
        placeTextTap.isEnabled = active
        textView.isEditable = !active
        placementBorderLayer.isHidden = !active
        if active {
            if editingTextBoxID != nil {
                endEditingFreeText()
            }
            if textView.isFirstResponder {
                textView.resignFirstResponder()
            }
            if selectedPieceID != nil {
                selectPiece(id: nil)
            }
        }
    }

    private func updatePlaceholderVisibility() {
        let hasLinear = !(textView.text ?? "").isEmpty
        let hasCanvasText = canvas.items.contains { FreeTextMetrics.isTextItem($0) }
        placeholder.isHidden = hasLinear || hasCanvasText
    }

    func suggestedViewportY(visibleBottomInset: CGFloat) -> Double {
        let effectiveInset = max(visibleBottomInset, keyboardOverlap)
        let visibleHeight = max(120, textView.bounds.height - effectiveInset)
        let targetDocY = max(56, textView.contentOffset.y + visibleHeight * 0.42)
        return min(CanvasDocument.maxLongStripNormalizedY, max(0.10, Double(targetDocY / currentRefPageHeight)))
    }

    func load(rtf: Data?, fallback: String, canvas: CanvasDocument, face: JournalTypeface, size: Double, spacing: Double) {
        currentFace = face
        currentFontSize = size
        currentLineSpacing = spacing

        let decodedAttributed: NSMutableAttributedString
        if let rtf,
           let text = try? NSAttributedString(
               data: rtf,
               options: [.documentType: NSAttributedString.DocumentType.rtf],
               documentAttributes: nil
           ),
           text.length > 0 {
            decodedAttributed = NSMutableAttributedString(attributedString: text)
        } else if let rtf,
                  let textRTFD = try? NSAttributedString(
                      data: rtf,
                      options: [.documentType: NSAttributedString.DocumentType.rtfd],
                      documentAttributes: nil
                  ),
                  textRTFD.length > 0 {
            decodedAttributed = NSMutableAttributedString(attributedString: textRTFD)
        } else {
            decodedAttributed = NSMutableAttributedString(string: fallback)
        }
        Self.upgradeLegacyChecklists(in: decodedAttributed)
        textView.attributedText = decodedAttributed
        textView.accessibilityLabel = placeholder.text
        applyTypography(face: face, size: size, spacing: spacing)
        setCanvas(canvas)
        updatePlaceholderVisibility()
    }

    func setCanvas(_ document: CanvasDocument) {
        canvas = document
        let ids = Set(document.items.map(\.id))
        for (id, view) in pieces where !ids.contains(id) {
            if editingTextBoxID == id {
                editingTextBoxID = nil
                onFreeTextEditingChanged?(nil)
            }
            view.removeFromSuperview()
            pieces[id] = nil
        }
        if let selected = selectedPieceID, !ids.contains(selected) {
            selectedPieceID = nil
            onSelectionChanged?(nil)
        }
        for item in document.items {
            let needsTextView = FreeTextMetrics.isTextItem(item)
            if let existing = pieces[item.id], (existing is FreeTextPieceView) != needsTextView {
                existing.removeFromSuperview()
                pieces[item.id] = nil
            }
            let view = pieces[item.id] ?? makePiece(item)
            pieces[item.id] = view
            if view.superview == nil { host.addSubview(view) }
        }
        placePieces()
        updateScrollableMetrics()
        updatePlaceholderVisibility()
        syncSelectionGizmo()
        rasterizeIfNeeded()
        textView.bringSubviewToFront(host)
    }

    func selectPiece(id: String?) {
        if let editingID = editingTextBoxID, editingID != id {
            endEditingFreeText()
        }
        let changed = selectedPieceID != id
        selectedPieceID = id
        syncSelectionGizmo()
        if changed {
            onSelectionChanged?(id)
        }
    }

    func beginEditingFreeText(id: String) {
        if let currentEditing = editingTextBoxID, currentEditing != id {
            endEditingFreeText()
        }
        guard let item = canvas.items.first(where: { $0.id == id }),
              FreeTextMetrics.isTextItem(item) else {
            return
        }
        if pieces[id] == nil {
            setCanvas(canvas)
        }
        guard let freeView = pieces[id] as? FreeTextPieceView else { return }
        if textView.isFirstResponder {
            textView.resignFirstResponder()
        }
        didRecordUndoForCurrentFreeEdit = false
        editingTextBoxID = id
        selectedPieceID = id
        selectionGizmo.isHidden = true
        host.layer.shouldRasterize = false
        host.bringSubviewToFront(freeView)
        setPieceGesturesEnabled(false, on: freeView)
        freeView.configure(
            item: item,
            defaultFace: currentFace,
            defaultSize: currentFontSize,
            placeholder: freeTextPlaceholder,
            isEditing: true,
            preserveTextIfEditing: false
        )
        onSelectionChanged?(id)
        onFreeTextEditingChanged?(id)
        freeView.innerTextView.becomeFirstResponder()
        let endLen = (freeView.innerTextView.text ?? "").utf16.count
        freeView.innerTextView.selectedRange = NSRange(location: endLen, length: 0)
        scrollActiveFreeTextIntoViewIfNeeded(animated: true)
    }

    func endEditingFreeText(removeIfEmpty: Bool = true, clearSelection: Bool = true) {
        guard let id = editingTextBoxID else { return }
        let freeView = pieces[id] as? FreeTextPieceView
        let finalText = freeView?.innerTextView.text ?? canvas.items.first(where: { $0.id == id })?.caption ?? ""

        editingTextBoxID = nil
        didRecordUndoForCurrentFreeEdit = false

        if let freeView {
            freeView.innerTextView.resignFirstResponder()
            setPieceGesturesEnabled(true, on: freeView)
        }

        if let index = canvas.items.firstIndex(where: { $0.id == id }) {
            let trimmed = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
            if removeIfEmpty && canvas.items[index].type == "text_box" && trimmed.isEmpty {
                canvas.items.remove(at: index)
                if selectedPieceID == id {
                    selectedPieceID = nil
                }
            } else {
                canvas.items[index].caption = finalText
                if clearSelection && selectedPieceID == id {
                    selectedPieceID = nil
                }
            }
        }

        onFreeTextEditingChanged?(nil)
        setCanvas(canvas)
        onSelectionChanged?(selectedPieceID)
        onChange?()
    }

    func syncActiveFreeTextCaption() {
        guard let id = editingTextBoxID,
              let freeView = pieces[id] as? FreeTextPieceView,
              let index = canvas.items.firstIndex(where: { $0.id == id }) else {
            return
        }
        let latest = freeView.innerTextView.text ?? ""
        if canvas.items[index].caption != latest {
            canvas.items[index].caption = latest
        }
    }

    func updateFreeTextItem(id: String, recordUndo: Bool = true, mutate: (inout CanvasItem) -> Void) {
        guard let index = canvas.items.firstIndex(where: { $0.id == id }),
              FreeTextMetrics.isTextItem(canvas.items[index]) else { return }
        if recordUndo {
            if editingTextBoxID == id {
                if !didRecordUndoForCurrentFreeEdit {
                    onBeforeCanvasMutation?()
                    didRecordUndoForCurrentFreeEdit = true
                }
            } else {
                onBeforeCanvasMutation?()
            }
        }
        var updated = canvas.items[index]
        mutate(&updated)
        canvas.items[index] = updated

        let pageW = currentPageWidth
        let refH = currentRefPageHeight
        if let freeView = pieces[id] as? FreeTextPieceView, pageW > 0 {
            let isEditingNow = (editingTextBoxID == id)
            let width = CGFloat(updated.widthRatio) * pageW
            freeView.configure(
                item: updated,
                defaultFace: currentFace,
                defaultSize: currentFontSize,
                placeholder: freeTextPlaceholder,
                isEditing: isEditingNow,
                preserveTextIfEditing: true
            )
            let oldHeight = freeView.bounds.height
            let newHeight = freeView.fittingHeight(
                forWidth: width,
                item: updated,
                defaultFace: currentFace,
                defaultSize: currentFontSize,
                placeholder: freeTextPlaceholder
            )
            let rad = CGFloat(updated.rotationDeg * .pi / 180)
            let deltaH = newHeight - oldHeight
            let dx = -sin(rad) * (deltaH * 0.5)
            let dy = cos(rad) * (deltaH * 0.5)
            freeView.transform = .identity
            freeView.bounds = CGRect(x: 0, y: 0, width: width, height: newHeight)
            freeView.center = CGPoint(x: freeView.center.x + dx, y: freeView.center.y + dy)
            freeView.transform = CGAffineTransform(rotationAngle: rad)
            updated.x = min(1, max(0, Double(freeView.center.x / pageW)))
            updated.y = min(CanvasDocument.maxLongStripNormalizedY, max(0.04, Double(freeView.center.y / refH)))
            canvas.items[index] = updated
            if !isEditingNow {
                applyFreeTextShadow(for: updated, to: freeView)
                syncSelectionGizmo()
            }
            updateScrollableMetrics()
            if isEditingNow {
                scrollActiveFreeTextIntoViewIfNeeded(animated: false)
            }
        } else {
            setCanvas(canvas)
        }
        onChange?()
    }

    private func setPieceGesturesEnabled(_ enabled: Bool, on view: UIView) {
        view.gestureRecognizers?.forEach { $0.isEnabled = enabled }
    }

    private func scrollActiveFreeTextIntoViewIfNeeded(animated: Bool) {
        guard let id = editingTextBoxID, let freeView = pieces[id] else { return }
        let effectiveInset = max(baseBottomInset, keyboardOverlap + 68)
        let visibleHeight = max(120, textView.bounds.height - effectiveInset)
        let boxFrame = freeView.frame
        let minVisibleY = textView.contentOffset.y + 12
        let maxVisibleY = textView.contentOffset.y + visibleHeight - 16

        var targetOffsetY = textView.contentOffset.y
        if boxFrame.maxY > maxVisibleY {
            targetOffsetY = boxFrame.maxY - visibleHeight + 28
        } else if boxFrame.minY < minVisibleY {
            targetOffsetY = max(0, boxFrame.minY - 24)
        }
        let maxOffsetY = max(0, textView.contentSize.height + textView.textContainerInset.bottom - textView.bounds.height)
        targetOffsetY = min(max(0, targetOffsetY), maxOffsetY)
        if abs(targetOffsetY - textView.contentOffset.y) > 4 {
            textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: targetOffsetY), animated: animated)
        }
    }

    /// Sticker drop bounce animation when a piece lands on the dot-grid paper.
    func bouncePiece(id: String) {
        guard !skipMotion else { return }
        guard let view = pieces[id] else { return }
        host.layer.shouldRasterize = false
        let baseTransform = view.transform
        applyLiftedShadow(to: view)
        view.transform = baseTransform.scaledBy(x: 1.18, y: 1.18)
        UIView.animate(
            withDuration: 0.44,
            delay: 0,
            usingSpringWithDamping: 0.56,
            initialSpringVelocity: 0.82,
            options: [.allowUserInteraction]
        ) {
            view.transform = baseTransform
            self.applyRestingShadow(to: view)
        } completion: { _ in
            self.rasterizeIfNeeded()
        }
    }

    func rtfData() -> Data? {
        guard textView.attributedText.length > 0 else { return nil }
        let clean = NSMutableAttributedString(attributedString: textView.attributedText)
        let fullRange = NSRange(location: 0, length: clean.length)
        clean.removeAttribute(.foregroundColor, range: fullRange)
        clean.removeAttribute(.strikethroughColor, range: fullRange)
        return try? clean.data(
            from: fullRange,
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
    }

    static func upgradeLegacyChecklists(in mutable: NSMutableAttributedString) {
        let ns = mutable.string as NSString
        guard ns.length > 0 else { return }
        var lineRanges: [NSRange] = []
        var idx = 0
        while idx < ns.length {
            let lr = ns.lineRange(for: NSRange(location: idx, length: 0))
            lineRanges.append(lr)
            idx = NSMaxRange(lr)
        }
        for lr in lineRanges.reversed() {
            let lineStr = ns.substring(with: lr)
            if lineStr.hasPrefix("- [ ] ") {
                mutable.replaceCharacters(in: NSRange(location: lr.location, length: 6), with: uncheckedPrefix)
            } else if lineStr.hasPrefix("- [x] ") || lineStr.hasPrefix("- [X] ") {
                mutable.replaceCharacters(in: NSRange(location: lr.location, length: 6), with: checkedPrefix)
            }
        }
    }

    func applyTypography(face: JournalTypeface, size: Double, spacing: Double) {
        currentFace = face
        currentFontSize = size
        currentLineSpacing = spacing

        let baseFont = Self.font(face: face, size: size)
        let dynamicInk = UIColor(named: "inkPrimary") ?? .label
        let style = NSMutableParagraphStyle()
        style.lineSpacing = spacing
        style.paragraphSpacing = 12

        let savedSelection = textView.selectedRange
        let existingTypingTraits = (textView.typingAttributes[.font] as? UIFont)?
            .fontDescriptor.symbolicTraits.intersection([.traitBold, .traitItalic]) ?? []

        textView.textColor = dynamicInk
        placeholder.textColor = UIColor(named: "inkTertiary") ?? .secondaryLabel
        placeholder.font = baseFont

        if textView.attributedText.length > 0 {
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            let fullRange = NSRange(location: 0, length: mutable.length)
            var fontRuns: [(NSRange, UIFontDescriptor.SymbolicTraits)] = []
            mutable.enumerateAttribute(.font, in: fullRange, options: []) { value, range, _ in
                let traits = (value as? UIFont)?.fontDescriptor.symbolicTraits.intersection([.traitBold, .traitItalic]) ?? []
                fontRuns.append((range, traits))
            }
            mutable.addAttributes(
                [
                    .foregroundColor: dynamicInk,
                    .paragraphStyle: style
                ],
                range: fullRange
            )
            for (runRange, traits) in fontRuns {
                let runFont = Self.font(face: face, size: size, traits: traits)
                mutable.addAttribute(.font, value: runFont, range: runRange)
            }
            Self.applyChecklistAttributes(to: mutable)
            textView.attributedText = mutable
            if savedSelection.location + savedSelection.length <= mutable.length {
                textView.selectedRange = savedSelection
            }
        }

        textView.typingAttributes = [
            .font: Self.font(face: face, size: size, traits: existingTypingTraits),
            .foregroundColor: dynamicInk,
            .paragraphStyle: style
        ]
        notifyFormattingState()
        updateScrollableMetrics()
    }

    static func applyChecklistAttributes(to storage: NSMutableAttributedString) {
        let ns = storage.string as NSString
        guard ns.length > 0 else { return }
        let dynamicInk = UIColor(named: "inkPrimary") ?? .label
        let checkedInk = (UIColor(named: "inkSecondary") ?? .secondaryLabel).withAlphaComponent(0.75)
        let checkTint = UIColor(named: "waxSage") ?? dynamicInk
        let boxTint = UIColor(named: "inkSecondary") ?? dynamicInk

        var idx = 0
        while idx < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: idx, length: 0))
            let lineText = ns.substring(with: lineRange)
            var contentEnd = NSMaxRange(lineRange)
            while contentEnd > lineRange.location {
                let ch = ns.character(at: contentEnd - 1)
                if ch == 10 || ch == 13 {
                    contentEnd -= 1
                } else {
                    break
                }
            }
            let contentLength = max(0, contentEnd - lineRange.location)
            let contentRange = NSRange(location: lineRange.location, length: contentLength)

            storage.removeAttribute(.strikethroughStyle, range: lineRange)
            storage.removeAttribute(.strikethroughColor, range: lineRange)
            storage.addAttribute(.foregroundColor, value: dynamicInk, range: lineRange)

            if lineText.hasPrefix(checkedPrefix), contentLength >= 2 {
                let boxRange = NSRange(location: lineRange.location, length: 1)
                storage.addAttribute(.foregroundColor, value: checkTint, range: boxRange)
                let bodyLength = contentLength - 2
                if bodyLength > 0 {
                    let bodyRange = NSRange(location: lineRange.location + 2, length: bodyLength)
                    storage.addAttribute(.foregroundColor, value: checkedInk, range: bodyRange)
                    storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: bodyRange)
                    storage.addAttribute(.strikethroughColor, value: checkedInk, range: bodyRange)
                }
            } else if lineText.hasPrefix(uncheckedPrefix), contentLength >= 1 {
                let boxRange = NSRange(location: lineRange.location, length: 1)
                storage.addAttribute(.foregroundColor, value: boxTint, range: boxRange)
                if contentLength > 1 {
                    let restRange = NSRange(location: lineRange.location + 1, length: contentLength - 1)
                    storage.addAttribute(.foregroundColor, value: dynamicInk, range: restRange)
                }
            } else if contentRange.length > 0 {
                storage.addAttribute(.foregroundColor, value: dynamicInk, range: contentRange)
            }
            idx = NSMaxRange(lineRange)
        }
    }

    private func refreshChecklistStyling() {
        guard textView.textStorage.length > 0 else { return }
        let savedRange = textView.selectedRange
        textView.textStorage.beginEditing()
        Self.applyChecklistAttributes(to: textView.textStorage)
        textView.textStorage.endEditing()
        if savedRange.location + savedRange.length <= textView.textStorage.length {
            textView.selectedRange = savedRange
        }
        sanitizeTypingAttributes()
    }

    private func sanitizeTypingAttributes() {
        let dynamicInk = UIColor(named: "inkPrimary") ?? .label
        var attrs = textView.typingAttributes
        attrs[.foregroundColor] = dynamicInk
        attrs.removeValue(forKey: .strikethroughStyle)
        attrs.removeValue(forKey: .strikethroughColor)
        if attrs[.font] == nil {
            attrs[.font] = Self.font(face: currentFace, size: currentFontSize)
        }
        let style = NSMutableParagraphStyle()
        style.lineSpacing = currentLineSpacing
        style.paragraphSpacing = 12
        attrs[.paragraphStyle] = style
        textView.typingAttributes = attrs
    }

    func refreshInkColors() {
        applyTypography(face: currentFace, size: currentFontSize, spacing: currentLineSpacing)
        if !gestureActive {
            placePieces()
        }
    }

    func toggleBold() {
        toggleSymbolicTrait(.traitBold)
    }

    func toggleItalic() {
        toggleSymbolicTrait(.traitItalic)
    }

    private func toggleSymbolicTrait(_ trait: UIFontDescriptor.SymbolicTraits) {
        let range = textView.selectedRange
        if range.length > 0, range.location + range.length <= textView.textStorage.length {
            let sampleFont = textView.textStorage.attribute(.font, at: range.location, effectiveRange: nil) as? UIFont
            let currentlyHas = sampleFont?.fontDescriptor.symbolicTraits.contains(trait) == true
            textView.textStorage.beginEditing()
            textView.textStorage.enumerateAttribute(.font, in: range, options: []) { value, runRange, _ in
                var traits = (value as? UIFont)?.fontDescriptor.symbolicTraits.intersection([.traitBold, .traitItalic]) ?? []
                if currentlyHas {
                    traits.remove(trait)
                } else {
                    traits.insert(trait)
                }
                let updatedFont = Self.font(face: currentFace, size: currentFontSize, traits: traits)
                textView.textStorage.addAttribute(.font, value: updatedFont, range: runRange)
            }
            textView.textStorage.endEditing()
            notifyFormattingState()
            updateScrollableMetrics()
            onChange?()
        } else {
            let currentFont = (textView.typingAttributes[.font] as? UIFont) ?? Self.font(face: currentFace, size: currentFontSize)
            var traits = currentFont.fontDescriptor.symbolicTraits.intersection([.traitBold, .traitItalic])
            if traits.contains(trait) {
                traits.remove(trait)
            } else {
                traits.insert(trait)
            }
            textView.typingAttributes[.font] = Self.font(face: currentFace, size: currentFontSize, traits: traits)
            notifyFormattingState()
        }
    }

    private func notifyFormattingState() {
        let range = textView.selectedRange
        let font: UIFont?
        if range.length > 0, range.location < textView.textStorage.length {
            font = textView.textStorage.attribute(.font, at: range.location, effectiveRange: nil) as? UIFont
        } else {
            font = textView.typingAttributes[.font] as? UIFont
        }
        let traits = font?.fontDescriptor.symbolicTraits ?? []
        onFormattingChanged?(traits.contains(.traitBold), traits.contains(.traitItalic))
    }

    func toggleChecklist() {
        let text = textView.text ?? ""
        let ns = text as NSString
        let range = textView.selectedRange
        if ns.length == 0 {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = currentLineSpacing
            style.paragraphSpacing = 12
            let attrs: [NSAttributedString.Key: Any] = [
                .font: Self.font(face: currentFace, size: currentFontSize),
                .foregroundColor: UIColor(named: "inkPrimary") ?? .label,
                .paragraphStyle: style
            ]
            textView.textStorage.replaceCharacters(in: NSRange(location: 0, length: 0), with: NSAttributedString(string: Self.uncheckedPrefix, attributes: attrs))
            textView.selectedRange = NSRange(location: 2, length: 0)
            refreshChecklistStyling()
            updatePlaceholderVisibility()
            updateScrollableMetrics()
            onChange?()
            return
        }

        let safeLoc = min(range.location, ns.length)
        let line = ns.lineRange(for: NSRange(location: safeLoc, length: min(range.length, ns.length - safeLoc)))
        let lineText = ns.substring(with: line)
        let trimmedBody = lineText.trimmingCharacters(in: .whitespacesAndNewlines)

        var newCursorLocation = range.location
        if lineText.hasPrefix(Self.uncheckedPrefix) {
            if trimmedBody == "☐" {
                textView.textStorage.replaceCharacters(in: NSRange(location: line.location, length: 2), with: "")
                newCursorLocation = max(line.location, range.location - 2)
            } else {
                textView.textStorage.replaceCharacters(in: NSRange(location: line.location, length: 2), with: Self.checkedPrefix)
                newCursorLocation = range.location
            }
        } else if lineText.hasPrefix(Self.checkedPrefix) {
            textView.textStorage.replaceCharacters(in: NSRange(location: line.location, length: 2), with: "")
            newCursorLocation = max(line.location, range.location - 2)
        } else {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = currentLineSpacing
            style.paragraphSpacing = 12
            let insertAttrs: [NSAttributedString.Key: Any] = [
                .font: Self.font(face: currentFace, size: currentFontSize),
                .foregroundColor: UIColor(named: "inkPrimary") ?? .label,
                .paragraphStyle: style
            ]
            textView.textStorage.insert(NSAttributedString(string: Self.uncheckedPrefix, attributes: insertAttrs), at: line.location)
            newCursorLocation = range.location + 2
        }

        let clampedCursor = min(max(0, newCursorLocation), textView.textStorage.length)
        textView.selectedRange = NSRange(location: clampedCursor, length: 0)
        refreshChecklistStyling()
        updatePlaceholderVisibility()
        updateScrollableMetrics()
        onChange?()
    }

    private func toggleCheckboxAtLine(_ lineRange: NSRange) {
        let ns = (textView.text ?? "") as NSString
        guard lineRange.location + 2 <= ns.length else { return }
        let prefix = ns.substring(with: NSRange(location: lineRange.location, length: 2))
        let replacement: String
        if prefix == Self.uncheckedPrefix {
            replacement = Self.checkedPrefix
        } else if prefix == Self.checkedPrefix {
            replacement = Self.uncheckedPrefix
        } else {
            return
        }
        PeelHaptics.selection(quietMode: quietMode)
        let savedRange = textView.selectedRange
        textView.textStorage.replaceCharacters(in: NSRange(location: lineRange.location, length: 2), with: replacement)
        refreshChecklistStyling()
        if textView.isFirstResponder, savedRange.location + savedRange.length <= textView.textStorage.length {
            textView.selectedRange = savedRange
        }
        updatePlaceholderVisibility()
        updateScrollableMetrics()
        onChange?()
    }

    private func hitChecklistLineRange(at pointInTextView: CGPoint) -> NSRange? {
        let raw = textView.text ?? ""
        guard !raw.isEmpty else { return nil }
        let ns = raw as NSString
        let probePoint = CGPoint(
            x: max(pointInTextView.x, textView.textContainerInset.left + 8),
            y: pointInTextView.y
        )
        guard let pos = textView.closestPosition(to: probePoint) else { return nil }
        let offset = min(max(0, textView.offset(from: textView.beginningOfDocument, to: pos)), ns.length)
        let safeLookup = (offset == ns.length && ns.length > 0) ? (ns.length - 1) : offset
        let lineRange = ns.lineRange(for: NSRange(location: safeLookup, length: 0))
        let lineText = ns.substring(with: lineRange)
        guard lineText.hasPrefix(Self.uncheckedPrefix) || lineText.hasPrefix(Self.checkedPrefix) else {
            return nil
        }
        guard let startPos = textView.position(from: textView.beginningOfDocument, offset: lineRange.location),
              let endPos = textView.position(from: startPos, offset: min(2, lineRange.length)),
              let prefixRange = textView.textRange(from: startPos, to: endPos) else {
            return nil
        }
        let glyphRect = textView.firstRect(for: prefixRange)
        guard !glyphRect.isNull, !glyphRect.isInfinite else { return nil }
        let hitRect = CGRect(
            x: 0,
            y: glyphRect.minY - 10,
            width: max(glyphRect.maxX + 14, textView.textContainerInset.left + 34),
            height: max(glyphRect.height + 20, 36)
        )
        return hitRect.contains(pointInTextView) ? lineRange : nil
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard text == "\n", range.length == 0 else { return true }
        let current = textView.text ?? ""
        let ns = current as NSString
        guard range.location <= ns.length else { return true }
        let lineRange = ns.lineRange(for: range)
        let lineText = ns.substring(with: lineRange)
        let cleanLine = lineText.trimmingCharacters(in: CharacterSet.newlines)

        if cleanLine == Self.uncheckedPrefix || cleanLine == "☐" || cleanLine == Self.checkedPrefix || cleanLine == "☑" {
            let removeLen = min(cleanLine.utf16.count, lineRange.length)
            textView.textStorage.replaceCharacters(in: NSRange(location: lineRange.location, length: removeLen), with: "")
            textView.selectedRange = NSRange(location: lineRange.location, length: 0)
            refreshChecklistStyling()
            updatePlaceholderVisibility()
            updateScrollableMetrics()
            onTextActivity?()
            onChange?()
            return false
        }

        if (cleanLine.hasPrefix(Self.uncheckedPrefix) || cleanLine.hasPrefix(Self.checkedPrefix)),
           range.location >= lineRange.location + 2 {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = currentLineSpacing
            style.paragraphSpacing = 12
            let continuation = "\n" + Self.uncheckedPrefix
            let insertAttrs: [NSAttributedString.Key: Any] = [
                .font: Self.font(face: currentFace, size: currentFontSize),
                .foregroundColor: UIColor(named: "inkPrimary") ?? .label,
                .paragraphStyle: style
            ]
            textView.textStorage.replaceCharacters(in: range, with: NSAttributedString(string: continuation, attributes: insertAttrs))
            textView.selectedRange = NSRange(location: range.location + continuation.utf16.count, length: 0)
            refreshChecklistStyling()
            updatePlaceholderVisibility()
            updateScrollableMetrics()
            onTextActivity?()
            onChange?()
            return false
        }
        return true
    }

    func insert(_ extra: String) {
        if let editingID = editingTextBoxID,
           let freeView = pieces[editingID] as? FreeTextPieceView {
            freeView.innerTextView.insertText(extra)
            handleFreeTextDidChange(id: editingID, textView: freeView.innerTextView)
            return
        }
        sanitizeTypingAttributes()
        textView.insertText(extra)
        refreshChecklistStyling()
        updatePlaceholderVisibility()
        updateScrollableMetrics()
        onChange?()
    }

    func textViewShouldBeginEditing(_ textView: UITextView) -> Bool {
        if textView === self.textView {
            if isPlacingText {
                return false
            }
            if editingTextBoxID != nil {
                endEditingFreeText()
            }
        }
        return true
    }

    func didPerformProgrammaticTextUndo() {
        refreshChecklistStyling()
        updatePlaceholderVisibility()
        updateScrollableMetrics()
        notifyFormattingState()
        rasterizeIfNeeded()
        onChange?()
    }

    func textViewDidChange(_ textView: UITextView) {
        guard textView === self.textView else { return }
        refreshChecklistStyling()
        updatePlaceholderVisibility()
        updateScrollableMetrics()
        rasterizeIfNeeded()
        onTextActivity?()
        onChange?()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard textView === self.textView else { return }
        sanitizeTypingAttributes()
        notifyFormattingState()
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        guard textView === self.textView else { return }
        sanitizeTypingAttributes()
        if selectedPieceID != nil {
            selectPiece(id: nil)
        }
        onEditingChanged?(true)
        notifyFormattingState()
        rasterizeIfNeeded()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        guard textView === self.textView else { return }
        onEditingChanged?(false)
        rasterizeIfNeeded()
    }

    // MARK: - Dynamic Long-Strip Metrics

    private func updateScrollableMetrics() {
        let pageW = currentPageWidth
        let refH = currentRefPageHeight
        guard pageW > 0 else { return }

        let containerW = max(
            1,
            pageW - textView.textContainerInset.left - textView.textContainerInset.right - textView.textContainer.lineFragmentPadding * 2
        )
        let textHeight: CGFloat
        if textView.attributedText.length > 0 {
            let rect = textView.attributedText.boundingRect(
                with: CGSize(width: containerW, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil
            )
            textHeight = ceil(rect.height)
        } else {
            textHeight = 36
        }
        let measuredTextBottom = textView.textContainerInset.top + textHeight + 24

        var lowestCollageBottom: CGFloat = 0
        for item in canvas.items {
            let w = CGFloat(item.widthRatio) * pageW
            let h = pieceHeight(for: item, width: w)
            let rad = CGFloat(item.rotationDeg * .pi / 180)
            let rotatedHalfH = (abs(w * sin(rad)) + abs(h * cos(rad))) * 0.5
            let centerY = CGFloat(item.y) * refH
            lowestCollageBottom = max(lowestCollageBottom, centerY + rotatedHalfH + 22)
        }

        let requiredContentBottom = max(
            measuredTextBottom,
            lowestCollageBottom > 0 ? (lowestCollageBottom + 72) : 0
        )
        let effectiveBottomChrome = max(baseBottomInset, keyboardOverlap + 16)
        let extraCollageTail = max(0, requiredContentBottom - measuredTextBottom)
        let targetBottomInset = extraCollageTail + effectiveBottomChrome

        if abs(textView.textContainerInset.bottom - targetBottomInset) > 1.0 {
            textView.textContainerInset.bottom = targetBottomInset
        }
        let indicatorBottom = max(0, effectiveBottomChrome - 10)
        if abs(textView.verticalScrollIndicatorInsets.bottom - indicatorBottom) > 1.0 {
            textView.verticalScrollIndicatorInsets.bottom = indicatorBottom
        }

        let hostHeight = max(refH, requiredContentBottom + effectiveBottomChrome, textView.contentSize.height)
        let targetHostFrame = CGRect(x: 0, y: 0, width: pageW, height: hostHeight)
        if host.frame != targetHostFrame {
            host.frame = targetHostFrame
        }
        textView.bringSubviewToFront(host)
    }

    private func pieceHeight(for item: CanvasItem, width: CGFloat) -> CGFloat {
        switch item.type {
        case "polaroid_photo":
            return width * 1.18
        case "washi_tape":
            return width * 0.28
        case "text_box", "sticky_note":
            if let freeView = pieces[item.id] as? FreeTextPieceView, editingTextBoxID == item.id {
                return freeView.fittingHeight(
                    forWidth: width,
                    item: item,
                    defaultFace: currentFace,
                    defaultSize: currentFontSize,
                    placeholder: freeTextPlaceholder
                )
            }
            return FreeTextMetrics.measureHeight(
                for: item,
                width: width,
                defaultFace: currentFace,
                defaultSize: currentFontSize,
                placeholder: freeTextPlaceholder,
                scale: 1.0
            )
        default:
            return width
        }
    }

    private func rasterizeIfNeeded() {
        let typing = textView.isFirstResponder
        let canSafelyRasterize = typing && selectedPieceID == nil && editingTextBoxID == nil && host.bounds.height <= 1500
        host.layer.shouldRasterize = canSafelyRasterize
        if canSafelyRasterize {
            let resolvedScale = window?.windowScene?.screen.scale ?? traitCollection.displayScale
            host.layer.rasterizationScale = resolvedScale > 0 ? resolvedScale : 3.0
        }
    }

    // MARK: - Piece Construction & Decoration

    private func makePiece(_ item: CanvasItem) -> UIView {
        let view: UIView
        if FreeTextMetrics.isTextItem(item) {
            let textPiece = FreeTextPieceView()
            textPiece.onTextChanged = { [weak self] innerTV in
                guard let self, let pieceID = textPiece.accessibilityIdentifier else { return }
                self.handleFreeTextDidChange(id: pieceID, textView: innerTV)
            }
            textPiece.onDidEndEditing = { [weak self] in
                guard let self, let pieceID = textPiece.accessibilityIdentifier else { return }
                if self.editingTextBoxID == pieceID {
                    self.endEditingFreeText()
                }
            }
            view = textPiece
        } else {
            view = UIView()
        }
        view.accessibilityIdentifier = item.id

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapPiece(_:)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
        let rotate = UIRotationGestureRecognizer(target: self, action: #selector(rotate(_:)))

        tap.delegate = self
        pan.delegate = self
        pinch.delegate = self
        rotate.delegate = self

        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(rotate)
        return view
    }

    private func handleFreeTextDidChange(id: String, textView innerTV: UITextView) {
        guard let index = canvas.items.firstIndex(where: { $0.id == id }),
              let freeView = pieces[id] as? FreeTextPieceView else { return }

        if !didRecordUndoForCurrentFreeEdit {
            onBeforeCanvasMutation?()
            didRecordUndoForCurrentFreeEdit = true
        }

        let updatedText = innerTV.text ?? ""
        var item = canvas.items[index]
        item.caption = updatedText
        canvas.items[index] = item
        freeView.updatePlaceholderVisibility()

        let pageW = currentPageWidth
        let refH = currentRefPageHeight
        if pageW > 0 {
            let width = CGFloat(item.widthRatio) * pageW
            let oldHeight = freeView.bounds.height
            let newHeight = freeView.fittingHeight(
                forWidth: width,
                item: item,
                defaultFace: currentFace,
                defaultSize: currentFontSize,
                placeholder: freeTextPlaceholder
            )
            if abs(newHeight - oldHeight) > 0.5 {
                let rad = CGFloat(item.rotationDeg * .pi / 180)
                let deltaH = newHeight - oldHeight
                let dx = -sin(rad) * (deltaH * 0.5)
                let dy = cos(rad) * (deltaH * 0.5)
                freeView.transform = .identity
                freeView.bounds = CGRect(x: 0, y: 0, width: width, height: newHeight)
                freeView.center = CGPoint(x: freeView.center.x + dx, y: freeView.center.y + dy)
                freeView.transform = CGAffineTransform(rotationAngle: rad)
                item.x = min(1, max(0, Double(freeView.center.x / pageW)))
                item.y = min(CanvasDocument.maxLongStripNormalizedY, max(0.04, Double(freeView.center.y / refH)))
                canvas.items[index] = item
            }
            updateScrollableMetrics()
            scrollActiveFreeTextIntoViewIfNeeded(animated: false)
        }
        onTextActivity?()
        onChange?()
    }

    private func applyFreeTextShadow(for item: CanvasItem, to view: UIView) {
        let style = FreeTextBackdropStyle.resolved(for: item)
        switch style {
        case .paperCard, .stickyButter:
            applyRestingShadow(to: view)
        case .tapeLabel:
            view.layer.shadowColor = UIColor(named: "shadowWarm")?.cgColor ?? UIColor.black.cgColor
            view.layer.shadowOpacity = 0.12
            view.layer.shadowOffset = CGSize(width: 0.5, height: 2)
            view.layer.shadowRadius = 3
        case .plain:
            view.layer.shadowOpacity = 0
        }
    }

    private func decorate(_ view: UIView, item: CanvasItem) {
        if let freeView = view as? FreeTextPieceView, FreeTextMetrics.isTextItem(item) {
            let isEditingNow = (editingTextBoxID == item.id)
            freeView.configure(
                item: item,
                defaultFace: currentFace,
                defaultSize: currentFontSize,
                placeholder: freeTextPlaceholder,
                isEditing: isEditingNow,
                preserveTextIfEditing: true
            )
            applyFreeTextShadow(for: item, to: freeView)
            freeView.alpha = item.isPreviewLocked == true ? 0.72 : 1
            return
        }

        view.subviews.forEach { $0.removeFromSuperview() }
        view.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        view.backgroundColor = .clear

        let image: UIImage? = {
            if let cached = images[item.id] { return cached }
            if let uri = item.stickerImageURL, uri.hasPrefix("local-custom://"),
               let customImg = EditorCustomStickerStore.shared.image(forURI: uri) {
                return customImg
            }
            if let key = item.stickerId, key != "tape_sage_grid" {
                return UIImage(named: key)
            }
            return nil
        }()

        if item.type == "polaroid_photo" {
            let card = UIView(frame: view.bounds)
            card.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            card.backgroundColor = UIColor(red: 0.992, green: 0.984, blue: 0.965, alpha: 1.0)
            card.layer.cornerRadius = 5
            card.layer.borderWidth = 0.8
            card.layer.borderColor = UIColor(red: 0.72, green: 0.64, blue: 0.54, alpha: 0.48).cgColor
            view.addSubview(card)

            if let id = item.attachmentId, let photoImage = images[id] {
                let insetTop: CGFloat = 9
                let insetSide: CGFloat = 9
                let chinBottom: CGFloat = max(22, view.bounds.height * 0.16)
                let photo = UIImageView(image: photoImage)
                photo.contentMode = .scaleAspectFill
                photo.clipsToBounds = true
                photo.layer.cornerRadius = 2
                photo.frame = CGRect(
                    x: insetSide,
                    y: insetTop,
                    width: max(12, card.bounds.width - insetSide * 2),
                    height: max(12, card.bounds.height - insetTop - chinBottom)
                )
                photo.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                card.addSubview(photo)
            }

            // Custom-drawn semi-transparent diagonal gingham washi tape strip with torn zig-zag edges
            let tapeWidth = max(52, view.bounds.width * 0.46)
            let tapeHeight: CGFloat = 19
            let tapeFrame = CGRect(
                x: (view.bounds.width - tapeWidth) * 0.5,
                y: -tapeHeight * 0.46,
                width: tapeWidth,
                height: tapeHeight
            )
            let tapeView = TornWashiTapeUIView(frame: tapeFrame, tintStyle: .sageGingham)
            tapeView.transform = CGAffineTransform(rotationAngle: -0.048)
            tapeView.isUserInteractionEnabled = false
            view.addSubview(tapeView)
        } else if item.type == "washi_tape", image == nil {
            let style: TornWashiTapeUIView.TintStyle = (item.stickerId?.contains("lavender") == true) ? .lavenderWeave : .sageGingham
            let tape = TornWashiTapeUIView(frame: view.bounds, tintStyle: style)
            tape.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            tape.isUserInteractionEnabled = false
            view.addSubview(tape)
        } else if let image {
            let imageView = UIImageView(image: image)
            imageView.frame = view.bounds
            imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            imageView.contentMode = .scaleAspectFit
            view.addSubview(imageView)
        } else {
            let label = UILabel(frame: view.bounds)
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            label.text = item.stickerId
            label.textAlignment = .center
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = UIColor(named: "inkPrimary") ?? .label
            label.backgroundColor = UIColor(named: "sageSoft") ?? .systemGray5
            label.layer.cornerRadius = 12
            label.clipsToBounds = true
            view.addSubview(label)
        }

        if item.type == "sticker" || item.type == "polaroid_photo" || item.type == "custom_sticker" {
            applyRestingShadow(to: view)
        } else {
            view.layer.shadowOpacity = 0
        }
        view.alpha = item.isPreviewLocked == true ? 0.72 : 1
    }

    private func applyRestingShadow(to view: UIView) {
        view.layer.shadowColor = UIColor(named: "shadowWarm")?.cgColor ?? UIColor.black.cgColor
        view.layer.shadowOpacity = 0.20
        view.layer.shadowOffset = CGSize(width: 1.5, height: 4)
        view.layer.shadowRadius = 5.5
    }

    private func applyLiftedShadow(to view: UIView) {
        view.layer.shadowColor = UIColor(named: "shadowWarm")?.cgColor ?? UIColor.black.cgColor
        view.layer.shadowOpacity = 0.28
        view.layer.shadowOffset = CGSize(width: 3, height: 10)
        view.layer.shadowRadius = 11
    }

    private func setPieceLifted(_ lifted: Bool, view: UIView, item: CanvasItem) {
        let baseTransform = CGAffineTransform(rotationAngle: item.rotationDeg * .pi / 180)
        if lifted {
            PeelHaptics.soft(intensity: 0.42, quietMode: quietMode)
            SoundPlayer.shared.playSFX(.stickerPeel, quietMode: quietMode)
            applyLiftedShadow(to: view)
            guard !skipMotion else { return }
            UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
                view.transform = baseTransform.scaledBy(x: 1.05, y: 1.05)
            }
        } else {
            PeelHaptics.soft(intensity: 0.65, quietMode: quietMode)
            onPieceDropped?()
            let applyShadow: () -> Void = {
                if FreeTextMetrics.isTextItem(item) {
                    self.applyFreeTextShadow(for: item, to: view)
                } else if item.type == "sticker" || item.type == "polaroid_photo" || item.type == "custom_sticker" {
                    self.applyRestingShadow(to: view)
                } else {
                    view.layer.shadowOpacity = 0
                }
            }
            if skipMotion {
                view.transform = baseTransform
                applyShadow()
            } else {
                UIView.animate(
                    withDuration: 0.34,
                    delay: 0,
                    usingSpringWithDamping: 0.62,
                    initialSpringVelocity: 0.6,
                    options: [.allowUserInteraction]
                ) {
                    view.transform = baseTransform
                    applyShadow()
                }
            }
        }
    }

    private func placePieces() {
        let pageW = currentPageWidth
        let refH = currentRefPageHeight
        guard pageW > 0 else { return }

        for item in canvas.items.sorted(by: { $0.zIndex < $1.zIndex }) {
            guard let view = pieces[item.id] else { continue }
            host.bringSubviewToFront(view)
            let width = CGFloat(item.widthRatio) * pageW
            let height = pieceHeight(for: item, width: width)
            view.transform = .identity
            view.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            view.center = CGPoint(x: CGFloat(item.x) * pageW, y: CGFloat(item.y) * refH)
            decorate(view, item: item)
            view.transform = CGAffineTransform(rotationAngle: item.rotationDeg * .pi / 180)
        }
        syncSelectionGizmo()
    }

    private func syncSelectionGizmo() {
        guard editingTextBoxID == nil,
              let selectedID = selectedPieceID,
              let pieceView = pieces[selectedID],
              let item = item(for: pieceView) else {
            selectionGizmo.isHidden = true
            rasterizeIfNeeded()
            return
        }
        host.layer.shouldRasterize = false
        host.bringSubviewToFront(selectionGizmo)
        selectionGizmo.showsEditButton = FreeTextMetrics.isTextItem(item)
        selectionGizmo.isHidden = false
        let pad: CGFloat = 10
        selectionGizmo.transform = .identity
        selectionGizmo.bounds = CGRect(
            x: 0,
            y: 0,
            width: max(52, pieceView.bounds.width + pad * 2),
            height: max(52, pieceView.bounds.height + pad * 2)
        )
        selectionGizmo.center = pieceView.center
        selectionGizmo.setNeedsLayout()
        selectionGizmo.layoutIfNeeded()
        selectionGizmo.transform = CGAffineTransform(rotationAngle: item.rotationDeg * .pi / 180)
    }

    // MARK: - Selection Actions

    private func deleteSelectedPiece() {
        guard let selectedID = selectedPieceID,
              let target = canvas.items.first(where: { $0.id == selectedID }) else { return }
        if editingTextBoxID == selectedID {
            endEditingFreeText(removeIfEmpty: false)
        }
        onBeforeCanvasMutation?()
        canvas.items.removeAll { $0.id == selectedID }
        selectedPieceID = nil
        PeelHaptics.soft(intensity: 0.6, quietMode: quietMode)
        setCanvas(canvas)
        onSelectionChanged?(nil)
        onDeletePiece?(target)
        onChange?()
    }

    private func bringSelectedPieceToFront() {
        guard let selectedID = selectedPieceID,
              let index = canvas.items.firstIndex(where: { $0.id == selectedID }) else { return }
        let maxZ = canvas.items.map(\.zIndex).max() ?? 0
        if canvas.items.count > 1, canvas.items[index].zIndex == maxZ,
           canvas.items.filter({ $0.zIndex == maxZ }).count == 1 {
            PeelHaptics.selection(quietMode: quietMode)
            return
        }
        onBeforeCanvasMutation?()
        canvas.items[index].zIndex = maxZ + 1
        PeelHaptics.selection(quietMode: quietMode)
        setCanvas(canvas)
        onChange?()
    }

    // MARK: - Gesture Handlers

    @objc private func tapPiece(_ gesture: UITapGestureRecognizer) {
        guard !isPlacingText, let view = gesture.view, let tapped = item(for: view) else { return }
        if textView.isFirstResponder {
            textView.resignFirstResponder()
        }
        if let editingID = editingTextBoxID, editingID != tapped.id {
            endEditingFreeText()
        }
        PeelHaptics.selection(quietMode: quietMode)
        if selectedPieceID == tapped.id {
            if FreeTextMetrics.isTextItem(tapped) {
                beginEditingFreeText(id: tapped.id)
            } else {
                syncSelectionGizmo()
            }
        } else {
            selectPiece(id: tapped.id)
        }
    }

    @objc private func handleBackgroundTap(_ gesture: UITapGestureRecognizer) {
        if editingTextBoxID != nil {
            endEditingFreeText()
            return
        }
        guard selectedPieceID != nil else { return }
        selectPiece(id: nil)
    }

    @objc private func handlePlaceTextTap(_ gesture: UITapGestureRecognizer) {
        guard isPlacingText, gesture.state == .ended else { return }
        let pageW = currentPageWidth
        let refH = currentRefPageHeight
        guard pageW > 0, refH > 0 else { return }
        let ptInTextView = gesture.location(in: textView)
        let normalizedX = min(0.92, max(0.08, ptInTextView.x / pageW))
        let normalizedY = min(CGFloat(CanvasDocument.maxLongStripNormalizedY), max(0.06, ptInTextView.y / refH))
        onPlaceTextAtPoint?(CGPoint(x: normalizedX, y: normalizedY))
    }

    @objc private func handleCheckboxTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended else { return }
        let pt = gesture.location(in: textView)
        if let lineRange = hitChecklistLineRange(at: pt) {
            toggleCheckboxAtLine(lineRange)
        }
    }

    @objc private func pan(_ gesture: UIPanGestureRecognizer) {
        let pageW = currentPageWidth
        let refH = currentRefPageHeight
        guard let view = gesture.view, pageW > 0, var item = item(for: view) else { return }
        if gesture.state == .began {
            if editingTextBoxID != nil {
                endEditingFreeText()
            }
            if textView.isFirstResponder {
                textView.resignFirstResponder()
            }
            let selectionChanged = selectedPieceID != item.id
            selectedPieceID = item.id
            if selectionChanged {
                onSelectionChanged?(item.id)
            }
            onBeforeCanvasMutation?()
            host.bringSubviewToFront(view)
            host.bringSubviewToFront(selectionGizmo)
            setPieceLifted(true, view: view, item: item)
        }
        gestureActive = gesture.state != .ended && gesture.state != .cancelled
        let translation = gesture.translation(in: host)
        let clampedX = min(pageW - 18, max(18, view.center.x + translation.x))
        let clampedY = max(22, view.center.y + translation.y)
        view.center = CGPoint(x: clampedX, y: clampedY)
        gesture.setTranslation(.zero, in: host)
        syncSelectionGizmo()

        if clampedY + view.bounds.height > host.frame.height - 60 {
            host.frame.size.height = clampedY + view.bounds.height + baseBottomInset + 120
        }

        if gesture.state == .ended || gesture.state == .cancelled {
            item.x = min(1, max(0, Double(view.center.x / pageW)))
            item.y = min(CanvasDocument.maxLongStripNormalizedY, max(0.04, Double(view.center.y / refH)))
            gestureActive = false
            replace(item)
            setPieceLifted(false, view: view, item: item)
            onChange?()
        }
    }

    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        let pageW = currentPageWidth
        guard let view = gesture.view, pageW > 0, var item = item(for: view) else { return }
        if gesture.state == .began {
            if editingTextBoxID != nil {
                endEditingFreeText(removeIfEmpty: false, clearSelection: false)
            }
            if textView.isFirstResponder {
                textView.resignFirstResponder()
            }
            let selectionChanged = selectedPieceID != item.id
            selectedPieceID = item.id
            if selectionChanged {
                onSelectionChanged?(item.id)
            }
            onBeforeCanvasMutation?()
            host.bringSubviewToFront(view)
            host.bringSubviewToFront(selectionGizmo)
            applyLiftedShadow(to: view)
        }
        gestureActive = gesture.state != .ended && gesture.state != .cancelled
        let currentWidth = CGFloat(item.widthRatio) * pageW
        let next = (currentWidth > 1 ? currentWidth : view.bounds.width) * gesture.scale
        let minRatio: Double = FreeTextMetrics.isTextItem(item) ? 0.16 : 0.12
        let maxRatio: Double = FreeTextMetrics.isTextItem(item) ? 0.92 : 0.84
        let ratio = min(maxRatio, max(minRatio, Double(next / pageW)))
        item.widthRatio = ratio
        gesture.scale = 1
        if gesture.state == .ended || gesture.state == .cancelled {
            gestureActive = false
            replace(item)
            setPieceLifted(false, view: view, item: item)
            onChange?()
        } else {
            update(item)
            let newW = CGFloat(ratio) * pageW
            let newH = pieceHeight(for: item, width: newW)
            let rad = CGFloat(item.rotationDeg * .pi / 180)
            view.transform = .identity
            view.bounds = CGRect(x: 0, y: 0, width: newW, height: newH)
            decorate(view, item: item)
            view.transform = CGAffineTransform(rotationAngle: rad)
            applyLiftedShadow(to: view)
            syncSelectionGizmo()
        }
    }

    @objc private func rotate(_ gesture: UIRotationGestureRecognizer) {
        guard let view = gesture.view, var item = item(for: view) else { return }
        if gesture.state == .began {
            if editingTextBoxID != nil {
                endEditingFreeText(removeIfEmpty: false, clearSelection: false)
            }
            if textView.isFirstResponder {
                textView.resignFirstResponder()
            }
            let selectionChanged = selectedPieceID != item.id
            selectedPieceID = item.id
            if selectionChanged {
                onSelectionChanged?(item.id)
            }
            onBeforeCanvasMutation?()
            host.bringSubviewToFront(view)
            host.bringSubviewToFront(selectionGizmo)
            applyLiftedShadow(to: view)
        }
        gestureActive = gesture.state != .ended && gesture.state != .cancelled
        var degrees = item.rotationDeg + Double(gesture.rotation) * 180 / .pi
        if abs(degrees) < 2.5 {
            if abs(item.rotationDeg) >= 2.5 {
                PeelHaptics.selection(quietMode: quietMode)
            }
            degrees = 0
        }
        gesture.rotation = 0
        item.rotationDeg = degrees
        view.transform = CGAffineTransform(rotationAngle: degrees * .pi / 180)
        if gesture.state == .ended || gesture.state == .cancelled {
            gestureActive = false
            replace(item)
            setPieceLifted(false, view: view, item: item)
            onChange?()
        } else {
            update(item)
            syncSelectionGizmo()
        }
    }

    /// Single-finger bottom-right handle drag for simultaneous scale + rotation!
    @objc private func handleTransformPan(_ gesture: UIPanGestureRecognizer) {
        let pageW = currentPageWidth
        guard pageW > 0,
              let selectedID = selectedPieceID,
              let pieceView = pieces[selectedID],
              var item = item(for: pieceView) else { return }

        let touchInHost = gesture.location(in: host)
        let center = pieceView.center
        let vx = touchInHost.x - center.x
        let vy = touchInHost.y - center.y
        let distance = max(18, hypot(vx, vy))
        let angle = atan2(vy, vx)

        switch gesture.state {
        case .began:
            if textView.isFirstResponder {
                textView.resignFirstResponder()
            }
            onBeforeCanvasMutation?()
            gestureActive = true
            handleStartDistance = distance
            handleStartAngle = angle
            handleStartWidthRatio = item.widthRatio
            handleStartRotationDeg = item.rotationDeg
            applyLiftedShadow(to: pieceView)
            PeelHaptics.soft(intensity: 0.42, quietMode: quietMode)

        case .changed:
            gestureActive = true
            let scaleFactor = Double(distance / max(handleStartDistance, 18))
            let minRatio: Double = FreeTextMetrics.isTextItem(item) ? 0.16 : 0.12
            let maxRatio: Double = FreeTextMetrics.isTextItem(item) ? 0.92 : 0.84
            let newRatio = min(maxRatio, max(minRatio, handleStartWidthRatio * scaleFactor))

            var angleDelta = Double(angle - handleStartAngle) * 180 / .pi
            if angleDelta > 180 { angleDelta -= 360 }
            if angleDelta < -180 { angleDelta += 360 }
            var newRotation = handleStartRotationDeg + angleDelta
            if abs(newRotation) < 2.5 {
                if abs(item.rotationDeg) >= 2.5 {
                    PeelHaptics.selection(quietMode: quietMode)
                }
                newRotation = 0
            }

            item.widthRatio = newRatio
            item.rotationDeg = newRotation
            update(item)

            let newW = CGFloat(newRatio) * pageW
            let newH = pieceHeight(for: item, width: newW)
            pieceView.transform = .identity
            pieceView.bounds = CGRect(x: 0, y: 0, width: newW, height: newH)
            decorate(pieceView, item: item)
            pieceView.transform = CGAffineTransform(rotationAngle: newRotation * .pi / 180)
            applyLiftedShadow(to: pieceView)
            syncSelectionGizmo()

        case .ended, .cancelled, .failed:
            gestureActive = false
            replace(item)
            setPieceLifted(false, view: pieceView, item: item)
            onChange?()

        default:
            break
        }
    }

    private func item(for view: UIView) -> CanvasItem? {
        canvas.items.first { $0.id == view.accessibilityIdentifier }
    }

    private func replace(_ item: CanvasItem) {
        update(item)
        setCanvas(canvas)
    }

    private func update(_ item: CanvasItem) {
        if let index = canvas.items.firstIndex(where: { $0.id == item.id }) {
            canvas.items[index] = item
        }
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === placeTextTap {
            return isPlacingText
        }
        if isPlacingText {
            return false
        }
        if gestureRecognizer === backgroundTap || gestureRecognizer === checkboxTap {
            var cursor: UIView? = touch.view
            while let current = cursor, current !== textView {
                if current === selectionGizmo.deleteButton
                    || current === selectionGizmo.frontButton
                    || current === selectionGizmo.editButton
                    || current === selectionGizmo.transformHandle
                    || pieces.values.contains(where: { $0 === current }) {
                    return false
                }
                cursor = current.superview
            }
            if gestureRecognizer === checkboxTap {
                if editingTextBoxID != nil { return false }
                let pt = touch.location(in: textView)
                return hitChecklistLineRange(at: pt) != nil
            }
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        if gestureRecognizer === backgroundTap || other === backgroundTap {
            return true
        }
        // Prevent UIScrollView (`textView`) from scrolling while dragging/resizing a collage piece!
        if other === textView.panGestureRecognizer || gestureRecognizer === textView.panGestureRecognizer {
            return false
        }
        if gestureRecognizer.view != nil, gestureRecognizer.view === other.view {
            return true
        }
        return false
    }

    // MARK: - Keyboard Overlap Handling

    @objc private func keyboard(_ note: Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let local = convert(frame, from: nil)
        keyboardOverlap = max(0, bounds.maxY - local.minY)
        updateScrollableMetrics()
        if editingTextBoxID != nil {
            scrollActiveFreeTextIntoViewIfNeeded(animated: true)
        }
    }

    @objc private func keyboardWillHide(_ note: Notification) {
        keyboardOverlap = 0
        updateScrollableMetrics()
    }

    static func font(face: JournalTypeface, size: Double, traits: UIFontDescriptor.SymbolicTraits = []) -> UIFont {
        let base: UIFont
        if face == .rounded {
            base = UIFont.systemFont(ofSize: size, weight: traits.contains(.traitBold) ? .bold : .regular).rounded()
        } else if let name = face.uiFontName, let custom = UIFont(name: name, size: size) {
            base = custom
        } else {
            base = UIFont.systemFont(ofSize: size, weight: traits.contains(.traitBold) ? .bold : .regular)
        }
        guard !traits.isEmpty else { return base }
        let combinedTraits = base.fontDescriptor.symbolicTraits.union(traits)
        if let desc = base.fontDescriptor.withSymbolicTraits(combinedTraits) {
            return UIFont(descriptor: desc, size: size)
        }
        let sysDesc = UIFont.systemFont(ofSize: size, weight: traits.contains(.traitBold) ? .bold : .regular).fontDescriptor
        let traitedSys = sysDesc.withSymbolicTraits(traits) ?? sysDesc
        let roundedTraited = traitedSys.withDesign(.rounded) ?? traitedSys
        return UIFont(descriptor: roundedTraited, size: size)
    }
}

// MARK: - TornWashiTapeUIView (Custom Semi-Transparent Diagonal Gingham Strip with Torn Edges)

final class TornWashiTapeUIView: UIView {
    enum TintStyle {
        case sageGingham
        case lavenderWeave
    }

    private let tintStyle: TintStyle

    init(frame: CGRect, tintStyle: TintStyle = .sageGingham) {
        self.tintStyle = tintStyle
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowOffset = CGSize(width: 0, height: 1.2)
        layer.shadowRadius = 2.0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard rect.width > 6, rect.height > 4, let ctx = UIGraphicsGetCurrentContext() else { return }

        let tornPath = makeTornPath(in: rect.insetBy(dx: 0.5, dy: 0.5))
        ctx.saveGState()
        tornPath.addClip()

        let baseColor: UIColor
        let stripeColor: UIColor
        switch tintStyle {
        case .sageGingham:
            baseColor = UIColor(red: 0.58, green: 0.71, blue: 0.59, alpha: 0.78)
            stripeColor = UIColor(red: 0.98, green: 0.99, blue: 0.96, alpha: 0.42)
        case .lavenderWeave:
            baseColor = UIColor(red: 0.67, green: 0.61, blue: 0.84, alpha: 0.72)
            stripeColor = UIColor(red: 0.99, green: 0.98, blue: 1.0, alpha: 0.36)
        }

        ctx.setFillColor(baseColor.cgColor)
        ctx.fill(rect)

        // Diagonal gingham weave strips
        let step: CGFloat = 6.5
        ctx.setStrokeColor(stripeColor.cgColor)
        ctx.setLineWidth(1.35)

        var d: CGFloat = -rect.height
        while d < rect.width + rect.height {
            ctx.move(to: CGPoint(x: d, y: rect.maxY))
            ctx.addLine(to: CGPoint(x: d + rect.height, y: rect.minY))
            d += step
        }
        ctx.strokePath()

        if tintStyle == .sageGingham {
            ctx.setStrokeColor(stripeColor.withAlphaComponent(0.28).cgColor)
            ctx.setLineWidth(0.95)
            var d2: CGFloat = -rect.height
            while d2 < rect.width + rect.height {
                ctx.move(to: CGPoint(x: d2, y: rect.minY))
                ctx.addLine(to: CGPoint(x: d2 + rect.height, y: rect.maxY))
                d2 += step
            }
            ctx.strokePath()
        }

        ctx.restoreGState()

        UIColor(white: 1.0, alpha: 0.38).setStroke()
        tornPath.lineWidth = 0.7
        tornPath.stroke()
    }

    private func makeTornPath(in rect: CGRect) -> UIBezierPath {
        let teeth = max(3, Int(rect.height / 4.5))
        let toothW = min(4.2, rect.width * 0.10)
        let stepY = rect.height / CGFloat(teeth * 2)

        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX + toothW * 0.45, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - toothW * 0.45, y: rect.minY))

        for i in 0..<(teeth * 2) {
            let y = rect.minY + stepY * CGFloat(i + 1)
            let x = (i % 2 == 0) ? rect.maxX : (rect.maxX - toothW)
            path.addLine(to: CGPoint(x: x, y: y))
        }

        path.addLine(to: CGPoint(x: rect.minX + toothW * 0.45, y: rect.maxY))

        for i in stride(from: teeth * 2 - 1, through: 0, by: -1) {
            let y = rect.minY + stepY * CGFloat(i)
            let x = (i % 2 == 0) ? rect.minX : (rect.minX + toothW)
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.close()
        return path
    }
}

// MARK: - FreeTextPieceView (Inline-Editable Free-Placed Text Box & Sticky Note)

final class FreeTextPieceView: UIView, UITextViewDelegate {
    let backdropView = UIView()
    let miniTapeView = TornWashiTapeUIView(frame: .zero, tintStyle: .lavenderWeave)
    let innerTextView = UITextView()
    let placeholderLabel = UILabel()
    private let editingOutlineLayer = CAShapeLayer()

    var onTextChanged: ((UITextView) -> Void)?
    var onDidEndEditing: (() -> Void)?

    private var currentBackdrop: FreeTextBackdropStyle = .plain
    private var isEditingText = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false

        backdropView.isUserInteractionEnabled = false
        addSubview(backdropView)

        miniTapeView.isUserInteractionEnabled = false
        miniTapeView.isHidden = true
        addSubview(miniTapeView)

        editingOutlineLayer.fillColor = UIColor.clear.cgColor
        editingOutlineLayer.strokeColor = (UIColor(named: "accentLavender") ?? UIColor(red: 0.50, green: 0.43, blue: 0.68, alpha: 1.0)).withAlphaComponent(0.85).cgColor
        editingOutlineLayer.lineWidth = 1.4
        editingOutlineLayer.lineDashPattern = [5, 3]
        editingOutlineLayer.isHidden = true
        layer.addSublayer(editingOutlineLayer)

        innerTextView.backgroundColor = .clear
        innerTextView.isOpaque = false
        innerTextView.isScrollEnabled = false
        innerTextView.showsVerticalScrollIndicator = false
        innerTextView.showsHorizontalScrollIndicator = false
        innerTextView.textContainerInset = .zero
        innerTextView.textContainer.lineFragmentPadding = 0
        innerTextView.tintColor = UIColor(named: "accentLavender")
        innerTextView.delegate = self
        innerTextView.isEditable = false
        innerTextView.isSelectable = false
        innerTextView.isUserInteractionEnabled = false
        addSubview(innerTextView)

        placeholderLabel.numberOfLines = 0
        placeholderLabel.textColor = (UIColor(named: "inkTertiary") ?? .secondaryLabel).withAlphaComponent(0.75)
        placeholderLabel.isUserInteractionEnabled = false
        addSubview(placeholderLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(
        item: CanvasItem,
        defaultFace: JournalTypeface,
        defaultSize: Double,
        placeholder: String,
        isEditing: Bool,
        preserveTextIfEditing: Bool
    ) {
        currentBackdrop = FreeTextBackdropStyle.resolved(for: item)
        isEditingText = isEditing

        let font = FreeTextMetrics.resolvedFont(for: item, defaultFace: defaultFace, defaultSize: defaultSize, scale: 1.0)
        let inkColor = FreeTextInkToken.resolved(for: item).uiColor
        let pStyle = FreeTextMetrics.paragraphStyle(for: item, scale: 1.0)

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: inkColor,
            .paragraphStyle: pStyle
        ]

        innerTextView.typingAttributes = attrs
        innerTextView.textAlignment = FreeTextAlignment.resolved(for: item).nsTextAlignment
        innerTextView.isEditable = isEditing
        innerTextView.isSelectable = isEditing
        innerTextView.isUserInteractionEnabled = isEditing

        let caption = item.caption ?? ""
        if !(preserveTextIfEditing && isEditing && innerTextView.markedTextRange != nil) {
            if !isEditing || !preserveTextIfEditing || innerTextView.text != caption {
                let savedRange = innerTextView.selectedRange
                innerTextView.attributedText = NSAttributedString(string: caption, attributes: attrs)
                if isEditing, savedRange.location + savedRange.length <= innerTextView.attributedText.length {
                    innerTextView.selectedRange = savedRange
                }
            } else {
                // Re-apply style attributes in place without replacing active text
                let savedRange = innerTextView.selectedRange
                innerTextView.textStorage.beginEditing()
                innerTextView.textStorage.setAttributes(attrs, range: NSRange(location: 0, length: innerTextView.textStorage.length))
                innerTextView.textStorage.endEditing()
                if savedRange.location + savedRange.length <= innerTextView.textStorage.length {
                    innerTextView.selectedRange = savedRange
                }
            }
        }

        placeholderLabel.font = font
        placeholderLabel.textAlignment = FreeTextAlignment.resolved(for: item).nsTextAlignment
        placeholderLabel.text = placeholder
        updatePlaceholderVisibility()

        applyBackdropAppearance()
        editingOutlineLayer.isHidden = !isEditing
        setNeedsLayout()
        layoutIfNeeded()
    }

    func updatePlaceholderVisibility() {
        let hasText = !(innerTextView.text ?? "").isEmpty
        placeholderLabel.isHidden = hasText
    }

    func fittingHeight(
        forWidth width: CGFloat,
        item: CanvasItem,
        defaultFace: JournalTypeface,
        defaultSize: Double,
        placeholder: String
    ) -> CGFloat {
        let style = FreeTextBackdropStyle.resolved(for: item)
        let insets = style.contentInsets(scale: 1.0)
        let textWidth = max(24, width - insets.left - insets.right)

        if isEditingText {
            let fitted = innerTextView.sizeThatFits(CGSize(width: textWidth, height: .greatestFiniteMagnitude)).height
            let minLine = ceil((innerTextView.font ?? FreeTextMetrics.resolvedFont(for: item, defaultFace: defaultFace, defaultSize: defaultSize)).lineHeight)
            let total = max(minLine, ceil(fitted)) + insets.top + insets.bottom + 4
            if item.type == "sticky_note" {
                return max(width * 0.88, 96, total)
            }
            if style == .stickyButter {
                return max(width * 0.68, 82, total)
            }
            return max(38, total)
        }

        return FreeTextMetrics.measureHeight(
            for: item,
            width: width,
            defaultFace: defaultFace,
            defaultSize: defaultSize,
            placeholder: placeholder,
            scale: 1.0
        )
    }

    private func applyBackdropAppearance() {
        switch currentBackdrop {
        case .plain:
            backdropView.backgroundColor = .clear
            backdropView.layer.cornerRadius = 8
            backdropView.layer.borderWidth = 0
            backdropView.layer.borderColor = nil
            miniTapeView.isHidden = true
        case .paperCard:
            backdropView.backgroundColor = (UIColor(named: "paperCream") ?? UIColor(red: 0.992, green: 0.980, blue: 0.945, alpha: 1.0)).withAlphaComponent(0.96)
            backdropView.layer.cornerRadius = 10
            backdropView.layer.borderWidth = 0.9
            backdropView.layer.borderColor = (UIColor(named: "stitchLine") ?? .systemGray4).withAlphaComponent(0.65).cgColor
            miniTapeView.isHidden = true
        case .tapeLabel:
            backdropView.backgroundColor = (UIColor(named: "sageSoft") ?? UIColor(red: 0.85, green: 0.91, blue: 0.85, alpha: 1.0)).withAlphaComponent(0.86)
            backdropView.layer.cornerRadius = 6
            backdropView.layer.borderWidth = 0.8
            backdropView.layer.borderColor = (UIColor(named: "waxSage") ?? .systemGreen).withAlphaComponent(0.35).cgColor
            miniTapeView.isHidden = true
        case .stickyButter:
            backdropView.backgroundColor = UIColor(named: "butterSoft") ?? UIColor(red: 0.97, green: 0.94, blue: 0.83, alpha: 1.0)
            backdropView.layer.cornerRadius = 8
            backdropView.layer.borderWidth = 0.8
            backdropView.layer.borderColor = (UIColor(named: "stitchLine") ?? .systemGray4).withAlphaComponent(0.55).cgColor
            miniTapeView.isHidden = false
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backdropView.frame = bounds
        editingOutlineLayer.frame = bounds
        editingOutlineLayer.path = UIBezierPath(roundedRect: bounds.insetBy(dx: -3, dy: -3), cornerRadius: 10).cgPath

        let tapeW = min(44, max(30, bounds.width * 0.36))
        miniTapeView.frame = CGRect(x: (bounds.width - tapeW) * 0.5, y: -7, width: tapeW, height: 14)

        let insets = currentBackdrop.contentInsets(scale: 1.0)
        let contentFrame = CGRect(
            x: insets.left,
            y: insets.top,
            width: max(20, bounds.width - insets.left - insets.right),
            height: max(20, bounds.height - insets.top - insets.bottom)
        )
        innerTextView.frame = contentFrame
        let phFit = placeholderLabel.sizeThatFits(CGSize(width: contentFrame.width, height: .greatestFiniteMagnitude))
        placeholderLabel.frame = CGRect(
            x: contentFrame.minX,
            y: contentFrame.minY,
            width: contentFrame.width,
            height: min(contentFrame.height, ceil(phFit.height))
        )
    }

    func textViewDidChange(_ textView: UITextView) {
        updatePlaceholderVisibility()
        onTextChanged?(textView)
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        onDidEndEditing?()
    }
}

// MARK: - PieceSelectionGizmoView (Warm Dashed Frame + Tactile Corner Handles)

final class PieceSelectionGizmoView: UIView {
    let borderLayer = CAShapeLayer()
    let glowLayer = CAShapeLayer()
    let deleteButton = UIButton(type: .custom)
    let frontButton = UIButton(type: .custom)
    let editButton = UIButton(type: .custom)
    let transformHandle = UIView()

    var onDelete: (() -> Void)?
    var onBringToFront: (() -> Void)?
    var onEdit: (() -> Void)?

    var showsEditButton: Bool = false {
        didSet {
            editButton.isHidden = !showsEditButton
        }
    }

    private let handleSize: CGFloat = 34
    private let hitOutset: CGFloat = 24

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        clipsToBounds = false

        glowLayer.fillColor = UIColor.clear.cgColor
        glowLayer.strokeColor = UIColor(red: 0.99, green: 0.97, blue: 0.93, alpha: 0.88).cgColor
        glowLayer.lineWidth = 3.2
        layer.addSublayer(glowLayer)

        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.strokeColor = UIColor(red: 0.50, green: 0.43, blue: 0.68, alpha: 0.92).cgColor
        borderLayer.lineWidth = 1.6
        borderLayer.lineDashPattern = [5.5, 3.5]
        borderLayer.lineCap = .round
        layer.addSublayer(borderLayer)

        configureCornerBadge(
            button: deleteButton,
            symbol: "xmark",
            tint: UIColor(red: 0.80, green: 0.34, blue: 0.28, alpha: 1.0),
            action: #selector(didTapDelete)
        )
        addSubview(deleteButton)

        configureCornerBadge(
            button: frontButton,
            symbol: "square.2.layers.3d.top.filled",
            tint: UIColor(red: 0.20, green: 0.17, blue: 0.15, alpha: 1.0),
            action: #selector(didTapFront)
        )
        addSubview(frontButton)

        configureCornerBadge(
            button: editButton,
            symbol: "pencil",
            tint: UIColor(red: 0.45, green: 0.38, blue: 0.64, alpha: 1.0),
            action: #selector(didTapEdit)
        )
        editButton.isHidden = true
        addSubview(editButton)

        configureDragHandle()
        addSubview(transformHandle)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func applyAccessibilityLabels(_ labels: SelectionAccessibilityLabels) {
        deleteButton.accessibilityLabel = labels.delete
        frontButton.accessibilityLabel = labels.bringToFront
        editButton.accessibilityLabel = labels.edit
        transformHandle.accessibilityLabel = labels.resizeRotate
    }

    private func configureCornerBadge(button: UIButton, symbol: String, tint: UIColor, action: Selector) {
        button.frame = CGRect(x: 0, y: 0, width: handleSize, height: handleSize)
        button.backgroundColor = UIColor(red: 0.992, green: 0.976, blue: 0.940, alpha: 0.98)
        button.layer.cornerRadius = handleSize * 0.5
        button.layer.borderWidth = 1.1
        button.layer.borderColor = UIColor(red: 0.68, green: 0.58, blue: 0.47, alpha: 0.80).cgColor
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.20
        button.layer.shadowOffset = CGSize(width: 0, height: 2)
        button.layer.shadowRadius = 3.5
        let config = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        button.setImage(UIImage(systemName: symbol, withConfiguration: config), for: .normal)
        button.tintColor = tint
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func configureDragHandle() {
        transformHandle.frame = CGRect(x: 0, y: 0, width: handleSize, height: handleSize)
        transformHandle.backgroundColor = UIColor(red: 0.55, green: 0.48, blue: 0.76, alpha: 0.98)
        transformHandle.layer.cornerRadius = handleSize * 0.5
        transformHandle.layer.borderWidth = 1.2
        transformHandle.layer.borderColor = UIColor(red: 0.99, green: 0.98, blue: 0.95, alpha: 0.92).cgColor
        transformHandle.layer.shadowColor = UIColor.black.cgColor
        transformHandle.layer.shadowOpacity = 0.22
        transformHandle.layer.shadowOffset = CGSize(width: 0, height: 2)
        transformHandle.layer.shadowRadius = 3.5
        transformHandle.isAccessibilityElement = true
        transformHandle.accessibilityTraits = .button

        let config = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        let icon = UIImageView(image: UIImage(systemName: "arrow.up.left.and.down.right", withConfiguration: config))
        icon.tintColor = UIColor(red: 0.99, green: 0.98, blue: 0.96, alpha: 1.0)
        icon.contentMode = .center
        icon.frame = transformHandle.bounds
        icon.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        transformHandle.addSubview(icon)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath(roundedRect: bounds, cornerRadius: 10).cgPath
        glowLayer.frame = bounds
        glowLayer.path = path
        borderLayer.frame = bounds
        borderLayer.path = path

        deleteButton.center = CGPoint(x: bounds.minX, y: bounds.minY)
        frontButton.center = CGPoint(x: bounds.maxX, y: bounds.minY)
        editButton.center = CGPoint(x: bounds.minX, y: bounds.maxY)
        transformHandle.center = CGPoint(x: bounds.maxX, y: bounds.maxY)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard !isHidden, alpha > 0.01 else { return false }
        return bounds.insetBy(dx: -hitOutset, dy: -hitOutset).contains(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled else { return nil }
        var handles: [UIView] = [deleteButton, frontButton, transformHandle]
        if !editButton.isHidden {
            handles.append(editButton)
        }
        for handle in handles {
            let local = convert(point, to: handle)
            // Expand each 34pt badge to a 42x42pt tactile hit target
            if handle.bounds.insetBy(dx: -4, dy: -4).contains(local) {
                return handle
            }
        }
        return nil
    }

    @objc private func didTapDelete() {
        onDelete?()
    }

    @objc private func didTapFront() {
        onBringToFront?()
    }

    @objc private func didTapEdit() {
        onEdit?()
    }
}

private extension UIFont {
    func rounded() -> UIFont {
        guard let descriptor = fontDescriptor.withDesign(.rounded) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}

final class PassThroughView: UIView {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // Allow touches on corner selection handles slightly outside host bounds if near edges
        bounds.insetBy(dx: -24, dy: -24).contains(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
