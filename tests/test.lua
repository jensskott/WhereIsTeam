-- Mock WoW API test harness for Where is team. Run from the repo root: lua5.1 tests/test.lua .
local dir = arg[1] or "."
local passed, failed = 0, 0
local function ok(cond, msg)
  if cond then passed = passed + 1 else failed = failed + 1 print("FAIL: " .. msg) end
end

---------------------------------------------------------------- stubs
local Stub = {}
local noop = function() end
Stub.__index = function(t, k)
  local m = rawget(Stub, k)
  if m then return m end
  return noop
end
local allFrames = {}
local function newStub(name)
  local s = setmetatable({ scripts = {}, shown = true, text = "", checked = false, enabled = true, name = name }, Stub)
  table.insert(allFrames, s)
  return s
end
function Stub:SetScript(k, fn) self.scripts[k] = fn end
function Stub:HookScript(k, fn) local old = self.scripts[k]; self.scripts[k] = function(...) if old then old(...) end fn(...) end end
function Stub:GetScript(k) return self.scripts[k] end
function Stub:Show() local was = self.shown self.shown = true if not was and self.scripts.OnShow then self.scripts.OnShow(self) end end
function Stub:Hide() self.shown = false end
function Stub:IsShown() return self.shown end
function Stub:SetShown(v) self.shown = v and true or false end
function Stub:SetText(t) self.text = t == nil and "" or tostring(t) end
function Stub:GetText() return self.text end
function Stub:SetChecked(v) self.checked = v and true or false end
function Stub:GetChecked() return self.checked end
function Stub:SetEnabled(v) self.enabled = v end
function Stub:HasFocus() return false end
function Stub:GetFrameLevel() return 1 end
function Stub:CreateFontString() return newStub() end
function Stub:CreateTexture() return newStub() end
function Stub:Click(btn) if self.scripts.OnClick then self.scripts.OnClick(self, btn or "LeftButton") end end

local events = {}
function Stub:RegisterEvent(e) events[e] = events[e] or {} table.insert(events[e], self) end

function CreateFrame(_, name, parent, template)
  local f = newStub(name)
  f.shown = (name == nil) -- named frames we build start hidden after :Hide anyway
  f.shown = true
  if name then _G[name] = f end
  return f
end
UIParent = newStub("UIParent")
UISpecialFrames = {}
GameTooltip = newStub("GameTooltip")
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(_G.CHAT, m) end }
CHAT = {}
RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1 } end })
SOUNDKIT = { READY_CHECK = 1 }
PlaySound = noop
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
unpack = unpack or table.unpack

local clock = 1000
function GetTime() return clock end
local timers = {}
C_Timer = {
  After = function(_, fn) table.insert(timers, fn) end,
  NewTicker = function() return {} end,
}
local function flushTimers() local n = 0 while #timers > 0 and n < 100 do table.remove(timers, 1)() n = n + 1 end end

function hooksecurefunc(tbl, name, fn)
  local orig = tbl[name]
  tbl[name] = function(...) local r = { orig(...) } fn(...) return unpack(r) end
end

-- secret values: any value that is the SECRET sentinel
local SECRET = setmetatable({}, { __tostring = function() return "SECRET" end, __eq = function() error("compared a secret") end })
function issecretvalue(v) return v == nil and false or rawequal(v, SECRET) end

-- party
local groupSize = 3
function GetNumGroupMembers() return groupSize end
function UnitGroupRolesAssigned(u)
  local roles = { player = "TANK", party1 = "HEALER", party2 = "DAMAGER" }
  return roles[u] or "NONE"
end
function UnitExists(u) return u == "player" or u == "party1" or u == "party2" end
local unitClasses = { player = "WARRIOR", party1 = "PRIEST", party2 = "ROGUE" }
function UnitClass(u) local c = unitClasses[u or "player"] or "WARRIOR" return c:sub(1,1) .. c:sub(2):lower(), c end
function UnitName(u) local n = { party1 = "Holy", party2 = "Stab" } return n[u] end
function UnitLevel() return 60 end

local whispers, invites, accepted, searches = {}, {}, 0, {}
C_ChatInfo = { SendChatMessage = function(msg, kind, _, target) table.insert(whispers, { msg = msg, kind = kind, target = target }) end }
local blizzRoles = { tank = false, healer = false, dps = true }
C_LFGListRoles = { GetRoles = function() return blizzRoles end }
C_PartyInfo = { InviteUnit = function(n) table.insert(invites, n) end }
function AcceptGroup() accepted = accepted + 1 end
local hidden = {}
function StaticPopup_Hide(n) hidden[n] = true end

-- fake LFG data
local P = function(name, cls, clsName, lvl, t, h, d, area, spec, leader)
  return { name = name, classFilename = cls, className = clsName, level = lvl, areaName = area, specName = spec,
           isLeader = leader, assignedRole = "NONE", lfgRoles = { tank = t, healer = h, dps = d } }
