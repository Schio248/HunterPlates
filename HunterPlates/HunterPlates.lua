-- HunterPlates 1.13.0 for WoW: Forever (Interface 16001). No libraries.
-- Settings are saved account-wide in HunterPlatesDB (/hplates options).
--
-- Enemy nameplates:
--  * Damage: the lost part of the bar flashes white, turns silver, gets a shine,
--    waits 0.35 s and drains down over 0.45 s with sparks at its edge.
--    Hits of 15% max health or more shake the bar.
--  * Death: the bar flashes white, bursts into silver shards and fades out.
--  * Range (hunters): Melee / Dead zone / Auto Shot range / Out of range, from
--    spell range checks, as the bar's border color and/or a label under the
--    bar (setting). Beyond Auto Shot range (35 yd) the plate fades to 70%.
--  * Settings (/hplates options, or the game's Options -> AddOns): plate size,
--    name size and level size (your target, other mobs), cast bar length, width and text, where the range shows, border thickness, range label size, opacity out of range, bar text,
--    number format, damage effect (full, simple, off), death effect,
--    neutral/tapped colors, class colors for enemy players, aggro (red side lines or a "!" while the mob targets you),
--    Blizzard's cast bar with its spell icon, minimap button.
--  * Debuffs: Blizzard's own debuff icons (the game draws them and their
--    timers) stay visible, drawn above HunterPlates' plate; setting. Addons
--    can't read debuffs in combat on Forever (build 71139: "Auras cannot be
--    accessed when secret while tainted"), so HunterPlates has no icons of
--    its own and can't filter Blizzard's.
--  * Raid marks: Blizzard's own raid target icon, left of the bar (1.12.1).
--  * Chat: only Lua errors. Everything else is in /hplates probe.
--  * HP number on the left of the bar, percentage on the right.
--
-- Forever has retail's "secret values": in combat the client may hide health
-- and other values from addons. Every value is checked with issecretvalue
-- before any arithmetic or comparison; hidden values go only to API calls that
-- accept them (StatusBar:SetValue, FontString:SetText, ...), each in a pcall.
--
-- /hplates             commands
-- /hplates test        preview plate in the middle of the screen
-- /hplates probe       print what this client allows (run in and out of combat)
-- /hplates options     settings window

local ADDON_NAME = (...) or "HunterPlates"
local PREFIX = "|cffc9ced6HunterPlates|r: "

------------------------------------------------------------------ settings
local BAR_W, BAR_H, NAME_H = 150, 16, 14
local FONT = "Fonts\\FRIZQT__.TTF"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local FADE_TIME = 0.3          -- seconds for the fade
local HOLD = 0.35              -- the silver part waits this long ...
local DRAIN = 0.45             -- ... then drains down over this long
local SHAKE_FRACTION = 0.15    -- hits of this share of max health shake the bar
local SPARK_EVERY = 0.03       -- seconds between sparks while draining
local SPARKS, SHARDS = 12, 18
local RANGE_TICK = 0.1         -- seconds between range checks
local PILL_H, PILL_FONT = 18, 13  -- range label height and text size at 100%

-- Spell IDs (classic ranks 1); names are looked up in the client's language.
-- Each spell is checked by its highest known rank ID and by name. Measured in
-- game (build 70938, probe of 1.1.2): every check of these spells is right, on
-- the action button, against "target" and against nameplate units. Raptor
-- Strike is not used: its range check says "in range" at every distance.
-- Nothing tests or drops checks any more: those tests caused every range bug
-- up to 1.1.3 (Auto Shot's dead zone reaches past the 10 yd interact check).
local MELEE_SPELLS = {
  { name = "Wing Clip", ids = { 2974, 14267, 14268 } },
  { name = "Mongoose Bite", ids = { 1495, 14269, 14270, 14271 } },
}
local SHOOT_SPELLS = {
  { name = "Auto Shot", ids = { 75 } },
  { name = "Arcane Shot", ids = { 3044, 14281, 14282, 14283, 14284, 14285, 14286, 14287 } },
  { name = "Serpent Sting", ids = { 1978, 13549, 13550, 13551, 13552, 13553, 13554, 13555, 25295 } },
  { name = "Concussive Shot", ids = { 5116 } },
}
local GRACE = 0.15      -- seconds a removed plate waits for a late death flag

local BANDS = {
  melee  = { label = "Melee",           r = 0.22, g = 0.54, b = 0.87 },
  dead   = { label = "Dead zone",       r = 0.89, g = 0.29, b = 0.29 },
  shoot  = { label = "Auto Shot range", r = 0.59, g = 0.77, b = 0.35 },
  out    = { label = "Out of range",    r = 0.71, g = 0.70, b = 0.66 },
  noshot = { label = "Can't shoot",     r = 0.71, g = 0.70, b = 0.66 },
  close  = { label = "Too close",       r = 0.89, g = 0.29, b = 0.29 },
  within = { label = "Within 28 yd",    r = 0.59, g = 0.77, b = 0.35 },
  far    = { label = "Beyond 28 yd",    r = 0.71, g = 0.70, b = 0.66 },
}

------------------------------------------------------------------ helpers
local floor, ceil, mmin, mmax, random = math.floor, math.ceil, math.min, math.max, math.random
local isSecret = issecretvalue or function() return false end

local function api(path)
  local t = _G
  for part in path:gmatch("[^%.]+") do
    if type(t) ~= "table" then return nil end
    t = t[part]
  end
  return t
end

local function say(msg)
  local cf = DEFAULT_CHAT_FRAME
  if cf and cf.AddMessage then cf:AddMessage(PREFIX .. msg) else print(PREFIX .. msg) end
end

local function now() return GetTime() end

local reportError       -- set in the state section

-- C_Timer.After, or run at once if the client has no timers (no animation
-- timing then). An error in fn is reported, not thrown.
local function after(sec, fn)
  local function run()
    local ok, err = pcall(fn)
    if not ok and reportError then reportError("timer", err) end
  end
  local f = C_Timer and C_Timer.After
  if f then f(sec, run) else run() end
end

-- First result of fn(...) if it is a plain value; nil, true if it is secret;
-- nil if fn is missing or raised an error.
local function plain(fn, ...)
  if not fn then return nil end
  local ok, v = pcall(fn, ...)
  if not ok then return nil end
  if isSecret(v) then return nil, true end
  return v
end

local function commas(n)
  local s = tostring(floor(n + 0.5))
  local k
  repeat s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2") until k == 0
  return s
end

local function gradient(t, orient, r1, g1, b1, a1, r2, g2, b2, a2)
  if not t.SetGradient then return end
  if CreateColor and pcall(t.SetGradient, t, orient, CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2)) then return end
  if t.SetGradientAlpha and pcall(t.SetGradientAlpha, t, orient, r1, g1, b1, a1, r2, g2, b2, a2) then return end
  pcall(t.SetGradient, t, orient, r1, g1, b1, r2, g2, b2)
end

local function solid(parent, layer, sub, r, g, b, a)
  local t = parent:CreateTexture(nil, layer, nil, sub)
  t:SetTexture(WHITE)
  t:SetVertexColor(r, g, b, a or 1)
  return t
end

local function font(parent, size)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  if GameFontHighlightSmall then fs:SetFontObject(GameFontHighlightSmall) end
  pcall(fs.SetFont, fs, FONT, size, "OUTLINE")
  fs:SetTextColor(1, 1, 1)
  return fs
end

local function group(region, onFinished)
  local g = region:CreateAnimationGroup()
  if onFinished then
    g:SetScript("OnFinished", function(...)
      local ok, err = pcall(onFinished, ...)
      if not ok and reportError then reportError("animation end", err) end
    end)
  end
  return g
end

local function anim(g, kind, dur, order, smoothing)
  local a = g:CreateAnimation(kind)
  a:SetDuration(dur)
  if order then a:SetOrder(order) end
  if smoothing then a:SetSmoothing(smoothing) end
  return a
end

local function addAlpha(g, from, to, dur, order, smoothing)
  local a = anim(g, "Alpha", dur, order, smoothing)
  a:SetFromAlpha(from)
  a:SetToAlpha(to)
  return a
end

local function addMove(g, dx, dy, dur, order, smoothing)
  local a = anim(g, "Translation", dur, order, smoothing)
  a:SetOffset(dx, dy)
  return a
end

local function addTurn(g, dur, order)
  local a = anim(g, "Rotation", dur, order)
  a:SetDegrees(0)
  if a.SetOrigin then pcall(a.SetOrigin, a, "CENTER", 0, 0) end
  return a
end

local function addScale(g, to, dur, order)
  local a = anim(g, "Scale", dur, order)
  if a.SetScaleFrom then
    pcall(a.SetScaleFrom, a, 1, 1)
    pcall(a.SetScaleTo, a, to, to)
  elseif a.SetScale then
    pcall(a.SetScale, a, to, to)
  end
  return a
end

------------------------------------------------------------------ state
local active = {}     -- nameplate unit token -> our plate
local blizz = {}      -- unit token -> Blizzard regions we made invisible
local ticking = {}    -- plates that need the per-frame update
-- Settings, saved account-wide in HunterPlatesDB. To add a setting, add a row
-- here; the options window builds a slider per number row, a checkbox per
-- toggle row and a button that steps through the choices per choices row.
local OPTIONS = {
  { key = "sizeTarget", label = "Plate size: your target", min = 0.5, max = 2.0, step = 0.05, default = 1.0, percent = true },
  { key = "size", label = "Plate size: other mobs", min = 0.5, max = 2.0, step = 0.05, default = 1.0, percent = true },
  { key = "nameSizeTarget", label = "Name size: your target", min = 8, max = 16, step = 1, default = 10, unit = "pt" },
  { key = "nameSize", label = "Name size: other mobs", min = 8, max = 16, step = 1, default = 10, unit = "pt" },
  { key = "levelSizeTarget", label = "Level size: your target", min = 8, max = 16, step = 1, default = 10, unit = "pt" },
  { key = "levelSize", label = "Level size: other mobs", min = 8, max = 16, step = 1, default = 10, unit = "pt" },
  { key = "castBar", label = "Cast bar under the plate (Blizzard's)", toggle = true, default = true },
  { key = "castBarLength", label = "Cast bar length", min = 0.5, max = 2.0, step = 0.05, default = 1.0, percent = true },
  { key = "castBarWidth", label = "Cast bar width (thickness)", min = 0.5, max = 2.0, step = 0.05, default = 1.0, percent = true },
  { key = "castBarText", label = "Cast bar text size", min = 0.5, max = 2.0, step = 0.05, default = 1.0, percent = true },
  -- second column of the options window from here (col = 2)
  { key = "debuffs", label = "Debuffs above the plate (Blizzard's icons)", toggle = true, default = true, col = 2 },
  { key = "aggroStyle", label = "Aggro (the mob targets you)", default = "lines",
    choices = { { "lines", "Side lines" }, { "box", "\"!\" box" }, { "off", "Off" } } },
  { key = "rangeShow", label = "Range shows on", default = "border",
    choices = { { "border", "Border" }, { "label", "Label" }, { "both", "Border and label" } } },
  { key = "rangeTargetOnly", label = "Range only on my target", toggle = true, default = false },
  { key = "borderSize", label = "Border thickness", min = 1, max = 6, step = 1, default = 2, unit = "px" },
  { key = "labelSize", label = "Range label size", min = 0.5, max = 2.0, step = 0.05, default = 1.0, percent = true },
  { key = "fade", label = "Opacity out of range", min = 0.2, max = 1.0, step = 0.05, default = 0.7, percent = true },
  { key = "hpText", label = "Bar text", default = "both",
    choices = { { "both", "Number and %" }, { "number", "Number" }, { "percent", "%" }, { "none", "None" } } },
  { key = "numFormat", label = "Number format", default = "full", choices = { { "full", "12,345" }, { "short", "12.3k" } } },
  { key = "damageStyle", label = "Damage effect", default = "full",
    choices = { { "full", "Full" }, { "simple", "Simple (no sparks)" }, { "off", "Off" } } },
  { key = "deathFx", label = "Death effect", toggle = true, default = true },
  { key = "reactionColors", label = "Neutral yellow, tapped gray (off: all red)", toggle = true, default = false },
  { key = "classColors", label = "Class colors for enemy players", toggle = true, default = true },
  { key = "minimapButton", label = "Minimap button", toggle = true, default = true },
}
local opts = {}
for _, o in ipairs(OPTIONS) do opts[o.key] = o.default end

-- Read HunterPlatesDB; missing or broken values fall back to the defaults.
local function loadOptions()
  local db = HunterPlatesDB
  if type(db) ~= "table" then
    db = {}
    HunterPlatesDB = db
  end
  if db.damageStyle == nil and db.damageFx == false then db.damageStyle = "off" end   -- 1.2.0-1.5.3 checkbox
  db.damageFx = nil
  if db.aggroStyle == nil and db.aggro == false then db.aggroStyle = "off" end   -- 1.7.0-1.8.0 checkbox
  db.aggro = nil
  -- up to 1.9.1: one plate size for all plates, and the level text had the name's size
  if db.sizeTarget == nil and type(db.size) == "number" then db.sizeTarget = db.size end
  if db.levelSize == nil and type(db.nameSize) == "number" then db.levelSize = db.nameSize end
  -- 1.10.0-1.12.1: one cast bar size; it becomes length, width and text alike (the same look)
  if type(db.castBarSize) == "number" then
    for _, k in ipairs({ "castBarLength", "castBarWidth", "castBarText" }) do
      if db[k] == nil then db[k] = db.castBarSize end
    end
  end
  db.castBarSize = nil
  for _, o in ipairs(OPTIONS) do
    local v = db[o.key]
    if o.toggle then
      if type(v) ~= "boolean" then v = o.default end
    elseif o.choices then
      local known = false
      for _, c in ipairs(o.choices) do if v == c[1] then known = true end end
      if not known then v = o.default end
    else
      if type(v) ~= "number" or v ~= v then v = o.default end
      v = mmin(o.max, mmax(o.min, v))
    end
    opts[o.key], db[o.key] = v, v
  end
end

local function setOption(key, v)
  opts[key] = v
  if type(HunterPlatesDB) ~= "table" then HunterPlatesDB = {} end
  HunterPlatesDB[key] = v
end

local registerGameMenu, gameMenu  -- set in the options section
local applyMinimapButton, mmAngle, mmButton   -- set in the minimap button section
local pool, copyPool = {}, {}   -- live plate frames / death copies
local copyOn = {}               -- Blizzard base plate -> death copy pinned to it
local copiesOut, errorsSeen = 0, 0
local enabled = true
local isHunter = false
local RANGE = nil     -- C_Spell.IsSpellInRange or IsSpellInRange
local INTERP = nil    -- Enum.StatusBarInterpolation.ExponentialEaseOut, if the client has it
local ACTION_RANGE = nil  -- C_ActionBar.IsActionInRange or IsActionInRange: what the action buttons use
local release         -- forward declaration

local debugOn = false
local diagLog = {}    -- last 80 notes for /hplates probe

local function wake(p) ticking[p] = true end

