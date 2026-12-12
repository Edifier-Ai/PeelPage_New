import Foundation
import PenguinCore
import SwiftUI

// MARK: - Long-Strip Canvas Persistence Helpers

extension CanvasDocument {
    static let maxLongStripNormalizedY: Double = 40.0

    func normalizedForLongStrip() -> CanvasDocument {
        var copy = self
        if copy.version == 0 { copy.version = 1 }
        if copy.canvasReferenceWidth <= 0 { copy.canvasReferenceWidth = 390 }
        copy.items = items.map { item in
            var next = item
            next.x = min(1, max(0, item.x))
            next.y = min(Self.maxLongStripNormalizedY, max(0, item.y))
            next.widthRatio = min(1, max(0.08, item.widthRatio))
            if let size = item.fontSize {
                next.fontSize = min(48, max(10, size))
            }
            return next
        }
        return copy
    }

    static func decodeLongStrip(_ raw: String) -> CanvasDocument {
        guard let data = raw.data(using: .utf8),
              let document = try? JSONDecoder().decode(CanvasDocument.self, from: data) else {
            return .empty
        }
        return document.normalizedForLongStrip()
    }

    static func encodeLongStrip(_ document: CanvasDocument) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(document.normalizedForLongStrip()),
              let text = String(data: data, encoding: .utf8) else {
            return "{\"version\":1,\"canvasReferenceWidth\":390,\"items\":[]}"
        }
        return text
    }
}

extension CanvasItem {
    static func longStrip(
        id: String,
        type: String,
        stickerId: String? = nil,
        stickerImageURL: String? = nil,
        attachmentId: String? = nil,
        frameStyleId: String? = nil,
        caption: String? = nil,
        x: Double,
        y: Double,
        widthRatio: Double,
        rotationDeg: Double = 0,
        zIndex: Int = 0,
        isPreviewLocked: Bool? = nil,
        fontID: String? = nil,
        fontSize: Double? = nil,
        textColorToken: String? = nil,
        textAlignment: String? = nil,
        isBold: Bool? = nil,
        isItalic: Bool? = nil
    ) -> CanvasItem {
        var item = CanvasItem(
            id: id,
            type: type,
            stickerId: stickerId,
            stickerImageURL: stickerImageURL,
            attachmentId: attachmentId,
            frameStyleId: frameStyleId,
            caption: caption,
            x: x,
            y: min(1, max(0, y)),
            widthRatio: widthRatio,
            rotationDeg: rotationDeg,
            zIndex: zIndex,
            isPreviewLocked: isPreviewLocked,
            fontID: fontID,
            fontSize: fontSize,
            textColorToken: textColorToken,
            textAlignment: textAlignment,
            isBold: isBold,
            isItalic: isItalic
        )
        item.y = min(CanvasDocument.maxLongStripNormalizedY, max(0, y))
        return item
    }
}

// MARK: - CanvasUndoStack

struct EditorUndoSnapshot: Equatable, Sendable {
    var canvas: CanvasDocument
    var paperThemeId: String
    var moodStickerId: String
}

@MainActor
@Observable
final class CanvasUndoStack {
    private(set) var undoStack: [EditorUndoSnapshot] = []
    private(set) var redoStack: [EditorUndoSnapshot] = []
    private let maxDepth = 40

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func record(previous: EditorUndoSnapshot) {
        if undoStack.last == previous { return }
        undoStack.append(previous)
        if undoStack.count > maxDepth {
            undoStack.removeFirst(undoStack.count - maxDepth)
        }
        redoStack.removeAll()
    }

    func undo(current: EditorUndoSnapshot) -> EditorUndoSnapshot? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    func redo(current: EditorUndoSnapshot) -> EditorUndoSnapshot? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }

    func reset() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}

struct SavedCollageCombo: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var items: [CanvasItem]
    var createdAt: Date
}

