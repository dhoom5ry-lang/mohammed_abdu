-- الاقتراحات وطلبات الأغاني — الصقه كاملًا في SQL Editor واضغط Run
create table if not exists public.suggestions (
  id bigint generated always as identity primary key,
  kind text not null default 'suggest' check (kind in ('suggest', 'request')),
  body text not null check (char_length(btrim(body)) between 2 and 600),
  name text check (char_length(name) <= 40),
  email text check (char_length(email) <= 120),
  user_id uuid not null default auth.uid(),
  done boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.suggestions enable row level security;
drop policy if exists sg_insert on public.suggestions;
drop policy if exists sg_admin on public.suggestions;
create policy sg_insert on public.suggestions for insert to authenticated with check (user_id = auth.uid());
create policy sg_admin on public.suggestions for all to authenticated using (public.is_admin()) with check (public.is_admin());
grant insert, select, update, delete on public.suggestions to authenticated;

create or replace function public.suggestions_rate() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.suggestions where user_id = new.user_id and created_at > now() - interval '60 seconds') then
    raise exception 'rate_limited';
  end if;
  return new;
end $$;
drop trigger if exists suggestions_rate on public.suggestions;
create trigger suggestions_rate before insert on public.suggestions for each row execute function public.suggestions_rate();