local function diag(msg)
  diagLog[#diagLog + 1] = ("%.1f  %s"):format(now(), msg)
  if #diagLog > 80 then table.remove(diagLog, 1) end
end

-- Lua errors: noted for the probe; the first 3 per session also go to chat.
local errorsLeft = 3
reportError = function(where, err)
  local msg = tostring(err)
  errorsSeen = errorsSeen + 1
  diag("Lua error in " .. where .. ": " .. msg)
  if errorsLeft > 0 then
    errorsLeft = errorsLeft - 1
    say("Lua error in " .. where .. " (please send a screenshot): " .. msg)
  end
end

-- Notes on kills and removed plates: /hplates probe lists them. Up to 1.2.0
-- the first 3 per session also went to chat; since 1.3.0 only Lua errors do.
local function report(msg) diag(msg) end

local function isPlateUnit(unit)
  return type(unit) == "string" and not isSecret(unit) and unit:match("^nameplate%d+$") ~= nil
end

local function isDead(unit)
  local d = plain(UnitIsDead, unit)
  return d and true or false
end

local function attackable(unit)
  return plain(UnitCanAttack, "player", unit) and true or false
end

local function inCombat()
  if InCombatLockdown and InCombatLockdown() then return true end
  return plain(UnitAffectingCombat, "player") and true or false
end

------------------------------------------------------------------ Blizzard plate parts
-- HunterPlates hides everything Blizzard draws on an enemy plate: its whole
-- UnitFrame (or, without one, every part of the plate except ours), plus any
-- part inside that ignores its parent's alpha. Hidden means alpha 0 only:
-- Show/Hide on Blizzard's frames would run Blizzard's own scripts from addon
-- code, which can break Blizzard's plates (1.0.4 did that). The alpha is put
-- back to 0 by hooks whenever Blizzard sets it, and checked every frame.
local hiddenSet, hooked, origAlpha, hookBusy = {}, {}, {}, false

local function enforce(r)
  if not hiddenSet[r] or hookBusy then return end
  local ok, a = pcall(r.GetAlpha, r)
  if ok and not isSecret(a) and a == 0 then return end
  hookBusy = true
  pcall(r.SetAlpha, r, 0)
  hookBusy = false
end

local function hideRegion(r, list)
  if type(r) ~= "table" or not r.SetAlpha or hiddenSet[r] then return end
  local ok, a = pcall(r.GetAlpha, r)
  origAlpha[r] = ok and a or 1
  hiddenSet[r] = true
  list[#list + 1] = r
  if not hooked[r] and hooksecurefunc then
    hooked[r] = true
    for _, m in ipairs({ "SetAlpha", "SetAlphaFromBoolean" }) do
      if r[m] then pcall(hooksecurefunc, r, m, enforce) end
    end
  end
  enforce(r)
end

-- Parts below f that ignore their parent's alpha (alpha 0 on f does not reach them).
-- keep: a set of frames (Blizzard's debuff frame, cast bar) left alone with
-- everything in them.
local function hideAlphaIgnorers(f, list, depth, keep)
  if depth > 6 then return end
  local ok, kids = pcall(function() return { f:GetChildren() } end)
  if ok then
    for _, k in ipairs(kids) do
      if not (keep and keep[k]) then
        local okI, ign = pcall(k.IsIgnoringParentAlpha, k)
        if okI and not isSecret(ign) and ign then hideRegion(k, list) end
        hideAlphaIgnorers(k, list, depth + 1, keep)
      end
    end
  end
  ok, kids = pcall(function() return { f:GetRegions() } end)
  if ok then
    for _, k in ipairs(kids) do
      local okI, ign = pcall(k.IsIgnoringParentAlpha, k)
      if okI and not isSecret(ign) and ign then hideRegion(k, list) end
    end
  end
end

-- Every child frame and region of the plate except ours.
local function hideParts(plate, ours, list)
  local ok, kids = pcall(function() return { plate:GetChildren() } end)
  if ok then
    for _, k in ipairs(kids) do
      if k ~= ours and not hiddenSet[k] then
        hideRegion(k, list)
        hideAlphaIgnorers(k, list, 1)
      end
    end
  end
  ok, kids = pcall(function() return { plate:GetRegions() } end)
  if ok then for _, k in ipairs(kids) do hideRegion(k, list) end end
end

-- Blizzard parts kept visible above HunterPlates' plate: its debuff icons
-- (AurasFrame, debuffs setting) and its cast bar with the spell icon
-- (CastBarsContainer, castBar setting). Each ignores its parent's
-- transparency, so it stays visible while the rest of Blizzard's plate is
-- invisible, and the game draws it itself, hidden values included. Each gets
-- its own settings back when the plate goes or its setting is turned off.
-- The raid target icon (RaidTargetFrame) is kept always, like the game does
-- (no setting); it is moved next to HunterPlates' bar (1.12.1).
local KEEP = { { field = "AurasFrame", opt = "debuffs" }, { field = "CastBarsContainer", opt = "castBar" },
  { field = "RaidTargetFrame" } }
local kept = {}   -- unit -> field -> { frame, field, orig (its own IgnoreParentAlpha), level, strata, scale, ... }
local KEEP_SCALE = { CastBarsContainer = true }   -- kept part sized by the cast bar settings (1.10.0, 1.13.0)
local keptOf = setmetatable({}, { __mode = "k" })   -- kept frame -> its entry now
local watchedBars = setmetatable({}, { __mode = "k" })   -- cast bars whose relayout HunterPlates watches

local function blizzPart(uf, field)
  local f = type(uf) == "table" and uf[field]
  if type(f) == "table" and f.SetIgnoreParentAlpha then return f end
  return nil
end

local function showPart(unit, uf, field)
  local f = blizzPart(uf, field)
  if not f then return nil end
  kept[unit] = kept[unit] or {}
  if not kept[unit][field] then
    local ok, orig = pcall(f.IsIgnoringParentAlpha, f)
    kept[unit][field] = { frame = f, field = field, orig = (ok and not isSecret(orig) and orig) and true or false }
  end
  keptOf[f] = kept[unit][field]
  -- The game lays its plate out again (new unit, display settings): its cast
  -- bar's ApplyStyleAndAnchoring runs right after the container got the
  -- game's anchors back. Noted here; sizeKept pins it again.
  local puf = field == "RaidTargetFrame" and f:GetParent()
  if type(puf) == "table" and type(puf.UpdateAnchors) == "function" and not watchedBars[puf] and hooksecurefunc then
    watchedBars[puf] = true   -- the game lays its plate out again: the raid icon is back on its own bar
    pcall(hooksecurefunc, puf, "UpdateAnchors", function()
      local e = keptOf[f]
      if e then e.relayout = true end
    end)
  end
  local cb = f.castBar
  if KEEP_SCALE[field] and type(cb) == "table" and type(cb.ApplyStyleAndAnchoring) == "function"
    and not watchedBars[cb] and hooksecurefunc then
    watchedBars[cb] = true
    pcall(hooksecurefunc, cb, "ApplyStyleAndAnchoring", function()
      local e = keptOf[f]
      if e then e.relayout = true end
    end)
  end
  if hiddenSet[f] then          -- hidden earlier (setting was off): make it visible again
    hiddenSet[f] = nil
    hookBusy = true
    pcall(f.SetAlpha, f, origAlpha[f] or 1)
    hookBusy = false
  end
  pcall(f.SetIgnoreParentAlpha, f, true)
  return f
end

local function hidePart(unit, field)
  local u = kept[unit]
  local a = u and u[field]
  if not a then return end
  u[field] = nil
  local f = a.frame
  if keptOf[f] == a then keptOf[f] = nil end
  pcall(f.SetIgnoreParentAlpha, f, a.orig)
  if a.strata then pcall(f.SetFrameStrata, f, a.strata) end
  if a.level then pcall(f.SetFrameLevel, f, a.level) end
  if a.child and a.childLevel then pcall(a.child.SetFrameLevel, a.child, a.childLevel) end
  if a.border and a.bw then pcall(a.border.SetWidth, a.border, a.bw) end
  if a.text then   -- the game's text height (its anchors come back when it lays the plate out again)
    for _, fs in ipairs(a.text) do pcall(fs.SetTextHeight, fs, a.fh) end
  end
  if a.pinned then   -- the game's two anchors along its plate's bottom, as it sets them
    local uf = f:GetParent()
    local okU, uw = pcall(uf.GetWidth, uf)
    pcall(f.ClearAllPoints, f)
    if okU and not isSecret(uw) and type(uw) == "number" and uw > 0 and a.w then
      local inset = (uw / (a.scale or 1) - a.w) / 2
      pcall(f.SetPoint, f, "BOTTOMLEFT", uf, "BOTTOMLEFT", inset, 0)
      pcall(f.SetPoint, f, "BOTTOMRIGHT", uf, "BOTTOMRIGHT", -inset, 0)
    else
      pcall(f.SetPoint, f, "TOP", uf, "BOTTOM", 0, a.h)
    end
  end
  if a.placed then   -- where the game puts it: left of its health bar
    local uf = f:GetParent()
    local hb = type(uf) == "table" and ((type(uf.HealthBarsContainer) == "table" and uf.HealthBarsContainer)
      or (type(uf.healthBar) == "table" and uf.healthBar) or uf) or nil
    pcall(f.ClearAllPoints, f)
    if hb then pcall(f.SetPoint, f, "RIGHT", hb, "LEFT", 0, 0) end
  end
  if a.scale ~= nil then pcall(f.SetScale, f, a.scale or 1) end
end

local function hideKept(unit)
  local u = kept[unit]
  if not u then return end
  local fields = {}
  for field in pairs(u) do fields[#fields + 1] = field end
  for _, field in ipairs(fields) do hidePart(unit, field) end
  kept[unit] = nil
end

-- The frames kept visible for unit, as a set for hideAlphaIgnorers.
local function keptSet(unit)
  local s = {}
  for _, a in pairs(kept[unit] or {}) do s[a.frame] = true end
  return s
end

local function plainNum(v)
  if not isSecret(v) and type(v) == "number" then return v end
  return nil
end

-- The cast bar's length, width and text (1.13.0; one size in 1.10.0-1.12.1).
-- The game pins its cast bar container's width to its plate with two
-- anchors, so a scale alone grew only the spell name, icon and frame art, not
-- the bar (1.10.0 in game). So the container hangs from one point, its top
-- edge where the game puts it (grows downwards), with a width of its own:
--  * width (thickness) W: the container's scale; bar, icon, frame art, spark
--    and text grow alike;
--  * length L: its width, the game's width x L / W (so on screen x L); the
--    classic style's frame art (castBar.Border, a fixed-size texture) is
--    stretched the same way;
--  * text X: the spell name's text height, the game's (NamePlateSetupOptions.
--    castBarFontHeight) x X / W. In the classic style the name fills the bar
--    with two anchors, and a font taller than its region is not drawn: it is
--    anchored left and right only, so its height follows the font.
-- At 100% and never moved, the game's own layout stays untouched. When the
-- game lays the plate out again it is all set again within 0.1 s; hidePart
-- gives the game its anchors, scale, frame art width and text height back.
local function sizeKept(a, f, L, W, X)
  if a.scale == nil then
    local okC, sc = pcall(f.GetScale, f)
    sc = okC and plainNum(sc)
    a.scale = (sc and sc > 0) and sc or false
  end
  local base = a.scale or 1
  if not a.pinned and math.abs(L - 1) < 0.001 and math.abs(W - 1) < 0.001 and math.abs(X - 1) < 0.001 then return end
  local uf = f:GetParent()
  if type(uf) ~= "table" then return end
  local cb = f.castBar
  if type(cb) ~= "table" then cb = nil end
  local relayout = a.relayout
  if a.pinned and not relayout then   -- the game's anchors back without the hook (other client code)
    local okN, n = pcall(f.GetNumPoints, f)
    n = okN and plainNum(n)
    if n and n ~= 1 then relayout = true end
    local okP, pt = pcall(f.GetPoint, f, 1)
    if okP and not isSecret(pt) and pt ~= nil and pt ~= "TOP" then relayout = true end
  end
  if not a.pinned or relayout then
    local okW, w = pcall(f.GetWidth, f)
    local okH, h = pcall(f.GetHeight, f)
    local okC, cur = pcall(f.GetScale, f)
    w, h, cur = okW and plainNum(w), okH and plainNum(h), okC and plainNum(cur)
    if not (w and h and cur) or w <= 0 or h <= 0 or cur <= 0 then return end
    a.w, a.h = w * cur / base, h   -- its width at its own scale (the game's anchors fix it on screen)
    -- the classic style's frame art, at the size the game gave it (its
    -- ApplyStyleAndAnchoring sets that size again with the anchors)
    local bd = cb and cb.Border
    local okB, bw = false, nil
    if type(bd) == "table" and bd.GetWidth then okB, bw = pcall(bd.GetWidth, bd) end
    bw = okB and plainNum(bw)
    a.border, a.bw = (bw and bw > 0) and bd or nil, (bw and bw > 0) and bw or nil
    local o = NamePlateSetupOptions
    local fh = type(o) == "table" and plainNum(o.castBarFontHeight)
    a.fh = (fh and fh > 0) and fh or 10
    a.pinned, a.relayout, a.dims = true, false, nil
  end
  local dims = ("%.3f/%.3f/%.3f"):format(L, W, X)
  local okC, cur = pcall(f.GetScale, f)
  cur = okC and plainNum(cur)
  if a.dims ~= dims or not cur or math.abs(cur - base * W) > 0.001 then
    pcall(f.ClearAllPoints, f)
    pcall(f.SetWidth, f, a.w * L / W)
    pcall(f.SetPoint, f, "TOP", uf, "BOTTOM", 0, a.h / W)
    pcall(f.SetScale, f, base * W)
    if a.border then pcall(a.border.SetWidth, a.border, a.bw * L / W) end
    if cb then
      a.text = a.text or {}
      for _, key in ipairs({ "Text", "CastTargetNameText" }) do
        local fs = cb[key]
        if type(fs) == "table" and fs.SetTextHeight then
          pcall(fs.SetTextHeight, fs, a.fh * X / W)
          local okN, n = pcall(fs.GetNumPoints, fs)
          n = okN and plainNum(n)
          if key == "Text" and n and n >= 2 then   -- filling the bar (classic style): left and right only
            pcall(fs.ClearAllPoints, fs)
            pcall(fs.SetPoint, fs, "LEFT", cb, "LEFT", 2, 0)
            pcall(fs.SetPoint, fs, "RIGHT", cb, "RIGHT", -2, 0)
          end
          local known = false
          for _, x in ipairs(a.text) do if x == fs then known = true end end
          if not known then a.text[#a.text + 1] = fs end
        end
      end
    end
    a.dims = dims
  end
end

-- The raid target icon next to HunterPlates' bar: left of it, past the aggro
-- side lines, at HunterPlates' plate size. The game anchors it to its own
-- health bar, which is narrower: HunterPlates' bar would cover it (raid marks
-- were invisible up to 1.12.0). HunterPlates' bar sits centered on the plate
-- (plate CENTER + NAME_H/2, bar at the bottom of the BAR_H + NAME_H frame), so
-- the icon is anchored to the game's own UnitFrame (all points on the plate)
-- at that offset: it never hangs on a HunterPlates frame, which goes back to
-- its pool when the mob dies. Placed again when the game lays the plate out.
local function placeRaidIcon(a, f, p)
  if a.scale == nil then
    local okC, sc = pcall(f.GetScale, f)
    sc = okC and plainNum(sc)
    a.scale = (sc and sc > 0) and sc or false
  end
  local uf = f:GetParent()
  if type(uf) ~= "table" then return end
  -- in the icon's own units (its scale includes HunterPlates' plate size)
  local x = -(BAR_W / 2 + opts.borderSize + 16) / (a.scale or 1)
  local okP, pt, rel = pcall(f.GetPoint, f, 1)
  local moved = okP and ((rel ~= nil and not isSecret(rel) and rel ~= uf) or (pt ~= nil and not isSecret(pt) and pt ~= "RIGHT"))
  if a.relayout or moved or a.x ~= x then
    pcall(f.ClearAllPoints, f)
    pcall(f.SetPoint, f, "RIGHT", uf, "CENTER", x, 0)
    a.placed, a.relayout, a.x = true, false, x
  end
  local want = (a.scale or 1) * p:GetScale()
  local okG, cur = pcall(f.GetScale, f)
  cur = okG and plainNum(cur)
  if not cur or math.abs(cur - want) > 0.001 then pcall(f.SetScale, f, want) end
end

-- Kept parts drawn above HunterPlates' plate, so the bar can't cover them
-- (1.4.0 in game: it covered the debuff icons). Checked again every 0.1 s in
-- case the game resets it; their own strata and level come back with hidePart.
-- The cast bar inside its container has a fixed level of its own (100 in the
-- game's code; the container itself stays at its parent's level, 2 in the
-- 1.9.0 probe), so it is raised too (1.12.0).
local function raiseKept(p, unit)
  for _, a in pairs(kept[unit] or {}) do
    local f = a.frame
    if a.level == nil then
      local okL, lv = pcall(f.GetFrameLevel, f)
      local okS, st = pcall(f.GetFrameStrata, f)
      a.level = (okL and type(lv) == "number") and lv or false
      a.strata = (okS and type(st) == "string") and st or false
    end
    local ps = p:GetFrameStrata()
    local okS, cur = pcall(f.GetFrameStrata, f)
    if okS and cur ~= ps then pcall(f.SetFrameStrata, f, ps) end
    local want = p:GetFrameLevel() + 12
    local okL, lv = pcall(f.GetFrameLevel, f)
    if not okL or lv ~= want then pcall(f.SetFrameLevel, f, want) end
    local cb = KEEP_SCALE[a.field] and f.castBar
    if type(cb) == "table" and cb.SetFrameLevel then
      if a.childLevel == nil then
        local okB, bl = pcall(cb.GetFrameLevel, cb)
        a.child, a.childLevel = cb, (okB and plainNum(bl)) or false
      end
      local okB, bl = pcall(cb.GetFrameLevel, cb)
      if not okB or plainNum(bl) ~= want + 1 then pcall(cb.SetFrameLevel, cb, want + 1) end
    end
    if KEEP_SCALE[a.field] then sizeKept(a, f, opts.castBarLength, opts.castBarWidth, opts.castBarText) end
    if a.field == "RaidTargetFrame" then placeRaidIcon(a, f, p) end
  end
end

local function restoreUnit(unit)
  hideKept(unit)
  local list = blizz[unit]
  if not list then return end
  blizz[unit] = nil
  for _, r in ipairs(list) do
    hiddenSet[r] = nil
    hookBusy = true
    pcall(r.SetAlpha, r, origAlpha[r] or 1)
    hookBusy = false
    origAlpha[r] = nil
  end
end

------------------------------------------------------------------ plate frame
-- The range label: the band's name in white on the band's color, under the
-- bar. Its size is the labelSize setting (SetScale).
local function makePill(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(60, PILL_H)
  f.edge = solid(f, "BACKGROUND", 0, 0, 0, 0, 0.9)
  f.edge:SetPoint("TOPLEFT", f, "TOPLEFT", -1, 1)
  f.edge:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 1, -1)
  f.bg = solid(f, "BACKGROUND", 1, 1, 1, 1, 1)
  f.bg:SetAllPoints(f)
  f.label = font(f, PILL_FONT)
  f.label:SetPoint("CENTER", f, "CENTER", 0, 0)
  f:Hide()
  return f
end

local function setPill(f, band)
  local b = BANDS[band]
  f.bg:SetVertexColor(b.r * 0.8, b.g * 0.8, b.b * 0.8, 0.95)
  f.label:SetText(b.label)
  f:SetWidth(floor(f.label:GetStringWidth() + 14.5))
end

local function newPlate()
  local p = CreateFrame("Frame", nil, UIParent)
  p:SetSize(BAR_W, BAR_H + NAME_H)
  p:Hide()

  local body = CreateFrame("Frame", nil, p)
  body:SetAllPoints(p)
  p.body = body
  local fx = CreateFrame("Frame", nil, p)
  fx:SetAllPoints(p)
  p.fx = fx

  -- bar: border, flash rim, dark background
  local bar = CreateFrame("Frame", nil, body)
  bar:SetSize(BAR_W, BAR_H)
  bar:SetPoint("BOTTOM", body, "BOTTOM", 0, 0)
  p.bar = bar
  p.targetRim = solid(bar, "BACKGROUND", -2, 1, 1, 1, 0.85)
  p.targetRim:SetPoint("TOPLEFT", bar, "TOPLEFT", -3, 3)
  p.targetRim:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 3, -3)
  p.targetRim:Hide()
  -- border: the range band's color, or no border at all (since 1.5.3; it was black)
  p.border = solid(bar, "BACKGROUND", -1, 0, 0, 0, 1)
  p.border:SetPoint("TOPLEFT", bar, "TOPLEFT", -2, 2)
  p.border:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 2, -2)
  p.border:Hide()
  p.rim = solid(bar, "BACKGROUND", 0, 1, 1, 1, 1)
  p.rim:SetPoint("TOPLEFT", bar, "TOPLEFT", -1, 1)
  p.rim:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 1, -1)
  p.rim:SetAlpha(0)
  p.bg = solid(bar, "BACKGROUND", 1, 0.14, 0.08, 0.08, 1)
  p.bg:SetAllPoints(bar)

  -- ghost bar: silver, follows the health with a delay
  local ghost = CreateFrame("StatusBar", nil, bar)
  ghost:SetAllPoints(bar)
  ghost:SetStatusBarTexture(WHITE)
  ghost:SetMinMaxValues(0, 1)
  ghost:SetValue(1)
  p.ghost = ghost
  p.ghostTex = ghost:GetStatusBarTexture()
  gradient(p.ghostTex, "VERTICAL", 0.58, 0.61, 0.66, 1, 0.97, 0.98, 0.99, 1)

  -- chunk: from the bar's left edge to the silver edge, drawn under the health
  -- bar, so only the lost part shows. No value arithmetic needed.
  local chunk = CreateFrame("Frame", nil, bar)
  chunk:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
  chunk:SetPoint("BOTTOMRIGHT", p.ghostTex, "BOTTOMRIGHT", 0, 0)
  p.clips = false
  if chunk.SetClipsChildren then p.clips = pcall(chunk.SetClipsChildren, chunk, true) end
  p.chunk = chunk
  local hl = solid(chunk, "ARTWORK", 0, 1, 1, 1, 0.85)
  hl:SetPoint("TOPLEFT", chunk, "TOPLEFT", 0, 0)
  hl:SetPoint("TOPRIGHT", chunk, "TOPRIGHT", 0, 0)
  hl:SetHeight(1)
  p.flash = solid(chunk, "ARTWORK", 1, 1, 1, 1, 1)
  p.flash:SetAllPoints(chunk)
  p.flash:SetAlpha(0)
  p.edge = solid(chunk, "OVERLAY", 0, 1, 1, 1, 1)
  p.edge:SetPoint("TOPRIGHT", chunk, "TOPRIGHT", 0, 0)
  p.edge:SetPoint("BOTTOMRIGHT", chunk, "BOTTOMRIGHT", 0, 0)
  p.edge:SetWidth(2)
  p.edge:Hide()
  local sheen = CreateFrame("Frame", nil, chunk)
  sheen:SetSize(14, BAR_H + 2)
  sheen:SetPoint("LEFT", chunk, "RIGHT", 2, 0)
  local sl = sheen:CreateTexture(nil, "OVERLAY")
  sl:SetTexture(WHITE)
  sl:SetPoint("TOPLEFT", sheen, "TOPLEFT", 0, 0)
  sl:SetPoint("BOTTOMLEFT", sheen, "BOTTOMLEFT", 0, 0)
  sl:SetWidth(7)
  gradient(sl, "HORIZONTAL", 1, 1, 1, 0, 1, 1, 1, 0.95)
  local sr = sheen:CreateTexture(nil, "OVERLAY")
  sr:SetTexture(WHITE)
  sr:SetPoint("TOPRIGHT", sheen, "TOPRIGHT", 0, 0)
  sr:SetPoint("BOTTOMRIGHT", sheen, "BOTTOMRIGHT", 0, 0)
  sr:SetWidth(7)
  gradient(sr, "HORIZONTAL", 1, 1, 1, 0.95, 1, 1, 1, 0)
  sheen:Hide()
  p.sheen = sheen

  -- health bar on top
  local main = CreateFrame("StatusBar", nil, bar)
  main:SetAllPoints(bar)
  main:SetStatusBarTexture(WHITE)
  main:SetMinMaxValues(0, 1)
  main:SetValue(1)
  p.main = main
  p.mainTex = main:GetStatusBarTexture()

  local over = CreateFrame("Frame", nil, bar)
  over:SetAllPoints(bar)
  p.over = over
  p.barFlash = solid(over, "OVERLAY", 0, 1, 1, 1, 1)
  p.barFlash:SetAllPoints(bar)
  p.barFlash:SetAlpha(0)
  p.hpText = font(over, 10)
  p.hpText:SetPoint("LEFT", bar, "LEFT", 4, 0)
  p.pctText = font(over, 10)
  p.pctText:SetPoint("RIGHT", bar, "RIGHT", -4, 0)

  -- name row: level, name, range pill
  p.level = font(body, 10)
  p.level:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 3)
  p.skull = body:CreateTexture(nil, "OVERLAY")
  p.skull:SetTexture(SKULL)
  p.skull:SetSize(12, 12)
  p.skull:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 2)
  p.skull:Hide()
  p.name = font(body, 10)
  p.name:SetPoint("BOTTOMLEFT", p.level, "BOTTOMRIGHT", 3, 0)
  p.name:SetJustifyH("LEFT")
  if p.name.SetWordWrap then p.name:SetWordWrap(false) end
  p.pill = makePill(body)
  p.pill:SetPoint("TOP", bar, "BOTTOM", 0, -4)
  p.pill2 = makePill(body)
  p.pill2:SetPoint("TOP", bar, "BOTTOM", 0, -4)
  p.dbg = font(body, 9)
  p.dbg:SetPoint("TOP", p.pill, "BOTTOM", 0, -3)
  p.dbg:SetTextColor(1, 0.9, 0.4)
  p.dbg:Hide()
  -- aggro marker: a small red box with a white "!" at the right end of the
  -- name row, while the mob targets you (aggro setting)
  local ag = CreateFrame("Frame", nil, body)
  ag:SetSize(12, 12)
  ag:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, 4)
  local agEdge = solid(ag, "BACKGROUND", 0, 0, 0, 0, 0.9)
  agEdge:SetAllPoints(ag)
  local agBg = solid(ag, "BORDER", 0, 0.86, 0.12, 0.1, 1)
  agBg:SetPoint("TOPLEFT", ag, "TOPLEFT", 1, -1)
  agBg:SetPoint("BOTTOMRIGHT", ag, "BOTTOMRIGHT", -1, 1)
  ag.text = font(ag, 10)
  ag.text:SetPoint("CENTER", ag, "CENTER", 0, 0)
  ag.text:SetText("!")
  ag:Hide()
  p.aggro = ag
  -- aggro side lines: 3 short red lines fanning out of each side of the bar
  -- while the mob targets you (aggroStyle "lines")
  local function whiskers(dir)   -- dir -1: left side, 1: right side
    local w = CreateFrame("Frame", nil, body)
    w:SetSize(12, 16)
    w.lines = {}
    for i, y in ipairs({ 5, 0, -5 }) do
      local rot = (i == 1 and 0.45 or i == 3 and -0.45 or 0) * dir
      local shadow = solid(w, "BACKGROUND", 0, 0, 0, 0, 0.85)
      shadow:SetSize(11, 4)
      shadow:SetPoint("CENTER", w, "CENTER", 0, y)
      local line = solid(w, "ARTWORK", 0, 0.95, 0.16, 0.12, 1)
      line:SetSize(10, 2)
      line:SetPoint("CENTER", w, "CENTER", 0, y)
      if line.SetRotation then
        pcall(line.SetRotation, line, rot)
        pcall(shadow.SetRotation, shadow, rot)
      end
      w.lines[i] = line
    end
    w:Hide()
    return w
  end
  p.aggroL, p.aggroR = whiskers(-1), whiskers(1)

  -- sparks and shards (not part of body, so they outlive its fade)
  p.sparks, p.shards, p.sparkI = {}, {}, 0
  for i = 1, SPARKS do
    local s = fx:CreateTexture(nil, "OVERLAY")
    s:SetTexture(WHITE)
    s:SetSize(3, 3)
    s:SetVertexColor(0.93, 0.95, 0.97, 1)
    if s.SetBlendMode then s:SetBlendMode("ADD") end
    s:Hide()
    s.g = group(s, function() s:Hide() end)
    s.move = addMove(s.g, 0, 20, 0.55, 1, "OUT")
    s.fade = addAlpha(s.g, 1, 0, 0.55, 1)
    s.scale = addScale(s.g, 0.2, 0.55, 1)
    p.sparks[i] = s
  end
  for i = 1, SHARDS do
    local s = fx:CreateTexture(nil, "OVERLAY")
    s:SetTexture(WHITE)
    gradient(s, "VERTICAL", 0.6, 0.63, 0.67, 1, 0.98, 0.98, 0.99, 1)
    s:Hide()
    s.g = group(s, function() s:Hide() end)
    s.up = addMove(s.g, 0, 0, 0.4, 1, "OUT")
    s.t1 = addTurn(s.g, 0.4, 1)
    s.down = addMove(s.g, 0, -64, 0.6, 2, "IN")
    s.t2 = addTurn(s.g, 0.6, 2)
    s.fade = addAlpha(s.g, 1, 0, 0.6, 2)
    p.shards[i] = s
  end

  -- animations
  p.flashG = group(p.flash)
  addAlpha(p.flashG, 1, 1, 0.08, 1)
  addAlpha(p.flashG, 1, 0, 0.22, 2, "OUT")
  p.rimG = group(p.rim)
  addAlpha(p.rimG, 0.7, 0, 0.2, 1, "OUT")
  p.sheenG = group(sheen, function() sheen:Hide() end)
  addMove(p.sheenG, -BAR_W * 0.5, 0, 0.45, 1, "IN_OUT")
  p.shakeG = group(bar)
  addMove(p.shakeG, -3, 1, 0.045, 1)
  addMove(p.shakeG, 6, -2, 0.045, 2)
  addMove(p.shakeG, -5, 1, 0.045, 3)
  addMove(p.shakeG, 2, 0, 0.045, 4)
  p.barFlashG = group(p.barFlash)
  addAlpha(p.barFlashG, 0.9, 0, 0.32, 1, "OUT")
  p.deathG = group(body, function() if p.dying then release(p) end end)
  addAlpha(p.deathG, 1, 0, 0.6, 1, "IN")
  addMove(p.deathG, 0, -8, 0.6, 1, "IN")
  if p.deathG.SetToFinalAlpha then p.deathG:SetToFinalAlpha(true) end

  p.gen, p.alpha, p.targetAlpha = 0, 1, 1
  return p
