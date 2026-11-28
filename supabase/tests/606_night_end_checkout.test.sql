-- A night left open ends the next morning (the owner, 29 Nov). The 11:10 sweep ends every seat taken before tonight began, at
-- its own night's end; closes its visit; and closes each table left open from an earlier night with nobody at it, at its
-- last seat's end. A seat from tonight, its visit and its table are left alone, and a stop in force holds the lot. 216 Kunal,
-- 217 Neel, 213 Mihir and 214 Yash are members; Table 5 opens empty in the seed.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.table_id(p_name text) returns uuid language sql as $$
  select id from public.game_table where venue_id = '00000000-0000-4000-8000-000000000001' and name = p_name;
$$;
create temp table night on commit drop as select private.tonight_began(now()) as began;
create temp table sess (who text, id uuid) on commit drop;

-- A visit and its open seat at a table, by hand, the seat taken `p_seated` before tonight began (negative: after it).
create function pg_temp.seated(p_member text, p_visit text, p_table text, p_seat integer, p_seated interval)
returns void language sql as $$
  insert into public.visit (id, venue_id, member_id, opened_at)
  select ('00000000-0000-4000-8000-0000000e' || p_visit)::uuid, '00000000-0000-4000-8000-000000000001',
         ('00000000-0000-4000-8000-000000000' || p_member)::uuid, least(began - p_seated, now()) from night;
  insert into public.seat_session (venue_id, member_id, visit_id, table_id, seat, started_at, seated_here_at)
  select '00000000-0000-4000-8000-000000000001', ('00000000-0000-4000-8000-000000000' || p_member)::uuid,
         ('00000000-0000-4000-8000-0000000e' || p_visit)::uuid, pg_temp.table_id(p_table), p_seat,
         least(began - p_seated, now()), least(began - p_seated, now()) from night;
  insert into sess select p_member, id from public.seat_session where visit_id = ('00000000-0000-4000-8000-0000000e' || p_visit)::uuid;
$$;

-- What the sweep stamps: the seat's night's end once tonight is two hours old, else now (a player who stayed past 06:00).
create function pg_temp.expected_end(p_night_end timestamptz) returns timestamptz language sql as $$
  select case when now() > began + interval '2 hours' then p_night_end else now() end from night;
$$;

-- The stamp itself, at fixed times (IST): a seat ends at the 06:00 after it was taken, however many nights it was left.
select is(private.seat_end_stamp('2026-11-26 22:43+05:30', '2026-11-29 11:10+05:30'), '2026-11-27 06:00+05:30'::timestamptz,
  'a seat left two nights ends at the end of the night it was taken, not at the 06:00 that began tonight');
select is(private.seat_end_stamp('2026-11-28 23:00+05:30', '2026-11-29 11:10+05:30'), '2026-11-29 06:00+05:30'::timestamptz,
  'a seat left last night ends at 06:00 this morning');
select is(private.seat_end_stamp('2026-11-29 03:00+05:30', '2026-11-29 11:10+05:30'), '2026-11-29 06:00+05:30'::timestamptz,
  'one taken after midnight is still last night''s');
select is(private.seat_end_stamp('2026-11-28 23:00+05:30', '2026-11-29 07:00+05:30'), '2026-11-29 07:00+05:30'::timestamptz,
  'let go before 08:00, a seat from last night ends then: a player who stayed past 06:00 is not cut short');
select is(private.seat_end_stamp('2026-11-29 07:00+05:30', '2026-11-29 11:10+05:30'), '2026-11-29 11:10+05:30'::timestamptz,
  'a seat taken tonight ends when it is let go');

-- Kunal was left at empty Table 5 two nights ago, the table open since before; Neel at Table 2 last night; Mihir sits at
-- Table 3 now.
update public.table_run set opened_at = (select began - interval '2 days 3 hours' from night)
where table_id = pg_temp.table_id('Table 5') and closed_at is null;
select pg_temp.seated('216', '6061', 'Table 5', 3, interval '1 day 20 hours');
select pg_temp.seated('217', '6062', 'Table 2', 8, interval '4 hours');
select pg_temp.seated('213', '6063', 'Table 3', 9, interval '-10 minutes');
select lives_ok($$ select private.close_stale_visits() $$, 'the morning sweep runs');

