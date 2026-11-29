--[[
  TankPlates — tank-focused nameplate health bar colors for WoW: Forever.

  Colors (defaults):
    GREEN        you hold aggro securely
    ORANGE+flash you are tanking it but someone is about to pull it (losing threat)
    DARK GREEN   another tank in your group is tanking it
    RED          it's on someone who is not a tank (healer, dps, pet...)
    (unchanged)  not in combat with you or your group -> normal Blizzard color

  When you're not tanking (dps/healer role or spec), the meaning flips:
    GREEN        a tank (or your pet) has it
    ORANGE+flash you're about to pull it off the tank
    RED          it's attacking you
    PURPLE       it's on another non-tank

  Why threat status and not "who is it targeting":
    Forever uses the Midnight addon rules. Inside instances, target/identity
    APIs (UnitIsUnit, UnitGUID, UnitName on mobs) and threat percentages
    (UnitDetailedThreatSituation) can return "secret" values addons can't
    compare. UnitThreatSituation(unit, mob) still returns a plain 0-3:
      3 = unit is tanking, securely
      2 = unit is tanking, but someone else has more threat (about to lose it)
      1 = unit is not tanking but has more threat than the current tank
      0 = unit is on the threat table, not tanking
      nil = not on the threat table
    That single number is enough for every color above, and it reflects who
    the mob is actually attacking, so brief target swaps for casts don't flicker.

  It recolors Blizzard's own enemy health bars. Blizzard resets the color on
  every plate update, so the addon hooks the bar and re-applies its color, and
  puts Blizzard's color back once the mob is no longer fighting your group.
]]

local ADDON_NAME, ns = ...

----------------------------------------------------------------------------
-- Settings
----------------------------------------------------------------------------
local DEFAULTS = {
    enabled   = true,
    roleMode  = "auto", -- "auto" (follow your role/spec), "tank" or "dps" (any non-tank role)
    pulse     = true,   -- flash bars in a warning color
    threshold = 90,     -- tank: warn when anyone reaches this % of pulling it off you
                        -- dps/healer: warn when YOU reach this % of pulling it off the tank
                        -- 100 = only the game's own flag
    tanks     = {},    -- manually added tank names (lowercase keys)
    colors = {
        mine   = { 0.10, 0.85, 0.20 }, -- you, secure
        losing = { 1.00, 0.55, 0.00 }, -- you, about to lose it
        coTank = { 0.05, 0.55, 0.30 }, -- another tank
        other  = { 0.90, 0.10, 0.10 }, -- non-tank

        -- when you're NOT tanking (dps / healer): inverted meaning
        dpsSafe     = { 0.10, 0.85, 0.20 }, -- a tank (or your pet) has it
        dpsWarn     = { 1.00, 0.55, 0.00 }, -- you're about to pull it
        dpsAttacked = { 0.90, 0.10, 0.10 }, -- it's attacking you
        dpsLoose    = { 0.75, 0.25, 0.85 }, -- it's on another non-tank
    },
}

local STATE_LABEL = {
    mine   = "You (secure)",
    losing = "You (losing threat)",
    coTank = "Another tank",
    other  = "Not a tank",
    dpsSafe     = "A tank has it",
    dpsWarn     = "You're about to pull it",
    dpsAttacked = "It's attacking you",
    dpsLoose    = "On another non-tank",
}

local WARNING_STATE = { losing = true, dpsWarn = true }

local db

local function CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

----------------------------------------------------------------------------
-- Secret-safe helpers
----------------------------------------------------------------------------
local issecret = issecretvalue or function() return false end

local function Clean(v)
    if v ~= nil and issecret(v) then return nil end
    return v
end

-- Calls fn safely; returns the first result, or nil if it errored or was secret.
local function Safe(fn, ...)
    if not fn then return nil end
    local ok, result = pcall(fn, ...)
    if not ok then return nil end
    return Clean(result)
end

local function Threat(unit, mob)
    local s = Safe(UnitThreatSituation, unit, mob)
    if type(s) ~= "number" then return nil end
    return s
end

----------------------------------------------------------------------------
-- Roster: who counts as a tank
----------------------------------------------------------------------------
local tankUnits  = {} -- group members (not you) that are tanks
local groupUnits = {} -- every other group member + pets, for "is it fighting us" checks
local playerIsTank = false

local GetSpec     = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) or GetSpecialization
local GetSpecRole = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationRole) or GetSpecializationRole

