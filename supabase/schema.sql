-- Hứng quà Noel (Tiktak) · database schema and API on Supabase (Postgres 17).
-- Shares the Supabase project with the anniversary minigame and the GPCN survey. Safe to re-run.
--
-- Data lives in the "hqn" schema, which the API does not expose and the public roles cannot
-- use. The game and the BTC page only call the public.hqn_* SECURITY DEFINER functions below.
--
-- How an event works: BTC opens the game for one site, guests scan the QR code (it carries the
-- site and the entry code), each guest plays once, BTC ends the game and reads the Top 3. Each
-- "round" is one event; starting a new round leaves the old scores out of the board.
--
-- NOTE: the minigame's schema.sql revokes execute on every function in public. If it is re-run,
-- re-run this file afterwards to restore the grants at the bottom.

create schema if not exists hqn;
revoke all on schema hqn from public, anon, authenticated;

-- ---- Tables -----------------------------------------------------------------------

create table if not exists hqn.config (
  id int primary key default 1 check (id = 1),
  admin_key_hash text,
  entry_code text   -- carried by the event QR code; joining requires it
);
insert into hqn.config (id) values (1) on conflict do nothing;

create table if not exists hqn.sites (
  cs text primary key,
  name text not null,
  status text not null default 'waiting' check (status in ('waiting', 'open', 'closed')),
  round int not null default 1,
  practice boolean not null default false,   -- rehearsal: the same guest may play again
  opened_at timestamptz,
  closed_at timestamptz
);
insert into hqn.sites (cs, name) values
  ('TT1', 'Tiktak 1 · Diamond Flower'),
  ('TT2', 'Tiktak 2 · Lý Thường Kiệt'),
  ('TT3', 'Tiktak 3 · Tràng Tiền'),
  ('TT5', 'Tiktak 5 · Láng'),
  ('TT8', 'Tiktak 8 · Lạc Long Quân')
on conflict (cs) do update set name = excluded.name;

-- One row per game played. The score is filled in when the game ends.
create table if not exists hqn.plays (
  id uuid primary key default gen_random_uuid(),
  token uuid not null unique default gen_random_uuid(),
  cs text not null references hqn.sites (cs),
  round int not null,
  device uuid not null,
  name text not null,
  phone text not null,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  score int,
  logos int,
  gifts int,
  max_combo int,
  quit boolean not null default false,
  user_agent text
);
create index if not exists plays_board on hqn.plays (cs, round, score desc, finished_at);
create index if not exists plays_phone on hqn.plays (cs, round, phone);
create index if not exists plays_device on hqn.plays (cs, round, device);

alter table hqn.config enable row level security;
alter table hqn.sites enable row level security;
alter table hqn.plays enable row level security;
revoke all on all tables in schema hqn from public, anon, authenticated;

-- ---- Helpers (not callable by the public roles) ---------------------------------------

create or replace function hqn.random_code(n int) returns text
language sql volatile as $$
  select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + floor(random() * 32)::int, 1), '')
  from generate_series(1, n)
$$;
update hqn.config set entry_code = hqn.random_code(6) where id = 1 and entry_code is null;

create or replace function hqn.admin_ok(p_key text) returns boolean
language sql stable security definer set search_path = hqn, extensions as $$
  select coalesce((
    select admin_key_hash is not null and admin_key_hash = crypt(coalesce(p_key, ''), admin_key_hash)
    from hqn.config where id = 1), false)
$$;

create or replace function hqn.require_admin(p_key text) returns void
language plpgsql security definer set search_path = hqn as $$
begin
  if not hqn.admin_ok(p_key) then
    perform pg_sleep(1);
    raise exception 'FORBIDDEN';
  end if;
end $$;

create or replace function hqn.mask(p text) returns text
language sql immutable as $$
  select case when length(coalesce(p, '')) >= 7 then left(p, 3) || 'x xxx ' || right(p, 3) else '' end
$$;

create or replace function hqn.ms(ts timestamptz) returns bigint
language sql immutable as $$ select (extract(epoch from ts) * 1000)::bigint $$;