end

local function fixLevels(p)
  local L = p:GetFrameLevel()
  p.body:SetFrameLevel(L + 1)
  p.bar:SetFrameLevel(L + 2)
  p.pill:SetFrameLevel(L + 2)
  p.pill2:SetFrameLevel(L + 2)
  p.aggro:SetFrameLevel(L + 2)
  p.aggroL:SetFrameLevel(L + 2)
  p.aggroR:SetFrameLevel(L + 2)
  p.ghost:SetFrameLevel(L + 3)
  p.chunk:SetFrameLevel(L + 4)
  p.sheen:SetFrameLevel(L + 5)
  p.main:SetFrameLevel(L + 6)
  p.over:SetFrameLevel(L + 7)
  p.fx:SetFrameLevel(L + 9)
end

-- The target's white rim: 1 px outside the border, or right around the bar
-- when there is no border.
local function placeRim(p)
  local s = p.borderOn and opts.borderSize or 0
  p.targetRim:ClearAllPoints()
  p.targetRim:SetPoint("TOPLEFT", p.bar, "TOPLEFT", -s - 1, s + 1)
  p.targetRim:SetPoint("BOTTOMRIGHT", p.bar, "BOTTOMRIGHT", s + 1, -s - 1)
end

-- Border thickness (borderSize setting); the target rim sits 1 px outside it.
-- The name row above and the range label below keep 1 px clear of the rim
-- (up to 1.5.0 they sat at a fixed 3 / 4 px, so a thick border covered them).
local function applyBorder(p)
  local s = opts.borderSize
  p.border:ClearAllPoints()
  p.border:SetPoint("TOPLEFT", p.bar, "TOPLEFT", -s, s)
  p.border:SetPoint("BOTTOMRIGHT", p.bar, "BOTTOMRIGHT", s, -s)
  placeRim(p)
  local gap = s + 2
  p.level:ClearAllPoints()
  p.level:SetPoint("BOTTOMLEFT", p.bar, "TOPLEFT", 0, gap)
  p.skull:ClearAllPoints()
  p.skull:SetPoint("BOTTOMLEFT", p.bar, "TOPLEFT", 0, gap - 1)
  p.aggro:ClearAllPoints()
  p.aggro:SetPoint("BOTTOMRIGHT", p.bar, "TOPRIGHT", 0, gap)
  p.aggroL:ClearAllPoints()   -- side lines start 1 px outside the target rim
  p.aggroL:SetPoint("RIGHT", p.bar, "LEFT", -(s + 2), 0)
  p.aggroR:ClearAllPoints()
  p.aggroR:SetPoint("LEFT", p.bar, "RIGHT", s + 2, 0)
  for _, f in ipairs({ p.pill, p.pill2 }) do
    f:ClearAllPoints()
    f:SetPoint("TOP", p.bar, "BOTTOM", 0, -gap)
  end
end

local function acquire()
  local p = table.remove(pool) or newPlate()
  p.inPool = false
  p.gen = p.gen + 1
  return p
end

