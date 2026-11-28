# 0715: Admins export mobiles too

Date: 29 Nov 2026. The owner: "Allow superadmins to export phone numbers as well when they are taking an export of members", then, told the export without them was an admin's, "Admins export mobiles too".

- **What was there.** Since 22 Nov the floor, cashiers and admins see members' mobiles (`members.phone`) a page of the list at a time, and an export, which reads 1,000 a page, carried them for super admins alone. It went by `members.change_phone`, a permission about changing a member's login, not about exports. A super admin's Members export had the Mobile column; the admin's export on 26 Nov had none.
- **What now.** A permission of its own, `members.export_phone`, held by super admins and admins. `private.members_page_json` gives full mobiles in a bulk read to its holders, and the console's Members export carries the Mobile column for them.
- **Unchanged.** The floor and cashiers view mobiles and export none. Identity documents stay with super admins. The Door's and Reports' exports are as they were.
