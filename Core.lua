-- Where is team: core logic (no frames are created here, so it can be tested on its own)
local ADDON, WIT = ...
WIT = WIT or {}
_G.WhereIsTeam = WIT

WIT.version = "0.4.0"

---------------------------------------------------------------------------
-- Defaults and saved settings
---------------------------------------------------------------------------
local DEFAULTS = {
  -- display options that apply whether or not a setup is applied
  filters = {
    show = "AUTO",              -- AUTO (groups + players when I'm solo, players when I have a group) | PLAYERS | GROUPS | ALL
    hideWhispered = false,
    hideInvited = true,
    needsMode = false,          -- only roles my group still needs
    groupNeedsMe = true,        -- when looking at groups: only ones with a free spot for my role
    text = "",
  },
  -- setups: what I'm looking for. Nothing is filtered until one is applied.
  setups = {},
  activeSetup = 0,              -- index into setups, 0 = none applied (show everyone)
  editSetup = 1,                -- the setup being edited in the drawer
  skin = true,                  -- show inside the Looking For Group window
  drawerOpen = true,
  minimap = { angle = 215, hide = false },
  sortKey = "age",
  sortAsc = true,
  templates = {
    { name = "Invite",      text = "Hey {name}! {level} {class} for {dungeon}? We need a {role}. Want an invite?" },
    { name = "Ask to join", text = "Hi {name}, {mylevel} {myclass} ({myrole}) here. Room for me in {dungeon}?" },
    { name = "Group full",  text = "Sorry {name}, the group is full now. Thanks!" },
    { name = "Quick ask",   text = "Hi {name}, still looking for a group?" },
  },
  defaultTemplate = 1,          -- sent to solo players (I'm inviting them)
  groupTemplate = 2,            -- sent to group leaders (I'm asking to join)
  rule = {
    enabled = false,
    mode = "ALERT",             -- ALERT | CLICK | WHISPER
    keyword = "inv",
    keywordInvite = true,
    stopWhenFull = true,
  },
  autoAcceptWhispered = true,
  spam = {
    enabled = true,
    words = "gold, boost, boosting, carry, carries, wts, selling, cheap, discord.gg, www., .com, service, services, gbank, rpm",
    copyPaste = true,           -- the same note posted by 3+ different leaders
  },
  myRole = "",                  -- old single-role setting (kept for templates)
  myRoles = {},                 -- TANK/HEALER/DAMAGER -> true; empty = use the roles ticked in Blizzard's listing
  attachToLFG = true,
  maxGroupSize = 5,
  blocklist = {},
}
WIT.DEFAULTS = DEFAULTS

local function copyDefaults(src, dst)
  if type(dst) ~= "table" then dst = {} end
  for k, v in pairs(src) do
    if type(v) == "table" then
      dst[k] = copyDefaults(v, dst[k])
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
  return dst
end
WIT.copyDefaults = copyDefaults

function WIT.NewSetupTable(name)
  return { name = name or "New setup", activities = {}, autoRoles = true, noDupes = true, roles = { TANK = true, HEALER = true, DAMAGER = true },
           dpsType = "ANY", classes = {}, minLevel = 1, maxLevel = 60 }
end

function WIT:InitDB()
  WhereIsTeamDB = copyDefaults(DEFAULTS, WhereIsTeamDB)
  if #WhereIsTeamDB.setups == 0 then
    table.insert(WhereIsTeamDB.setups, WIT.NewSetupTable("My setup"))
  end
  for _, st in ipairs(WhereIsTeamDB.setups) do copyDefaults(WIT.NewSetupTable(st.name), st) end
  if not WhereIsTeamDB.setups[WhereIsTeamDB.editSetup] then WhereIsTeamDB.editSetup = 1 end
  if not WhereIsTeamDB.setups[WhereIsTeamDB.activeSetup] then WhereIsTeamDB.activeSetup = 0 end
  if (WhereIsTeamDB.schema or 1) < 2 then
    WhereIsTeamDB.filters.show = "AUTO"
    WhereIsTeamDB.schema = 2
  end
  if WhereIsTeamDB.schema < 3 then
    WhereIsTeamDB.myRoles = {} -- roles now come only from Blizzard's listing
    WhereIsTeamDB.schema = 3
  end
  -- templates are a list: never merge defaults into a list the user edited
  if #WhereIsTeamDB.templates == 0 then
    WhereIsTeamDB.templates = copyDefaults(DEFAULTS.templates, {})
  end
  self.db = WhereIsTeamDB
end

-- session state (not saved)
WIT.results = {}       -- every entry from the last search
WIT.view = {}          -- filtered + sorted entries shown in the list
WIT.whispered = {}     -- key -> time we whispered them
WIT.invited = {}       -- key -> time we invited them
WIT.alerted = {}       -- key -> true once a match pop-up was shown
WIT.pending = {}       -- key -> { role, classFile, time }: invited, not yet in the group
WIT.errors = {}        -- part -> error text (see WIT:Guard)
WIT.disabled = {}      -- part -> true once it failed; stays off until /reload
WIT.spamHidden = 0
WIT.inbox = {}         -- incoming whispers, newest first
WIT.lastUpdate = 0
WIT.lastSearchArgs = nil
WIT.listeners = {}

function WIT:On(name, fn)
  self.listeners[name] = self.listeners[name] or {}
  table.insert(self.listeners[name], fn)
end
function WIT:Fire(name, ...)
  for _, fn in ipairs(self.listeners[name] or {}) do fn(...) end
end

function WIT:Print(msg)
  if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage("|cffe8b64cWhere is team:|r " .. tostring(msg))
  end
end

-- Run one part of the addon safely. If it errors, report it once and switch that part
-- off until /reload, so the rest of the addon and Blizzard's window keep working.
function WIT:Guard(part, fn, ...)
  if self.disabled[part] then return false end
  local ok, err = pcall(fn, ...)
  if not ok then
    self.disabled[part] = true
    self.errors[part] = tostring(err)
    self:Print(("the %s part hit an error and is off until /reload. Type /wit debug for details."):format(part))
    self:Fire("PART_DISABLED", part)
  end
  return ok, err
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
-- Midnight/Forever "secret values": treat them as unknown instead of erroring.
local function safe(v)
  if v ~= nil and issecretvalue and issecretvalue(v) then return nil end
  return v
end
WIT.safe = safe

function WIT.Key(name)
  if type(name) ~= "string" or name == "" then return nil end
  return (name:gsub("%-.*$", "")):lower()
end

function WIT.ShortName(name)
  if type(name) ~= "string" then return "" end
  return (name:gsub("%-.*$", ""))
end

local now = function() return (GetTime and GetTime()) or os.time() end
WIT.now = now

WIT.CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
WIT.CLASS_NAMES = {
  WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
  SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid",
}

-- How a DPS of this class/spec fights
local RANGED_CLASSES = { MAGE = true, WARLOCK = true, HUNTER = true, PRIEST = true }
local MELEE_CLASSES  = { ROGUE = true, WARRIOR = true, PALADIN = true }
local RANGED_SPECS = { balance = true, elemental = true, shadow = true, arcane = true, fire = true, frost = true,
  affliction = true, demonology = true, destruction = true, marksmanship = true, ["beast mastery"] = true }
local MELEE_SPECS = { feral = true, enhancement = true, retribution = true, arms = true, fury = true,
  combat = true, assassination = true, subtlety = true, survival = false }

function WIT.DpsKind(classFile, specName)
  local spec = type(specName) == "string" and specName:lower() or nil
  if spec then
    if RANGED_SPECS[spec] then return "RANGED" end
    if MELEE_SPECS[spec] then return "MELEE" end
  end
  if classFile and RANGED_CLASSES[classFile] then return "RANGED" end
  if classFile and MELEE_CLASSES[classFile] then return "MELEE" end
  return "EITHER" -- druid / shaman without a known spec
end

local ROLE_LABEL = { TANK = "Tank", HEALER = "Healer", DAMAGER = "DPS" }
WIT.ROLE_LABEL = ROLE_LABEL

-- Text for a player's roles, e.g. "Tank / Ranged DPS"
function WIT.RoleText(p)
  local parts = {}
  if p.roles.TANK then table.insert(parts, "Tank") end
  if p.roles.HEALER then table.insert(parts, "Healer") end
  if p.roles.DAMAGER then
    local kind = WIT.DpsKind(p.classFile, p.spec)
    table.insert(parts, (kind == "RANGED" and "Ranged DPS") or (kind == "MELEE" and "Melee DPS") or "DPS")
  end
  if #parts == 0 then return "?" end
  return table.concat(parts, " / ")
end

---------------------------------------------------------------------------
-- Reading the LFG search results
---------------------------------------------------------------------------
local function readMember(resultID, index)
  local p
  if C_LFGList.GetSearchResultPlayerInfo then
    local ok, info = pcall(C_LFGList.GetSearchResultPlayerInfo, resultID, index)
    if ok and type(info) == "table" then
      local lfg = info.lfgRoles or {}
      p = {
        name = safe(info.name), level = safe(info.level), classFile = safe(info.classFilename),
        className = safe(info.className), spec = safe(info.specName), area = safe(info.areaName),
        isLeader = safe(info.isLeader), assigned = safe(info.assignedRole),
        roles = { TANK = safe(lfg.tank) and true or false, HEALER = safe(lfg.healer) and true or false,
                  DAMAGER = safe(lfg.dps) and true or false },
      }
    end
  end
  if not p and C_LFGList.GetSearchResultMemberInfo then
    -- older layout: name, role, classFile, className, level, areaName, soloTank, soloHealer, soloDPS
    local ok, name, role, classFile, className, level, area, t, h, d =
      pcall(C_LFGList.GetSearchResultMemberInfo, resultID, index)
    if ok and (name or classFile) then
      p = { name = safe(name), assigned = safe(role), classFile = safe(classFile), className = safe(className),
            level = safe(level), area = safe(area),
            roles = { TANK = safe(t) and true or false, HEALER = safe(h) and true or false, DAMAGER = safe(d) and true or false } }
    end
  end
  if not p then return nil end
  -- in a group listing, fall back to the role they were assigned
  if not (p.roles.TANK or p.roles.HEALER or p.roles.DAMAGER) and ROLE_LABEL[p.assigned or ""] then
    p.roles[p.assigned] = true
  end
  p.className = p.className or WIT.CLASS_NAMES[p.classFile or ""] or "?"
  p.level = tonumber(p.level) or 0
  return p
end

local function activityName(ids)
  if type(ids) ~= "table" or not C_LFGList.GetActivityInfoTable then return "" end
  local names = {}
  for i, id in ipairs(ids) do
    local ok, info = pcall(C_LFGList.GetActivityInfoTable, id)
    if ok and info then table.insert(names, safe(info.shortName) or safe(info.fullName) or "") end
    if i >= 3 then break end
  end
  local s = table.concat(names, ", ")
  if #ids > 3 then s = s .. " +" .. (#ids - 3) end
  return s
end
WIT.activityName = activityName

function WIT:ReadResults()
  local list = {}
  self.selfEntry = nil
  if not (C_LFGList and C_LFGList.GetSearchResults) then return list end
  local ok, _, ids = pcall(C_LFGList.GetSearchResults)
  if not ok or type(ids) ~= "table" then return list end
  for _, id in ipairs(ids) do
    local okInfo, info = pcall(C_LFGList.GetSearchResultInfo, id)
    if okInfo and type(info) == "table" and not safe(info.isDelisted) then
      local n = tonumber(safe(info.numMembers)) or 1
      local e = { id = id, numMembers = n, members = {}, comment = safe(info.comment) or "",
                  title = safe(info.name) or "", age = tonumber(safe(info.age)) or 0,
                  activityIDs = safe(info.activityIDs) or (info.activityID and { info.activityID }) or {} }
      e.activity = activityName(e.activityIDs)
      for i = 1, n do
        local m = readMember(id, i)
        if m then table.insert(e.members, m) end
      end
      local leader = e.members[1]
      for _, m in ipairs(e.members) do if m.isLeader then leader = m break end end
      e.leader = leader
      e.leaderName = safe(info.leaderName) or (leader and leader.name)
      e.isSolo = (n == 1)
      e.remaining, e.counts, e.noRoles = WIT.RemainingRoles(id, e)
      if safe(info.hasSelf) then
        self.selfEntry = e -- my own listing: tells us the roles in my group
      elseif e.leaderName and leader then
        table.insert(list, e)
      end
    end
  end
  return list
end

-- Free spots per role in a listed group (Blizzard's own counts when available)
function WIT.RemainingRoles(resultID, e)
  if C_LFGList.GetSearchResultMemberCounts then
    local ok, c = pcall(C_LFGList.GetSearchResultMemberCounts, resultID)
    if ok and type(c) == "table" and c.TANK_REMAINING then
      local left = { TANK = tonumber(safe(c.TANK_REMAINING)) or 0, HEALER = tonumber(safe(c.HEALER_REMAINING)) or 0,
                     DAMAGER = tonumber(safe(c.DAMAGER_REMAINING)) or 0 }
      local have = { TANK = tonumber(safe(c.TANK)) or 0, HEALER = tonumber(safe(c.HEALER)) or 0,
                     DAMAGER = tonumber(safe(c.DAMAGER)) or 0 }
      -- Activities that only show a player count (e.g. zone quests) report no free role spots at all,
      -- even though the group isn't full. Treat those as "roles not tracked", not as "full".
      -- (only groups: a solo player has no role slots to track, their own roles are shown instead)
      local noRoles = (left.TANK + left.HEALER + left.DAMAGER) == 0
        and (e.numMembers or 1) > 1
        and (e.numMembers or 1) < ((WIT.db and WIT.db.maxGroupSize) or 5)
      return left, have, noRoles
    end
  end
  -- fallback: a 5-player group wants 1 tank, 1 healer, 3 dps
  local left = { TANK = 1, HEALER = 1, DAMAGER = 3 }
  local have = { TANK = 0, HEALER = 0, DAMAGER = 0 }
  for _, m in ipairs(e.members) do
    local r = ROLE_LABEL[m.assigned or ""] and m.assigned
    if not r then
      local only, count = nil, 0
      for _, k in ipairs({ "TANK", "HEALER", "DAMAGER" }) do if m.roles[k] then only, count = k, count + 1 end end
      if count == 1 then r = only end
    end
    if r then left[r] = math.max(0, left[r] - 1) have[r] = have[r] + 1 end
  end
  return left, have
end

function WIT.NeedsText(e)
  if e.noRoles then
    return ("%d/%d players"):format(e.numMembers or 1, (WIT.db and WIT.db.maxGroupSize) or 5)
  end
  local r = e.remaining or {}
  local parts = {}
  if (r.TANK or 0) > 0 then table.insert(parts, "Tank") end
  if (r.HEALER or 0) > 0 then table.insert(parts, "Healer") end
  if (r.DAMAGER or 0) > 0 then table.insert(parts, (r.DAMAGER > 1) and (r.DAMAGER .. " DPS") or "DPS") end
  if #parts == 0 then return "Full" end
  return "Needs " .. table.concat(parts, ", ")
end

-- The roles I can fill: picked in our drawer, else the ones ticked in Blizzard's "List yourself" tab
function WIT:MyRoles()
  local mine = self.db.myRoles or {}
  if next(mine) then return mine, "addon" end
  if C_LFGListRoles and C_LFGListRoles.GetRoles then
    local ok, r = pcall(C_LFGListRoles.GetRoles)
    if ok and type(r) == "table" and (r.tank or r.healer or r.dps) then
      return { TANK = r.tank and true or nil, HEALER = r.healer and true or nil, DAMAGER = r.dps and true or nil }, "blizzard"
    end
  end
  return { TANK = true, HEALER = true, DAMAGER = true }, "none"
end

function WIT:MyRoleText()
  local mine = self:MyRoles()
  local t = {}
  for _, r in ipairs({ "TANK", "HEALER", "DAMAGER" }) do if mine[r] then table.insert(t, ROLE_LABEL[r]) end end
  return table.concat(t, "/")
end

function WIT:GroupNeedsMe(e)
  -- no role info for this activity: any group with room counts
  if e.noRoles then return (e.numMembers or 1) < (self.db.maxGroupSize or 5) end
  local mine, r = self:MyRoles(), e.remaining or {}
  for _, k in ipairs({ "TANK", "HEALER", "DAMAGER" }) do
    if mine[k] and (r[k] or 0) > 0 then return true end
  end
  return false
end

---------------------------------------------------------------------------
-- My own group
---------------------------------------------------------------------------
function WIT:GroupSize()
  local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
  if n == 0 then n = 1 end
  return n
end

-- Am I currently listed in the Looking For Group tool? (Blizzard's own list shows an X for this)
function WIT:IsListed()
  if not (C_LFGList and C_LFGList.HasActiveEntryInfo) then return false end
  local ok, v = pcall(C_LFGList.HasActiveEntryInfo)
  return ok and safe(v) and true or false
end

-- Remove my listing. Call it only from a button click, like Blizzard's own X.
function WIT:Unlist()
  if not (self:IsListed() and C_LFGList.RemoveListing) then return false end
  local ok = pcall(C_LFGList.RemoveListing)
  return ok
end

function WIT:OpenSlots()
  return math.max(0, (self.db.maxGroupSize or 5) - self:GroupSize() - self:PendingCount())
end

-- Which roles are already taken in my group (uses assigned roles when the game has them)
function WIT:FilledRoles()
  local filled = { TANK = 0, HEALER = 0, DAMAGER = 0 }
  -- best source: my own group's listing, which carries each member's role
  local me = self.selfEntry
  if me and #me.members >= self:GroupSize() then
    for _, m in ipairs(me.members) do
      local r = ROLE_LABEL[m.assigned or ""] and m.assigned
      if not r then
        local only, count = nil, 0
        for _, k in ipairs({ "TANK", "HEALER", "DAMAGER" }) do if m.roles[k] then only, count = k, count + 1 end end
        if count == 1 then r = only end
      end
      if r then filled[r] = filled[r] + 1 end
    end
    return filled
  end
  if not UnitGroupRolesAssigned then return filled end
  local units = { "player" }
  for i = 1, 4 do table.insert(units, "party" .. i) end
  for _, u in ipairs(units) do
    if UnitExists and UnitExists(u) then
      local r = safe(UnitGroupRolesAssigned(u))
      if r and filled[r] then filled[r] = filled[r] + 1 end
    end
  end
  return filled
end

-- Drop invites that were never accepted (Blizzard's invite times out after about a minute)
function WIT:CleanPending()
  local t = now()
  local inGroup = {}
  if UnitName then
    for i = 1, 4 do
      local n = UnitName("party" .. i)
      if n then inGroup[WIT.Key(n)] = true end
    end
  end
  for key, p in pairs(self.pending) do
    if inGroup[key] or t - p.time > 75 then self.pending[key] = nil end
  end
end

-- Free spots per role for a 1 tank / 1 healer / 3 dps group, counting people I've invited
function WIT:RoleSlotsLeft()
  self:CleanPending()
  local f = self:FilledRoles()
  local left = { TANK = 1 - f.TANK, HEALER = 1 - f.HEALER, DAMAGER = 3 - f.DAMAGER }
  for _, p in pairs(self.pending) do
    if p.role and left[p.role] then left[p.role] = left[p.role] - 1 end
  end
  for k, v in pairs(left) do if v < 0 then left[k] = 0 end end
  return left
end

function WIT:NeededRoles()
  local left = self:RoleSlotsLeft()
  return { TANK = left.TANK > 0, HEALER = left.HEALER > 0, DAMAGER = left.DAMAGER > 0 }
end

function WIT:PendingCount()
  local n = 0
  for _ in pairs(self.pending) do n = n + 1 end
  return n
end

-- Classes already in my group, plus people I've invited
function WIT:GroupClasses()
  local have = {}
  if UnitClass then
    local units = { "player" }
    for i = 1, 4 do table.insert(units, "party" .. i) end
    for _, u in ipairs(units) do
      if not UnitExists or UnitExists(u) then
        local _, cls = UnitClass(u)
        cls = safe(cls)
        if cls then have[cls] = (have[cls] or 0) + 1 end
      end
    end
  end
  for _, p in pairs(self.pending) do
    if p.classFile then have[p.classFile] = (have[p.classFile] or 0) + 1 end
  end
  return have
end

---------------------------------------------------------------------------
-- Setups
---------------------------------------------------------------------------
function WIT:EditSetup() return self.db.setups[self.db.editSetup] end
function WIT:ActiveSetup() return self.db.setups[self.db.activeSetup] end

local OPEN = WIT.NewSetupTable("none")

-- the filters actually used: the applied setup (or "everyone") plus the display options
function WIT:EffectiveFilters()
  local st = self:ActiveSetup() or OPEN
  local f = {}
  for k, v in pairs(self.db.filters) do f[k] = v end
  f.roles, f.dpsType, f.classes = st.roles, st.dpsType, st.classes
  if st.autoRoles and st ~= OPEN then f.roles = self:NeededRoles() end
  f.minLevel, f.maxLevel, f.activities = st.minLevel, st.maxLevel, st.activities
  f.applied = (st ~= OPEN)
  return f
end

function WIT:ApplySetup(i)
  i = i or self.db.editSetup
  if not self.db.setups[i] then return end
  self.db.activeSetup = i
  self.alerted = {}
  self:Rebuild()
  self:Print("Applied setup: " .. self.db.setups[i].name)
end

function WIT:ClearSetup()
  self.db.activeSetup = 0
  self:Rebuild()
end

function WIT:NewSetup()
  table.insert(self.db.setups, WIT.NewSetupTable("Setup " .. (#self.db.setups + 1)))
  self.db.editSetup = #self.db.setups
  self:Fire("STATE_CHANGED")
end

function WIT:DeleteSetup(i)
  i = i or self.db.editSetup
  if #self.db.setups <= 1 or not self.db.setups[i] then return false end
  table.remove(self.db.setups, i)
  if self.db.activeSetup == i then self.db.activeSetup = 0
  elseif self.db.activeSetup > i then self.db.activeSetup = self.db.activeSetup - 1 end
  self.db.editSetup = math.min(i, #self.db.setups)
  self:Rebuild()
  return true
end

-- called when the edited setup changes; only re-filters if it is the applied one
function WIT:SetupChanged()
  if self.db.editSetup == self.db.activeSetup then self:Rebuild() else self:Fire("STATE_CHANGED") end
end

-- every dungeon/activity we know of: from Blizzard's dropdown data, the results and the setup
function WIT:KnownActivities()
  local ids, seen = {}, {}
  local function add(id) if id and not seen[id] then seen[id] = true table.insert(ids, id) end end
  local browse = _G.LFGBrowseFrame
  if LFGUtil_GetFilteredActivities and browse and browse.CategoryDropdown and browse.CategoryDropdown.GetValue then
    local ok, cat = pcall(browse.CategoryDropdown.GetValue, browse.CategoryDropdown)
    if ok and cat and cat > 0 then
      local ok2, list = pcall(LFGUtil_GetFilteredActivities, cat)
      if ok2 and type(list) == "table" then for _, id in ipairs(list) do add(id) end end
    end
  end
  for _, e in ipairs(self.results) do for _, id in ipairs(e.activityIDs or {}) do add(id) end end
  local st = self:EditSetup()
  if st then for id in pairs(st.activities) do add(id) end end
  local named = {}
  for _, id in ipairs(ids) do
    local name = WIT.activityName({ id })
    table.insert(named, { id = id, name = (name ~= "" and name) or ("Activity " .. id) })
  end
  table.sort(named, function(a, b) return a.name < b.name end)
  return named
end

function WIT:SetupSummary(st)
  if not st then return "Everyone" end
  local parts = {}
  local n = 0
  for _ in pairs(st.activities) do n = n + 1 end
  table.insert(parts, n == 0 and "any dungeon" or (n == 1 and "1 dungeon" or (n .. " dungeons")))
  local roles = {}
  for _, r in ipairs({ "TANK", "HEALER", "DAMAGER" }) do if st.roles[r] then table.insert(roles, ROLE_LABEL[r]) end end
  if st.roles.DAMAGER and st.dpsType ~= "ANY" then roles[#roles] = (st.dpsType == "RANGED" and "Ranged" or "Melee") .. " DPS" end
  if st.autoRoles then
    local need = {}
    for _, r in ipairs({ "TANK", "HEALER", "DAMAGER" }) do if self:NeededRoles()[r] then table.insert(need, ROLE_LABEL[r]) end end
    table.insert(parts, "missing: " .. (#need > 0 and table.concat(need, "/") or "none"))
  else
    table.insert(parts, #roles == 3 and "any role" or table.concat(roles, "/"))
  end
  table.insert(parts, ("lvl %d-%d"):format(st.minLevel, st.maxLevel))
  return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Filtering and sorting
---------------------------------------------------------------------------
function WIT:PlayerMatches(p, f)
  f = f or self:EffectiveFilters()
  if not p then return false end
  local lvl = p.level or 0
  if lvl > 0 and (lvl < (f.minLevel or 1) or lvl > (f.maxLevel or 60)) then return false end
  if next(f.classes) and not f.classes[p.classFile or ""] then return false end
  local roles = f.roles
  if f.needsMode then
    local need = self:NeededRoles()
    roles = { TANK = roles.TANK and need.TANK, HEALER = roles.HEALER and need.HEALER, DAMAGER = roles.DAMAGER and need.DAMAGER }
  end
  local dpsOK = false
  if roles.DAMAGER and p.roles.DAMAGER then
    local kind = WIT.DpsKind(p.classFile, p.spec)
    dpsOK = (f.dpsType == "ANY") or (kind == f.dpsType) or (kind == "EITHER")
  end
  return (roles.TANK and p.roles.TANK) or (roles.HEALER and p.roles.HEALER) or dpsOK or false
end

local function textMatch(e, text)
  if not text or text == "" then return true end
  text = text:lower()
  local hay = ((e.leaderName or "") .. " " .. (e.comment or "") .. " " .. (e.title or "") .. " " .. (e.activity or "")):lower()
  return hay:find(text, 1, true) ~= nil
end

local function activityMatch(e, acts)
  if not acts or not next(acts) then return true end
  for _, id in ipairs(e.activityIDs or {}) do if acts[id] then return true end end
  return false
end

function WIT:ShowMode()
  local show = self.db.filters.show
  -- solo: show groups to join AND other solo players (you can invite them); in a group: players only
  if show == "AUTO" then return self:GroupSize() > 1 and "PLAYERS" or "ALL" end
  return show
end

---------------------------------------------------------------------------
-- Spam filter: keyword list (editable in Settings) and copy-pasted notes
---------------------------------------------------------------------------
function WIT:SpamWords()
  local words = {}
  for w in (self.db.spam.words or ""):gmatch("[^,]+") do
    w = w:gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if w ~= "" then table.insert(words, w) end
  end
  return words
end

function WIT:IsSpam(e)
  local sp = self.db.spam
  if not sp.enabled then return false end
  local hay = ((e.comment or "") .. " " .. (e.title or "")):lower()
  if hay:match("^%s*$") then return false end
  local padded = " " .. hay:gsub("[%p]", " ") .. " "
  for _, w in ipairs(self.spamWordList or self:SpamWords()) do
    if w:find("%p") then
      if hay:find(w, 1, true) then return true end
    elseif padded:find(" " .. w .. " ", 1, true) then
      return true
    end
  end
  if sp.copyPaste and self.copyPasted then
    local norm = hay:gsub("%s+", " ")
    if self.copyPasted[norm] then return true end
  end
  return false
end

-- notes posted word for word by 3 or more different leaders
function WIT:FindCopyPaste()
  local seen = {}
  for _, e in ipairs(self.results) do
    local norm = (((e.comment or "") .. " " .. (e.title or "")):lower()):gsub("%s+", " ")
    if #norm >= 16 then
      seen[norm] = seen[norm] or {}
      seen[norm][WIT.Key(e.leaderName) or "?"] = true
    end
  end
  local out = {}
  for norm, who in pairs(seen) do
    local n = 0
    for _ in pairs(who) do n = n + 1 end
    if n >= 3 then out[norm] = true end
  end
  return out
end

function WIT:EntryMatches(e, f)
  f = f or self:EffectiveFilters()
  if self:IsSpam(e) then return false, "spam" end
  local show = (f.show == "AUTO") and self:ShowMode() or f.show
  if show == "PLAYERS" and not e.isSolo then return false end
  if show == "GROUPS" and e.isSolo then return false end
  local key = WIT.Key(e.leaderName)
  if key and self.db.blocklist[key] then return false end
  if f.hideWhispered and key and self.whispered[key] then return false end
  if f.hideInvited and key and self.invited[key] then return false end
  if not textMatch(e, f.text) then return false end
  if not activityMatch(e, f.activities) then return false end
  if e.isSolo then
    -- solo on Auto: the setup belongs to leader mode and has no controls here, so it must not hide players
    if f.show == "AUTO" and show == "ALL" then
      local g = {}
      for k, v in pairs(f) do g[k] = v end
      g.roles, g.dpsType, g.classes = OPEN.roles, OPEN.dpsType, OPEN.classes
      g.minLevel, g.maxLevel = OPEN.minLevel, OPEN.maxLevel
      f = g
    end
    return self:PlayerMatches(e.leader, f)
  end
  -- a group matches when it has a free spot for one of my roles
  if f.groupNeedsMe and not self:GroupNeedsMe(e) then return false end
  return true
end

local ROLE_RANK = function(p, e)
  if e and not e.isSolo then
    local r = e.remaining or {}
    if (r.TANK or 0) > 0 then return 1 elseif (r.HEALER or 0) > 0 then return 2 elseif (r.DAMAGER or 0) > 0 then return 3 end
    return 4
  end
  if p.roles.TANK then return 1 elseif p.roles.HEALER then return 2 elseif p.roles.DAMAGER then return 3 end
  return 4
end

local SORTERS = {
  name  = function(e) return (e.leaderName or ""):lower() end,
  class = function(e) return e.leader.className or "" end,
  role  = function(e) return ROLE_RANK(e.leader, e) end,
  level = function(e) return e.leader.level or 0 end,
  zone  = function(e) return e.leader.area or "" end,
  age   = function(e) return e.age or 0 end,
  size  = function(e) return e.numMembers or 1 end,
}
WIT.SORTERS = SORTERS

function WIT:Sort(list, key, asc)
  local get = SORTERS[key] or SORTERS.age
  table.sort(list, function(a, b)
    local x, y = get(a), get(b)
    if x == y then return (a.leaderName or "") < (b.leaderName or "") end
    if asc then return x < y else return x > y end
  end)
  return list
end

function WIT:Rebuild()
  local view = {}
  local f = self:EffectiveFilters()
  self.spamWordList = self:SpamWords()
  self.copyPasted = self:FindCopyPaste()
  self.spamHidden = 0
  for _, e in ipairs(self.results) do
    local okMatch, why = self:EntryMatches(e, f)
    if why == "spam" then self.spamHidden = self.spamHidden + 1 end
    if okMatch then table.insert(view, e) end
  end
  self:Sort(view, self.db.sortKey, self.db.sortAsc)
  self.view = view
  self:Fire("VIEW_CHANGED")
  return view
end

-- Solo players in the current view that my invite rule would invite now
function WIT:RuleMatches()
  local out = {}
  if not self:ActiveSetup() then return out end -- smart invite only works for a setup you applied
  for _, e in ipairs(self.view) do
    local key = WIT.Key(e.leaderName)
    if e.isSolo and key and not self.invited[key] then table.insert(out, e) end
  end
  return out
end

-- Which role would this player take in my group right now? nil = no room for them.
-- Respects the setup's roles, free spots per role, and (unless turned off) no duplicate
-- classes, except classes you ticked in the setup on purpose.
local ROLE_PREF = { "TANK", "HEALER", "DAMAGER" }
function WIT:SlotFor(e, left, classes)
  if not (e and e.isSolo and e.leader) then return nil end
  local st = self:ActiveSetup()
  if not st then return nil end
  left = left or self:RoleSlotsLeft()
  classes = classes or self:GroupClasses()
  local cls = e.leader.classFile
  if st.noDupes and cls and (classes[cls] or 0) > 0 and not st.classes[cls] then return nil end
  local f = self:EffectiveFilters()
  local stop = self.db.rule.stopWhenFull
  for _, r in ipairs(ROLE_PREF) do
    if e.leader.roles[r] and f.roles[r] and (not stop or left[r] > 0) then
      if r ~= "DAMAGER" or f.dpsType == "ANY" then return r end
      local kind = WIT.DpsKind(cls, e.leader.spec)
      if kind == f.dpsType or kind == "EITHER" then return r end
    end
  end
  return nil
end

-- The players a smart invite would invite now, each with the role they'd take
function WIT:InvitePlan()
  local plan = {}
  if not self:ActiveSetup() then return plan end
  local left = self:RoleSlotsLeft()
  local classes = self:GroupClasses()
  local slots = self.db.rule.stopWhenFull and self:OpenSlots() or 39
  for _, e in ipairs(self:RuleMatches()) do
    if #plan >= slots then break end
    local role = self:SlotFor(e, left, classes)
    if role then
      table.insert(plan, { entry = e, role = role })
      left[role] = left[role] - 1
      local cls = e.leader.classFile
      if cls then classes[cls] = (classes[cls] or 0) + 1 end
    end
  end
  return plan
end

---------------------------------------------------------------------------
-- Templates
---------------------------------------------------------------------------
function WIT:FillTemplate(text, e)
  local p = e and e.leader or {}
  local myClass = (UnitClass and UnitClass("player")) or ""
  local myLevel = (UnitLevel and UnitLevel("player")) or ""
  local assigned = UnitGroupRolesAssigned and safe(UnitGroupRolesAssigned("player"))
  local _, roleSrc = self:MyRoles()
  local myRole = (roleSrc ~= "none" and self:MyRoleText())
    or (self.db.myRole ~= "" and self.db.myRole) or ROLE_LABEL[assigned or ""] or self:MyRoleText()
  local wanted = {}
  if p.roles then
    local f = self:EffectiveFilters()
    if f.roles.TANK and p.roles.TANK then table.insert(wanted, "tank") end
    if f.roles.HEALER and p.roles.HEALER then table.insert(wanted, "healer") end
    if f.roles.DAMAGER and p.roles.DAMAGER then
      table.insert(wanted, (f.dpsType == "RANGED" and "ranged DPS") or (f.dpsType == "MELEE" and "melee DPS") or "DPS")
    end
  end
  local vals = {
    name = WIT.ShortName(e and e.leaderName or ""),
    class = p.className or "", level = tostring(p.level or ""),
    role = (#wanted > 0 and table.concat(wanted, "/")) or (p.roles and WIT.RoleText(p):lower()) or "",
    dungeon = (e and e.activity ~= "" and e.activity) or "the dungeon",
    myclass = myClass, mylevel = tostring(myLevel), myrole = myRole,
    open = tostring(self:OpenSlots()),
  }
  return (text:gsub("{(%w+)}", function(k) return vals[k:lower()] or ("{" .. k .. "}") end))
end

---------------------------------------------------------------------------
-- Actions (whisper / invite). Whispers are queued to avoid chat throttling.
---------------------------------------------------------------------------
WIT.sendQueue = {}
local sending = false

local function rawWhisper(msg, target)
  if C_ChatInfo and C_ChatInfo.SendChatMessage then
    C_ChatInfo.SendChatMessage(msg, "WHISPER", nil, target)
  elseif SendChatMessage then
    SendChatMessage(msg, "WHISPER", nil, target)
  end
end

local function pump()
  local job = table.remove(WIT.sendQueue, 1)
  if not job then sending = false return end
  local ok, err = pcall(rawWhisper, job.msg, job.target)
  if not ok then WIT:Print("Could not whisper " .. job.target .. ": " .. tostring(err)) end
  if C_Timer and C_Timer.After then C_Timer.After(1.2, pump) else pump() end
end

function WIT:Whisper(target, msg)
  if not target or not msg or msg == "" then return false end
  table.insert(self.sendQueue, { target = target, msg = msg })
  local key = WIT.Key(target)
  if key then self.whispered[key] = now() end
  if not sending then sending = true pump() end
  self:Fire("STATE_CHANGED")
  return true
end

function WIT:WhisperEntry(e, templateIndex)
  if not templateIndex and e then
    templateIndex = e.isSolo and self.db.defaultTemplate or (e.isSolo == false and self.db.groupTemplate) or self.db.defaultTemplate
  end
  local t = self.db.templates[templateIndex] or self.db.templates[1]
  if not (e and t) then return false end
  return self:Whisper(e.leaderName, self:FillTemplate(t.text, e))
end

function WIT:Invite(name, role)
  if not name then return false end
  local key = WIT.Key(name)
  if key and self.invited[key] then return false end
  local fn = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
  if not fn then return false end
  local ok, err = pcall(fn, name)
  if not ok then self:Print("Invite failed for " .. name .. ": " .. tostring(err)) return false end
  if key then
    self.invited[key] = now()
    local e = self:FindByName(name)
    if e and e.isSolo then
      role = role or self:SlotFor(e) or nil
      self.pending[key] = { role = role, classFile = e.leader.classFile, time = now() }
    end
  end
  self:Fire("STATE_CHANGED")
  return true
end

-- Invite every current rule match, up to the open slots. Call this from a button click.
function WIT:InviteMatches()
  local n = 0
  for _, item in ipairs(self:InvitePlan()) do
    if self:Invite(item.entry.leaderName, item.role) then n = n + 1 end
  end
  if n > 0 then self:Print(("Invited %d player%s."):format(n, n == 1 and "" or "s")) end
  self:Rebuild()
  return n
end

function WIT:WhisperMatches()
  local n = 0
  for _, item in ipairs(self:InvitePlan()) do
    local e = item.entry
    local key = WIT.Key(e.leaderName)
    if not self.whispered[key] then
      if self:WhisperEntry(e) then n = n + 1 end
    end
  end
  if n > 0 then self:Print(("Whispered %d player%s."):format(n, n == 1 and "" or "s")) end
  self:Rebuild()
  return n
end

---------------------------------------------------------------------------
-- Searching. Blizzard only allows C_LFGList.Search from a real click, so this
-- must be called from a button's OnClick.
---------------------------------------------------------------------------
function WIT:Search()
  if not (C_LFGList and C_LFGList.Search) then return false end
  local args = self.lastSearchArgs
  local ok, err
  if args then
    ok, err = pcall(C_LFGList.Search, unpack(args, 1, args.n))
  else
    local cats = C_LFGList.GetAvailableCategories and C_LFGList.GetAvailableCategories() or {}
    local cat = cats[1]
    if not cat then self:Print("Open the Looking For Group window and search once first.") return false end
    ok, err = pcall(C_LFGList.Search, cat)
  end
  if not ok then self:Print("Search failed: " .. tostring(err)) end
  return ok
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
function WIT:OnResults()
  self.results = self:ReadResults()
  self.lastUpdate = now()
  self:Rebuild()
  -- pop-up alerts for new matches
  if self.db.rule.enabled and self.db.rule.mode == "ALERT" and self:OpenSlots() > 0 then
    for _, item in ipairs(self:InvitePlan()) do
      local e = item.entry
      local key = WIT.Key(e.leaderName)
      if not self.alerted[key] then
        self.alerted[key] = true
        self:Fire("ALERT", e)
      end
    end
  end
end

function WIT:FindByName(name)
  local key = WIT.Key(name)
  for _, e in ipairs(self.results) do
    if WIT.Key(e.leaderName) == key then return e end
  end
end

local function hasKeyword(msg, kw)
  if not kw or kw == "" then return false end
  msg = " " .. msg:lower():gsub("[%p]", " ") .. " "
  return msg:find(" " .. kw:lower() .. " ", 1, true) ~= nil
end
WIT.hasKeyword = hasKeyword

function WIT:OnWhisper(msg, sender)
  msg, sender = safe(msg), safe(sender)
  if not msg or not sender then return end
  local e = self:FindByName(sender)
  local item = { from = sender, msg = msg, time = now(), entry = e }
  table.insert(self.inbox, 1, item)
  while #self.inbox > 30 do table.remove(self.inbox) end
  local key = WIT.Key(sender)
  local r = self.db.rule
  if r.enabled and self:OpenSlots() > 0 and not self.invited[key] then
    local matches = e and e.isSolo and self:EntryMatchesIgnoringSeen(e) and self:SlotFor(e)
    local wantsInvite = r.keywordInvite and hasKeyword(msg, r.keyword)
    local repliedToUs = (r.mode == "WHISPER") and self.whispered[key]
    if matches and (wantsInvite or repliedToUs) then
      if self:Invite(sender, matches) then
        self:Print("Auto-invited " .. sender .. ".")
        item.invited = true
      end
    end
  end
  self:Fire("INBOX_CHANGED")
end

-- same as EntryMatches but does not hide people we already whispered (they are replying)
function WIT:EntryMatchesIgnoringSeen(e)
  local f = self:EffectiveFilters()
  f.hideWhispered, f.hideInvited, f.text = false, false, ""
  return self:EntryMatches(e, f)
end

function WIT:OnPartyInvite(sender)
  sender = safe(sender)
  if not (sender and self.db.autoAcceptWhispered) then return false end
  local key = WIT.Key(sender)
  if key and self.whispered[key] and AcceptGroup then
    AcceptGroup()
    self.pendingHidePopup = true
    self:Print("Accepted invite from " .. sender .. ".")
    return true
  end
  return false
end

function WIT:OnRosterChanged()
  self:CleanPending()
  if self.pendingHidePopup and StaticPopup_Hide then
    StaticPopup_Hide("PARTY_INVITE")
    self.pendingHidePopup = false
  end
  self:Rebuild()
end

local ev = CreateFrame and CreateFrame("Frame")
WIT.eventFrame = ev
if ev then
  ev:RegisterEvent("ADDON_LOADED")
  ev:RegisterEvent("PLAYER_LOGIN")
  ev:RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
  ev:RegisterEvent("LFG_LIST_SEARCH_RESULT_UPDATED")
  ev:RegisterEvent("CHAT_MSG_WHISPER")
  ev:RegisterEvent("PARTY_INVITE_REQUEST")
  ev:RegisterEvent("GROUP_ROSTER_UPDATE")
  ev:RegisterEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE")
  ev:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
      if ... == ADDON then WIT:InitDB() end
    elseif event == "PLAYER_LOGIN" then
      if not WIT.db then WIT:InitDB() end
      if hooksecurefunc and C_LFGList and C_LFGList.Search then
        -- remember the native window's last search so our Refresh repeats it
        hooksecurefunc(C_LFGList, "Search", function(...)
          WIT.lastSearchArgs = { n = select("#", ...), ... }
        end)
      end
      WIT:Fire("LOGIN")
    elseif not WIT.db then
      return
    elseif event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" then
      WIT:Guard("list", WIT.OnResults, WIT)
    elseif event == "LFG_LIST_SEARCH_RESULT_UPDATED" then
      if WIT.updateTimer then return end
      if C_Timer and C_Timer.After then
        WIT.updateTimer = true
        C_Timer.After(0.5, function() WIT.updateTimer = nil WIT:Guard("list", WIT.OnResults, WIT) end)
      end
    elseif event == "CHAT_MSG_WHISPER" then
      local msg, sender = ...
      WIT:Guard("whispers", WIT.OnWhisper, WIT, msg, sender)
    elseif event == "PARTY_INVITE_REQUEST" then
      WIT:Guard("auto-accept", WIT.OnPartyInvite, WIT, (...))
    elseif event == "GROUP_ROSTER_UPDATE" then
      WIT:Guard("list", WIT.OnRosterChanged, WIT)
    elseif event == "LFG_LIST_ACTIVE_ENTRY_UPDATE" then
      -- I listed or unlisted: the "Unlist me" button follows
      WIT:Fire("STATE_CHANGED")
    end
  end)
end
