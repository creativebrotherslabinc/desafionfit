-- Cole tudo no SQL Editor e clique Run. Pode rodar de novo sem apagar treinos.
create table if not exists players(
 slot text primary key check (slot in ('P001','P002','P003')),
 user_id uuid unique not null references auth.users on delete cascade);
alter table players enable row level security;

create or replace function my_slot() returns text language sql stable security definer set search_path=public as
$$ select slot from players where user_id=auth.uid() $$;

create or replace function taken_slots() returns text[] language sql stable security definer set search_path=public as
$$ select coalesce(array_agg(slot),'{}') from players $$;

create or replace function claim_slot(p text) returns text language plpgsql security definer set search_path=public as $$
begin
 if auth.uid() is null then raise exception 'Entre primeiro.'; end if;
 insert into players values (p, auth.uid());
 return p;
exception when unique_violation then raise exception 'Este jogador já foi escolhido.';
end $$;

drop table if exists allowed;

create table if not exists workouts(
 id text primary key, slot text not null, mode text not null check (mode in ('test','real')),
 data jsonb not null, created_at timestamptz default now(),
 check (mode='test' or coalesce((data->>'start')::timestamptz >= '2027-01-30T00:00:00-03:00'
   and (data->>'start')::timestamptz < '2027-11-01T00:00:00-03:00', false)));
create unique index if not exists one_shot on workouts(mode,(data->>'shot')) where data->>'shot' is not null;
alter table workouts enable row level security;
drop policy if exists w_read on workouts;
create policy w_read on workouts for select to authenticated using (my_slot() is not null);
drop policy if exists w_add on workouts;
create policy w_add on workouts for insert to authenticated with check (slot=my_slot());
drop policy if exists w_del on workouts;
create policy w_del on workouts for delete to authenticated using (slot=my_slot());

create table if not exists approvals(workout_id text references workouts on delete cascade, slot text, primary key(workout_id,slot));
alter table approvals enable row level security;
drop policy if exists a_read on approvals;
create policy a_read on approvals for select to authenticated using (my_slot() is not null);
drop policy if exists a_add on approvals;
create policy a_add on approvals for insert to authenticated with check (
 slot=my_slot() and exists(select 1 from workouts w where w.id=workout_id and (w.mode='test' or w.slot<>my_slot())));

grant usage on schema public to anon, authenticated;
grant select, insert, delete on workouts to authenticated;
grant select, insert on approvals to authenticated;
grant execute on function my_slot(), taken_slots(), claim_slot(text) to anon, authenticated;
notify pgrst, 'reload schema';
