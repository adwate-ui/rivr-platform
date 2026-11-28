-- The night-end sweep's follow-ups (#1146; the owner, 29 Nov). A seat taken in the two hours after 06:00 and forgotten ends
-- at 08:00 that morning, and a table opened then and left empty closes at 08:00; a seat taken tonight still ends when it is
-- let go. A seat ended at a time already past sends no "seat released" notice, while one let go of now still does.
-- 216 Kunal, 217 Neel and 213 Mihir are members; 103 Aditya the floor.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create temp table night on commit drop as select private.tonight_began(now()) as began;
create temp table sess (who text, id uuid) on commit drop;
grant select on night, sess to authenticated;

create function pg_temp.as_person(p_person text) returns void language sql as $$
  select set_config('role', 'authenticated', true),
         set_config('request.jwt.claims', jsonb_build_object('sub', p_person, 'role', 'authenticated')::text, true);
$$;
grant execute on function pg_temp.as_person(text) to authenticated;
create function pg_temp.table_id(p_name text) returns uuid language sql as $$
  select id from public.game_table where venue_id = '00000000-0000-4000-8000-000000000001' and name = p_name;
$$;
-- A table of the test's own, open, its run opened at `p_opened`.
create function pg_temp.table_of_mine(p_name text, p_position integer, p_opened timestamptz) returns void language plpgsql as $$
declare
  v_table uuid;
begin
  insert into public.game_table (venue_id, table_type_id, name, position, is_open, room, min_buy_in_paise)
  select tt.venue_id, tt.id, p_name, p_position, true, 'main', tt.buy_in_min_paise from public.table_type tt
  where tt.venue_id = '00000000-0000-4000-8000-000000000001' and tt.code = 'nlh_100_200'
  returning id into v_table;
  update public.table_run set opened_at = least(p_opened, now()) where table_id = v_table and closed_at is null;
end;
$$;
-- A visit and its open seat, the session started and seated at `p_at`, on the Leaving list when `p_leaving`.
create function pg_temp.seated(p_member text, p_visit text, p_table text, p_seat integer, p_at timestamptz, p_leaving boolean)
returns void language sql as $$
  insert into public.visit (id, venue_id, member_id, opened_at)
  values (('00000000-0000-4000-8000-0000000f' || p_visit)::uuid, '00000000-0000-4000-8000-000000000001',
          ('00000000-0000-4000-8000-000000000' || p_member)::uuid, least(p_at, now()));
  insert into public.seat_session (venue_id, member_id, visit_id, table_id, seat, started_at, seated_here_at, leaving_at)
  values ('00000000-0000-4000-8000-000000000001', ('00000000-0000-4000-8000-000000000' || p_member)::uuid,
          ('00000000-0000-4000-8000-0000000f' || p_visit)::uuid, pg_temp.table_id(p_table), p_seat, least(p_at, now()), least(p_at, now()),
          case when p_leaving then least(p_at, now()) end);
  insert into sess select p_member, id from public.seat_session where visit_id = ('00000000-0000-4000-8000-0000000f' || p_visit)::uuid;
$$;
grant execute on function pg_temp.table_id(text) to authenticated;

-- The night's end, at fixed times (IST).
select is(private.night_end_of('2026-11-28 23:00+05:30'), '2026-11-29 06:00+05:30'::timestamptz, 'a moment of the night belongs to the 06:00 after it');
select is(private.night_end_of('2026-11-29 03:00+05:30'), '2026-11-29 06:00+05:30'::timestamptz, 'after midnight too');
select is(private.night_end_of('2026-11-29 06:30+05:30'), '2026-11-29 08:00+05:30'::timestamptz, 'one in the two hours after 06:00, to 08:00');
select is(private.night_end_of('2026-11-29 08:00+05:30'), '2026-11-30 06:00+05:30'::timestamptz, 'from 08:00, to the next 06:00');

-- The stamp, at fixed times (IST).
select is(private.seat_end_stamp('2026-11-28 06:30+05:30', '2026-11-29 11:10+05:30'), '2026-11-28 08:00+05:30'::timestamptz,
  'a seat taken at 06:30 and forgotten ends at 08:00 that morning, not at the next 06:00');
select is(private.seat_end_stamp('2026-11-28 06:30+05:30', '2026-11-29 07:00+05:30'), '2026-11-28 08:00+05:30'::timestamptz,
  'and has no grace the next morning: its night ended at 08:00');
