import PenguinCore
import SwiftUI

struct TemplatePickerSheet: View {
    @Environment(AppModel.self) private var app
    @Binding var isPresented: Bool
    @Binding var showPaywall: Bool
    let onApply: (JournalTemplate) -> Void

    @State private var service = TemplateService.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(service.templates) { template in
                        let locked = template.isPro && !app.commerce.isPro
                        Button {
                            guard !locked else {
                                showPaywall = true
                                return
                            }
                            onApply(template)
                            isPresented = false
                        } label: {
                            HStack(spacing: 14) {
                                StickerArtwork(
                                    name: template.assetKey,
                                    label: template.title(language: app.languageCode),
                                    tint: Color("glacierSoft")
                                )
                                .frame(width: 56, height: 56)

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(template.title(language: app.languageCode))
                                            .font(.system(.headline, design: .rounded))
                                            .foregroundStyle(Palette.ink)
                                        if locked {
                                            Text("Pro")
                                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                                .foregroundStyle(Palette.lavender)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color("lavenderSoft"))
                                                .clipShape(Capsule())
                                        }
                                    }
                                    Text(template.detail(language: app.languageCode))
                                        .font(.system(.subheadline, design: .rounded))
                                        .foregroundStyle(Palette.inkSecondary)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Palette.inkTertiary)
                            }
                            .padding(14)
                            .background(Palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(Palette.line, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .navigationTitle(app.text("editor.templates"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { isPresented = false }
                }
            }
            .task {
                await service.refreshRemote(accessToken: app.commerce.profile.accessToken)
            }
        }
        .presentationDetents([.medium, .large])
    }
}
