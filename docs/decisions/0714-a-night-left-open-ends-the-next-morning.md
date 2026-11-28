# 0714: A night left open ends the next morning

Date: 29 Nov 2026. The owner: "Tables and players did not get auto checked out today", then "Yes, at 11:10 IST". This replaces decision 0584's "Nothing ends the seats".

- **What was there.** Nothing ended a seat nobody let go of, nor closed a table left open. The floor did, often the next afternoon, and the seat was stamped at its night's end (`private.seat_end_stamp`), which read as automatic. Table 1's nine seats from 26 Nov were still open on 29 Nov, so their visits could not close either.
- **The 11:10 sweep** (`private.close_stale_visits`, `close-stale-visits`) now does three things in order.
  - It ends every seat whose session began before tonight, at the end of the night it last sat down in, or when it moved if that was this morning, with `seat.left` as the floor's Leave sends.
  - It closes each earlier night's visit with nothing open in it, as decision 0696 has it.
  - It closes each table left open from an earlier night with no seat open and no place called to it. The run closes at its last seat's end or move away there, or, with neither, at the end of the night it opened; `closed_by_staff_id` is empty.
- **A seat's own night.** A seat from an earlier night ends at the 06:00 after it was taken, not at the 06:00 that began tonight (Table 1's would have read about 31 hours). The two hours' grace after 06:00 is for last night's seats alone: the sweep never ends one before 08:00, and the floor's Leave before 08:00 still ends it then.
- **Held and re-read.** Each seat and table is read again under its locks, so a move, a leave or a seating in between wins. A stop on the venue holds its seats and tables, and one on a member holds that member's seat, until the next run after the release. The 06:15 `floor.seats_left_open` alert stays.
- **Left as they are.** A table run left open across several nights before this, Table 1's from 24 Nov, closes as one run at its last seat's end. A seat on the Leaving list that the sweep ends still sends its `seat_released` notice, late; nothing delivers it to members today.

**Superseded by 0716** in part: a seat taken in the two hours after 06:00 ends at 08:00, the sweep never waits on a table, and a seat ended at a time already past sends no seat-released notice.
