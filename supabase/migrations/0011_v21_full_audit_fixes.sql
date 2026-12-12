-- PeelPage 0011: v2.1.0 Full Audit Fixes
-- Covers:
-- 1. v2.1.0 reward_rules (penguin_energized_bonus, ad_fish_topup, penguin_level_gift, penguin_level_gift_double)
--    + 7-locale quest_definitions (journal_save / sticker_place / penguin_care) & achievement_definitions.
-- 2. Full 6-pack / 26-item sticker catalog idempotent upsert matching shared/seed-catalog.json.
-- 3. StoreKit 2 client Pro sync RPC (sync_client_pro_status) + lifetime/admin_grant protection in
--    service_grant_pro and service_apply_revenuecat.
-- 4. Bundle unpacking in purchase_item, idempotent consume_item (item_consumption_log),
--    idempotent pure-item claim_announcement_gift (announcement_gift_claims),
--    recipient row-locking in gift_sticker_pack, monthly mood_jar dedup in claim_reward.
-- 5. assert_service_role() guard in service_analytics_overview() + time-window RLS on announcements & seasonal_events.

-- ============================================================
-- 1. Remote Config: v2.1.0 Reward Rules + 7-Locale Quests & Achievements
-- ============================================================
insert into public.app_remote_config (config_key, config_value, description) values
(
    'reward_rules',
    '{
      "quest": {"amount": 15, "daily_cap": 45},
      "achievement": {"amount": 50, "daily_cap": 500},
      "friend_greeting": {"amount": 5, "daily_cap": 15},
      "adventure_return": {"amount": 20, "daily_cap": 60},
      "adventure_reward": {"amount": 20, "daily_cap": 60},
      "seasonal_event": {"amount": 20, "daily_cap": 100},
      "gacha_refund": {"amount": 15, "daily_cap": 120},
      "mood_jar": {"amount": 50, "daily_cap": 50},
      "return_gift": {"amount": 30, "daily_cap": 30},
      "penguin_energized_bonus": {"amount": 5, "daily_cap": 15},
      "ad_fish_topup": {"amount": 20, "daily_cap": 60},
      "penguin_level_gift": {"amount": 15, "daily_cap": 300},
      "penguin_level_gift_double": {"amount": 30, "daily_cap": 300}
    }'::jsonb,
    'Generic reward amounts and daily caps by reason'
)
on conflict (config_key) do update set
    config_value = excluded.config_value || coalesce(public.app_remote_config.config_value, '{}'::jsonb) || '{
      "penguin_energized_bonus": {"amount": 5, "daily_cap": 15},
      "ad_fish_topup": {"amount": 20, "daily_cap": 60},
      "penguin_level_gift": {"amount": 15, "daily_cap": 300},
      "penguin_level_gift_double": {"amount": 30, "daily_cap": 300}
    }'::jsonb,
    description = excluded.description,
    updated_at = now();

