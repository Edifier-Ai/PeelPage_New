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

final class ComposerBridge: ObservableObject {
    weak var view: ComposerView?
    var onChange: (() -> Void)?
    var onBeforeCanvasMutation: (() -> Void)?
    var onTextActivity: (() -> Void)?
    var onPieceDropped: (() -> Void)?
    var isDirty = false

    func replace(canvas: CanvasDocument) { view?.setCanvas(canvas) }
    func rtf() -> Data? { view?.rtfData() }
    func plain() -> String { view?.textView.text ?? "" }
    func currentCanvas() -> CanvasDocument { view?.canvas ?? .empty }
    func toggleChecklist() { view?.toggleChecklist() }
    func insert(_ text: String) { view?.insert(text) }
    func applyTypography(face: JournalTypeface, size: Double, spacing: Double) {
        view?.applyTypography(face: face, size: size, spacing: spacing)
    }
    func bouncePiece(id: String) { view?.bouncePiece(id: id) }
}

struct ComposerRepresentable: UIViewRepresentable {
    let bridge: ComposerBridge
    let canvas: CanvasDocument
    let entry: JournalEntry
    let images: [String: UIImage]
    let placeholder: String
    var reduceMotion: Bool = false
    var quietMode: Bool = false

    func makeUIView(context: Context) -> ComposerView {
        let view = ComposerView()
        view.reduceMotion = reduceMotion
        view.quietMode = quietMode
        view.images = images
        view.placeholder.text = placeholder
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
        view.onTextActivity = {
            bridge.onTextActivity?()
        }
        view.onPieceDropped = {
            bridge.onPieceDropped?()
        }
        bridge.view = view
        return view
    }

    func updateUIView(_ uiView: ComposerView, context: Context) {
        uiView.reduceMotion = reduceMotion
        uiView.quietMode = quietMode
        let changedImages = uiView.images != images
        uiView.images = images
        if !uiView.gestureActive, uiView.canvas != canvas || changedImages {
            uiView.setCanvas(canvas)
        }
    }
}

final class ComposerView: UIView, UITextViewDelegate, UIGestureRecognizerDelegate {
    let textView = UITextView(usingTextLayoutManager: true)
    let host = PassThroughView()
    let placeholder = UILabel()
    var canvas = CanvasDocument.empty
    var onChange: (() -> Void)?
    var onBeforeCanvasMutation: (() -> Void)?
    var onTextActivity: (() -> Void)?
    var onPieceDropped: (() -> Void)?
    var gestureActive = false
    var images: [String: UIImage] = [:]
    private var pieces: [String: UIView] = [:]
    var reduceMotion = false
    var quietMode = false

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
        textView.font = Self.font(face: .rounded, size: 17)
        textView.textColor = UIColor(named: "inkPrimary")
        textView.tintColor = UIColor(named: "accentLavender")
        textView.textContainerInset = UIEdgeInsets(top: 10, left: 14, bottom: 204, right: 14)
        textView.adjustsFontForContentSizeCategory = true
        host.backgroundColor = .clear
        addSubview(textView)

        placeholder.textColor = UIColor(named: "inkTertiary")
        placeholder.font = Self.font(face: .rounded, size: 17)
        placeholder.adjustsFontForContentSizeCategory = true
        placeholder.numberOfLines = 0
        placeholder.isAccessibilityElement = false
        placeholder.isUserInteractionEnabled = false
        addSubview(placeholder)
        addSubview(host)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboard(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        textView.frame = bounds
        host.frame = bounds
        let availableWidth = max(0, bounds.width - 38)
        let fitting = placeholder.sizeThatFits(CGSize(width: availableWidth, height: .greatestFiniteMagnitude))
        placeholder.frame = CGRect(x: 19, y: 10, width: availableWidth, height: fitting.height)
        if !gestureActive { placePieces() }
    }

    func load(rtf: Data?, fallback: String, canvas: CanvasDocument, face: JournalTypeface, size: Double, spacing: Double) {
        if let rtf,
           let text = try? NSAttributedString(
               data: rtf,
               options: [.documentType: NSAttributedString.DocumentType.rtf],
               documentAttributes: nil
           ),
           text.length > 0 {
            textView.attributedText = text
        } else {
            textView.text = fallback
        }
        placeholder.isHidden = !textView.text.isEmpty
        textView.accessibilityLabel = placeholder.text
        applyTypography(face: face, size: size, spacing: spacing)
        setCanvas(canvas)
    }

    func setCanvas(_ document: CanvasDocument) {
        canvas = document
        let ids = Set(document.items.map(\.id))
        for (id, view) in pieces where !ids.contains(id) {
            view.removeFromSuperview()
            pieces[id] = nil
        }
        for item in document.items {
            let view = pieces[item.id] ?? makePiece(item)
            pieces[item.id] = view
            if view.superview == nil { host.addSubview(view) }
        }
        placePieces()
        rasterizeIfNeeded()
    }

