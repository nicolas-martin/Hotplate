--[[
  TankPlates options panel: Esc > Options > AddOns > TankPlates, or /tplates
  Kept compact on purpose: explanations live in hover tooltips.
]]

local ADDON_NAME, ns = ...

-- One set of colors; when you're not tanking the meaning is reversed.
local COLOR_ROWS = {
    { key = "mine",    label = "Safe",         tank = "You're holding it.",           dps = "A tank (or your pet) has it." },
    { key = "caution", label = "Caution",      tank = "Someone is gaining on you.",   dps = "You're getting close to pulling it.",
      slider = "caution" },
    { key = "losing",  label = "Warning",      tank = "You're about to lose it.",     dps = "You're about to pull it off the tank.",
      slider = "threshold" },
    { key = "coTank",  label = "Another tank", tank = "Another tank has it.",         dps = nil },
    { key = "other",   label = "Danger",       tank = "A non-tank has it.",           dps = "It's on you or another non-tank." },
}

-- Threat % step limits. Caution always stays at least GAP below warning.
local CAUTION_MIN, CAUTION_OFF = 30, 100
local WARN_MIN, WARN_FLAG = 35, 100
local STEP, GAP = 5, 5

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
local function Tooltip(frame, title, ...)
    local lines = { ... }
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        for _, line in ipairs(lines) do
            local text = type(line) == "function" and line() or line
            if text then GameTooltip:AddLine(text, nil, nil, nil, true) end
        end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Header(parent, text, x, y)
    local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetText(text)
    return fs
end

