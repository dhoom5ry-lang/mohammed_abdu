-- التعليقات وحسابات المستخدمين — الصقه كاملًا في SQL Editor واضغط Run
create table if not exists public.comments (
  id bigint generated always as identity primary key,
  song_id text not null,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  body text not null check (char_length(btrim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists comments_song_idx on public.comments (song_id, created_at desc);

alter table public.comments enable row level security;
drop policy if exists comments_read on public.comments;
drop policy if exists comments_insert on public.comments;
drop policy if exists comments_delete on public.comments;
create policy comments_read on public.comments for select using (true);
create policy comments_insert on public.comments for insert to authenticated with check (user_id = auth.uid());
create policy comments_delete on public.comments for delete to authenticated using (user_id = auth.uid() or public.is_admin());
grant select on public.comments to anon, authenticated;
grant insert, delete on public.comments to authenticated;

-- منع الإزعاج: تعليق واحد كل ١٥ ثانية لكل مستخدم
create or replace function public.comments_rate() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.comments where user_id = new.user_id and created_at > now() - interval '15 seconds') then
    raise exception 'rate_limited';
  end if;
  return new;
end $$;
drop trigger if exists comments_rate on public.comments;
create trigger comments_rate before insert on public.comments for each row execute function public.comments_rate();
