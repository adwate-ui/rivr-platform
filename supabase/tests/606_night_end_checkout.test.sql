-- A night left open ends the next morning (the owner, 29 Nov). The 11:10 sweep ends every seat whose session began before
-- tonight, at its own night's end (08:00 for a seat taken or moved into between 06:00 and 08:00), or when it moved if that was
-- later this morning; closes its visit; and closes each table
-- left open from an earlier night with nobody at it, at its last seat's end or move away. A seat, visit or table from
-- tonight is left alone, a called place keeps its table, and a stop in force holds the lot. Last night's seats keep the two
-- hours' grace after 06:00, so what the sweep does with them depends on the hour the test runs: `late` says which. 216
-- Kunal, 217 Neel, 213 Mihir, 214 Yash, 211 Ishaan, 212 Vihaan and 218 Meera are members.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create temp table night on commit drop as
  select private.tonight_began(now()) as began, now() > private.tonight_began(now()) + interval '2 hours' as late;
create temp table sess (who text, id uuid) on commit drop;

-- A table of the test's own, open, its run opened `p_opened` before tonight began (negative: after it).
create function pg_temp.table_of_mine(p_name text, p_position integer, p_opened interval) returns void language plpgsql as $$
declare
  v_table uuid;
begin
  insert into public.game_table (venue_id, table_type_id, name, position, is_open, room, min_buy_in_paise)
  select tt.venue_id, tt.id, p_name, p_position, true, 'main', tt.buy_in_min_paise from public.table_type tt
  where tt.venue_id = '00000000-0000-4000-8000-000000000001' and tt.code = 'nlh_100_200'
  returning id into v_table;
  update public.table_run set opened_at = least((select began - p_opened from night), now()) where table_id = v_table and closed_at is null;
end;
$$;
create function pg_temp.table_id(p_name text) returns uuid language sql as $$
  select id from public.game_table where venue_id = '00000000-0000-4000-8000-000000000001' and name = p_name;
$$;

-- A visit and its open seat at a table, by hand: the session began `p_started` before tonight began and sat down here
-- `p_seated` before it (negative: after it); neither later than now.
create function pg_temp.seated(p_member text, p_visit text, p_table text, p_seat integer, p_started interval, p_seated interval)
returns void language sql as $$
  insert into public.visit (id, venue_id, member_id, opened_at)
  select ('00000000-0000-4000-8000-0000000e' || p_visit)::uuid, '00000000-0000-4000-8000-000000000001',
         ('00000000-0000-4000-8000-000000000' || p_member)::uuid, least(began - p_started, now()) from night;
  insert into public.seat_session (venue_id, member_id, visit_id, table_id, seat, started_at, seated_here_at)
  select '00000000-0000-4000-8000-000000000001', ('00000000-0000-4000-8000-000000000' || p_member)::uuid,
         ('00000000-0000-4000-8000-0000000e' || p_visit)::uuid, pg_temp.table_id(p_table), p_seat,
         least(began - p_started, now()), least(began - p_seated, now()) from night;
  insert into sess select p_member, id from public.seat_session where visit_id = ('00000000-0000-4000-8000-0000000e' || p_visit)::uuid;
$$;
create function pg_temp.seat(p_who text) returns public.seat_session language sql as $$
  select * from public.seat_session where id = (select id from sess where who = p_who);
$$;

-- The stamp itself, at fixed times (IST): a seat ends at the 06:00 after it was taken, however long it was left; only last
-- night's has the grace to 08:00.
select is(private.seat_end_stamp('2026-11-26 22:43+05:30', '2026-11-29 11:10+05:30'), '2026-11-27 06:00+05:30'::timestamptz,
  'a seat left two nights ends at the end of the night it was taken, not at the 06:00 that began tonight');
select is(private.seat_end_stamp('2026-11-26 22:43+05:30', '2026-11-29 07:00+05:30'), '2026-11-27 06:00+05:30'::timestamptz,
  'and so before 08:00 too: the grace is for last night''s seats alone');
select is(private.seat_end_stamp('2026-11-28 23:00+05:30', '2026-11-29 11:10+05:30'), '2026-11-29 06:00+05:30'::timestamptz,
  'a seat left last night ends at 06:00 this morning');
select is(private.seat_end_stamp('2026-11-29 03:00+05:30', '2026-11-29 11:10+05:30'), '2026-11-29 06:00+05:30'::timestamptz,
  'one taken after midnight is still last night''s');
select is(private.seat_end_stamp('2026-11-28 23:00+05:30', '2026-11-29 07:00+05:30'), '2026-11-29 07:00+05:30'::timestamptz,
  'let go before 08:00, a seat from last night ends then: a player who stayed past 06:00 is not cut short');
