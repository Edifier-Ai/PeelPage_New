import Foundation
import PenguinCore
import SwiftData
import UIKit

#if DEBUG
enum DemoSeeder {
    static var isDemoLaunch: Bool {
        let args = CommandLine.arguments
        guard let idx = args.firstIndex(of: "-peelDemo") else { return false }
        if idx + 1 < args.count {
            let next = args[idx + 1]
            if !next.hasPrefix("-") {
                return (next as NSString).boolValue
            }
        }
        return true
    }

    static var launchRouteURL: URL? {
        let args = CommandLine.arguments
        guard let idx = args.firstIndex(of: "-peelRoute"), idx + 1 < args.count else { return nil }
        return URL(string: args[idx + 1])
    }

    @MainActor
    static func seedIfNeeded(app: AppModel) {
        guard isDemoLaunch else { return }
        app.isLocked = false

        // Seed balanced fish pouch + matching ledger history so FishLedgerView sums cleanly to 520!
        let existingLedgerCount = (try? app.commerce.context.fetchCount(FetchDescriptor<FishLedgerRecord>())) ?? 0
        if app.commerce.balance < 500 || existingLedgerCount <= 1 {
            if let oldRows = try? app.commerce.context.fetch(FetchDescriptor<FishLedgerRecord>()) {
                for r in oldRows { app.commerce.context.delete(r) }
            }
            let now = Date()
            let grants: [(Int, String, String, String, TimeInterval)] = [
                (50, "welcome_gift", "demo:welcome", "onboarding", -28 * 86_400),
                (170, RewardCalculator.journalReason, "demo:journals:w1", "november_pages", -14 * 86_400),
                (200, RewardCalculator.streakReason, "demo:streak:14", "streak_milestone", -7 * 86_400),
                (100, RewardCalculator.journalReason, "demo:journals:recent", "today_page", -3600)
            ]
            var running = 0
            for (delta, reason, key, ref, offset) in grants {
                running += delta
                let g = FishGrant(delta: delta, reasonType: reason, idempotencyKey: key, refID: ref)
                let row = FishLedgerRecord(grant: g, balanceAfter: running, remoteSynced: true)
                row.createdAt = now.addingTimeInterval(offset)
                app.commerce.context.insert(row)
            }
            app.commerce.profile.fishBalance = running
            try? app.commerce.context.save()
        }

        // Adopt Pip with his signature cozy sage knitted scarf & 2 collected Antarctica postcards!
        if app.penguin.state.name.isEmpty || app.penguin.state.adoptedAt == nil {
            app.penguin.state.name = "Pip"
            app.penguin.state.adoptedAt = Date().addingTimeInterval(-30 * 86_400)
            app.penguin.state.affectionXP = 140
            app.penguin.state.hunger = 88
            app.penguin.state.hungerUpdatedAt = Date()
        }
        if app.penguin.state.outfit[PenguinOutfitSlot.neck.rawValue] == nil {
            app.penguin.state.outfit[PenguinOutfitSlot.neck.rawValue] = "outfit_neck_sage"
        }
        if app.penguin.state.postcards.isEmpty {
            app.penguin.state.postcards = ["glacier_post", "penguin_springs"]
        }
        app.penguin.ensureStarterScarfOwned()
        app.penguin.save()

        let context = app.journalContainer.mainContext
        let existingCount = (try? context.fetchCount(FetchDescriptor<JournalEntry>())) ?? 0
        guard existingCount < 5 else { return }

        let lang = app.languageCode

        // Create two cozy notebooks so folder filtering & Reading Mode feel genuine
        let dailyFolder = JournalFolder(name: lang == "zh" ? "日常暖心随笔" : (lang == "ja" ? "まいにちの手帳" : "Cozy Daily Notes"), sortOrder: 0)
        dailyFolder.colorToken = "sage"
        dailyFolder.stickerAssetKey = "stk_folder_default"
        context.insert(dailyFolder)

        let cafeFolder = JournalFolder(name: lang == "zh" ? "探店与雪夜记录" : (lang == "ja" ? "カフェと雪の記録" : "Cafe & Snowy Walks"), sortOrder: 1)
        cafeFolder.colorToken = "lavender"
        cafeFolder.stickerAssetKey = "stk_mood_coffee"
        context.insert(cafeFolder)

        struct SeedPageTemplate {
            let zhTitle: String
            let enTitle: String
            let zhBody: String
            let enBody: String
            let mood: String
            let photoAsset: String?
            let stickerKeys: [String]
            let washiKey: String?
            let zhTags: [String]
            let enTags: [String]
            let activities: [String]
        }

        let pages: [SeedPageTemplate] = [
            SeedPageTemplate(
                zhTitle: "窗边飘雪的早晨热可可",
                enTitle: "Morning cocoa by the snowy window",
                zhBody: "泡了一杯拉花燕麦热可可坐在窗台边，看着今年第一场细雪慢悠悠地落在木窗框上。Pip 围着鼠尾草绿围巾在脚边打盹，整个屋子都暖融融的。\n• 喝一杯热呼呼的可可\n• 看窗外初雪慢慢落下\n• 写下三件今天值得感恩的小事",
                enBody: "Made a warm oat milk cocoa and took ten slow minutes to watch the first snow settle on the wooden sill. Pip is napping on the sage rug.",
                mood: "stk_mood_happy",
                photoAsset: "photo_demo_cocoa",
                stickerKeys: ["stk_deco_gold_star", "stk_winter_cocoa_mug"],
                washiKey: "tape_sage_grid",
                zhTags: ["冬日热可可", "小确幸"],
                enTags: ["cocoa", "cozy"],
                activities: ["coffee", "rest"]
            ),
            SeedPageTemplate(
                zhTitle: "路灯下的雪地小脚印",
                enTitle: "Lantern glow & footprints in fresh snow",
                zhBody: "傍晚戴上毛线手套出门散步，橘黄色的路灯把新雪照得像撒了糖霜。回头看见一串深浅不一的脚印，心情一下子变得特别安静。",
                enBody: "Evening walk under warm golden streetlamps. Fresh snow crunched softly underfoot and left a trail of tiny footprints behind us.",
                mood: "stk_mood_cozy",
                photoAsset: "photo_demo_snow_walk",
                stickerKeys: ["stk_winter_mittens", "stk_winter_snowflake"],
                washiKey: "tape_lavender",
                zhTags: ["雪夜散步", "治愈时刻"],
                enTags: ["walk", "snow"],
                activities: ["walk"]
            ),
            SeedPageTemplate(
                zhTitle: "转角木桌上的牛角包与速写本",
                enTitle: "Croissant & sketchbook at the corner table",
                zhBody: "午后阳光斜斜地洒在橡木圆桌上，点了一只刚出炉的酥皮牛角包，用钢笔在空白页画了一只戴围巾的小企鹅。",
                enBody: "Afternoon sunbeams on the oak cafe table. Ordered a flaky butter croissant and sketched a tiny scarfed penguin with my fountain pen.",
                mood: "stk_mood_coffee",
                photoAsset: "photo_demo_cafe_book",
                stickerKeys: ["stk_life_croissant", "stk_deco_coral_heart"],
                washiKey: "tape_sage_grid",
                zhTags: ["咖啡馆探店", "手账时光"],
                enTags: ["cafe", "sketch"],
                activities: ["coffee", "reading"]
            ),
            SeedPageTemplate(
                zhTitle: "雨夜蘑菇灯下的安静一页",
                enTitle: "Quiet rainy evening by the mushroom lamp",
                zhBody: "窗玻璃上挂满了细密的小雨珠，只开了桌角那盏暖黄色的蘑菇小台灯。给小蕨盆栽浇了水，把今天所有的疲惫都轻轻放下。",
                enBody: "Raindrops glistening on the windowpane while the mushroom lamp casts a soft amber pool across the desk. Letting today slow down.",
                mood: "stk_mood_rainy",
                photoAsset: "photo_demo_rainy_window",
                stickerKeys: ["stk_life_glasses", "stk_mood_star"],
                washiKey: "tape_lavender",
                zhTags: ["雨夜听雨", "睡前复盘"],
                enTags: ["rainy", "evening"],
                activities: ["reading", "music"]
            ),
            SeedPageTemplate(
                zhTitle: "睡前读完的一章童话",
                enTitle: "Finished a chapter before bed",
                zhBody: "钻进暖和的绒毯里读完了最后一章，给明天留了一张小小的便利贴提醒自己早起晒太阳。",
                enBody: "Tucked into a warm blanket and finished my book chapter with herbal tea.",
                mood: "stk_mood_calm",
                photoAsset: nil,
                stickerKeys: ["stk_life_notebook", "stk_deco_gold_star"],
                washiKey: nil,
                zhTags: ["睡前阅读"],
                enTags: ["reading"],
                activities: ["reading", "rest"]
            ),
            SeedPageTemplate(
                zhTitle: "收获满满的南极明信片",
                enTitle: "A postcard from Penguin Hot Springs",
                zhBody: "今天 Pip 从企鹅温泉带回了一张冒着热气的手绘邮票明信片！把它贴在了手账本最显眼的一页。",
                enBody: "Pip returned from Penguin Hot Springs carrying a freshly stamped watercolor postcard!",
                mood: "stk_mood_star",
                photoAsset: nil,
                stickerKeys: ["stk_postcard_penguin_springs", "stk_deco_compass"],
                washiKey: "tape_sage_grid",
                zhTags: ["南极明信片", "小确幸"],
                enTags: ["postcard", "adventure"],
                activities: ["friends"]
            )
        ]

        // Pre-encode bundled demo Polaroid JPEG data once for fast seeding
        var photoDataCache: [String: (orig: Data, thumb: Data)] = [:]
        for pName in ["photo_demo_cocoa", "photo_demo_snow_walk", "photo_demo_cafe_book", "photo_demo_rainy_window"] {
            if let img = UIImage(named: pName),
               let orig = img.jpegData(compressionQuality: 0.86),
               let thumb = img.preparingThumbnail(of: CGSize(width: 240, height: 240))?.jpegData(compressionQuality: 0.80) {
                photoDataCache[pName] = (orig, thumb)
            }
        }

        let todayKey = DateKeys.day(Date(), timeZone: .current)
        let currentMonth = DateKeys.month(fromDayKey: todayKey)

        for offset in 0..<30 {
            guard let dayKey = DateKeys.addingDays(todayKey, -offset) else { continue }
            let tpl = pages[offset % pages.count]
            let entry = JournalEntry(entryDateKey: dayKey)
            let isZH = (lang == "zh")
            entry.title = isZH ? tpl.zhTitle : tpl.enTitle
            entry.plainTextPreview = isZH ? tpl.zhBody : tpl.enBody
            let attr = NSAttributedString(
                string: entry.plainTextPreview,
                attributes: [.font: UIFont.systemFont(ofSize: 16, weight: .regular)]
            )
            entry.bodyRichData = try? attr.data(
                from: NSRange(location: 0, length: attr.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
            )
            entry.moodStickerId = tpl.mood
            entry.tags = isZH ? tpl.zhTags : tpl.enTags
            entry.activities = tpl.activities
            entry.folder = (offset % 3 == 2) ? cafeFolder : dailyFolder
            entry.isDraft = false
            entry.rewardClaimed = true
            let date = Date().addingTimeInterval(Double(-offset) * 86_400)
            entry.createdAt = date
            entry.updatedAt = date
            context.insert(entry)

            // Attach real Polaroid illustrations & rich collages on recent entries (first 8 days + periodic highlights)
            var canvasItems: [CanvasItem] = []
            var zCounter = 1
            if offset < 8 || offset % 5 == 0,
               let photoKey = tpl.photoAsset,
               let bytes = photoDataCache[photoKey] {
                let attachment = JournalMediaAttachment(mediaType: "photo")
                attachment.originalData = bytes.orig
                attachment.thumbnailData = bytes.thumb
                attachment.aspectRatio = 1.0
                attachment.createdAt = date
                attachment.entry = entry
                context.insert(attachment)

                canvasItems.append(CanvasItem(
                    id: "pol_\(offset)",
                    type: "polaroid_photo",
                    attachmentId: attachment.id.uuidString,
                    frameStyleId: "frame_cream_tape",
                    caption: "",
                    x: 0.31,
                    y: 0.58,
                    widthRatio: 0.46,
                    rotationDeg: -4.0,
                    zIndex: zCounter
                ))
                zCounter += 1
            }

            for (sIdx, sKey) in tpl.stickerKeys.enumerated() {
                canvasItems.append(CanvasItem(
                    id: "stk_\(offset)_\(sIdx)",
                    type: "sticker",
                    stickerId: sKey,
                    x: sIdx == 0 ? 0.68 : 0.78,
                    y: sIdx == 0 ? 0.48 : 0.67,
                    widthRatio: 0.19,
                    rotationDeg: sIdx == 0 ? 7.0 : -8.0,
                    zIndex: zCounter
                ))
                zCounter += 1
            }

            if !canvasItems.isEmpty {
                entry.canvasLayoutJSON = CanvasItem.encodeJSON(CanvasDocument(items: canvasItems))
            }

            if DateKeys.month(fromDayKey: dayKey) == currentMonth {
                let jar = StickerJarRecord(monthKey: currentMonth, entryId: entry.id, stickerId: tpl.mood)
                jar.normalizedX = 0.25 + Double((offset * 17) % 50) / 100.0
                jar.normalizedY = 0.35 + Double((offset * 23) % 45) / 100.0
                jar.rotationRadians = Double((offset % 7) - 3) * 0.12
                context.insert(jar)
            }
        }
        try? context.save()
    }
}
#endif