end
local listings = {
  [1] = { info = { numMembers = 1, leaderName = "Ysolde", age = 120, comment = "LF Scholo", activityIDs = { 10 } },
          members = { P("Ysolde", "MAGE", "Mage", 60, false, false, true, "Eastern Plaguelands") } },
  [2] = { info = { numMembers = 1, leaderName = "Morvek", age = 300, comment = "", activityIDs = { 10, 11 } },
          members = { P("Morvek", "WARLOCK", "Warlock", 59, false, false, true, "Felwood") } },
  [3] = { info = { numMembers = 1, leaderName = "Dorr-OtherRealm", age = 30, comment = "prot", activityIDs = { 10 } },
          members = { P("Dorr-OtherRealm", "WARRIOR", "Warrior", 60, true, false, true, "Ironforge") } },
  [4] = { info = { numMembers = 1, leaderName = "Lumen", age = 60, comment = "", activityIDs = { 11 } },
          members = { P("Lumen", "PRIEST", "Priest", 58, false, true, false, "Stormwind City") } },
  [5] = { info = { numMembers = 1, leaderName = "Brisa", age = 90, comment = "", activityIDs = { 10 } },
          members = { P("Brisa", "DRUID", "Druid", 60, false, false, true, "Moonglade") } },
  [6] = { info = { numMembers = 3, leaderName = "Kett", age = 45, comment = "need heals", activityIDs = { 12 } },
          members = { P("Kett", "ROGUE", "Rogue", 60, false, false, true, "Blackrock Mountain", nil, true),
                      P("Ash", "PALADIN", "Paladin", 60, false, true, false, "Blackrock Mountain"),
                      P("Fen", "HUNTER", "Hunter", 59, false, false, true, "Blackrock Mountain") } },
  [7] = { info = { numMembers = 1, leaderName = "Me", age = 1, hasSelf = true }, members = { P("Me", "WARRIOR", "Warrior", 60, true, false, false, "") } },
  [8] = { info = { numMembers = 1, leaderName = "Gone", age = 1, isDelisted = true }, members = { P("Gone", "MAGE", "Mage", 60, false, false, true, "") } },
  [10] = { info = { numMembers = 2, leaderName = "Vera", age = 15, comment = "", activityIDs = { 10 } },
          members = { P("Vera", "WARRIOR", "Warrior", 60, false, false, true, "Felwood", nil, true), P("Ox", "WARRIOR", "Warrior", 60, true, false, false, "Felwood") } },
  [9] = { info = { numMembers = 1, leaderName = SECRET, age = 5 }, members = { P(SECRET, SECRET, SECRET, SECRET, SECRET, SECRET, SECRET, SECRET) } },
}
local ACT = { [10] = "Scholomance", [11] = "Stratholme", [12] = "UBRS" }
C_LFGList = {
  Search = function(...) table.insert(searches, { n = select("#", ...), ... }) end,
  GetAvailableCategories = function() return { 2 } end,
  GetSearchResults = function() local ids = {} for i = 1, 10 do ids[i] = i end return #ids, ids end,
  GetSearchResultInfo = function(id) local l = listings[id] local t = {} for k, v in pairs(l.info) do t[k] = v end t.searchResultID = id return t end,
  GetSearchResultPlayerInfo = function(id, i) return listings[id].members[i] end,
  GetSearchResultMemberCounts = function(id)
    if id == 6 then return { TANK = 0, HEALER = 1, DAMAGER = 2, TANK_REMAINING = 1, HEALER_REMAINING = 0, DAMAGER_REMAINING = 1 } end
    if id == 10 then return { TANK = 1, HEALER = 0, DAMAGER = 1, TANK_REMAINING = 0, HEALER_REMAINING = 1, DAMAGER_REMAINING = 2 } end
    return { TANK = 0, HEALER = 0, DAMAGER = 0, TANK_REMAINING = 1, HEALER_REMAINING = 1, DAMAGER_REMAINING = 3 }
  end,
  GetActivityInfoTable = function(id) return { fullName = ACT[id] .. " (full)", shortName = ACT[id] } end,
}

SlashCmdList = {}
Minimap = newStub("Minimap")
function Minimap:GetWidth() return 140 end
function GetCursorPosition() return 0, 0 end

---------------------------------------------------------------- load addon
local ns = {}
for _, file in ipairs({ "Core.lua", "UI.lua" }) do
  local chunk = assert(loadfile(dir .. "/" .. file))
  chunk("WhereIsTeam", ns)
end
local WIT = ns

local function fire(event, ...)
  for _, f in ipairs(events[event] or {}) do f.scripts.OnEvent(f, event, ...) end
end