local function Checkbox(parent, label, key, ...)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    local text = cb.Text or cb.text
    if not text then
        text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    end
    text:SetFontObject("GameFontHighlight")
    text:SetText(label)
    cb:SetScript("OnClick", function(self)
        ns.db[key] = self:GetChecked() and true or false
        Changed()
    end)
    Tooltip(cb, label, ...)
    refreshers[#refreshers + 1] = function() cb:SetChecked(ns.db[key]) end
    return cb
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

-- A color row: swatch + label. Hovering either shows what the color means.
local function ColorRow(parent, x, y, row)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(20, 20)
    b:SetPoint("TOPLEFT", x, y)

    local border = b:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0.85, 0.85, 0.85, 1)
    local fill = b:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)

    -- label is its own mouse-enabled frame so hovering the text shows help too
    local hover = CreateFrame("Button", nil, parent)
    hover:SetPoint("LEFT", b, "RIGHT", 8, 0)
    hover:SetSize(110, 20)
    local label = hover:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT")
    label:SetText(row.label)

    local function refresh()
        local c = ns.db.colors[row.key]
        fill:SetColorTexture(c[1], c[2], c[3], 1)
    end
    local function pick()
        local c = ns.db.colors[row.key]
        OpenColorPicker(c[1], c[2], c[3], function(r, g, bl)
            ns.db.colors[row.key] = { r, g, bl }
            refresh()
            Changed()
        end)
    end
    b:SetScript("OnClick", pick)
    hover:SetScript("OnClick", pick)

    local tankLine = "|cffffd100Tanking:|r " .. row.tank
    local dpsLine = row.dps and ("|cffffd100Not tanking:|r " .. row.dps) or "|cff888888Not used when you're not tanking.|r"
    Tooltip(b, row.label, tankLine, dpsLine, "|cff888888Click to change the color.|r")
    Tooltip(hover, row.label, tankLine, dpsLine, "|cff888888Click to change the color.|r")

    refreshers[#refreshers + 1] = refresh
    return b
end

-- A compact slider placed on a color row. onSet(v) stores the value and
-- returns nothing; the caller handles linking.
local function RowSlider(parent, anchor, minV, maxV, format, get, onSet, title, ...)
    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(170, 16)
    s:SetPoint("LEFT", anchor, "LEFT", 150, 0)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(STEP)
    s:SetObeyStepOnDrag(true)
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")

    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(6)
    track:SetColorTexture(0.2, 0.2, 0.2, 1)

    local value = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    value:SetPoint("LEFT", s, "RIGHT", 10, 0)
    value:SetWidth(150)
    value:SetJustifyH("LEFT")

    s:SetScript("OnValueChanged", function(self, v)
        v = math.floor(v / STEP + 0.5) * STEP
        value:SetText(format(v))
        if self.updating then return end
        if get() ~= v then onSet(v) end
    end)
    -- no mouse-wheel handling: scrolling the options page must not move the slider
    Tooltip(s, title, ...)

    function s:Sync()
        self.updating = true
        self:SetValue(get())
        value:SetText(format(get()))
        self.updating = false
    end
    refreshers[#refreshers + 1] = function() s:Sync() end
    return s
end

local function Button(parent, text, width, onClick, title, ...)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    if title then Tooltip(b, title, ...) end
    return b
end

----------------------------------------------------------------------------
-- Status line
----------------------------------------------------------------------------
local function StatusShort()
    local role = (ns.PlayerIsTank and ns.PlayerIsTank()) and "Tank" or "Not tanking (reversed)"
    local pct
    if ns.pctSeenReadable and not ns.pctSeenSecret then
        pct = "|cff33ff33readable|r"
    elseif ns.pctSeenReadable and ns.pctSeenSecret then
        pct = "|cffffd100readable in some places|r"
    elseif ns.pctSeenSecret then
        pct = "|cffff8040hidden here|r"
    else
        pct = "|cffaaaaaanot checked yet|r"
    end
    return "|cffaaaaaaColors:|r " .. role .. "    |cffaaaaaaThreat %:|r " .. pct
end

local function StatusDetail()
    if ns.pctSeenSecret and not ns.pctSeenReadable then
        return "The game is hiding threat % here, so Caution can't show and Warning uses the game's own "
            .. "\"about to lose aggro\" flag (about the same as 100%)."
    elseif ns.pctSeenSecret then
        return "Threat % is readable in some places but hidden in others (likely inside instances). "
            .. "Where it's hidden, Caution can't show and Warning uses the game's own flag."
    elseif ns.pctSeenReadable then
        return "Threat % is readable here, so both steps work."
    end
    return "Fight something with a group member nearby to find out whether the game lets addons read threat %."
end

----------------------------------------------------------------------------
-- Panel
----------------------------------------------------------------------------
function ns.BuildOptions()
    if panel then return end
    panel = CreateFrame("Frame")
    panel.name = "TankPlates"
    panel:Hide()

    local X = 16

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", X, -16)
    title:SetText("TankPlates")

    local enable = Checkbox(panel, "Enable", "enabled", "Turn TankPlates on or off.")
    enable:SetPoint("TOPLEFT", X, -44)
    local pulse = Checkbox(panel, "Flash warnings", "pulse",
        "Bars in the Warning color pulse so they catch your eye.")
    pulse:SetPoint("TOPLEFT", X + 150, -44)

    -- Colors, with the threat % steps on their rows
    local colorsHeader = CreateFrame("Frame", nil, panel)
    colorsHeader:SetPoint("TOPLEFT", X, -86)
    colorsHeader:SetSize(240, 16)
    local h = colorsHeader:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    h:SetPoint("LEFT")
    h:SetText("Colors")
    local hs = colorsHeader:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hs:SetPoint("LEFT", h, "RIGHT", 8, 0)
    hs:SetText("(hover for details)")
    colorsHeader:EnableMouse(true)
    Tooltip(colorsHeader, "Colors",
        "Colors follow your role. In a tank role or spec they describe your aggro; otherwise the meaning is "
        .. "reversed: green is still good, red is still bad.",
        "Other players count as tanks when their group role is Tank.")

    local stepHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    stepHeader:SetPoint("TOPLEFT", X + 150, -86)
    stepHeader:SetText("Threat %")

    local cautionSlider, warnSlider
    local db = function() return ns.db end

    local function SetCaution(v)
        db().caution = v
        -- keep Warning above Caution (Off doesn't push anything)
        if v < CAUTION_OFF and db().threshold < v + GAP then
            db().threshold = math.min(WARN_FLAG, v + GAP)
            warnSlider:Sync()
        end
        Changed()
    end
    local function SetWarn(v)
        db().threshold = v
        -- keep Caution below Warning
        if db().caution < CAUTION_OFF and db().caution > v - GAP then
            db().caution = math.max(CAUTION_MIN, v - GAP)
            cautionSlider:Sync()
        end
        Changed()
    end

    for i, row in ipairs(COLOR_ROWS) do
        local swatch = ColorRow(panel, X, -110 - (i - 1) * 30, row)
        if row.slider == "caution" then
            cautionSlider = RowSlider(panel, swatch, CAUTION_MIN, CAUTION_OFF,
                function(v) return v >= CAUTION_OFF and "Disabled" or ("at " .. v .. "% threat") end,
                function() return db().caution end, SetCaution,
                "Caution step",
                "|cffffd100Tanking:|r turns yellow when anyone in your group reaches this much of the threat "
                    .. "needed to pull a mob off you.",
                "|cffffd100Not tanking:|r turns yellow when you reach this much of the threat needed to pull it "
                    .. "off the tank.",
                "Always stays below Warning; moving it up pushes Warning up. Slide all the way right to disable it.")
        elseif row.slider == "threshold" then
            warnSlider = RowSlider(panel, swatch, WARN_MIN, WARN_FLAG,
                function(v) return v >= WARN_FLAG and "Game warning only" or ("at " .. v .. "% threat") end,
                function() return db().threshold end, SetWarn,
                "Warning step",
                "|cffffd100Tanking:|r turns orange when anyone in your group reaches this much of the threat "
                    .. "needed to pull a mob off you.",
                "|cffffd100Not tanking:|r turns orange when you reach this much of the threat needed to pull it "
                    .. "off the tank.",
                "The game's own \"about to lose aggro\" warning always triggers it too. All the way right, only "
                    .. "the game's warning is used. Moving it below Caution pushes Caution down.")
        end
    end

    -- Buttons
    local reset = Button(panel, "Reset to defaults", 140, function()
        for k, c in pairs(ns.DEFAULTS.colors) do ns.db.colors[k] = { c[1], c[2], c[3] } end
        ns.db.caution, ns.db.threshold = ns.DEFAULTS.caution, ns.DEFAULTS.threshold
        RefreshAll()
        Changed()
    end, "Reset to defaults", "Restore the default colors and threat % steps (Caution 70%, Warning 90%).")
    reset:SetPoint("TOPLEFT", X, -268)
    local preview = Button(panel, "Preview (10s)", 120, function()
        ns.StartTest(10)
        Changed()
    end, "Preview", "Shows the colors you're using right now on the enemy nameplates you can see, for 10 seconds.")
    preview:SetPoint("LEFT", reset, "RIGHT", 8, 0)

    -- One-line status, details on hover
    local status = CreateFrame("Frame", nil, panel)
    status:SetPoint("TOPLEFT", X, -302)
    status:SetSize(420, 16)
    status:EnableMouse(true)
    local statusText = status:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    statusText:SetPoint("LEFT")
    Tooltip(status, "Status", StatusDetail)
    refreshers[#refreshers + 1] = function() statusText:SetText(StatusShort()) end

    panel:SetScript("OnShow", RefreshAll)
    local elapsed = 0
    panel:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed > 1 then
            elapsed = 0
            statusText:SetText(StatusShort())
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