release = function(p)
  if p.inPool then return end
  p.inPool = true
  p.gen = p.gen + 1
  ticking[p] = nil
  pcall(p.Hide, p)
  if p.isCopy then copiesOut = copiesOut - 1 end
  if p.pinnedTo and copyOn[p.pinnedTo] == p then copyOn[p.pinnedTo] = nil end
  p.pinnedTo = nil
  local ok, err = pcall(function()
  for _, g in ipairs({ p.flashG, p.rimG, p.sheenG, p.shakeG, p.barFlashG, p.deathG }) do g:Stop() end
  for _, s in ipairs(p.sparks) do s.g:Stop(); s:Hide() end
  for _, s in ipairs(p.shards) do s.g:Stop(); s:Hide() end
  p:Hide()
  p:ClearAllPoints()
  p:SetParent(UIParent)
  pcall(p.SetIgnoreParentAlpha, p, false)
  p:SetScale(1)
  p:SetAlpha(1)
  p.body:SetAlpha(1)
  p.flash:SetAlpha(0)
  p.rim:SetAlpha(0)
  p.barFlash:SetAlpha(0)
  p.edge:Hide()
  p.sheen:Hide()
  p.skull:Hide()
  p.level:Show()
  p.pill:Hide()
  p.pill2:Hide()
  p.aggro:Hide()
  p.aggroL:Hide()
  p.aggroR:Hide()
  p.targetRim:Hide()
  p.border:Hide()
  p.borderOn = false
  p.name:SetTextColor(1, 1, 1)
  p.unit, p.dying, p.demo, p.secret, p.attackable = nil, nil, nil, nil, nil
  p.hp, p.gh, p.hmax, p.draining, p.onDrained, p.sparkUntil = nil, nil, nil, nil, nil, nil
  p.band, p.bandSecret = nil, nil
  p.detached, p.lx, p.ly, p.ls, p.guid, p.pending = nil, nil, nil, nil, nil, nil
  p.isTarget, p.isPetTarget, p.lastHitT, p.removalT = nil, nil, nil, nil
  p.anchorTo, p.anchorY, p.placed, p.plateFrame, p.posState, p.hideAll = nil, nil, nil, nil, nil, nil
  p.dbg:SetText("")
  p.dbg:Hide()
  p.alpha, p.targetAlpha = 1, 1
  end)
  if not ok then reportError("release", err) end
  if p.isCopy then copyPool[#copyPool + 1] = p else pool[#pool + 1] = p end
end

local function layoutName(p)
  local lw = p.level:IsShown() and (p.level:GetStringWidth() + 3) or 15
  local aw = (opts.aggroStyle == "box") and 15 or 0   -- room for the "!" box
  p.name:SetWidth(mmax(20, BAR_W - lw - aw))
end

-- Name and level text size: nameSizeTarget (1.11.0; before, a fixed 10 pt)
-- and levelSizeTarget for your target, nameSize and levelSize for the
-- others. The death skull in the level's place follows the level size.
local function applyNameSize(p)
  local s = p.isTarget and opts.nameSizeTarget or opts.nameSize
  local ls = p.isTarget and opts.levelSizeTarget or opts.levelSize
  pcall(p.name.SetFont, p.name, FONT, s, "OUTLINE")
  pcall(p.level.SetFont, p.level, FONT, ls, "OUTLINE")
  p.skull:SetSize(ls + 2, ls + 2)
  layoutName(p)
end

-- Plate size: the sizeTarget setting for your target, size for the others.
local function plateScale(p)
  if p.isTarget then return opts.sizeTarget end
  return opts.size
end

-- Scale a live plate to its size: off its anchor, scale, back on (the same
-- order as when a plate is added). The preview plate has its own.
local function setPlateScale(p)
  if p.demo then return end
  local s = plateScale(p)
  if p:GetScale() == s then return end
  p:ClearAllPoints()
  p:SetScale(s)
  if p.anchorTo then p:SetPoint("CENTER", p.anchorTo, "CENTER", 0, p.anchorY or 0) end
end

------------------------------------------------------------------ health
-- 12,345 or 12.3k (numFormat setting).
local function fmtNum(n)
  if opts.numFormat == "short" then
    local a = math.abs(n)
    if a >= 999950 then return (("%.1fm"):format(n / 1e6):gsub("%.0m$", "m")) end
    if a >= 1000 then return (("%.1fk"):format(n / 1e3):gsub("%.0k$", "k")) end
    return tostring(floor(n + 0.5))
  end
  return commas(n)
end

-- Which numbers the bar shows (hpText setting).
local function applyBarText(p)
  local m = opts.hpText
  if m == "both" or m == "number" then p.hpText:Show() else p.hpText:Hide() end
  if m == "both" or m == "percent" then p.pctText:Show() else p.pctText:Hide() end
end

local function setText(p, hp, hmax)
  p.hpText:SetText(fmtNum(hp))
  local pct = 0
  if hp > 0 and hmax > 0 then pct = mmax(1, floor(hp * 100 / hmax + 1e-9)) end
  p.pctText:SetText(pct .. "%")
end

-- Secret health: hand the values to the client, no arithmetic.
local function secretText(p, hp, unit)
  local ok = false
  local short = opts.numFormat == "short" and AbbreviateNumbers
  if short then ok = pcall(function() p.hpText:SetText(AbbreviateNumbers(hp)) end) end
  if not ok then ok = pcall(p.hpText.SetFormattedText, p.hpText, "%d", hp) end
  if not ok and AbbreviateNumbers then ok = pcall(function() p.hpText:SetText(AbbreviateNumbers(hp)) end) end
  if not ok then ok = pcall(p.hpText.SetText, p.hpText, hp) end
  if not ok then p.hpText:SetText("") end
  ok = false
  local pf, curve = UnitHealthPercent, api("CurveConstants.ScaleTo100")
  if unit and pf and curve then
    ok = pcall(function() p.pctText:SetFormattedText("%.0f%%", pf(unit, true, curve)) end)
  end
  if not ok then p.pctText:SetText("") end
end

-- Full: flash, rim glow, shine, shake on big hits, sparks while draining.
-- Simple: flash, rim glow and the silver part draining; no shine, shake or sparks.
local function hitFx(p, big)
  p.lastHitT = now()
  p.flashG:Stop(); p.flashG:Play()
  p.rimG:Stop(); p.rimG:Play()
  if opts.damageStyle ~= "full" then return end
  if p.clips then p.sheenG:Stop(); p.sheen:Show(); p.sheenG:Play() end
  if big then p.shakeG:Stop(); p.shakeG:Play() end
end

local function spark(p)
  if opts.damageStyle ~= "full" then return end   -- Simple and Off: no sparks
  p.sparkI = p.sparkI % SPARKS + 1
  local s = p.sparks[p.sparkI]
  s.g:Stop()
  s:ClearAllPoints()
  s:SetPoint("CENTER", p.ghostTex, "RIGHT", 0, random(-(BAR_H / 2 - 2), BAR_H / 2 - 2))
  local d = 0.45 + random() * 0.25
  s.move:SetOffset((random() - 0.3) * 16, 10 + random() * 22)
  s.move:SetDuration(d)
  s.fade:SetDuration(d)
  s.scale:SetDuration(d)
  s:Show()
  s.g:Play()
end

local function plainHealth(p, hp, hmax, reset)
  if hmax <= 0 then hmax = 1 end
  hp = mmin(mmax(hp, 0), hmax)
  if reset or p.secret or not p.hp or p.hmax ~= hmax then
    p.secret = false
    p.hmax, p.hp, p.gh, p.draining = hmax, hp, hp, false
    p.main:SetMinMaxValues(0, hmax)
    p.ghost:SetMinMaxValues(0, hmax)
    p.main:SetValue(hp)
    p.ghost:SetValue(hp)
    p.edge:Hide()
    setText(p, hp, hmax)
    return
  end
  local old = p.hp
  p.hp = hp
  p.main:SetValue(hp)
  if hp < old and opts.damageStyle == "off" then
    -- damage effect off: the bar just drops
    p.lastHitT = now()
    p.gh, p.draining = hp, false
    p.ghost:SetValue(hp)
    p.edge:Hide()
  elseif hp < old then
    if p.gh < old then p.gh = old end
    hitFx(p, old - hp >= hmax * SHAKE_FRACTION)
    p.holdUntil = now() + HOLD
    if p.draining then p.draining = false; p.edge:Hide() end
    wake(p)
  elseif hp > p.gh then
    p.gh = hp
    p.ghost:SetValue(hp)
  end
  setText(p, hp, hmax)
end

local function secretDrain(p, hp)
  local ok = false
  if INTERP then ok = pcall(p.ghost.SetValue, p.ghost, hp, INTERP) end
  if not ok then pcall(p.ghost.SetValue, p.ghost, hp) end
  p.edge:Show()
  p.sparkUntil = now() + DRAIN
  p.lastSpark = 0
  wake(p)
end

local function secretHealth(p, hp, hmax, reset, unit)
  p.secret = true
  p.hp, p.gh, p.draining = nil, nil, false
  pcall(p.main.SetMinMaxValues, p.main, 0, hmax)
  pcall(p.ghost.SetMinMaxValues, p.ghost, 0, hmax)
  pcall(p.main.SetValue, p.main, hp)
  if reset or opts.damageStyle == "off" then
    if not reset then p.lastHitT = now() end
    pcall(p.ghost.SetValue, p.ghost, hp)
    p.edge:Hide()
  else
    hitFx(p, false)
    p.seq = (p.seq or 0) + 1
    local seq, gen = p.seq, p.gen
    after(HOLD, function()
      if p.gen == gen and p.seq == seq then secretDrain(p, hp) end
    end)
  end
  secretText(p, hp, unit)
end

local function updateHealth(p, unit, reset)
  local okh, hp = pcall(UnitHealth, unit)
  local okm, hmax = pcall(UnitHealthMax, unit)
  if not okh or not okm then return end
  if isSecret(hp) or isSecret(hmax) then
    secretHealth(p, hp, hmax, reset, unit)
  elseif type(hp) == "number" and type(hmax) == "number" then
    plainHealth(p, hp, hmax, reset)
  end
end

------------------------------------------------------------------ per-frame update
local function tick(p, t, elapsed)
  local busy = false
  if p.alpha ~= p.targetAlpha then
    local step = elapsed / FADE_TIME * 0.65
    if p.alpha < p.targetAlpha then p.alpha = mmin(p.targetAlpha, p.alpha + step)
    else p.alpha = mmax(p.targetAlpha, p.alpha - step) end
    p:SetAlpha(p.alpha)
    busy = true
  end
  if not p.secret and p.gh and p.hp and p.gh > p.hp then
    if not p.draining and t >= (p.holdUntil or 0) then
      p.draining, p.dStart, p.gFrom, p.lastSpark = true, t, p.gh, 0
      p.edge:Show()
    end
    if p.draining then
      local k = mmin(1, (t - p.dStart) / DRAIN)
      local e = 1 - (1 - k) ^ 3
      p.gh = (k >= 1) and p.hp or (p.gFrom + (p.hp - p.gFrom) * e)
      p.ghost:SetValue(p.gh)
      if p.gh - p.hp > p.hmax * 0.004 and t - p.lastSpark >= SPARK_EVERY then
        p.lastSpark = t
        spark(p)
      end
    end
    busy = true
  elseif p.draining then
    p.draining = false
    p.edge:Hide()
  end
  if p.sparkUntil then
    if t < p.sparkUntil then
      if t - p.lastSpark >= SPARK_EVERY then p.lastSpark = t; spark(p) end
      busy = true
    else
      p.sparkUntil = nil
      p.edge:Hide()
    end
  end
  if p.onDrained and not (p.gh and p.hp and p.gh > p.hp) and not p.sparkUntil then
    local f = p.onDrained
    p.onDrained = nil
    f()
  end
  return busy
end

------------------------------------------------------------------ death
local WATCH = { "target", "pettarget", "focus", "mouseover", "softenemy", "targettarget" }
local GUESS_HIT_AGE = 8     -- a plate removed within this many seconds of its last health change ...
local MASS_REMOVAL = 3      -- ... and not together with this many others in the same frame counts as killed
local removedAt = {}        -- GetTime() of a removal -> plates removed in that frame
local SAVED = "at the last saved screen position"

-- Where the plate is on screen; the death copy uses it after Blizzard removes the plate.
-- p.posState: "readable", "hidden" (secret) or "none" (no position).
local function remember(p)
  local ok, x, y = pcall(p.GetCenter, p)
  if not ok then p.posState = p.posState or "none" return end
  if isSecret(x) or isSecret(y) then p.posState = "hidden" return end
  if not x or not y then p.posState = p.posState or "none" return end
  local s = p:GetEffectiveScale()
  if isSecret(s) then p.posState = "hidden" return end
  p.lx, p.ly, p.ls, p.posState = x, y, s, "readable"
end

-- A frame's center in screen pixels, for the notes.
local function screenPos(f)
  local ok, x, y = pcall(f.GetCenter, f)
  if not ok then return "none" end
  if isSecret(x) or isSecret(y) then return "hidden by the game" end
  if not x or not y then return "none" end
  local s = f:GetEffectiveScale()
  if isSecret(s) then return "hidden by the game" end
  local us = UIParent:GetEffectiveScale()
  return ("%d,%d of %dx%d"):format(floor(x * s + 0.5), floor(y * s + 0.5),
    floor(UIParent:GetWidth() * us + 0.5), floor(UIParent:GetHeight() * us + 0.5))
end

-- Why the unit counts as dead, or nil. guess: also accept "removed mid-fight".
local function deathEvidence(p, unit, guess)
  if unit and isDead(unit) then return "UnitIsDead" end
  if not p.secret and p.hp == 0 then return "health 0" end
  if p.guid then
    for _, tok in ipairs(WATCH) do
      if plain(UnitGUID, tok) == p.guid and isDead(tok) then return tok .. " is dead" end
    end
  end
  if p.isTarget and isDead("target") then return "it was the target and the target is dead" end
  if p.isPetTarget and isDead("pettarget") then return "it was the pet's target and that is dead" end
  if guess and p.lastHitT and now() - p.lastHitT <= GUESS_HIT_AGE and p.band ~= "out"
    and (removedAt[p.removalT or -1] or 0) < MASS_REMOVAL then
    return ("removed %.1f s after its last health change"):format(now() - p.lastHitT)
  end
  return nil
end

local function placeAtSaved(f)
  f:ClearAllPoints()
  f:SetScale(f.ls / UIParent:GetEffectiveScale())
  f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", f.lx, f.ly)
end

local function copyText(from, to)
  local ok, txt = pcall(from.GetText, from)
  if not ok or not pcall(to.SetText, to, txt) then to:SetText("") end
end

-- A death copy: a separate frame on UIParent (LOW strata) that looks like
-- plate p. The live plate frame goes straight back to its pool, so a death
-- cannot disturb the next plate.
local function makeCopy(p)
  local c = table.remove(copyPool) or newPlate()
  c.isCopy, c.inPool = true, false
  c.gen = c.gen + 1
  copiesOut = copiesOut + 1
  c:SetParent(UIParent)
  c:SetFrameStrata("LOW")
  c:ClearAllPoints()
  c:SetScale(1)
  copyText(p.name, c.name)
  copyText(p.hpText, c.hpText)
  copyText(p.pctText, c.pctText)
  applyBarText(c)
  applyBorder(c)
  c.border:SetVertexColor(p.border:GetVertexColor())
  if p.border:IsShown() then c.border:Show() else c.border:Hide() end
  c.borderOn = p.borderOn
  placeRim(c)
  c.level:SetText(p.level:GetText() or "")
  c.level:SetTextColor(p.level:GetTextColor())
  c.name:SetTextColor(1, 1, 1)
  local r, g, b = p.barR or 0.78, p.barG or 0.19, p.barB or 0.17
  c.barR, c.barG, c.barB = r, g, b
  gradient(c.mainTex, "VERTICAL", r * 0.62, g * 0.62, b * 0.62, 1, r, g, b, 1)
  if not p.secret and p.hp and p.hmax then
    c.secret, c.hmax, c.hp, c.gh, c.draining = false, p.hmax, p.hp, p.gh or p.hp, false
    c.holdUntil = p.holdUntil
    c.main:SetMinMaxValues(0, c.hmax)
    c.ghost:SetMinMaxValues(0, c.hmax)
    c.main:SetValue(c.hp)
    c.ghost:SetValue(c.gh)
  else
    c.secret = true
    local ok, mn, mx = pcall(p.main.GetMinMaxValues, p.main)
    if ok then
      pcall(c.main.SetMinMaxValues, c.main, mn, mx)
      pcall(c.ghost.SetMinMaxValues, c.ghost, mn, mx)
    end
    local okv, v = pcall(p.main.GetValue, p.main)
    if okv then pcall(c.main.SetValue, c.main, v) end
    local okg, gv = pcall(p.ghost.GetValue, p.ghost)
    if okg then pcall(c.ghost.SetValue, c.ghost, gv) end
  end
  c.guid, c.isTarget, c.isPetTarget = p.guid, p.isTarget, p.isPetTarget
  applyNameSize(c)
  c.lastHitT, c.band, c.removalT = p.lastHitT, p.band, p.removalT
  c.lx, c.ly, c.ls, c.posState = p.lx, p.ly, p.ls, p.posState
  c.alpha, c.targetAlpha = p.alpha, p.alpha
  c:SetAlpha(p.alpha)
  return c
end

-- Put copy c where plate p is: pinned to Blizzard's base plate frame at the
-- same spot as the living plate. On Forever a frame tied to a nameplate may
-- not be moved (SetMovable/StartMoving fail: "Can't move restricted frames"),
-- so there is no freezing; the base plate keeps its spot after Blizzard hides
-- it. Without a plate frame: the last saved screen position.
local function placeCopy(c, p)
  local plate = p.plateFrame
  if plate then
    local sc = plain(plate.GetEffectiveScale, plate)
    if type(sc) == "number" and sc > 0 then c:SetScale(sc * plateScale(c) / UIParent:GetEffectiveScale()) else c:SetScale(plateScale(c)) end
    c:ClearAllPoints()
    if pcall(c.SetPoint, c, "CENTER", plate, "CENTER", 0, p.anchorY or 0) then
      c.pinnedTo = plate
      return "pinned to the plate's spot"
    end
  end
  if c.lx then
    placeAtSaved(c)
    return SAVED
  end
  return nil
end

-- One frame later: a pinned copy that is off screen or away from the saved
-- position goes to the saved position (only when positions can be read).
local function checkCopy(c)
  if c.placed == SAVED or not c.lx then return end
  local gen = c.gen
  after(0, function()
    if c.gen ~= gen then return end
    local ok, x, y = pcall(c.GetCenter, c)
    if not ok or isSecret(x) or isSecret(y) then return end
    local bad = not x or not y
    if not bad then
      local sc, us = c:GetEffectiveScale(), UIParent:GetEffectiveScale()
      local px, py = x * sc, y * sc
      local sx, sy = c.lx * c.ls, c.ly * c.ls
      bad = px < 0 or py < 0 or px > UIParent:GetWidth() * us or py > UIParent:GetHeight() * us
        or math.abs(px - sx) > 40 or math.abs(py - sy) > 40
    end
    if bad then
      if c.pinnedTo and copyOn[c.pinnedTo] == c then copyOn[c.pinnedTo] = nil end
      c.pinnedTo = nil
      placeAtSaved(c)
      c.placed = SAVED .. " (the pinned copy was off)"
      diag("death copy moved to the saved position")
    end
  end)
end

-- Replace live plate p by a copy at the same spot. Whatever fails, p goes
-- back to its pool, so no stale frame stays on Blizzard's plate.
local function spawnCopy(p)
  remember(p)
  local okC, c = pcall(makeCopy, p)
  local placed
  if okC then
    local okP, res = pcall(placeCopy, c, p)
    if okP then placed = res else reportError("placing the death copy", res) end
  else
    reportError("making the death copy", c)
    c = nil
  end
  release(p)
  if not c then return nil end
  if not placed then
    release(c)
    return nil
  end
  c.placed = placed
  fixLevels(c)
  c:Show()
  if c.pinnedTo then copyOn[c.pinnedTo] = c end
  checkCopy(c)
  return c
end

local function shatter(p, gen)
  if p.gen ~= gen or not p.dying then return end
  p.barFlashG:Stop(); p.barFlashG:Play()
  for i = 1, SHARDS do
    local s = p.shards[i]
    s.g:Stop()
    s:ClearAllPoints()
    local x = 4 + random() * (BAR_W - 8)
    s:SetPoint("CENTER", p.bar, "LEFT", x, (random() - 0.5) * (BAR_H - 4))
    s:SetSize(4 + random() * 8, 2 + random() * 3)
    local d = 0.8 + random() * 0.3
    local dx = (x - BAR_W / 2) * 0.45 + (random() - 0.5) * 60
    local r = (random() - 0.5) * 540
    s.up:SetOffset(dx * 0.55, 16 + random() * 30)
    s.up:SetDuration(d * 0.4)
    s.t1:SetDegrees(r * 0.4)
    s.t1:SetDuration(d * 0.4)
    s.down:SetOffset(dx * 0.45, -64)
    s.down:SetDuration(d * 0.6)
    s.t2:SetDegrees(r * 0.6)
    s.t2:SetDuration(d * 0.6)
    s.fade:SetDuration(d * 0.6)
    s:Show()
    s.g:Play()
  end
  p.name:SetTextColor(0.54, 0.56, 0.6)
  p.level:Hide()
  p.skull:Show()
  p.pill:Hide()
  p.pill2:Hide()
  p.aggro:Hide()
  p.aggroL:Hide()
  p.aggroR:Hide()
  p.dbg:Hide()
  p.targetRim:Hide()
  after(0.35, function() if p.gen == gen and p.dying then p.deathG:Play() end end)
end

-- The death sequence on a copy (or on the preview plate): last silver drain,
-- flash, shards, fade. Never more than 4 s on screen.
local function runDeath(c, why, onScreen)
  if c.dying then return end
  c.dying, c.pending = true, nil
  local gen = c.gen
  after(4, function() if c.gen == gen and c.dying then release(c) end end)
  if not c.demo then
    after(0.1, function()
      if c.gen ~= gen then return end
      report(("kill seen (%s, %s): copy %s; plate position while alive %s; copy now at %s"):format(
        why or "?", onScreen and "plate still on screen" or "at plate removal", c.placed or "?",
        c.posState or "never checked", screenPos(c)))
    end)
  end
  if c.secret then
    pcall(c.main.SetValue, c.main, 0)
    c.hpText:SetText("0")
    c.pctText:SetText("0%")
    c.seq = (c.seq or 0) + 1
    local seq = c.seq
    after(HOLD * 0.6, function() if c.gen == gen and c.seq == seq then secretDrain(c, 0) end end)
    after(HOLD * 0.6 + DRAIN, function() shatter(c, gen) end)
  else
    if c.hp and c.hp > 0 then plainHealth(c, 0, c.hmax) end
    if c.gh and c.hp and c.gh > c.hp then
      c.onDrained = function() shatter(c, gen) end
      wake(c)
    else
      shatter(c, gen)
    end
  end
end

-- unit is given when the plate is still on screen; Blizzard's parts then stay
-- hidden until the game removes the plate.
local function startDeath(p, unit, why)
  if p.dying then return end
  if unit then active[unit] = nil end
  if not opts.deathFx then release(p) return end   -- death effect off: the plate just goes
  if p.demo then runDeath(p, why, true) return end
  local c = spawnCopy(p)
  if not c then
    report("kill seen (" .. (why or "?") .. "), but there is no place to show it: no death animation")
    return
  end
  runDeath(c, why, unit ~= nil)
end

------------------------------------------------------------------ range
local spellNames = {}
local function nameOf(id)
  local n = spellNames[id]
  if not n then
    n = plain(api("C_Spell.GetSpellName"), id) or plain(GetSpellInfo, id)
    if type(n) == "string" and n ~= "" then spellNames[id] = n else n = nil end
  end
  return n
end

-- Highest known rank, or nil if none is known.
local function knownId(ids)
  local f = IsPlayerSpell or IsSpellKnown or api("C_SpellBook.IsSpellKnown")
  if not f then return ids[1] end
  for i = #ids, 1, -1 do
    if plain(f, ids[i]) then return ids[i] end
  end
  return nil
end

-- Action buttons holding one of the range spells. Their range check is the one
-- that turns your buttons red; it works for the target only.
local actionSlots = nil
local function scanActions()
  actionSlots = { melee = {}, shoot = {} }
  if not GetActionInfo then return end
  local want = {}
  for kind, list in pairs({ melee = MELEE_SPELLS, shoot = SHOOT_SPELLS }) do
    for order, sp in ipairs(list) do
      for _, id in ipairs(sp.ids) do want[id] = { kind = kind, order = order, name = sp.name } end
    end
  end
  for slot = 1, 180 do
    local ok, typ, id = pcall(GetActionInfo, slot)
    if ok and not isSecret(typ) and not isSecret(id) and typ == "spell" and want[id] then
      local w = want[id]
      table.insert(actionSlots[w.kind], { slot = slot, order = w.order, label = w.name .. " button " .. slot })
    end
  end
  for _, list in pairs(actionSlots) do
    table.sort(list, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.slot < b.slot end)
  end
end

-- Range checks, in order of use. "target": for the target's plate (action
-- buttons first, then spells checked against "target"); "plate": for every
-- other plate (spells checked against its nameplate unit).
local candSets = nil