local function DetectPlayerTank()
    if Safe(UnitGroupRolesAssigned, "player") == "TANK" then return true end
    local spec = Safe(GetSpec)
    if spec and Safe(GetSpecRole, spec) == "TANK" then return true end
    return false
end

local function IsUnitTank(unit)
    if Safe(UnitGroupRolesAssigned, unit) == "TANK" then return true end
    if GetPartyAssignment and Safe(GetPartyAssignment, "MAINTANK", unit) then return true end
    local name = Safe(UnitName, unit)
    if type(name) == "string" and db.tanks[name:lower()] then return true end
    return false
end

local function RebuildRoster()
    wipe(tankUnits)
    wipe(groupUnits)

    local prefix, count = nil, 0
    if IsInRaid() then
        prefix, count = "raid", GetNumGroupMembers()
    elseif IsInGroup() then
        prefix, count = "party", GetNumSubgroupMembers()
    end

    for i = 1, count do
        local unit = prefix .. i
        -- In a raid, one of the raidN tokens is you. Skip it when we can tell;
        -- if we can't (secret), including yourself is harmless.
        local isMe = prefix == "raid" and Safe(UnitIsUnit, unit, "player")
        if not isMe and UnitExists(unit) then
            groupUnits[#groupUnits + 1] = unit
            if IsUnitTank(unit) then
                tankUnits[#tankUnits + 1] = unit
            end
        end
        groupUnits[#groupUnits + 1] = unit .. "pet"
    end
    groupUnits[#groupUnits + 1] = "pet"

    playerIsTank = DetectPlayerTank()
end

----------------------------------------------------------------------------
-- Threat state for one mob
----------------------------------------------------------------------------
-- Threat %: someone's scaled threat on a mob, where 100 = they pull it.
-- Forever may hide this as a secret value; we track what we've seen so the
-- options panel can tell the user whether the % threshold works there.
ns.pctSeenReadable = false
ns.pctSeenSecret   = false

local function ScaledPct(unit, mob)
    if not UnitDetailedThreatSituation then return nil end
    local ok, _, _, scaled = pcall(UnitDetailedThreatSituation, unit, mob)
    if not ok or scaled == nil then return nil end
    if issecret(scaled) then
        ns.pctSeenSecret = true
        return nil
    end
    if type(scaled) ~= "number" then return nil end
    ns.pctSeenReadable = true
    return scaled
end

-- You're holding it securely: is anyone in the group close enough to pull it?
local function SomeoneClose(mob)
    local limit = db.threshold
    if not limit or limit >= 100 then return false end
    for i = 1, #groupUnits do
        local unit = groupUnits[i]
        if UnitExists(unit) then
            local pct = ScaledPct(unit, mob)
            if pct and pct >= limit then return true end
        end
    end
    return false
end

local function GetTankState(mob)
    local mine = Threat("player", mob)
    if mine == 2 then return "losing" end -- the game's own "about to lose it" flag
    if mine == 3 then
        if SomeoneClose(mob) then return "losing" end
        return "mine"
    end

    for i = 1, #tankUnits do
        local s = Threat(tankUnits[i], mob)
        if s and s >= 2 then return "coTank" end
    end

    -- Not on you or a tank. Only color it if it's actually fighting you or your group.
    if mine ~= nil then return "other" end
    for i = 1, #groupUnits do
        local unit = groupUnits[i]
        if UnitExists(unit) and Threat(unit, mob) ~= nil then return "other" end
    end
    return nil
end

-- Dps / healer view: green is good (a tank has it), red is bad (it's on you).
local function GetDpsState(mob)
    local mine = Threat("player", mob)
    if mine == 3 or mine == 2 then return "dpsAttacked" end

    local held = false
    local pet = Threat("pet", mob) -- your own pet tanking counts as safe
    if pet and pet >= 2 then held = true end
    for i = 1, not held and #tankUnits or 0 do
        local s = Threat(tankUnits[i], mob)
        if s and s >= 2 then held = true; break end
    end

    local function aboutToPull()
        if mine == 1 then return true end -- game's own flag: you out-threat whoever has it
        local limit = db.threshold
        if mine ~= nil and limit and limit < 100 then
            local pct = ScaledPct("player", mob)
            if pct and pct >= limit then return true end
        end
        return false
    end

    if held then
        return aboutToPull() and "dpsWarn" or "dpsSafe"
    end

    -- Fighting your group, but not on you or a tank.
    local inFight = mine ~= nil
    if not inFight then
        for i = 1, #groupUnits do
            local unit = groupUnits[i]
            if UnitExists(unit) and Threat(unit, mob) ~= nil then inFight = true; break end
        end
    end
    if not inFight then return nil end
    return aboutToPull() and "dpsWarn" or "dpsLoose"
end

-- Which set of colors applies right now.
local function UsingTankColors()
    local mode = db.roleMode
    if mode == "tank" then return true end
    if mode == "dps" then return false end
    return playerIsTank
end
ns.UsingTankColors = function() return db and UsingTankColors() end
ns.PlayerIsTank = function() return playerIsTank end

local function GetState(mob)
    if UsingTankColors() then return GetTankState(mob) end
    return GetDpsState(mob)
end

----------------------------------------------------------------------------
-- Recoloring Blizzard's health bars
----------------------------------------------------------------------------
-- Blizzard re-sets the bar color whenever it updates the plate. We hook the
-- bar's own SetStatusBarColor: each time Blizzard sets a color we remember it
-- (so we can restore it later) and immediately put our color back on top.
local plates      = {} -- nameplate frame -> record (frames are pooled and reused)
local activeUnits = {} -- "nameplateN" -> record
local testUntil   = 0
local TEST_TANK = { "mine", "losing", "coTank", "other" }
local TEST_DPS  = { "dpsSafe", "dpsWarn", "dpsAttacked", "dpsLoose" }
local pulseFrame  = CreateFrame("Frame")
local pulsing     = 0

local function FindHealthBar(nameplate)
    local uf = nameplate.UnitFrame
    if not uf then return nil end
    return uf.healthBar
        or uf.HealthBar
        or (uf.HealthBarsContainer and uf.HealthBarsContainer.healthBar)
end

local function Apply(rec, r, g, b, a)
    rec.applying = true
    pcall(rec.hb.SetStatusBarColor, rec.hb, r, g, b, a)
    rec.applying = false
end

local function ApplyState(rec, brightness)
    local c = db.colors[rec.state]
    local k = brightness or 1
    Apply(rec, c[1] * k, c[2] * k, c[3] * k)
end

local function GetRecord(nameplate)
    local rec = plates[nameplate]
    if rec then return rec end

    local hb = FindHealthBar(nameplate)
    if not hb or not hb.SetStatusBarColor then return nil end

    rec = { hb = hb }
    local ok, r, g, b, a = pcall(hb.GetStatusBarColor, hb)
    if ok then rec.br, rec.bg, rec.bb, rec.ba = r, g, b, a end

    hooksecurefunc(hb, "SetStatusBarColor", function(_, r2, g2, b2, a2)
        if rec.applying then return end
        rec.br, rec.bg, rec.bb, rec.ba = r2, g2, b2, a2 -- Blizzard's color
        if rec.state then ApplyState(rec) end           -- ours wins
    end)

    plates[nameplate] = rec
    return rec
end

local function Restore(rec)
    if rec.br ~= nil then Apply(rec, rec.br, rec.bg, rec.bb, rec.ba) end
end

local function SetPulsing(rec, on)
    if rec.pulsing == on then return end
    rec.pulsing = on
    pulsing = pulsing + (on and 1 or -1)
    pulseFrame:SetShown(pulsing > 0)
end

local function ClearState(rec)
    if rec.state then
        rec.state = nil
        SetPulsing(rec, false)
        Restore(rec)
    end
end

-- Flash bars you're losing threat on by swinging their brightness.
pulseFrame:Hide()
pulseFrame:SetScript("OnUpdate", function()
    local k = 0.55 + 0.45 * (0.5 + 0.5 * math.sin(GetTime() * 10))
    for _, rec in pairs(activeUnits) do
        if rec.pulsing then ApplyState(rec, k) end
    end
end)

local function UpdatePlate(unit)
    local rec = activeUnits[unit]
    if not rec then return end

    local state
    if GetTime() < testUntil then
        local n = tonumber(unit:match("%d+")) or 1
        local order = UsingTankColors() and TEST_TANK or TEST_DPS
        state = order[(n % #order) + 1]
    elseif db.enabled then
        state = GetState(unit)
    end

    if not state then
        ClearState(rec)
        return
    end

    if rec.state ~= state then
        rec.state = state
        SetPulsing(rec, WARNING_STATE[state] and db.pulse or false)
        ApplyState(rec)
    end
end

local function UpdateAll()
    for unit in pairs(activeUnits) do
        UpdatePlate(unit)
    end
end

-- Force every plate to re-apply its color (after a settings change).
function ns.StartTest(seconds)
    testUntil = GetTime() + (seconds or 10)
end

local function Refresh()
    for _, rec in pairs(activeUnits) do
        if rec.state then ClearState(rec) end
    end
    UpdateAll()
end

function ns.Refresh()
    if not db then return end
    RebuildRoster()
    Refresh()
end

----------------------------------------------------------------------------
-- Events
----------------------------------------------------------------------------
local f = CreateFrame("Frame")

local handlers = {}

function handlers.ADDON_LOADED(name)
    if name ~= ADDON_NAME then return end
    TankPlatesDB = TankPlatesDB or {}
    CopyDefaults(DEFAULTS, TankPlatesDB)
    db = TankPlatesDB
    if db.forceTank then db.roleMode = "tank" end -- settings from 1.0/1.1
    db.forceTank, db.tankOnly = nil, nil
    ns.db = db
    ns.DEFAULTS = DEFAULTS
    RebuildRoster()
    if ns.BuildOptions then ns.BuildOptions() end
    f:UnregisterEvent("ADDON_LOADED")
end

function handlers.NAME_PLATE_UNIT_ADDED(unit)
    if not db then return end
    local nameplate = C_NamePlate.GetNamePlateForUnit(unit)
    if not nameplate then return end -- forbidden (e.g. friendly plates in instances)
    local rec = GetRecord(nameplate)
    if not rec then return end
    ClearState(rec)
    activeUnits[unit] = rec
    UpdatePlate(unit)
end

function handlers.NAME_PLATE_UNIT_REMOVED(unit)
    local rec = activeUnits[unit]
    if rec then
        ClearState(rec)
        activeUnits[unit] = nil
    end
end

function handlers.UNIT_THREAT_LIST_UPDATE(unit)
    if unit and activeUnits[unit] then UpdatePlate(unit) end
end

local function OnRoster()
    if not db then return end
    RebuildRoster()
    UpdateAll()
end
handlers.GROUP_ROSTER_UPDATE            = OnRoster
handlers.PLAYER_ROLES_ASSIGNED          = OnRoster
handlers.PLAYER_SPECIALIZATION_CHANGED  = OnRoster
handlers.ACTIVE_TALENT_GROUP_CHANGED    = OnRoster
handlers.PARTY_LEADER_CHANGED           = OnRoster
handlers.PLAYER_ENTERING_WORLD          = OnRoster

function handlers.UNIT_THREAT_SITUATION_UPDATE() UpdateAll() end
function handlers.PLAYER_REGEN_ENABLED()        UpdateAll() end
function handlers.PLAYER_REGEN_DISABLED()       UpdateAll() end

for event in pairs(handlers) do
    -- pcall: an event missing from this client shouldn't break the addon
    pcall(f.RegisterEvent, f, event)
end

f:SetScript("OnEvent", function(_, event, ...)
    local h = handlers[event]
    if h then h(...) end
end)

-- Other players' threat changes don't always fire an event for each plate,
-- so re-check everything a few times a second. It's a handful of cheap calls.
C_Timer.NewTicker(0.2, function()
    if db then UpdateAll() end
end)

----------------------------------------------------------------------------
-- Slash commands
----------------------------------------------------------------------------
local function Print(msg)
    print("|cff33ff99TankPlates|r: " .. msg)
end

local function OnOff(v) return v and "|cff00ff00on|r" or "|cffff4040off|r" end

local function ColorSwatch(state)
    local c = db.colors[state]
    return string.format("|cff%02x%02x%02x%s|r", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5), STATE_LABEL[state])
end

local function PrintHelp()
    Print("commands (/tankplates or /tplates):")
    print("  (no command) - open the options panel")
    print("  on | off - enable or disable")
    print("  mode <auto|tank|dps> - which colors to use; auto follows your role (now " .. db.roleMode .. ")")
    print("  pulse - flash bars you're losing threat on (" .. OnOff(db.pulse) .. ")")
    print("  threshold <50-100> - threat % that triggers the orange warning (now " .. db.threshold .. "%)")
    print("  addtank <name> | removetank <name> - mark a player as a tank manually")
    print("  status - show detected tanks and colors")
    print("  color <name> <r> <g> <b> - set a color (0-1). Tank: mine, losing, cotank, other")
    print("      Not tanking: safe, warn, attacked, loose")
    print("  test - preview all four colors on visible plates for 10s")
    print("  reset - restore default settings")
end

local function PrintStatus()
    RebuildRoster()
    Print("enabled " .. OnOff(db.enabled) .. ", you are " .. (playerIsTank and "a tank" or "not detected as a tank")
        .. ", using " .. (UsingTankColors() and "tank" or "non-tank") .. " colors (mode: " .. db.roleMode .. ")")
    local names = {}
    for i = 1, #tankUnits do
        local n = Safe(UnitName, tankUnits[i])
        names[#names + 1] = type(n) == "string" and n or tankUnits[i]
    end
    print("  other tanks in group: " .. (#names > 0 and table.concat(names, ", ") or "none"))
    local manual = {}
    for n in pairs(db.tanks) do manual[#manual + 1] = n end
    if #manual > 0 then print("  manual tank list: " .. table.concat(manual, ", ")) end
    print("  tanking: " .. ColorSwatch("mine") .. ", " .. ColorSwatch("losing") .. ", "
        .. ColorSwatch("coTank") .. ", " .. ColorSwatch("other"))
    print("  not tanking: " .. ColorSwatch("dpsSafe") .. ", " .. ColorSwatch("dpsWarn") .. ", "
        .. ColorSwatch("dpsAttacked") .. ", " .. ColorSwatch("dpsLoose"))
end

local COLOR_KEYS = {
    mine = "mine", losing = "losing", cotank = "coTank", other = "other",
    safe = "dpsSafe", warn = "dpsWarn", attacked = "dpsAttacked", loose = "dpsLoose",
}

local function Slash(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()

    if cmd == "on" or cmd == "off" then
        db.enabled = (cmd == "on")
        Print("enabled " .. OnOff(db.enabled))
    elseif cmd == "mode" or cmd == "forcetank" then
        local m = cmd == "forcetank" and "tank" or rest:lower()
        if m == "healer" or m == "heal" then m = "dps" end
        if m == "auto" or m == "tank" or m == "dps" then
            db.roleMode = m
            Print("color mode: " .. m .. (m == "auto" and " (follows your role)" or ""))
        else
            Print("usage: /tankplates mode <auto|tank|dps>")
        end
    elseif cmd == "pulse" then
        db.pulse = not db.pulse
        Print("losing-threat flash " .. OnOff(db.pulse))
    elseif cmd == "addtank" and rest ~= "" then
        db.tanks[rest:lower()] = true
        Print("added " .. rest .. " as a tank")
    elseif cmd == "removetank" and rest ~= "" then
        db.tanks[rest:lower()] = nil
        Print("removed " .. rest)
    elseif cmd == "status" then
        PrintStatus()
    elseif cmd == "color" then
        local key, r, g, b = rest:match("^(%S+)%s+([%d%.]+)%s+([%d%.]+)%s+([%d%.]+)$")
        key = key and COLOR_KEYS[key:lower()]
        if key then
            db.colors[key] = { tonumber(r), tonumber(g), tonumber(b) }
            Print("set " .. ColorSwatch(key))
        else
            Print("usage: /tankplates color <mine|losing|cotank|other|safe|warn|attacked|loose> <r> <g> <b>   e.g. color other 1 0 0")
        end
    elseif cmd == "threshold" then
        local n = tonumber(rest)
        if n then
            db.threshold = math.max(50, math.min(100, math.floor(n + 0.5)))
            Print("losing-threat warning at " .. db.threshold .. "%" .. (db.threshold >= 100 and " (game's own flag only)" or ""))
        else
            Print("usage: /tankplates threshold <50-100>")
        end
    elseif cmd == "" then
        if ns.OpenOptions then ns.OpenOptions() else PrintHelp() end
        return
    elseif cmd == "test" then
        ns.StartTest(10)
        Print("test mode for 10 seconds")
    elseif cmd == "reset" then
        wipe(TankPlatesDB)
        CopyDefaults(DEFAULTS, TankPlatesDB)
        db = TankPlatesDB
        ns.db = db
        Print("settings reset")
    else
        PrintHelp()
        return
    end

    RebuildRoster()
    Refresh()
end

SLASH_TANKPLATES1 = "/tankplates"
SLASH_TANKPLATES2 = "/tplates"
SlashCmdList.TANKPLATES = Slash
