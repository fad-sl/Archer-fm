-- Archer FM: usernames, avatars, friends, room invites and random matchmaking.
-- Plan (PROJECT_STATUS.md §3 Accounts and social):
--   username + profile picture, friends list, requests, accept/decline,
--   username search, opponent profile/statistics, invite friends by username,
--   random matchmaking only between players who chose the same duration.
-- All client access goes through SECURITY DEFINER functions that derive the
-- caller from auth.uid(); tables themselves grant nothing to clients.
begin;

-- ---------------------------------------------------------------- profiles
alter table public.player_profiles
  add column if not exists username text,
  add column if not exists avatar_id smallint not null default 0;

do $constraints$
begin
  if not exists (select 1 from pg_constraint
                 where conname = 'player_profiles_username_format') then
    alter table public.player_profiles
      add constraint player_profiles_username_format
      check (username is null or username ~ '^[a-z0-9_]{3,20}$');
  end if;
  if not exists (select 1 from pg_constraint
                 where conname = 'player_profiles_avatar_range') then
    alter table public.player_profiles
      add constraint player_profiles_avatar_range
      check (avatar_id between 0 and 3);
  end if;
end;
$constraints$;

create unique index if not exists player_profiles_username_key
  on public.player_profiles(username) where username is not null;

-- ---------------------------------------------------------------- friends
create table if not exists public.friendships (
  requester uuid not null references auth.users(id) on delete cascade,
  addressee uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  primary key (requester, addressee),
  check (requester <> addressee)
);
create index if not exists friendships_addressee_idx
  on public.friendships(addressee);

-- ---------------------------------------------------------------- invites
create table if not exists public.room_invites (
  id bigint generated always as identity primary key,
  from_user uuid not null references auth.users(id) on delete cascade,
  to_user uuid not null references auth.users(id) on delete cascade,
  server_url text not null check (server_url ~ '^wss?://' and char_length(server_url) <= 200),
  room_code text not null check (room_code ~ '^[A-Z0-9]{4,12}$'),
  created_at timestamptz not null default now()
);
create index if not exists room_invites_to_user_idx
  on public.room_invites(to_user, created_at desc);

-- ------------------------------------------------------------ matchmaking
create table if not exists public.matchmaking_queue (
  user_id uuid primary key references auth.users(id) on delete cascade,
  duration_minutes smallint not null check (duration_minutes in (10, 20, 30, 45, 60)),
  server_url text not null check (server_url ~ '^wss?://' and char_length(server_url) <= 200),
  enqueued_at timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  group_id uuid,
  is_host boolean not null default false,
  room_code text check (room_code is null or room_code ~ '^[A-Z0-9]{4,12}$')
);
create index if not exists matchmaking_waiting_idx
  on public.matchmaking_queue(duration_minutes, server_url, enqueued_at)
  where group_id is null;

alter table public.friendships enable row level security;
alter table public.room_invites enable row level security;
alter table public.matchmaking_queue enable row level security;
revoke all on table public.friendships, public.room_invites, public.matchmaking_queue
  from public, anon, authenticated;
grant all on table public.friendships, public.room_invites, public.matchmaking_queue
  to service_role;

-- ------------------------------------------------------------- functions
create or replace function public.set_username(p_username text)
returns text
language plpgsql security definer set search_path = ''
as $fn$
declare
  v_name text := lower(btrim(p_username));
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  if v_name !~ '^[a-z0-9_]{3,20}$' then raise exception 'invalid_username'; end if;
  if exists (select 1 from public.player_profiles
             where username = v_name and user_id <> auth.uid()) then
    raise exception 'username_taken';
  end if;
  update public.player_profiles set username = v_name where user_id = auth.uid();
  return v_name;
end;
$fn$;

create or replace function public.set_avatar(p_avatar smallint)
returns void
language plpgsql security definer set search_path = ''
as $fn$
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  if p_avatar not between 0 and 3 then raise exception 'invalid_avatar'; end if;
  update public.player_profiles set avatar_id = p_avatar where user_id = auth.uid();
end;
$fn$;

