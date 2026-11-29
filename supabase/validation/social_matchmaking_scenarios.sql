-- Scenario checks for 202611290001_social_matchmaking.sql.
-- Run against a scratch database after applying all migrations, as a
-- superuser; each step impersonates a player via request.jwt.claim.sub.
\set ON_ERROR_STOP 1
insert into auth.users(id) values
  ('00000000-0000-0000-0000-000000000001'),
  ('00000000-0000-0000-0000-000000000002'),
  ('00000000-0000-0000-0000-000000000003'),
  ('00000000-0000-0000-0000-000000000004'),
  ('00000000-0000-0000-0000-000000000005');

create or replace function pg_temp.as_user(n int) returns void language sql as $$
  select set_config('request.jwt.claim.sub',
                    '00000000-0000-0000-0000-00000000000' || n, false)
$$;
create or replace function pg_temp.check(ok boolean, what text) returns void
language plpgsql as $$ begin
  if not ok then raise exception 'FAILED: %', what; end if;
  raise notice 'ok: %', what;
end $$;

-- Every new auth user got a profile row from the existing trigger.
select pg_temp.check((select count(*) from public.player_profiles) = 5, 'profiles created');

set role authenticated;
select pg_temp.as_user(1); select public.set_username('Fadi_1');
select pg_temp.as_user(2); select public.set_username('rami');
select pg_temp.as_user(3); select public.set_username('sara');
select pg_temp.as_user(4); select public.set_username('omar');
select pg_temp.as_user(5); select public.set_username('lina');

-- Direct table access is closed to clients.
do $$ begin
  perform 1 from public.friendships;
  raise exception 'FAILED: direct table read should be denied';
exception when insufficient_privilege then raise notice 'ok: tables closed to clients';
end $$;

do $$ begin
  perform pg_temp.as_user(2);
  perform public.set_username('fadi_1');
  raise exception 'FAILED: duplicate username accepted';
exception when others then
  if sqlerrm <> 'username_taken' then raise; end if;
  raise notice 'ok: usernames are unique (case-insensitive)';
end $$;

select pg_temp.as_user(1);
select pg_temp.check((select count(*) from public.search_players('ra')) = 1, 'search by prefix');
select pg_temp.check((select count(*) from public.search_players('fa')) = 0, 'search excludes self');
select pg_temp.check(public.send_friend_request('rami') = 'sent', 'request sent');
select pg_temp.check(public.send_friend_request('rami') = 'already_sent', 'no duplicate request');

select pg_temp.as_user(2);
select pg_temp.check((select relation from public.list_friendships()) = 'incoming', 'incoming request visible');
select public.respond_friend_request('00000000-0000-0000-0000-000000000001', true);
select pg_temp.check((select relation from public.list_friendships()) = 'friend', 'request accepted');

-- Mutual request turns into acceptance.
select pg_temp.as_user(3); select public.send_friend_request('fadi_1');
select pg_temp.as_user(1);
select pg_temp.check(public.send_friend_request('sara') = 'accepted', 'mutual request accepts');
select pg_temp.check((select count(*) from public.list_friendships() where relation = 'friend') = 2, 'two friends');

-- Decline.
select pg_temp.as_user(4); select public.send_friend_request('lina');
select pg_temp.as_user(5); select public.respond_friend_request('00000000-0000-0000-0000-000000000004', false);
select pg_temp.check((select count(*) from public.list_friendships()) = 0, 'declined request removed');

-- Invites only to friends.
select pg_temp.as_user(1);
select public.invite_friend('00000000-0000-0000-0000-000000000002', 'ws://192.168.43.1:8787', 'abc123');
do $$ begin
  perform public.invite_friend('00000000-0000-0000-0000-000000000005', 'ws://x:1', 'ABCD');
  raise exception 'FAILED: invited a non-friend';
exception when others then
  if sqlerrm <> 'not_friends' then raise; end if;
  raise notice 'ok: cannot invite non-friends';
end $$;
select pg_temp.as_user(2);
select pg_temp.check((select room_code from public.list_room_invites()) = 'ABC123', 'invite received');
select public.dismiss_room_invite((select id from public.list_room_invites()));
select pg_temp.check((select count(*) from public.list_room_invites()) = 0, 'invite dismissed');

-- Remove friend.
select public.remove_friend('00000000-0000-0000-0000-000000000001');
select pg_temp.check((select count(*) from public.list_friendships()) = 0, 'friend removed');

-- Public statistics.
reset role;
insert into public.match_results(match_id, user_id, placement, score, crystals_remaining, finish_reason)
values ('m1', '00000000-0000-0000-0000-000000000003', 1, 900, 5, 'time_up'),
       ('m2', '00000000-0000-0000-0000-000000000003', 3, 400, 0, 'time_up');
set role authenticated;
select pg_temp.as_user(1);
select pg_temp.check(
  (select matches_played = 2 and wins = 1 and best_score = 900
     from public.get_player_stats('00000000-0000-0000-0000-000000000003')),
  'opponent statistics');

-- Matchmaking: same duration and server group into four; others wait.
select pg_temp.as_user(1); select public.join_matchmaking(20::smallint, 'wss://play.example');
select pg_temp.as_user(2); select public.join_matchmaking(20::smallint, 'wss://play.example');
select pg_temp.as_user(3); select public.join_matchmaking(30::smallint, 'wss://play.example');
select pg_temp.as_user(4); select public.join_matchmaking(20::smallint, 'wss://play.example');
select pg_temp.check((select group_id is null and waiting = 3 from public.matchmaking_status()),
  'three waiting for 20 minutes; 30-minute player not counted');
select pg_temp.as_user(5); select public.join_matchmaking(20::smallint, 'wss://play.example');
select pg_temp.check((select group_id is not null and not is_host from public.matchmaking_status()),
  'fourth player forms a group');
select pg_temp.as_user(3);
select pg_temp.check((select group_id is null from public.matchmaking_status()),
  'different duration stays in queue');
select pg_temp.as_user(1);
select pg_temp.check((select is_host from public.matchmaking_status()), 'oldest player hosts');
select public.publish_matchmaking_room('room77');
select pg_temp.as_user(4);
select pg_temp.check((select room_code from public.matchmaking_status()) = 'ROOM77', 'members see the room code');
do $$ begin
  perform public.publish_matchmaking_room('HIJACK');
  raise exception 'FAILED: non-host published a room';
exception when others then
  if sqlerrm <> 'not_group_host' then raise; end if;
  raise notice 'ok: only the host publishes the room';
end $$;
select public.leave_matchmaking();
select pg_temp.check((select count(*) from public.matchmaking_status()) = 0, 'leave queue');
reset role;
\echo ALL_SOCIAL_SCENARIOS_PASSED
