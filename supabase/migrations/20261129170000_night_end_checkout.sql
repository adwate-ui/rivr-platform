-- A night left open ends the next morning (the owner, 29 Nov: "Tables and players did not get auto checked out today").
-- Nothing ended a seat nobody let go of, nor closed a table left open: the floor did, the next day, and the seat was stamped
-- at its night's end (decision 0584). Table 1's nine seats from 26 Nov were still open on 29 Nov, their visits with them.
-- * The 11:10 sweep (private.close_stale_visits) first ends every seat taken before tonight began, at its night's end
--   (private.seat_end_stamp); then it closes each earlier night's visit with nothing open, as before; then it closes each
--   table left open from an earlier night with no seat open and no place called to it, at its last seat's end, or at the
--   end of the night it opened with none.
-- * A seat from an earlier night ends at its own night's end, the 06:00 after it was taken. Before, it ended at the 06:00
--   that began tonight, so a seat left two nights read a day more of play.
-- A stop in force holds a venue's seats and tables, as it holds its visits: a later run ends them once it is released.

-- When a seat from an earlier night ends: at the end of the night it was taken in if it is let go of well into a later
-- day (a seat forgotten overnight earns no hours past its night), else now (a player who stayed past 06:00 is not cut short).
create or replace function private.seat_end_stamp(p_seated_here_at timestamptz, p_now timestamptz)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select case when p_seated_here_at < private.tonight_began(p_now) and p_now > private.tonight_began(p_now) + interval '2 hours'
              then private.tonight_began(p_seated_here_at) + interval '1 day' else p_now end;
$$;

CREATE OR REPLACE FUNCTION private.close_stale_visits()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_session public.seat_session;
  v_member uuid;
  v_visit public.visit;
  v_run record;
begin
  -- Every seat taken before tonight began ends, at its night's end, as the floor's end_seat would end it after 08:00.
  for v_session in
    select s.* from public.seat_session s where s.ended_at is null and s.seated_here_at < private.tonight_began(now())
    order by s.seated_here_at
  loop
    begin
      -- One at a time per member, as check-in and seating take it first.
      perform 1 from public.member m where m.id = v_session.member_id for update;
      perform private.assert_writable(v_session.venue_id);
      update public.seat_session
      set ended_at = private.seat_end_stamp(v_session.seated_here_at, now()), end_reason = 'left', away_since = null
      where id = v_session.id and ended_at is null;
      if found then
        perform private.emit(v_session.venue_id, 'seat.left',
                             jsonb_build_object('session_id', v_session.id, 'member_id', v_session.member_id, 'table_id', v_session.table_id,
                                                'seat', v_session.seat, 'reason', 'left'), 'seat.left:' || v_session.id || ':night_end');
      end if;
    exception
      when sqlstate 'RVFRZ' or sqlstate 'RVMBR' then
        -- A stop in force: a later run ends it once the stop is released.
        continue;
      when others then
        raise warning 'night end: seat % not ended: %', v_session.id, sqlerrm;
    end;
  end loop;

  for v_member in
    select v.member_id from public.visit v where v.closed_at is null and v.opened_at < private.tonight_began(now())
  loop
    begin
      perform 1 from public.member m where m.id = v_member for update;
      -- An earlier night's visit with nothing open ends at its last seat's end, even one that ended a little after 06:00
      -- (the owner, #1095). Check-in and seating keep private.close_stale_visit's narrower rule.
      select * into v_visit from public.visit v
      where v.member_id = v_member and v.closed_at is null and v.opened_at < private.tonight_began(now());
      if v_visit.id is not null and not exists (select 1 from public.seat_session s where s.visit_id = v_visit.id and s.ended_at is null) then
        perform private.close_visit(v_member, coalesce((select max(s.ended_at) from public.seat_session s where s.visit_id = v_visit.id),
                                                       v_visit.opened_at), 'end_of_day');
      end if;
    exception
      when sqlstate 'RVFRZ' or sqlstate 'RVMBR' then
        continue;
      when others then
        raise warning 'stale visit: member % not closed: %', v_member, sqlerrm;
    end;
  end loop;

  -- Every table left open from an earlier night with nobody at it closes, at its last seat's end, or with none at the end of
  -- the night it opened; never later than now. Its run is closed first, so the trigger that closes a run finds none open.
  for v_run in
    select r.id, r.venue_id, r.table_id, r.opened_at from public.table_run r join public.game_table g on g.id = r.table_id
    where r.closed_at is null and g.is_open and r.opened_at < private.tonight_began(now())
      and not exists (select 1 from public.seat_session s where s.table_id = r.table_id and s.ended_at is null)
      and not exists (select 1 from public.waitlist_entry e where e.call_table_id = r.table_id and e.status = 'waiting' and e.called_at is not null)
    order by r.opened_at
  loop
    begin
      perform 1 from public.game_table g where g.id = v_run.table_id for update;
      perform private.assert_writable(v_run.venue_id);
      update public.table_run
      set closed_at = least(now(), greatest(v_run.opened_at, coalesce(
            (select max(s.ended_at) from public.seat_session s where s.table_id = v_run.table_id and s.ended_at > v_run.opened_at),
            private.tonight_began(v_run.opened_at) + interval '1 day')))
      where id = v_run.id and closed_at is null;
      update public.game_table set is_open = false where id = v_run.table_id and is_open;
    exception
      when sqlstate 'RVFRZ' or sqlstate 'RVMBR' then
        continue;
      when others then
        raise warning 'night end: table % not closed: %', v_run.table_id, sqlerrm;
    end;
  end loop;
end;
$function$;