create or replace function public.search_players(p_query text)
returns table (user_id uuid, username text, display_name text, avatar_id smallint)
language sql security definer set search_path = '' stable
as $fn$
  select p.user_id, p.username, p.display_name, p.avatar_id
  from public.player_profiles p
  where auth.uid() is not null
    and p.username is not null
    and p.user_id <> auth.uid()
    and char_length(btrim(p_query)) >= 2
    and p.username like replace(replace(lower(btrim(p_query)), '%', ''), '_', '\_') || '%'
  order by p.username
  limit 20;
$fn$;

create or replace function public.send_friend_request(p_username text)
returns text
language plpgsql security definer set search_path = ''
as $fn$
declare
  v_me uuid := auth.uid();
  v_target uuid;
begin
  if v_me is null then raise exception 'not_signed_in'; end if;
  select user_id into v_target from public.player_profiles
    where username = lower(btrim(p_username));
  if v_target is null then raise exception 'unknown_player'; end if;
  if v_target = v_me then raise exception 'cannot_add_self'; end if;
  if exists (select 1 from public.friendships
             where requester = v_me and addressee = v_target) then
    return 'already_sent';
  end if;
  -- The other player already asked: accept instead of a second request.
  if exists (select 1 from public.friendships
             where requester = v_target and addressee = v_me) then
    update public.friendships set status = 'accepted', responded_at = now()
      where requester = v_target and addressee = v_me;
    return 'accepted';
  end if;
  insert into public.friendships(requester, addressee) values (v_me, v_target);
  return 'sent';
end;
$fn$;

create or replace function public.respond_friend_request(p_requester uuid, p_accept boolean)
returns void
language plpgsql security definer set search_path = ''
as $fn$
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  if p_accept then
    update public.friendships set status = 'accepted', responded_at = now()
      where requester = p_requester and addressee = auth.uid() and status = 'pending';
  else
    delete from public.friendships
      where requester = p_requester and addressee = auth.uid() and status = 'pending';
  end if;
  if not found then raise exception 'no_pending_request'; end if;
end;
$fn$;

create or replace function public.remove_friend(p_other uuid)
returns void
language sql security definer set search_path = ''
as $fn$
  delete from public.friendships
  where (requester = auth.uid() and addressee = p_other)
     or (requester = p_other and addressee = auth.uid());
$fn$;

create or replace function public.list_friendships()
returns table (other_id uuid, username text, display_name text, avatar_id smallint,
               relation text)
language sql security definer set search_path = '' stable
as $fn$
  select p.user_id, p.username, p.display_name, p.avatar_id,
         case when f.status = 'accepted' then 'friend'
              when f.requester = auth.uid() then 'outgoing'
              else 'incoming' end
  from public.friendships f
  join public.player_profiles p
    on p.user_id = case when f.requester = auth.uid() then f.addressee else f.requester end
  where auth.uid() in (f.requester, f.addressee)
  order by 5, p.username;
$fn$;

-- Opponent profile and statistics (plan: viewable before a match).
create or replace function public.get_player_stats(p_user uuid)
returns table (user_id uuid, username text, display_name text, avatar_id smallint,
               matches_played bigint, wins bigint, best_score bigint)
language sql security definer set search_path = '' stable
as $fn$
  select p.user_id, p.username, p.display_name, p.avatar_id,
         count(r.id), count(r.id) filter (where r.placement = 1),
         coalesce(max(r.score), 0)
  from public.player_profiles p
  left join public.match_results r on r.user_id = p.user_id
  where auth.uid() is not null and p.user_id = p_user
  group by p.user_id, p.username, p.display_name, p.avatar_id;
$fn$;

create or replace function public.invite_friend(p_friend uuid, p_server_url text, p_room_code text)
returns void
language plpgsql security definer set search_path = ''
as $fn$
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  if not exists (
    select 1 from public.friendships
    where status = 'accepted'
      and ((requester = auth.uid() and addressee = p_friend)
        or (requester = p_friend and addressee = auth.uid()))
  ) then
    raise exception 'not_friends';
  end if;
  insert into public.room_invites(from_user, to_user, server_url, room_code)
  values (auth.uid(), p_friend, p_server_url, upper(p_room_code));
end;
$fn$;

