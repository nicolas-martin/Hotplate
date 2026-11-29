--[[
  TankPlates options panel: Esc > Options > AddOns > TankPlates, or /tplates
]]

local ADDON_NAME, ns = ...

local TANK_ROWS = {
    { key = "mine",   label = "You're holding it" },
    { key = "losing", label = "You're about to lose it" },
    { key = "coTank", label = "Another tank has it" },
    { key = "other",  label = "A non-tank has it (healer, dps, pet)" },
}

local DPS_ROWS = {
    { key = "dpsSafe",     label = "A tank (or your pet) has it" },
    { key = "dpsWarn",     label = "You're about to pull it" },
    { key = "dpsAttacked", label = "It's attacking you" },
    { key = "dpsLoose",    label = "It's on another non-tank" },
}

local MODES = {
    { value = "auto", label = "Follow my role",        tip = "Tank colors in a tank role or spec, non-tank colors otherwise." },
    { value = "tank", label = "Always tank colors",     tip = "Use tank colors on every character and spec." },
    { value = "dps",  label = "Always non-tank colors", tip = "Use dps/healer colors on every character and spec." },
}

local panel, category
local refreshers = {}

local function Changed()
    if ns.Refresh then ns.Refresh() end
end

local function RefreshAll()
    for i = 1, #refreshers do refreshers[i]() end
end

----------------------------------------------------------------------------
-- Widgets
----------------------------------------------------------------------------
local function Header(parent, text, x, y)
    local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetText(text)
    return fs
end

local function Note(parent, text, x, y, width)
    local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetWidth(width or 560)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
end

