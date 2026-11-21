import PenguinCore
import SwiftUI

struct FishLedgerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private var rows: [FishLedgerRecord] {
        let _ = app.commerce.snapshot
        return app.commerce.ledger()
    }

    var body: some View {
        NavigationStack {
            Group {
                if rows.isEmpty {
                    EmptyStage(asset: .badgeFishCoin, title: app.text("ledger.title"), bodyText: app.text("ledger.empty"))
                } else {
                    List(rows, id: \.idempotencyKey) { row in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(label(row.reasonType))
                                    .font(.system(.body, design: .rounded))
                                    .foregroundStyle(Palette.ink)
                                Text(row.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.system(.caption, design: .rounded))
                                    .foregroundStyle(Palette.inkTertiary)
                            }
                            Spacer()
                            Text(signed(row.delta))
                                .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                                .foregroundStyle(row.delta < 0 ? Palette.coral : Palette.ink)
                        }
                        .listRowBackground(Palette.surface)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Palette.canvas)
            .navigationTitle(app.text("ledger.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    FishChip(amount: app.commerce.balance) {}
                }
            }
        }
    }

    private func label(_ reason: String) -> String {
        switch reason {
        case RewardCalculator.journalReason: return app.text("reason.journal")
        case RewardCalculator.streakReason: return app.text("reason.streak")
        case RewardCalculator.welcomeReason: return app.text("reason.welcome")
        case "shop_purchase": return app.text("reason.shop")
        default: return app.text("reason.admin")
        }
    }

    private func signed(_ delta: Int) -> String {
        delta > 0 ? "+\(delta)" : "\(delta)"
    }
}
