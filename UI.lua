-- Where is team: shared widgets, the skin over Blizzard's LFG window, the standalone window,
-- templates, whisper inbox and the match pop-up.
local ADDON, WIT = ...

local GOLD = { 0.91, 0.71, 0.30 }
local ROW_H = 24
local UI = {}
WIT.UI = UI

local function classColor(classFile)
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile or ""]
  if c then return c.r, c.g, c.b end
  return 0.9, 0.9, 0.9
end

local function backdrop(f, alpha)
  if not f.SetBackdrop then return end
  f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  f:SetBackdropColor(0.08, 0.07, 0.05, alpha or 0.95)
  f:SetBackdropBorderColor(0.29, 0.24, 0.17, 1)
end

local function text(parent, template, str)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  if str then fs:SetText(str) end
  return fs
end

local function button(parent, label, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 90, h or 22)
  b:SetText(label)
  return b
end

local function check(parent, label, onClick)
  local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  c:SetSize(22, 22)
  c.label = text(c, "GameFontHighlightSmall", label)
  c.label:SetPoint("LEFT", c, "RIGHT", 2, 0)
  c:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
  return c
end

local function editbox(parent, w, numeric)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(w, 20)
  e:SetAutoFocus(false)
  if numeric then e:SetNumeric(true) e:SetMaxLetters(2) end
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  return e
end

local function ago(seconds)
  seconds = math.floor(seconds or 0)
  if seconds < 60 then return seconds .. "s" end
  if seconds < 3600 then return math.floor(seconds / 60) .. "m" end
  return math.floor(seconds / 3600) .. "h"
end
UI.ago = ago

local MODE_LABEL = { ALERT = "Pop-up on match", CLICK = "Invite on click", WHISPER = "Whisper first" }