    /// Sticker drop bounce animation when a piece lands on the dot-grid paper.
    func bouncePiece(id: String) {
        guard !skipMotion else { return }
        guard let view = pieces[id] else { return }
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
        }
    }

    func rtfData() -> Data? {
        try? textView.attributedText.data(
            from: NSRange(location: 0, length: textView.attributedText.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
    }

    func applyTypography(face: JournalTypeface, size: Double, spacing: Double) {
        let font = Self.font(face: face, size: size)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = spacing
        style.paragraphSpacing = 12
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: UIColor(named: "inkPrimary") ?? .darkText,
            .paragraphStyle: style
        ]
        if textView.attributedText.length > 0 {
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            mutable.addAttributes([.font: font, .paragraphStyle: style], range: NSRange(location: 0, length: mutable.length))
            textView.attributedText = mutable
        }
    }

    func toggleChecklist() {
        let text = textView.text ?? ""
        let ns = text as NSString
        let range = textView.selectedRange
        let line = ns.lineRange(for: range)
        var lineText = ns.substring(with: line)
        if lineText.hasPrefix("- [ ] ") {
            lineText = "- [x] " + lineText.dropFirst(6)
        } else if lineText.hasPrefix("- [x] ") {
            lineText = "- [ ] " + lineText.dropFirst(6)
        } else {
            lineText = "- [ ] " + lineText
        }
        textView.textStorage.replaceCharacters(in: line, with: lineText)
        onChange?()
    }

    func insert(_ extra: String) {
        textView.insertText(extra)
        placeholder.isHidden = !textView.text.isEmpty
        onChange?()
    }

    func textViewDidChange(_ textView: UITextView) {
        placeholder.isHidden = !textView.text.isEmpty
        rasterizeIfNeeded()
        onTextActivity?()
        onChange?()
    }

    func textViewDidBeginEditing(_ textView: UITextView) { rasterizeIfNeeded() }
    func textViewDidEndEditing(_ textView: UITextView) { rasterizeIfNeeded() }

    private func rasterizeIfNeeded() {
        let typing = textView.isFirstResponder
        host.layer.shouldRasterize = typing
        host.layer.rasterizationScale = UIScreen.main.scale
    }

    private func makePiece(_ item: CanvasItem) -> UIView {
        let view = UIView()
        view.accessibilityIdentifier = item.id
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
        let rotate = UIRotationGestureRecognizer(target: self, action: #selector(rotate(_:)))
        pan.delegate = self
        pinch.delegate = self
        rotate.delegate = self
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(rotate)
        return view
    }

    private func decorate(_ view: UIView, item: CanvasItem) {
        view.subviews.forEach { $0.removeFromSuperview() }
        view.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        view.backgroundColor = .clear

        let image = images[item.id] ?? UIImage(named: item.stickerId ?? "")
        if item.type == "polaroid_photo" {
            let card = UIView(frame: view.bounds)
            card.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            card.backgroundColor = UIColor(named: "stickerBorderWhite")
            card.layer.cornerRadius = 5
            card.layer.borderWidth = 0.8
            card.layer.borderColor = (UIColor(named: "stitchLine") ?? .systemGray4).withAlphaComponent(0.45).cgColor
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

            // Sage-grid washi tape strip fastening the top edge of the Polaroid
            let tapeWidth = max(44, view.bounds.width * 0.44)
            let tapeHeight: CGFloat = 18
            let tapeFrame = CGRect(
                x: (view.bounds.width - tapeWidth) * 0.5,
                y: -tapeHeight * 0.48,
                width: tapeWidth,
                height: tapeHeight
            )
            if let tapeImg = UIImage(named: "tape_sage_grid") {
                let tapeView = UIImageView(image: tapeImg)
                tapeView.frame = tapeFrame
                tapeView.contentMode = .scaleAspectFill
                tapeView.clipsToBounds = true
                tapeView.alpha = 0.88
                tapeView.transform = CGAffineTransform(rotationAngle: -0.05)
                view.addSubview(tapeView)
            } else {
                let tapeView = UIView(frame: tapeFrame)
                tapeView.backgroundColor = (UIColor(named: "waxSage") ?? .systemGreen).withAlphaComponent(0.62)
                tapeView.layer.cornerRadius = 2
                tapeView.transform = CGAffineTransform(rotationAngle: -0.05)
                view.addSubview(tapeView)
            }
        } else if item.type == "sticky_note" {
            let note = UIView(frame: view.bounds)
            note.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            note.backgroundColor = UIColor(named: "butterSoft")
            note.layer.cornerRadius = 8
            note.layer.borderWidth = 0.8
            note.layer.borderColor = (UIColor(named: "stitchLine") ?? .systemGray4).withAlphaComponent(0.55).cgColor
            view.addSubview(note)

            let label = UILabel(frame: note.bounds.insetBy(dx: 10, dy: 10))
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            label.text = item.caption
            label.numberOfLines = 0
            label.font = UIFont(name: PeelTypography.patrickHandName, size: 15) ?? .preferredFont(forTextStyle: .footnote)
            label.textColor = UIColor(named: "inkPrimary")
            note.addSubview(label)
        } else if item.type == "washi_tape", image == nil {
            let tape = UIView(frame: view.bounds)
            tape.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            tape.backgroundColor = (UIColor(named: "waxSage") ?? .systemGreen).withAlphaComponent(0.68)
            tape.layer.cornerRadius = 3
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
            label.textColor = UIColor(named: "inkPrimary")
            label.backgroundColor = UIColor(named: "sageSoft")
            label.layer.cornerRadius = 12
            label.clipsToBounds = true
            view.addSubview(label)
        }

        if item.type == "sticker" || item.type == "polaroid_photo" || item.type == "sticky_note" {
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
            applyLiftedShadow(to: view)
            guard !skipMotion else { return }
            UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
                view.transform = baseTransform.scaledBy(x: 1.05, y: 1.05)
            }
        } else {
            PeelHaptics.soft(intensity: 0.65, quietMode: quietMode)
            onPieceDropped?()
            if skipMotion {
                view.transform = baseTransform
                applyRestingShadow(to: view)
            } else {
                UIView.animate(
                    withDuration: 0.34,
                    delay: 0,
                    usingSpringWithDamping: 0.62,
                    initialSpringVelocity: 0.6,
                    options: [.allowUserInteraction]
                ) {
                    view.transform = baseTransform
                    self.applyRestingShadow(to: view)
                }
            }
        }
    }

    private func placePieces() {
        guard bounds.width > 0 else { return }
        for item in canvas.items.sorted(by: { $0.zIndex < $1.zIndex }) {
            guard let view = pieces[item.id] else { continue }
            host.bringSubviewToFront(view)
            let width = item.widthRatio * bounds.width
            let height = item.type == "polaroid_photo" ? width * 1.18 : (item.type == "washi_tape" ? width * 0.28 : width)
            view.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            view.center = CGPoint(x: item.x * bounds.width, y: item.y * bounds.height)
            view.transform = CGAffineTransform(rotationAngle: item.rotationDeg * .pi / 180)
            decorate(view, item: item)
        }
    }

    @objc private func pan(_ gesture: UIPanGestureRecognizer) {
        guard let view = gesture.view, bounds.width > 0, var item = item(for: view) else { return }
        if gesture.state == .began {
            onBeforeCanvasMutation?()
            host.bringSubviewToFront(view)
            setPieceLifted(true, view: view, item: item)
        }
        gestureActive = gesture.state != .ended && gesture.state != .cancelled
        let translation = gesture.translation(in: self)
        view.center = CGPoint(x: view.center.x + translation.x, y: view.center.y + translation.y)
        gesture.setTranslation(.zero, in: self)
        if gesture.state == .ended || gesture.state == .cancelled {
            item.x = min(1, max(0, view.center.x / bounds.width))
            item.y = min(1, max(0, view.center.y / bounds.height))
            replace(item)
            gestureActive = false
            setPieceLifted(false, view: view, item: item)
            onChange?()
        }
    }

    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        guard let view = gesture.view, bounds.width > 0, var item = item(for: view) else { return }
        if gesture.state == .began {
            onBeforeCanvasMutation?()
            applyLiftedShadow(to: view)
        }
        gestureActive = true
        let next = view.bounds.width * gesture.scale
        let ratio = min(0.8, max(0.12, next / bounds.width))
        item.widthRatio = ratio
        gesture.scale = 1
        if gesture.state == .ended || gesture.state == .cancelled {
            replace(item)
            gestureActive = false
            setPieceLifted(false, view: view, item: item)
            onChange?()
        } else {
            let scale = ratio * bounds.width / max(view.bounds.width, 1)
            view.bounds.size = CGSize(width: ratio * bounds.width, height: view.bounds.height * scale)
            update(item)
        }
    }

    @objc private func rotate(_ gesture: UIRotationGestureRecognizer) {
        guard let view = gesture.view, var item = item(for: view) else { return }
        if gesture.state == .began {
            onBeforeCanvasMutation?()
            applyLiftedShadow(to: view)
        }
        gestureActive = true
        var degrees = item.rotationDeg + gesture.rotation * 180 / .pi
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
            replace(item)
            gestureActive = false
            setPieceLifted(false, view: view, item: item)
            onChange?()
        } else {
            update(item)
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

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    @objc private func keyboard(_ note: Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let local = convert(frame, from: nil)
        let overlap = max(0, bounds.maxY - local.minY)
        textView.contentInset.bottom = overlap + 12
        textView.verticalScrollIndicatorInsets.bottom = overlap
    }

    static func font(face: JournalTypeface, size: Double) -> UIFont {
        if face == .rounded {
            return UIFont.systemFont(ofSize: size, weight: .regular).rounded()
        }
        if let name = face.uiFontName, let font = UIFont(name: name, size: size) {
            return font
        }
        return UIFont.systemFont(ofSize: size)
    }
}

private extension UIFont {
    func rounded() -> UIFont {
        guard let descriptor = fontDescriptor.withDesign(.rounded) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}

final class PassThroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
