-- PeelPage 0009: Production catalog sync, storage bucket, gacha_refund rule, and zero fake active events.

-- 1. Upsert complete 7-language shop_items catalog (penguin food, outfits, progress items, cottage decor & bundles)
insert into public.shop_items (
    id, kind, title_i18n, description_i18n, asset_key,
    regular_price_fish, pro_price_fish, sale_price_fish, sale_until,
    is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json
) values
(
    'food_dried_fish', 'food',
    '{"en":"Dried Anchovy","ja":"煮干しおやつ","ko":"말린 멸치","de":"Getrocknete Sardelle","fr":"Anchois séché","es":"Anchoa seca","zh":"香酥小鱼干"}'::jsonb,
    '{"en":"A crisp bite-sized snack. +20 hunger, +10 affection.","ja":"カリッと軽いおやつ。おなか+20、なかよし+10。","ko":"바삭한 한입 간식. 배고픔+20, 애정+10.","de":"Ein knuspriger Snack. +20 Hunger, +10 Zuneigung.","fr":"Une petite bouchée croquante. +20 faim, +10 affection.","es":"Un bocadito crujiente. +20 hambre, +10 cariño.","zh":"酥脆一口小零食。饱腹+20，亲密度+10。"}'::jsonb,
    'stk_food_dried_fish', 10, 8, null, null,
    false, true, true, null, 10, '{"hunger_gain":20,"affection_gain":10,"pose":"eating","line_key":"penguin.feed.line.dried_fish"}'
),
(
    'food_cocoa', 'food',
    '{"en":"Warm Cocoa","ja":"ホットココア","ko":"따뜻한 코코아","de":"Warmer Kakao","fr":"Chocolat chaud","es":"Cacao caliente","zh":"热可可"}'::jsonb,
    '{"en":"Steaming mug with a tiny marshmallow. +25 hunger, +18 affection.","ja":"マシュマロ浮かぶ温かいココア。おなか+25、なかよし+18。","ko":"마시멜로가 동동 뜬 코코아. 배고픔+25, 애정+18.","de":"Dampfende Tasse mit Marshmallow. +25 Hunger, +18 Zuneigung.","fr":"Tasse fumante avec guimauve. +25 faim, +18 affection.","es":"Taza humeante con nube dulce. +25 hambre, +18 cariño.","zh":"飘着棉花糖的热可可。饱腹+25，亲密度+18。"}'::jsonb,
    'stk_food_cocoa', 20, 15, null, null,
    false, true, true, null, 20, '{"hunger_gain":25,"affection_gain":18,"pose":"happy","line_key":"penguin.feed.line.cocoa"}'
),
(
    'food_berry_tart', 'food',
    '{"en":"Polar Berry Tart","ja":"極地ベリータルト","ko":"극지 베리 타르트","de":"Polarbeerentarte","fr":"Tartelette aux baies","es":"Tartaleta polar","zh":"极地浆果挞"}'::jsonb,
    '{"en":"Sweet baked tartlet. +35 hunger, +22 affection.","ja":"甘酸っぱい焼きタルト。おなか+35、なかよし+22。","ko":"달콤한 베리 타르트. 배고픔+35, 애정+22.","de":"Süßes Beerentörtchen. +35 Hunger, +22 Zuneigung.","fr":"Douce tartelette dorée. +35 faim, +22 affection.","es":"Dulce tartaleta horneada. +35 hambre, +22 cariño.","zh":"香甜浆果小挞。饱腹+35，亲密度+22。"}'::jsonb,
    'stk_food_berry_tart', 30, 20, null, null,
    false, true, true, null, 30, '{"hunger_gain":35,"affection_gain":22,"pose":"cheer","line_key":"penguin.feed.line.berry_tart"}'
),
(
    'food_salmon', 'food',
    '{"en":"Salmon Sashimi","ja":"サーモンお刺身","ko":"연어 사시미","de":"Lachssashimi","fr":"Sashimi de saumon","es":"Sashimi de salmón","zh":"三文鱼刺身"}'::jsonb,
    '{"en":"A penguin''s favorite feast! +45 hunger, +30 affection.","ja":"ペンギンの大好物！おなか+45、なかよし+30。","ko":"펭귄이 가장 좋아하는 특식! 배고픔+45, 애정+30.","de":"Das Lieblingsfestmahl! +45 Hunger, +30 Zuneigung.","fr":"Son festin préféré ! +45 faim, +30 affection.","es":"¡Su festín favorito! +45 hambre, +30 cariño.","zh":"小企鹅最爱的盛宴！饱腹+45，亲密度+30。"}'::jsonb,
    'stk_food_salmon', 40, 28, null, null,
    false, true, true, null, 40, '{"hunger_gain":45,"affection_gain":30,"pose":"happy","line_key":"penguin.feed.line.salmon"}'
),
(
    'outfit_head_bow', 'outfit',
    '{"en":"Lavender Ribbon Bow","ja":"ラベンダーリボン","ko":"라벤더 리본","de":"Lavendelschleife","fr":"Ruban lavande","es":"Lazo lavanda","zh":"薰衣草蝴蝶结"}'::jsonb,
    '{"en":"Head slot · Soft pastel bow.","ja":"あたま枠・やさしい色のリボン。","ko":"머리 슬롯 · 파스텔 리본.","de":"Kopf-Slot · Pastellschleife.","fr":"Tête · Ruban pastel doux.","es":"Cabeza · Lazo pastel suave.","zh":"头饰 · 温柔薰衣草蝴蝶结。"}'::jsonb,
    'stk_outfit_head_bow', 80, 50, null, null,
    false, true, false, 1, 110, '{"slot":"head"}'
),
(
    'outfit_head_beanie', 'outfit',
    '{"en":"Cozy Knit Beanie","ja":"ぽかぽかニット帽","ko":"포근한 비니","de":"Kuschelige Mütze","fr":"Bonnet tricoté","es":"Gorro tejido","zh":"暖暖针织帽"}'::jsonb,
    '{"en":"Head slot · Hand-knitted winter beanie.","ja":"あたま枠・手編みのニット帽。","ko":"머리 슬롯 · 손뜨개 겨울 비니.","de":"Kopf-Slot · Handgestrickte Mütze.","fr":"Tête · Bonnet tricoté d''hiver.","es":"Cabeza · Gorro de lana cálido.","zh":"头饰 · 手工针织冬日毛线帽。"}'::jsonb,
    'stk_outfit_head_beanie', 140, 95, null, null,
    false, true, false, 1, 120, '{"slot":"head"}'
),
(
    'outfit_neck_sage', 'outfit',
    '{"en":"Sage Knit Scarf","ja":"セージの手編みマフラー","ko":"세이지 손뜨개 목도리","de":"Salbei-Strickschal","fr":"Écharpe tricotée sauge","es":"Bufanda tejida salvia","zh":"鼠尾草针织围巾"}'::jsonb,
    '{"en":"Neck slot · Pip''s signature cozy sage wool scarf.","ja":"くび枠・お気に入りのセージ色ウールマフラー。","ko":"목 슬롯 · 포근한 세이지 울 목도리.","de":"Hals-Slot · Kuscheliger Salbei-Wollschal.","fr":"Cou · Douce écharpe en laine sauge.","es":"Cuello · Suave bufanda de lana salvia.","zh":"颈饰 · 小企鹅最爱的暖呼呼鼠尾草绿毛线围巾。"}'::jsonb,
    'stk_outfit_neck_sage', 0, 0, null, null,
    false, true, false, 1, 125, '{"slot":"neck"}'
),
(
    'outfit_neck_scarf', 'outfit',
    '{"en":"Coral Knit Scarf","ja":"コーラルマフラー","ko":"코랄 목도리","de":"Korallenschal","fr":"Écharpe corail","es":"Bufanda coral","zh":"珊瑚绒围巾"}'::jsonb,
    '{"en":"Neck slot · Warm coral-tinted scarf.","ja":"くび枠・あたたかいマフラー。","ko":"목 슬롯 · 따뜻한 코랄 목도리.","de":"Hals-Slot · Warmer Korallenschal.","fr":"Cou · Écharpe chaude corail.","es":"Cuello · Bufanda cálida coral.","zh":"颈饰 · 暖呼呼珊瑚色围巾。"}'::jsonb,
    'stk_outfit_neck_scarf', 90, 60, null, null,
    false, true, false, 1, 130, '{"slot":"neck"}'
),
(
    'outfit_neck_bell', 'outfit',
    '{"en":"Golden Jingle Bell","ja":"きんの鈴リボン","ko":"황금 방울 목걸이","de":"Goldenes Glöckchen","fr":"Grelot doré","es":"Cascabel dorado","zh":"金色小铃铛"}'::jsonb,
    '{"en":"Neck slot · Rings softly when hopping.","ja":"くび枠・歩くとちりん♪","ko":"목 슬롯 · 걸을 때마다 딸랑거려요.","de":"Hals-Slot · Klingelt leise beim Hüpfen.","fr":"Cou · Tinte doucement en marchant.","es":"Cuello · Suena suave al saltar.","zh":"颈饰 · 蹦跳时会轻轻响。"}'::jsonb,
    'stk_outfit_neck_bell', 120, 80, null, null,
    false, true, false, 1, 140, '{"slot":"neck"}'
),
(
    'outfit_body_sweater', 'outfit',
    '{"en":"Sage Cable Sweater","ja":"セージのセーター","ko":"세이지 니트 스웨터","de":"Salbei-Strickpullover","fr":"Pull torsadé sauge","es":"Suéter tejido salvia","zh":"鼠尾草麻花毛衣"}'::jsonb,
    '{"en":"Body slot · Cozy knitted sweater.","ja":"からだ枠・ゆったりセーター。","ko":"몸통 슬롯 · 포근한 니트 스웨터.","de":"Körper-Slot · Gemütlicher Pullover.","fr":"Corps · Pull en maille douillet.","es":"Cuerpo · Suéter cómodo.","zh":"服饰 · 温柔鼠尾草绿毛衣。"}'::jsonb,
    'stk_outfit_body_sweater', 180, 120, null, null,
    false, true, false, 1, 150, '{"slot":"body"}'
),
(
    'outfit_body_raincoat', 'outfit',
    '{"en":"Butter Raincoat","ja":"バター色のレインコート","ko":"버터빛 우비","de":"Buttergelber Regenmantel","fr":"Imperméable beurre","es":"Chubasquero mantequilla","zh":"奶油黄小雨衣"}'::jsonb,
    '{"en":"Body slot · Ready for snowy or rainy days.","ja":"からだ枠・雨の日も雪の日も安心。","ko":"몸통 슬롯 · 비 오는 날도 끄떡없어요.","de":"Körper-Slot · Bereit für Regen und Schnee.","fr":"Corps · Parfait sous la pluie ou la neige.","es":"Cuerpo · Listo para días de lluvia.","zh":"服饰 · 下雨下雪都不怕。"}'::jsonb,
    'stk_outfit_body_raincoat', 220, 150, null, null,
    false, true, false, 1, 160, '{"slot":"body"}'
),
(
    'outfit_hand_pencil', 'outfit',
    '{"en":"Tiny Sketch Pencil","ja":"ちいさな色鉛筆","ko":"작은 색연필","de":"Kleiner Zeichenstift","fr":"Petit crayon","es":"Lápiz pequeño","zh":"迷你小铅笔"}'::jsonb,
    '{"en":"Hand slot · Loves journaling beside you.","ja":"もちもの枠・いっしょにメモを書くよ。","ko":"손 슬롯 · 옆에서 함께 일기를 적어요.","de":"Hand-Slot · Schreibt gern neben dir.","fr":"Main · Adore écrire à tes côtés.","es":"Mano · Le encanta escribir contigo.","zh":"手持 · 陪你一起记笔记的小铅笔。"}'::jsonb,
    'stk_outfit_hand_pencil', 110, 75, null, null,
    false, true, false, 1, 170, '{"slot":"hand"}'
),
(
    'outfit_hand_lantern', 'outfit',
    '{"en":"Polar Paper Lantern","ja":"極地の紙ランタン","ko":"극지 종이 등불","de":"Polar-Papierlaterne","fr":"Lanterne polaire","es":"Farolillo polar","zh":"极地小灯笼"}'::jsonb,
    '{"en":"Hand slot · Warm glow for late-night pages.","ja":"もちもの枠・夜の手帳をやさしく照らす。","ko":"손 슬롯 · 밤 일기를 은은하게 밝혀요.","de":"Hand-Slot · Warmes Licht für späte Seiten.","fr":"Main · Douce lueur pour écrire la nuit.","es":"Mano · Luz cálida para páginas nocturnas.","zh":"手持 · 照亮深夜手账的暖光灯笼。"}'::jsonb,
    'stk_outfit_hand_lantern', 160, 110, null, null,
    false, true, false, 1, 180, '{"slot":"hand"}'
),
(
    'outfit_aura_star', 'outfit',
    '{"en":"Twinkle Star Aura","ja":"きらきら星オーラ","ko":"반짝 별 아우라","de":"Funkelstern-Aura","fr":"Aura d''étoiles","es":"Aura de estrellas","zh":"闪闪星光环"}'::jsonb,
    '{"en":"Aura slot · Soft golden sparkles.","ja":"オーラ枠・やさしい星のきらめき。","ko":"아우라 슬롯 · 부드러운 금빛 별빛.","de":"Aura-Slot · Sanftes goldenes Funkeln.","fr":"Aura · Douces étincelles dorées.","es":"Aura · Destellos dorados suaves.","zh":"光环 · 柔和金色小星星。"}'::jsonb,
    'stk_outfit_aura_star', 200, 135, null, null,
    false, true, false, 1, 190, '{"slot":"aura"}'
),
(
    'outfit_aura_snow', 'outfit',
    '{"en":"Snowflake Aura","ja":"雪の結晶オーラ","ko":"눈꽃 아우라","de":"Schneeflocken-Aura","fr":"Aura flocons","es":"Aura de nieve","zh":"雪花光环"}'::jsonb,
    '{"en":"Aura slot · Gentle drifting snow.","ja":"オーラ枠・ひらひら舞う雪。","ko":"아우라 슬롯 · 살랑이는 눈꽃.","de":"Aura-Slot · Leise rieselnder Schnee.","fr":"Aura · Flocons légers autour de toi.","es":"Aura · Copos de nieve suaves.","zh":"光环 · 轻柔飘落的雪花。"}'::jsonb,
    'stk_outfit_aura_snow', 240, 160, null, null,
    false, true, false, 1, 200, '{"slot":"aura"}'
),
(
    'item_streak_freeze', 'consumable',
    '{"en":"Ice Streak Freeze","ja":"氷の連続記録フリーズ","ko":"얼음 연속 기록 보호권","de":"Eis-Serienschutz","fr":"Glaçon de série","es":"Hielo protector de racha","zh":"冰块冻结卡"}'::jsonb,
    '{"en":"Automatically protects your writing streak if you miss a day. Hold up to 2.","ja":"書き忘れた日に自動で連続記録を守ります（最大2個）。","ko":"하루 쉬어도 연속 기록을 자동으로 지켜줍니다 (최대 2개).","de":"Schützt deine Serie automatisch an einem verpassten Tag (max. 2).","fr":"Protège automatiquement ta série un jour manqué (max 2).","es":"Protege tu racha automáticamente si faltas un día (máx. 2).","zh":"漏写一天时自动保护你的连胜，最多持有 2 张。"}'::jsonb,
    'stk_item_streak_freeze', 50, 50, null, null,
    false, true, true, 2, 10, '{}'
),
(
    'gacha_antarctic_box', 'gacha',
    '{"en":"Antarctic Mystery Box","ja":"南極ガチャボックス","ko":"남극 가챠 박스","de":"Antarktis-Überraschungsbox","fr":"Boîte mystère antarctique","es":"Caja misteriosa antártica","zh":"南极扭蛋盲盒"}'::jsonb,
    '{"en":"Pull a limited sticker, outfit, or decor. Duplicates refund 15–20 fish.","ja":"限定アイテムをランダムで1つ獲得。重複時は15〜20小魚を返還。","ko":"한정 아이템을 랜덤으로 뽑습니다. 중복 시 15~20 물고기 환급.","de":"Ziehe ein limitiertes Item. Duplikate erstatten 15–20 Fische.","fr":"Tire un objet limité. Les doublons remboursent 15–20 poissons.","es":"Consigue un artículo limitado. Duplicados devuelven 15–20 peces.","zh":"随机抽取限定贴纸、装扮或装饰。重复抽取返还 15–20 小鱼干。"}'::jsonb,
    'stk_item_gacha_box', 60, 60, null, null,
    false, true, true, null, 20, '{}'
),
(
    'pro_monthly_gift_item', 'decor',
    '{"en":"Starlight Monthly Charm","ja":"今月の星あかりチャーム","ko":"이달의 별빛 참","de":"Monatlicher Sternenanhänger","fr":"Breloque étoilée du mois","es":"Amuleto estelar del mes","zh":"月度星光挂饰"}'::jsonb,
    '{"en":"Monthly Pro keepsake for your penguin''s cottage.","ja":"Pro会員向けの月替わり記念アイテム。","ko":"Pro 회원을 위한 이달의 기념 장식.","de":"Monatliches Pro-Andenken für das Iglu.","fr":"Souvenir mensuel Pro pour le cottage.","es":"Recuerdo mensual Pro para la casita.","zh":"Pro 会员每月限定免费领取的小屋纪念挂饰。"}'::jsonb,
    'stk_item_pro_monthly_gift', 0, 0, null, null,
    true, true, true, null, 30, '{}'
),
(
    'item_aurora_snow_charm', 'decor',
    '{"en":"Aurora Snow Charm","ja":"オーロラ雪チャーム","ko":"오로라 눈꽃 참","de":"Polarlicht-Schneeschmuck","fr":"Breloque neige aurore","es":"Amuleto nieve aurora","zh":"极光雪花挂件"}'::jsonb,
    '{"en":"Limited-time seasonal charm for your penguin''s shelf.","ja":"期間限定セールの季節チャーム。","ko":"기간 한정 세일 시즌 장식.","de":"Zeitlich begrenzter Saison-Schmuck im Angebot.","fr":"Décoration saisonnière en promotion limitée.","es":"Adorno de temporada en oferta por tiempo limitado.","zh":"限时小鱼干特惠的季节小屋挂件。"}'::jsonb,
    'stk_decor_slot_aurora_charm', 180, 120, 90, '2026-12-31T23:59:59Z'::timestamptz,
    false, true, false, 1, 40, '{}'
),
(
    'decor_wallpaper_aurora', 'decor',
    '{"en":"Aurora Night Wallpaper","zh":"极光夜色壁纸","ja":"オーロラ壁紙","ko":"오로라 벽지","de":"Polarlicht-Tapete","fr":"Papier peint Aurore","es":"Papel tapiz Aurora"}'::jsonb,
    '{"en":"Soft pastel ribbons drifting across the cottage walls.","zh":"温柔的粉紫极光流动在小屋墙面上。","ja":"やさしいオーロラが揺れる壁紙。","ko":"부드러운 오로라가 감도는 벽지.","de":"Sanfte Polarlichter an der Wand.","fr":"Douces aurores boréales sur les murs.","es":"Suaves auroras en la pared."}'::jsonb,
    'stk_decor_wallpaper_aurora', 240, 160, null, null,
    false, true, false, 1, 301, '{"slot":"wallpaper","theme_tag":"aurora"}'
),
(
    'decor_wallpaper_cozy_wood', 'decor',
    '{"en":"Cozy Cream Paneling","zh":"暖奶油木饰墙","ja":"クリーム木壁","ko":"크림 우드 벽지","de":"Creme-Holzvertäfelung","fr":"Boiserie crème","es":"Panel de madera crema"}'::jsonb,
    '{"en":"Warm cream and sage wainscoting for quiet journaling.","zh":"温暖奶油与鼠尾草绿的木质护墙板。","ja":"あたたかなクリーム色の木壁。","ko":"따뜻한 크림 톤 원목 벽지.","de":"Warme Creme-Holzwand.","fr":"Boiserie chaleureuse crème et sauge.","es":"Panel cálido color crema."}'::jsonb,
    'stk_decor_wallpaper_cozy_wood', 180, 120, null, null,
    false, true, false, 1, 302, '{"slot":"wallpaper","theme_tag":"hygge"}'
),
(
    'decor_floor_ice', 'decor',
    '{"en":"Glacier Tile Floor","zh":"冰川浅蓝地板","ja":"氷河タイル床","ko":"빙하 타일 바닥","de":"Gletscherfliesen","fr":"Sol carreaux glacier","es":"Suelo glaciar"}'::jsonb,
    '{"en":"Smooth pale glacier tiles that shimmer gently.","zh":"泛着柔光的浅蓝冰川方砖。","ja":"ほのかに輝く氷河の床。","ko":"은은하게 빛나는 빙하 바닥.","de":"Sanft schimmernde Eisfliesen.","fr":"Carreaux glacier doux.","es":"Baldosas de glaciar suaves."}'::jsonb,
    'stk_decor_floor_ice', 140, 90, null, null,
    false, true, false, 1, 303, '{"slot":"floor","theme_tag":"aurora"}'
),
(
    'decor_floor_oak', 'decor',
    '{"en":"Honey Oak Floor","zh":"蜂蜜橡木地板","ja":"ハニーオーク床","ko":"허니 오크 바닥","de":"Honig-Eichenboden","fr":"Parquet chêne miel","es":"Suelo roble miel"}'::jsonb,
    '{"en":"Toasty oak planks that warm up snowy evenings.","zh":"让雪夜小屋瞬间暖融融的橡木地板。","ja":"ぬくもりのあるオークの床。","ko":"포근한 오크 원목 바닥.","de":"Warmer Eichenholzboden.","fr":"Parquet chaleureux en chêne.","es":"Tarima cálida de roble."}'::jsonb,
    'stk_decor_floor_oak', 160, 110, null, null,
    false, true, false, 1, 304, '{"slot":"floor","theme_tag":"hygge"}'
),
(
    'decor_window_arch', 'decor',
    '{"en":"Arched Sky Window","zh":"拱形观景窗","ja":"アーチ窓","ko":"아치형 창문","de":"Bogenfenster","fr":"Fenêtre cintrée","es":"Ventana en arco"}'::jsonb,
    '{"en":"Frames the live sky, aurora, and snowfall outside.","zh":"把窗外的昼夜天光与雪景框成一幅画。","ja":"空や雪景色を映すアーチ窓。","ko":"바깥 하늘과 눈을 담는 아치형 창.","de":"Zeigt Himmel und Schnee draußen.","fr":"Encadre le ciel et la neige.","es":"Enmarca el cielo y la nieve."}'::jsonb,
    'stk_decor_window_arch', 220, 150, null, null,
    false, true, false, 1, 305, '{"slot":"window","theme_tag":"aurora"}'
),
(
    'decor_window_porthole', 'decor',
    '{"en":"Brass Porthole Window","zh":"黄铜舷窗","ja":"丸い真鍮窓","ko":"황동 둥근 창","de":"Messing-Bullauge","fr":"Hublot en laiton","es":"Ojo de buey"}'::jsonb,
    '{"en":"A cozy explorer porthole overlooking Antarctica.","zh":"像极地探险船一样的圆圆黄铜舷窗。","ja":"南極を望む丸い探検窓。","ko":"남극을 내다보는 둥근 탐험 창.","de":"Gemütliches Entdecker-Bullauge.","fr":"Hublot d''explorateur polaire.","es":"Ventana redonda de explorador."}'::jsonb,
    'stk_decor_window_porthole', 260, 170, null, null,
    false, true, false, 1, 306, '{"slot":"window","theme_tag":"hygge"}'
),
(
    'decor_rug_cream', 'decor',
    '{"en":"Woven Cream Rug","zh":"奶油编织地毯","ja":"クリームラグ","ko":"크림 러그","de":"Gewebter Teppich","fr":"Tapis tissé crème","es":"Alfombra tejida crema"}'::jsonb,
    '{"en":"Soft oval rug right under your penguin''s feet.","zh":"踩上去软绵绵的椭圆编织地毯。","ja":"ふわふわの丸いラグ。","ko":"폭신한 크림색 원형 러그.","de":"Weicher ovaler Teppich.","fr":"Doux tapis ovale.","es":"Suave alfombra ovalada."}'::jsonb,
    'stk_decor_rug_cream', 90, 60, null, null,
    false, true, false, 1, 307, '{"slot":"rug","theme_tag":"hygge"}'
),
(
    'decor_desk_birch', 'decor',
    '{"en":"Birch Writing Desk","zh":"白桦手账书桌","ja":"白樺の机","ko":"자작나무 책상","de":"Birkenschreibtisch","fr":"Bureau en bouleau","es":"Escritorio de abedul"}'::jsonb,
    '{"en":"A tidy little desk for fountain pens and postcards.","zh":"摆满钢笔和明信片的小巧白桦书桌。","ja":"ペンと葉書を置く小さな机。","ko":"만년필과 엽서를 두는 작은 책상.","de":"Kleiner Schreibtisch für Postkarten.","fr":"Petit bureau pour vos cartes postales.","es":"Pequeño escritorio para postales."}'::jsonb,
    'stk_decor_desk_birch', 200, 140, null, null,
    false, true, false, 1, 308, '{"slot":"desk","theme_tag":"hygge"}'
),
(
    'decor_lamp_warm', 'decor',
    '{"en":"Warm Table Lamp","zh":"暖光小台灯","ja":"あたたかいランプ","ko":"따뜻한 탁상 스탠드","de":"Warme Tischlampe","fr":"Lampe de chevet douce","es":"Lámpara cálida"}'::jsonb,
    '{"en":"Casts a gentle honey glow after sunset.","zh":"天黑后自动点亮温柔的琥珀光晕。","ja":"夜にやさしく灯るランプ。","ko":"밤이 되면 은은하게 켜지는 조명.","de":"Leuchtet abends sanft.","fr":"Diffuse une lumière dorée le soir.","es":"Ilumina suavemente al anochecer."}'::jsonb,
    'stk_decor_lamp_warm', 120, 80, null, null,
    false, true, false, 1, 309, '{"slot":"lamp","theme_tag":"aurora"}'
),
(
    'decor_plant_fern', 'decor',
    '{"en":"Potted Frost Fern","zh":"霜叶小蕨盆栽","ja":"シダの鉢植え","ko":"작은 고사리 화분","de":"Topffarn","fr":"Fougère en pot","es":"Helecho en maceta"}'::jsonb,
    '{"en":"A cheerful touch of sage green in the corner.","zh":"给角落增添一抹清新鼠尾草绿。","ja":"お部屋に彩りを添える観葉植物。","ko":"방 구석에 생기를 더하는 화분.","de":"Frisches Grün für die Ecke.","fr":"Une touche de verdure apaisante.","es":"Un toque verde para tu rincón."}'::jsonb,
    'stk_decor_plant_fern', 80, 60, null, null,
    false, true, false, 1, 310, '{"slot":"plant","theme_tag":"hygge"}'
),
(
    'decor_shelf_jar', 'decor',
    '{"en":"Mood Jar Display Shelf","zh":"心情罐陈列架","ja":"ムード瓶の棚","ko":"감정 병 선반","de":"Stimmungsglas-Regal","fr":"Étagère à bocaux","es":"Estante de frascos"}'::jsonb,
    '{"en":"Showcases miniature mood jars and travel keepsakes.","zh":"把迷你心情罐和南极纪念品摆在墙上。","ja":"思い出の瓶を飾る棚。","ko":"감정 병과 기념품을 진열하는 선반.","de":"Präsentiert Erinnerungsgläser.","fr":"Expose vos bocaux d''humeur.","es":"Muestra tus frascos de ánimo."}'::jsonb,
    'stk_decor_shelf_jar', 520, 360, null, null,
    false, true, false, 1, 311, '{"slot":"shelf","theme_tag":"aurora"}'
),
(
    'bundle_aurora_cottage', 'bundle',
    '{"en":"Aurora Cottage Set","zh":"极光小屋主题套装","ja":"オーロラコテージセット","ko":"오로라 오두막 세트","de":"Polarlicht-Hütten-Set","fr":"Pack Chalet Aurore","es":"Set Cabaña Aurora"}'::jsonb,
    '{"en":"Complete set: Aurora Wallpaper, Glacier Floor, Arched Window, Warm Lamp & Shelf.","zh":"整套包含极光壁纸、冰川地板、拱形窗、暖光台灯与陈列架。","ja":"オーロラ壁紙・床・窓・ランプ・棚のフルセット。","ko":"오로라 벽지, 바닥, 창문, 조명, 선반 풀세트.","de":"Komplettset mit Tapete, Boden, Fenster, Lampe & Regal.","fr":"Ensemble complet chalet aurore.","es":"Conjunto completo Cabaña Aurora."}'::jsonb,
    'stk_decor_wallpaper_aurora', 980, 800, null, null,
    false, true, false, 1, 320, '{"item_ids":["decor_wallpaper_aurora","decor_floor_ice","decor_window_arch","decor_lamp_warm","decor_shelf_jar"],"theme_tag":"aurora"}'
),
(
    'bundle_woodland_hygge', 'bundle',
    '{"en":"Hygge Cabin Set","zh":"暖木小屋主题套装","ja":"ヒュッゲキャビンセット","ko":"휘게 오두막 세트","de":"Hygge-Hütten-Set","fr":"Pack Cabane Hygge","es":"Set Cabaña Hygge"}'::jsonb,
    '{"en":"Complete set: Cream Paneling, Honey Oak Floor, Porthole, Cream Rug, Birch Desk & Fern.","zh":"整套包含木饰墙、橡木地板、黄铜舷窗、编织地毯、白桦书桌与小蕨盆栽。","ja":"木壁・オーク床・丸窓・ラグ・机・鉢植えのセット。","ko":"원목 벽지, 오크 바닥, 둥근 창, 러그, 책상, 화분 세트.","de":"Gemütliches Holz-Komplettset.","fr":"Ensemble complet cabane chaleureuse.","es":"Conjunto completo Cabaña Hygge."}'::jsonb,
    'stk_decor_wallpaper_cozy_wood', 880, 800, null, null,
    false, true, false, 1, 321, '{"item_ids":["decor_wallpaper_cozy_wood","decor_floor_oak","decor_window_porthole","decor_rug_cream","decor_desk_birch","decor_plant_fern"],"theme_tag":"hygge"}'
)
on conflict (id) do update set
    kind = excluded.kind,
    title_i18n = excluded.title_i18n,
    description_i18n = excluded.description_i18n,
    asset_key = excluded.asset_key,
    regular_price_fish = excluded.regular_price_fish,
    pro_price_fish = excluded.pro_price_fish,
    sale_price_fish = excluded.sale_price_fish,
    sale_until = excluded.sale_until,
    is_pro_exclusive = excluded.is_pro_exclusive,
    is_available = excluded.is_available,
    stackable = excluded.stackable,
    max_owned = excluded.max_owned,
    sort_order = excluded.sort_order,
    metadata_json = excluded.metadata_json;

