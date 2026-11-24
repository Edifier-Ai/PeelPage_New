import PenguinCore
import SwiftUI

struct RoomSceneView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let latestMoodStickerID: String?
    let reacting: Bool
    let onPet: () -> Void

    private var atmosphere: WorldAtmosphere {
        WorldAtmosphere.current(date: Date(), latestMoodStickerID: latestMoodStickerID)
    }

    private var layout: PenguinRoomLayout {
        app.penguin.state.room
    }

    private var animationsEnabled: Bool {
        !reduceMotion && !app.penguin.state.quietMode
    }

    var body: some View {
        ZStack {
            wallBackdrop
            floorLayer
            windowLayer
            furnitureLayer
            weatherOverlay
            penguinCenterpiece
            atmosphereBadge
        }
        .frame(height: 256)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Palette.line, lineWidth: 1)
        )
    }

    private var wallBackdrop: some View {
        let colors: [Color] = {
            switch atmosphere.phase {
            case .dawn:
                return [Color("lavenderSoft"), Color("butterSoft")]
            case .morning, .afternoon:
                return [Color("glacierSoft"), Color("bgSurface")]
            case .evening:
                return [Color("butterSoft"), Color("lavenderSoft")]
            case .night:
                return [Color("accentPolarBlue").opacity(0.32), Color("lavenderSoft").opacity(0.55)]
            }
        }()
        return ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            if let wpID = RoomLayoutHelper.equippedItemID(for: .wallpaper, in: layout),
               let item = app.commerce.items.first(where: { $0.id == wpID }) {
                StickerArtwork(
                    name: item.assetKey,
                    label: item.title(language: app.languageCode),
                    tint: Color("lavenderSoft").opacity(0.4)
                )
                .opacity(0.35)
                .padding(12)
            }
        }
    }

    private var floorLayer: some View {
        VStack {
            Spacer()
            ZStack {
                Rectangle()
                    .fill(layout.floor == "decor_floor_oak" ? Color("paperKraft") : Color("sageSoft").opacity(0.75))
                    .frame(height: 68)
                if let floorID = RoomLayoutHelper.equippedItemID(for: .floor, in: layout),
                   let item = app.commerce.items.first(where: { $0.id == floorID }) {
                    HStack {
                        Spacer()
                        StickerArtwork(
                            name: item.assetKey,
                            label: item.title(language: app.languageCode),
                            tint: Color("paperKraft")
                        )
                        .frame(width: 44, height: 44)
                        .opacity(0.65)
                        .padding(.trailing, 14)
                    }
                }
            }
        }
    }

    private var windowLayer: some View {
        let isPorthole = layout.window == "decor_window_porthole"
        return VStack {
            HStack {
                ZStack {
                    if isPorthole {
                        Circle()
                            .fill(skyGradient)
                            .frame(width: 68, height: 68)
                            .overlay(Circle().strokeBorder(Palette.line, lineWidth: 4))
                    } else {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(skyGradient)
                            .frame(width: 72, height: 78)
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(Palette.stickerWhite, lineWidth: 3)
                            )
                    }
                    if atmosphere.weather == .snow {
                        Image(systemName: "snowflake")
                            .font(.caption)
                            .foregroundStyle(Palette.stickerWhite)
                    } else if atmosphere.phase == .night || atmosphere.weather == .aurora {
                        Image(systemName: "moon.stars.fill")
                            .font(.caption)
                            .foregroundStyle(Palette.fish)
                    } else {
                        Image(systemName: "sun.max.fill")
                            .font(.caption)
                            .foregroundStyle(Palette.fish)
                    }
                }
                .padding(.leading, 18)
                .padding(.top, 16)
                Spacer()
            }
            Spacer()
        }
    }

    private var skyGradient: LinearGradient {
        switch atmosphere.phase {
        case .dawn:
            return LinearGradient(colors: [Color("lavenderSoft"), Color("butterSoft")], startPoint: .top, endPoint: .bottom)
        case .morning, .afternoon:
            return LinearGradient(colors: [Color("accentPolarBlue").opacity(0.55), Color("glacierSoft")], startPoint: .top, endPoint: .bottom)
        case .evening:
            return LinearGradient(colors: [Color("accentCoralSoft").opacity(0.6), Color("lavenderSoft")], startPoint: .top, endPoint: .bottom)
        case .night:
            return LinearGradient(colors: [Color("inkPrimary").opacity(0.85), Color("accentLavender").opacity(0.55)], startPoint: .top, endPoint: .bottom)
        }
    }

    private var furnitureLayer: some View {
        ZStack {
            if let rugID = RoomLayoutHelper.equippedItemID(for: .rug, in: layout),
               let item = app.commerce.items.first(where: { $0.id == rugID }) {
                StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Color("butterSoft"))
                    .frame(width: 140, height: 34)
                    .offset(y: 78)
            } else {
                Capsule()
                    .fill(Color("sageSoft"))
                    .frame(width: 150, height: 24)
                    .offset(y: 74)
            }

            if let deskID = RoomLayoutHelper.equippedItemID(for: .desk, in: layout),
               let item = app.commerce.items.first(where: { $0.id == deskID }) {
                StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Color("paperKraft"))
                    .frame(width: 64, height: 64)
                    .offset(x: -102, y: 42)
            }

            if let lampID = RoomLayoutHelper.equippedItemID(for: .lamp, in: layout),
               let item = app.commerce.items.first(where: { $0.id == lampID }) {
                ZStack {
                    if atmosphere.phase == .evening || atmosphere.phase == .night {
                        Circle()
                            .fill(Color("butterSoft").opacity(0.65))
                            .frame(width: 68, height: 68)
                    }
                    StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Color("butterSoft"))
                        .frame(width: 46, height: 46)
                }
                .offset(x: -102, y: 2)
            }

            if let plantID = RoomLayoutHelper.equippedItemID(for: .plant, in: layout),
               let item = app.commerce.items.first(where: { $0.id == plantID }) {
                StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Color("sageSoft"))
                    .frame(width: 52, height: 52)
                    .offset(x: 106, y: 46)
            }

            if let shelfID = RoomLayoutHelper.equippedItemID(for: .shelf, in: layout),
               let item = app.commerce.items.first(where: { $0.id == shelfID }) {
                StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Color("glacierSoft"))
                    .frame(width: 68, height: 52)
                    .offset(x: 96, y: -48)
            }
        }
    }

    @ViewBuilder
    private var weatherOverlay: some View {
        switch atmosphere.weather {
        case .snow:
            HStack(spacing: 28) {
                Image(systemName: "snowflake")
                Image(systemName: "snowflake")
                Image(systemName: "snowflake")
            }
            .font(.caption)
            .foregroundStyle(Palette.stickerWhite.opacity(0.85))
            .offset(y: -86)
            .allowsHitTesting(false)
        case .aurora:
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [Color("accentSage").opacity(0.22), Color("accentLavender").opacity(0.24)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 220, height: 22)
                .blur(radius: 6)
                .offset(y: -95)
                .allowsHitTesting(false)
        case .sparkles:
            HStack(spacing: 42) {
                Image(systemName: "sparkle")
                Image(systemName: "sparkle")
            }
            .font(.caption)
            .foregroundStyle(Palette.fish.opacity(0.8))
            .offset(y: -76)
            .allowsHitTesting(false)
        case .sunbeams, .clear:
            EmptyView()
        }
    }

    private var penguinCenterpiece: some View {
        ZStack {
            if let adventure = app.penguin.state.adventure, !adventure.claimed {
                VStack(spacing: 6) {
                    StickerArtwork(
                        name: "stk_penguin_backpack",
                        label: app.text("world.map.activeTitle"),
                        tint: Color("glacierSoft")
                    )
                    .frame(width: 112, height: 112)
                    .opacity(0.72)
                    Text(app.text("world.map.activeTitle"))
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Palette.surface.opacity(0.92), in: Capsule())
                }
                .offset(y: 12)
            } else {
                Button(action: onPet) {
                    PenguinAvatar(
                        state: app.penguin.state,
                        pose: reacting ? .petted : nil,
                        side: 146
                    )
                    .rotationEffect(.degrees(reacting ? -7 : 0))
                    .scaleEffect(reacting ? 1.06 : 1.0)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.text("penguin.pet"))
                .offset(y: 12)
                .animation(animationsEnabled ? .spring(response: 0.3) : nil, value: reacting)

                if reacting {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(Palette.coral)
                        .offset(x: 68, y: -48)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var atmosphereBadge: some View {
        VStack {
            HStack {
                Spacer()
                HStack(spacing: 5) {
                    Text(app.text("world.cottage.phase." + atmosphere.phase.rawValue))
                    Text("·")
                    Text(app.text("world.cottage.weather." + atmosphere.weather.rawValue))
                }
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Palette.surface.opacity(0.88), in: Capsule())
                .padding(12)
            }
            Spacer()
        }
    }
}