local function addCand(set, kind, key, src, arg)
  table.insert(set[kind], { key = key, src = src, arg = arg })
end

local function buildCands()
  if not actionSlots then scanActions() end
  candSets = { target = { melee = {}, shoot = {} }, plate = { melee = {}, shoot = {} } }
  for kind, list in pairs({ melee = MELEE_SPELLS, shoot = SHOOT_SPELLS }) do
    if ACTION_RANGE then
      for i, a in ipairs(actionSlots[kind]) do
        if i <= 3 then addCand(candSets.target, kind, a.label, "action", a.slot) end
      end
    end
    if RANGE then
      for _, sp in ipairs(list) do
        local id, n = knownId(sp.ids), nameOf(sp.ids[1])
        for _, tk in ipairs({ "target", "plate" }) do
          if id then addCand(candSets[tk], kind, sp.name .. " #" .. id .. " (" .. tk .. ")", "spell", id) end
          if n then addCand(candSets[tk], kind, sp.name .. " by name (" .. tk .. ")", "spell", n) end
        end
      end
    end
  end
end

-- true/false; nil (no answer); "secret", value
local function evalCand(c, unit)
  local ok, r
  if c.src == "action" then ok, r = pcall(ACTION_RANGE, c.arg) else ok, r = pcall(RANGE, c.arg, unit) end
  if not ok then return nil end
  if isSecret(r) then return "secret", r end
  if r == nil then return nil end
  return r == true or r == 1
end

-- Answer of the first check that answers.
local function check(list, unit)
  for _, c in ipairs(list) do
    local r, v = evalCand(c, unit)
    if r ~= nil then return r, v end
  end
  return nil
end

local function fadeTo(p, a)
  if p.targetAlpha ~= a then
    p.targetAlpha = a
    wake(p)
  end
end

-- The border shows the band's color; with no band to show there is no border.
local function borderColor(p, band)
  local b = band and BANDS[band]
  local on = (b and opts.rangeShow ~= "label") and true or false
  if on then
    p.border:SetVertexColor(b.r, b.g, b.b, 1)
    p.border:Show()
  else
    p.border:Hide()
  end
  if p.borderOn ~= on then
    p.borderOn = on
    placeRim(p)
  end
end

-- Show p.band on the border and/or the label (rangeShow setting); with
-- rangeTargetOnly, only on the target's plate (and the preview).
local function showBand(p)
  local band = p.band
  if opts.rangeTargetOnly and not p.isTarget and not p.demo then band = nil end
  p.pill2:Hide()
  if band and opts.rangeShow ~= "border" then
    setPill(p.pill, band)
    p.pill:SetAlpha(1)
    p.pill:Show()
  else
    p.pill:Hide()
  end
  borderColor(p, band)
  layoutName(p)
end

local function setBand(p, band)
  if p.band == band and not p.bandSecret then return end
  p.band, p.bandSecret = band, false
  showBand(p)
  fadeTo(p, (band == "out" or band == "far") and opts.fade or 1)
end

-- Range result hidden by the client: show "Auto Shot range" or "Can't shoot"
-- through SetAlphaFromBoolean, which takes the hidden value; no fading.
local function secretBand(p, value)
  local f1, f2 = p.pill, p.pill2
  if not f1.SetAlphaFromBoolean then
    p.band, p.bandSecret = nil, false
    f1:Hide(); f2:Hide()
    layoutName(p)
    fadeTo(p, 1)
    return
  end
  if not p.bandSecret then
    p.band, p.bandSecret = nil, true
    borderColor(p, nil)   -- a hidden answer can't color the border: the label shows it
    setPill(f1, "shoot")
    setPill(f2, "noshot")
    f1:Show(); f2:Show()
    layoutName(p)
    fadeTo(p, 1)
  end
  local ok1 = pcall(f1.SetAlphaFromBoolean, f1, value, 1, 0)
  local ok2 = pcall(f2.SetAlphaFromBoolean, f2, value, 0, 1)
  if not (ok1 and ok2) then f1:Hide(); f2:Hide() end
end

local function yn(v)
  if v == "secret" then return "hidden" elseif v == true then return "yes" elseif v == false then return "no" end
  return "-"
end

local function updateRange(p, unit)
  if p.dying then return end
  p.isPetTarget = plain(UnitIsUnit, unit, "pettarget") and true or false
  if not isHunter or not p.attackable then setBand(p, nil) return end
  if not candSets then buildCands() end
  local tok = p.isTarget and "target" or unit
  local s, sv, m
  if p.isTarget then
    s, sv = check(candSets.target.shoot, "target")
    m = check(candSets.target.melee, "target")
  end
  if s == nil then s, sv = check(candSets.plate.shoot, unit) end
  if m == nil then m = check(candSets.plate.melee, unit) end
  local near = plain(CheckInteractDistance, tok, 3)
  local i4 = plain(CheckInteractDistance, tok, 4)
  if debugOn then
    p.dbg:SetText(("melee %s   shot %s   10yd %s   28yd %s"):format(yn(m), yn(s), yn(near), yn(i4)))
  end
  if s == "secret" then secretBand(p, sv) return end
  if m == "secret" then m = false end
  local band
  if m == true then
    band = "melee"
  elseif s == true then
    band = "shoot"
  elseif s == false then
    -- can't shoot: within 28 yd that means closer than 8 yd (dead zone), beyond 28 yd farther than 35 yd
    local close = (m == nil) and "close" or "dead"
    if i4 == true or near == true then
      band = close
    elseif i4 == false then
      band = "out"
    elseif (p.band == "melee" or p.band == "dead" or p.band == "close") and inCombat() then
      band = close   -- interact check blocked in combat: stepping out of melee means the dead zone
    else
      band = "out"
    end
  else
    -- no shot check usable: fall back to the game's 28 yd interact distance
    if i4 == true then band = "within" elseif i4 == false then band = "far" else band = nil end
  end
  setBand(p, band)
end

------------------------------------------------------------------ unit info
-- Class color of an enemy player (classColors setting); nil for mobs, or
-- when the game hides the class.
local function classColor(unit)
  if not opts.classColors or not plain(UnitIsPlayer, unit) then return nil end
  local ok, _, cls = pcall(UnitClass, unit)
  if not ok or isSecret(cls) or type(cls) ~= "string" then return nil end
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
  if not c then
    local get = api("C_ClassColor.GetClassColor")
    if get then
      local okc, cc = pcall(get, cls)
      if okc then c = cc end
    end
  end
  if type(c) == "table" and type(c.r) == "number" and not isSecret(c.r) then return c.r, c.g, c.b end
  return nil
end

-- Bar color: an enemy player's class color (classColors setting); else red,
-- or with the reactionColors setting yellow for neutral and gray for tapped mobs.
local function colorBar(p, unit)
  local r, g, b = 0.78, 0.19, 0.17
  local cr, cg, cb = classColor(unit)
  if cr then
    r, g, b = cr, cg, cb
  elseif opts.reactionColors then
    if plain(UnitIsTapDenied, unit) then
      r, g, b = 0.5, 0.5, 0.5
    elseif plain(UnitReaction, unit, "player") == 4 then
      r, g, b = 0.85, 0.7, 0.15
    end
  end
  p.barR, p.barG, p.barB = r, g, b
  gradient(p.mainTex, "VERTICAL", r * 0.62, g * 0.62, b * 0.62, 1, r, g, b, 1)
end

local function setInfo(p, unit)
  local okn, name = pcall(UnitName, unit)
  if not okn or not pcall(p.name.SetText, p.name, name) then p.name:SetText("") end
  p.name:SetTextColor(1, 1, 1)
  local lv = plain(UnitLevel, unit)
  if type(lv) == "number" then
    if lv < 0 then
      p.level:SetText("??")
      p.level:SetTextColor(1, 0.1, 0.1)
    else
      p.level:SetText(tostring(lv))
      local c = plain(GetCreatureDifficultyColor, lv) or plain(GetQuestDifficultyColor, lv)
      if type(c) == "table" and type(c.r) == "number" then p.level:SetTextColor(c.r, c.g, c.b)
      else p.level:SetTextColor(1, 0.82, 0) end
    end
  else
    p.level:SetText("")
  end
  colorBar(p, unit)
  layoutName(p)
end

-- Aggro: side lines or the "!" box (aggroStyle setting) while the mob
-- targets you. A hidden answer from the game goes to them through
-- SetAlphaFromBoolean.
local function updateAggro(p, unit)
  local on, off
  if opts.aggroStyle == "lines" then on, off = { p.aggroL, p.aggroR }, { p.aggro }
  elseif opts.aggroStyle == "box" then on, off = { p.aggro }, { p.aggroL, p.aggroR }
  else on, off = {}, { p.aggro, p.aggroL, p.aggroR } end
  for _, f in ipairs(off) do f:Hide() end
  if p.dying or not unit then
    for _, f in ipairs(on) do f:Hide() end
    return
  end
  if #on == 0 then return end
  local ok, v = pcall(UnitIsUnit, unit .. "target", "player")
  for _, m in ipairs(on) do
    if not ok then
      m:Hide()
    elseif isSecret(v) then
      m:Show()
      if not pcall(m.SetAlphaFromBoolean, m, v, 1, 0) then m:Hide() end
    elseif v then
      m:SetAlpha(1)
      m:Show()
    else
      m:Hide()
    end
  end