select is(private.seat_end_stamp('2026-11-29 06:30+05:30', '2026-11-29 10:00+05:30'), '2026-11-29 10:00+05:30'::timestamptz,
  'one taken at 06:30 this morning ends when it is let go: a morning game is not cut short');
select is(private.seat_end_stamp('2026-11-28 23:00+05:30', '2026-11-29 07:00+05:30'), '2026-11-29 07:00+05:30'::timestamptz,
  'last night''s seat keeps its grace to 08:00');
select is(private.seat_end_stamp('2026-11-28 23:00+05:30', '2026-11-29 09:00+05:30'), '2026-11-29 06:00+05:30'::timestamptz,
  'and after it ends at 06:00');
select is(private.seat_end_stamp('2026-11-26 22:43+05:30', '2026-11-29 07:00+05:30'), '2026-11-27 06:00+05:30'::timestamptz,
  'a seat left two nights ends at its own night''s end at any hour');

-- The sweep: Kunal sat at 06:30 yesterday, at Table 31, opened then, and was forgotten, on the Leaving list; Table 32 opened
-- at 07:00 yesterday and nobody sat at it.
select pg_temp.table_of_mine('Table 31', 31, (select began - interval '1 day' + interval '30 minutes' from night));
select pg_temp.table_of_mine('Table 32', 32, (select began - interval '1 day' + interval '1 hour' from night));
select pg_temp.seated('216', '6071', 'Table 31', 4, (select began - interval '1 day' + interval '30 minutes' from night), true);
select lives_ok($$ select private.close_stale_visits() $$, 'the morning sweep runs');
select results_eq(
  $$ select s.ended_at = n.began - interval '1 day' + interval '2 hours', v.closed_at = s.ended_at
     from public.seat_session s join public.visit v on v.id = s.visit_id, night n where s.id = (select id from sess where who = '216') $$,
  $$ values (true, true) $$, 'a seat taken in the two hours after 06:00 and forgotten ends at 08:00 that morning, whatever the hour now');
select results_eq(
  $$ select g.is_open, r.closed_at = n.began - interval '1 day' + interval '2 hours' from public.game_table g join public.table_run r on r.table_id = g.id, night n
     where g.id = pg_temp.table_id('Table 32') $$,
  $$ values (false, true) $$, 'a table opened then and left empty closes at 08:00');
select is_empty(
  $$ select 1 from public.outbox_event e where e.event_type = 'member.notice' and e.payload ->> 'notice' = 'seat_released'
       and e.payload ->> 'member_id' = '00000000-0000-4000-8000-000000000216' $$,
  'the seat it ends on the Leaving list sends no seat-released notice, which would come a day late');

-- Mihir sat down last night and was moved at 09:00 this morning: once 08:00 has passed the sweep ends him when he moved.
select pg_temp.table_of_mine('Table 34', 34, (select began - interval '5 hours' from night));
insert into public.visit (id, venue_id, member_id, opened_at)
select '00000000-0000-4000-8000-0000000f6073', '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000213', began - interval '5 hours' from night;
insert into public.seat_session (venue_id, member_id, visit_id, table_id, seat, started_at, seated_here_at)
select '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000213', '00000000-0000-4000-8000-0000000f6073', pg_temp.table_id('Table 34'), 5,
       began - interval '5 hours', least(began + interval '3 hours', now()) from night;
select lives_ok($$ select private.close_stale_visits() $$, 'the sweep runs again');
select results_eq(
  $$ select case when now() > n.began + interval '2 hours' then s.ended_at = s.seated_here_at else s.ended_at is null end
     from public.seat_session s, night n where s.visit_id = '00000000-0000-4000-8000-0000000f6073' $$,
  $$ values (true) $$, 'a seat from last night moved into after 08:00 ends when it moved');

-- The floor lets go of a seat on the Leaving list now: the member is told, as before. Neel sits at Table 33 tonight.
select pg_temp.table_of_mine('Table 33', 33, now());
select pg_temp.seated('217', '6072', 'Table 33', 2, now(), true);
select pg_temp.as_person('00000000-0000-4000-8000-000000000103');
select lives_ok($$ select public.end_seat((select id from sess where who = '217'), 'left') $$, 'the floor lets Neel go');
reset role;
select isnt_empty(
  $$ select 1 from public.outbox_event e where e.event_type = 'member.notice' and e.payload ->> 'notice' = 'seat_released'
       and e.payload ->> 'member_id' = '00000000-0000-4000-8000-000000000217' $$,
  'a seat let go of now still tells its member');

select * from finish();
rollback;