-- 2. Ensure reward_rules includes gacha_refund alongside all production reward reasons
update public.app_remote_config
set config_value = coalesce(config_value, '{}'::jsonb) || '{"gacha_refund": {"amount": 15, "daily_cap": 120}}'::jsonb
where config_key = 'reward_rules';

-- 3. Align achievement_definitions badge_asset_key with bundled iOS artwork
insert into public.app_remote_config (config_key, config_value, description) values
('achievement_definitions', '[{"id":"first_page","title_i18n":{"en":"First Page","zh":"第一页手账"},"description_i18n":{"en":"Save your very first journal entry","zh":"写下并保存你的第一篇手账"},"badge_asset_key":"stk_ach_first_page","threshold":1,"reward_fish":20,"is_active":true},{"id":"ten_pages","title_i18n":{"en":"First Ten Pages","zh":"最初的十页"},"description_i18n":{"en":"Write 10 journal entries","zh":"累计写下 10 篇手账"},"badge_asset_key":"stk_ach_ten_pages","threshold":10,"reward_fish":50,"is_active":true},{"id":"fifty_pages","title_i18n":{"en":"Cozy Chronicler","zh":"温暖记录者"},"description_i18n":{"en":"Write 50 journal entries","zh":"累计写下 50 篇手账"},"badge_asset_key":"stk_ach_fifty_pages","threshold":50,"reward_fish":150,"is_active":true},{"id":"hundred_pages","title_i18n":{"en":"Hundred-Page Keeper","zh":"百页珍藏家"},"description_i18n":{"en":"Write 100 journal entries","zh":"累计写下 100 篇手账"},"badge_asset_key":"stk_ach_hundred_pages","threshold":100,"reward_fish":300,"is_active":true},{"id":"five_moods","title_i18n":{"en":"Mood Explorer","zh":"情绪收集家"},"description_i18n":{"en":"Record 5 distinct mood stickers","zh":"记录 5 种不同的心情贴纸"},"badge_asset_key":"stk_ach_five_moods","threshold":5,"reward_fish":30,"is_active":true},{"id":"streak_7","title_i18n":{"en":"7-Day Warm Streak","zh":"连续记录 7 天"},"description_i18n":{"en":"Keep a 7-day journaling streak","zh":"达成 7 天连续手账记录"},"badge_asset_key":"stk_ach_streak_7","threshold":7,"reward_fish":50,"is_active":true},{"id":"streak_30","title_i18n":{"en":"30-Day Polar Companion","zh":"连续记录 30 天"},"description_i18n":{"en":"Keep a 30-day journaling streak","zh":"达成 30 天连续手账记录"},"badge_asset_key":"stk_ach_streak_30","threshold":30,"reward_fish":150,"is_active":true},{"id":"night_owl","title_i18n":{"en":"Quiet Night Owl","zh":"深夜静思者"},"description_i18n":{"en":"Write a late-night page after midnight","zh":"在午夜后写下一篇安静的夜读手账"},"badge_asset_key":"stk_ach_night_owl","threshold":1,"reward_fish":25,"is_active":true},{"id":"collector","title_i18n":{"en":"Cottage Collector","zh":"南极收藏家"},"description_i18n":{"en":"Own 5 sticker packs or cottage items","zh":"拥有 5 件贴纸包或小屋好物"},"badge_asset_key":"stk_ach_collector","threshold":5,"reward_fish":40,"is_active":true}]'::jsonb, 'Milestone achievement definitions')
on conflict (config_key) do update set config_value = excluded.config_value, updated_at = now();