local function Tooltip(frame, title, text)
    if not text then return end
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        GameTooltip:AddLine(text, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Checkbox(parent, x, y, label, tip, key)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb:SetPoint("TOPLEFT", x, y)
    local text = cb.Text or cb.text
    if not text then
        text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    end
    text:SetFontObject("GameFontHighlight")
    text:SetText(label)
    cb:SetScript("OnClick", function(self)
        ns.db[key] = self:GetChecked() and true or false
        Changed()
    end)
    Tooltip(cb, label, tip)
    refreshers[#refreshers + 1] = function() cb:SetChecked(ns.db[key]) end
    return cb
end

local function Radio(parent, x, y, mode, buttons)
    local ok, rb = pcall(CreateFrame, "CheckButton", nil, parent, "UIRadioButtonTemplate")
    if not ok then rb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate") end
    rb:SetPoint("TOPLEFT", x, y)
    local text = rb.Text or rb.text
    if not text then
        text = rb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("LEFT", rb, "RIGHT", 4, 1)
    end
    text:SetFontObject("GameFontHighlight")
    text:SetText(mode.label)
    rb:SetScript("OnClick", function()
        ns.db.roleMode = mode.value
        for _, other in ipairs(buttons) do other:SetChecked(other == rb) end
        Changed()
    end)
    Tooltip(rb, mode.label, mode.tip)
    buttons[#buttons + 1] = rb
    refreshers[#refreshers + 1] = function() rb:SetChecked(ns.db.roleMode == mode.value) end
    return rb
end

local function Slider(parent, x, y, label, minV, maxV, step, key, format)
    local title = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    title:SetPoint("TOPLEFT", x, y)
    title:SetText(label)

    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(200, 16)
    s:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 4, -10)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    s:SetObeyStepOnDrag(true)
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")

    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(6)
    track:SetColorTexture(0.2, 0.2, 0.2, 1)

    local lo = s:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    lo:SetPoint("TOPLEFT", s, "BOTTOMLEFT", 0, -2)
    lo:SetText(format(minV))
    local hi = s:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hi:SetPoint("TOPRIGHT", s, "BOTTOMRIGHT", 0, -2)
    hi:SetText(format(maxV))

    local value = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    value:SetPoint("LEFT", s, "RIGHT", 12, 0)

    s:SetScript("OnValueChanged", function(self, v)
        v = math.floor(v / step + 0.5) * step
        value:SetText(format(v))
        if self.updating then return end
        if ns.db[key] ~= v then
            ns.db[key] = v
            Changed()
        end
    end)

    refreshers[#refreshers + 1] = function()
        s.updating = true
        s:SetValue(ns.db[key])
        value:SetText(format(ns.db[key]))
        s.updating = false
    end
    return s
end

local function OpenColorPicker(r, g, b, onChange)
    local function current() return ColorPickerFrame:GetColorRGB() end
    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow({
            r = r, g = g, b = b,
            hasOpacity = false,
            swatchFunc = function() onChange(current()) end,
            cancelFunc = function(prev)
                if prev then onChange(prev.r, prev.g, prev.b) else onChange(r, g, b) end
            end,
        })
    else -- older client API
        ColorPickerFrame.hasOpacity = false
        ColorPickerFrame.previousValues = { r, g, b }
        ColorPickerFrame.func = function() onChange(current()) end
        ColorPickerFrame.cancelFunc = function() onChange(r, g, b) end
        ColorPickerFrame:SetColorRGB(r, g, b)
        ColorPickerFrame:Hide()
        ColorPickerFrame:Show()
    end
end

local function ColorSwatch(parent, x, y, row)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(24, 24)
    b:SetPoint("TOPLEFT", x, y)

    local border = b:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0.9, 0.9, 0.9, 1)

    local fill = b:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)

    local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", b, "RIGHT", 10, 0)
    label:SetText(row.label)

    local function refresh()
        local c = ns.db.colors[row.key]
        fill:SetColorTexture(c[1], c[2], c[3], 1)
    end

    b:SetScript("OnClick", function()
        local c = ns.db.colors[row.key]
        OpenColorPicker(c[1], c[2], c[3], function(r, g, bl)
            ns.db.colors[row.key] = { r, g, bl }
            refresh()
            Changed()
        end)
    end)
    Tooltip(b, row.label, "Click to pick a color.")

    refreshers[#refreshers + 1] = refresh
    return b
end

local function Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

----------------------------------------------------------------------------
-- Panel
----------------------------------------------------------------------------
local function ThreatPctStatus()
    if ns.db.threshold >= 100 then
        return "|cffaaaaaaThreshold at 100%: the warning uses only the game's own \"about to lose aggro\" flag.|r"
    elseif ns.pctSeenReadable and not ns.pctSeenSecret then
        return "|cff33ff33Threat % is readable here, so your threshold is active.|r"
    elseif ns.pctSeenReadable and ns.pctSeenSecret then
        return "|cffffd100Threat % is readable in some places but hidden in others (likely inside instances). "
            .. "Where it's hidden, the warning falls back to the game's own \"about to lose aggro\" flag.|r"
    elseif ns.pctSeenSecret then
        return "|cffff8040The game is hiding threat % here, so the warning uses its own \"about to lose aggro\" flag "
            .. "(about the same as 100%).|r"
    end
    return "|cffaaaaaaNot checked yet. Fight something with a group member nearby and come back to see whether "
        .. "threat % is readable.|r"
end

local function TankListText()
    local names = {}
    for n in pairs(ns.db.tanks) do names[#names + 1] = n end
    table.sort(names)
    if #names == 0 then return "|cffaaaaaaNone added. Players with the Tank role or Main Tank are detected automatically.|r" end
    return "Manual tanks: " .. table.concat(names, ", ")
end

function ns.BuildOptions()
    if panel then return end
    panel = CreateFrame("Frame")
    panel.name = "TankPlates"
    panel:Hide()

    local X, X2 = 16, 330
    local y = -16

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", X, y)
    title:SetText("TankPlates")
    Note(panel, "Colors enemy health bars by who has aggro, and warns you before you lose it.", X, y - 24)

    -- General (left column)
    y = -70
    Header(panel, "General", X, y)
    Checkbox(panel, X, y - 18, "Enable", "Turn TankPlates on or off.", "enabled")
    Checkbox(panel, X, y - 44, "Flash warning colors",
        "Bars in an \"about to lose it\" / \"about to pull it\" color pulse so they catch your eye.", "pulse")

    Header(panel, "Which colors to use", X, y - 84)
    local radios = {}
    for i, mode in ipairs(MODES) do
        Radio(panel, X, y - 102 - (i - 1) * 24, mode, radios)
    end
    local modeNow = Note(panel, "", X, y - 178, 290)
    refreshers[#refreshers + 1] = function()
        local tankColors = ns.UsingTankColors and ns.UsingTankColors()
        local detected = ns.PlayerIsTank and ns.PlayerIsTank()
        modeNow:SetText("Right now: |cffffd100" .. (tankColors and "tank colors" or "non-tank colors") .. "|r"
            .. " (you're " .. (detected and "in a tank role/spec" or "not in a tank role/spec") .. ")")
    end

    -- Colors (right column)
    Header(panel, "Colors when tanking", X2, y)
    for i, row in ipairs(TANK_ROWS) do
        ColorSwatch(panel, X2, y - 20 - (i - 1) * 30, row)
    end
    Header(panel, "Colors when not tanking (dps / healer)", X2, y - 146)
    for i, row in ipairs(DPS_ROWS) do
        ColorSwatch(panel, X2, y - 166 - (i - 1) * 30, row)
    end
    local resetColors = Button(panel, "Reset colors", 120, function()
        for k, c in pairs(ns.DEFAULTS.colors) do ns.db.colors[k] = { c[1], c[2], c[3] } end
        RefreshAll()
        Changed()
    end)
    resetColors:SetPoint("TOPLEFT", X2, y - 290)

    -- Threshold (left column)
    y = -280
    Header(panel, "Warning threshold", X, y)
    Note(panel, "Tanking: orange when anyone in your group reaches this much of the threat needed to pull a mob "
        .. "off you.\nNot tanking: orange when you reach this much of the threat needed to pull it off the tank."
        .. "\nAt 100% only the game's own warning is used.", X, y - 18, 290)
    Slider(panel, X, y - 92, "Warn at", 50, 100, 5, "threshold", function(v) return v .. "%" end)
    local pctStatus = Note(panel, "", X, y - 146, 290)
    refreshers[#refreshers + 1] = function() pctStatus:SetText(ThreatPctStatus()) end

    -- Manual tanks
    y = -480
    Header(panel, "Extra tanks", X, y)
    local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    box:SetSize(180, 22)
    box:SetPoint("TOPLEFT", X + 6, y - 20)
    box:SetAutoFocus(false)
    box:SetMaxLetters(48)
    local list = Note(panel, "", X, y - 50)
    refreshers[#refreshers + 1] = function() list:SetText(TankListText()) end

    local function TankName()
        local n = (box:GetText() or ""):match("^%s*(.-)%s*$")
        box:SetText("")
        box:ClearFocus()
        if n ~= "" then return n:lower() end
    end
    local add = Button(panel, "Add", 70, function()
        local n = TankName()
        if n then ns.db.tanks[n] = true; RefreshAll(); Changed() end
    end)
    add:SetPoint("LEFT", box, "RIGHT", 8, 0)
    local remove = Button(panel, "Remove", 80, function()
        local n = TankName()
        if n then ns.db.tanks[n] = nil; RefreshAll(); Changed() end
    end)
    remove:SetPoint("LEFT", add, "RIGHT", 4, 0)
    box:SetScript("OnEnterPressed", function() add:Click() end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    -- Test
    local test = Button(panel, "Preview colors (10s)", 170, function()
        ns.StartTest(10)
        Changed()
    end)
    test:SetPoint("TOPLEFT", X, -560)
    Note(panel, "Shows the four colors you're using right now on the enemy nameplates you can see.", X + 180, -566, 380)

    panel:SetScript("OnShow", RefreshAll)
    -- keep the threat-% status line current while the panel is open
    local elapsed = 0
    panel:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed > 1 then
            elapsed = 0
            RefreshAll()
        end
    end)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, "TankPlates")
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

function ns.OpenOptions()
    if InCombatLockdown() then
        print("|cff33ff99TankPlates|r: options will be available after combat.")
        return
    end
    if category and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(category:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end