select is(private.seat_end_stamp('2026-11-29 07:00+05:30', '2026-11-29 11:10+05:30'), '2026-11-29 11:10+05:30'::timestamptz,
  'a seat taken tonight ends when it is let go');

-- The tables: Table 5 opens empty in the seed, its run moved back to before Kunal sat there two nights ago; Table 21 was
-- left open last afternoon with nobody ever at it; Vihaan left Table 22 for Table 23 last night; Table 24 has a place called
-- to it; Table 25 opened tonight.
update public.table_run set opened_at = (select began - interval '2 days 3 hours' from night)
where table_id = pg_temp.table_id('Table 5') and closed_at is null;
select pg_temp.table_of_mine('Table 21', 21, interval '15 hours');
select pg_temp.table_of_mine('Table 22', 22, interval '15 hours');
select pg_temp.table_of_mine('Table 23', 23, interval '15 hours');
select pg_temp.table_of_mine('Table 24', 24, interval '15 hours');
select pg_temp.table_of_mine('Table 25', 25, interval '-10 minutes');
insert into public.waitlist_entry (venue_id, member_id, table_type_id, table_id, call_table_id, call_seat, joined_at, status, called_at, hold_until, idempotency_key)
select g.venue_id, '00000000-0000-4000-8000-000000000218', g.table_type_id, g.id, g.id, 1, now() - interval '5 minutes', 'waiting', now(), now() + interval '10 minutes', gen_random_uuid()
from public.game_table g where g.id = pg_temp.table_id('Table 24');

-- The seats: Kunal left at Table 5 two nights ago; Neel at Table 2 last night; Vihaan seated at Table 22 last night and
-- moved to Table 23 at 04:00; Yash seated last night and moved this morning; Mihir sits at Table 3 now.
select pg_temp.seated('216', '6061', 'Table 5', 3, interval '1 day 20 hours', interval '1 day 20 hours');
select pg_temp.seated('217', '6062', 'Table 2', 8, interval '4 hours', interval '4 hours');
select pg_temp.seated('212', '6063', 'Table 23', 2, interval '5 hours', interval '2 hours');
insert into public.seat_move (venue_id, session_id, from_table_id, from_seat, to_table_id, to_seat, created_at)
select s.venue_id, s.id, pg_temp.table_id('Table 22'), 4, s.table_id, s.seat, s.seated_here_at from public.seat_session s where s.id = (select id from sess where who = '212');
select pg_temp.seated('214', '6064', 'Table 23', 3, interval '3 hours', interval '-1 hour');
select pg_temp.seated('213', '6065', 'Table 3', 9, interval '-10 minutes', interval '-10 minutes');
select lives_ok($$ select private.close_stale_visits() $$, 'the morning sweep runs');

select results_eq(
  $$ select s.ended_at = n.began - interval '1 day', s.end_reason, v.closed_at = s.ended_at, v.close_reason
     from public.seat_session s join public.visit v on v.id = s.visit_id, night n where s.id = (select id from sess where who = '216') $$,
  $$ values (true, 'left'::text, true, 'end_of_day'::text) $$,
  'a seat left two nights ends at its own night''s end, whatever the hour, and its visit closes then');
select results_eq(
  $$ select case when n.late then s.ended_at = n.began and v.closed_at = s.ended_at and v.close_reason = 'end_of_day'
                 else s.ended_at is null and v.closed_at is null end
     from public.seat_session s join public.visit v on v.id = s.visit_id, night n where s.id = (select id from sess where who = '217') $$,
  $$ values (true) $$,
  'a seat left last night ends at 06:00 and its player is checked out; before 08:00 it is left to the floor');
select results_eq(
  $$ select case when n.late then s.ended_at = n.began else s.ended_at is null end
     from public.seat_session s, night n where s.id = (select id from sess where who = '212') $$,
  $$ values (true) $$, 'one that moved last night ends at that night''s end too');
select results_eq(
  $$ select case when n.late then s.ended_at = n.began + interval '2 hours' else s.ended_at is null end
     from public.seat_session s, night n where s.id = (select id from sess where who = '214') $$,
  $$ values (true) $$, 'one from last night moved into a seat at 07:00 ends at 08:00, as a seat taken then does (decision 0716), not left open all day');
select results_eq(
  $$ select s.ended_at is null, v.closed_at is null from public.seat_session s join public.visit v on v.id = s.visit_id
     where s.id = (select id from sess where who = '213') $$,
  $$ values (true, true) $$, 'a seat taken tonight and its visit are left alone');
select isnt_empty(
  $$ select 1 from public.outbox_event e where e.event_type = 'seat.left' and (e.payload ->> 'session_id')::uuid = (select id from sess where who = '216') $$,
  'each seat it ends says so, as the floor''s ending does');