-- Board of one site and round: each phone counts once with its best game. Equal scores are
-- split by who finished first, so the Top 3 is never a tie.
create or replace function hqn.ranked(p_cs text, p_round int)
returns table (rank bigint, play_id uuid, name text, phone text, score int, logos int, finished_at timestamptz)
language sql stable security definer set search_path = hqn as $$
  with best as (
    select distinct on (p.phone) p.id, p.name, p.phone, p.score, p.logos, p.finished_at
    from hqn.plays p
    where p.cs = p_cs and p.round = p_round and p.score is not null and not p.quit
    order by p.phone, p.score desc, p.finished_at asc
  )
  select row_number() over (order by b.score desc, b.finished_at asc), b.id, b.name, b.phone, b.score, b.logos, b.finished_at
  from best b
  order by 1
$$;

create or replace function hqn.site_json(s hqn.sites) returns json
language sql stable security definer set search_path = hqn as $$
  select json_build_object(
    'cs', s.cs, 'name', s.name, 'status', s.status, 'round', s.round, 'practice', s.practice,
    'players', (select count(*) from hqn.ranked(s.cs, s.round)),
    'playing', (select count(*) from hqn.plays p where p.cs = s.cs and p.round = s.round and p.finished_at is null
                  and p.started_at > now() - interval '3 minutes'),
    'closed_at', hqn.ms(s.closed_at), 'now', hqn.ms(now()))
$$;

create or replace function hqn.board_json(p_cs text, p_token uuid, p_limit int) returns json
language plpgsql stable security definer set search_path = hqn as $$
declare
  s hqn.sites;
  mine hqn.plays;
  me json;
begin
  select * into s from hqn.sites where cs = upper(p_cs);
  if not found then raise exception 'BAD_INPUT'; end if;
  if p_token is not null then
    -- a game from an earlier round (before BTC started a new one) no longer has a place
    select * into mine from hqn.plays where token = p_token and cs = s.cs and round = s.round;
  end if;
  if mine.id is not null then
    select json_build_object(
      'round', mine.round, 'name', mine.name, 'phone', hqn.mask(mine.phone),
      'score', (select r.score from hqn.ranked(s.cs, mine.round) r where r.phone = mine.phone),
      'rank', (select r.rank from hqn.ranked(s.cs, mine.round) r where r.phone = mine.phone),
      'finished', mine.finished_at is not null, 'quit', mine.quit)
    into me;
  end if;
  return json_build_object(
    'site', hqn.site_json(s),
    'top', coalesce((select json_agg(json_build_object('rank', r.rank, 'name', r.name, 'phone', hqn.mask(r.phone),
                     'score', r.score, 'logos', r.logos) order by r.rank)
                     from hqn.ranked(s.cs, s.round) r where r.rank <= greatest(1, least(coalesce(p_limit, 10), 50))), '[]'::json),
    'me', me);
end $$;

create or replace function hqn.clean(p text, p_max int default 60) returns text
language sql immutable as $$
  select nullif(left(regexp_replace(btrim(coalesce(p, '')), '\s+', ' ', 'g'), p_max), '')
$$;

-- 0912 345 678, +84 912 345 678, 84912345678 → 0912345678
create or replace function hqn.phone(p text) returns text
language sql immutable as $$
  select regexp_replace(regexp_replace(coalesce(p, ''), '[\s.\-()]', '', 'g'), '^(\+84|84)', '0')
$$;

revoke all on all functions in schema hqn from public, anon, authenticated;

-- ---- Player API -------------------------------------------------------------------------

create or replace function public.hqn_state(p_cs text) returns json
language plpgsql stable security definer set search_path = hqn as $$
declare s hqn.sites;
begin
  select * into s from hqn.sites where cs = upper(coalesce(p_cs, ''));
  if not found then raise exception 'BAD_INPUT'; end if;
  return hqn.site_json(s);
end $$;

create or replace function public.hqn_check_entry(p_code text) returns boolean
language sql stable security definer set search_path = hqn as $$
  select coalesce((select entry_code is not null and upper(btrim(coalesce(p_code, ''))) = entry_code from hqn.config where id = 1), false)
$$;

-- Called when the guest presses "Bắt đầu": that is when the one game is used up. Sending again
-- from the same phone right away (a lost reply) gives back the same game instead of an error.
create or replace function public.hqn_start(p_cs text, p_entry text, p_device uuid, p_name text, p_phone text, p_user_agent text default null)
returns json language plpgsql security definer set search_path = hqn as $$
declare
  s hqn.sites;
  v_name text := hqn.clean(p_name, 40);
  v_phone text := hqn.phone(p_phone);
  old hqn.plays;
  new_play hqn.plays;
