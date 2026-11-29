-- Scenario checks for 202611290002_inventory_sync.sql (run after all migrations).
\set ON_ERROR_STOP 1
insert into auth.users(id) values
  ('00000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000000a2') on conflict do nothing;
create or replace function pg_temp.check(ok boolean, what text) returns void
language plpgsql as $$ begin
  if not ok then raise exception 'FAILED: %', what; end if;
  raise notice 'ok: %', what;
end $$;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select pg_temp.check((select count(*) from public.load_inventory()) = 0, 'empty before first sync');
select pg_temp.check(public.save_inventory('{"schemaVersion":1,"coins":10}', 0) = 1, 'first save');
select pg_temp.check(public.save_inventory('{"schemaVersion":1,"coins":20}', 1) = 2, 'second save');
do $$ begin
  perform public.save_inventory('{"schemaVersion":1,"coins":99}', 1);
  raise exception 'FAILED: stale write accepted';
exception when others then
  if sqlerrm <> 'revision_conflict' then raise; end if;
  raise notice 'ok: stale revision rejected';
end $$;
do $$ begin
  perform public.save_inventory('{"coins":1}', 2);
  raise exception 'FAILED: bad document accepted';
exception when others then
  if sqlerrm <> 'invalid_inventory' then raise; end if;
  raise notice 'ok: schema enforced';
end $$;
select pg_temp.check((select (data->>'coins')::int = 20 and revision = 2 from public.load_inventory()), 'load returns latest');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a2', false);
select pg_temp.check((select count(*) from public.load_inventory()) = 0, 'other players cannot read it');
do $$ begin
  perform 1 from public.player_inventory;
  raise exception 'FAILED: table readable';
exception when insufficient_privilege then raise notice 'ok: table closed to clients';
end $$;
reset role;
\echo ALL_INVENTORY_SYNC_SCENARIOS_PASSED
