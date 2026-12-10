-- لوحة الإدارة: الدفعة الثانية — الصقه كاملًا في SQL Editor واضغط Run
alter table public.events add column if not exists device text check (char_length(device) <= 20);
alter table public.events add column if not exists ref text check (char_length(ref) <= 40);
alter table public.comments add column if not exists pinned boolean not null default false;

create table if not exists public.bans (
  user_id uuid primary key,
  email text,
  created_at timestamptz not null default now()
);
alter table public.bans enable row level security;
drop policy if exists bans_admin on public.bans;
create policy bans_admin on public.bans for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant select, insert, delete on public.bans to authenticated;

create or replace function public.is_banned() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.bans where user_id = auth.uid())
$$;
grant execute on function public.is_banned() to authenticated;

drop policy if exists comments_insert on public.comments;
create policy comments_insert on public.comments for insert to authenticated
  with check (user_id = auth.uid() and not public.is_banned());
drop policy if exists comments_update on public.comments;
create policy comments_update on public.comments for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
grant update on public.comments to authenticated;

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
    'online', (select count(distinct visitor) from events where created_at > now() - interval '30 minutes'),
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
    'hours', (select coalesce(jsonb_agg(n order by h), '[]'::jsonb) from (
        select h, (select count(*) from events e where e.kind = 'visit' and e.created_at > now() - interval '30 days'
                   and extract(hour from e.created_at at time zone 'Asia/Riyadh') = h) as n
        from generate_series(0, 23) h) y),
    'devices', (select coalesce(jsonb_object_agg(k, n), '{}'::jsonb) from (
        select coalesce(device, 'other') as k, count(*) as n from events where kind = 'visit' group by 1) d),
    'refs', (select coalesce(jsonb_object_agg(k, n), '{}'::jsonb) from (
        select coalesce(ref, 'direct') as k, count(*) as n from events where kind = 'visit' group by 1) f),
    'top', (select coalesce(jsonb_agg(jsonb_build_object('id', song_id, 'n', n) order by n desc), '[]'::jsonb) from (
        select song_id, count(*) as n from events
        where kind = 'play' and song_id is not null
        group by song_id order by n desc limit 15) t),
    'people', (select coalesce(jsonb_agg(u order by (u->>'visits')::int desc, u->>'created' desc), '[]'::jsonb) from (
        select jsonb_build_object(
          'id', a.id,
          'email', a.email,
          'name', a.raw_user_meta_data->>'name',
          'created', a.created_at,
          'lastLogin', a.last_sign_in_at,
          'lastSeen', (select max(created_at) from events e where e.user_id = a.id),
          'visits', (select count(*) from events e where e.user_id = a.id and e.kind in ('visit', 'login')),
          'plays', (select count(*) from events e where e.user_id = a.id and e.kind = 'play'),
          'comments', (select count(*) from comments c where c.user_id = a.id),
          'banned', exists (select 1 from bans b where b.user_id = a.id)
        ) as u from auth.users a) z),
    'recent', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'song', song_id, 'name', name, 'body', body, 'at', created_at) order by created_at desc), '[]'::jsonb) from (
        select * from comments order by created_at desc limit 20) c)
  ) into r;
  return r;
end $$;
revoke all on function public.admin_stats() from public, anon;
grant execute on function public.admin_stats() to authenticated;