create or replace function public.list_room_invites()
returns table (id bigint, from_username text, server_url text, room_code text,
               created_at timestamptz)
language sql security definer set search_path = '' stable
as $fn$
  select i.id, p.username, i.server_url, i.room_code, i.created_at
  from public.room_invites i
  join public.player_profiles p on p.user_id = i.from_user
  where i.to_user = auth.uid() and i.created_at > now() - interval '30 minutes'
  order by i.created_at desc;
$fn$;

create or replace function public.dismiss_room_invite(p_id bigint)
returns void
language sql security definer set search_path = ''
as $fn$
  delete from public.room_invites where id = p_id and to_user = auth.uid();
$fn$;

-- Joins (or refreshes) the queue and forms a group of four waiting players
-- with the same duration and server. The oldest player hosts the room.
create or replace function public.join_matchmaking(p_duration smallint, p_server_url text)
returns void
language plpgsql security definer set search_path = ''
as $fn$
declare
  v_ids uuid[];
  v_group uuid;
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  insert into public.matchmaking_queue(user_id, duration_minutes, server_url)
  values (auth.uid(), p_duration, p_server_url)
  on conflict (user_id) do update
    set duration_minutes = excluded.duration_minutes,
        server_url = excluded.server_url,
        enqueued_at = now(), last_seen = now(),
        group_id = null, is_host = false, room_code = null;

  select array_agg(user_id order by enqueued_at) into v_ids from (
    select user_id, enqueued_at from public.matchmaking_queue
    where group_id is null
      and duration_minutes = p_duration
      and server_url = p_server_url
      and last_seen > now() - interval '30 seconds'
    order by enqueued_at
    limit 4
    for update skip locked
  ) waiting;

  if coalesce(array_length(v_ids, 1), 0) = 4 then
    v_group := gen_random_uuid();
    update public.matchmaking_queue
      set group_id = v_group, is_host = (user_id = v_ids[1])
      where user_id = any(v_ids);
  end if;
end;
$fn$;

create or replace function public.matchmaking_status()
returns table (group_id uuid, is_host boolean, room_code text, server_url text,
               waiting bigint)
language plpgsql security definer set search_path = ''
as $fn$
begin
  update public.matchmaking_queue set last_seen = now() where user_id = auth.uid();
  return query
    select q.group_id, q.is_host, q.room_code, q.server_url,
           (select count(*) from public.matchmaking_queue w
             where w.group_id is null
               and w.duration_minutes = q.duration_minutes
               and w.server_url = q.server_url
               and w.last_seen > now() - interval '30 seconds')
    from public.matchmaking_queue q
    where q.user_id = auth.uid();
end;
$fn$;

create or replace function public.publish_matchmaking_room(p_room_code text)
returns void
language plpgsql security definer set search_path = ''
as $fn$
declare
  v_group uuid;
begin
  select q.group_id into v_group from public.matchmaking_queue q
    where q.user_id = auth.uid() and q.is_host;
  if v_group is null then raise exception 'not_group_host'; end if;
  update public.matchmaking_queue set room_code = upper(p_room_code)
    where group_id = v_group;
end;
$fn$;

create or replace function public.leave_matchmaking()
returns void
language sql security definer set search_path = ''
as $fn$
  delete from public.matchmaking_queue where user_id = auth.uid();
$fn$;

do $grants$
declare
  fn text;
begin
  foreach fn in array array[
    'public.set_username(text)', 'public.set_avatar(smallint)',
    'public.search_players(text)', 'public.send_friend_request(text)',
    'public.respond_friend_request(uuid, boolean)', 'public.remove_friend(uuid)',
    'public.list_friendships()', 'public.get_player_stats(uuid)',
    'public.invite_friend(uuid, text, text)', 'public.list_room_invites()',
    'public.dismiss_room_invite(bigint)', 'public.join_matchmaking(smallint, text)',
    'public.matchmaking_status()', 'public.publish_matchmaking_room(text)',
    'public.leave_matchmaking()'
  ] loop
    execute format('revoke all on function %s from public, anon', fn);
    execute format('grant execute on function %s to authenticated', fn);
  end loop;
end;
$grants$;

commit;