insert into public.app_remote_config (config_key, config_value, description) values
(
    'quest_definitions',
    '[
      {
        "id": "q_write_today",
        "title_i18n": {
          "en": "Write today''s page",
          "ja": "きょうの1ページを書く",
          "ko": "오늘의 한 페이지 쓰기",
          "de": "Heutige Seite schreiben",
          "fr": "Écrire la page du jour",
          "es": "Escribir la página de hoy",
          "zh": "写下今天的一页"
        },
        "description_i18n": {
          "en": "Save a journal entry or quick check-in",
          "ja": "日記またはクイック気分チェックを保存しよう",
          "ko": "일기 또는 빠른 기분 기록을 저장하세요",
          "de": "Speichere einen Eintrag oder Stimmungs-Check-in",
          "fr": "Enregistre une page ou une humeur rapide",
          "es": "Guarda una entrada o registro rápido de ánimo",
          "zh": "保存一篇手账或快速心情打卡"
        },
        "trigger_type": "journal_save",
        "target_count": 1,
        "reward_fish": 15,
        "is_active": true
      },
      {
        "id": "q_place_sticker",
        "title_i18n": {
          "en": "Peel & place a sticker",
          "ja": "ステッカーを1枚貼る",
          "ko": "스티커 한 장 붙이기",
          "de": "Einen Sticker aufkleben",
          "fr": "Coller un autocollant",
          "es": "Colocar una pegatina",
          "zh": "贴上一枚贴纸"
        },
        "description_i18n": {
          "en": "Decorate any page with a sticker",
          "ja": "ページにステッカーを貼って飾ろう",
          "ko": "일기장 페이지에 스티커를 붙여 꾸며보세요",
          "de": "Verziere eine Seite mit einem Sticker",
          "fr": "Décore une page avec un autocollant",
          "es": "Decora cualquier página con una pegatina",
          "zh": "在手账页上贴一枚贴纸"
        },
        "trigger_type": "sticker_place",
        "target_count": 1,
        "reward_fish": 10,
        "is_active": true
      },
      {
        "id": "q_care_penguin",
        "title_i18n": {
          "en": "Care for your penguin",
          "ja": "ペンギンのお世話をする",
          "ko": "아기 펭귄 돌보기",
          "de": "Kümmere dich um deinen Pinguin",
          "fr": "Prendre soin du pingouin",
          "es": "Cuidar a tu pingüino",
          "zh": "照顾小企鹅"
        },
        "description_i18n": {
          "en": "Pet or feed your penguin today",
          "ja": "きょうペンギンをなでるかおやつをあげよう",
          "ko": "오늘 펭귄을 쓰다듬거나 간식을 주세요",
          "de": "Streichle oder füttere deinen Pinguin heute",
          "fr": "Caresse ou nourris ton pingouin aujourd''hui",
          "es": "Acaricia o alimenta a tu pingüino hoy",
          "zh": "今天摸摸或喂食一次小企鹅"
        },
        "trigger_type": "penguin_care",
        "target_count": 1,
        "reward_fish": 10,
        "is_active": true
      }
    ]'::jsonb,
    'Daily quest definitions'
),
(
    'achievement_definitions',
    '[
      {
        "id": "first_page",
        "metric": "total_entries",
        "title_i18n": {
          "en": "First Page",
          "ja": "はじめの1ページ",
          "ko": "첫 번째 페이지",
          "de": "Erste Seite",
          "fr": "Première page",
          "es": "Primera página",
          "zh": "第一页手账"
        },
        "description_i18n": {
          "en": "Save your very first journal entry",
          "ja": "はじめての日記を書いて保存する",
          "ko": "첫 번째 일기를 작성하고 저장하세요",
          "de": "Speichere deinen allerersten Tagebucheintrag",
          "fr": "Enregistre ta toute première page de journal",
          "es": "Guarda tu primera entrada de diario",
          "zh": "写下并保存你的第一篇手账"
        },
        "badge_asset_key": "stk_ach_first_page",
        "threshold": 1,
        "reward_fish": 20,
        "is_active": true
      },
      {
        "id": "ten_pages",
        "metric": "total_entries",
        "title_i18n": {
          "en": "First Ten Pages",
          "ja": "最初の10ページ",
          "ko": "처음 열 페이지",
          "de": "Die ersten zehn Seiten",
          "fr": "Dix premières pages",
          "es": "Primeras diez páginas",
          "zh": "最初的十页"
        },
        "description_i18n": {
          "en": "Write 10 journal entries",
          "ja": "日記を累計10件書く",
          "ko": "일기를 누적 10편 작성하세요",
          "de": "Schreibe insgesamt 10 Tagebucheinträge",
          "fr": "Écris 10 pages de journal au total",
          "es": "Escribe 10 entradas de diario",
          "zh": "累计写下 10 篇手账"
        },
        "badge_asset_key": "stk_ach_ten_pages",
        "threshold": 10,
        "reward_fish": 50,
        "is_active": true
      },
      {
        "id": "fifty_pages",
        "metric": "total_entries",
        "title_i18n": {
          "en": "Cozy Chronicler",
          "ja": "ぬくもりの記録者",
          "ko": "따스한 기록가",
          "de": "Gemütlicher Chronist",
          "fr": "Chroniqueur douillet",
          "es": "Cronista acogedor",
          "zh": "温暖记录者"
        },
        "description_i18n": {
          "en": "Write 50 journal entries",
          "ja": "日記を累計50件書く",
          "ko": "일기를 누적 50편 작성하세요",
          "de": "Schreibe insgesamt 50 Tagebucheinträge",
          "fr": "Écris 50 pages de journal au total",
          "es": "Escribe 50 entradas de diario",
          "zh": "累计写下 50 篇手账"
        },
        "badge_asset_key": "stk_ach_fifty_pages",
        "threshold": 50,
        "reward_fish": 150,
        "is_active": true
      },
      {
        "id": "hundred_pages",
        "metric": "total_entries",
        "title_i18n": {
          "en": "Hundred-Page Keeper",
          "ja": "100ページの守り手",
          "ko": "백 페이지 수집가",
          "de": "Hundert-Seiten-Hüter",
          "fr": "Gardien des cent pages",
          "es": "Guardián de cien páginas",
          "zh": "百页珍藏家"
        },
        "description_i18n": {
          "en": "Write 100 journal entries",
          "ja": "日記を累計100件書く",
          "ko": "일기를 누적 100편 작성하세요",
          "de": "Schreibe insgesamt 100 Tagebucheinträge",
          "fr": "Écris 100 pages de journal au total",
          "es": "Escribe 100 entradas de diario",
          "zh": "累计写下 100 篇手账"
        },
        "badge_asset_key": "stk_ach_hundred_pages",
        "threshold": 100,
        "reward_fish": 300,
        "is_active": true
      },
      {
        "id": "five_moods",
        "metric": "unique_moods",
        "title_i18n": {
          "en": "Mood Explorer",
          "ja": "気分の探検家",
          "ko": "감정 수집가",
          "de": "Stimmungsentdecker",
          "fr": "Explorateur d''humeurs",
          "es": "Explorador de emociones",
          "zh": "情绪收集家"
        },
        "description_i18n": {
          "en": "Record 5 distinct mood stickers",
          "ja": "5種類の気分ステッカーを記録する",
          "ko": "서로 다른 5가지 기분 스티커를 기록하세요",
          "de": "Halte 5 verschiedene Stimmungssticker fest",
          "fr": "Enregistre 5 autocollants d''humeur différents",
          "es": "Registra 5 pegatinas de ánimo distintas",
          "zh": "记录 5 种不同的心情贴纸"
        },
        "badge_asset_key": "stk_ach_five_moods",
        "threshold": 5,
        "reward_fish": 30,
        "is_active": true
      },
      {
        "id": "streak_7",
        "metric": "streak_days",
        "title_i18n": {
          "en": "7-Day Warm Streak",
          "ja": "7日連続記録",
          "ko": "7일 연속 기록",
          "de": "7-Tage-Serie",
          "fr": "Série de 7 jours",
          "es": "Racha de 7 días",
          "zh": "连续记录 7 天"
        },
        "description_i18n": {
          "en": "Keep a 7-day journaling streak",
          "ja": "7日間連続で手帳を記録する",
          "ko": "7일 연속으로 일기를 기록하세요",
          "de": "Halte eine 7-tägige Tagebuchserie",
          "fr": "Maintiens une série de 7 jours d''écriture",
          "es": "Mantén una racha de 7 días escribiendo",
          "zh": "达成 7 天连续手账记录"
        },
        "badge_asset_key": "stk_ach_streak_7",
        "threshold": 7,
        "reward_fish": 50,
        "is_active": true
      },
      {
        "id": "streak_30",
        "metric": "streak_days",
        "title_i18n": {
          "en": "30-Day Polar Companion",
          "ja": "30日連続記録",
          "ko": "30일 연속 기록",
          "de": "30-Tage-Polarbegleiter",
          "fr": "Compagnon polaire 30 jours",
          "es": "Racha polar de 30 días",
          "zh": "连续记录 30 天"
        },
        "description_i18n": {
          "en": "Keep a 30-day journaling streak",
          "ja": "30日間連続で手帳を記録する",
          "ko": "30일 연속으로 일기를 기록하세요",
          "de": "Halte eine 30-tägige Tagebuchserie",
          "fr": "Maintiens une série de 30 jours d''écriture",
          "es": "Mantén una racha de 30 días escribiendo",
          "zh": "达成 30 天连续手账记录"
        },
        "badge_asset_key": "stk_ach_streak_30",
        "threshold": 30,
        "reward_fish": 150,
        "is_active": true
      },
      {
        "id": "night_owl",
        "metric": "midnight_entry",
        "title_i18n": {
          "en": "Quiet Night Owl",
          "ja": "深夜の静かな読書家",
          "ko": "고즈넉한 밤올빼미",
          "de": "Stille Nachteule",
          "fr": "Oiseau de nuit paisible",
          "es": "Búho nocturno sereno",
          "zh": "深夜静思者"
        },
        "description_i18n": {
          "en": "Write a late-night page after midnight",
          "ja": "深夜0時過ぎに静かな1ページを書く",
          "ko": "자정 이후 조용한 밤의 일기를 작성하세요",
          "de": "Schreibe nach Mitternacht eine ruhige Seite",
          "fr": "Écris une page paisible après minuit",
          "es": "Escribe una página tranquila después de medianoche",
          "zh": "在午夜后写下一篇安静的夜读手账"
        },
        "badge_asset_key": "stk_ach_night_owl",
        "threshold": 1,
        "reward_fish": 25,
        "is_active": true
      },
      {
        "id": "collector",
        "metric": "owned_collection",
        "title_i18n": {
          "en": "Cottage Collector",
          "ja": "南極コレクター",
          "ko": "남극 수집가",
          "de": "Hütten-Sammler",
          "fr": "Collectionneur du chalet",
          "es": "Coleccionista polar",
          "zh": "南极收藏家"
        },
        "description_i18n": {
          "en": "Own 5 sticker packs or cottage items",
          "ja": "ステッカーパックまたは小屋アイテムを5つ集める",
          "ko": "스티커 팩이나 오두막 아이템을 5개 모으세요",
          "de": "Besitze 5 Stickerpakete oder Hütten-Items",
          "fr": "Possède 5 packs d''autocollants ou objets du chalet",
          "es": "Consigue 5 paquetes de pegatinas u objetos",
          "zh": "拥有 5 件贴纸包或小屋好物"
        },
        "badge_asset_key": "stk_ach_collector",
        "threshold": 5,
        "reward_fish": 40,
        "is_active": true
      }
    ]'::jsonb,
    'Milestone achievement definitions'
)
on conflict (config_key) do update set
    config_value = excluded.config_value,
    description = excluded.description,
    updated_at = now();