end

local function updateTarget(p, unit)
  local was = p.isTarget
  p.isTarget = plain(UnitIsUnit, unit, "target") and true or false
  if not p.dying and p.isTarget then p.targetRim:Show() else p.targetRim:Hide() end
  if was ~= p.isTarget and not p.dying then
    applyNameSize(p)
    setPlateScale(p)
  end
  if was ~= p.isTarget and opts.rangeTargetOnly and not p.dying and not p.bandSecret and p.band ~= "init" then showBand(p) end
end

------------------------------------------------------------------ nameplate events
local function onAdded(unit)
  if not enabled or not isPlateUnit(unit) then return end
  if active[unit] then release(active[unit]); active[unit] = nil end
  restoreUnit(unit)
  local getPlate = api("C_NamePlate.GetNamePlateForUnit")
  if not getPlate then return end
  local ok, plate = pcall(getPlate, unit, issecure and issecure() or false)
  if not ok or not plate then return end
  if plate.IsForbidden and plate:IsForbidden() then return end
  local old = copyOn[plate]   -- Blizzard reuses this plate: its death copy must not jump to the new mob
  if old then
    copyOn[plate] = nil
    release(old)
  end
  if not attackable(unit) or isDead(unit) then return end

  local p = acquire()
  p.unit, p.attackable = unit, true
  local guid = plain(UnitGUID, unit)
  p.guid = type(guid) == "string" and guid or nil
  p:SetParent(plate)
  -- The game dims its plate frames (not targeted, far, behind walls). Ours
  -- ignore that; only the "Opacity out of range" setting fades them (1.3.1).
  pcall(p.SetIgnoreParentAlpha, p, true)
  pcall(p.SetFrameStrata, p, plate:GetFrameStrata())
  p.isTarget = plain(UnitIsUnit, unit, "target") and true or false
  p:SetScale(plateScale(p))
  p.pill:SetScale(opts.labelSize)
  p.pill2:SetScale(opts.labelSize)
  p:ClearAllPoints()
  -- hide all of Blizzard's plate: its UnitFrame, or every other part of the plate
  local list = {}
  local uf = plate.UnitFrame
  if type(uf) == "table" and uf ~= p then
    hideRegion(uf, list)
    local keep = {}
    for _, k in ipairs(KEEP) do
      if not k.opt or opts[k.opt] then
        local f = showPart(unit, uf, k.field)
        if f then keep[f] = true end
      end
    end
    hideAlphaIgnorers(uf, list, 1, keep)
  else
    hideParts(plate, p, list)
  end
  p.hideAll = not (type(uf) == "table" and uf ~= p)
  p:SetPoint("CENTER", plate, "CENTER", 0, NAME_H / 2)
  p.anchorTo, p.anchorY, p.plateFrame = plate, NAME_H / 2, plate
  blizz[unit] = list
  active[unit] = p
  fixLevels(p)
  raiseKept(p, unit)
  setInfo(p, unit)
  applyBarText(p)
  applyBorder(p)
  applyNameSize(p)
  updateHealth(p, unit, true)
  if debugOn then p.dbg:Show() end
  updateTarget(p, unit)
  p.band = "init"
  updateRange(p, unit)
  updateAggro(p, unit)
  p.alpha = p.targetAlpha
  p:SetAlpha(p.alpha)
  ticking[p] = nil
  updateTarget(p, unit)
  p:Show()
  remember(p)
end

local function onRemoved(unit)
  if not isPlateUnit(unit) then return end
  local t = now()
  removedAt[t] = (removedAt[t] or 0) + 1
  for k in pairs(removedAt) do if t - k > 2 then removedAt[k] = nil end end
  local p = active[unit]
  if p and not opts.deathFx then   -- death effect off: no copy, no waiting
    active[unit] = nil
    release(p)
    p = nil
  end
  if p then
    active[unit] = nil
    p.removalT = t
    local why = deathEvidence(p, unit, false)
    if why then
      diag(unit .. " removed: dead (" .. why .. ")")
      startDeath(p, nil, why)
    else
      -- the death flag can come just after the removal: a copy waits 0.15 s
      local c = spawnCopy(p)
      if not c then
        report("a mob lost its plate and there is no place to show a copy")
      else
        c.pending = true
        local gen = c.gen
        after(GRACE, function()
          if c.gen ~= gen or not c.pending then return end
          c.pending = nil
          local late = deathEvidence(c, nil, true)
          if late then
            diag(unit .. " removed: dead (" .. late .. ", seen " .. GRACE .. " s later)")
            runDeath(c, late, false)
          else
            local age = c.lastHitT and (now() - c.lastHitT)
            if age and age <= GUESS_HIT_AGE then
              local reason = ((removedAt[c.removalT or -1] or 0) >= MASS_REMOVAL) and "many plates vanished at once"
                or (c.band == "out") and "it was out of range" or "no sign of death"
              report(("a mob hit %.1f s ago lost its plate; counted as alive (%s): no death animation"):format(age, reason))
            else
              diag(unit .. " removed: alive")
            end
            release(c)
          end
        end)
      end
    end
  end
  restoreUnit(unit)
end

local function onHealth(unit)
  local p = active[unit]
  if not p then return end
  updateHealth(p, unit, false)
  local why = deathEvidence(p, unit)
  if why then
    diag(unit .. ": dead (" .. why .. ")")
    startDeath(p, unit, why)
  end
end

-- UNIT_FACTION / UNIT_FLAGS. A dying mob can stop being attackable here, so
-- look for death first.
local function onFaction(unit)
  if not isPlateUnit(unit) then return end
  local p = active[unit]
  if p then
    local why = deathEvidence(p, unit)
    if why then
      diag(unit .. ": dead (" .. why .. ", flags)")
      startDeath(p, unit, why)
    elseif attackable(unit) then
      setInfo(p, unit)
    else
      active[unit] = nil
      release(p)
      restoreUnit(unit)
    end
  elseif enabled and not blizz[unit] and attackable(unit) then
    onAdded(unit)
  end
end

-- The unit of a Blizzard plate (nameplate1, nameplate2, ...). Build 71139
-- gives no readable namePlateUnitToken on the plate (1.9.0 probe), so the
-- nameplate1-40 units are asked for their plate as well (1.9.1).
local MAX_PLATE_UNITS = 40
local function plateUnit(plate)
  if type(plate) ~= "table" then return nil, "no plate" end
  local tok = plate.namePlateUnitToken
  if isPlateUnit(tok) then return tok, "the plate's field" end
  local uf = plate.UnitFrame
  tok = type(uf) == "table" and uf.unit or nil
  if isPlateUnit(tok) then return tok, "Blizzard's unit frame" end
  local getPlate = api("C_NamePlate.GetNamePlateForUnit")
  if getPlate then
    for i = 1, MAX_PLATE_UNITS do
      local u = "nameplate" .. i
      local ok, pl = pcall(getPlate, u, issecure and issecure() or false)
      if ok and pl ~= nil and not isSecret(pl) and pl == plate then return u, "the plate list" end
    end
  end
  return nil, "not found"
end

-- Plates already on screen (login, reload, /hplates on).
local function scanPlates()
  local getAll = api("C_NamePlate.GetNamePlates")
  if getAll then
    local ok, list = pcall(getAll, issecure and issecure() or false)
    if ok and type(list) == "table" then
      for _, plate in ipairs(list) do
        local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        if isPlateUnit(unit) and not active[unit] then onAdded(unit) end
      end
    end
  end
  local getPlate = api("C_NamePlate.GetNamePlateForUnit")
  if not getPlate then return end
  for i = 1, MAX_PLATE_UNITS do   -- 1.9.1: without the plate's field
    local unit = "nameplate" .. i
    if not active[unit] then
      local ok, plate = pcall(getPlate, unit, issecure and issecure() or false)
      if ok and plate ~= nil and not isSecret(plate) then onAdded(unit) end
    end
  end
end

local function disableAll()
  enabled = false
  for unit, p in pairs(active) do
    active[unit] = nil
    release(p)
  end
  for unit in pairs(blizz) do restoreUnit(unit) end
end

------------------------------------------------------------------ preview: /hplates test
local DEMO_MAX = 1500
local DEMO_BANDS = { "shoot", "shoot", "dead", "melee", "dead", "shoot", "out", "out", "shoot" }
local demo = nil

local function demoSpawn()
  if not demo then return end
  local p = acquire()
  p.demo, p.attackable = true, true
  p:SetParent(UIParent)
  p:ClearAllPoints()
  p:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
  p:SetScale(1.3 * plateScale(p))
  p.pill:SetScale(opts.labelSize)
  p.pill2:SetScale(opts.labelSize)
  applyBarText(p)
  applyBorder(p)
  applyNameSize(p)
  fixLevels(p)
  p.name:SetText("Training Boar")
  p.name:SetTextColor(1, 1, 1)
  p.level:SetText("5")
  p.level:SetTextColor(1, 0.82, 0)
  p.barR, p.barG, p.barB = 0.78, 0.19, 0.17
  gradient(p.mainTex, "VERTICAL", 0.48, 0.12, 0.11, 1, 0.78, 0.19, 0.17, 1)
  p.alpha, p.targetAlpha = 1, 1
  p:SetAlpha(1)
  demo.p, demo.gen, demo.hp, demo.step = p, p.gen, DEMO_MAX, 0
  if demo.secret then secretHealth(p, DEMO_MAX, DEMO_MAX, true, nil) else plainHealth(p, DEMO_MAX, DEMO_MAX, true) end
  setText(p, DEMO_MAX, DEMO_MAX)
  p.band = "init"
  setBand(p, "shoot")
  p.alpha = p.targetAlpha
  p:SetAlpha(p.alpha)
  p:Show()
end

