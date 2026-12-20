-- Rebalance Pro catalog pricing to a consistent 25% member discount.
-- Exclusive member-only items remain free and are intentionally excluded.
update public.sticker_packs
set pro_price_fish = greatest(1, round(regular_price_fish * 0.75)::int)
where regular_price_fish > 0
  and pro_price_fish > 0
  and not is_pro_exclusive;

update public.shop_items
set pro_price_fish = greatest(1, round(regular_price_fish * 0.75)::int)
where regular_price_fish > 0
  and pro_price_fish > 0
  and not is_pro_exclusive;

-- Explicit catalog assignments keep local contract parsers and SQL clients aligned.
update public.sticker_packs set pro_price_fish = 0 where slug = 'mood_basics';
update public.sticker_packs set pro_price_fish = 0 where slug = 'polar_bakery';
update public.sticker_packs set pro_price_fish = 225 where slug = 'cozy_winter';
update public.sticker_packs set pro_price_fish = 225 where slug = 'daily_life';
update public.sticker_packs set pro_price_fish = 180 where slug = 'starry_camp';
update public.sticker_packs set pro_price_fish = 195 where slug = 'pressed_botanicals';
update public.sticker_packs set pro_price_fish = 165 where slug = 'rainy_window';
update public.sticker_packs set pro_price_fish = 210 where slug = 'glacier_post';
update public.sticker_packs set pro_price_fish = 0 where slug = 'pro_scarf_club';
update public.sticker_packs set pro_price_fish = 195 where slug = 'ocean_friends';
update public.sticker_packs set pro_price_fish = 0 where slug = 'cozy_craft_desk';
update public.sticker_packs set pro_price_fish = 90 where slug = 'sage_washi';
update public.sticker_packs set pro_price_fish = 120 where slug = 'floral_washi_tapes';
update public.sticker_packs set pro_price_fish = 38 where slug = 'cream_frames';
update public.sticker_packs set pro_price_fish = 135 where slug = 'vintage_photo_frames';
update public.shop_items set pro_price_fish = 8 where id = 'food_dried_fish';
update public.shop_items set pro_price_fish = 15 where id = 'food_cocoa';
update public.shop_items set pro_price_fish = 23 where id = 'food_berry_tart';
update public.shop_items set pro_price_fish = 30 where id = 'food_salmon';
update public.shop_items set pro_price_fish = 19 where id = 'food_shrimp_tempura';
update public.shop_items set pro_price_fish = 17 where id = 'food_matcha_latte';
update public.shop_items set pro_price_fish = 24 where id = 'food_honey_pancake';
update public.shop_items set pro_price_fish = 14 where id = 'food_onigiri_salmon';
update public.shop_items set pro_price_fish = 26 where id = 'food_strawberry_cake';
update public.shop_items set pro_price_fish = 29 where id = 'food_clam_chowder';
update public.shop_items set pro_price_fish = 12 where id = 'food_taiyaki';
update public.shop_items set pro_price_fish = 15 where id = 'food_caramel_pudding';
update public.shop_items set pro_price_fish = 21 where id = 'food_sardine_toast';
update public.shop_items set pro_price_fish = 38 where id = 'outfit_head_bow';
update public.shop_items set pro_price_fish = 105 where id = 'outfit_head_beanie';
update public.shop_items set pro_price_fish = 98 where id = 'outfit_head_beret';
update public.shop_items set pro_price_fish = 90 where id = 'outfit_head_earmuffs';
update public.shop_items set pro_price_fish = 113 where id = 'outfit_head_flower_crown';
update public.shop_items set pro_price_fish = 0 where id = 'outfit_neck_sage';
update public.shop_items set pro_price_fish = 68 where id = 'outfit_neck_scarf';
update public.shop_items set pro_price_fish = 90 where id = 'outfit_neck_bell';
update public.shop_items set pro_price_fish = 71 where id = 'outfit_neck_bowtie';
update public.shop_items set pro_price_fish = 120 where id = 'outfit_neck_camera';
update public.shop_items set pro_price_fish = 135 where id = 'outfit_body_sweater';
update public.shop_items set pro_price_fish = 165 where id = 'outfit_body_raincoat';
update public.shop_items set pro_price_fish = 150 where id = 'outfit_body_cardigan';
update public.shop_items set pro_price_fish = 158 where id = 'outfit_body_overalls';
update public.shop_items set pro_price_fish = 83 where id = 'outfit_hand_pencil';
update public.shop_items set pro_price_fish = 120 where id = 'outfit_hand_lantern';
update public.shop_items set pro_price_fish = 94 where id = 'outfit_hand_teacup';
update public.shop_items set pro_price_fish = 150 where id = 'outfit_aura_star';
update public.shop_items set pro_price_fish = 180 where id = 'outfit_aura_snow';
update public.shop_items set pro_price_fish = 173 where id = 'outfit_aura_petals';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_aurora_seal';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_ice_tea';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_snow_globe';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_polaroid_aurora';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_knit_hat';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_star_lantern';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_crown_penguin';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_crystal_igloo';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_igloo_teapot';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_aurora_muffin';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_wooden_sled';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_message_bottle';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_sailor_collar';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_music_carousel';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_celestial_orrery';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_aurora_wings';
update public.shop_items set pro_price_fish = 38 where id = 'item_streak_freeze';
update public.shop_items set pro_price_fish = 19 where id = 'item_adventure_compass';
update public.shop_items set pro_price_fish = 41 where id = 'item_energy_bento';
update public.shop_items set pro_price_fish = 36 where id = 'item_gacha_voucher';
update public.shop_items set pro_price_fish = 49 where id = 'item_affection_musicbox';
update public.shop_items set pro_price_fish = 45 where id = 'gacha_antarctic_box';
update public.shop_items set pro_price_fish = 0 where id = 'pro_monthly_gift_item';
update public.shop_items set pro_price_fish = 135 where id = 'item_aurora_snow_charm';
update public.shop_items set pro_price_fish = 259 where id = 'bundle_artist_pip';
update public.shop_items set pro_price_fish = 285 where id = 'bundle_explorer_pip';
update public.shop_items set pro_price_fish = 64 where id = 'bundle_afternoon_tea';
update public.shop_items set pro_price_fish = 180 where id = 'decor_wallpaper_aurora';
update public.shop_items set pro_price_fish = 135 where id = 'decor_wallpaper_cozy_wood';
update public.shop_items set pro_price_fish = 105 where id = 'decor_floor_ice';
update public.shop_items set pro_price_fish = 120 where id = 'decor_floor_oak';
update public.shop_items set pro_price_fish = 165 where id = 'decor_window_arch';
update public.shop_items set pro_price_fish = 195 where id = 'decor_window_porthole';
update public.shop_items set pro_price_fish = 68 where id = 'decor_rug_cream';
update public.shop_items set pro_price_fish = 150 where id = 'decor_desk_birch';
update public.shop_items set pro_price_fish = 90 where id = 'decor_lamp_warm';
update public.shop_items set pro_price_fish = 60 where id = 'decor_plant_fern';
update public.shop_items set pro_price_fish = 210 where id = 'decor_shelf_jar';
update public.shop_items set pro_price_fish = 165 where id = 'decor_wallpaper_sage';
update public.shop_items set pro_price_fish = 128 where id = 'decor_floor_terracotta';
update public.shop_items set pro_price_fish = 188 where id = 'decor_window_stained';
update public.shop_items set pro_price_fish = 98 where id = 'decor_rug_starry';
update public.shop_items set pro_price_fish = 173 where id = 'decor_desk_walnut';
update public.shop_items set pro_price_fish = 113 where id = 'decor_lamp_lantern';
update public.shop_items set pro_price_fish = 75 where id = 'decor_plant_lavender';
update public.shop_items set pro_price_fish = 158 where id = 'decor_keepsake_gramophone';
update public.shop_items set pro_price_fish = 210 where id = 'decor_shelf_books';
update public.shop_items set pro_price_fish = 585 where id = 'bundle_aurora_cottage';
update public.shop_items set pro_price_fish = 566 where id = 'bundle_woodland_hygge';
update public.shop_items set pro_price_fish = 645 where id = 'bundle_sage_conservatory';
update public.shop_items set pro_price_fish = 285 where id = 'bundle_starlight_nook';
