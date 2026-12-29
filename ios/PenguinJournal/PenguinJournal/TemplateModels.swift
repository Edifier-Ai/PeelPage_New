import Foundation
import PenguinCore

struct JournalTemplate: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var titleI18n: [String: String]
    var descriptionI18n: [String: String]
    var category: String
    var assetKey: String
    var paperThemeId: String
    var moodStickerId: String
    var promptTextI18n: [String: String]
    var canvas: CanvasDocument
    var isPro: Bool
    var sortOrder: Int

    func title(language: String) -> String {
        Self.localizedValue(in: titleI18n, language: language) ?? id
    }

    func detail(language: String) -> String {
        Self.localizedValue(in: descriptionI18n, language: language) ?? ""
    }

    func promptText(language: String) -> String {
        Self.localizedValue(in: promptTextI18n, language: language) ?? ""
    }

    private static func localizedValue(in map: [String: String], language: String) -> String? {
        let trimmed = language.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let prefix = String(lower.prefix(2))
        for candidate in [trimmed, lower, prefix, "en", "zh"] where !candidate.isEmpty {
            if let value = map[candidate]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return nil
    }
}

extension JournalTemplate {
    static let bundledPresets: [JournalTemplate] = [
        JournalTemplate(
            id: "tpl_gratitude",
            titleI18n: [
                "en": "Three Good Things",
                "zh": "三件感恩小事",
                "ja": "3つのいいこと",
                "ko": "감사한 세 가지",
                "de": "Drei gute Dinge",
                "fr": "Trois belles choses",
                "es": "Tres cosas buenas"
            ],
            descriptionI18n: [
                "en": "Wind down with three small moments worth keeping.",
                "zh": "记下今天让你开心或想感谢的三件小事。",
                "ja": "今日あった小さな幸せを3つ記録。",
                "ko": "오늘 있었던 작은 행복 3가지를 기록해요.",
                "de": "Halte drei kleine schöne Momente fest.",
                "fr": "Note trois petits bonheurs du jour.",
                "es": "Anota tres pequeños momentos lindos de hoy."
            ],
            category: "gratitude",
            assetKey: "stk_mood_happy",
            paperThemeId: PaperPolicy.freeThemeID,
            moodStickerId: "stk_mood_happy",
            promptTextI18n: [
                "en": "1. Something that made me smile:\n\n2. Someone or something I appreciate:\n\n3. A tiny win today:\n",
                "zh": "1. 今天让我微笑的事：\n\n2. 想要感谢的人或物：\n\n3. 今天的一个小成就：\n",
                "ja": "1. 思わず笑顔になったこと：\n\n2. 感謝したい人やこと：\n\n3. 今日の小さな達成：\n",
                "ko": "1. 오늘 미소 짓게 한 일:\n\n2. 고마웠던 사람이나 순간:\n\n3. 오늘의 작은 성취:\n",
                "de": "1. Was mich heute zum Lächeln brachte:\n\n2. Wofür ich dankbar bin:\n\n3. Ein kleiner Erfolg heute:\n",
                "fr": "1. Ce qui m'a fait sourire :\n\n2. Ce que j'apprécie aujourd'hui :\n\n3. Une petite victoire du jour :\n",
                "es": "1. Algo que me hizo sonreír:\n\n2. Algo que agradezco hoy:\n\n3. Un pequeño logro de hoy:\n"
            ],
            canvas: CanvasDocument(items: [
                CanvasItem(id: "tpl_g_1", type: "sticker", stickerId: "stk_deco_gold_star", x: 0.82, y: 0.22, widthRatio: 0.22, rotationDeg: -8, zIndex: 1),
                CanvasItem(id: "tpl_g_2", type: "sticky_note", caption: "Keep the warmth", x: 0.72, y: 0.72, widthRatio: 0.34, rotationDeg: 4, zIndex: 2)
            ]),
            isPro: false,
            sortOrder: 1
        ),
        JournalTemplate(
            id: "tpl_reflection",
            titleI18n: [
                "en": "Evening Reflection",
                "zh": "今日复盘",
                "ja": "今日のふりかえり",
                "ko": "오늘의 회고",
                "de": "Abendrückblick",
                "fr": "Bilan du soir",
                "es": "Reflexión del día"
            ],
            descriptionI18n: [
                "en": "Clear your mind before bed with a gentle check-in.",
                "zh": "睡前花两分钟，把今天的想法理一理。",
                "ja": "寝る前に今日の気持ちをやさしく整理。",
                "ko": "잠들기 전 오늘 마음을 차분히 정리해요.",
                "de": "Ordne deine Gedanken sanft vor dem Schlaf.",
                "fr": "Fais le point tout en douceur avant de dormir.",
                "es": "Ordena tu mente suavemente antes de dormir."
            ],
            category: "daily",
            assetKey: "stk_mood_writing",
            paperThemeId: PaperPolicy.freeThemeID,
            moodStickerId: "stk_mood_calm",
            promptTextI18n: [
                "en": "• Energy level (1–5):\n• Highlight of the day:\n• What I can let go of tonight:\n",
                "zh": "• 今天的状态（1–5）：\n• 今天最开心的一刻：\n• 今晚可以放下的事：\n",
                "ja": "• 今日のエネルギー（1〜5）：\n• 今日いちばんの場面：\n• 今夜手放していいこと：\n",
                "ko": "• 오늘의 에너지 (1-5):\n• 오늘의 하이라이트:\n• 오늘 밤 내려놓을 생각:\n",
                "de": "• Energielevel (1–5):\n• Highlight des Tages:\n• Was ich heute loslassen kann:\n",
                "fr": "• Niveau d'énergie (1–5) :\n• Moment fort du jour :\n• Ce que je peux lâcher ce soir :\n",
                "es": "• Nivel de energía (1–5):\n• Lo mejor del día:\n• Lo que puedo soltar esta noche:\n"
            ],
            canvas: CanvasDocument(items: [
                CanvasItem(id: "tpl_r_1", type: "sticker", stickerId: "stk_mood_writing", x: 0.80, y: 0.24, widthRatio: 0.24, rotationDeg: 5, zIndex: 1)
            ]),
            isPro: false,
            sortOrder: 2
        ),
        JournalTemplate(
            id: "tpl_weekend",
            titleI18n: [
                "en": "Weekend Ticket Stub",
                "zh": "周末电影票根",
                "ja": "週末の半券メモ",
                "ko": "주말 티켓 스크랩",
                "de": "Wochenend-Ticket",
                "fr": "Souvenir du week-end",
                "es": "Recuerdo del finde"
            ],
            descriptionI18n: [
                "en": "Save a movie, concert, or outing memory with washi tape.",
                "zh": "记录看过的电影、展览或周末出游。",
                "ja": "映画やお出かけの思い出をテープで飾ろう。",
                "ko": "영화나 나들이 추억을 테이프로 꾸며봐요.",
                "de": "Sammle Kino- oder Ausflugserinnerungen.",
                "fr": "Garde un souvenir de film ou de sortie.",
                "es": "Guarda un recuerdo de cine o paseo."
            ],
            category: "weekend",
            assetKey: "stk_mood_pancake",
            paperThemeId: PaperPolicy.freeThemeID,
            moodStickerId: "stk_mood_pancake",
            promptTextI18n: [
                "en": "Title / Place:\nWith:\nFavorite scene or quote:\n",
                "zh": "片名 / 地点：\n同行的人：\n最喜欢的片段或台词：\n",
                "ja": "作品・場所：\n一緒だった人：\nお気に入りのシーン：\n",
                "ko": "제목 / 장소:\n함께한 사람:\n기억에 남는 장면:\n",
                "de": "Titel / Ort:\nMit wem:\nLieblingsszene:\n",
                "fr": "Titre / Lieu :\nAvec :\nScène préférée :\n",
                "es": "Título / Lugar:\nCon:\nEscena favorita:\n"
            ],
            canvas: CanvasDocument(items: [
                CanvasItem(id: "tpl_w_1", type: "sticker", stickerId: "stk_deco_coral_heart", x: 0.22, y: 0.18, widthRatio: 0.20, rotationDeg: -6, zIndex: 1),
                CanvasItem(id: "tpl_w_2", type: "sticker", stickerId: "stk_mood_pancake", x: 0.80, y: 0.68, widthRatio: 0.24, rotationDeg: 6, zIndex: 2)
            ]),
            isPro: false,
            sortOrder: 3
        ),
        JournalTemplate(
            id: "tpl_cafe",
            titleI18n: [
                "en": "Cafe Hopping",
                "zh": "咖啡馆探店",
                "ja": "カフェめぐり",
                "ko": "카페 탐방",
                "de": "Café-Notiz",
                "fr": "Pause café",
                "es": "Tarde de café"
            ],
            descriptionI18n: [
                "en": "Log your drink, pastry, and the playlist in the air.",
                "zh": "记下点单、甜点味道和窗边阳光。",
                "ja": "頼んだドリンクやお店の雰囲気をメモ。",
                "ko": "주문한 음료와 카페 분위기를 남겨요.",
                "de": "Notiere dein Getränk und die Stimmung.",
                "fr": "Note ta boisson et l'ambiance du lieu.",
                "es": "Anota tu bebida y el ambiente del lugar."
            ],
            category: "cafe",
            assetKey: "stk_mood_coffee",
            paperThemeId: PaperTheme.grid.rawValue,
            moodStickerId: "stk_mood_coffee",
            promptTextI18n: [
                "en": "Cafe:\nOrder:\nVibe & Notes:\n",
                "zh": "店名：\n今日点单：\n氛围与随笔：\n",
                "ja": "お店：\nオーダー：\n雰囲気メモ：\n",
                "ko": "카페 이름:\n주문 메뉴:\n분위기 메모:\n",
                "de": "Café:\nBestellung:\nStimmung:\n",
                "fr": "Café :\nCommande :\nAmbiance :\n",
                "es": "Café:\nPedido:\nAmbiente:\n"
            ],
            canvas: CanvasDocument(items: [
                CanvasItem(id: "tpl_c_1", type: "sticker", stickerId: "stk_mood_coffee", x: 0.78, y: 0.26, widthRatio: 0.26, rotationDeg: -5, zIndex: 1)
            ]),
            isPro: true,
            sortOrder: 4
        ),
        JournalTemplate(
            id: "tpl_reset",
            titleI18n: [
                "en": "Gentle Reset",
                "zh": "情绪急救",
                "ja": "こころの休憩",
                "ko": "마음 다독이기",
                "de": "Sanfter Reset",
                "fr": "Pause douceur",
                "es": "Pausa suave"
            ],
            descriptionI18n: [
                "en": "For heavy days: breathe, name the feeling, and be kind.",
                "zh": "有点累的时候：深呼吸，把现在的感受写下来。",
                "ja": "疲れた日に。深呼吸して今の気持ちをそのまま。",
                "ko": "지친 날을 위한 호흡과 마음 돌봄 메모.",
                "de": "Für schwere Tage: atmen und freundlich bleiben.",
                "fr": "Pour les jours lourds : respire et reste doux.",
                "es": "Para días pesados: respira y sé amable contigo."
            ],
            category: "mood",
            assetKey: "stk_mood_rainy",
            paperThemeId: "paper_oat_ruled",
            moodStickerId: "stk_mood_rainy",
            promptTextI18n: [
                "en": "Right now I feel:\n\nOne kind thing I can do for myself in the next hour:\n",
                "zh": "现在我的感受是：\n\n接下来一小时，想为自己做一件什么小事：\n",
                "ja": "いまの気持ち：\n\nこれから1時間、自分にできるやさしいこと：\n",
                "ko": "지금 내 기분:\n\n앞으로 한 시간 동안 나를 위해 할 작은 일:\n",
                "de": "Gerade fühle ich mich:\n\nEine freundliche Sache für mich jetzt:\n",
                "fr": "En ce moment je ressens :\n\nUne petite douceur que je peux m'offrir :\n",
                "es": "Ahora mismo siento:\n\nAlgo amable que puedo hacer por mí:\n"
            ],
            canvas: CanvasDocument(items: [
                CanvasItem(id: "tpl_rs_1", type: "sticker", stickerId: "stk_mood_rainy", x: 0.80, y: 0.25, widthRatio: 0.24, rotationDeg: 4, zIndex: 1)
            ]),
            isPro: false,
            sortOrder: 5
        )
    ]
}