fire("ADDON_LOADED", "WhereIsTeam")
ok(WIT.db ~= nil, "db initialised on ADDON_LOADED")
fire("PLAYER_LOGIN")
ok(#CHAT > 0 and CHAT[#CHAT]:find("loaded"), "login message printed")

-- the native window searches: we capture its arguments
C_LFGList.Search(2, 0, 0, nil, false, nil, { 10, 11 })
ok(WIT.lastSearchArgs and WIT.lastSearchArgs[1] == 2 and WIT.lastSearchArgs.n == 7, "search args captured by hook")

fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
ok(#WIT.results == 7, "7 usable listings read (self, delisted and secret skipped): got " .. #WIT.results)
ok(#WIT.view == 5, "default view shows 5 solo players: got " .. #WIT.view)
local dorr = WIT:FindByName("dorr")
ok(dorr and dorr.activity == "Scholomance", "activity name resolved")
local grp = WIT:FindByName("Kett")
ok(grp and grp.numMembers == 3 and #grp.members == 3 and grp.leader.name == "Kett", "group members read with leader")

---------------------------------------------------------------- setups + filters
local F = WIT.db.filters
local function names() local t = {} for _, e in ipairs(WIT.view) do table.insert(t, WIT.ShortName(e.leaderName)) end table.sort(t) return table.concat(t, ",") end
-- I'm in a group of 3, so AUTO shows players; no setup applied yet = everyone
ok(WIT:ShowMode() == "PLAYERS", "auto show mode: players when I have a group")
ok(WIT.db.activeSetup == 0 and names() == "Brisa,Dorr,Lumen,Morvek,Ysolde", "no setup applied shows everyone: " .. names())
ok(#WIT:RuleMatches() == 0, "smart invite does nothing without an applied setup")
local ST = WIT:EditSetup()
ok(ST and ST.name == "My setup" and ST.autoRoles, "default setup exists with auto roles")
-- editing a setup that is not applied changes nothing
ST.autoRoles = false
ST.roles = { TANK = true, HEALER = false, DAMAGER = false } WIT:SetupChanged()
ok(names() == "Brisa,Dorr,Lumen,Morvek,Ysolde", "editing an unapplied setup does not filter")
WIT:ApplySetup()
ok(names() == "Dorr", "applied tank setup -> Dorr, got " .. names())
ST.roles = { TANK = false, HEALER = false, DAMAGER = true } ST.dpsType = "RANGED" WIT:SetupChanged()
ok(names() == "Brisa,Morvek,Ysolde", "live edit of applied setup: ranged dps got " .. names())
ST.dpsType = "MELEE" WIT:SetupChanged()
ok(names() == "Brisa,Dorr", "melee dps -> Brisa,Dorr got " .. names())
ST.dpsType = "ANY" ST.roles = { TANK = true, HEALER = true, DAMAGER = true }
ST.classes = { MAGE = true, WARLOCK = true } WIT:SetupChanged()
ok(names() == "Morvek,Ysolde", "class filter got " .. names())
ST.classes = {} ST.minLevel = 60 ST.maxLevel = 60 WIT:SetupChanged()
ok(names() == "Brisa,Dorr,Ysolde", "level 60 only got " .. names())
ST.minLevel = 1
ST.activities = { [11] = true } WIT:SetupChanged()
ok(names() == "Lumen,Morvek", "dungeon filter (Stratholme) got " .. names())
ST.activities = {}
F.text = "scholo" WIT:Rebuild()
ok(names() == "Brisa,Dorr,Morvek,Ysolde", "text search on dungeon got " .. names())
F.text = ""
F.show = "GROUPS" WIT:Rebuild()
-- I'm DPS (from Blizzard's listing roles): Kett needs tank+dps, Vera needs healer+dps -> both
ok(names() == "Kett,Vera", "groups needing a dps got " .. names())
WIT.db.myRoles = { TANK = true } WIT:Rebuild()
ok(names() == "Kett", "as a tank only Kett has a spot: " .. names())
WIT.db.myRoles = { HEALER = true } WIT:Rebuild()
ok(names() == "Vera", "as a healer only Vera: " .. names())
ok(WIT.NeedsText(WIT:FindByName("Kett")) == "Needs Tank, DPS", "needs text: " .. WIT.NeedsText(WIT:FindByName("Kett")))
ok(WIT.NeedsText(WIT:FindByName("Vera")) == "Needs Healer, 2 DPS", "needs text 2")
F.groupNeedsMe = false WIT:Rebuild()
ok(names() == "Kett,Vera", "need-me filter off shows all groups")
F.groupNeedsMe = true
WIT.db.myRoles = {} WIT:Rebuild()
ok(WIT:MyRoleText() == "DPS" and select(2, WIT:MyRoles()) == "blizzard", "my roles from Blizzard listing")
WIT.db.sortKey = "role" WIT.db.sortAsc = true WIT:Rebuild()
ok(WIT.view[1].leaderName == "Kett", "groups sorted by role need: tank first")
WIT.db.sortKey = "name"
F.show = "AUTO"
-- auto roles: party has tank+healer+1 dps assigned -> missing dps only
ST.autoRoles = true WIT:SetupChanged()
ok(names() == "Brisa,Dorr,Morvek,Ysolde", "auto roles = what my group is missing (dps) got " .. names())
ok(WIT:SetupSummary(ST):find("missing: DPS"), "summary shows missing roles: " .. WIT:SetupSummary(ST))
local known = WIT:KnownActivities()
ok(#known == 3 and known[1].name == "Scholomance", "known dungeons from results")
-- my own listing tells the roles: pretend my listing shows tank + 2 healers
listings[7].info.numMembers = 3
listings[7].members = { P("Me", "WARRIOR", "Warrior", 60, true, false, false, ""), P("H1", "PRIEST", "Priest", 60, false, true, false, ""), P("H2", "DRUID", "Druid", 60, false, true, false, "") }
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
ok(WIT.selfEntry and WIT:FilledRoles().HEALER == 2, "roles read from my own listing")
listings[7].info.numMembers = 1
listings[7].members = { P("Me", "WARRIOR", "Warrior", 60, true, false, false, "") }
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
ST.autoRoles = false ST.roles = { TANK = true, HEALER = true, DAMAGER = true } WIT:SetupChanged()
-- setups: new / delete
WIT:NewSetup()
ok(#WIT.db.setups == 2 and WIT.db.editSetup == 2 and WIT.db.activeSetup == 1, "new setup becomes the edited one")
ok(WIT:DeleteSetup() and #WIT.db.setups == 1 and WIT.db.activeSetup == 1, "delete setup keeps applied one")
ok(not WIT:DeleteSetup(), "cannot delete the last setup")
WIT:ClearSetup()
ok(WIT.db.activeSetup == 0 and #WIT.view == 5, "show everyone clears")
WIT:ApplySetup(1)

---------------------------------------------------------------- sorting
WIT.db.sortKey, WIT.db.sortAsc = "level", false WIT:Rebuild()
ok(WIT.view[#WIT.view].leaderName == "Lumen", "sort level desc puts 58 last")
WIT.db.sortKey, WIT.db.sortAsc = "age", true WIT:Rebuild()
ok(WIT.view[1].leaderName == "Dorr-OtherRealm", "sort by newest first")
WIT.db.sortKey, WIT.db.sortAsc = "name", true WIT:Rebuild()
ok(WIT.view[1].leaderName == "Brisa", "sort by name")

---------------------------------------------------------------- templates + whisper
ST.roles = { TANK = false, HEALER = false, DAMAGER = true } ST.dpsType = "RANGED" WIT:SetupChanged()
local ys = WIT:FindByName("Ysolde")
local msg = WIT:FillTemplate("Hey {name}! {level} {class} for {dungeon}? We need a {role}. {myclass} {myrole} {open} {bogus}", ys)
ok(msg == "Hey Ysolde! 60 Mage for Scholomance? We need a ranged DPS. Warrior DPS 2 {bogus}", "template filled: " .. msg)
ok(WIT.DpsKind("DRUID", "Balance") == "RANGED" and WIT.DpsKind("SHAMAN", "Enhancement") == "MELEE" and WIT.DpsKind("SHAMAN") == "EITHER", "dps kind by spec")
ok(WIT.hasKeyword("inv pls!", "inv") and WIT.hasKeyword("can I get an INV?", "inv") and not WIT.hasKeyword("invite me", "inv"), "keyword matching")

WIT:WhisperEntry(ys) WIT:WhisperEntry(WIT:FindByName("Morvek")) flushTimers()
ok(#whispers == 2 and whispers[1].kind == "WHISPER" and whispers[1].target == "Ysolde", "whispers sent through queue")
ok(WIT.whispered["ysolde"], "whispered tracked")

---------------------------------------------------------------- invites
WIT.db.rule.enabled = true
F.hideWhispered = false
WIT:Rebuild()
local m = WIT:RuleMatches()
ok(#m == 3, "3 rule matches (ranged dps solo): " .. #m)
local n = WIT:InviteMatches()
ok(n == 2 and #invites == 2, "invites capped at 2 open slots, got " .. n)
ok(WIT.invited["brisa"] and WIT.invited["morvek"] and not WIT.invited["ysolde"], "first two matches by sort order invited")
local before = #invites
WIT:Invite(invites[1])
ok(#invites == before, "never invite the same player twice")

---------------------------------------------------------------- keyword auto-invite
WIT.invited = {} WIT.pending = {} invites = {} C_PartyInfo.InviteUnit = function(nm) table.insert(invites, nm) end
fire("CHAT_MSG_WHISPER", "inv pls", "Morvek")
ok(invites[1] == "Morvek", "keyword whisper from a match auto-invites")
fire("CHAT_MSG_WHISPER", "inv pls", "Lumen") -- healer, does not match ranged filter
ok(#invites == 1, "keyword whisper from a non-match does not invite")
fire("CHAT_MSG_WHISPER", "inv", "Stranger")
ok(#invites == 1 and WIT.inbox[1].from == "Stranger" and #WIT.inbox == 3, "unknown sender goes to inbox only")
fire("CHAT_MSG_WHISPER", SECRET, SECRET)
ok(#WIT.inbox == 3, "secret whisper ignored safely")
WIT.db.rule.enabled = false
fire("CHAT_MSG_WHISPER", "inv", "Ysolde")
ok(#invites == 1, "rule off: no auto invite")

-- whisper-first mode: reply from someone we whispered gets invited
WIT.db.rule.enabled = true WIT.db.rule.mode = "WHISPER" WIT.db.rule.keywordInvite = false
fire("CHAT_MSG_WHISPER", "sure!", "Ysolde")
ok(invites[2] == "Ysolde", "whisper-first: reply invites")

---------------------------------------------------------------- auto-accept
fire("PARTY_INVITE_REQUEST", "Ysolde")
ok(accepted == 1, "auto-accept invite from someone we whispered")
fire("PARTY_INVITE_REQUEST", "RandomGuy")
ok(accepted == 1, "no auto-accept from strangers")
fire("GROUP_ROSTER_UPDATE")
ok(hidden.PARTY_INVITE, "invite popup hidden after roster update")

---------------------------------------------------------------- alerts
WIT.alerted = {} WIT.invited = {} WIT.pending = {} WIT.db.rule.mode = "ALERT"
local alerts = 0
WIT:On("ALERT", function() alerts = alerts + 1 end)
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
ok(alerts == 2, "pop-up alert only for matches there is room for (2 dps spots): " .. alerts)
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
ok(alerts == 2, "no repeat alerts for the same player")
ok(WhereIsTeamAlert and WhereIsTeamAlert.shown and WhereIsTeamAlert.entry ~= nil, "alert window shown")

---------------------------------------------------------------- smart invite: roles, duplicates, pending
WIT.invited = {} WIT.pending = {}
local ST2 = WIT:EditSetup()
ST2.autoRoles = false ST2.roles = { TANK = true, HEALER = true, DAMAGER = true } ST2.dpsType = "ANY" ST2.classes = {} ST2.minLevel = 1 ST2.maxLevel = 60
ST2.noDupes = true
WIT:ApplySetup(1) F.show = "PLAYERS" WIT:Rebuild()
-- my group: Warrior tank, Priest healer, Rogue dps -> 2 dps spots, no tank/healer spots
local function planNames() local t = {} for _, it in ipairs(WIT:InvitePlan()) do table.insert(t, WIT.ShortName(it.entry.leaderName) .. ":" .. it.role) end table.sort(t) return table.concat(t, ",") end
ok(planNames() == "Brisa:DAMAGER,Morvek:DAMAGER", "plan: 2 dps, skips warrior Dorr (dupe) and priest Lumen (dupe, and healer full): " .. planNames())
ST2.noDupes = false WIT:SetupChanged()
ok(planNames() == "Brisa:DAMAGER,Dorr:DAMAGER", "dupes allowed: warrior Dorr can come as dps (sorted by name): " .. planNames())
ST2.noDupes = true ST2.classes = { WARRIOR = true, MAGE = true } WIT:SetupChanged()
ok(planNames() == "Dorr:DAMAGER,Ysolde:DAMAGER", "ticked class overrides no-dupes: " .. planNames())
ST2.classes = {} WIT:SetupChanged()
-- invite one, the pending invite takes a dps spot and its class
local inv0 = #invites
WIT:InviteMatches()
ok(#invites == inv0 + 2 and WIT:PendingCount() == 2 and WIT:OpenSlots() == 0, "invites fill the open spots and count as pending")
ok(#WIT:InvitePlan() == 0, "nothing more to invite while invites are pending")
clock = clock + 100 -- invites time out
ok(WIT:PendingCount() == 0 or (WIT:CleanPending() or WIT:PendingCount() == 0), "pending invites expire")
WIT:CleanPending()
ok(WIT:OpenSlots() == 2, "spots free again after expiry")
-- a player in the roster is no longer pending
WIT.invited = {} WIT.pending = {}
WIT:Invite("Brisa", "DAMAGER")
UnitName = function(u) local n = { party1 = "Holy", party2 = "Stab", party3 = "Brisa" } return n[u] end
WIT:CleanPending()
ok(WIT.pending["brisa"] == nil, "joined player removed from pending")
UnitName = function(u) local n = { party1 = "Holy", party2 = "Stab" } return n[u] end
-- keyword invite respects dupes: Lumen (priest healer) whispers inv -> no room
WIT.invited = {} WIT.pending = {} WIT.db.rule.enabled = true WIT.db.rule.keywordInvite = true
local inv1 = #invites
fire("CHAT_MSG_WHISPER", "inv", "Lumen")
ok(#invites == inv1, "keyword invite skips a player there is no room for")
fire("CHAT_MSG_WHISPER", "inv", "Morvek")
ok(#invites == inv1 + 1 and WIT.pending["morvek"].role == "DAMAGER", "keyword invite takes a dps spot")
WIT.invited = {} WIT.pending = {} WIT.alerted = {} F.show = "AUTO"

---------------------------------------------------------------- spam filter
listings[11] = { info = { numMembers = 1, leaderName = "Spammer", age = 3, comment = "Cheap GOLD at www.example.com", activityIDs = { 10 } }, members = { P("Spammer", "MAGE", "Mage", 60, false, false, true, "Orgrimmar") } }
listings[12] = { info = { numMembers = 1, leaderName = "Cp1", age = 3, comment = "lfm scholo need all fast run", activityIDs = { 10 } }, members = { P("Cp1", "MAGE", "Mage", 60, false, false, true, "") } }
listings[13] = { info = { numMembers = 1, leaderName = "Cp2", age = 3, comment = "lfm scholo need all fast run", activityIDs = { 10 } }, members = { P("Cp2", "MAGE", "Mage", 60, false, false, true, "") } }
listings[14] = { info = { numMembers = 1, leaderName = "Cp3", age = 3, comment = "lfm scholo need all fast run", activityIDs = { 10 } }, members = { P("Cp3", "MAGE", "Mage", 60, false, false, true, "") } }
listings[15] = { info = { numMembers = 1, leaderName = "Honest", age = 3, comment = "Can carry a gold-ish attitude? no. healer lf strat", activityIDs = { 10 } }, members = { P("Honest", "PRIEST", "Priest", 60, false, true, false, "") } }
local oldGSR = C_LFGList.GetSearchResults
C_LFGList.GetSearchResults = function() local ids = {} for i = 1, 15 do ids[i] = i end return #ids, ids end
WIT:ClearSetup() F.show = "ALL"
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
local function inView(n) for _, e in ipairs(WIT.view) do if e.leaderName == n then return true end end return false end
ok(not inView("Spammer"), "keyword spam hidden")
ok(not inView("Cp1") and not inView("Cp3"), "copy-pasted notes hidden")
ok(not inView("Honest"), "whole-word 'carry' matches (user can edit the list)")
ok(WIT.spamHidden == 5, "spam count: " .. WIT.spamHidden)
WIT.db.spam.words = "wts, discord.gg" WIT:Rebuild()
ok(inView("Honest") and not inView("Cp2"), "editing words changes the filter; copy-paste still on")
WIT.db.spam.copyPaste = false WIT:Rebuild()
ok(inView("Cp2"), "copy-paste filter can be turned off")
WIT.db.spam.enabled = false WIT:Rebuild()
ok(inView("Spammer"), "spam filter can be turned off")
WIT.db.spam.enabled = true WIT.db.spam.copyPaste = true WIT.db.spam.words = WIT.DEFAULTS.spam.words
for i = 11, 15 do listings[i] = nil end
C_LFGList.GetSearchResults = oldGSR
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
F.show = "AUTO" WIT:ApplySetup(1)

---------------------------------------------------------------- guard
local chat0 = #CHAT
local okG = WIT:Guard("testpart", function() error("boom") end)
ok(not okG and WIT.disabled.testpart and WIT.errors.testpart:find("boom") and #CHAT == chat0 + 1, "guard reports once and disables")
local ran = false
WIT:Guard("testpart", function() ran = true end)
ok(not ran, "disabled part stays off")
WIT.disabled.testpart = nil WIT.errors.testpart = nil

---------------------------------------------------------------- UI
SlashCmdList.WHEREISTEAM("")
ok(WhereIsTeamFrame and WhereIsTeamFrame:IsShown(), "/wit opens the window")
local UI = WIT.UI
UI:ShowPanel("find")
ok(UI.count.text:find("Showing"), "count text: " .. UI.count.text)
UI.rows = UI.winL.rows
ok(UI.rows[1].shown and UI.rows[1].entry ~= nil and UI.rows[1].cells[1].text ~= "", "first row filled: " .. UI.rows[1].cells[1].text)
local s0 = #searches
UI.refreshBtn:Click()
ok(#searches == s0 + 1 and searches[#searches][1] == 2 and searches[#searches].n == 7, "Refresh repeats captured search")
local w0 = #whispers
UI.rows[1].whisper:Click("LeftButton") flushTimers()
ok(#whispers == w0 + 1, "row Whisper button sends")
UI.rows[1].whisper:Click("RightButton") flushTimers()
ok(#whispers == w0 + 2, "right-click falls back to next template without MenuUtil")
local C = UI.winF
WIT:EditSetup().dpsType = "RANGED"
C.dps:Click()
ok(WIT:EditSetup().dpsType == "MELEE" and C.dps.text == "DPS type: Melee", "dps type button cycles: " .. C.dps.text)
UI.winL.sortBtns.level:Click()
ok(WIT.db.sortKey == "level" and UI.winL.sortBtns.level.fs.text:find("Lvl"), "sort header click")
C.sort:Click() ok(WIT.db.sortKey == "name", "sort button cycles: " .. WIT.db.sortKey)
WIT.db.sortKey = "role" WIT:Rebuild() ok(C.sort.text == "Sort: Role", "sort label")
C.sort:Click() ok(WIT.db.sortKey == "class", "sort by class") C.sort:Click() ok(WIT.db.sortKey == "level" and not WIT.db.sortAsc, "sort by level, highest first")
C.roles.TANK:SetChecked(false) C.roles.TANK:Click()
ok(WIT:EditSetup().roles.TANK == false, "role checkbox writes setup")
F.show = "GROUPS" WIT:Rebuild()
UI:Refresh()
ok(C.soloBox.shown and not C.leadBox.shown, "groups mode shows the I am box")
ok(C.roleSrc.text:find("DPS") and C.roleSrc.text:find("Blizzard"), "role text from Blizzard listing: " .. C.roleSrc.text)
ok(C.myRoles == nil, "I am checkboxes removed")
F.show = "AUTO" WIT:Rebuild()
ok(C.leadBox.shown and not C.soloBox.shown, "players mode shows the setup box")
C.clear:Click() ok(WIT.db.activeSetup == 0, "Show everyone button") C.apply:Click() ok(WIT.db.activeSetup == 1, "Apply button")
ok(C.active.text:find("Applied"), "applied text: " .. C.active.text)
C.new:Click() ok(#WIT.db.setups == 2, "New button") C.prev:Click() ok(WIT.db.editSetup == 1, "prev setup") C.next:Click() C.del:Click() ok(#WIT.db.setups == 1, "Delete button")
C.show:Click() ok(F.show == "GROUPS", "show cycles")  F.show = "AUTO"
-- group leader whisper uses the group template
local kett = WIT:FindByName("Kett") local w1 = #whispers WIT:WhisperEntry(kett) flushTimers()
ok(whispers[#whispers].msg:find("Room for me") and whispers[#whispers].msg:find("%(DPS%)"), "group gets Ask to join with my role: " .. whispers[#whispers].msg)
UI:ShowPanel("templates")
ok(UI.tplRows[1].name.text == "Invite", "templates panel shows names")
UI.tplRows[2].radio:Click()
ok(WIT.db.defaultTemplate == 2, "default template radio")
UI.tplRows[3].gradio:Click()
ok(WIT.db.groupTemplate == 3, "group template radio")
UI.mmCheck:SetChecked(false) UI.mmCheck:Click() ok(WIT.db.minimap.hide and not WhereIsTeamMinimapButton.shown, "hide minimap button")
UI:ShowPanel("inbox")
ok(UI.inboxRows[1].shown and UI.inboxRows[1].msg.text ~= "", "inbox row shown")
ok(UI.inboxTab.text:find("%("), "inbox tab shows count: " .. UI.inboxTab.text)
UI.inboxRows[1].block:Click()
ok(next(WIT.db.blocklist) ~= nil, "block button")

-- skin Blizzard's LFG window when it loads
ok(WhereIsTeamMinimapButton ~= nil, "minimap button built")
LFGParentFrame = CreateFrame("Frame", "LFGParentFrame")
LFGBrowseFrame = CreateFrame("Frame", "LFGBrowseFrame")
for _, k in ipairs({ "ScrollBox", "ScrollBar", "SendMessageButton", "GroupInviteButton", "NoResultsFound" }) do LFGBrowseFrame[k] = newStub(k) end
local redraws = 0
LFGBrowseFrame.UpdateResultList = function() redraws = redraws + 1 end
fire("ADDON_LOADED", "Blizzard_GroupFinder_VanillaStyle")
ok(UI.skin ~= nil, "skin built on LFG load")
ok(not LFGBrowseFrame.ScrollBox.shown and not LFGBrowseFrame.SendMessageButton.shown and UI.skin.list.shown, "Blizzard list hidden, ours shown")
ok(UI.skin.L.rows[1].shown and UI.skin.L.rows[1].cells[1].text ~= "", "skin list filled: " .. UI.skin.L.rows[1].cells[1].text)
ok(UI.skin.drawer.shown and UI.skin.F.name.text == WIT:EditSetup().name, "drawer shows setup editor")
-- role icons: find a group row and a solo row in the skin list
F.show = "ALL" WIT:Rebuild()
local grow, srow
for _, r in ipairs(UI.skin.L.rows) do
  local en = rawget(r, "entry")
  if en and not en.isSolo and not grow then grow = r end
  if en and en.isSolo and not srow then srow = r end
end
ok(grow and grow.icons.TANK.count.text ~= "" and grow.icons.DAMAGER.tex.shown, "group row shows role icons with counts")
local ge = grow.entry
ok(grow.icons.DAMAGER.count.text == tostring(ge.counts.DAMAGER), "dps count matches Blizzard counts")
ok(srow and srow.cells[srow.roleCell].text == "", "solo row uses icons, not text")
F.show = "AUTO" WIT:Rebuild()
UI.skin.defaultBtn:Click()
ok(LFGBrowseFrame.ScrollBox.shown and LFGBrowseFrame.GroupInviteButton.shown and not UI.skin.list.shown , "Default view restores Blizzard's list")
ok(UI.skin.toggle.shown, "Where is team button shown in default view")
UI.skin.toggle:Click()
ok(UI.skin.list.shown and not UI.skin.toggle.shown, "switch back to Where is team view")
UI.skin.filtersBtn:Click() ok(not UI.skin.drawer.shown, "close drawer") UI.skin.filtersBtn:Click() ok(UI.skin.drawer.shown, "open drawer")
-- if the in-window view errors, Blizzard's list comes back
local realFill = UI.FillList
UI.FillList = function() error("draw failed") end
UI:Refresh()
ok(WIT.disabled["in-window view"] and LFGBrowseFrame.ScrollBox.shown and not UI.skin.list.shown, "broken skin restores Blizzard's list")
UI.FillList = realFill
WIT.disabled["in-window view"] = nil WIT.errors["in-window view"] = nil
WIT.db.skin = true UI:ApplySkin()
WhereIsTeam_OnAddonCompartmentClick(nil, "LeftButton")
ok(WhereIsTeamFrame.shown and UI.current == "templates", "addon compartment opens settings")
WhereIsTeamMinimapButton.scripts.OnClick(WhereIsTeamMinimapButton, "RightButton")
ok(not WIT.db.skin and not UI.skin.list.shown, "minimap right-click toggles skin")
WhereIsTeamFrame:Hide()
WhereIsTeamMinimapButton.scripts.OnClick(WhereIsTeamMinimapButton, "LeftButton")
ok(WhereIsTeamFrame.shown and UI.current == "templates", "minimap left-click opens settings")

-- groups from activities that only show a player count (no role spots reported)
do
  local orig = C_LFGList.GetSearchResultMemberCounts
  C_LFGList.GetSearchResultMemberCounts = function() return { TANK = 0, HEALER = 0, DAMAGER = 0,
    TANK_REMAINING = 0, HEALER_REMAINING = 0, DAMAGER_REMAINING = 0 } end
  local _, _, noRoles = WIT.RemainingRoles(50, { numMembers = 2, members = {} })
  ok(noRoles == true, "zero spots on a 2-player group means roles are not tracked")
  local _, _, soloNoRoles = WIT.RemainingRoles(52, { numMembers = 1, members = {} })
  ok(not soloNoRoles, "a solo player is never an untracked group (their roles are shown instead)")
  local _, _, fullNoRoles = WIT.RemainingRoles(51, { numMembers = 5, members = {} })
  ok(not fullNoRoles, "a 5-player group with zero spots is just full")
  C_LFGList.GetSearchResultMemberCounts = orig
  local g = { noRoles = true, numMembers = 2 }
  ok(WIT:GroupNeedsMe(g), "untracked group with room still counts as a spot for me")
  ok(not WIT:GroupNeedsMe({ noRoles = true, numMembers = 5 }), "untracked but full group does not")
  ok(WIT.NeedsText(g) == "2/5 players", "untracked group shows player count: " .. WIT.NeedsText(g))
end

-- solo on Auto: groups AND other solo players show; a leader setup must not hide the players
do
  local savedSize, savedActive, savedShow = groupSize, WIT.db.activeSetup, F.show
  groupSize = 1
  F.show = "AUTO" WIT.db.activeSetup = 0 WIT:Rebuild()
  ok(WIT:ShowMode() == "ALL", "solo + Auto resolves to everyone")
  local groups, players = 0, 0
  for _, e in ipairs(WIT.view) do if e.isSolo then players = players + 1 else groups = groups + 1 end end
  ok(groups > 0 and players > 0, ("solo Auto shows groups (%d) and players (%d)"):format(groups, players))
  -- a setup that nobody can match (level 60 to 60 only) would hide the players in leader mode
  local st = WIT.db.setups[WIT.db.editSetup]
  local oldMin, oldMax = st.minLevel, st.maxLevel
  st.minLevel, st.maxLevel = 61, 61
  WIT:ApplySetup() WIT:Rebuild()
  local players2 = 0
  for _, e in ipairs(WIT.view) do if e.isSolo then players2 = players2 + 1 end end
  ok(players2 == players, "solo Auto ignores an applied leader setup: " .. players2 .. " vs " .. players)
  groupSize = 3 WIT:Rebuild()
  ok(WIT:ShowMode() == "PLAYERS", "in a group, Auto goes back to players only")
  st.minLevel, st.maxLevel = oldMin, oldMax
  groupSize, WIT.db.activeSetup, F.show = savedSize, savedActive, savedShow
  WIT:Rebuild()
end

-- unlisting myself
do
  local listed, removed = false, 0
  C_LFGList.HasActiveEntryInfo = function() return listed end
  C_LFGList.RemoveListing = function() removed = removed + 1 listed = false end
  ok(not WIT:IsListed(), "not listed at first")
  ok(not WIT:Unlist() and removed == 0, "unlist does nothing when not listed")
  listed = true
  ok(WIT:IsListed(), "listed after listing")
  WIT.db.skin = true UI:ApplySkin() UI:Refresh()
  ok(UI.skin.unlist.shown, "Unlist me button shows while listed")
  UI.skin.unlist:Click()
  ok(removed == 1 and not WIT:IsListed(), "clicking Unlist me removes the listing")
  ok(not UI.skin.unlist.shown, "Unlist me button hides once unlisted")
  listed = true
  fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
  ok(UI.skin.unlist.shown, "listing event refreshes the button")
  WIT.db.skin = false UI:ApplySkin()
end

SlashCmdList.WHEREISTEAM("debug")
ok(CHAT[#CHAT]:find("results"), "debug command")

-- search fallback with no captured args
WIT.lastSearchArgs = nil
WIT:Search()
ok(searches[#searches][1] == 2, "search falls back to first category")

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
