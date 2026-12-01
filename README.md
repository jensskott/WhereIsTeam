# Where is team (WoW Forever)

LFG group finder add-on for WoW Forever: filter by role, class, ranged/melee and level, sort, whisper templates, smart invite and auto-invite on "inv". Works inside Blizzard's own Looking For Group window.

Version 0.4.0 · MIT licensed

Adds filters, sorting, whisper buttons and smart invites inside the built-in Looking For Group window.
Blizzard's dungeon picker, Refresh button and "List yourself" tab work exactly as before.

## Open it
- Open the Looking For Group window as normal. Where is team replaces the list area and adds a drawer on the right.
- "Default view" (bottom bar) switches back to Blizzard's list; the "Where is team" button switches back.
- Minimap button: left-click opens Settings (templates, rules), right-click switches the in-window view on/off, drag to move.
- `/wit` opens the standalone window, `/wit skin` toggles the in-window view, `/wit debug`, `/wit reset`.

## Solo: finding a group
1. List yourself in Blizzard's "List yourself" tab as normal, with your roles ticked.
2. The drawer says **Looking for: Auto: groups (I'm solo)**. Your roles are taken from the ones you ticked in your Blizzard listing.
3. "Only groups with a spot for me" shows just the groups with a free Tank / Healer / DPS spot for you. The Role column shows what each group needs.
4. Press **Whisper** on a group: it sends your "Ask to join" message with your role. When that leader invites you, it's accepted automatically.

## Leader: finding players
1. List your group as normal. The drawer switches to **players** and shows your setup.
2. "Roles: what my group is missing" is on by default. Untick it to pick roles yourself. Add ranged/melee, classes and a level range if you want.
3. Press **Apply setup**. Until you do, every player shows. You can change it any time, even while listed.
4. Whisper / Invite on each row, or tick Smart invite and use Invite (N) / Whisper (N).
5. Sort with the column headers (Class, Role, Lvl) or the Sort button.

**Smart invite** fills a 1 tank / 1 healer / 3 DPS group: it stops when each role is filled, counts people you've already invited, and skips classes already in your group. To allow more of a class (say, two mages), tick that class in your setup, or untick "No duplicate classes".

**Spam filter** (Settings): hides listings with words like "gold", "boost", "wts" or links, and notes copy-pasted by 3+ different players. Edit the word list or turn it off in Settings.

**If something breaks**, only that part switches off until /reload, and Blizzard's own list comes back. `/wit debug` shows what failed.

Dungeons are chosen with Blizzard's own dungeon picker at the top of the window.

## In-game test checklist
1. "Where is team: loaded" appears in chat.
2. Open Looking For Group, pick a category, press Refresh: our list fills, the drawer is on the right.
3. Default view / Where is team buttons switch between Blizzard's list and ours.
4. Make a setup, Apply it, check only matching people show. Show everyone clears it.
5. Sort by Class, Role, Level.
6. Whisper a group (solo) and a player (as leader): check the messages.
7. Have a whispered leader invite you: accepted automatically.
8. Smart invite: pop-up on match after Refresh; keyword "inv" from a matching player invites them.
9. Minimap button left / right click and drag.

Report Lua errors with `/console scriptErrors 1` turned on.

## Support
If Where is team saves you time, you can say thanks at https://ko-fi.com/jensskott. Bug reports and ideas are just as welcome: https://github.com/jensskott/WhereIsTeam/issues

## Development
- `lua5.1 tests/test.lua .` runs the tests against a mock WoW API (also runs on every push).
- Tag a version (`git tag v0.4.1 && git push --tags`) to build a release zip with the BigWigs packager.
