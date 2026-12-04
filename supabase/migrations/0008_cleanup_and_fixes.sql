-- PeelPage 0008: Cleanup legacy Minimalist Mode column & permissions
-- User Decision 2: Remove historical app_mode column and update column-level grants.

alter table if exists public.user_profiles
    drop column if exists app_mode;

alter table if exists public.profiles
    drop column if exists app_mode;

revoke update on public.user_profiles from authenticated;
grant update (locale, last_active_at, apple_sub) on public.user_profiles to authenticated;
