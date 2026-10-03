-- Protection de la table de synchronisation : un accès n'est donné que si
-- l'application envoie le bon code de synchronisation (en-tête x-sync-id).
alter table public.sync_blobs enable row level security;

do $$
declare p record;
begin
  for p in select policyname from pg_policies
           where schemaname = 'public' and tablename = 'sync_blobs'
  loop
    execute format('drop policy %I on public.sync_blobs', p.policyname);
  end loop;
end $$;

create policy "acces par code de synchro" on public.sync_blobs
  for all to anon, authenticated
  using (
    length(sync_id::text) >= 20
    and sync_id::text = coalesce((current_setting('request.headers', true))::json ->> 'x-sync-id', '')
  )
  with check (
    length(sync_id::text) >= 20
    and sync_id::text = coalesce((current_setting('request.headers', true))::json ->> 'x-sync-id', '')
  );