local demoHit
demoHit = function(d)
  if demo ~= d or not d.p or d.p.gen ~= d.gen then return end
  local p = demo.p
  demo.step = demo.step + 1
  local dmg = random(90, 520)
  demo.hp = mmax(0, demo.hp - dmg)
  if demo.secret then
    secretHealth(p, demo.hp, DEMO_MAX, false, nil)
    setText(p, demo.hp, DEMO_MAX)
  else
    plainHealth(p, demo.hp, DEMO_MAX)
  end
  setBand(p, DEMO_BANDS[(demo.step - 1) % #DEMO_BANDS + 1])
  if demo.hp > 0 then
    after(0.8, function() demoHit(d) end)
    return
  end
  startDeath(p, nil)
  demo.round = demo.round + 1
  after(2.6, function()
    if demo ~= d then return end
    if d.round < 3 then
      demoSpawn()
      after(0.8, function() demoHit(d) end)
    else
      demo = nil
      say("preview finished.")
    end
  end)
end

local function demoStop()
  if demo and demo.p and demo.p.gen == demo.gen and not demo.p.dying then release(demo.p) end
  demo = nil
end

local function demoStart(secret)
  demoStop()
  local d = { round = 0, secret = secret }
  demo = d
  demoSpawn()
  after(0.8, function() demoHit(d) end)
  say("preview: 3 boars, one hit every 0.8 s" .. (secret and ", using the hidden-health code path" or "") .. ". /hplates test again stops it.")
end

------------------------------------------------------------------ /hplates probe
-- In a do block: the file's main chunk is at Lua 5.1's limit of 200 local
-- variables (1.12.0); only probe is needed outside.
local probe
do
local function yesno(v) return v and "yes" or "no" end

-- Debuffs: what the client gives addons (fields plain, hidden or missing).
-- Collected for the debuff feature; nothing is drawn yet.
local AURA_FIELDS = { "name", "icon", "applications", "duration", "expirationTime", "spellId",
  "sourceUnit", "isFromPlayerOrPlayerPet", "auraInstanceID", "dispelName" }

local function auraValue(v)
  if isSecret(v) then return "hidden" end
  if v == nil then return "-" end
  local s = tostring(v)
  if #s > 24 then s = s:sub(1, 24) end
  return s
end

local function describeAuras(unit, filter, maxN)
  local get = api("C_UnitAuras.GetAuraDataByIndex")
  if not get then return { "C_UnitAuras.GetAuraDataByIndex missing" } end
  local out = {}
  for i = 1, maxN do
    local ok, a = pcall(get, unit, i, filter)
    if not ok then out[#out + 1] = ("#%d error: %s"):format(i, tostring(a)) break end
    if isSecret(a) then out[#out + 1] = ("#%d: the whole aura is hidden"):format(i) break end
    if type(a) ~= "table" then break end
    local parts = {}
    for _, k in ipairs(AURA_FIELDS) do
      local okf, v = pcall(function() return a[k] end)
      parts[#parts + 1] = k .. "=" .. (okf and auraValue(v) or "error")
    end
    local gd = api("C_UnitAuras.GetAuraDuration")
    local id = a.auraInstanceID
    if gd and id ~= nil and not isSecret(id) then
      local okd, d = pcall(gd, unit, id)
      parts[#parts + 1] = "GetAuraDuration=" .. (okd and (isSecret(d) and "hidden" or type(d)) or "error")
    end
    out[#out + 1] = ("#%d %s"):format(i, table.concat(parts, " "))
  end
  if #out == 0 then out[1] = "none" end
  return out
end

local function countShown(f, depth)
  if depth <= 0 or type(f) ~= "table" or not f.GetChildren then return 0 end
  local n = 0
  for _, c in ipairs({ f:GetChildren() }) do
    local ok, s = pcall(c.IsShown, c)
    if ok and s == true then n = n + 1 + countShown(c, depth - 1) end
  end
  return n
end

local function show(fn, ...)
  if not fn then return "missing" end
  local ok, v = pcall(fn, ...)
  if not ok then return "error" end
  if isSecret(v) then return "hidden" end
  return tostring(v)
end

local win = nil
local function buildWindow()
  local f = CreateFrame("Frame", "HunterPlatesProbeFrame", UIParent)
  f:SetSize(640, 420)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  local bg = solid(f, "BACKGROUND", 0, 0.05, 0.05, 0.07, 0.95)
  bg:SetAllPoints(f)
  local top = solid(f, "BORDER", 0, 0.18, 0.18, 0.24, 1)
  top:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  top:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  top:SetHeight(26)
  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -7)
  title:SetText("HunterPlates probe - the text is selected: press Ctrl+C to copy it")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", 3, 3)
  close:SetScript("OnClick", function() f:Hide() end)   -- the template's own click did not close it (1.2.0 in game)
  local sf = CreateFrame("ScrollFrame", "HunterPlatesProbeScroll", f, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -34)
  sf:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -32, 12)
  local box = CreateFrame("EditBox", "HunterPlatesProbeText", sf)
  box:SetMultiLine(true)
  box:SetAutoFocus(false)
  box:SetFontObject(ChatFontNormal)
  box:SetWidth(590)
  box:SetHeight(100)
  box:SetMaxLetters(0)
  box:SetTextInsets(2, 2, 2, 2)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus(); f:Hide() end)
  box:SetScript("OnTextChanged", function(self, userInput)   -- read-only
    if userInput and self.fixedText then self:SetText(self.fixedText); self:HighlightText() end
  end)
  sf:SetScrollChild(box)
  f.box = box
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "HunterPlatesProbeFrame") end
  f:Hide()
  return f
end

local function showText(text)
  if not win then
    local ok, f = pcall(buildWindow)
    if ok then win = f end
  end
  if not win then
    for line in (text .. "\n"):gmatch("(.-)\n") do say(line) end
    return
  end
  win.box.fixedText = text
  win.box:SetText(text)
  win:Show()
  win.box:SetFocus()
  win.box:HighlightText()
end

function probe()   -- the local declared above the block
  local L = {}
  local function add(line) L[#L + 1] = line end
  local _, build, _, toc = GetBuildInfo()
  local n = 0
  for _ in pairs(active) do n = n + 1 end
  add(("HunterPlates 1.13.0 probe: build %s, interface %s, in combat %s, hunter %s, plates shown %d"):format(
    tostring(build), tostring(toc), yesno(inCombat()), yesno(isHunter), n))
  add(("death copies on screen %d, Lua errors this session %d"):format(copiesOut, errorsSeen))
  add(("settings: plate size %d%% (your target %d%%), name size %d pt (your target %d pt), level size %d pt (your target %d pt), cast bar length %d%%, width %d%%, text %d%%, range on %s, target only %s, border %d px, range label %d%%, opacity out of range %d%%, bar text %s, numbers %s, damage effect %s, death effect %s, debuffs %s, cast bar %s, neutral/tapped colors %s, class colors %s, aggro %s; game menu entry %s; minimap button %s"):format(
    floor(opts.size * 100 + 0.5), floor(opts.sizeTarget * 100 + 0.5), opts.nameSize, opts.nameSizeTarget, opts.levelSize, opts.levelSizeTarget,
    floor(opts.castBarLength * 100 + 0.5), floor(opts.castBarWidth * 100 + 0.5), floor(opts.castBarText * 100 + 0.5), opts.rangeShow, opts.rangeTargetOnly and "on" or "off", opts.borderSize, floor(opts.labelSize * 100 + 0.5), floor(opts.fade * 100 + 0.5),
    opts.hpText, opts.numFormat, opts.damageStyle, opts.deathFx and "on" or "off",
    opts.debuffs and "on" or "off", opts.castBar and "on" or "off", opts.reactionColors and "on" or "off", opts.classColors and "on" or "off", opts.aggroStyle, tostring(gameMenu),
    opts.minimapButton and (mmButton and ("on, at %d degrees"):format(floor(mmAngle() + 0.5)) or "on, not made") or "off"))
  local t = UIParent:CreateTexture()
  add(("APIs: issecretvalue %s, GetNamePlateForUnit %s, C_Spell.IsSpellInRange %s, IsSpellInRange %s, CheckInteractDistance %s, IsPlayerSpell %s"):format(
    yesno(issecretvalue), yesno(api("C_NamePlate.GetNamePlateForUnit")), yesno(api("C_Spell.IsSpellInRange")),
    yesno(IsSpellInRange), yesno(CheckInteractDistance), yesno(IsPlayerSpell)))
  add(("APIs: UnitHealthPercent %s, CurveConstants %s, AbbreviateNumbers %s, StatusBar easing %s, SetAlphaFromBoolean %s, clipping %s"):format(
    yesno(UnitHealthPercent), yesno(api("CurveConstants.ScaleTo100")), yesno(AbbreviateNumbers), yesno(INTERP),
    yesno(t.SetAlphaFromBoolean), yesno(UIParent.SetClipsChildren)))
  local gc = api("C_CVar.GetCVar") or GetCVar
  local cv = {}
  for _, k in ipairs({ "nameplateMinAlpha", "nameplateMaxAlpha", "nameplateSelectedAlpha", "nameplateNotSelectedAlpha", "nameplateOccludedAlphaMult" }) do
    cv[#cv + 1] = k .. " " .. tostring(plain(gc, k))
  end
  add("the game's plate transparency settings: " .. table.concat(cv, ", "))
  local hasT = plain(UnitExists, "target")
  if not candSets then buildCands() end
  local abl = {}
  for _, kind in ipairs({ "melee", "shoot" }) do
    for _, a in ipairs(actionSlots[kind]) do abl[#abl + 1] = a.label end
  end
  add("action bars: " .. (#abl > 0 and table.concat(abl, ", ") or "no range spell found on the action bars")
    .. (ACTION_RANGE and "" or " (client has no action range check)"))
  local tplate = hasT and plain(api("C_NamePlate.GetNamePlateForUnit"), "target", issecure and issecure() or false)
  local ptok, psrc = plateUnit(tplate)
  if not ptok and tplate then
    for u, p in pairs(active) do
      if p.isTarget then ptok, psrc = u, "HunterPlates' target mark" end
    end
  end
  add("range checks in order of use, with their answer for the current target:")
  for _, tk in ipairs({ "target", "plate" }) do
    add(tk == "target" and " for the target's plate:" or " for other plates:")
    for _, kind in ipairs({ "melee", "shoot" }) do
      for _, c in ipairs(candSets[tk][kind]) do
        local tok = (tk == "target") and "target" or ptok
        local ans = (hasT and tok) and yn((evalCand(c, tok))) or "-"
        add(("  %s %s: answer %s"):format(kind, c.key, ans))
      end
    end
  end
  if hasT then
    add(("target: health %s / %s, dead %s, attackable %s, GUID %s"):format(show(UnitHealth, "target"),
      show(UnitHealthMax, "target"), show(UnitIsDead, "target"), show(UnitCanAttack, "player", "target"),
      (plain(UnitGUID, "target") and "readable") or "not readable"))
    add("the target's plate unit: " .. (ptok and ("%s (from %s)"):format(ptok, psrc) or ("not found (" .. tostring(psrc) .. ")")))
    add("the target is targeting you: " .. show(UnitIsUnit, "targettarget", "player"))
    add(("the target's cast: UnitCastingInfo %s, UnitChannelInfo %s"):format(show(UnitCastingInfo, "target"), show(UnitChannelInfo, "target")))
    add(("target interact distance: 1 %s, 2 %s, 3 %s, 4 %s"):format(show(CheckInteractDistance, "target", 1),
      show(CheckInteractDistance, "target", 2), show(CheckInteractDistance, "target", 3), show(CheckInteractDistance, "target", 4)))
    local plate = plain(api("C_NamePlate.GetNamePlateForUnit"), "target", issecure and issecure() or false)
    if plate then
      local uf = plate.UnitFrame
      if type(uf) ~= "table" then uf = nil end
      add(("target plate: UnitFrame %s, HealthBarsContainer %s, healthBar %s, name %s, castBar %s"):format(yesno(uf),
        yesno(uf and uf.HealthBarsContainer), yesno(uf and uf.healthBar), yesno(uf and uf.name), yesno(uf and (uf.castBar or uf.CastBar))))
      local keys = {}
      if type(uf) == "table" then
        for k, v in pairs(uf) do
          if type(k) == "string" and type(v) == "table" and v.GetObjectType then keys[#keys + 1] = k end
        end
        table.sort(keys)
      end
      if #keys > 0 then add("UnitFrame parts: " .. table.concat(keys, ", ", 1, mmin(#keys, 40))) end
      local nk = select("#", plate:GetChildren())
      local hidden, still = 0, 0
      for r in pairs(hiddenSet) do
        hidden = hidden + 1
        local okV, vis = pcall(r.IsVisible, r)
        local okA, ea = pcall(r.GetEffectiveAlpha, r)
        if okV and okA and not isSecret(vis) and not isSecret(ea) and vis and ea > 0 then still = still + 1 end
      end
      add(("Blizzard parts hidden by HunterPlates (all plates): %d, still showing: %d; target plate has %d child frames"):format(hidden, still, nk))
      local af = uf and uf.AurasFrame
      local okIA, ignA = false, nil
      local okAA, alA = false, nil
      if type(af) == "table" then
        okIA, ignA = pcall(af.IsIgnoringParentAlpha, af)
        okAA, alA = pcall(af.GetAlpha, af)
      end
      local function num(v)
        if isSecret(v) then return "hidden" end
        if type(v) == "number" then return ("%.1f"):format(v) end
        return tostring(v)
      end
      local function who(f)
        if type(f) ~= "table" then return tostring(f) end
        if f == uf then return "UnitFrame" end
        if uf and f == uf.healthBar then return "healthBar" end
        if uf and f == uf.HealthBarsContainer then return "HealthBarsContainer" end
        if uf and f == uf.name then return "name" end
        if f == plate then return "the plate" end
        local okN, n = pcall(f.GetName, f)
        return (okN and type(n) == "string") and n or "another frame"
      end
      local hb = uf and (uf.healthBar or uf.HealthBarsContainer)
      local okH, hw, hh = false, nil, nil
      if type(hb) == "table" then okH, hw, hh = pcall(hb.GetSize, hb) end
      local ourG = ptok and active[ptok]
      local function geometry(label, f)
        local pts = {}
        for i = 1, 2 do
          local okP, pt, rel, rp, x, y = pcall(f.GetPoint, f, i)
          if okP and pt then pts[#pts + 1] = ("%s to %s %s %s,%s"):format(tostring(pt), who(rel), tostring(rp), num(x), num(y)) end
        end
        local okW, w, h = pcall(f.GetSize, f)
        local okLv, lv = pcall(f.GetFrameLevel, f)
        local okSc, sc = pcall(f.GetScale, f)
        local cbl = ""
        if type(f.castBar) == "table" then
          local okB, bl = pcall(f.castBar.GetFrameLevel, f.castBar)
          cbl = "; the cast bar's own level " .. ((okB and plainNum(bl)) and tostring(bl) or "?")
        end
        add(("%s geometry: size %s x %s; points %s; Blizzard health bar %s x %s; frame level %s (HunterPlates plate %s); scale %s%s"):format(label,
          okW and num(w) or "?", okW and num(h) or "?", #pts > 0 and table.concat(pts, "; ") or "none",
          okH and num(hw) or "?", okH and num(hh) or "?", okLv and num(lv) or "?", ourG and tostring(ourG:GetFrameLevel()) or "-",
          (okSc and not isSecret(sc) and type(sc) == "number") and ("%.2f"):format(sc) or "?", cbl))
      end
      local function state(label, field, f)
        local okI, ign, okAl, al = false, nil, false, nil
        if type(f) == "table" then
          okI, ign = pcall(f.IsIgnoringParentAlpha, f)
          okAl, al = pcall(f.GetAlpha, f)
        end
        add(("Blizzard's %s on the target plate: %s %s, shown parts %d, ignores its parent's transparency %s, alpha %s"):format(
          label, field, yesno(type(f) == "table"), type(f) == "table" and countShown(f, 3) or 0,
          (okI and not isSecret(ign)) and yesno(ign) or "?", (okAl and not isSecret(al)) and ("%.2f"):format(al) or "?"))
      end
      if type(af) == "table" then geometry("debuff frame", af) end
      local cbc = uf and uf.CastBarsContainer
      if type(cbc) == "table" then geometry("cast bar", cbc) end
      state("cast bar", "CastBarsContainer", cbc)
      local rtf = uf and uf.RaidTargetFrame
      if type(rtf) == "table" then geometry("raid icon", rtf) end
      state("raid icon", "RaidTargetFrame", rtf)
      add("the target's raid mark: " .. show(GetRaidTargetIndex, "target"))
      add(("Blizzard's debuff frame on the target plate: AurasFrame %s, shown parts %d, ignores its parent's transparency %s, alpha %s"):format(
        yesno(type(af) == "table"), type(af) == "table" and countShown(af, 3) or 0,
        (okIA and not isSecret(ignA)) and yesno(ignA) or "?", (okAA and not isSecret(alA)) and ("%.2f"):format(alA) or "?"))
      local okA, ba = pcall(plate.GetAlpha, plate)
      local ourT = ptok and active[ptok]
      local okI, ign = false, nil
      if ourT then okI, ign = pcall(ourT.IsIgnoringParentAlpha, ourT) end
      add(("target plate transparency: the game's plate %s, HunterPlates plate ignores it %s"):format(
        (okA and not isSecret(ba)) and ("%.2f"):format(ba) or "?", (okI and not isSecret(ign)) and yesno(ign) or "?"))
      add("target plate position: " .. screenPos(plate))
      local ourP = ptok and active[ptok]
      add("HunterPlates plate position: " .. (ourP and (screenPos(ourP) .. (", scale %.2f"):format(ourP:GetScale())) or "no HunterPlates plate on the target"))
    else
      add("no nameplate found for the target")
    end
  else
    add("no target: target a mob and run /hplates probe again for unit values")
  end
  add(("debuff APIs: GetAuraDataByIndex %s, GetUnitAuras %s, GetAuraDuration %s, GetAuraDataByAuraInstanceID %s, UnitAura %s, UnitDebuff %s, AuraUtil.ForEachAura %s"):format(
    yesno(api("C_UnitAuras.GetAuraDataByIndex")), yesno(api("C_UnitAuras.GetUnitAuras")), yesno(api("C_UnitAuras.GetAuraDuration")),
    yesno(api("C_UnitAuras.GetAuraDataByAuraInstanceID")), yesno(UnitAura), yesno(UnitDebuff), yesno(api("AuraUtil.ForEachAura"))))
  if hasT and inCombat() then
    add("debuffs on the target: not read in combat (build 71139: the game blocks addons from reading them)")
  elseif hasT then
    for _, f in ipairs({ { "HARMFUL|PLAYER", "yours" }, { "HARMFUL", "all" } }) do
      for _, line in ipairs(describeAuras("target", f[1], 6)) do add(("debuffs on the target (%s): %s"):format(f[2], line)) end
    end
  end
  add("recent notes (seconds since game start):")
  if #diagLog == 0 then add("  none") end
  for _, l in ipairs(diagLog) do add("  " .. l) end
  showText(table.concat(L, "\n"))
end
end   -- /hplates probe

------------------------------------------------------------------ /hplates options
-- Resize the plates on screen (plate size settings).
local function applySize()
  for _, p in pairs(active) do
    local ok, err = pcall(setPlateScale, p)
    if not ok then reportError("resizing a plate", err) end
  end
  if demo and demo.p and not demo.p.dying then demo.p:SetScale(1.3 * plateScale(demo.p)) end
end

-- A kept Blizzard part (debuffs, cast bar) turned on or off on every plate.
local function applyKeep(field, opt)
  for unit, p in pairs(active) do
    local ok, err = pcall(function()
      local uf = p.plateFrame and p.plateFrame.UnitFrame
      if p.hideAll or type(uf) ~= "table" then return end
      if opts[opt] then
        showPart(unit, uf, field)
        raiseKept(p, unit)
      else
        hidePart(unit, field)
        -- hide it again if it ignores its parent by itself; the other kept part stays
        if blizz[unit] then hideAlphaIgnorers(uf, blizz[unit], 1, keptSet(unit)) end
      end
    end)
    if not ok then reportError("applying a setting", err) end
  end
end

-- fn(p, unit) on every plate on screen and the preview plate (unit nil).
local function eachPlate(fn)
  for unit, p in pairs(active) do
    local ok, err = pcall(fn, p, unit)
    if not ok then reportError("applying a setting", err) end
  end
  if demo and demo.p and not demo.p.dying then
    local ok, err = pcall(fn, demo.p, nil)
    if not ok then reportError("applying a setting", err) end
  end
end

local APPLY = {
  size = applySize,
  sizeTarget = applySize,
  levelSize = function() eachPlate(applyNameSize) end,
  levelSizeTarget = function() eachPlate(applyNameSize) end,
  castBarLength = function()
    for unit, p in pairs(active) do
      local ok, err = pcall(raiseKept, p, unit)
      if not ok then reportError("applying a setting", err) end
    end
  end,
  labelSize = function() eachPlate(function(p) p.pill:SetScale(opts.labelSize); p.pill2:SetScale(opts.labelSize) end) end,
  fade = function() eachPlate(function(p) if p.band == "out" or p.band == "far" then fadeTo(p, opts.fade) end end) end,
  reactionColors = function() eachPlate(function(p, unit) if unit then colorBar(p, unit) end end) end,
  classColors = function() eachPlate(function(p, unit) if unit then colorBar(p, unit) end end) end,
  rangeShow = function() eachPlate(function(p) if not p.bandSecret and p.band ~= "init" then showBand(p) end end) end,
  rangeTargetOnly = function() eachPlate(function(p) if not p.bandSecret and p.band ~= "init" then showBand(p) end end) end,
  hpText = function() eachPlate(applyBarText) end,
  debuffs = function() applyKeep("AurasFrame", "debuffs") end,
  castBar = function() applyKeep("CastBarsContainer", "castBar") end,
  borderSize = function() eachPlate(applyBorder) end,
  nameSize = function() eachPlate(applyNameSize) end,
  nameSizeTarget = function() eachPlate(applyNameSize) end,
  minimapButton = function() applyMinimapButton() end,
  aggroStyle = function() eachPlate(function(p, unit) updateAggro(p, unit); layoutName(p) end) end,
  numFormat = function() eachPlate(function(p) if not p.secret and p.hp and p.hmax then setText(p, p.hp, p.hmax) end end) end,
}

local function fmtOption(o, v)
  if o.percent then return ("%d%%"):format(floor(v * 100 + 0.5)) end
  if o.unit then return ("%g %s"):format(v, o.unit) end
  return ("%g"):format(v)
end

APPLY.castBarWidth, APPLY.castBarText = APPLY.castBarLength, APPLY.castBarLength

local optWin = nil

local function sliderRow(f, o, y)
  local label = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  label:SetPoint("TOPLEFT", f, "TOPLEFT", 14, y)
  label:SetText(o.label)
  local val = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  val:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, y)
  local sl = CreateFrame("Slider", nil, f)
  sl:SetOrientation("HORIZONTAL")
  sl:SetSize(260, 16)
  sl:SetPoint("TOPLEFT", f, "TOPLEFT", 14, y - 18)
  sl:SetMinMaxValues(o.min, o.max)
  sl:SetValueStep(o.step)
  if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
  sl:EnableMouse(true)
  local track = solid(sl, "BACKGROUND", 0, 0.3, 0.3, 0.36, 1)
  track:SetPoint("LEFT", sl, "LEFT", 0, 0)
  track:SetPoint("RIGHT", sl, "RIGHT", 0, 0)
  track:SetHeight(4)
  local thumb = sl:CreateTexture(nil, "OVERLAY")
  thumb:SetTexture(WHITE)
  thumb:SetVertexColor(0.79, 0.81, 0.84, 1)
  thumb:SetSize(10, 16)
  sl:SetThumbTexture(thumb)
  local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  reset:SetSize(62, 20)
  reset:SetPoint("LEFT", sl, "RIGHT", 8, 0)
  reset:SetText("Reset")
  sl:SetScript("OnValueChanged", function(_, v)
    local ok, err = pcall(function()
      v = floor(v / o.step + 0.5) * o.step
      v = floor(mmin(o.max, mmax(o.min, v)) * 100 + 0.5) / 100
      val:SetText(fmtOption(o, v))
      if v ~= opts[o.key] then
        setOption(o.key, v)
        if APPLY[o.key] then APPLY[o.key]() end
      end
    end)
    if not ok then reportError("options", err) end
  end)
  if sl.EnableMouseWheel then
    sl:EnableMouseWheel(true)
    sl:SetScript("OnMouseWheel", function(self, d) self:SetValue(self:GetValue() + d * o.step) end)
  end
  reset:SetScript("OnClick", function() sl:SetValue(o.default) end)
  return { opt = o, slider = sl, reset = reset, set = function(v) sl:SetValue(v); val:SetText(fmtOption(o, v)) end }, 48
end

-- A setting with a few named choices: a button showing the current one; each
-- click steps to the next.
local function choiceRow(f, o, y)
  local label = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  label:SetPoint("TOPLEFT", f, "TOPLEFT", 14, y - 3)
  label:SetText(o.label)
  local btn = CreateFrame("Button", nil, f)
  btn:SetSize(150, 20)
  btn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, y)
  local bg = solid(btn, "BACKGROUND", 0, 0.18, 0.18, 0.24, 1)
  bg:SetAllPoints(btn)
  local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  txt:SetPoint("CENTER", btn, "CENTER", 0, 0)
  local function show(v)
    local name = tostring(v)
    for _, c in ipairs(o.choices) do if c[1] == v then name = c[2] end end
    txt:SetText(name .. "  >")
  end
  btn:SetScript("OnClick", function()
    local ok, err = pcall(function()
      local i = 1
      for k, c in ipairs(o.choices) do if c[1] == opts[o.key] then i = k end end
      local v = o.choices[i % #o.choices + 1][1]
      setOption(o.key, v)
      show(v)
      if APPLY[o.key] then APPLY[o.key]() end
    end)
    if not ok then reportError("options", err) end
  end)
  return { opt = o, button = btn, text = txt, set = show }, 28
end

-- A checkbox drawn with plain textures (no template); the whole row is clickable.
local function toggleRow(f, o, y)
  local row = CreateFrame("Button", nil, f)
  row:SetSize(352, 20)
  row:SetPoint("TOPLEFT", f, "TOPLEFT", 14, y)
  local box = solid(row, "BACKGROUND", 0, 0.3, 0.3, 0.36, 1)
  box:SetSize(16, 16)
  box:SetPoint("LEFT", row, "LEFT", 0, 0)
  local inner = solid(row, "BORDER", 0, 0.08, 0.08, 0.1, 1)
  inner:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -1)
  inner:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -1, 1)
  local mark = solid(row, "ARTWORK", 0, 0.79, 0.81, 0.84, 1)
  mark:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -4)
  mark:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -4, 4)
  local label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  label:SetPoint("LEFT", box, "RIGHT", 8, 0)
  label:SetText(o.label)
  local function show(v) if v then mark:Show() else mark:Hide() end end
  row:SetScript("OnClick", function()
    local ok, err = pcall(function()
      local v = not opts[o.key]
      setOption(o.key, v)
      show(v)
      if APPLY[o.key] then APPLY[o.key]() end
    end)
    if not ok then reportError("options", err) end
  end)
  return { opt = o, button = row, mark = mark, set = show }, 28
end

local function buildOptions()
  local f = CreateFrame("Frame", "HunterPlatesOptionsFrame", UIParent)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
  f:SetFrameStrata("FULLSCREEN_DIALOG")   -- above the game's own Options window
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  local bg = solid(f, "BACKGROUND", 0, 0.05, 0.05, 0.07, 0.95)
  bg:SetAllPoints(f)
  local top = solid(f, "BORDER", 0, 0.18, 0.18, 0.24, 1)
  top:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  top:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  top:SetHeight(26)
  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -7)
  title:SetText("HunterPlates options")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", 3, 3)
  close:SetScript("OnClick", function() f:Hide() end)   -- the template's own click did not close it (1.2.0 in game)
  f.rows = {}
  -- two columns of 380 px (20 rows in one column were too tall for the screen)
  local cols = {}
  local function newCol()
    local c = CreateFrame("Frame", nil, f)
    c:SetPoint("TOPLEFT", f, "TOPLEFT", #cols * 380, 0)
    c:SetSize(380, 10)
    cols[#cols + 1] = c
    return c
  end
  local col, y, low = newCol(), -36, -36
  for _, o in ipairs(OPTIONS) do
    if o.col and o.col > #cols then col, y = newCol(), -36 end
    local row, h
    if o.toggle then row, h = toggleRow(col, o, y)
    elseif o.choices then row, h = choiceRow(col, o, y)
    else row, h = sliderRow(col, o, y) end
    f.rows[o.key] = row
    y = y - h
    low = mmin(low, y)
  end
  for _, c in ipairs(cols) do c:SetHeight(10 - low) end
  f:SetSize(380 * #cols, 10 - low)
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "HunterPlatesOptionsFrame") end
  f:Hide()
  return f
end

local function openOptions()
  if not optWin then
    local ok, f = pcall(buildOptions)
    if not ok then reportError("options window", f) return end
    optWin = f
  end
  for key, row in pairs(optWin.rows) do row.set(opts[key]) end
  optWin:Show()
end

-- An entry in the game's Options -> AddOns list (Settings API, else the old
-- InterfaceOptions API) with a button that opens the options window.
gameMenu = "no"
registerGameMenu = function()
  local panel = CreateFrame("Frame")
  panel.name = "HunterPlates"
  local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
  title:SetText("HunterPlates")
  local btn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  btn:SetSize(220, 24)
  btn:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12)
  btn:SetText("Open HunterPlates options")
  btn:SetScript("OnClick", function()
    local ok, err = pcall(openOptions)
    if not ok then reportError("options", err) end
  end)
  local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  hint:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -10)
  hint:SetText("The same window opens with /hplates options.")
  if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    local cat = Settings.RegisterCanvasLayoutCategory(panel, "HunterPlates")
    Settings.RegisterAddOnCategory(cat)
    gameMenu = "yes (Settings)"
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
    gameMenu = "yes (InterfaceOptions)"
  else
    gameMenu = "no API for it"
  end
  return panel
end

------------------------------------------------------------------ slash command
------------------------------------------------------------------ minimap button (1.12.0)
-- A round button on the minimap's edge: a click opens or closes the settings,
-- dragging moves it around the edge (angle saved in
-- HunterPlatesDB.minimapAngle). The minimapButton setting hides it;
-- /hplates minimap shows it again. Built like the usual minimap buttons
-- (tracking border ring, 31 px), without libraries.
local function toggleOptions()
  if optWin and optWin:IsShown() then optWin:Hide() else openOptions() end
end

do   -- the file's main chunk is near Lua 5.1's limit of 200 local variables
local MM_ICON = "Interface\\Icons\\INV_Weapon_Bow_07"
local MM_ANGLE = 225   -- degrees, 0 = right, counterclockwise: bottom left
local atan2 = math.atan2 or atan2

mmAngle = function()
  local a = type(HunterPlatesDB) == "table" and HunterPlatesDB.minimapAngle
  if type(a) ~= "number" or a ~= a or a == math.huge or a == -math.huge then a = MM_ANGLE end
  return a % 360
end

local function placeMinimapButton()
  local b, mm = mmButton, Minimap
  if not b or type(mm) ~= "table" then return end
  local a = math.rad(mmAngle())
  local x, y = math.cos(a), math.sin(a)
  local shape = type(GetMinimapShape) == "function" and plain(GetMinimapShape) or "ROUND"
  if shape == "SQUARE" then   -- square minimap: out to its edge
    local m = mmax(math.abs(x), math.abs(y))
    x, y = x / m, y / m
  end
  local w = plain(mm.GetWidth, mm)
  if type(w) ~= "number" or w <= 0 then w = 140 end
  local r = w / 2 + 5
  b:ClearAllPoints()
  b:SetPoint("CENTER", mm, "CENTER", x * r, y * r)
end

local function dragMinimapButton()
  local mm = Minimap
  local mx, my = mm:GetCenter()
  local cx, cy = GetCursorPosition()
  local s = mm:GetEffectiveScale()
  if not (mx and my and cx and cy and s) or s == 0 or not atan2 then return end
  local ang = math.deg(atan2(cy / s - my, cx / s - mx)) % 360
  if type(HunterPlatesDB) ~= "table" then HunterPlatesDB = {} end
  HunterPlatesDB.minimapAngle = floor(ang * 10 + 0.5) / 10
  placeMinimapButton()
end

local function buildMinimapButton()
  if mmButton or type(Minimap) ~= "table" then return end
  local b = CreateFrame("Button", "HunterPlatesMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  if b.RegisterForClicks then b:RegisterForClicks("AnyUp") end
  b:RegisterForDrag("LeftButton")
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  hl:SetAllPoints(b)
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetSize(20, 20)
  bg:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -5)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(MM_ICON)
  icon:SetSize(17, 17)
  icon:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -6)
  if icon.SetTexCoord then icon:SetTexCoord(0.05, 0.95, 0.05, 0.95) end
  local ring = b:CreateTexture(nil, "OVERLAY")
  ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  ring:SetSize(53, 53)
  ring:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
  b.icon = icon
  b:SetScript("OnClick", function()
    if b.dragging then return end
    local ok, err = pcall(toggleOptions)
    if not ok then reportError("minimap button", err) end
  end)
  b:SetScript("OnDragStart", function(self)
    self.dragging = true
    if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    self:SetScript("OnUpdate", function()
      local ok, err = pcall(dragMinimapButton)
      if not ok then self:SetScript("OnUpdate", nil); reportError("minimap button", err) end
    end)
  end)
  b:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    self.dragging = false
  end)
  b:SetScript("OnEnter", function(self)
    if self.dragging or not GameTooltip then return end
    pcall(function()
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:SetText("HunterPlates")
      GameTooltip:AddLine("Click: settings", 1, 1, 1)
      GameTooltip:AddLine("Drag: move it around the minimap", 1, 1, 1)
      GameTooltip:Show()
    end)
  end)
  b:SetScript("OnLeave", function() if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end end)
  mmButton = b
  placeMinimapButton()