select results_eq(
  $$ select s.ended_at = pg_temp.expected_end(n.began - interval '1 day'), s.end_reason, v.closed_at = s.ended_at, v.close_reason
     from public.seat_session s join public.visit v on v.id = s.visit_id, night n where s.id = (select id from sess where who = '216') $$,
  $$ values (true, 'left'::text, true, 'end_of_day'::text) $$,
  'a seat left two nights ends at its own night''s end, and its visit closes then');
select results_eq(
  $$ select s.ended_at = pg_temp.expected_end(n.began), v.closed_at = s.ended_at, v.close_reason
     from public.seat_session s join public.visit v on v.id = s.visit_id, night n where s.id = (select id from sess where who = '217') $$,
  $$ values (true, true, 'end_of_day'::text) $$,
  'a seat left last night ends at 06:00, and its player is checked out');
select results_eq(
  $$ select s.ended_at is null, v.closed_at is null from public.seat_session s join public.visit v on v.id = s.visit_id
     where s.id = (select id from sess where who = '213') $$,
  $$ values (true, true) $$, 'a seat taken tonight and its visit are left alone');
select isnt_empty(
  $$ select 1 from public.outbox_event e where e.event_type = 'seat.left' and (e.payload ->> 'session_id')::uuid = (select id from sess where who = '216') $$,
  'each seat it ends says so, as the floor''s ending does');

select results_eq(
  $$ select g.is_open, r.closed_at = (select max(s.ended_at) from public.seat_session s where s.table_id = g.id and s.ended_at > r.opened_at),
            r.closed_at >= (select ended_at from public.seat_session where id = (select id from sess where who = '216')), r.closed_by_staff_id is null
     from public.game_table g join public.table_run r on r.table_id = g.id
     where g.id = pg_temp.table_id('Table 5') and r.opened_at = (select began - interval '2 days 3 hours' from night) $$,
  $$ values (false, true, true, true) $$,
  'a table left open from an earlier night with nobody at it closes, its run at its last seat''s end, by nobody');
select ok((select is_open from public.game_table where id = pg_temp.table_id('Table 3')), 'a table with a player tonight stays open');
select is((select count(*)::integer from public.table_run where table_id = pg_temp.table_id('Table 3') and closed_at is null), 1,
  'and its run with it');

-- A stop in force holds the seats and the tables, and the next run after its release ends them.
select pg_temp.seated('214', '6064', 'Table 2', 9, interval '3 hours');
insert into public.control_state (venue_id, level, reason, engaged_by_staff_id, engaged_at)
select '00000000-0000-4000-8000-000000000001', 'venue_freeze', 'test 606 freeze', s.id, now()
from public.staff s where s.user_id = '00000000-0000-4000-8000-000000000101' and s.venue_id = '00000000-0000-4000-8000-000000000001';
select lives_ok($$ select private.close_stale_visits() $$, 'the sweep runs during a freeze');
select ok((select ended_at is null from public.seat_session where id = (select id from sess where who = '214')), 'and ends no seat');
update public.control_state set released_at = now(), release_reason = 'test 606 over', released_by_staff_id = engaged_by_staff_id,
  release_second_staff_id = (select s.id from public.staff s where s.user_id = '00000000-0000-4000-8000-000000000102' and s.venue_id = '00000000-0000-4000-8000-000000000001')
where reason = 'test 606 freeze';
select lives_ok($$ select private.close_stale_visits() $$, 'the next run, once released');
select results_eq(
  $$ select s.ended_at = pg_temp.expected_end(n.began), v.close_reason from public.seat_session s join public.visit v on v.id = s.visit_id, night n
     where s.id = (select id from sess where who = '214') $$,
  $$ values (true, 'end_of_day'::text) $$, 'ends it, and checks its player out');

select * from finish();
rollback;
