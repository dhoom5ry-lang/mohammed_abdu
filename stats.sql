-- الإحصائيات — الصقه كاملًا في SQL Editor واضغط Run
create table if not exists public.events (
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('visit', 'play', 'login')),
  song_id text check (char_length(song_id) <= 80),
  visitor text check (char_length(visitor) <= 64),
  user_id uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists events_time_idx on public.events (created_at);
create index if not exists events_kind_idx on public.events (kind, song_id);
create index if not exists events_user_idx on public.events (user_id);

alter table public.events enable row level security;
drop policy if exists events_insert on public.events;
drop policy if exists events_read on public.events;
create policy events_insert on public.events for insert to anon, authenticated
  with check (user_id is null or user_id = auth.uid());
create policy events_read on public.events for select to authenticated using (public.is_admin());
grant insert on public.events to anon, authenticated;
grant select on public.events to authenticated;

create or replace function public.admin_stats() returns jsonb
language plpgsql stable security definer set search_path = public, auth as $$
declare
  r jsonb;
  today date := (now() at time zone 'Asia/Riyadh')::date;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  select jsonb_build_object(
    'visits', (select count(*) from events where kind = 'visit'),
    'visitsToday', (select count(*) from events where kind = 'visit' and (created_at at time zone 'Asia/Riyadh')::date = today),
    'visits7', (select count(*) from events where kind = 'visit' and (created_at at time zone 'Asia/Riyadh')::date > today - 7),
    'visitors', (select count(distinct visitor) from events where kind = 'visit'),
    'visitorsToday', (select count(distinct visitor) from events where kind = 'visit' and (created_at at time zone 'Asia/Riyadh')::date = today),
    'plays', (select count(*) from events where kind = 'play'),
    'playsToday', (select count(*) from events where kind = 'play' and (created_at at time zone 'Asia/Riyadh')::date = today),
    'users', (select count(*) from auth.users),
    'comments', (select count(*) from comments),
    'daily', (select coalesce(jsonb_agg(jsonb_build_object('d', d, 'v', v, 'p', p) order by d), '[]'::jsonb) from (
        select g::date as d,
          count(e.id) filter (where e.kind = 'visit') as v,
          count(e.id) filter (where e.kind = 'play') as p
        from generate_series(today - 13, today, interval '1 day') g
        left join events e on (e.created_at at time zone 'Asia/Riyadh')::date = g::date
        group by g) x),
    'top', (select coalesce(jsonb_agg(jsonb_build_object('id', song_id, 'n', n) order by n desc), '[]'::jsonb) from (
        select song_id, count(*) as n from events
        where kind = 'play' and song_id is not null
        group by song_id order by n desc limit 15) t),
    'people', (select coalesce(jsonb_agg(u order by (u->>'visits')::int desc, u->>'created' desc), '[]'::jsonb) from (
        select jsonb_build_object(
          'email', a.email,
          'name', a.raw_user_meta_data->>'name',
          'created', a.created_at,
          'lastLogin', a.last_sign_in_at,
          'lastSeen', (select max(created_at) from events e where e.user_id = a.id),
          'visits', (select count(*) from events e where e.user_id = a.id and e.kind in ('visit', 'login')),
          'plays', (select count(*) from events e where e.user_id = a.id and e.kind = 'play'),
          'comments', (select count(*) from comments c where c.user_id = a.id)
        ) as u from auth.users a) z),
    'recent', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'song', song_id, 'name', name, 'body', body, 'at', created_at) order by created_at desc), '[]'::jsonb) from (
        select * from comments order by created_at desc limit 20) c)
  ) into r;
  return r;
end $$;
revoke all on function public.admin_stats() from public, anon;
grant execute on function public.admin_stats() to authenticated;
