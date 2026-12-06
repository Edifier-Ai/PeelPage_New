-- PeelPage 0010: Audit fixes, Gacha keepsake slots & authoritative unlocks,
-- 1:1 Frontend-Backend Quest/Achievement definitions, and Admin Analytics RPC.

-- ============================================================
-- 1. Upsert Gacha collectibles with 7-locale copy & Cottage/Wardrobe slot metadata
-- ============================================================
insert into public.shop_items (
    id, kind, title_i18n, description_i18n, asset_key,
    regular_price_fish, pro_price_fish, sale_price_fish, sale_until,
    is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json
) values
(
    'gacha_aurora_seal', 'decor',
    '{"en":"Aurora Baby Seal","ja":"オーロラアザラシ","ko":"오로라 아기 물범","de":"Polarlicht-Robbe","fr":"Bébé phoque aurore","es":"Foca aurora","zh":"极光小海豹"}'::jsonb,
    '{"en":"Keepsake · Gacha collectible figurine for your cottage & journal.","ja":"記念品・小屋と手帳で使えるガチャ限定マスコット。","ko":"기념품 · 오두막과 일기장에 꾸밀 수 있는 가챠 한정 피규어.","de":"Andenken · Gacha-Sammelfigur für Iglu und Tagebuch.","fr":"Souvenir · Figurine Gacha pour ta cabane et ton cahier.","es":"Recuerdo · Figurita Gacha para tu cabaña y diario.","zh":"纪念摆件 · 可摆在小屋或贴进手账的扭蛋限定海豹。"}'::jsonb,
    'stk_item_gacha_seal', 0, 0, null, null,
    false, false, false, 1, 901, '{"slot":"keepsake","theme_tag":"aurora"}'
),
(
    'gacha_ice_tea', 'food',
    '{"en":"Glacier Iced Tea","ja":"氷河アイスティー","ko":"빙하 아이스티","de":"Gletscher-Eistee","fr":"Thé glacé du glacier","es":"Té helado glaciar","zh":"冰川冰茶"}'::jsonb,
    '{"en":"Refreshing polar tea collectible (+25 hunger) & journal sticker.","ja":"ひんやり極地アイスティー。おなか+25＆シール対応。","ko":"시원한 극지 아이스티 간식 및 다이어리 스티커.","de":"Erfrischender Gletscher-Eistee & Tagebuch-Sticker.","fr":"Thé glacé polaire rafraîchissant et sticker de journal.","es":"Té helado polar refrescante y pegatina de diario.","zh":"清爽冰川冰茶，可投喂企鹅也可作为手账贴纸。"}'::jsonb,
    'stk_item_gacha_tea', 0, 0, null, null,
    false, false, false, 1, 902, '{"hunger_gain":25,"affection_gain":20,"pose":"happy","line_key":"penguin.feed.line.cocoa"}'
),
(
    'gacha_snow_globe', 'decor',
    '{"en":"Antarctic Snow Globe","ja":"南極スノードーム","ko":"남극 스노우볼","de":"Antarktis-Schneekugel","fr":"Boule à neige","es":"Bola de nieve","zh":"南极水晶球"}'::jsonb,
    '{"en":"Keepsake · Tiny snow-swirling globe for your cottage & journal.","ja":"記念品・粉雪が舞う南極スノードーム。","ko":"기념품 · 눈꽃이 흩날리는 남극 스노우볼.","de":"Andenken · Kleine Schneekugel für Iglu und Tagebuch.","fr":"Souvenir · Petite boule à neige pour ta cabane.","es":"Recuerdo · Pequeña bola de nieve para tu cabaña.","zh":"纪念摆件 · 飘着细雪的南极微缩水晶球。"}'::jsonb,
    'stk_item_gacha_globe', 0, 0, null, null,
    false, false, false, 1, 903, '{"slot":"keepsake","theme_tag":"aurora"}'
),
(
    'gacha_polaroid_aurora', 'decor',
    '{"en":"Aurora Polaroid Frame","ja":"オーロラチェキ枠","ko":"오로라 폴라로이드","de":"Polarlicht-Rahmen","fr":"Cadre Polaroid aurore","es":"Marco Polaroid aurora","zh":"极光拍立得相框"}'::jsonb,
    '{"en":"Keepsake · Rare aurora snapshot stand for cottage & journal.","ja":"記念品・オーロラを閉じ込めたチェキスタンド。","ko":"기념품 · 오로라 빛을 담은 폴라로이드 액자.","de":"Andenken · Polarlicht-Sofortbildrahmen.","fr":"Souvenir · Cadre photo instantané d''aurore.","es":"Recuerdo · Marco instantáneo de aurora polar.","zh":"纪念摆件 · 定格极光夜色的拍立得纪念相框。"}'::jsonb,
    'stk_item_gacha_frame', 0, 0, null, null,
    false, false, false, 1, 904, '{"slot":"keepsake","theme_tag":"aurora"}'
),
(
    'gacha_knit_hat', 'outfit',
    '{"en":"Cozy Knit Beanie","ja":"ぬくぬくニット帽","ko":"포근 니트 모자","de":"Gemütliche Strickmütze","fr":"Bonnet en tricot","es":"Gorro de punto","zh":"暖暖针织帽"}'::jsonb,
    '{"en":"Head slot · Rare gacha hand-knitted winter hat.","ja":"あたま枠・ガチャ限定の手編みニット帽。","ko":"머리 슬롯 · 가챠 한정 손뜨개 겨울 모자.","de":"Kopf-Slot · Seltene handgestrickte Gacha-Mütze.","fr":"Tête · Bonnet tricoté rare du Gacha.","es":"Cabeza · Gorro tejido raro de Gacha.","zh":"头饰 · 扭蛋限定的暖绒针织毛线帽。"}'::jsonb,
    'stk_outfit_head_knit', 0, 0, null, null,
    false, false, false, 1, 905, '{"slot":"head"}'
),
(
    'gacha_star_lantern', 'decor',
    '{"en":"Starlight Lantern","ja":"星あかりランタン","ko":"별빛 랜턴","de":"Sternenlaterne","fr":"Lanterne étoilée","es":"Farol estelar","zh":"星光小灯笼"}'::jsonb,
    '{"en":"Keepsake · Rare glowing lantern for your cottage & journal.","ja":"記念品・星あかりが灯る小さなランタン。","ko":"기념품 · 은은한 별빛이 켜지는 작은 랜턴.","de":"Andenken · Sanft leuchtende Sternenlaterne.","fr":"Souvenir · Lanterne étoilée à douce lueur.","es":"Recuerdo · Pequeño farol de luz estelar.","zh":"纪念摆件 · 点亮柔和星光的极地小提灯。"}'::jsonb,
    'stk_decor_slot_lantern', 0, 0, null, null,
    false, false, false, 1, 906, '{"slot":"keepsake","theme_tag":"aurora"}'
),
(
    'gacha_crown_penguin', 'outfit',
    '{"en":"Starry Penguin Crown","ja":"星空の王冠","ko":"별빛 펭귄 왕관","de":"Sternenkrone","fr":"Couronne étoilée","es":"Corona estelar","zh":"星空企鹅王冠"}'::jsonb,
    '{"en":"Head slot · Epic gacha crown dusted with polar starlight.","ja":"あたま枠・星くずが輝くエピック王冠。","ko":"머리 슬롯 · 별빛이 내려앉은 에픽 왕관.","de":"Kopf-Slot · Epische Krone mit Sternenglanz.","fr":"Tête · Couronne épique poussière d''étoiles.","es":"Cabeza · Corona épica con brillo estelar.","zh":"头饰 · 缀满南极星辉的史诗扭蛋小王冠。"}'::jsonb,
    'stk_item_gacha_crown', 0, 0, null, null,
    false, false, false, 1, 907, '{"slot":"head"}'
),
(
    'gacha_crystal_igloo', 'decor',
    '{"en":"Crystal Igloo Window","ja":"クリスタルイグルー窓","ko":"수정 이글루 창문","de":"Kristall-Iglu-Fenster","fr":"Fenêtre igloo cristal","es":"Ventana iglú cristal","zh":"水晶冰屋窗景"}'::jsonb,
    '{"en":"Window slot · Epic faceted ice window framing polar skies.","ja":"窓枠・氷の結晶が輝くエピック窓。","ko":"창문 슬롯 · 극지 하늘을 비추는 에픽 수정 창문.","de":"Fenster-Slot · Episches Kristallfenster.","fr":"Fenêtre · Hublot en cristal de glace épique.","es":"Ventana · Ventanal épico de cristal glaciar.","zh":"窗户 · 折射极光夜色的史诗水晶冰屋窗。"}'::jsonb,
    'stk_decor_window_crystal', 0, 0, null, null,
    false, false, false, 1, 908, '{"slot":"window","theme_tag":"aurora"}'
)
on conflict (id) do update set
    kind = excluded.kind,
    title_i18n = excluded.title_i18n,
    description_i18n = excluded.description_i18n,
    asset_key = excluded.asset_key,
    regular_price_fish = excluded.regular_price_fish,
    pro_price_fish = excluded.pro_price_fish,
    is_pro_exclusive = excluded.is_pro_exclusive,
    is_available = excluded.is_available,
    stackable = excluded.stackable,
    max_owned = excluded.max_owned,
    sort_order = excluded.sort_order,
    metadata_json = excluded.metadata_json;