begin
  if not public.hqn_check_entry(p_entry) then raise exception 'BAD_ENTRY'; end if;
  if p_device is null or v_name is null or length(v_name) < 2 or v_phone !~ '^0(3|5|7|8|9)[0-9]{8}$' then
    raise exception 'BAD_INPUT';
  end if;
  select * into s from hqn.sites where cs = upper(coalesce(p_cs, '')) for update;
  if not found then raise exception 'BAD_INPUT'; end if;
  if s.status = 'waiting' then raise exception 'NOT_OPEN'; end if;
  if s.status = 'closed' then raise exception 'CLOSED'; end if;

  select * into old from hqn.plays
  where cs = s.cs and round = s.round and device = p_device and phone = v_phone
    and finished_at is null and started_at > now() - interval '20 seconds'
  order by started_at desc limit 1;
  if found then
    return json_build_object('token', old.token, 'round', old.round, 'started_at', hqn.ms(old.started_at));
  end if;

  if not s.practice then
    if exists (select 1 from hqn.plays where cs = s.cs and round = s.round and phone = v_phone) then
      raise exception 'ALREADY_PLAYED';
    end if;
    if exists (select 1 from hqn.plays where cs = s.cs and round = s.round and device = p_device) then
      raise exception 'DEVICE_USED';
    end if;
  end if;

  insert into hqn.plays (cs, round, device, name, phone, user_agent)
  values (s.cs, s.round, p_device, v_name, v_phone, left(p_user_agent, 300))
  returning * into new_play;
  return json_build_object('token', new_play.token, 'round', new_play.round, 'started_at', hqn.ms(new_play.started_at));
end $$;

-- Called when the game ends. Sending again returns the stored result (the first one counts).
-- A game started before BTC ended the event may still finish within 2 minutes of the end.
create or replace function public.hqn_finish(p_token uuid, p_score int, p_logos int, p_gifts int, p_max_combo int, p_quit boolean default false)
returns json language plpgsql security definer set search_path = hqn as $$
declare
  p hqn.plays;
  s hqn.sites;
  elapsed numeric;
begin
  select * into p from hqn.plays where token = p_token for update;
  if not found then raise exception 'BAD_INPUT'; end if;
  if p.finished_at is null then
    select * into s from hqn.sites where cs = p.cs;
    if s.round <> p.round then raise exception 'CLOSED'; end if;
    if s.status = 'closed' and (s.closed_at < p.started_at or now() > s.closed_at + interval '2 minutes') then
      raise exception 'CLOSED';
    end if;
    elapsed := extract(epoch from now() - p.started_at);
    if coalesce(p_quit, false) then
      update hqn.plays set finished_at = now(), score = 0, logos = 0, gifts = 0, max_combo = 0, quit = true where id = p.id;
    else
      -- The game lasts 45 seconds (60 with every clock) after a 3-second countdown; each catch is
      -- worth at most 50 points times the x3 combo. Anything outside that did not come from the game.
      if p_score is null or p_score < 0 or p_score > 6000 or coalesce(p_logos, -1) < 0 or coalesce(p_gifts, -1) < 0
         or p_score > 3 * (50 * p_logos + 30 * p_gifts) or elapsed < 40 or elapsed > 900 then
        raise exception 'BAD_SCORE';
      end if;
      update hqn.plays set finished_at = now(), score = p_score, logos = p_logos, gifts = p_gifts,
        max_combo = greatest(1, least(coalesce(p_max_combo, 1), 3)) where id = p.id;
    end if;
  end if;
  return hqn.board_json(p.cs, p.token, 3);
end $$;

-- Board for the game and the result screen; with a token it also tells that guest's place.
create or replace function public.hqn_board(p_cs text, p_token uuid default null, p_limit int default 10) returns json
language sql stable security definer set search_path = hqn as $$
  select hqn.board_json(p_cs, p_token, p_limit)
$$;

-- ---- BTC API (needs the admin key) -------------------------------------------------------

create or replace function public.hqn_admin_check(p_key text) returns boolean
language plpgsql security definer set search_path = hqn as $$
begin
  if not hqn.admin_ok(p_key) then perform pg_sleep(1); return false; end if;
  return true;
end $$;

