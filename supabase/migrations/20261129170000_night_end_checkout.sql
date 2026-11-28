-- A night left open ends the next morning (the owner, 29 Nov: "Tables and players did not get auto checked out today").
-- Nothing ended a seat nobody let go of, nor closed a table left open: the floor did, the next day, and the seat was stamped
-- at its night's end (decision 0584). Table 1's nine seats from 26 Nov were still open on 29 Nov, their visits with them.
-- * The 11:10 sweep (private.close_stale_visits) first ends every seat whose session began before tonight, at its night's end:
--   the 06:00 after it last sat down, or when it last moved if that was this morning. Then it closes each earlier night's
--   visit with nothing open, as before. Then it closes each table left open from an earlier night with no seat open and no
--   place called to it, at its last seat's end or move away, or at the end of the night it opened with neither.
-- * A seat from an earlier night ends at its own night's end. Before, it ended at the 06:00 that began tonight, so a seat
--   left two nights read a day more of play; and the two hours' grace after 06:00 is for last night's seats alone.
-- Each seat and table is read again under its locks, so a move, a leave or a seating in between wins. A stop in force, on
-- the venue or the member, holds a seat, and one on the venue holds its tables: a later run ends them once it is released.

-- When a seat from an earlier night ends: at the end of the night it was taken in if it is let go of well into a later
-- day (a seat forgotten overnight earns no hours past its night), else now (a player who stayed past 06:00 is not cut
-- short). Only last night's seat has the two hours' grace; one from the night before or earlier ends at its night's end.
create or replace function private.seat_end_stamp(p_seated_here_at timestamptz, p_now timestamptz)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select case when p_seated_here_at < private.tonight_began(p_now)
               and (p_now > private.tonight_began(p_now) + interval '2 hours'
                    or p_seated_here_at < private.tonight_began(p_now) - interval '1 day')
              then private.tonight_began(p_seated_here_at) + interval '1 day' else p_now end;
$$;

CREATE OR REPLACE FUNCTION private.close_stale_visits()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_candidate uuid;
  v_seat public.seat_session;
  v_member uuid;
  v_visit public.visit;
  v_run record;
begin
  -- Every seat whose session began before tonight ends, once tonight is two hours old (a player who stayed past 06:00 is
  -- not cut short), or whatever the hour when it was last seated before last night.
  for v_candidate in
    select s.id from public.seat_session s
    where s.ended_at is null and s.started_at < private.tonight_began(now())
      and (now() > private.tonight_began(now()) + interval '2 hours' or s.seated_here_at < private.tonight_began(now()) - interval '1 day')
    order by s.started_at
  loop
    begin
      -- One at a time per member, as check-in and seating take it first; then the seat as it is now.
      perform 1 from public.member m where m.id = (select s.member_id from public.seat_session s where s.id = v_candidate) for update;
      select * into v_seat from public.seat_session s where s.id = v_candidate and s.ended_at is null for update;
      if v_seat.id is null then continue; end if;
      perform private.assert_writable(v_seat.venue_id, null, v_seat.member_id);
      -- At the end of the night it last sat down in; when it moved, if it moved after tonight began.
      update public.seat_session
      set ended_at = least(now(), case when v_seat.seated_here_at < private.tonight_began(now())
                                       then private.tonight_began(v_seat.seated_here_at) + interval '1 day' else v_seat.seated_here_at end),
          end_reason = 'left', away_since = null
      where id = v_seat.id;
      perform private.emit(v_seat.venue_id, 'seat.left',
                           jsonb_build_object('session_id', v_seat.id, 'member_id', v_seat.member_id, 'table_id', v_seat.table_id,
                                              'seat', v_seat.seat, 'reason', 'left'), 'seat.left:' || v_seat.id || ':night_end');
    exception
      when sqlstate 'RVFRZ' or sqlstate 'RVMBR' then
        -- A stop in force: a later run ends it once the stop is released.
        continue;
      when others then
        raise warning 'night end: seat % not ended: %', v_candidate, sqlerrm;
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

  -- Every table left open from an earlier night with nobody at it closes: its run at its last seat's end there or its last
  -- move away from it, or with neither at the end of the night it opened; never later than now. The run is closed first,
  -- so the trigger that closes a run finds none open.
  for v_run in
    select r.id, r.venue_id, r.table_id, r.opened_at from public.table_run r join public.game_table g on g.id = r.table_id
    where r.closed_at is null and g.is_open and r.opened_at < private.tonight_began(now())
    order by r.opened_at
  loop
    begin
      perform 1 from public.game_table g where g.id = v_run.table_id and g.is_open for no key update;
      if not found
         or exists (select 1 from public.seat_session s where s.table_id = v_run.table_id and s.ended_at is null)
         or exists (select 1 from public.waitlist_entry e where e.call_table_id = v_run.table_id and e.status = 'waiting' and e.called_at is not null) then
        continue;
      end if;
      perform private.assert_writable(v_run.venue_id);
      update public.table_run
      set closed_at = least(now(), greatest(v_run.opened_at, coalesce(
            greatest((select max(s.ended_at) from public.seat_session s where s.table_id = v_run.table_id and s.ended_at > v_run.opened_at),
                     (select max(m.created_at) from public.seat_move m where m.from_table_id = v_run.table_id and m.created_at > v_run.opened_at)),
            private.tonight_began(v_run.opened_at) + interval '1 day')))
      where id = v_run.id and closed_at is null;
      if found then
        update public.game_table set is_open = false where id = v_run.table_id and is_open;
      end if;
    exception
      when sqlstate 'RVFRZ' or sqlstate 'RVMBR' then
        continue;
      when others then
        raise warning 'night end: table % not closed: %', v_run.table_id, sqlerrm;
    end;
  end loop;
end;
$function$;