-- ============================================================
-- 2. Sync Full 6-Pack / 26-Item Bundled Sticker Catalog
-- ============================================================
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values
('a1000000-0000-4000-8000-000000000001'::uuid, 'mood_basics', 'mood_set', '{"en": "Daily Moods", "ja": "きょうの気分", "ko": "오늘의 기분", "de": "Tageslaune", "fr": "Humeurs du jour", "es": "Ánimos del día", "zh": "今日心情"}'::jsonb, '{"en": "Everyday penguins and peelable paper stickers for your page.", "ja": "気分ジャーとページを彩る、毎日のペンギンとシール。", "ko": "기분 항아리와 일기장을 꾸미는 데일리 펭귄 스티커.", "de": "Alltags-Pinguine und Papiersticker fürs Stimmungsglas.", "fr": "Pingouins du quotidien et autocollants pour vos pages.", "es": "Pingüinos de diario y pegatinas de papel para tu página.", "zh": "投进心情罐、装饰手账页的日常小企鹅与卷边贴纸。"}'::jsonb, 'free', 0, 0, false, 'published', 10),
('a1000000-0000-4000-8000-000000000002'::uuid, 'cozy_winter', 'sticker_pack', '{"en": "Cozy Winter", "ja": "こたつ冬", "ko": "포근한 겨울", "de": "Warmer Winter", "fr": "Hiver douillet", "es": "Invierno cálido", "zh": "暖冬物语"}'::jsonb, '{"en": "Knitted mittens, marshmallow cocoa, snowflakes, and warm scarves.", "ja": "ミトンとマシュマロココア、雪の結晶とマフラー。", "ko": "손뜨개 벙어리장갑, 마시멜로 코코아, 눈꽃과 목도리.", "de": "Fäustlinge, Kakao, Schneeflocken und warme Schals.", "fr": "Moufles tricotées, cacao, flocons et écharpes douces.", "es": "Manoplas, cacao, copos de nieve y bufandas cálidas.", "zh": "毛线连指手套、棉花糖热可可、冰晶雪花与暖围巾企鹅。"}'::jsonb, 'hot', 300, 0, false, 'published', 20),
('a1000000-0000-4000-8000-000000000003'::uuid, 'daily_life', 'sticker_pack', '{"en": "Daily Life", "ja": "日常カフェ", "ko": "일상 카페", "de": "Alltag & Café", "fr": "Quotidien", "es": "Día a día", "zh": "日常咖啡馆"}'::jsonb, '{"en": "Latte art, flaky croissants, pocket notebooks, and reading glasses.", "ja": "ラテアートとクロワッサン、革の手帳と丸メガネ。", "ko": "라떼 아트, 크루아상, 가죽 수첩과 안경.", "de": "Latte Art, Croissant, Notizbuch und Lesebrille.", "fr": "Latte art, croissant doré, carnet cuir et lunettes.", "es": "Café latte, croissant, libreta de cuero y gafas.", "zh": "拉花拿铁、酥脆牛角包、皮质随身本与复古圆框眼镜。"}'::jsonb, 'new', 300, 100, false, 'published', 30),
('a1000000-0000-4000-8000-000000000004'::uuid, 'pro_scarf_club', 'sticker_pack', '{"en": "Scarf Club", "ja": "マフラー部", "ko": "목도리 클럽", "de": "Schalclub", "fr": "Club de l''écharpe", "es": "Club de la bufanda", "zh": "金围巾俱乐部"}'::jsonb, '{"en": "Members-only penguin in a butter-gold knitted scarf.", "ja": "会員だけの、金の編み込みマフラーペンギン。", "ko": "회원만 받는 버터골드 목도리 아기 펭귄.", "de": "Ein Pinguin mit Goldschal, nur für Mitglieder.", "fr": "Un pingouin à l''écharpe dorée, réservé aux membres.", "es": "Un pingüino con bufanda dorada, solo para miembros.", "zh": "会员专属的奶油金星章针织围巾小企鹅。"}'::jsonb, 'pro_gift', 0, 0, true, 'published', 40),
('a1000000-0000-4000-8000-000000000005'::uuid, 'sage_washi', 'washi_tape', '{"en": "Sage Tape", "ja": "セージのテープ", "ko": "세이지 테이프", "de": "Salbeiband", "fr": "Ruban sauge", "es": "Cinta salvia", "zh": "鼠尾草和纸胶带"}'::jsonb, '{"en": "Hand-torn plaid sage and lavender washi strips for photos.", "ja": "写真を留める、手ちぎりの格子柄マスキングテープ。", "ko": "사진과 메모를 붙이는 체크무늬 마스킹 테이프.", "de": "Handgerissene Washistreifen für Fotos und Notizen.", "fr": "Rubans washi quadrillés pour vos photos.", "es": "Tiras de cinta washi para tus fotos.", "zh": "手撕格纹鼠尾草绿与薰衣草紫和纸胶带。"}'::jsonb, null, 120, 0, false, 'published', 50),
('a1000000-0000-4000-8000-000000000006'::uuid, 'cream_frames', 'polaroid_frame', '{"en": "Cream Frames", "ja": "クリームのフレーム", "ko": "크림 프레임", "de": "Rahmrahmen", "fr": "Cadres crème", "es": "Marcos crema", "zh": "奶油拍立得相框"}'::jsonb, '{"en": "Taped cream polaroid frames for treasured snapshots.", "ja": "大切な写真をページに留める、テープ付きフレーム。", "ko": "소중한 사진을 페이지에 붙이는 테이프 폴라로이드 프레임.", "de": "Abgeklebte Polaroid-Rahmen für Fotos auf der Seite.", "fr": "Cadres polaroid scotchés pour vos souvenirs.", "es": "Marcos polaroid con cinta para tus recuerdos.", "zh": "把珍藏照片贴在手账页上的奶油胶带拍立得相框。"}'::jsonb, null, 120, 40, false, 'published', 60)
on conflict (id) do update set
    slug = excluded.slug,
    category = excluded.category,
    title_i18n = excluded.title_i18n,
    description_i18n = excluded.description_i18n,
    badge_tag = excluded.badge_tag,
    regular_price_fish = excluded.regular_price_fish,
    pro_price_fish = excluded.pro_price_fish,
    is_pro_exclusive = excluded.is_pro_exclusive,
    status = excluded.status,
    sort_order = excluded.sort_order;

insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values
('a2000000-0000-4000-8000-000000000001'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_calm', true, 0),
('a2000000-0000-4000-8000-000000000002'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_happy', true, 1),
('a2000000-0000-4000-8000-000000000003'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_sleepy', true, 2),
('a2000000-0000-4000-8000-000000000004'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_writing', true, 3),
('a2000000-0000-4000-8000-000000000005'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_fish', true, 4),
('a2000000-0000-4000-8000-000000000006'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_rainy', true, 5),
('a2000000-0000-4000-8000-000000000017'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_deco_gold_star', false, 6),
('a2000000-0000-4000-8000-000000000018'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_deco_coral_heart', false, 7),
('a2000000-0000-4000-8000-000000000007'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_cozy', true, 0),
('a2000000-0000-4000-8000-000000000008'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_cocoa', true, 1),
('a2000000-0000-4000-8000-000000000009'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_shy', true, 2),
('a2000000-0000-4000-8000-000000000010'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_star', true, 3),
('a2000000-0000-4000-8000-000000000019'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_winter_cocoa_mug', false, 4),
('a2000000-0000-4000-8000-000000000020'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_winter_mittens', false, 5),
('a2000000-0000-4000-8000-000000000021'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_winter_snowflake', false, 6),
('a2000000-0000-4000-8000-000000000011'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_mood_coffee', true, 0),
('a2000000-0000-4000-8000-000000000012'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_mood_cheer', true, 1),
('a2000000-0000-4000-8000-000000000022'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_latte', false, 2),
('a2000000-0000-4000-8000-000000000023'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_croissant', false, 3),
('a2000000-0000-4000-8000-000000000024'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_notebook', false, 4),
('a2000000-0000-4000-8000-000000000025'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_glasses', false, 5),
('a2000000-0000-4000-8000-000000000026'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_deco_compass', false, 6),
('a2000000-0000-4000-8000-000000000013'::uuid, 'a1000000-0000-4000-8000-000000000004'::uuid, 'stk_pro_scarf', true, 0),
('a2000000-0000-4000-8000-000000000014'::uuid, 'a1000000-0000-4000-8000-000000000005'::uuid, 'tape_sage_grid', false, 0),
('a2000000-0000-4000-8000-000000000015'::uuid, 'a1000000-0000-4000-8000-000000000005'::uuid, 'tape_lavender', false, 1),
('a2000000-0000-4000-8000-000000000016'::uuid, 'a1000000-0000-4000-8000-000000000006'::uuid, 'frame_cream_tape', false, 0)
on conflict (item_key) do update set
    pack_id = excluded.pack_id,
    is_mood_eligible = excluded.is_mood_eligible,
    sort_order = excluded.sort_order;

-- ============================================================
-- 3. StoreKit 2 Pro Sync & Lifetime Membership Protection
-- ============================================================
create or replace function public.sync_client_pro_status(
    p_is_pro boolean,
    p_is_lifetime boolean default false,
    p_expires_at timestamptz default null,
    p_product_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_is_lifetime_now boolean;
    v_has_active_admin_grant boolean;
    v_next_expires timestamptz;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_is_lifetime_now := coalesce(v_profile.pro_source, '') = 'lifetime'
        or (v_profile.is_pro = true and v_profile.pro_expires_at is null);
    v_has_active_admin_grant := coalesce(v_profile.pro_source, '') = 'admin_grant'
        and v_profile.is_pro = true
        and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    if v_is_lifetime_now then
        if v_profile.pro_source is distinct from 'lifetime' or v_profile.is_pro = false then
            update public.user_profiles
            set is_pro = true,
                pro_source = 'lifetime',
                pro_expires_at = null
            where id = v_user_id
            returning * into v_profile;
        end if;
        return jsonb_build_object(
            'status', 'protected_lifetime',
            'is_pro', true,
            'pro_source', 'lifetime',
            'pro_expires_at', null
        );
    end if;

    if coalesce(p_is_pro, false) = true then
        if coalesce(p_is_lifetime, false) = true or coalesce(p_product_id, '') = 'peelpage.pro.lifetime' then
            update public.user_profiles
            set is_pro = true,
                pro_source = 'lifetime',
                pro_expires_at = null
            where id = v_user_id
            returning * into v_profile;
        else
            if v_has_active_admin_grant and v_profile.pro_expires_at is not null and p_expires_at is not null then
                v_next_expires := greatest(v_profile.pro_expires_at, p_expires_at);
            else
                v_next_expires := coalesce(p_expires_at, v_profile.pro_expires_at, now() + interval '31 days');
            end if;
            update public.user_profiles
            set is_pro = true,
                pro_source = 'subscription',
                pro_expires_at = v_next_expires
            where id = v_user_id
            returning * into v_profile;
        end if;
    else
        if not v_has_active_admin_grant then
            update public.user_profiles
            set is_pro = false,
                pro_source = 'none'
            where id = v_user_id
            returning * into v_profile;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'synced',
        'is_pro', v_profile.is_pro,
        'pro_source', v_profile.pro_source,
        'pro_expires_at', v_profile.pro_expires_at
    );
end;
$$;

revoke all on function public.sync_client_pro_status(boolean, boolean, timestamptz, text) from public, anon, authenticated;
grant execute on function public.sync_client_pro_status(boolean, boolean, timestamptz, text) to authenticated;

create or replace function public.service_grant_pro(
    p_user_id uuid,
    p_days integer,
    p_note text,
    p_admin_email text
) returns timestamptz
language plpgsql
security definer
set search_path = public
as $$
declare
    v_profile public.user_profiles%rowtype;
    v_expires timestamptz;
begin
    perform public.assert_service_role();
    if p_note is null or length(trim(p_note)) < 2 then
        raise exception 'REASON_REQUIRED';
    end if;
    if p_days is null or p_days < 1 or p_days > 366 then
        raise exception 'BAD_DAYS';
    end if;

    select * into v_profile from public.user_profiles where id = p_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if coalesce(v_profile.pro_source, '') = 'lifetime'
       or (v_profile.is_pro = true and v_profile.pro_expires_at is null) then
        update public.user_profiles
        set is_pro = true,
            pro_source = 'lifetime',
            pro_expires_at = null
        where id = p_user_id;

        insert into public.admin_audit_logs (admin_email, target_user_id, action_type, payload)
        values (
            p_admin_email,
            p_user_id,
            'grant_pro_temp',
            jsonb_build_object('days', p_days, 'note', p_note, 'expires', null, 'protected_lifetime', true)
        );
        return null;
    end if;

    update public.user_profiles
    set is_pro = true,
        pro_source = 'admin_grant',
        pro_expires_at = greatest(coalesce(pro_expires_at, now()), now()) + make_interval(days => p_days)
    where id = p_user_id
    returning pro_expires_at into v_expires;

    insert into public.admin_audit_logs (admin_email, target_user_id, action_type, payload)
    values (p_admin_email, p_user_id, 'grant_pro_temp', jsonb_build_object('days', p_days, 'note', p_note, 'expires', v_expires));
    return v_expires;
end;
$$;

revoke all on function public.service_grant_pro(uuid, integer, text, text) from public, anon, authenticated;
grant execute on function public.service_grant_pro(uuid, integer, text, text) to service_role;

create or replace function public.service_apply_revenuecat(
    p_app_user_id text,
    p_event_type text,
    p_expires_at timestamptz,
    p_product_id text
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_profile public.user_profiles%rowtype;
    v_is_lifetime_now boolean;
    v_incoming_lifetime boolean;
begin
    perform public.assert_service_role();
    select * into v_profile
    from public.user_profiles
    where revenuecat_app_user_id = p_app_user_id
    for update;

    if not found then
        return;
    end if;

    v_is_lifetime_now := coalesce(v_profile.pro_source, '') = 'lifetime'
        or (v_profile.is_pro = true and v_profile.pro_expires_at is null);
    if v_is_lifetime_now then
        return;
    end if;

    v_incoming_lifetime := p_expires_at is null or coalesce(p_product_id, '') = 'peelpage.pro.lifetime';

    if p_event_type in ('INITIAL_PURCHASE', 'RENEWAL', 'UNCANCELLATION', 'NON_RENEWING_PURCHASE', 'PRODUCT_CHANGE') then
        update public.user_profiles
        set is_pro = true,
            pro_source = case when v_incoming_lifetime then 'lifetime' else 'subscription' end,
            pro_expires_at = case when v_incoming_lifetime then null else p_expires_at end
        where id = v_profile.id;
    elsif p_event_type = 'EXPIRATION' then
        if coalesce(v_profile.pro_source, '') = 'admin_grant'
           and v_profile.is_pro = true
           and v_profile.pro_expires_at is not null
           and v_profile.pro_expires_at > now() then
            return;
        end if;
        update public.user_profiles
        set is_pro = false,
            pro_source = 'none',
            pro_expires_at = p_expires_at
        where id = v_profile.id;
    end if;
end;
$$;

revoke all on function public.service_apply_revenuecat(text, text, timestamptz, text) from public, anon, authenticated;
grant execute on function public.service_apply_revenuecat(text, text, timestamptz, text) to service_role;

-- ============================================================
-- 4. Bundle Unpacking in purchase_item + Idempotent consume_item
-- ============================================================
create or replace function public.purchase_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_item public.shop_items%rowtype;
    v_owned integer := 0;
    v_is_pro_active boolean;
    v_base_unit integer;
    v_unit_price integer;
    v_total_price integer;
    v_acquired_via text;
    v_new_balance integer;
    v_new_quantity integer;
    v_meta jsonb;
    v_child_id text;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_quantity is null or p_quantity < 1 then
        raise exception 'INVALID_QUANTITY';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        select coalesce(quantity, 0) into v_owned
        from public.user_items where user_id = v_user_id and item_id = p_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'fish_balance', v_profile.fish_balance,
            'quantity', coalesce(v_owned, 0)
        );
    end if;

    select * into v_item from public.shop_items
    where id = p_item_id and is_available = true;
    if not found then
        raise exception 'ITEM_UNAVAILABLE';
    end if;

    if not v_item.stackable and p_quantity > 1 then
        raise exception 'INVALID_QUANTITY';
    end if;

    select quantity into v_owned
    from public.user_items
    where user_id = v_user_id and item_id = p_item_id
    for update;
    v_owned := coalesce(v_owned, 0);

    if not v_item.stackable and v_owned >= 1 then
        if v_item.kind = 'bundle' then
            begin
                v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
            exception when others then
                v_meta := '{}'::jsonb;
            end;
            if jsonb_typeof(v_meta->'item_ids') = 'array' then
                for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                    if exists (select 1 from public.shop_items where id = v_child_id) then
                        insert into public.user_items (user_id, item_id, quantity)
                        values (v_user_id, v_child_id, 1)
                        on conflict (user_id, item_id) do update
                            set quantity = greatest(1, public.user_items.quantity);
                    end if;
                end loop;
            end if;
        end if;
        return jsonb_build_object(
            'status', 'already_owned',
            'paid_fish', 0,
            'acquired_via', 'already_owned',
            'fish_balance', v_profile.fish_balance,
            'quantity', v_owned
        );
    end if;

    if v_item.max_owned is not null and v_owned + p_quantity > v_item.max_owned then
        raise exception 'MAX_OWNED_REACHED';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if v_item.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_base_unit := greatest(0, case when v_is_pro_active then v_item.pro_price_fish else v_item.regular_price_fish end);

    if v_item.sale_price_fish is not null
       and (v_item.sale_until is null or v_item.sale_until > now())
       and v_item.sale_price_fish < v_base_unit then
        v_unit_price := v_item.sale_price_fish;
        v_acquired_via := case
            when v_unit_price = 0 then (case when v_is_pro_active then 'pro_free' else 'free_claim' end)
            else 'sale'
        end;
    else
        v_unit_price := v_base_unit;
        if v_is_pro_active then
            v_acquired_via := case when v_unit_price = 0 then 'pro_free' else 'fish_pro_discount' end;
        else
            v_acquired_via := case when v_unit_price = 0 then 'free_claim' else 'fish_regular' end;
        end if;
    end if;

    v_total_price := v_unit_price * p_quantity;
    if v_total_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_user_id, -v_total_price, 'item_purchase', p_idempotency_key, p_item_id, v_acquired_via
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.user_items (user_id, item_id, quantity)
    values (v_user_id, p_item_id, p_quantity)
    on conflict (user_id, item_id) do update
        set quantity = public.user_items.quantity + excluded.quantity
    returning quantity into v_new_quantity;

    if v_item.kind = 'bundle' then
        begin
            v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
        exception when others then
            v_meta := '{}'::jsonb;
        end;
        if jsonb_typeof(v_meta->'item_ids') = 'array' then
            for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                if exists (select 1 from public.shop_items where id = v_child_id) then
                    insert into public.user_items (user_id, item_id, quantity)
                    values (v_user_id, v_child_id, 1)
                    on conflict (user_id, item_id) do update
                        set quantity = greatest(1, public.user_items.quantity);
                end if;
            end loop;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'purchased',
        'paid_fish', v_total_price,
        'acquired_via', v_acquired_via,
        'fish_balance', v_new_balance,
        'quantity', v_new_quantity
    );
end;
$$;

revoke all on function public.purchase_item(text, integer, text) from public, anon, authenticated;
grant execute on function public.purchase_item(text, integer, text) to authenticated;

create table if not exists public.item_consumption_log (
    idempotency_key text primary key,
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    item_id text not null,
    quantity integer not null check (quantity >= 1),
    remaining_quantity integer not null check (remaining_quantity >= 0),
    ref_id text,
    created_at timestamptz not null default now()
);

create index if not exists idx_item_consumption_log_user
    on public.item_consumption_log(user_id, created_at desc);

alter table public.item_consumption_log enable row level security;

drop policy if exists item_consumption_log_select_own on public.item_consumption_log;
create policy item_consumption_log_select_own on public.item_consumption_log
    for select to authenticated using (user_id = auth.uid());

grant select on public.item_consumption_log to authenticated;

create or replace function public.consume_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text,
    p_ref_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_existing public.item_consumption_log%rowtype;
    v_remaining integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_quantity is null or p_quantity < 1 then
        raise exception 'INVALID_QUANTITY';
    end if;
    if p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    perform 1 from public.user_profiles where id = v_user_id for update;

    select * into v_existing
    from public.item_consumption_log
    where idempotency_key = p_idempotency_key;

    if found then
        if v_existing.user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        select coalesce(quantity, v_existing.remaining_quantity) into v_remaining
        from public.user_items
        where user_id = v_user_id and item_id = p_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'item_id', p_item_id,
            'quantity', coalesce(v_remaining, v_existing.remaining_quantity)
        );
    end if;

    update public.user_items
    set quantity = quantity - p_quantity
    where user_id = v_user_id
      and item_id = p_item_id
      and quantity >= p_quantity
    returning quantity into v_remaining;

    if not found then
        raise exception 'INSUFFICIENT_ITEMS';
    end if;

    insert into public.item_consumption_log (idempotency_key, user_id, item_id, quantity, remaining_quantity, ref_id)
    values (p_idempotency_key, v_user_id, p_item_id, p_quantity, v_remaining, p_ref_id);

    return jsonb_build_object(
        'status', 'consumed',
        'item_id', p_item_id,
        'quantity', v_remaining
    );
end;
$$;

revoke all on function public.consume_item(text, integer, text, text) from public, anon, authenticated;
grant execute on function public.consume_item(text, integer, text, text) to authenticated;

-- ============================================================
-- 5. Idempotent Announcements, Locked Gifting & Monthly Mood Jar Dedup
-- ============================================================
create table if not exists public.announcement_gift_claims (
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    announcement_id uuid not null references public.announcements(id) on delete cascade,
    idempotency_key text not null,
    claimed_at timestamptz not null default now(),
    primary key (user_id, announcement_id)
);

alter table public.announcement_gift_claims enable row level security;

drop policy if exists announcement_gift_claims_select_own on public.announcement_gift_claims;
create policy announcement_gift_claims_select_own on public.announcement_gift_claims
    for select to authenticated using (user_id = auth.uid());

grant select on public.announcement_gift_claims to authenticated;

create or replace function public.claim_announcement_gift(
    p_announcement_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_ann public.announcements%rowtype;
    v_balance integer;
    v_key text;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_key := 'ann:' || p_announcement_id::text || ':' || v_user_id::text;
    if exists (
        select 1 from public.announcement_gift_claims
        where (user_id = v_user_id and announcement_id = p_announcement_id)
           or idempotency_key = p_idempotency_key
    ) or exists (
        select 1 from public.fish_ledger
        where idempotency_key = v_key or idempotency_key = p_idempotency_key
    ) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_ann from public.announcements
    where id = p_announcement_id
      and is_active = true
      and starts_at <= now()
      and (ends_at is null or ends_at > now());
    if not found then
        raise exception 'ANNOUNCEMENT_UNAVAILABLE';
    end if;

    insert into public.announcement_gift_claims (user_id, announcement_id, idempotency_key)
    values (v_user_id, p_announcement_id, p_idempotency_key);

    v_balance := v_profile.fish_balance;
    if v_ann.gift_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_ann.gift_fish, 'announcement_gift', v_key, p_announcement_id::text, v_ann.kind
        );
    end if;

    if v_ann.gift_item_id is not null then
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_ann.gift_item_id, 1)
        on conflict (user_id, item_id) do update
            set quantity = case
                when coalesce((select stackable from public.shop_items where id = v_ann.gift_item_id), true)
                then public.user_items.quantity + 1
                else greatest(1, public.user_items.quantity)
            end;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'gift_fish', v_ann.gift_fish,
        'gift_item_id', v_ann.gift_item_id,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.claim_announcement_gift(uuid, text) from public, anon, authenticated;
grant execute on function public.claim_announcement_gift(uuid, text) to authenticated;

create or replace function public.gift_sticker_pack(
    p_friend_display_code text,
    p_pack_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_code text := upper(trim(coalesce(p_friend_display_code, '')));
    v_recipient_id uuid;
    v_profile public.user_profiles%rowtype;
    v_recipient public.user_profiles%rowtype;
    v_pack public.sticker_packs%rowtype;
    v_low uuid;
    v_high uuid;
    v_is_pro_active boolean;
    v_final_price integer;
    v_new_balance integer;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if v_code = '' then
        raise exception 'INVALID_DISPLAY_CODE';
    end if;

    select id into v_recipient_id
    from public.user_profiles
    where upper(display_code) = v_code;

    if v_recipient_id is null then
        raise exception 'FRIEND_NOT_FOUND';
    end if;
    if v_recipient_id = v_me then
        raise exception 'CANNOT_GIFT_SELF';
    end if;

    v_low := least(v_me, v_recipient_id);
    v_high := greatest(v_me, v_recipient_id);

    -- Lock both sender and recipient rows in deterministic UUID order to prevent deadlocks
    -- and serialize concurrent gifts targeting the same recipient.
    perform 1 from public.user_profiles where id in (v_low, v_high) order by id for update;

    select * into v_profile from public.user_profiles where id = v_me;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select * into v_recipient from public.user_profiles where id = v_recipient_id;
    if not found then
        raise exception 'FRIEND_NOT_FOUND';
    end if;

    if exists (select 1 from public.sticker_pack_gifts where idempotency_key = p_idempotency_key)
       or exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    if not exists (
        select 1 from public.friendships
        where user_low = v_low and user_high = v_high and status = 'accepted'
    ) then
        raise exception 'NOT_FRIENDS';
    end if;

    select * into v_pack
    from public.sticker_packs
    where id = p_pack_id
      and status = 'published'
      and (available_from is null or available_from <= now())
      and (available_until is null or available_until >= now());

    if not found then
        raise exception 'PACK_UNAVAILABLE';
    end if;

    if exists (
        select 1 from public.user_inventory
        where user_id = v_recipient.id and pack_id = p_pack_id
    ) then
        raise exception 'RECIPIENT_ALREADY_OWNS';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    if v_pack.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_final_price := case when v_is_pro_active then v_pack.pro_price_fish else v_pack.regular_price_fish end;

    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    values (v_recipient.id, p_pack_id, 'friend_gift', v_final_price);

    if v_final_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_me, -v_final_price, 'gift_sticker_pack', p_idempotency_key, p_pack_id::text, 'gift:' || v_recipient.display_code
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.sticker_pack_gifts (sender_id, recipient_id, pack_id, paid_fish, idempotency_key)
    values (v_me, v_recipient.id, p_pack_id, v_final_price, p_idempotency_key);

    return jsonb_build_object(
        'status', 'gifted',
        'paid_fish', v_final_price,
        'fish_balance', v_new_balance,
        'recipient_display_code', v_recipient.display_code
    );
end;
$$;

revoke all on function public.gift_sticker_pack(text, uuid, text) from public, anon, authenticated;
grant execute on function public.gift_sticker_pack(text, uuid, text) to authenticated;

create or replace function public.claim_reward(
    p_reason text,
    p_ref_id text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_rules jsonb;
    v_rule jsonb;
    v_defs jsonb;
    v_quest_id text;
    v_custom_fish integer;
    v_amount integer;
    v_cap integer;
    v_earned integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_reason is null or length(trim(p_reason)) < 2 or p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_REWARD_INPUT';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    -- Milestone achievements and monthly mood_jar bonuses are one-time per (user_id, reason_type, ref_id)
    if p_reason in ('achievement', 'mood_jar') and p_ref_id is not null and length(trim(p_ref_id)) > 0 and exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id and reason_type = p_reason and ref_id = p_ref_id
    ) then
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    v_rule := coalesce(v_rules, '{}'::jsonb)->p_reason;
    if v_rule is null then
        raise exception 'UNKNOWN_REWARD_REASON';
    end if;

    v_amount := coalesce((v_rule->>'amount')::integer, 0);
    v_cap := coalesce((v_rule->>'daily_cap')::integer, 0);

    if p_reason = 'quest' and p_ref_id is not null then
        v_quest_id := case
            when position(':' in p_ref_id) > 0 then split_part(p_ref_id, ':', 2)
            else p_ref_id
        end;
        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'quest_definitions';
        select (elem->>'reward_fish')::integer into v_custom_fish
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = v_quest_id
        limit 1;
        if v_custom_fish is not null and v_custom_fish > 0 then
            v_amount := v_custom_fish;
        end if;
    elsif p_reason = 'achievement' and p_ref_id is not null then
        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'achievement_definitions';
        select (elem->>'reward_fish')::integer into v_custom_fish
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = p_ref_id
        limit 1;
        if v_custom_fish is not null and v_custom_fish > 0 then
            v_amount := v_custom_fish;
        end if;
    end if;

    if v_amount <= 0 or v_cap <= 0 then
        return jsonb_build_object('status', 'capped', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select coalesce(sum(delta), 0) into v_earned
    from public.fish_ledger
    where user_id = v_user_id
      and reason_type = p_reason
      and delta > 0
      and created_at >= date_trunc('day', now() at time zone 'utc');

    v_room := greatest(0, v_cap - v_earned);
    v_fish := least(v_amount, v_room);

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, p_reason, p_idempotency_key, p_ref_id, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    return jsonb_build_object('status', 'claimed', 'delta', v_fish, 'fish_balance', v_balance);
end;
$$;

revoke all on function public.claim_reward(text, text, text) from public, anon, authenticated;
grant execute on function public.claim_reward(text, text, text) to authenticated;

-- ============================================================
-- 6. Admin Analytics Service Role Guard & Time-Window RLS Hardening
-- ============================================================
create or replace function public.service_analytics_overview()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_total_users bigint := 0;
    v_pro_users bigint := 0;
    v_total_fish bigint := 0;
    v_total_pack_purchases bigint := 0;
    v_total_item_purchases bigint := 0;
    v_total_gacha_pulls bigint := 0;
    v_total_events_7d bigint := 0;
    v_event_counts jsonb := '[]'::jsonb;
    v_ledger_by_reason jsonb := '[]'::jsonb;
    v_pack_sales jsonb := '[]'::jsonb;
    v_item_sales jsonb := '[]'::jsonb;
begin
    perform public.assert_service_role();

    select
        count(*),
        count(*) filter (where is_pro = true and (pro_expires_at is null or pro_expires_at > now())),
        coalesce(sum(fish_balance), 0)
    into v_total_users, v_pro_users, v_total_fish
    from public.user_profiles;

    select count(*)
    into v_total_pack_purchases
    from public.user_inventory;

    select count(*)
    into v_total_item_purchases
    from public.fish_ledger
    where reason_type = 'item_purchase';

    select count(*)
    into v_total_gacha_pulls
    from public.fish_ledger
    where reason_type = 'gacha_pull';

    select count(*)
    into v_total_events_7d
    from public.analytics_events
    where created_at >= now() - interval '7 days';

    select coalesce(jsonb_agg(jsonb_build_object(
        'event_name', t.event_name,
        'count', t.cnt
    ) order by t.cnt desc), '[]'::jsonb)
    into v_event_counts
    from (
        select event_name, count(*)::bigint as cnt
        from public.analytics_events
        where created_at >= now() - interval '7 days'
        group by event_name
    ) t;

    select coalesce(jsonb_agg(jsonb_build_object(
        'reason_type', t.reason_type,
        'total_delta', t.total_delta,
        'tx_count', t.tx_count
    ) order by abs(t.total_delta) desc), '[]'::jsonb)
    into v_ledger_by_reason
    from (
        select
            reason_type,
            coalesce(sum(delta), 0)::bigint as total_delta,
            count(*)::bigint as tx_count
        from public.fish_ledger
        group by reason_type
    ) t;

    select coalesce(jsonb_agg(jsonb_build_object(
        'pack_id', t.pack_id::text,
        'count', t.cnt,
        'total_fish', t.total_fish
    ) order by t.cnt desc), '[]'::jsonb)
    into v_pack_sales
    from (
        select
            pack_id,
            count(*)::bigint as cnt,
            coalesce(sum(paid_fish), 0)::bigint as total_fish
        from public.user_inventory
        group by pack_id
    ) t;

    select coalesce(jsonb_agg(jsonb_build_object(
        'item_id', t.item_id,
        'count', t.cnt,
        'total_fish', t.total_fish
    ) order by t.cnt desc), '[]'::jsonb)
    into v_item_sales
    from (
        select
            coalesce(ref_id, 'unknown') as item_id,
            count(*)::bigint as cnt,
            coalesce(sum(abs(delta)), 0)::bigint as total_fish
        from public.fish_ledger
        where reason_type = 'item_purchase'
        group by coalesce(ref_id, 'unknown')
    ) t;

    return jsonb_build_object(
        'total_users', v_total_users,
        'pro_users', v_pro_users,
        'total_fish_circulation', v_total_fish,
        'total_pack_purchases', v_total_pack_purchases,
        'total_item_purchases', v_total_item_purchases,
        'total_gacha_pulls', v_total_gacha_pulls,
        'total_events_7d', v_total_events_7d,
        'event_counts', v_event_counts,
        'ledger_by_reason', v_ledger_by_reason,
        'pack_sales', v_pack_sales,
        'item_sales', v_item_sales
    );
end;
$$;

revoke all on function public.service_analytics_overview() from public, anon, authenticated;
grant execute on function public.service_analytics_overview() to service_role;

drop policy if exists announcements_read on public.announcements;
create policy announcements_read on public.announcements
    for select to authenticated
    using (
        is_active = true
        and starts_at <= now()
        and (ends_at is null or ends_at > now())
    );

drop policy if exists seasonal_events_read_active on public.seasonal_events;
create policy seasonal_events_read_active on public.seasonal_events
    for select to authenticated
    using (
        is_active = true
        and available_from <= now()
        and available_until >= now()
    );