create or replace function public.hqn_admin_sites(p_key text) returns json
language plpgsql security definer set search_path = hqn as $$
begin
  perform hqn.require_admin(p_key);
  return json_build_object(
    'entry_code', (select entry_code from hqn.config where id = 1),
    'sites', (select json_agg(hqn.site_json(s) order by s.cs) from hqn.sites s));
end $$;

-- open · close · reopen · new_round · practice_on · practice_off
create or replace function public.hqn_admin_set(p_key text, p_cs text, p_action text) returns json
language plpgsql security definer set search_path = hqn as $$
declare s hqn.sites;
begin
  perform hqn.require_admin(p_key);
  select * into s from hqn.sites where cs = upper(coalesce(p_cs, '')) for update;
  if not found then raise exception 'BAD_INPUT'; end if;
  case p_action
    when 'open' then update hqn.sites set status = 'open', opened_at = now(), closed_at = null where cs = s.cs;
    when 'reopen' then update hqn.sites set status = 'open', closed_at = null where cs = s.cs;
    when 'close' then update hqn.sites set status = 'closed', closed_at = now() where cs = s.cs and status <> 'closed';
    when 'new_round' then update hqn.sites set status = 'waiting', round = round + 1, opened_at = null, closed_at = null where cs = s.cs;
    when 'practice_on' then update hqn.sites set practice = true where cs = s.cs;
    when 'practice_off' then update hqn.sites set practice = false where cs = s.cs;
    else raise exception 'BAD_INPUT';
  end case;
  select * into s from hqn.sites where cs = s.cs;
  return hqn.site_json(s);
end $$;

-- Full board with whole phone numbers, for calling the winners and for export.
create or replace function public.hqn_admin_results(p_key text, p_cs text) returns json
language plpgsql security definer set search_path = hqn as $$
declare s hqn.sites;
begin
  perform hqn.require_admin(p_key);
  select * into s from hqn.sites where cs = upper(coalesce(p_cs, ''));
  if not found then raise exception 'BAD_INPUT'; end if;
  return json_build_object(
    'site', hqn.site_json(s),
    'rows', coalesce((select json_agg(json_build_object('rank', r.rank, 'name', r.name, 'phone', r.phone, 'score', r.score,
              'logos', r.logos, 'finished_at', hqn.ms(r.finished_at)) order by r.rank) from hqn.ranked(s.cs, s.round) r), '[]'::json),
    'quits', (select count(*) from hqn.plays where cs = s.cs and round = s.round and quit),
    'unfinished', (select count(*) from hqn.plays where cs = s.cs and round = s.round and finished_at is null));
end $$;

-- Lets one guest play again in the current round (their earlier games are removed).
create or replace function public.hqn_admin_allow_replay(p_key text, p_cs text, p_phone text) returns int
language plpgsql security definer set search_path = hqn as $$
declare n int;
begin
  perform hqn.require_admin(p_key);
  delete from hqn.plays p using hqn.sites s
  where s.cs = upper(coalesce(p_cs, '')) and p.cs = s.cs and p.round = s.round and p.phone = hqn.phone(p_phone);
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.hqn_admin_new_code(p_key text) returns text
language plpgsql security definer set search_path = hqn as $$
declare c text := hqn.random_code(6);
begin
  perform hqn.require_admin(p_key);
  update hqn.config set entry_code = c where id = 1;
  return c;
end $$;

-- ---- Grants -----------------------------------------------------------------------------

revoke all on function public.hqn_state(text), public.hqn_check_entry(text),
  public.hqn_start(text, text, uuid, text, text, text), public.hqn_finish(uuid, int, int, int, int, boolean),
  public.hqn_board(text, uuid, int), public.hqn_admin_check(text), public.hqn_admin_sites(text),
  public.hqn_admin_set(text, text, text), public.hqn_admin_results(text, text),
  public.hqn_admin_allow_replay(text, text, text), public.hqn_admin_new_code(text) from public;
grant execute on function public.hqn_state(text), public.hqn_check_entry(text),
  public.hqn_start(text, text, uuid, text, text, text), public.hqn_finish(uuid, int, int, int, int, boolean),
  public.hqn_board(text, uuid, int), public.hqn_admin_check(text), public.hqn_admin_sites(text),
  public.hqn_admin_set(text, text, text), public.hqn_admin_results(text, text),
  public.hqn_admin_allow_replay(text, text, text), public.hqn_admin_new_code(text) to anon, authenticated;
