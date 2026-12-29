-- Ensure PeelPage storage bucket exists on fresh database initialization.
-- Role passwords are synchronized idempotently by scripts/bootstrap-vm.sh.
do $$
begin
  if exists (
    select 1
    from information_schema.tables
    where table_schema = 'storage' and table_name = 'buckets'
  ) then
    insert into storage.buckets (id, name, public)
    values ('stickers', 'stickers', true)
    on conflict (id) do update set public = true;
  end if;
end $$;