-- Allow clients to read Gacha item definitions in shop_items while purchase_item still enforces is_available = true
drop policy if exists shop_items_read_available on public.shop_items;
create policy shop_items_read_available on public.shop_items
for select to anon, authenticated
using (is_available = true or id like 'gacha_%');

-- ============================================================
-- 2. Server-authoritative pull_gacha with companion Cottage/Wardrobe unlocks
-- ============================================================
create or replace function public.pull_gacha(
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_cost integer := 60;
    v_balance integer;
    v_roll integer;
    v_item_id text;
    v_rarity text;
    v_refund integer := 0;
    v_owned integer := 0;
    v_is_dup boolean := false;
    v_bonus_items text[] := array[]::text[];
    v_bonus_id text;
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

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    v_balance := public.apply_fish_delta(
        v_user_id, -v_cost, 'gacha_pull', p_idempotency_key, 'gacha_antarctic_box', 'gacha'
    );

    -- Weighted roll across 145 total weight (30+30+30+15+15+15+5+5)
    v_roll := floor(random() * 145)::integer;
    if v_roll < 30 then
        v_item_id := 'gacha_aurora_seal'; v_rarity := 'common';
    elsif v_roll < 60 then
        v_item_id := 'gacha_ice_tea'; v_rarity := 'common';
        v_bonus_items := array['food_cocoa'];
    elsif v_roll < 90 then
        v_item_id := 'gacha_snow_globe'; v_rarity := 'common';
        v_bonus_items := array['item_aurora_snow_charm'];
    elsif v_roll < 105 then
        v_item_id := 'gacha_polaroid_aurora'; v_rarity := 'rare';
    elsif v_roll < 120 then
        v_item_id := 'gacha_knit_hat'; v_rarity := 'rare';
        v_bonus_items := array['outfit_head_beanie'];
    elsif v_roll < 135 then
        v_item_id := 'gacha_star_lantern'; v_rarity := 'rare';
        v_bonus_items := array['decor_lamp_warm', 'outfit_hand_lantern'];
    elsif v_roll < 140 then
        v_item_id := 'gacha_crown_penguin'; v_rarity := 'epic';
        v_bonus_items := array['outfit_aura_star'];
    else
        v_item_id := 'gacha_crystal_igloo'; v_rarity := 'epic';
        v_bonus_items := array['decor_window_arch'];
    end if;

    select coalesce(quantity, 0) into v_owned
    from public.user_items
    where user_id = v_user_id and item_id = v_item_id;

    if coalesce(v_owned, 0) > 0 then
        v_is_dup := true;
        v_refund := case v_rarity
            when 'common' then 15
            when 'rare' then 18
            else 20
        end;
        v_balance := public.apply_fish_delta(
            v_user_id, v_refund, 'gacha_refund', p_idempotency_key || ':refund', v_item_id, 'duplicate'
        );
    else
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_item_id, 1)
        on conflict (user_id, item_id) do update
            set quantity = greatest(1, public.user_items.quantity);

        foreach v_bonus_id in array v_bonus_items loop
            if exists (select 1 from public.shop_items where id = v_bonus_id) then
                insert into public.user_items (user_id, item_id, quantity)
                values (v_user_id, v_bonus_id, 1)
                on conflict (user_id, item_id) do update
                    set quantity = case
                        when (select stackable from public.shop_items where id = v_bonus_id)
                        then public.user_items.quantity + 1
                        else greatest(1, public.user_items.quantity)
                    end;
            end if;
        end loop;

        if v_item_id = 'gacha_polaroid_aurora' and exists (
            select 1 from public.sticker_packs where id = 'a1000000-0000-4000-8000-000000000006'::uuid
        ) then
            insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
            values (v_user_id, 'a1000000-0000-4000-8000-000000000006'::uuid, 'gacha', 0)
            on conflict (user_id, pack_id) do nothing;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'pulled',
        'item_id', v_item_id,
        'rarity', v_rarity,
        'is_duplicate', v_is_dup,
        'refund_fish', v_refund,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.pull_gacha(text) from public, anon, authenticated;
