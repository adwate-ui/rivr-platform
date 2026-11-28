# 0716: The night-end sweep's follow-ups

Date: 29 Nov 2026. Issue #1146 and the owner's answers of 29 Nov, asked one at a time; builds on decisions 0714 and 0715.

- **A seat taken, or moved into, in the two hours after 06:00.** Forgotten, it ends at 08:00 that morning, the end of the night's grace (`private.night_end_of`), not the next 06:00. An empty table opened then closes at 08:00 too. The owner: "End it at 08:00". A seat taken tonight still ends when it is let go, so a morning game is not cut short; one from last night moved after 08:00 ends when it moved, as 0714 has it.
- **No waiting on the floor.** The 11:10 sweep takes a table's lock with `nowait`: a table it cannot lock at once waits for the next run.
- **No late notice.** A seat ended at a time already past, by the sweep or the floor letting a forgotten seat go, sends no "seat released" notice.
- **Bulk reads of mobiles are recorded.** `members_page_json` writes `export.member_phones` (rows, page, page size; never a number) when it gives full mobiles in a page of more than 50, and `members_of_tier`, which no app calls but which reads up to 5,000, does the same; both are volatile now. Activity shows each as an export's line, "Read mobile numbers · Members (142)". Reads that stay unrecorded, as before: anyone who reads mobiles can page through them 50 at a time, and a super admin's member search returns up to 200 with full mobiles.
- **The privacy notice** now says erasures are made again "as soon as the restore is done" (the owner: "Reword it"); the runbook says so too.
- **Kept as they are, by the owner's choice.** Table runs left open over several nights before 0714 stay as recorded ("Accept them as they are"). The working copy of the backup key stays on the drill computer ("Keep it here").
- **Settings changed, not code.** The `production` environment deploys from `release-*` tags alone; `main` was removed ("Remove main").