select results_eq(
  $$ select g.is_open, r.closed_at = (select ended_at from public.seat_session where id = (select id from sess where who = '216')), r.closed_by_staff_id is null
     from public.game_table g join public.table_run r on r.table_id = g.id
     where g.id = pg_temp.table_id('Table 5') and r.opened_at = (select began - interval '2 days 3 hours' from night) $$,
  $$ values (false, true, true) $$,
  'a table left open from an earlier night with nobody at it closes, its run at its last seat''s end, by nobody');
select results_eq(
  $$ select g.is_open, r.closed_at = n.began from public.game_table g join public.table_run r on r.table_id = g.id, night n
     where g.id = pg_temp.table_id('Table 21') $$,
  $$ values (false, true) $$, 'one nobody ever sat at closes at the end of the night it opened');
select results_eq(
  $$ select g.is_open, r.closed_at = (select seated_here_at from public.seat_session where id = (select id from sess where who = '212'))
     from public.game_table g join public.table_run r on r.table_id = g.id where g.id = pg_temp.table_id('Table 22') $$,
  $$ values (false, true) $$, 'one its players moved away from closes when the last of them moved');
select ok((select is_open from public.game_table where id = pg_temp.table_id('Table 24')), 'a table with a place called to it stays open');
select ok((select is_open from public.game_table where id = pg_temp.table_id('Table 25')), 'one opened tonight stays open');
select ok((select is_open from public.game_table where id = pg_temp.table_id('Table 3')), 'and one with a player tonight');
select is((select count(*)::integer from public.table_run where table_id = pg_temp.table_id('Table 3') and closed_at is null), 1,
  'with its run');

-- A stop in force holds the seats and the tables, and the next run after its release ends them: Ishaan was left at Table 26,
-- opened last afternoon, two nights ago; Table 27 was left open, empty, last afternoon.
select pg_temp.table_of_mine('Table 26', 26, interval '2 days 3 hours');
select pg_temp.table_of_mine('Table 27', 27, interval '15 hours');
select pg_temp.seated('211', '6066', 'Table 26', 5, interval '1 day 20 hours', interval '1 day 20 hours');
insert into public.control_state (venue_id, level, reason, engaged_by_staff_id, engaged_at)
select '00000000-0000-4000-8000-000000000001', 'venue_freeze', 'test 606 freeze', s.id, now()
from public.staff s where s.user_id = '00000000-0000-4000-8000-000000000101' and s.venue_id = '00000000-0000-4000-8000-000000000001';
select lives_ok($$ select private.close_stale_visits() $$, 'the sweep runs during a freeze');
select ok((select ended_at is null from pg_temp.seat('211')), 'and ends no seat');
select ok((select is_open from public.game_table where id = pg_temp.table_id('Table 27')), 'nor closes a table');
update public.control_state set released_at = now(), release_reason = 'test 606 over', released_by_staff_id = engaged_by_staff_id,
  release_second_staff_id = (select s.id from public.staff s where s.user_id = '00000000-0000-4000-8000-000000000102' and s.venue_id = '00000000-0000-4000-8000-000000000001')
where reason = 'test 606 freeze';
select lives_ok($$ select private.close_stale_visits() $$, 'the next run, once released');
select results_eq(
  $$ select s.ended_at = n.began - interval '1 day', v.close_reason, (select not is_open from public.game_table where id = pg_temp.table_id('Table 26'))
     from public.seat_session s join public.visit v on v.id = s.visit_id, night n where s.id = (select id from sess where who = '211') $$,
  $$ values (true, 'end_of_day'::text, true) $$, 'ends the seat, checks its player out and closes the table');
select ok((select not is_open from public.game_table where id = pg_temp.table_id('Table 27')), 'and closes the empty one');

-- A member frozen on their own keeps their seat until the stop is released; the night's other seats end around it.
select pg_temp.table_of_mine('Table 28', 28, interval '2 days 3 hours');
select pg_temp.seated('216', '6067', 'Table 28', 6, interval '1 day 20 hours', interval '1 day 20 hours');
insert into public.control_state (venue_id, level, member_id, reason, engaged_by_staff_id, engaged_at)
select '00000000-0000-4000-8000-000000000001', 'member_freeze', '00000000-0000-4000-8000-000000000216', 'test 606 member freeze', s.id, now()
from public.staff s where s.user_id = '00000000-0000-4000-8000-000000000101' and s.venue_id = '00000000-0000-4000-8000-000000000001';
select lives_ok($$ select private.close_stale_visits() $$, 'the sweep runs with a member frozen');
select results_eq($$ select ended_at is null from public.seat_session where visit_id = '00000000-0000-4000-8000-0000000e6067' $$,
  $$ values (true) $$, 'and leaves the frozen member''s seat, and so their table, as they are');
select ok((select is_open from public.game_table where id = pg_temp.table_id('Table 28')), 'their table stays open');

select * from finish();
rollback;
