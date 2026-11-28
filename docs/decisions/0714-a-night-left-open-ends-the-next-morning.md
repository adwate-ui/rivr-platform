# 0714: A night left open ends the next morning

Date: 29 Nov 2026. The owner: "Tables and players did not get auto checked out today", then "Yes, at 11:10 IST". This replaces decision 0584's "Nothing ends the seats".

- **What was there.** Nothing ended a seat nobody let go of, nor closed a table left open. The floor did, often the next afternoon, and the seat was stamped at its night's end (`private.seat_end_stamp`), which read as automatic. Table 1's nine seats from 26 Nov were still open on 29 Nov, so their visits could not close either.
- **The 11:10 sweep** (`private.close_stale_visits`, `close-stale-visits`) now does three things in order.
  - It ends every seat taken before tonight began, at its night's end, as the floor's Leave would after 08:00, with `seat.left` as before.
  - It closes each earlier night's visit with nothing open in it, as decision 0696 has it.
  - It closes each table left open from an earlier night with no seat open and no place called to it. Its run closes at its last seat's end, or, with none, at the end of the night it opened; `closed_by_staff_id` is empty.
- **A seat's own night.** A seat from an earlier night now ends at the 06:00 after it was taken. Before, it ended at the 06:00 that began tonight, so a seat left two nights read a day more of play: Table 1's would have read about 31 hours each.
- **Kept.** The 06:15 `floor.seats_left_open` alert, so the floor can still act first. A player who stays past 06:00 is still not cut short before 08:00; by 11:10 a seat from last night ends at 06:00. A stop in force holds a venue's seats and tables, as it holds its visits, until the next run after its release.