-- 4. Keep sample seasonal event inactive by default until operator explicitly activates it in Admin
update public.seasonal_events set is_active = false where id = 'evt_aurora_lantern_s1';

-- 5. Provision public stickers storage bucket for Admin pack cover uploads
insert into storage.buckets (id, name, public)
values ('stickers', 'stickers', true)
on conflict (id) do update set public = true;

drop policy if exists stickers_public_read on storage.objects;
create policy stickers_public_read on storage.objects
for select to public using (bucket_id = 'stickers');

-- Grant full table & sequence access to service_role for Next.js Admin dashboard
grant usage on schema public to anon, authenticated, service_role;
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant all on sequences to service_role;

-- Allow public catalog/config/announcement/template reads for anon as well as authenticated
grant select on
    public.sticker_packs,
    public.sticker_items,
    public.shop_items,
    public.seasonal_events,
    public.announcements,
    public.templates,
    public.app_remote_config
to anon, authenticated;

drop policy if exists packs_read_published on public.sticker_packs;
create policy packs_read_published on public.sticker_packs
for select to anon, authenticated
using (
    status = 'published'
    and (available_from is null or available_from <= now())
    and (available_until is null or available_until >= now())
);

drop policy if exists items_read_published on public.sticker_items;
create policy items_read_published on public.sticker_items
for select to anon, authenticated
using (exists (
    select 1 from public.sticker_packs p
    where p.id = pack_id and p.status = 'published'
));

drop policy if exists shop_items_read_available on public.shop_items;
create policy shop_items_read_available on public.shop_items
for select to anon, authenticated
using (is_available = true);

drop policy if exists seasonal_events_read_active on public.seasonal_events;
create policy seasonal_events_read_active on public.seasonal_events
for select to anon, authenticated
using (is_active = true);

drop policy if exists announcements_read on public.announcements;
create policy announcements_read on public.announcements
for select to anon, authenticated
using (is_active = true);

drop policy if exists templates_read on public.templates;
create policy templates_read on public.templates
for select to anon, authenticated
using (is_active = true);

drop policy if exists config_read on public.app_remote_config;
create policy config_read on public.app_remote_config
for select to anon, authenticated
using (
    config_key in ('economy_rules', 'paywall_config', 'reward_rules', 'quest_definitions', 'achievement_definitions')
);

grant insert on public.analytics_events to authenticated;
