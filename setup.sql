-- إعداد موقع محمد عبده — الصقه كاملًا في SQL Editor واضغط Run

create table if not exists public.docs (
  path text primary key,
  col text not null,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
create index if not exists docs_col_idx on public.docs (col);

create or replace function public.is_admin() returns boolean
language sql stable as $$
  select lower(coalesce(auth.jwt() ->> 'email', '')) = 'dhoom5ry@gmail.com'
$$;

alter table public.docs enable row level security;
drop policy if exists docs_read on public.docs;
drop policy if exists docs_insert on public.docs;
drop policy if exists docs_update on public.docs;
drop policy if exists docs_delete on public.docs;
create policy docs_read on public.docs for select
  using (public.is_admin() or split_part(path, '/', 1) not in ('drafts', 'versions', 'log', 'secure'));
create policy docs_insert on public.docs for insert to authenticated with check (public.is_admin());
create policy docs_update on public.docs for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy docs_delete on public.docs for delete to authenticated using (public.is_admin());
grant select on public.docs to anon, authenticated;
grant insert, update, delete on public.docs to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.docs;
exception when others then null; end $$;

insert into storage.buckets (id, name, public, file_size_limit)
values ('media', 'media', true, 52428800)
on conflict (id) do update set public = true;

drop policy if exists media_read on storage.objects;
drop policy if exists media_insert on storage.objects;
drop policy if exists media_update on storage.objects;
drop policy if exists media_delete on storage.objects;
create policy media_read on storage.objects for select using (bucket_id = 'media');
create policy media_insert on storage.objects for insert to authenticated with check (bucket_id = 'media' and public.is_admin());
create policy media_update on storage.objects for update to authenticated using (bucket_id = 'media' and public.is_admin());
create policy media_delete on storage.objects for delete to authenticated using (bucket_id = 'media' and public.is_admin());
