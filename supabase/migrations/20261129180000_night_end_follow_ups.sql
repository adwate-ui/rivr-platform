-- The night-end sweep's follow-ups (#1146; the owner, 29 Nov).
-- * A seat taken in the two hours after 06:00 and forgotten ends at 08:00 that morning, the end of the night's grace, not at
--   the next 06:00 (about 23 hours of play); a table opened then and left empty closes at 08:00 too (the owner: "End it at
--   08:00"). A seat taken tonight still ends when it is let go: the rule is for a seat from an earlier club day.
-- * The sweep never waits on a table the floor is using (nowait): one it cannot lock now waits for the next run.
-- * A seat ended at a time already past, by the sweep or the floor letting a forgotten seat go, sends no "seat released"
--   notice: it would reach the member hours late.

-- The end of the night a moment belongs to: the 06:00 after it, or 08:00 for a moment in the two hours after 06:00, which
-- the night's grace still covers.
create function private.night_end_of(p_at timestamptz)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select case when p_at < private.tonight_began(p_at) + interval '2 hours' then private.tonight_began(p_at) + interval '2 hours'
              else private.tonight_began(p_at) + interval '1 day' end;
$$;
revoke execute on function private.night_end_of(timestamptz) from public, anon, authenticated;

-- When a seat ends. One taken tonight ends when it is let go. One from last night ends at 06:00, unless it is let go in the
-- two hours after (a player who stayed past 06:00 is not cut short). One from an earlier club day ends at its night's end.
create or replace function private.seat_end_stamp(p_seated_here_at timestamptz, p_now timestamptz)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select case when p_seated_here_at >= private.tonight_began(p_now) then p_now
              when private.night_end_of(p_seated_here_at) = private.tonight_began(p_now)
                   and p_now < private.tonight_began(p_now) + interval '2 hours' then p_now
              else private.night_end_of(p_seated_here_at) end;
$$;

-- As 20261129170000_night_end_checkout.sql made it, with night_end_of for each night's end and nowait on a table.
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
  -- Every seat whose session began before tonight ends: last night's once tonight is two hours old (a player who stayed past
  -- 06:00 is not cut short), an older one whatever the hour.
  for v_candidate in
    select s.id from public.seat_session s
    where s.ended_at is null and s.started_at < private.tonight_began(now())
      and (now() > private.tonight_began(now()) + interval '2 hours' or private.night_end_of(s.seated_here_at) < private.tonight_began(now()))
    order by s.started_at
  loop
    begin
      -- One at a time per member, as check-in and seating take it first; then the seat as it is now.
      perform 1 from public.member m where m.id = (select s.member_id from public.seat_session s where s.id = v_candidate) for update;
      select * into v_seat from public.seat_session s where s.id = v_candidate and s.ended_at is null for update;
      if v_seat.id is null then continue; end if;
      perform private.assert_writable(v_seat.venue_id, null, v_seat.member_id);
      -- At the end of the night it last sat down in (08:00 for one taken, or moved into, in the two hours after 06:00); when it
      -- moved, if it moved later this morning.
      update public.seat_session
      set ended_at = least(now(), case when v_seat.seated_here_at < private.tonight_began(now()) + interval '2 hours'
                                       then private.night_end_of(v_seat.seated_here_at) else v_seat.seated_here_at end),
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
  -- move away from it, or with neither at the end of the night it opened (08:00 for one opened in the two hours after 06:00);
  -- never later than now. The run is closed first, so the trigger that closes a run finds none open.
  for v_run in
    select r.id, r.venue_id, r.table_id, r.opened_at from public.table_run r join public.game_table g on g.id = r.table_id
    where r.closed_at is null and g.is_open and r.opened_at < private.tonight_began(now())
    order by r.opened_at
  loop
    begin
      -- Never waits on a table the floor is using: a table it cannot lock now is left to the next run (#1146).
      perform 1 from public.game_table g where g.id = v_run.table_id and g.is_open for no key update nowait;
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
            private.night_end_of(v_run.opened_at))))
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

-- As 20261103020000_members_are_told.sql made it, with no notice for a seat ended at a time already past: the sweep's, or a
-- forgotten seat the floor lets go of, which would reach the member hours late.
create or replace function private.notify_seat_released()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if private.is_practice_venue(new.venue_id) or new.ended_at < now() - interval '10 minutes' then
    return null;
  end if;
  perform private.emit(new.venue_id, 'member.notice',
    jsonb_build_object('member_id', new.member_id, 'notice', 'seat_released',
                       'params', jsonb_build_array((select g.name from public.game_table g where g.id = new.table_id), new.seat::text)),
    'member.notice:seat_released:' || new.id);
  return null;
end;
$$;