end

applyMinimapButton = function()
  if opts.minimapButton then
    buildMinimapButton()
    if mmButton then
      mmButton:Show()
      placeMinimapButton()
    end
  elseif mmButton then
    mmButton:Hide()
  end
end
end   -- minimap button

local function help()
  say("/hplates options - settings (also in the game's Options -> AddOns): sizes, range display, border, opacity, bar text, effects, debuffs, colors, class colors, name and level size, aggro, cast bar")
  say("/hplates test - preview plate: hits, range bands, fade and death")
  say("/hplates test hidden - the same preview through the hidden-health code path")
  say("/hplates probe - window with what this client allows and recent notes; Ctrl+C copies it")
  say("/hplates debug - show the raw range answers under every plate")
  say("/hplates off | on - turn the plates off or on until /reload")
  say("/hplates minimap - show the minimap button again")
end

SLASH_HUNTERPLATES1 = "/hplates"
SlashCmdList = SlashCmdList or {}
local function slash(msg)
  msg = ((msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""))
  if msg == "test" or msg == "test hidden" then
    if demo then demoStop(); say("preview stopped.") else demoStart(msg == "test hidden") end
  elseif msg == "options" or msg == "config" then
    toggleOptions()   -- the command opens and closes
  elseif msg == "minimap" then
    setOption("minimapButton", true)
    applyMinimapButton()
    if optWin and optWin.rows.minimapButton then optWin.rows.minimapButton.set(true) end
    say("minimap button shown (drag it to move it; it can be hidden in /hplates options).")
  elseif msg == "probe" then
    probe()
  elseif msg == "debug" then
    debugOn = not debugOn
    for _, p in pairs(active) do
      p.dbg:SetText("")
      if debugOn then p.dbg:Show() else p.dbg:Hide() end
    end
    say(debugOn and "debug on: under each plate melee / shot / 10yd / 28yd answers." or "debug off.")
  elseif msg == "off" then
    disableAll()
    say("off until /reload or /hplates on.")
  elseif msg == "on" then
    enabled = true
    scanPlates()
    say("on.")
  else
    help()
  end
end
SlashCmdList.HUNTERPLATES = function(msg)
  local ok, err = pcall(slash, msg)
  if not ok then reportError("/hplates", err) end
end

------------------------------------------------------------------ events
local events = CreateFrame("Frame")
local function reg(ev) pcall(events.RegisterEvent, events, ev) end
for _, ev in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
  "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_FACTION", "UNIT_FLAGS", "UNIT_NAME_UPDATE", "UNIT_LEVEL",
  "PLAYER_TARGET_CHANGED", "SPELLS_CHANGED", "ACTIONBAR_SLOT_CHANGED", "ADDON_LOADED" }) do
  reg(ev)
end

local function onEvent(_, event, unit)
  if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
    if not isSecret(unit) then onHealth(unit) end
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    onAdded(unit)
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    onRemoved(unit)
  elseif event == "UNIT_FACTION" or event == "UNIT_FLAGS" then
    onFaction(unit)
  elseif event == "UNIT_NAME_UPDATE" or event == "UNIT_LEVEL" then
    if not isSecret(unit) and active[unit] then setInfo(active[unit], unit) end
  elseif event == "PLAYER_TARGET_CHANGED" then
    for u, p in pairs(active) do updateTarget(p, u) end
  elseif event == "SPELLS_CHANGED" then
    spellNames = {}
    candSets, actionSlots = nil, nil
  elseif event == "ACTIONBAR_SLOT_CHANGED" then
    candSets, actionSlots = nil, nil
  elseif event == "ADDON_LOADED" then
    if unit == ADDON_NAME then loadOptions() end
  elseif event == "PLAYER_LOGIN" then
    if type(HunterPlatesDB) ~= "table" then loadOptions() end
    local _, class = UnitClass("player")
    isHunter = class == "HUNTER"
    diag("loaded" .. (isHunter and "" or "; range bands are for hunters only"))
    local okM, errM = pcall(registerGameMenu)
    if not okM then gameMenu = "error"; diag("game menu entry failed: " .. tostring(errM)) end
    local okB, errB = pcall(applyMinimapButton)
    if not okB then diag("minimap button failed: " .. tostring(errB)) end
  elseif event == "PLAYER_ENTERING_WORLD" then
    scanPlates()
  end
end
events:SetScript("OnEvent", function(self, event, ...)
  local ok, err = pcall(onEvent, self, event, ...)
  if not ok then reportError(event, err) end
end)

RANGE = api("C_Spell.IsSpellInRange") or IsSpellInRange
INTERP = api("Enum.StatusBarInterpolation.ExponentialEaseOut")
ACTION_RANGE = api("C_ActionBar.IsActionInRange") or IsActionInRange

local function updatePlate(p, unit)
  local list = blizz[unit]
  if list and p.hideAll and p.plateFrame then hideParts(p.plateFrame, p, list) end   -- parts made later
  remember(p)
  raiseKept(p, unit)
  updateRange(p, unit)
  updateAggro(p, unit)
end

local function keepHidden()
  for _, list in pairs(blizz) do
    for i = 1, #list do enforce(list[i]) end
  end
end

-- Every frame: animations and Blizzard's alpha; every 0.1 s: new Blizzard
-- parts, positions, range. An error stops only the plate it happens on (a
-- copy is removed).
local driver = CreateFrame("Frame")
local acc = 0
driver:SetScript("OnUpdate", function(_, elapsed)
  local t = now()
  local okH, errH = pcall(keepHidden)
  if not okH then reportError("hiding Blizzard's plate", errH) end
  for p in pairs(ticking) do
    local ok, busy = pcall(tick, p, t, elapsed)
    if not ok then
      reportError("animation", busy)
      ticking[p] = nil
      if p.isCopy or p.demo then pcall(release, p) end
    elseif not busy then
      ticking[p] = nil
    end
  end
  acc = acc + elapsed
  if acc >= RANGE_TICK then
    acc = 0
    for unit, p in pairs(active) do
      local ok, err = pcall(updatePlate, p, unit)
      if not ok then reportError("plate update", err) end
    end
  end
end)