---------------------------------------------------------------------------
-- Shared: filter controls (used by the drawer and the standalone window)
---------------------------------------------------------------------------
UI.filterSets = {}
-- The drawer: view options on top, then either "I am" (looking at groups) or the setup (looking at players).
function UI:BuildFilters(parent, width)
  local db = WIT.db
  local F = db.filters
  local ST = function() return WIT:EditSetup() end
  local setupChanged = function() WIT:SetupChanged() end
  local c = { frame = parent, width = width }
  local y = -8
  local function header(p, str)
    local h = text(p, "GameFontNormalSmall", str)
    h:SetPoint("TOPLEFT", 10, y)
    h:SetTextColor(unpack(GOLD))
    y = y - 16
    return h
  end

  header(parent, "LOOKING FOR")
  c.show = button(parent, "", width - 20, 20)
  c.show:SetPoint("TOPLEFT", 10, y)
  c.show:SetScript("OnClick", function()
    local order = { AUTO = "GROUPS", GROUPS = "PLAYERS", PLAYERS = "ALL", ALL = "AUTO" }
    F.show = order[F.show] or "AUTO"
    WIT:Rebuild()
  end)
  y = y - 24
  c.sort = button(parent, "", width - 46, 20)
  c.sort:SetPoint("TOPLEFT", 10, y)
  c.sort:SetScript("OnClick", function()
    local order = { role = "class", class = "level", level = "name", name = "age", age = "role" }
    db.sortKey = order[db.sortKey] or "role"
    db.sortAsc = (db.sortKey ~= "level")
    WIT:Rebuild()
  end)
  c.sortDir = button(parent, "", 22, 20)
  c.sortDir:SetPoint("LEFT", c.sort, "RIGHT", 4, 0)
  c.sortDir:SetScript("OnClick", function() db.sortAsc = not db.sortAsc WIT:Rebuild() end)
  y = y - 24
  local sl = text(parent, nil, "Search")
  sl:SetPoint("TOPLEFT", 12, y - 4)
  c.search = editbox(parent, width - 70, false)
  c.search:SetPoint("LEFT", sl, "RIGHT", 10, 0)
  c.search:SetScript("OnTextChanged", function(s, user) if user then F.text = s:GetText() or "" WIT:Rebuild() end end)
  y = y - 26
  c.hideW = check(parent, "Hide people I whispered", function(v) F.hideWhispered = v WIT:Rebuild() end)
  c.hideW:SetPoint("TOPLEFT", 6, y) y = y - 22
  c.hideI = check(parent, "Hide people I invited", function(v) F.hideInvited = v WIT:Rebuild() end)
  c.hideI:SetPoint("TOPLEFT", 6, y) y = y - 26
  c.top = y

  ---------------- groups: who I am
  local solo = CreateFrame("Frame", nil, parent)
  solo:SetPoint("TOPLEFT", c.hideI, "BOTTOMLEFT", -6, -12)
  solo:SetWidth(width)
  c.soloBox = solo
  y = 0
  y = -4
  c.needMe = check(solo, "Only groups with a spot for me", function(v) F.groupNeedsMe = v WIT:Rebuild() end)
  c.needMe:SetPoint("TOPLEFT", 6, y)
  y = y - 26
  c.roleSrc = text(solo, "GameFontDisableSmall", "")
  c.roleSrc:SetPoint("TOPLEFT", 12, y)
  c.roleSrc:SetWidth(width - 24)
  c.roleSrc:SetJustifyH("LEFT")
  y = y - 36
  c.soloHint = text(solo, "GameFontDisableSmall",
    "Whisper sends your \"Ask to join\" message. Invites from leaders you whispered are accepted automatically.")
  c.soloHint:SetPoint("TOPLEFT", 12, y)
  c.soloHint:SetWidth(width - 24)
  c.soloHint:SetJustifyH("LEFT")
  y = y - 56
  c.soloHeight = -y
  solo:SetHeight(c.soloHeight)

  ---------------- players: my setup
  local lead = CreateFrame("Frame", nil, parent)
  lead:SetPoint("TOPLEFT", c.hideI, "BOTTOMLEFT", -6, -12)
  lead:SetWidth(width)
  c.leadBox = lead
  y = 0
  header(lead, "1. SETUP: PLAYERS I WANT")
  c.prev = button(lead, "<", 22, 20)
  c.prev:SetPoint("TOPLEFT", 10, y)
  c.prev:SetScript("OnClick", function() db.editSetup = (db.editSetup - 2) % #db.setups + 1 UI:Refresh() end)
  c.name = editbox(lead, width - 78, false)
  c.name:SetMaxLetters(30)
  c.name:SetPoint("LEFT", c.prev, "RIGHT", 8, 0)
  c.name:SetScript("OnTextChanged", function(s, user) if user then ST().name = s:GetText() or "" UI:Refresh() end end)
  c.next = button(lead, ">", 22, 20)
  c.next:SetPoint("LEFT", c.name, "RIGHT", 4, 0)
  c.next:SetScript("OnClick", function() db.editSetup = db.editSetup % #db.setups + 1 UI:Refresh() end)
  y = y - 24
  c.new = button(lead, "New", (width - 26) / 2, 20)
  c.new:SetPoint("TOPLEFT", 10, y)
  c.new:SetScript("OnClick", function() WIT:NewSetup() end)
  c.del = button(lead, "Delete", (width - 26) / 2, 20)
  c.del:SetPoint("LEFT", c.new, "RIGHT", 6, 0)
  c.del:SetScript("OnClick", function() WIT:DeleteSetup() UI:Refresh() end)
  y = y - 26
  c.auto = check(lead, "Roles: what my group is missing", function(v) ST().autoRoles = v setupChanged() end)
  c.auto:SetPoint("TOPLEFT", 6, y)
  y = y - 20
  c.roles = {}
  for i, r in ipairs({ "TANK", "HEALER", "DAMAGER" }) do
    local cb = check(lead, WIT.ROLE_LABEL[r], function(v) ST().roles[r] = v setupChanged() end)
    cb:SetPoint("TOPLEFT", 6 + (i - 1) * 60, y)
    c.roles[r] = cb
  end
  y = y - 24
  c.dps = button(lead, "", width - 20, 20)
  c.dps:SetPoint("TOPLEFT", 10, y)
  c.dps:SetScript("OnClick", function()
    local st = ST()
    st.dpsType = (st.dpsType == "ANY" and "RANGED") or (st.dpsType == "RANGED" and "MELEE") or "ANY"
    setupChanged()
  end)
  y = y - 24
  c.classes = {}
  for i, cls in ipairs(WIT.CLASS_ORDER) do
    local cb = check(lead, WIT.CLASS_NAMES[cls], function(v) ST().classes[cls] = v or nil setupChanged() end)
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    cb:SetPoint("TOPLEFT", 6 + col * 88, y - row * 19)
    cb.label:SetTextColor(classColor(cls))
    c.classes[cls] = cb
  end
  y = y - 98
  local lv = text(lead, nil, "Level")
  lv:SetPoint("TOPLEFT", 12, y - 4)
  c.minLvl = editbox(lead, 30, true)
  c.minLvl:SetPoint("LEFT", lv, "RIGHT", 10, 0)
  local dash = text(lead, nil, "to")
  dash:SetPoint("LEFT", c.minLvl, "RIGHT", 6, 0)
  c.maxLvl = editbox(lead, 30, true)
  c.maxLvl:SetPoint("LEFT", dash, "RIGHT", 10, 0)
  local function lvl()
    ST().minLevel = tonumber(c.minLvl:GetText()) or 1
    ST().maxLevel = tonumber(c.maxLvl:GetText()) or 60
    setupChanged()
  end
  c.minLvl:SetScript("OnTextChanged", function(_, user) if user then lvl() end end)
  c.maxLvl:SetScript("OnTextChanged", function(_, user) if user then lvl() end end)
  y = y - 24
  c.noDupes = check(lead, "No duplicate classes", function(v) ST().noDupes = v setupChanged() end)
  c.noDupes:SetPoint("TOPLEFT", 6, y)
  y = y - 18
  local dupHint = text(lead, "GameFontDisableSmall", "Classes ticked above are allowed twice.")
  dupHint:SetPoint("TOPLEFT", 12, y)
  y = y - 18
  header(lead, "2. APPLY")
  c.apply = button(lead, "Apply setup", (width - 26) / 2, 22)
  c.apply:SetPoint("TOPLEFT", 10, y)
  c.apply:SetScript("OnClick", function() WIT:ApplySetup() end)
  c.clear = button(lead, "Show everyone", (width - 26) / 2, 22)
  c.clear:SetPoint("LEFT", c.apply, "RIGHT", 6, 0)
  c.clear:SetScript("OnClick", function() WIT:ClearSetup() end)
  y = y - 26
  c.active = text(lead, "GameFontHighlightSmall", "")
  c.active:SetPoint("TOPLEFT", 12, y)
  c.active:SetWidth(width - 24)
  c.active:SetJustifyH("LEFT")
  y = y - 34
  c.leadHeight = -y
  lead:SetHeight(c.leadHeight)

  c.bottom = c.top - 8 - math.max(c.soloHeight, c.leadHeight)
  table.insert(self.filterSets, c)
  return c
end

function UI:RefreshFilters(c)
  local db, F = WIT.db, WIT.db.filters
  local mode = WIT:ShowMode()
  local solo = WIT:GroupSize() <= 1
  local showGroups = (mode == "GROUPS") or (mode == "ALL" and solo)
  local showPlayers = (mode == "PLAYERS") or (mode == "ALL" and not solo)
  c.soloBox:SetShown(showGroups)
  c.leadBox:SetShown(showPlayers)
  c.height = -c.top + 8 + (showGroups and c.soloHeight or c.leadHeight)

  local showLabel = { AUTO = "Auto: " .. (mode == "PLAYERS" and "players (I have a group)" or "groups + players (solo)"),
    PLAYERS = "Players for my group", GROUPS = "Groups to join", ALL = "Everyone" }
  c.show:SetText(showLabel[F.show] or "Everyone")
  local sortLabel = { role = "Role", class = "Class", level = "Level", name = "Name", age = "Newest", zone = "Zone" }
  c.sort:SetText("Sort: " .. (sortLabel[db.sortKey] or db.sortKey))
  c.sortDir:SetText(db.sortAsc and "^" or "v")
  if not c.search:HasFocus() then c.search:SetText(F.text or "") end
  c.hideW:SetChecked(F.hideWhispered)
  c.hideI:SetChecked(F.hideInvited)

  -- my roles come from Blizzard's "List yourself" tab
  local _, src = WIT:MyRoles()
  c.roleSrc:SetText(src == "blizzard" and ("Your roles: " .. WIT:MyRoleText() .. " (from Blizzard's \"List yourself\" tab).")
    or "Tick your roles in Blizzard's \"List yourself\" tab.")
  c.needMe:SetChecked(F.groupNeedsMe)

  -- setup
  local st = WIT:EditSetup()
  if not c.name:HasFocus() then c.name:SetText(st.name or "") end
  c.del:SetEnabled(#db.setups > 1)
  c.auto:SetChecked(st.autoRoles)
  local need = st.autoRoles and WIT:NeededRoles()
  for r, cb in pairs(c.roles) do
    cb:SetChecked(need and need[r] or (not need and st.roles[r]))
    cb:SetEnabled(not st.autoRoles)
  end
  for cls, cb in pairs(c.classes) do cb:SetChecked(st.classes[cls] and true or false) end
  c.noDupes:SetChecked(st.noDupes)
  c.dps:SetText("DPS type: " .. ((st.dpsType == "RANGED" and "Ranged") or (st.dpsType == "MELEE" and "Melee") or "Any"))
  if not c.minLvl:HasFocus() then c.minLvl:SetText(tostring(st.minLevel)) end
  if not c.maxLvl:HasFocus() then c.maxLvl:SetText(tostring(st.maxLevel)) end
  local active = WIT:ActiveSetup()
  if active then
    c.active:SetText("|cffaad372Applied:|r " .. active.name .. "\n|cffb5aa93" .. WIT:SetupSummary(active) .. "|r")
  else
    c.active:SetText("|cffb5aa93No setup applied: showing every player.|r")
  end
  c.apply:SetText(db.activeSetup == db.editSetup and "Re-apply" or "Apply setup")
  c.clear:SetEnabled(active ~= nil)
end

---------------------------------------------------------------------------
-- Shared: the result list (columns, sortable headers, rows with Whisper/Invite)
---------------------------------------------------------------------------
-- cols: { key, label, width } ; key is a WIT.SORTERS key
function UI:BuildList(parent, cols, numRows, rowWidth, top)
  local L = { cols = cols, rows = {}, offset = 0, numRows = numRows }
  local db = WIT.db
  parent:EnableMouseWheel(true)
  parent:SetScript("OnMouseWheel", function(_, delta)
    local maxOff = math.max(0, #WIT.view - numRows)
    L.offset = math.min(maxOff, math.max(0, L.offset - delta * 3))
    UI:FillList(L)
  end)
  local x = 8
  L.sortBtns = {}
  for _, col in ipairs(cols) do
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(col[3], 18)
    b:SetPoint("TOPLEFT", x, top)
    b.fs = text(b, "GameFontNormalSmall", col[2])
    b.fs:SetPoint("LEFT")
    b:SetScript("OnClick", function()
      if db.sortKey == col[1] then db.sortAsc = not db.sortAsc else db.sortKey = col[1] db.sortAsc = (col[1] ~= "level") end
      WIT:Rebuild()
    end)
    col.x = x
    L.sortBtns[col[1]] = b
    x = x + col[3] + 4
  end
  for i = 1, numRows do
    local r = CreateFrame("Button", nil, parent)
    r:SetSize(rowWidth, ROW_H)
    r:SetPoint("TOPLEFT", 4, top - 20 - (i - 1) * ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.bg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.04 or 0)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.12)
    r.cells = {}
    for ci, col in ipairs(cols) do
      local fs = text(r, "GameFontHighlightSmall", "")
      fs:SetPoint("LEFT", col.x - 4, 0)
      fs:SetWidth(col[3])
      fs:SetJustifyH("LEFT")
      fs:SetWordWrap(false)
      r.cells[ci] = fs
    end
    -- Blizzard's own role icons in the Role column
    for ci, col in ipairs(cols) do
      if col[1] == "role" then
        r.roleCell = ci
        r.icons = {}
        for k, role in ipairs({ "TANK", "HEALER", "DAMAGER" }) do
          local ic = r:CreateTexture(nil, "ARTWORK")
          ic:SetSize(16, 16)
          ic:SetPoint("LEFT", r, "LEFT", col.x - 4 + (k - 1) * 30, 0)
          local n = text(r, "GameFontHighlightSmall", "")
          n:SetPoint("LEFT", ic, "RIGHT", 2, 0)
          r.icons[role] = { tex = ic, count = n }
        end
        r.dpsKind = text(r, "GameFontDisableSmall", "")
      end
    end
    r.invite = button(r, "Invite", 50, 20)
    r.invite:SetPoint("RIGHT", 0, 0)
    r.whisper = button(r, "Whisper", 58, 20)
    r.whisper:SetPoint("RIGHT", r.invite, "LEFT", -2, 0)
    r.whisper:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.whisper:SetScript("OnClick", function(_, mouse)
      if not r.entry then return end
      if mouse == "RightButton" then UI:TemplateMenu(r.whisper, r.entry) else WIT:WhisperEntry(r.entry) end
    end)
    r.invite:SetScript("OnClick", function() if r.entry then WIT:Invite(r.entry.leaderName) end end)
    r:RegisterForClicks("RightButtonUp")
    r:SetScript("OnClick", function(_, mouse) if r.entry and mouse == "RightButton" then UI:TemplateMenu(r, r.entry) end end)
    r:SetScript("OnEnter", function(self) UI:RowTooltip(self) end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    L.rows[i] = r
  end
  return L
end

local CELL = {
  name = function(e) local n = WIT.ShortName(e.leaderName) if not e.isSolo then n = n .. " (" .. e.numMembers .. ")" end return n end,
  class = function(e) return e.leader.className or "?" end,
  role = function(e) return e.isSolo and WIT.RoleText(e.leader) or WIT.NeedsText(e) end,
  level = function(e) local l = e.leader.level return (l and l > 0) and tostring(l) or "?" end,
  zone = function(e) return e.leader.area or "" end,
  age = function(e) return ago(e.age) end,
}

function UI:FillList(L)
  local db = WIT.db
  local view = WIT.view
  local maxOff = math.max(0, #view - L.numRows)
  if L.offset > maxOff then L.offset = maxOff end
  for key, b in pairs(L.sortBtns) do
    local label
    for _, col in ipairs(L.cols) do if col[1] == key then label = col[2] end end
    if db.sortKey == key then label = label .. (db.sortAsc and " ^" or " v") end
    b.fs:SetText(label)
  end
  for i, r in ipairs(L.rows) do
    local e = view[i + L.offset]
    r.entry = e
    if e then
      local key = WIT.Key(e.leaderName)
      for ci, col in ipairs(L.cols) do
        r.cells[ci]:SetText(CELL[col[1]](e))
        if col[1] == "class" then r.cells[ci]:SetTextColor(classColor(e.leader.classFile)) end
      end
      if r.icons then UI:FillRoleIcons(r, e) end
      r.whisper:SetText(WIT.whispered[key] and "Sent" or "Whisper")
      -- like Blizzard's own button: only solo listings can be invited
      r.invite:SetText(WIT.invited[key] and "Sent" or "Invite")
      r.invite:SetEnabled(e.isSolo and not WIT.invited[key])
      r:Show()
    else
      r:Hide()
    end
  end
end

local ROLE_ATLAS = { TANK = "groupfinder-icon-role-large-tank", HEALER = "groupfinder-icon-role-large-heal",
  DAMAGER = "groupfinder-icon-role-large-dps" }
local ROLE_ATLAS_SOLO = { TANK = "groupfinder-icon-role-micro-tank", HEALER = "groupfinder-icon-role-micro-heal",
  DAMAGER = "groupfinder-icon-role-micro-dps" }

-- Groups: each role icon with how many they have; bright = they still need that role.
-- Solo players: the icons of the roles they can fill, plus ranged/melee for DPS.
function UI:FillRoleIcons(r, e)
  r.cells[r.roleCell]:SetText("")
  if e.noRoles then
    for _, role in ipairs({ "TANK", "HEALER", "DAMAGER" }) do r.icons[role].tex:Hide() r.icons[role].count:SetText("") end
    if r.dpsKind then r.dpsKind:SetText("") end
    r.cells[r.roleCell]:SetText(WIT.NeedsText(e))
    return
  end
  local slot = 0
  for _, role in ipairs({ "TANK", "HEALER", "DAMAGER" }) do
    local ic = r.icons[role]
    ic.tex:ClearAllPoints()
    if e.isSolo then
      if e.leader.roles[role] then
        ic.tex:SetAtlas(ROLE_ATLAS_SOLO[role], false)
        ic.tex:SetPoint("LEFT", r.cells[r.roleCell], "LEFT", slot * 18, 0)
        ic.tex:SetDesaturated(false)
        ic.tex:SetAlpha(1)
        ic.tex:Show()
        slot = slot + 1
      else
        ic.tex:Hide()
      end
      ic.count:SetText("")
    else
      local open = (e.remaining and e.remaining[role] or 0) > 0
      ic.tex:SetAtlas(ROLE_ATLAS[role], false)
      ic.tex:SetPoint("LEFT", r.cells[r.roleCell], "LEFT", slot * 32, 0)
      ic.tex:SetDesaturated(not open)
      ic.tex:SetAlpha(open and 1 or 0.45)
      ic.tex:Show()
      ic.count:SetText(tostring(e.counts and e.counts[role] or 0))
      if open then ic.count:SetTextColor(0.67, 0.83, 0.45) else ic.count:SetTextColor(0.6, 0.6, 0.6) end
      slot = slot + 1
    end
  end
  r.dpsKind:ClearAllPoints()
  if e.isSolo and e.leader.roles.DAMAGER then
    local kind = WIT.DpsKind(e.leader.classFile, e.leader.spec)
    r.dpsKind:SetText((kind == "RANGED" and "Ranged") or (kind == "MELEE" and "Melee") or "")
    r.dpsKind:SetPoint("LEFT", r.cells[r.roleCell], "LEFT", slot * 18 + 2, 0)
  else
    r.dpsKind:SetText("")
  end
end

function UI:RowTooltip(r)
  local e = r.entry
  if not e then return end
  GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
  GameTooltip:AddLine(WIT.ShortName(e.leaderName), classColor(e.leader.classFile))
  GameTooltip:AddLine(("%d %s  ·  %s"):format(e.leader.level or 0, e.leader.className or "", e.leader.area or ""), 1, 1, 1)
  if e.activity ~= "" then GameTooltip:AddLine(e.activity, 1, 1, 1, true) end
  if e.comment ~= "" then GameTooltip:AddLine(e.comment, 0.8, 0.8, 0.8, true) end
  GameTooltip:AddLine("Listed " .. ago(e.age) .. " ago", 0.7, 0.7, 0.7)
  if not e.isSolo then
    GameTooltip:AddLine(("%d members  ·  %s"):format(e.numMembers, WIT.NeedsText(e)), unpack(GOLD))
    for _, m in ipairs(e.members) do
      GameTooltip:AddDoubleLine(("%s %d %s"):format(WIT.ShortName(m.name or "?"), m.level or 0, m.className or ""),
        WIT.RoleText(m), classColor(m.classFile))
    end
  end
  GameTooltip:AddLine("Whisper: left-click sends your default template, right-click picks one.", 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

function UI:TemplateMenu(owner, e)
  local db = WIT.db
  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(owner, function(_, root)
      root:CreateTitle("Whisper " .. WIT.ShortName(e.leaderName))
      for i, t in ipairs(db.templates) do
        if t.text ~= "" then root:CreateButton(t.name, function() WIT:WhisperEntry(e, i) end) end
      end
      root:CreateDivider()
      root:CreateButton("Hide this player", function() db.blocklist[WIT.Key(e.leaderName)] = true WIT:Rebuild() end)
    end)
  else
    self.menuIndex = ((self.menuIndex or db.defaultTemplate) % #db.templates) + 1
    WIT:WhisperEntry(e, self.menuIndex)
  end
end

---------------------------------------------------------------------------
-- Shared: smart invite bar
---------------------------------------------------------------------------
function UI:BuildActionBar(parent, compact)
  local db = WIT.db
  local a = {}
  a.rule = check(parent, "Smart invite", function(v) db.rule.enabled = v UI:Refresh() end)
  a.mode = button(parent, "", compact and 118 or 140, 22)
  a.mode:SetPoint("LEFT", a.rule.label, "RIGHT", 6, 0)
  a.mode:SetScript("OnClick", function()
    local m = db.rule.mode
    db.rule.mode = (m == "ALERT" and "CLICK") or (m == "CLICK" and "WHISPER") or "ALERT"
    UI:Refresh()
  end)
  a.invite = button(parent, "Invite matches", compact and 104 or 140, 22)
  a.invite:SetScript("OnClick", function() WIT:InviteMatches() end)
  a.whisper = button(parent, "Whisper matches", compact and 112 or 140, 22)
  a.whisper:SetScript("OnClick", function() WIT:WhisperMatches() end)
  return a
end

function UI:RefreshActionBar(a, compact)
  local db = WIT.db
  a.rule:SetChecked(db.rule.enabled)
  a.mode:SetText(MODE_LABEL[db.rule.mode] or "")
  local n = #WIT:InvitePlan()
  a.invite:SetText((compact and "Invite (%d)" or "Invite matches (%d)"):format(n))
  a.whisper:SetText((compact and "Whisper (%d)" or "Whisper matches (%d)"):format(n))
  a.invite:SetEnabled(n > 0)
  a.whisper:SetEnabled(n > 0)
  local applied = WIT:ActiveSetup() ~= nil
  a.rule:SetEnabled(applied)
  a.rule.label:SetText(applied and "Smart invite" or "Smart invite (apply a setup)")
end

function UI:StatusText()
  local age = WIT.lastUpdate > 0 and ("updated " .. ago(WIT.now() - WIT.lastUpdate) .. " ago") or "press Refresh to search"
  local st = WIT:ActiveSetup()
  local setup = st and ("|cffaad372" .. st.name .. "|r") or "no setup applied"
  local spam = (WIT.spamHidden or 0) > 0 and (" · " .. WIT.spamHidden .. " spam hidden") or ""
  return ("%s · %d of %d%s · group %d/%d · %s"):format(setup, #WIT.view, #WIT.results, spam, WIT:GroupSize(), WIT.db.maxGroupSize, age)
end

---------------------------------------------------------------------------
-- Skin over Blizzard's Looking For Group window (LFGParentFrame > LFGBrowseFrame)
-- We never change Blizzard's data or code: we only hide its list and put ours on top,
-- so the dungeon picker, Refresh, tabs and the "List yourself" tab keep working.
---------------------------------------------------------------------------
local SKIN_COLS = { { "name", "Name", 96 }, { "class", "Class", 52 }, { "role", "Role", 100 }, { "level", "Lvl", 22 }, { "age", "Age", 30 } }
local SKIN_ROWS = 12

function UI:BuildSkin(browse)
  if self.skin then return end
  local db = WIT.db
  local S = {}
  self.skin = S
  S.browse = browse

  -- toggle in the top bar, like TSM's "default UI" switch
  -- shown in Blizzard's view, between its Send Message and Group Invite buttons
  S.toggle = button(browse, "Where is team", 110, 28)
  S.toggle:SetPoint("BOTTOM", browse, "BOTTOM", 0, 16)
  S.toggle:SetFrameLevel(browse:GetFrameLevel() + 30)
  S.toggle:SetScript("OnClick", function() db.skin = true UI:ApplySkin() end)

  -- our list, laid over Blizzard's list area
  local list = CreateFrame("Frame", "WhereIsTeamSkinList", browse, "BackdropTemplate")
  list:SetPoint("TOPLEFT", browse, "TOPLEFT", 6, -98)
  list:SetPoint("BOTTOMRIGHT", browse, "BOTTOMRIGHT", -6, 72)
  list:SetFrameLevel(browse:GetFrameLevel() + 20)
  backdrop(list, 0.92)
  list:EnableMouse(true)
  S.list = list
  S.L = self:BuildList(list, SKIN_COLS, SKIN_ROWS, 436, -4)
  S.empty = text(list, "GameFontDisable", "")
  S.empty:SetPoint("CENTER")

  -- our bottom bar, over Blizzard's Send Message / Group Invite buttons
  local bar = CreateFrame("Frame", nil, browse, "BackdropTemplate")
  bar:SetPoint("BOTTOMLEFT", browse, "BOTTOMLEFT", 6, 8)
  bar:SetPoint("BOTTOMRIGHT", browse, "BOTTOMRIGHT", -6, 8)
  bar:SetHeight(62)
  bar:SetFrameLevel(browse:GetFrameLevel() + 20)
  backdrop(bar, 0.95)
  bar:EnableMouse(true)
  S.bar = bar
  S.status = text(list, "GameFontDisableSmall", "")
  S.status:SetPoint("BOTTOMLEFT", 8, 6)
  S.status:SetPoint("BOTTOMRIGHT", -92, 6)
  -- Blizzard's list has an X on "Your Listing"; ours hides it, so offer the same here
  S.unlist = button(list, "Unlist me", 80, 18)
  S.unlist:SetPoint("BOTTOMRIGHT", -6, 4)
  S.unlist:SetScript("OnClick", function() WIT:Unlist() UI:Refresh() end)
  S.unlist:Hide()
  S.status:SetJustifyH("LEFT")
  S.status:SetWordWrap(false)
  S.A = self:BuildActionBar(bar, true)
  S.A.rule:SetPoint("BOTTOMLEFT", 6, 6)
  -- the bar is narrow here: mode button goes on the top row so it never covers Invite
  S.A.mode:ClearAllPoints()
  S.A.mode:SetPoint("TOPLEFT", 8, -4)
  S.A.mode:SetHeight(20)
  S.A.whisper:SetPoint("BOTTOMRIGHT", -8, 8)
  S.A.invite:SetPoint("RIGHT", S.A.whisper, "LEFT", -4, 0)
  S.filtersBtn = button(bar, "Filters <<", 76, 20)
  S.filtersBtn:SetPoint("TOPRIGHT", -8, -4)
  S.filtersBtn:SetScript("OnClick", function() db.drawerOpen = not db.drawerOpen UI:ApplySkin() end)
  S.windowBtn = button(bar, "Settings", 70, 20)
  S.windowBtn:SetPoint("RIGHT", S.filtersBtn, "LEFT", -4, 0)
  S.windowBtn:SetScript("OnClick", function() UI:Build() UI.frame:Show() UI:ShowPanel("templates") end)
  S.defaultBtn = button(bar, "Default view", 90, 20)
  S.defaultBtn:SetPoint("RIGHT", S.windowBtn, "LEFT", -4, 0)
  S.defaultBtn:SetScript("OnClick", function() db.skin = false UI:ApplySkin() end)

  -- filter drawer docked to the right edge of the LFG window
  local parent = _G.LFGParentFrame or browse
  local drawer = CreateFrame("Frame", "WhereIsTeamDrawer", browse, "BackdropTemplate")
  -- keep clear of Blizzard's side tabs (List yourself / Browse / Who) on the window's right edge
  local tabW = 0
  for _, k in ipairs({ "ListingTab", "BrowsingTab", "WhoListingTab" }) do
    local t = parent[k]
    if type(t) == "table" and t.GetWidth then tabW = math.max(tabW, t:GetWidth() or 0) end
  end
  if tabW < 40 then tabW = 48 end
  drawer:SetPoint("TOPLEFT", parent, "TOPRIGHT", tabW + 6, -24)
  drawer:SetWidth(200)
  backdrop(drawer, 0.95)
  local dt = text(drawer, "GameFontNormal", "Where is team")
  dt:SetPoint("TOPRIGHT", -10, -8)
  dt:SetTextColor(unpack(GOLD))
  local inner = CreateFrame("Frame", nil, drawer)
  inner:SetPoint("TOPLEFT", 0, -16)
  inner:SetPoint("BOTTOMRIGHT")
  S.F = self:BuildFilters(inner, 200)
  drawer:SetHeight(16 - S.F.bottom + 6)
  S.inner = inner
  S.drawer = drawer

  browse:HookScript("OnShow", function() UI:ApplySkin() end)
  self:ApplySkin()
end

function UI:ApplySkin()
  local S = self.skin
  if not S then return end
  local db = WIT.db
  local on = db.skin and true or false
  local b = S.browse
  -- hide or restore Blizzard's own list and its two buttons (we never touch their data)
  for _, k in ipairs({ "ScrollBox", "ScrollBar", "SendMessageButton", "GroupInviteButton", "NoResultsFound" }) do
    local f = b[k]
    if f and f.SetShown then
      if on then f:Hide() elseif k ~= "NoResultsFound" then f:Show() end
    end
  end
  S.list:SetShown(on)
  S.bar:SetShown(on)
  S.drawer:SetShown(on and db.drawerOpen)
  S.toggle:SetShown(not on)
  S.filtersBtn:SetText(db.drawerOpen and "Filters <<" or "Filters >>")
  self:RefreshSkin()
end

function UI:RefreshSkin()
  local S = self.skin
  if not (S and S.list:IsShown()) then return end
  self:FillList(S.L)
  self:RefreshActionBar(S.A, true)
  if S.drawer:IsShown() then
    self:RefreshFilters(S.F)
    S.drawer:SetHeight(16 + S.F.height + 6)
  end
  S.status:SetText(self:StatusText())
  S.unlist:SetShown(WIT:IsListed())
  if #WIT.view == 0 then
    S.empty:SetText(#WIT.results == 0 and "Pick a dungeon above and press Refresh." or "Nobody matches your filters.")
    S.empty:Show()
  else
    S.empty:Hide()
  end
end

---------------------------------------------------------------------------
-- Standalone window (/wit): Find, Templates & rules, Whispers
---------------------------------------------------------------------------
local WIN_COLS = { { "name", "Name", 100 }, { "class", "Class", 56 }, { "role", "Role", 96 }, { "level", "Lvl", 26 },
  { "zone", "Zone", 80 }, { "age", "Listed", 36 } }

function UI:Build()
  if self.frame then return end
  local f = CreateFrame("Frame", "WhereIsTeamFrame", UIParent, "BackdropTemplate")
  self.frame = f
  f:SetSize(780, 640)
  f:SetPoint("CENTER")
  f:SetFrameStrata("HIGH")
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetClampedToScreen(true)
  backdrop(f)
  f:Hide()
  table.insert(UISpecialFrames, "WhereIsTeamFrame")

  local title = text(f, "GameFontNormalLarge", "Where is team")
  title:SetPoint("TOPLEFT", 14, -12)
  title:SetTextColor(unpack(GOLD))
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)

  self.panels = {}
  local tabs = { { "find", "Setups & list" }, { "templates", "Settings" }, { "inbox", "Whispers" } }
  local prev
  for _, t in ipairs(tabs) do
    local b = button(f, t[2], t[1] == "templates" and 130 or 90, 22)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 150, -10) end
    b:SetScript("OnClick", function() UI:ShowPanel(t[1]) end)
    prev = b
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPLEFT", 0, -40)
    p:SetPoint("BOTTOMRIGHT", 0, 0)
    p:Hide()
    self.panels[t[1]] = p
    if t[1] == "inbox" then self.inboxTab = b end
  end
  self:BuildFind(self.panels.find)
  self:BuildTemplates(self.panels.templates)
  self:BuildInbox(self.panels.inbox)
  self:ShowPanel("find")
end

function UI:ShowPanel(name)
  for k, p in pairs(self.panels) do if k == name then p:Show() else p:Hide() end end
  self.current = name
  self:Refresh()
end

function UI:Toggle()
  self:Build()
  if self.frame:IsShown() then self.frame:Hide() else self.frame:Show() self:Refresh() end
end

function UI:BuildFind(p)
  local left = CreateFrame("Frame", nil, p, "BackdropTemplate")
  left:SetPoint("TOPLEFT", 10, 0)
  left:SetSize(190, 560)
  backdrop(left, 0.6)
  self.winF = self:BuildFilters(left, 190)

  local list = CreateFrame("Frame", nil, p, "BackdropTemplate")
  list:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
  list:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -10, 60)
  backdrop(list, 0.6)
  self.winL = self:BuildList(list, WIN_COLS, 20, 552, -6)
  self.count = text(list, "GameFontHighlightSmall", "")
  self.count:SetPoint("TOPRIGHT", -10, -8)

  local bar = CreateFrame("Frame", nil, p, "BackdropTemplate")
  bar:SetPoint("BOTTOMLEFT", 10, 10)
  bar:SetPoint("BOTTOMRIGHT", -10, 10)
  bar:SetHeight(42)
  backdrop(bar, 0.8)
  self.refreshBtn = button(bar, "Refresh", 80, 24)
  self.refreshBtn:SetPoint("LEFT", 10, 0)
  self.refreshBtn:SetScript("OnClick", function() WIT:Search() end)
  self.winA = self:BuildActionBar(bar, false)
  self.winA.rule:SetPoint("LEFT", self.refreshBtn, "RIGHT", 10, 0)
  self.winA.whisper:SetPoint("RIGHT", -10, 0)
  self.winA.invite:SetPoint("RIGHT", self.winA.whisper, "LEFT", -6, 0)
  self.status = text(p, "GameFontDisableSmall", "")
  self.status:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 4, 3)
end

function UI:RefreshFind()
  self:RefreshFilters(self.winF)
  self:FillList(self.winL)
  self:RefreshActionBar(self.winA, false)
  self.count:SetText(("Showing %d of %d"):format(#WIT.view, #WIT.results))
  self.status:SetText(self:StatusText() .. "  ·  Blizzard only allows a search on a click.")
end

---------------------------------------------------------------------------
-- Templates & rules panel
---------------------------------------------------------------------------
function UI:BuildTemplates(p)
  local db = WIT.db
  local h = text(p, "GameFontNormal", "Whisper templates")
  h:SetPoint("TOPLEFT", 16, -4)
  h:SetTextColor(unpack(GOLD))
  local hint = text(p, "GameFontDisableSmall", "Tokens: {name} {class} {level} {role} {dungeon} {myclass} {mylevel} {myrole} {open}")
  hint:SetPoint("LEFT", h, "RIGHT", 12, 0)

  self.tplRows = {}
  for i = 1, 4 do
    local y = -26 - (i - 1) * 30
    local radio = CreateFrame("CheckButton", nil, p, "UIRadioButtonTemplate")
    radio:SetPoint("TOPLEFT", 14, y - 3)
    radio:SetScript("OnClick", function() db.defaultTemplate = i UI:Refresh() end)
    local gradio = CreateFrame("CheckButton", nil, p, "UIRadioButtonTemplate")
    gradio:SetPoint("TOPLEFT", 40, y - 3)
    gradio:SetScript("OnClick", function() db.groupTemplate = i UI:Refresh() end)
    local name = editbox(p, 110, false)
    name:SetPoint("TOPLEFT", 66, y)
    name:SetMaxLetters(24)
    local body = editbox(p, 560, false)
    body:SetPoint("LEFT", name, "RIGHT", 12, 0)
    body:SetMaxLetters(255)
    local function save()
      db.templates[i] = db.templates[i] or { name = "", text = "" }
      db.templates[i].name = name:GetText() or ""
      db.templates[i].text = body:GetText() or ""
    end
    name:SetScript("OnTextChanged", function(_, user) if user then save() end end)
    body:SetScript("OnTextChanged", function(_, user) if user then save() end end)
    self.tplRows[i] = { radio = radio, gradio = gradio, name = name, body = body }
  end
  local dflt = text(p, "GameFontDisableSmall", "1st dot: sent to players (left-click Whisper).  2nd dot: sent to group leaders.  Right-click Whisper to pick any.")
  dflt:SetPoint("TOPLEFT", 16, -148)

  local h2 = text(p, "GameFontNormal", "Smart invite rule")
  h2:SetPoint("TOPLEFT", 16, -176)
  h2:SetTextColor(unpack(GOLD))
  local ruleHint = text(p, "GameFontHighlightSmall", "Matches are the solo players your filters show right now (role, ranged/melee, class, level).")
  ruleHint:SetPoint("TOPLEFT", 16, -196)
  self.kwCheck = check(p, "Auto-invite a match who whispers the keyword:", function(v) db.rule.keywordInvite = v end)
  self.kwCheck:SetPoint("TOPLEFT", 12, -216)
  self.kwBox = editbox(p, 80, false)
  self.kwBox:SetPoint("LEFT", self.kwCheck.label, "RIGHT", 10, 0)
  self.kwBox:SetScript("OnTextChanged", function(s, user) if user then db.rule.keyword = s:GetText() or "" end end)
  self.fullCheck = check(p, "Stop inviting when the group is full", function(v) db.rule.stopWhenFull = v end)
  self.fullCheck:SetPoint("TOPLEFT", 12, -240)
  local modes = text(p, "GameFontHighlightSmall",
    "Modes:\n" ..
    "  Pop-up on match: a window appears for each new match after a Refresh, with Invite / Whisper / Skip.\n" ..
    "  Invite on click: \"Invite\" invites everyone who matches, up to your open slots.\n" ..
    "  Whisper first: \"Whisper\" sends your default template; anyone who replies is invited.")
  modes:SetPoint("TOPLEFT", 16, -270)
  modes:SetJustifyH("LEFT")

  local h3 = text(p, "GameFontNormal", "Looking For Group window")
  h3:SetPoint("TOPLEFT", 16, -340)
  h3:SetTextColor(unpack(GOLD))
  self.skinCheck = check(p, "Show Where is team inside the Looking For Group window", function(v) db.skin = v UI:ApplySkin() end)
  self.skinCheck:SetPoint("TOPLEFT", 12, -358)
  self.acceptCheck = check(p, "Auto-accept invites from leaders I whispered", function(v) db.autoAcceptWhispered = v end)
  self.acceptCheck:SetPoint("TOPLEFT", 12, -382)
  self.mmCheck = check(p, "Show minimap button", function(v)
    db.minimap.hide = not v
    if UI.minimapBtn then UI.minimapBtn:SetShown(v) end
  end)
  self.mmCheck:SetPoint("TOPLEFT", 12, -406)
  local more = text(p, "GameFontDisableSmall", "Setups (roles, classes, levels) are edited in the drawer next to the Looking For Group window, or in the \"Setups & list\" tab.")
  more:SetPoint("TOPLEFT", 16, -436)

  local h4 = text(p, "GameFontNormal", "Spam filter")
  h4:SetPoint("TOPLEFT", 16, -466)
  h4:SetTextColor(unpack(GOLD))
  self.spamCheck = check(p, "Hide listings with these words:", function(v) db.spam.enabled = v WIT:Rebuild() end)
  self.spamCheck:SetPoint("TOPLEFT", 12, -484)
  self.spamBox = editbox(p, 520, false)
  self.spamBox:SetMaxLetters(400)
  self.spamBox:SetPoint("LEFT", self.spamCheck.label, "RIGHT", 10, 0)
  self.spamBox:SetScript("OnTextChanged", function(s, user) if user then db.spam.words = s:GetText() or "" WIT:Rebuild() end end)
  self.copyCheck = check(p, "Hide notes copy-pasted by 3 or more different players", function(v) db.spam.copyPaste = v WIT:Rebuild() end)
  self.copyCheck:SetPoint("TOPLEFT", 12, -508)
  local spamHint = text(p, "GameFontDisableSmall", "Separate words with commas. A word matches whole words only; anything with a dot (like .com) matches anywhere.")
  spamHint:SetPoint("TOPLEFT", 16, -534)

end

function UI:RefreshTemplates()
  local db = WIT.db
  for i, row in ipairs(self.tplRows) do
    local t = db.templates[i] or { name = "", text = "" }
    if not row.name:HasFocus() then row.name:SetText(t.name or "") end
    if not row.body:HasFocus() then row.body:SetText(t.text or "") row.body:SetCursorPosition(0) end
    row.radio:SetChecked(db.defaultTemplate == i)
    row.gradio:SetChecked(db.groupTemplate == i)
  end
  self.kwCheck:SetChecked(db.rule.keywordInvite)
  if not self.kwBox:HasFocus() then self.kwBox:SetText(db.rule.keyword or "") end
  self.fullCheck:SetChecked(db.rule.stopWhenFull)
  self.acceptCheck:SetChecked(db.autoAcceptWhispered)
  self.skinCheck:SetChecked(db.skin)
  self.mmCheck:SetChecked(not db.minimap.hide)
  self.spamCheck:SetChecked(db.spam.enabled)
  self.copyCheck:SetChecked(db.spam.copyPaste)
  if not self.spamBox:HasFocus() then self.spamBox:SetText(db.spam.words or "") self.spamBox:SetCursorPosition(0) end

end

---------------------------------------------------------------------------
-- Whispers inbox
---------------------------------------------------------------------------
function UI:BuildInbox(p)
  local h = text(p, "GameFontNormal", "Incoming whispers")
  h:SetPoint("TOPLEFT", 16, -4)
  h:SetTextColor(unpack(GOLD))
  self.inboxRows = {}
  for i = 1, 14 do
    local r = CreateFrame("Frame", nil, p)
    r:SetSize(750, 26)
    r:SetPoint("TOPLEFT", 14, -24 - (i - 1) * 27)
    r.from = text(r, "GameFontNormalSmall", "")
    r.from:SetPoint("LEFT", 0, 0)
    r.from:SetWidth(170)
    r.from:SetJustifyH("LEFT")
    r.msg = text(r, "GameFontHighlightSmall", "")
    r.msg:SetPoint("LEFT", 175, 0)
    r.msg:SetWidth(380)
    r.msg:SetJustifyH("LEFT")
    r.msg:SetWordWrap(false)
    r.invite = button(r, "Invite", 60, 20)
    r.invite:SetPoint("RIGHT", 0, 0)
    r.invite:SetScript("OnClick", function() if r.item then WIT:Invite(r.item.from) UI:Refresh() end end)
    r.reply = button(r, "Reply", 60, 20)
    r.reply:SetPoint("RIGHT", r.invite, "LEFT", -4, 0)
    r.reply:SetScript("OnClick", function()
      if not r.item then return end
      local e = r.item.entry or { leaderName = r.item.from, leader = { roles = {} }, activity = "" }
      WIT:WhisperEntry(e)
    end)
    r.block = button(r, "Block", 60, 20)
    r.block:SetPoint("RIGHT", r.reply, "LEFT", -4, 0)
    r.block:SetScript("OnClick", function()
      if r.item then WIT.db.blocklist[WIT.Key(r.item.from)] = true WIT:Print(r.item.from .. " hidden from lists.") WIT:Rebuild() end
    end)
    self.inboxRows[i] = r
  end
  self.inboxEmpty = text(p, "GameFontDisableSmall", "No whispers yet this session.")
  self.inboxEmpty:SetPoint("TOPLEFT", 16, -30)
end

function UI:RefreshInbox()
  local inbox = WIT.inbox
  self.inboxEmpty:SetShown(#inbox == 0)
  for i, r in ipairs(self.inboxRows) do
    local item = inbox[i]
    r.item = item
    if item then
      local e = item.entry
      local who = WIT.ShortName(item.from)
      if e and e.leader then who = ("%s %s %s"):format(who, e.leader.level or "", e.leader.className or "") end
      r.from:SetText(who)
      if e and e.leader then r.from:SetTextColor(classColor(e.leader.classFile)) else r.from:SetTextColor(unpack(GOLD)) end
      r.msg:SetText(item.msg)
      local invited = WIT.invited[WIT.Key(item.from)]
      r.invite:SetText(invited and "Sent" or "Invite")
      r.invite:SetEnabled(not invited)
      r:Show()
    else
      r:Hide()
    end
  end
  if self.inboxTab then
    local n = #inbox
    self.inboxTab:SetText(n > 0 and ("Whispers (" .. n .. ")") or "Whispers")
  end
end

function UI:RefreshWindow()
  if not (self.frame and self.frame:IsShown()) then return end
  if self.current == "find" then self:RefreshFind()
  elseif self.current == "templates" then self:RefreshTemplates()
  elseif self.current == "inbox" then self:RefreshInbox() end
end

function UI:Refresh()
  WIT:Guard("in-window view", self.RefreshSkin, self)
  WIT:Guard("window", self.RefreshWindow, self)
end

-- if the in-window view breaks, give Blizzard's own list back
function UI:RestoreBlizzard()
  local S = self.skin
  if not S then return end
  pcall(function()
    for _, k in ipairs({ "ScrollBox", "ScrollBar", "SendMessageButton", "GroupInviteButton" }) do
      local f = S.browse[k]
      if f and f.Show then f:Show() end
    end
    S.list:Hide() S.bar:Hide() S.drawer:Hide() S.toggle:Hide()
  end)
end

---------------------------------------------------------------------------
-- Match pop-up
---------------------------------------------------------------------------
UI.alertQueue = {}
function UI:BuildAlert()
  local a = CreateFrame("Frame", "WhereIsTeamAlert", UIParent, "BackdropTemplate")
  a:SetSize(320, 96)
  a:SetPoint("TOP", 0, -140)
  a:SetFrameStrata("DIALOG")
  backdrop(a)
  a:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
  a:Hide()
  a.title = text(a, "GameFontNormal", "Where is team: match found")
  a.title:SetPoint("TOP", 0, -10)
  a.title:SetTextColor(unpack(GOLD))
  a.line = text(a, "GameFontHighlight", "")
  a.line:SetPoint("TOP", 0, -32)
  local inv = button(a, "Invite", 90, 24)
  inv:SetPoint("BOTTOMLEFT", 12, 10)
  local wh = button(a, "Whisper", 90, 24)
  wh:SetPoint("BOTTOM", 0, 10)
  local skip = button(a, "Skip", 90, 24)
  skip:SetPoint("BOTTOMRIGHT", -12, 10)
  inv:SetScript("OnClick", function() if a.entry then WIT:Invite(a.entry.leaderName) end UI:NextAlert() end)
  wh:SetScript("OnClick", function() if a.entry then WIT:WhisperEntry(a.entry) end UI:NextAlert() end)
  skip:SetScript("OnClick", function() UI:NextAlert() end)
  self.alert = a
end

function UI:NextAlert()
  local a = self.alert
  local e = table.remove(self.alertQueue, 1)
  if not e or WIT:OpenSlots() == 0 then
    wipe(self.alertQueue)
    a.entry = nil
    a:Hide()
    return
  end
  a.entry = e
  local p = e.leader
  a.line:SetText(("%s  ·  %d %s  ·  %s"):format(WIT.ShortName(e.leaderName), p.level or 0, p.className or "", WIT.RoleText(p)))
  a.line:SetTextColor(classColor(p.classFile))
  a:Show()
  if PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then PlaySound(SOUNDKIT.READY_CHECK) end
  if FlashClientIcon then FlashClientIcon() end
end

---------------------------------------------------------------------------
-- Minimap button: left-click settings, right-click toggles the in-window view, drag to move
---------------------------------------------------------------------------
function UI:UpdateMinimapPosition()
  local b = self.minimapBtn
  if not b then return end
  local angle = math.rad(WIT.db.minimap.angle or 215)
  local r = (Minimap:GetWidth() / 2) + 5
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

function UI:BuildMinimapButton()
  if self.minimapBtn or not Minimap then return end
  local b = CreateFrame("Button", "WhereIsTeamMinimapButton", Minimap)
  self.minimapBtn = b
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local icon = b:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER", 0, 1)
  icon:SetTexture("Interface\\Icons\\INV_Misc_GroupLooking")
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  b:SetScript("OnClick", function(_, mouse)
    if mouse == "RightButton" then
      WIT.db.skin = not WIT.db.skin
      UI:ApplySkin()
      WIT:Print("Inside the Looking For Group window: " .. (WIT.db.skin and "on" or "off"))
    else
      UI:Build()
      if UI.frame:IsShown() and UI.current == "templates" then UI.frame:Hide()
      else UI.frame:Show() UI:ShowPanel("templates") end
    end
  end)
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      cx, cy = cx / scale, cy / scale
      WIT.db.minimap.angle = math.deg(math.atan2(cy - my, cx - mx))
      UI:UpdateMinimapPosition()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Where is team", unpack(GOLD))
    GameTooltip:AddLine("Left-click: settings", 1, 1, 1)
    GameTooltip:AddLine("Right-click: show/hide inside the LFG window", 1, 1, 1)
    GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  self:UpdateMinimapPosition()
  b:SetShown(not WIT.db.minimap.hide)
end

---------------------------------------------------------------------------
-- Wiring
---------------------------------------------------------------------------
WIT:On("VIEW_CHANGED", function() UI:Refresh() end)
WIT:On("STATE_CHANGED", function() UI:Refresh() end)
WIT:On("INBOX_CHANGED", function() UI:Refresh() end)
WIT:On("ALERT", function(e)
  WIT:Guard("pop-up", function()
    if not UI.alert then UI:BuildAlert() end
    table.insert(UI.alertQueue, e)
    if not UI.alert:IsShown() then UI:NextAlert() end
  end)
end)
WIT:On("PART_DISABLED", function(part)
  if part == "in-window view" then UI:RestoreBlizzard() end
end)

-- Blizzard's LFG window is load-on-demand (Blizzard_GroupFinder_VanillaStyle): skin it when it appears
local function trySkin()
  if UI.skin then return true end
  local browse = _G.LFGBrowseFrame
  if browse and browse.HookScript then
    local ok = WIT:Guard("in-window view", UI.BuildSkin, UI, browse)
    if not ok then UI:RestoreBlizzard() end
    return true
  end
end

WIT:On("LOGIN", function()
  WIT:Guard("minimap button", UI.BuildMinimapButton, UI)
  if not trySkin() then
    local loader = CreateFrame("Frame")
    loader:RegisterEvent("ADDON_LOADED")
    loader:SetScript("OnEvent", function(self) if trySkin() then self:UnregisterAllEvents() end end)
  end
  if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(5, function() UI:Refresh() end) -- keeps "updated Xs ago" fresh
  end
  WIT:Print("loaded. Open the Looking For Group window, or type /wit.")
end)

SLASH_WHEREISTEAM1 = "/wit"
SLASH_WHEREISTEAM2 = "/whereisteam"
SlashCmdList.WHEREISTEAM = function(msg)
  msg = (msg or ""):lower()
  if msg == "reset" then
    WhereIsTeamDB = nil
    WIT:InitDB()
    WIT:Print("Settings reset. Type /reload.")
  elseif msg == "skin" then
    WIT.db.skin = not WIT.db.skin
    UI:ApplySkin()
    WIT:Print("Inside the LFG window: " .. (WIT.db.skin and "on" or "off"))
  elseif msg == "debug" then
    WIT:Print(("v%s · results %d, view %d, spam hidden %d, open slots %d, pending invites %d, search hooked: %s, skinned: %s"):format(
      WIT.version, #WIT.results, #WIT.view, WIT.spamHidden or 0, WIT:OpenSlots(), WIT:PendingCount(),
      WIT.lastSearchArgs and "yes" or "no", UI.skin and "yes" or "no"))
    for part, err in pairs(WIT.errors) do WIT:Print("|cffff6060" .. part .. " is off:|r " .. err) end
  else
    UI:Toggle()
  end
end

-- entry in the minimap addon menu (the addon compartment)
function WhereIsTeam_OnAddonCompartmentClick(_, button)
  if button == "RightButton" then
    WIT.db.skin = not WIT.db.skin
    UI:ApplySkin()
  else
    UI:Build()
    UI.frame:Show()
    UI:ShowPanel("templates")
  end
end
function WhereIsTeam_OnAddonCompartmentEnter(_, frame)
  GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
  GameTooltip:AddLine("Where is team", unpack(GOLD))
  GameTooltip:AddLine("Left-click: settings", 1, 1, 1)
  GameTooltip:AddLine("Right-click: show/hide inside the LFG window", 1, 1, 1)
  GameTooltip:Show()
end
function WhereIsTeam_OnAddonCompartmentLeave() GameTooltip:Hide() end