grant execute on function public.pull_gacha(text) to authenticated;

-- ============================================================
-- 3. 1:1 Frontend-Backend Quests, Achievements & Reward Rules
-- ============================================================
insert into public.app_remote_config (config_key, config_value, description) values
(
    'reward_rules',
    '{
      "quest": {"amount": 15, "daily_cap": 45},
      "achievement": {"amount": 50, "daily_cap": 500},
      "friend_greeting": {"amount": 5, "daily_cap": 15},
      "adventure_return": {"amount": 20, "daily_cap": 60},
      "seasonal_event": {"amount": 20, "daily_cap": 100},
      "gacha_refund": {"amount": 15, "daily_cap": 120},
      "mood_jar": {"amount": 50, "daily_cap": 50},
      "return_gift": {"amount": 30, "daily_cap": 30}
    }'::jsonb,
    'Generic reward amounts and daily caps by reason'
),
(
    'quest_definitions',
    '[
      {
        "id": "write_journal",
        "title_i18n": {"en": "Write a journal entry today", "ja": "きょう1ページ書く", "ko": "오늘 일기 1편 쓰기", "de": "Heute einen Eintrag schreiben", "fr": "Écrire une page aujourd''hui", "es": "Escribir una entrada hoy", "zh": "今天写 1 篇日记"},
        "description_i18n": {"en": "Save any journal entry or quick mood check-in today.", "ja": "きょうの日記または10秒気分チェックを保存しよう。", "ko": "오늘 일기나 빠른 기분 기록을 저장하세요.", "de": "Speichere heute einen Eintrag oder Stimmungs-Check-in.", "fr": "Enregistre une page ou une humeur rapide aujourd''hui.", "es": "Guarda una entrada o estado rápido hoy.", "zh": "今天保存任意一篇手账或 10 秒快速打卡。"},
        "trigger_type": "write_journal",
        "target_count": 1,
        "reward_fish": 15,
        "is_active": true
      },
      {
        "id": "place_sticker",
        "title_i18n": {"en": "Decorate a page with a sticker", "ja": "ページにステッカーを貼る", "ko": "페이지에 스티커 붙이기", "de": "Seite mit Sticker verzieren", "fr": "Ajouter un sticker sur une page", "es": "Decorar con una pegatina", "zh": "在手账页贴 1 张贴纸"},
        "description_i18n": {"en": "Peel and place at least one sticker on today''s page.", "ja": "きょうのページにステッカーを1枚以上貼ろう。", "ko": "오늘 페이지에 스티커를 1장 이상 붙여보세요.", "de": "Klebe mindestens einen Sticker auf die heutige Seite.", "fr": "Ajoute au moins un sticker sur la page du jour.", "es": "Coloca al menos una pegatina en la página de hoy.", "zh": "在今天的手账页上贴至少 1 张贴纸。"},
        "trigger_type": "place_sticker",
        "target_count": 1,
        "reward_fish": 10,
        "is_active": true
      },
      {
        "id": "care_penguin",
        "title_i18n": {"en": "Feed or pet your penguin", "ja": "ペンギンにごはん・なでなで", "ko": "펭귄 돌봐주기", "de": "Pinguin füttern oder streicheln", "fr": "Nourrir ou caresser le pingouin", "es": "Alimentar o acariciar al pingüino", "zh": "喂食或摸摸小企鹅"},
        "description_i18n": {"en": "Visit the cottage to pet or feed your penguin today.", "ja": "小屋でペンギンをなでるかおやつをあげよう。", "ko": "오두막에서 펭귄을 쓰다듬거나 간식을 주세요.", "de": "Streichle oder füttere deinen Pinguin heute im Iglu.", "fr": "Caresse ou nourris ton pingouin au chalet aujourd''hui.", "es": "Acaricia o alimenta a tu pingüino hoy en la cabaña.", "zh": "今天去小屋摸摸或投喂一次小企鹅。"},
        "trigger_type": "care_penguin",
        "target_count": 1,
        "reward_fish": 15,
        "is_active": true
      },
      {
        "id": "mood_checkin",
        "title_i18n": {"en": "Log today''s mood", "ja": "きょうの気分を記録する", "ko": "오늘의 기분 기록하기", "de": "Heutige Stimmung festhalten", "fr": "Noter ton humeur du jour", "es": "Registrar tu estado de ánimo", "zh": "记录今天的心情"},
        "description_i18n": {"en": "Drop a mood sticker into your jar for today.", "ja": "きょうの気分ステッカーを瓶に入れよう。", "ko": "오늘의 기분 스티커를 유리병에 담아보세요.", "de": "Lege heute einen Stimmungssticker ins Glas.", "fr": "Glisse une humeur du jour dans ton bocal.", "es": "Guarda tu estado de ánimo de hoy en el frasco.", "zh": "记录今天的心情贴纸并投进心情罐。"},
        "trigger_type": "mood_checkin",
        "target_count": 1,
        "reward_fish": 10,
        "is_active": true
      },
      {
        "id": "extra_journal",
        "title_i18n": {"en": "Write a second note today", "ja": "きょう2つ目のメモを書く", "ko": "오늘 두 번째 기록 남기기", "de": "Zweite Notiz heute schreiben", "fr": "Écrire une deuxième note", "es": "Escribir una segunda nota", "zh": "今天再写 1 篇记录"},
        "description_i18n": {"en": "Save 2 journal entries on the same day.", "ja": "同じ日に2つの日記を保存しよう。", "ko": "오늘 하루 동안 기록 2개를 저장하세요.", "de": "Speichere heute 2 Einträge.", "fr": "Enregistre 2 notes aujourd''hui.", "es": "Guarda 2 entradas hoy.", "zh": "同一天内保存 2 篇手账记录。"},
        "trigger_type": "extra_journal",
        "target_count": 2,
        "reward_fish": 15,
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
        "title_i18n": {"en": "First Page", "ja": "はじめの一歩", "ko": "첫 페이지", "de": "Erste Seite", "fr": "Première page", "es": "Primera página", "zh": "第一页"},
        "description_i18n": {"en": "Write your very first journal entry.", "ja": "はじめての日記を書こう。", "ko": "첫 번째 일기를 작성하세요.", "de": "Schreibe deinen ersten Eintrag.", "fr": "Écris ta toute première page.", "es": "Escribe tu primera entrada.", "zh": "写下你的第一篇手账。"},
        "badge_asset_key": "stk_ach_first_page",
        "threshold": 1,
        "reward_fish": 20,
        "is_active": true
      },
      {
        "id": "ten_pages",
        "metric": "total_entries",
        "title_i18n": {"en": "Cozy Habit", "ja": "10ページの思い出", "ko": "10편의 기록", "de": "10 Seiten", "fr": "10 pages", "es": "10 páginas", "zh": "十页日记"},
        "description_i18n": {"en": "Save 10 journal entries.", "ja": "日記を10件保存しよう。", "ko": "일기 10편을 저장하세요.", "de": "Speichere 10 Einträge.", "fr": "Enregistre 10 pages.", "es": "Guarda 10 entradas.", "zh": "累计保存 10 篇手账。"},
        "badge_asset_key": "stk_ach_ten_pages",
        "threshold": 10,
        "reward_fish": 50,
        "is_active": true
      },
      {
        "id": "fifty_pages",
        "metric": "total_entries",
        "title_i18n": {"en": "Paper Keeper", "ja": "50ページの物語", "ko": "50편의 이야기", "de": "50 Seiten", "fr": "50 pages", "es": "50 páginas", "zh": "五十页故事"},
        "description_i18n": {"en": "Save 50 journal entries.", "ja": "日記を50件保存しよう。", "ko": "일기 50편을 저장하세요.", "de": "Speichere 50 Einträge.", "fr": "Enregistre 50 pages.", "es": "Guarda 50 entradas.", "zh": "累计保存 50 篇手账。"},
        "badge_asset_key": "stk_ach_fifty_pages",
        "threshold": 50,
        "reward_fish": 150,
        "is_active": true
      },
      {
        "id": "hundred_pages",
        "metric": "total_entries",
        "title_i18n": {"en": "Penguin Chronicler", "ja": "100ページの旅", "ko": "100편의 여정", "de": "100 Seiten", "fr": "100 pages", "es": "100 páginas", "zh": "百页手账家"},
        "description_i18n": {"en": "Save 100 journal entries.", "ja": "日記を100件保存しよう。", "ko": "일기 100편을 저장하세요.", "de": "Speichere 100 Einträge.", "fr": "Enregistre 100 pages.", "es": "Guarda 100 entradas.", "zh": "累计保存 100 篇手账。"},
        "badge_asset_key": "stk_ach_hundred_pages",
        "threshold": 100,
        "reward_fish": 300,
        "is_active": true
      },
      {
        "id": "five_moods",
        "metric": "unique_moods",
        "title_i18n": {"en": "Mood Collector", "ja": "5つの気分", "ko": "5가지 기분", "de": "5 Stimmungen", "fr": "5 humeurs", "es": "5 emociones", "zh": "五彩心情"},
        "description_i18n": {"en": "Use 5 different mood stickers.", "ja": "5種類の気分ステッカーを使おう。", "ko": "5가지 다른 기분 스티커를 사용하세요.", "de": "Nutze 5 verschiedene Stimmungen.", "fr": "Utilise 5 humeurs différentes.", "es": "Usa 5 estados distintos.", "zh": "收集并使用 5 种不同心情贴纸。"},
        "badge_asset_key": "stk_ach_five_moods",
        "threshold": 5,
        "reward_fish": 30,
        "is_active": true
      },
      {
        "id": "streak_7",
        "metric": "streak_days",
        "title_i18n": {"en": "7-Day Flame", "ja": "7日連続", "ko": "7일 연속", "de": "7-Tage-Serie", "fr": "Série de 7 jours", "es": "Racha de 7 días", "zh": "七日连胜"},
        "description_i18n": {"en": "Keep a 7-day writing streak.", "ja": "7日連続で日記を続けよう。", "ko": "7일 연속 일기를 이어가세요.", "de": "Halte eine 7-Tage-Serie.", "fr": "Tiens une série de 7 jours.", "es": "Mantén 7 días seguidos.", "zh": "达成连续 7 天写作连胜。"},
        "badge_asset_key": "stk_ach_streak_7",
        "threshold": 7,
        "reward_fish": 50,
        "is_active": true
      },
      {
        "id": "streak_30",
        "metric": "streak_days",
        "title_i18n": {"en": "Winter Legend", "ja": "30日連続", "ko": "30일 연속", "de": "30-Tage-Serie", "fr": "Série de 30 jours", "es": "Racha de 30 días", "zh": "三十日传奇"},
        "description_i18n": {"en": "Keep a 30-day writing streak.", "ja": "30日連続で日記を続けよう。", "ko": "30일 연속 일기를 이어가세요.", "de": "Halte eine 30-Tage-Serie.", "fr": "Tiens une série de 30 jours.", "es": "Mantén 30 días seguidos.", "zh": "达成连续 30 天写作连胜。"},
        "badge_asset_key": "stk_ach_streak_30",
        "threshold": 30,
        "reward_fish": 150,
        "is_active": true
      },
      {
        "id": "night_owl",
        "metric": "midnight_entry",
        "title_i18n": {"en": "Night Owl Penguin", "ja": "夜ふかしペンギン", "ko": "올빼미 펭귄", "de": "Nachteule", "fr": "Oiseau de nuit", "es": "Búho nocturno", "zh": "夜猫子企鹅"},
        "description_i18n": {"en": "Write a page after midnight.", "ja": "深夜0時〜5時に日記を書こう。", "ko": "자정 이후에 일기를 작성하세요.", "de": "Schreibe nach Mitternacht.", "fr": "Écris après minuit.", "es": "Escribe después de medianoche.", "zh": "在午夜 0 点至 5 点之间写一次手账。"},
        "badge_asset_key": "stk_ach_night_owl",
        "threshold": 1,
        "reward_fish": 25,
        "is_active": true
      },
      {
        "id": "collector",
        "metric": "owned_collection",
        "title_i18n": {"en": "Cottage Collector", "ja": "コレクター", "ko": "수집가", "de": "Sammler", "fr": "Collectionneur", "es": "Coleccionista", "zh": "小屋收藏家"},
        "description_i18n": {"en": "Own 5 packs or shop items.", "ja": "パックやアイテムを5つ集めよう。", "ko": "팩이나 아이템을 5개 모으세요.", "de": "Besitze 5 Pakete oder Items.", "fr": "Possède 5 packs ou objets.", "es": "Ten 5 paquetes u objetos.", "zh": "拥有 5 件商店物品或贴纸包。"},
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

-- Upgrade claim_reward so quest & achievement claims grant exact configured reward_fish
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

    -- Milestone achievements are one-time per (user_id, ref_id)
    if p_reason = 'achievement' and p_ref_id is not null and exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id and reason_type = 'achievement' and ref_id = p_ref_id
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
-- 4. Admin Analytics Server-Side Aggregation RPC (No Row-Limit Truncation)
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
    v_total_events_7d bigint := 0;
    v_event_counts jsonb := '[]'::jsonb;
    v_ledger_by_reason jsonb := '[]'::jsonb;
    v_pack_sales jsonb := '[]'::jsonb;
begin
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

    return jsonb_build_object(
        'total_users', v_total_users,
        'pro_users', v_pro_users,
        'total_fish_circulation', v_total_fish,
        'total_pack_purchases', v_total_pack_purchases,
        'total_events_7d', v_total_events_7d,
        'event_counts', v_event_counts,
        'ledger_by_reason', v_ledger_by_reason,
        'pack_sales', v_pack_sales
    );
end;
$$;

revoke all on function public.service_analytics_overview() from public, anon, authenticated;
grant execute on function public.service_analytics_overview() to service_role;
