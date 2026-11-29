-- Archer FM: account copy of the device inventory/progression document
-- (equipment, chests' results, materials, coins earned offline, hero XP,
-- monster levels, carry capacity). Plan: local results/progress are saved
-- and synchronized to the account when internet access returns, and
-- progress survives reinstall.
--
-- NOTE: this document is produced by the client (offline bots matches), so
-- it is not anti-cheat authoritative. Online competitive results keep using
-- the server-written tables from the phase 5 migrations.
begin;

create table if not exists public.player_inventory (
  user_id uuid primary key references auth.users(id) on delete cascade,
  data jsonb not null,
  revision bigint not null default 1 check (revision > 0),
  updated_at timestamptz not null default now(),
  constraint player_inventory_schema check ((data ->> 'schemaVersion')::int = 1),
  constraint player_inventory_size check (pg_column_size(data) <= 262144)
);

alter table public.player_inventory enable row level security;
revoke all on table public.player_inventory from public, anon, authenticated;
grant all on table public.player_inventory to service_role;

create or replace function public.load_inventory()
returns table (data jsonb, revision bigint, updated_at timestamptz)
language sql security definer set search_path = '' stable
as $fn$
  select i.data, i.revision, i.updated_at
  from public.player_inventory i
  where i.user_id = auth.uid();
$fn$;

-- Optimistic concurrency: the caller sends the revision it last saw
-- (0 when it never synced). A stale revision raises revision_conflict.
create or replace function public.save_inventory(p_data jsonb, p_expected_revision bigint)
returns bigint
language plpgsql security definer set search_path = ''
as $fn$
declare
  v_current bigint;
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object'
     or (p_data ->> 'schemaVersion') is distinct from '1' then
    raise exception 'invalid_inventory';
  end if;
  select revision into v_current from public.player_inventory
    where user_id = auth.uid() for update;
  if v_current is null then
    if p_expected_revision <> 0 then raise exception 'revision_conflict'; end if;
    insert into public.player_inventory(user_id, data) values (auth.uid(), p_data);
    return 1;
  end if;
  if v_current <> p_expected_revision then raise exception 'revision_conflict'; end if;
  update public.player_inventory
    set data = p_data, revision = v_current + 1, updated_at = now()
    where user_id = auth.uid();
  return v_current + 1;
end;
$fn$;

revoke all on function public.load_inventory() from public, anon;
revoke all on function public.save_inventory(jsonb, bigint) from public, anon;
grant execute on function public.load_inventory() to authenticated;
grant execute on function public.save_inventory(jsonb, bigint) to authenticated;

commit;