@MainActor
@Observable
final class CollageComboStore {
    static let shared = CollageComboStore()

    private(set) var combos: [SavedCollageCombo] = []

    private let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("collage_combos.json")
    }()

    private init() {
        load()
    }

    func saveCombo(name: String, from canvas: CanvasDocument) {
        let reusable = canvas.items.filter { $0.attachmentId == nil && $0.isPreviewLocked != true }
        guard !reusable.isEmpty else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let combo = SavedCollageCombo(
            id: UUID().uuidString,
            name: trimmed.isEmpty ? "Combo \(combos.count + 1)" : trimmed,
            items: reusable,
            createdAt: Date()
        )
        combos.insert(combo, at: 0)
        persist()
    }

    func deleteCombo(id: String) {
        combos.removeAll { $0.id == id }
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([SavedCollageCombo].self, from: data) else {
            return
        }
        combos = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(combos) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

struct EditorCombosSheet: View {
    @Environment(AppModel.self) private var app
    @Binding var isPresented: Bool
    let currentCanvas: CanvasDocument
    let onApplyCombo: (SavedCollageCombo) -> Void

    @State private var store = CollageComboStore.shared
    @State private var comboName = ""
    @State private var showSavePrompt = false

    private var quietMode: Bool { app.penguin.state.quietMode }

    private var hasReusableItems: Bool {
        currentCanvas.items.contains { $0.attachmentId == nil && $0.isPreviewLocked != true }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        StitchedPillButton(
                            app.text("editor.combos.saveCurrent"),
                            role: hasReusableItems ? .sage : .cream,
                            fullWidth: true
                        ) {
                            comboName = ""
                            showSavePrompt = true
                        }
                        .disabled(!hasReusableItems)
                        .opacity(hasReusableItems ? 1.0 : 0.55)

                        VStack(alignment: .leading, spacing: 10) {
                            Text(app.text("editor.combos.saved"))
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.ink)

                            if store.combos.isEmpty {
                                DeckledPaperCard(
                                    fill: Palette.paperCream,
                                    padding: EdgeInsets(top: 18, leading: 16, bottom: 18, trailing: 16),
                                    grainOpacity: 0.04,
                                    seed: 19
                                ) {
                                    Text(app.text("editor.combos.empty"))
                                        .font(PeelTypography.body(size: 14.5))
                                        .foregroundStyle(Palette.inkSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            } else {
                                ForEach(store.combos) { combo in
                                    HStack(spacing: 12) {
                                        Button {
                                            PeelHaptics.selection(quietMode: quietMode)
                                            onApplyCombo(combo)
                                            isPresented = false
                                        } label: {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(combo.name)
                                                        .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                                        .foregroundStyle(Palette.ink)
                                                    Text(app.format("editor.combos.count", combo.items.count))
                                                        .font(PeelTypography.body(size: 12.5))
                                                        .foregroundStyle(Palette.inkSecondary)
                                                }
                                                Spacer()
                                                Image(systemName: "plus.circle.fill")
                                                    .font(.system(size: 20))
                                                    .foregroundStyle(Palette.waxSage)
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        Button(role: .destructive) {
                                            PeelHaptics.soft(quietMode: quietMode)
                                            store.deleteCombo(id: combo.id)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(Palette.coral)
                                                .frame(width: 36, height: 36)
                                                .background(Palette.coral.opacity(0.12), in: Circle())
                                                .frame(minWidth: 44, minHeight: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(app.text("common.delete"))
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1)
                                    )
                                }
                            }
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle(app.text("editor.combos.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { isPresented = false }
                }
            }
            .alert(app.text("editor.combos.nameTitle"), isPresented: $showSavePrompt) {
                TextField(app.text("editor.combos.namePlaceholder"), text: $comboName)
                Button(app.text("common.cancel"), role: .cancel) {}
                Button(app.text("common.save")) {
                    store.saveCombo(name: comboName, from: currentCanvas)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
