-- My card game: database setup.
-- Paste this whole file into Supabase > SQL Editor and press Run. Safe to run again.
-- The tables are closed to the public. The app only uses the functions below,
-- and each function checks who is asking.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null check (username ~ '^[A-Za-z0-9_]{3,20}$'),
  created_at timestamptz not null default now()
);
create unique index if not exists profiles_username_key on public.profiles (lower(username));

create table if not exists public.games (
  id uuid primary key,
  code text not null unique,
  owner uuid references auth.users(id) on delete set null,
  data jsonb not null,
  status text not null default 'active' check (status in ('active', 'finished')),
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists games_owner_idx on public.games (owner);

create table if not exists public.game_players (
  game_id uuid not null references public.games(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  primary key (game_id, user_id)
);
create index if not exists game_players_user_idx on public.game_players (user_id);

alter table public.profiles enable row level security;
alter table public.games enable row level security;
alter table public.game_players enable row level security;
revoke all on public.profiles, public.games, public.game_players from anon, authenticated;

-- Make a profile whenever someone signs up.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, username) values (new.id, new.raw_user_meta_data ->> 'username');
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.username_available(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.profiles where lower(username) = lower(p_name));
$$;

create or replace function public.my_username() returns text
language sql stable security definer set search_path = '' as $$
  select username from public.profiles where id = auth.uid();
$$;

-- Find people to add to a game, by the start of their username.
create or replace function public.search_players(p_query text)
returns table (id uuid, username text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.username from public.profiles p
  where auth.uid() is not null
    and length(p_query) >= 2
    and starts_with(lower(p.username), lower(p_query))
  order by length(p.username), p.username
  limit 6;
$$;

-- Create or update a game. Only the scorekeeper who made it can change it.
create or replace function public.save_game(p_id uuid, p_data jsonb, p_status text, p_version int)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  g public.games;
  n int;
  start_cards int;
  new_code text;
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
begin
  if me is null then raise exception 'Sign in to share a game'; end if;
  if octet_length(p_data::text) > 200000 then raise exception 'Game is too large'; end if;
  n := jsonb_array_length(p_data -> 'players');
  if n is null or n < 2 or n > 10 then raise exception 'A game needs 2 to 10 players'; end if;
  start_cards := least(7, 51 / n);
  if (p_data ->> 'start')::int is distinct from start_cards then raise exception 'Wrong number of cards'; end if;
  if jsonb_array_length(p_data -> 'hands') > n * start_cards then raise exception 'Too many hands'; end if;
  -- Every finished hand must account for every trick.
  if exists (
    select 1 from jsonb_array_elements(p_data -> 'hands') with ordinality h(v, i)
    where jsonb_array_length(h.v -> 'bids') is distinct from n
       or jsonb_array_length(h.v -> 'tricks') is distinct from n
       or (select sum(t::int) from jsonb_array_elements_text(h.v -> 'tricks') t)
          is distinct from (start_cards - ((h.i - 1) % start_cards))
  ) then raise exception 'A hand does not add up'; end if;

  select * into g from public.games where id = p_id for update;
  if not found then
    for attempt in 1..10 loop
      select string_agg(substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1), '')
        into new_code from generate_series(1, 6);
      exit when not exists (select 1 from public.games where code = new_code);
    end loop;
    insert into public.games (id, code, owner, data, status)
      values (p_id, new_code, me, p_data, p_status) returning * into g;
  else
    if g.owner is distinct from me then raise exception 'Only the scorekeeper can change this game'; end if;
    if g.version <> p_version then
      return jsonb_build_object('conflict', true, 'code', g.code, 'data', g.data,
                                'status', g.status, 'version', g.version);
    end if;
    update public.games set data = p_data, status = p_status, version = version + 1, updated_at = now()
      where id = p_id returning * into g;
  end if;

  delete from public.game_players where game_id = p_id;
  insert into public.game_players (game_id, user_id)
    select p_id, p.id from public.profiles p
    where p.id::text in (select x ->> 'userId' from jsonb_array_elements(p_data -> 'players') x);
  return jsonb_build_object('code', g.code, 'version', g.version);
end $$;

-- Watch a game by invite code. No account needed.
create or replace function public.get_game(p_code text, p_known int default 0) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when g.version = p_known then jsonb_build_object('unchanged', true)
    else jsonb_build_object('id', g.id, 'code', g.code, 'data', g.data, 'status', g.status,
      'version', g.version, 'is_owner', coalesce(g.owner = auth.uid(), false), 'created_at', g.created_at) end
  from public.games g where g.code = upper(p_code);
$$;

-- Every game I played in or kept score for.
create or replace function public.my_games() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'code', g.code, 'data', g.data,
      'status', g.status, 'version', g.version, 'is_owner', coalesce(g.owner = auth.uid(), false),
      'created_at', g.created_at) order by g.created_at desc), '[]'::jsonb)
  from public.games g
  where auth.uid() is not null and (g.owner = auth.uid()
    or exists (select 1 from public.game_players gp where gp.game_id = g.id and gp.user_id = auth.uid()));
$$;

create or replace function public.delete_game(p_id uuid) returns void
language sql security definer set search_path = '' as $$
  delete from public.games where id = p_id and owner = auth.uid();
$$;

revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.username_available(text), public.get_game(text, int) to anon, authenticated;
grant execute on function public.my_username(), public.search_players(text),
  public.save_game(uuid, jsonb, text, int), public.my_games(), public.delete_game(uuid) to authenticated;
