local ADDON, ns = ...

-- SAO Frames: the tabbed settings window (/sao).
--
-- Left: a column of SAO menu tabs. Right: the selected tab's page (scrolls with the
-- mouse wheel when it is taller than the panel). Every control runs the matching
-- /sao command, so the window and the slash commands always behave the same.
--
-- Public: ns.OptionsToggle(forceShow), ns.OptionsRefresh(), ns.OptionsShown()
-- (ns.RefreshWhatsNew is the same as ns.OptionsRefresh).

local ACCENT_R, ACCENT_G, ACCENT_B = 0.40, 0.85, 1.00
local STEEL_R, STEEL_G, STEEL_B = 0.88, 0.92, 0.96
local MUTED = 0.65
local FALLBACK_FONT = "Fonts\\FRIZQT__.TTF"

local WIN_W, WIN_H = 700, 560
local HEADER_H = 46
local NAV_X, NAV_W = 12, 150
local PANEL_X = NAV_X + NAV_W + 10           -- 172
local PANEL_W = WIN_W - PANEL_X - 12         -- 516
local PANEL_TOP = -(HEADER_H + 8)            -- -54
local BOTTOM_PAD = 14
local PANEL_H = WIN_H + PANEL_TOP - BOTTOM_PAD
local PAD = 14                               -- inner padding of a page
local CHILD_W = PANEL_W - 2                  -- scroll child width (panel minus its border)
local ROW_W = CHILD_W - PAD * 2

local win                 -- the window (built on first use)
local widgets = {}        -- everything with a Refresh function
local pages = {}          -- key -> page
local tabs = {}           -- ordered tab buttons
local currentTab

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function DB() return (ns.GetDB and ns.GetDB()) or SAOFramesDB end

local function Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function AddonVersion()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if not get then return "?" end
    local ok, v = pcall(get, ADDON, "Version")
    return ok and type(v) == "string" and v or "?"
end

local function HasNew()
    if not ns.HasUnseenChangelog then return false end
    local ok, v = pcall(ns.HasUnseenChangelog)
    return ok and v and true or false
end

-- Regular / bold SAO font when it loaded, else the client font. SetFont doesn't
-- reliably report failure, so check with GetFont that it took.
local function SetFont(fs, size, bold, flags)
    flags = flags or ""
    local path = bold and (ns.fontBoldPath or ns.fontPath) or ns.fontPath
    local ok = false
    if path then
        pcall(fs.SetFont, fs, path, size, flags)
        ok = fs:GetFont() ~= nil
    end
    if not ok then
        pcall(fs.SetFont, fs, FALLBACK_FONT, size, flags)
        if not fs:GetFont() then fs:SetFont(STANDARD_TEXT_FONT, size, flags) end
    end
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.9)
    fs:SetTextColor(1, 1, 1)
end

local function NewText(parent, size, bold, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    SetFont(fs, size, bold)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- 1 px border; returns the four textures so hover states can change them.
local function AddBorder(f, a, layer)
    local t = {}
    for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local b = f:CreateTexture(nil, layer or "BORDER")
        b:SetColorTexture(STEEL_R, STEEL_G, STEEL_B, a or 0.6)
        if side == "TOP" or side == "BOTTOM" then
            b:SetPoint(side .. "LEFT"); b:SetPoint(side .. "RIGHT"); b:SetHeight(1)
        else
            b:SetPoint("TOP" .. side); b:SetPoint("BOTTOM" .. side); b:SetWidth(1)
        end
        t[i] = b
    end
    return t
end

local function BorderAlpha(t, a)
    for _, b in ipairs(t) do b:SetColorTexture(STEEL_R, STEEL_G, STEEL_B, a) end
end

local function Gradient(tex, r1, g1, b1, a1, r2, g2, b2, a2)
    tex:SetColorTexture(1, 1, 1, 1)
    tex:SetGradient("VERTICAL", CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2))
end

local function Click()
    if PlaySound and SOUNDKIT and SOUNDKIT.U_CHAT_SCROLL_BUTTON then
        pcall(PlaySound, SOUNDKIT.U_CHAT_SCROLL_BUTTON)
    end
end

local function Register(w)
    widgets[#widgets + 1] = w
    return w
end

local function Run(cmd)
    if SlashCmdList and SlashCmdList.SAOFRAMES then SlashCmdList.SAOFRAMES(cmd) end
    if ns.OptionsRefresh then ns.OptionsRefresh() end
end

local function Confirm(text, cmd)
    if ns.OptionsConfirm then ns.OptionsConfirm(text, cmd) else Run(cmd) end
end

local function Cmd(cmd) return function() Run(cmd) end end

-- Getter for a saved boolean. defaultOn: nil counts as on (db.x ~= false).
local function Saved(key, defaultOn)
    return function()
        local db = DB()
        if not db then return false end
        if defaultOn then return db[key] ~= false end
        return db[key] and true or false
    end
end

-- The castbar command doesn't reload by itself, so this popup runs it, then reloads.
if StaticPopupDialogs then
    StaticPopupDialogs["SAOFRAMES_OPT_CASTBAR"] = {
        text = "Switch the player cast bar to %s? This reloads your UI.",
        button1 = YES, button2 = NO,
        OnAccept = function()
            local inCombat = InCombatLockdown and InCombatLockdown()
            Run("castbar") -- in combat this just prints "can't change frames in combat"
            if not inCombat then ReloadUI() end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
end

-- Same for the SAO action bars: /sao bars flips the saved switch, the popup reloads.
if StaticPopupDialogs then
    StaticPopupDialogs["SAOFRAMES_OPT_BARS"] = {
        text = "Turn SAO action bars %s? This reloads your UI.",
        button1 = YES, button2 = NO,
        OnAccept = function()
            local inCombat = InCombatLockdown and InCombatLockdown()
            local blocked = ns.BarsBlockedBy and ns.BarsBlockedBy()
            Run("bars") -- prints the reason and changes nothing when blocked or in combat
            if not inCombat and not blocked then ReloadUI() end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------

-- SAO steel button. textFn: string or function returning the label.
local function NewButton(parent, w, h, textFn, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h or 24)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    local shine = b:CreateTexture(nil, "ARTWORK")
    shine:SetPoint("TOPLEFT", 1, -1); shine:SetPoint("TOPRIGHT", -1, -1)
    shine:SetHeight(1)
    shine:SetColorTexture(1, 1, 1, 0.10)
    local border = AddBorder(b, 0.55)
    b.label = NewText(b, 11)
    b.label:SetPoint("LEFT", 6, 0); b.label:SetPoint("RIGHT", -6, 0)
    b.label:SetJustifyH("CENTER")
    local function Paint(hover)
        if hover then
            Gradient(bg, 0.15, 0.22, 0.29, 0.98, 0.24, 0.32, 0.41, 0.98)
            BorderAlpha(border, 0.95)
        else
            Gradient(bg, 0.09, 0.11, 0.15, 0.95, 0.17, 0.20, 0.25, 0.95)
            BorderAlpha(border, 0.55)
        end
    end
    Paint(false)
    b:SetScript("OnEnter", function() Paint(true) end)
    b:SetScript("OnLeave", function() Paint(false) end)
    b:SetScript("OnClick", function() Click(); onClick() end)
    b.Refresh = function()
        local t = textFn
        if type(textFn) == "function" then
            local ok, v = pcall(textFn)
            t = ok and v or ""
        end
        b.label:SetText(t or "")
    end
    b.Refresh()
    return Register(b)
end

-- Label (+ optional muted description) on the left of a row; `reserve` px on the
-- right are kept free for the row's control.
local function RowLabels(row, label, desc, reserve)
    local text = NewText(row, 12)
    text:SetText(label)
    local d
    if desc then
        text:SetPoint("TOPLEFT", 10, -5)
        text:SetPoint("TOPRIGHT", row, "TOPRIGHT", -reserve, -5)
        d = NewText(row, 10)
        d:SetTextColor(MUTED, MUTED, MUTED)
        d:SetPoint("TOPLEFT", 10, -21)
        d:SetPoint("TOPRIGHT", row, "TOPRIGHT", -reserve, -21)
        d:SetText(desc)
    else
        text:SetPoint("LEFT", 10, 0)
        text:SetPoint("RIGHT", row, "RIGHT", -reserve, 0)
    end
    return text, d
end

local function RowHeight(desc) return desc and 38 or 28 end

-- Faint separator under a row.
local function RowRule(row)
    local sep = row:CreateTexture(nil, "BORDER")
    sep:SetColorTexture(STEEL_R, STEEL_G, STEEL_B, 0.07)
    sep:SetPoint("BOTTOMLEFT", 6, 0); sep:SetPoint("BOTTOMRIGHT", -6, 0)
    sep:SetHeight(1)
end

-- Page layout ---------------------------------------------------------------

local function UpdateThumb(page)
    local sf, child = page.sf, page.child
    local viewH, total = sf:GetHeight() or 0, child:GetHeight() or 0
    if viewH <= 0 or total <= viewH + 1 then
        page.thumb:Hide(); page.track:Hide()
        sf:SetVerticalScroll(0)
        return
    end
    local max = total - viewH
    local cur = Clamp(sf:GetVerticalScroll() or 0, 0, max)
    sf:SetVerticalScroll(cur)
    local th = math.max(24, viewH * viewH / total)
    page.thumb:SetHeight(th)
    page.thumb:SetPoint("TOPRIGHT", sf, "TOPRIGHT", -3, -((viewH - th) * cur / max))
    page.track:Show(); page.thumb:Show()
end

local function NewPage(panel, key)
    local sf = CreateFrame("ScrollFrame", nil, panel)
    sf:SetPoint("TOPLEFT", 1, -1); sf:SetPoint("BOTTOMRIGHT", -1, 1)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(CHILD_W, 1)
    sf:SetScrollChild(child)
    local page = { key = key, sf = sf, child = child, y = -12 }
    local track = sf:CreateTexture(nil, "ARTWORK")
    track:SetColorTexture(STEEL_R, STEEL_G, STEEL_B, 0.08)
    track:SetPoint("TOPRIGHT", -3, -4); track:SetPoint("BOTTOMRIGHT", -3, 4)
    track:SetWidth(3)
    local thumb = sf:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.6)
    thumb:SetWidth(3)
    page.track, page.thumb = track, thumb
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, child:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(Clamp(self:GetVerticalScroll() - delta * 40, 0, max))
        UpdateThumb(page)
    end)
    sf:SetScript("OnShow", function() UpdateThumb(page) end)
    sf:Hide()
    pages[key] = page
    return page
end

local function Place(page, w, h)
    w:SetPoint("TOPLEFT", page.child, "TOPLEFT", PAD, page.y)
    page.y = page.y - h
end

local function FinishPage(page)
    page.child:SetHeight(-page.y + BOTTOM_PAD)
end

-- Section header: uppercase accent label, small diamond, thin accent rule.
local function Header(page, text)
    if page.y < -12 then page.y = page.y - 10 end
    local holder = CreateFrame("Frame", nil, page.child)
    holder:SetSize(ROW_W, 18)
    Place(page, holder, 24)
    local dot = holder:CreateTexture(nil, "ARTWORK")
    dot:SetSize(5, 5)
    dot:SetPoint("LEFT", 4, 0)
    dot:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 1)
    if dot.SetRotation then pcall(dot.SetRotation, dot, math.pi / 4) end
    local fs = NewText(holder, 11, true)
    fs:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
    fs:SetPoint("LEFT", dot, "RIGHT", 7, 0)
    fs:SetText(string.upper(text))
    local rule = holder:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.45)
    rule:SetHeight(1)
    rule:SetPoint("LEFT", fs, "RIGHT", 10, 0)
    rule:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
end

-- Toggle row: whole row clickable, SAO pill switch on the right.
-- available (optional): returns false when the feature's module isn't loaded, or
-- false plus a short reason that replaces the description while it's unavailable.
local function Toggle(page, label, desc, getter, onClick, available)
    local h = RowHeight(desc)
    local row = CreateFrame("Button", nil, page.child)
    row:SetSize(ROW_W, h)
    Place(page, row, h + 2)
    RowRule(row)
    local hover = row:CreateTexture(nil, "BACKGROUND")
    hover:SetAllPoints()
    hover:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.08)
    hover:Hide()
    local bar = row:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("TOPLEFT", 0, -3); bar:SetPoint("BOTTOMLEFT", 0, 3)
    bar:SetWidth(2)
    bar:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.9)
    bar:Hide()

    -- switch: track + border + knob (plain textures; only the row takes the mouse)
    local sw = CreateFrame("Frame", nil, row)
    sw:SetSize(36, 16)
    sw:SetPoint("RIGHT", -8, 0)
    local track = sw:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    local swBorder = AddBorder(sw, 0.7)
    local knob = sw:CreateTexture(nil, "OVERLAY")
    knob:SetSize(14, 12)
    local state = NewText(row, 9, true)
    state:SetPoint("RIGHT", sw, "LEFT", -8, 0)
    state:SetJustifyH("RIGHT")
    state:SetWidth(28)

    local text, d = RowLabels(row, label, desc, 90)
    local origDesc = desc

    row.Refresh = function()
        local avail, why, note = true, nil, nil -- note: shown instead of the description while usable
        if available then
            local a, r, n = available()
            avail, why, note = a and true or false, r, n
        end
        local on = false
        if avail then
            local ok, v = pcall(getter)
            on = ok and v and true or false
        end
        knob:ClearAllPoints()
        if on then
            track:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.85)
            knob:SetPoint("RIGHT", -2, 0)
            knob:SetColorTexture(1, 1, 1, 1)
            BorderAlpha(swBorder, 0.9)
            state:SetText("ON"); state:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
        else
            track:SetColorTexture(0.04, 0.05, 0.07, 0.95)
            knob:SetPoint("LEFT", 2, 0)
            knob:SetColorTexture(0.55, 0.60, 0.66, 1)
            BorderAlpha(swBorder, 0.55)
            state:SetText("OFF"); state:SetTextColor(MUTED, MUTED, MUTED)
        end
        text:SetAlpha(avail and 1 or 0.45)
        if d then d:SetText(avail and (note or origDesc) or why or "Not loaded - see /sao errors") end
    end
    row:SetScript("OnEnter", function() hover:Show(); bar:Show() end)
    row:SetScript("OnLeave", function() hover:Hide(); bar:Hide() end)
    row:SetScript("OnClick", function() Click(); onClick() end)
    row.Refresh()
    return Register(row)
end

-- Stepper row: label on the left, [-] value [+] on the right.
-- available (optional): like Toggle's; while it returns false the row is dimmed,
-- the buttons do nothing and the reason (if any) replaces the description.
local function Stepper(page, label, desc, getter, fmt, onStep, available)
    local h = RowHeight(desc)
    local row = CreateFrame("Frame", nil, page.child)
    row:SetSize(ROW_W, h)
    Place(page, row, h + 2)
    RowRule(row)
    local step = onStep
    if available then
        step = function(dir) if available() then onStep(dir) end end
    end
    local plus = NewButton(row, 24, 22, "+", function() step(1) end)
    plus:SetPoint("RIGHT", -8, 0)
    local val = NewText(row, 12, true)
    val:SetJustifyH("CENTER")
    val:SetWidth(54)
    val:SetPoint("RIGHT", plus, "LEFT", -2, 0)
    val:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
    local minus = NewButton(row, 24, 22, "-", function() step(-1) end)
    minus:SetPoint("RIGHT", val, "LEFT", -2, 0)
    local text, d = RowLabels(row, label, desc, 126)
    row.Refresh = function()
        local ok, v = pcall(getter)
        val:SetText(ok and type(v) == "number" and fmt:format(v) or "-")
        if available then
            local a, why = available()
            text:SetAlpha(a and 1 or 0.45); val:SetAlpha(a and 1 or 0.45)
            plus:SetAlpha(a and 1 or 0.45); minus:SetAlpha(a and 1 or 0.45)
            if d then d:SetText(a and desc or why or desc) end
        end
    end
    row.Refresh()
    return Register(row)
end

-- Row with a label (+ description) and a value button on the right.
-- available (optional): as for Stepper.
local function ChoiceRow(page, label, desc, w, textFn, onClick, available)
    local h = RowHeight(desc)
    local row = CreateFrame("Frame", nil, page.child)
    row:SetSize(ROW_W, h)
    Place(page, row, h + 2)
    RowRule(row)
    local click = onClick
    if available then
        click = function() if available() then onClick() end end
    end
    local b = NewButton(row, w, 22, textFn, click)
    b:SetPoint("RIGHT", -8, 0)
    local text, d = RowLabels(row, label, desc, w + 20)
    if available then
        row.Refresh = function()
            local a, why = available()
            text:SetAlpha(a and 1 or 0.45); b:SetAlpha(a and 1 or 0.45)
            if d then d:SetText(a and desc or why or desc) end
        end
        row.Refresh()
        Register(row)
    end
    return row
end

-- A row of buttons: list of { text, width, onClick }.
local function ButtonRow(page, list)
    local row = CreateFrame("Frame", nil, page.child)
    row:SetSize(ROW_W, 30)
    Place(page, row, 34)
    local x = 10
    for _, spec in ipairs(list) do
        local b = NewButton(row, spec[2], 24, spec[1], spec[3])
        b:SetPoint("LEFT", x, 0)
        x = x + spec[2] + 10
    end
    return row
end

---------------------------------------------------------------------------
-- Tab pages
---------------------------------------------------------------------------

local function StepCmd(key, step, lo, hi, fmt, cmd)
    return function(dir)
        local db = DB()
        if not db or type(db[key]) ~= "number" then return end
        Run((cmd .. " " .. fmt):format(Clamp(db[key] + dir * step, lo, hi)))
    end
end

local function SavedNum(key) return function() local db = DB(); return db and db[key] end end

local function BuildGeneral(p)
    Header(p, "Layout")
    ButtonRow(p, {
        { function() local db = DB(); return (db and db.locked) and "Unlock frames" or "Lock frames" end, 150,
          function() local db = DB(); Run((db and db.locked) and "unlock" or "lock") end },
        { "Reset positions", 150,
          function() Confirm("Reset all SAO Frames positions and sizes?", "reset") end },
    })
    Toggle(p, "Show grid while unlocked", "Alignment lines appear while you move frames",
        Saved("grid"), Cmd("grid"))
    Toggle(p, "Snap frames to the grid", "Dropped frames line up with the nearest grid line",
        Saved("snap"), Cmd("snap"))
    Stepper(p, "Grid spacing", "Distance between grid lines", SavedNum("gridSize"), "%d",
        function(dir)
            local db = DB()
            if not db or type(db.gridSize) ~= "number" then return end
            local steps, cur = ns.GRID_STEPS or { 4, 8, 12, 16, 24, 32, 48, 64, 96, 128 }, db.gridSize
            local pick = cur
            if dir > 0 then
                for i = 1, #steps do if steps[i] > cur then pick = steps[i]; break end end
            else
                for i = #steps, 1, -1 do if steps[i] < cur then pick = steps[i]; break end end
            end
            if pick ~= cur then Run(("gridsize %d"):format(pick)) end
        end)
    Stepper(p, "Frame size", "Scale of the player, target, focus and party frames",
        SavedNum("scale"), "%.2f", StepCmd("scale", 0.05, 0.5, 2, "%.2f", "scale"))
    Stepper(p, "Raid frame size", "Scale of the raid frames", SavedNum("raidScale"), "%.2f",
        StepCmd("raidScale", 0.05, 0.4, 2, "%.2f", "raidscale"))

    Header(p, "Appearance")
    Toggle(p, "SAO font", "SAO-style lettering from Fonts\\SAOUI.ttf. Reloads the UI",
        Saved("saoFont"), function()
            local db = DB()
            Confirm("Switch the SAO font? This reloads your UI.", (db and db.saoFont) and "font off" or "font on")
        end)
    Toggle(p, "Dark background behind frames", "Dark panel behind the player, target and party frames",
        Saved("background"), Cmd("bg"))
    Toggle(p, "Smooth bar animation", "Bars glide to new values instead of jumping",
        Saved("smooth"), Cmd("smooth"))
    Toggle(p, "Minimap button", "Left-click opens settings, right-click locks / unlocks",
        Saved("minimapButton", true), Cmd("minimap"))

    Header(p, "Blizzard UI")
    Toggle(p, "Hide Blizzard unit and raid frames", "Hides the default frames SAO replaces. Reloads the UI",
        Saved("hideBlizzard"),
        function() Confirm("Toggle Blizzard's unit and raid frames? This reloads your UI.", "blizz") end)
    Toggle(p, "Hide Blizzard raid tools tab", "The markers / ready check tab on the left edge. Reloads the UI",
        Saved("hideRaidTools"),
        function() Confirm("Toggle Blizzard's raid tools tab (markers, ready check)? This reloads your UI.", "raidtools") end)
end

local function BuildUnitFrames(p)
    Header(p, "Health bars")
    Toggle(p, "Show incoming heals", "Pale green fill for heals on the way",
        Saved("healPredict"), Cmd("heals"))
    Toggle(p, "Show shields (absorbs)", "Pale blue layer for damage shields",
        Saved("absorbs"), Cmd("absorbs"))
    Toggle(p, "Target frame bar always red on enemies", "Your selected enemy's bar stays red instead of threat colors",
        Saved("targetRed", true), Cmd("targetred"))

    Header(p, "Details")
    Toggle(p, "Guild names under player names", "<Guild> line on unit frames and nameplates",
        Saved("guildNames", true), Cmd("guilds"))
    Toggle(p, "Floating Z's while resting", "Little Z's drift over your frame in inns and cities",
        Saved("restZ", true), Cmd("restz"))
    Toggle(p, "Leader & assist markers", "Crown on the party/raid leader, flag on raid assists",
        Saved("leaderIcon", true), Cmd("leader"))
    Toggle(p, "Elite / rare / boss borders", "Gold, silver and red borders for tougher enemies",
        Saved("eliteBorders"), Cmd("elite"))
    Toggle(p, "Color enemy levels by difficulty", "Gray, green, white, orange or red by how hard the enemy is",
        Saved("levelColors"), Cmd("levels"))
    Toggle(p, "Enemy target: show only my debuffs", "Hides other players' debuffs on hostile targets",
        Saved("targetOnlyMine"), Cmd("targetdebuffs"))
    Toggle(p, "Alliance / Horde crest on players", "Faction crest on target and focus when it's a player",
        Saved("factionIcon", true), Cmd("faction"))
    Toggle(p, "Race name on players", "Shows the race (Human, Orc...) on target and focus",
        Saved("raceText"), Cmd("race"))

    Header(p, "Party")
    Toggle(p, "Show yourself in the party frames", "Your own frame at the top of the party column",
        Saved("partySelf"), Cmd("partyself"))
    Toggle(p, "Party pets", "Small pet bars under party members",
        Saved("partyPets"), Cmd("partypets"))

    Header(p, "Raid")
    Toggle(p, "Raid power bars for everyone (not just healers)", "Off: only healers show a mana bar in raid frames",
        Saved("raidPowerAll"), Cmd("raidpower"))
    Toggle(p, "Show yourself in the raid frames", "Off: your own frame is left out of the raid groups",
        Saved("raidSelf", true), Cmd("raidself"))
    Toggle(p, "Raid pets", "Pet frames to the right of the raid groups",
        Saved("raidPets"), Cmd("raidpets"))

    Header(p, "Cast bar")
    Toggle(p, "Seconds left on cast bars", "Small countdown on the right of every cast bar",
        Saved("castTimer", true), Cmd("casttime"))
    ChoiceRow(p, "Player cast bar", "SAO bar, Blizzard's, or none at all. Reloads the UI",
        150, function()
            local db = DB()
            local m = db and db.playerCastMode
            if not m then m = (db and db.playerCast == false) and "blizzard" or "sao" end
            return m == "blizzard" and "Blizzard's" or m == "none" and "None" or "SAO (movable)"
        end, function()
            if StaticPopupDialogs and StaticPopupDialogs["SAOFRAMES_OPT_CASTBAR"] then
                local db = DB()
                local m = db and db.playerCastMode
                if not m then m = (db and db.playerCast == false) and "blizzard" or "sao" end
                local nextLabel = m == "sao" and "Blizzard's" or m == "blizzard" and "none (hidden)" or "the SAO bar"
                StaticPopup_Show("SAOFRAMES_OPT_CASTBAR", nextLabel)
            else
                Run("castbar")
            end
        end)
    Toggle(p, "Target cast bar", "Cast bar under your target's frame",
        Saved("targetCast", true), Cmd("targetcast"))
    Toggle(p, "Focus cast bar", "Cast bar under your focus's frame",
        Saved("focusCast", true), Cmd("focuscast"))
end

local function ThreatRoleText()
    local db = DB()
    local r = db and db.threatRole
    return r == "auto" and "Auto (stance / spec)" or r == "TANK" and "Tank" or "DPS / Healer"
end

local function BuildNameplates(p)
    Header(p, "General")
    Toggle(p, "SAO nameplates", "SAO-styled health bars over units. Reloads the UI",
        Saved("nameplates"),
        function() Confirm("Toggle SAO nameplates? This reloads your UI.", "plates") end)
    Toggle(p, "Power bars under enemy nameplates", "Slim mana / rage / energy bar under enemy health",
        Saved("plateMana", true), Cmd("platemana"))

    Header(p, "Friendly")
    Toggle(p, "Friendly player health bars", "Health bars instead of name-only plates for friendly players",
        Saved("friendlyPlates"), Cmd("friendly"))
    Toggle(p, "Friendly NPC health bars", "Health bars for friendly NPCs too (busy in cities)",
        Saved("friendlyNPCs"), Cmd("friendlynpcs"))
    Toggle(p, "Dungeon friendly plates: class colors, no realm", "Inside dungeons: class-colored names, realm names hidden",
        Saved("dungeonFriendlyStyle", true), Cmd("dungeonplates"))
    Toggle(p, "Clicks pass through friendly nameplates", "Clicks reach the world instead of a friendly plate",
        Saved("friendlyClickThrough", true), Cmd("clickthrough"))

    Header(p, "Threat")
    Toggle(p, "Threat glow and aggro arrows", "Glowing bar edges and arrows show who has aggro",
        Saved("threat"), Cmd("threat"))
    Toggle(p, "Color enemy health bars by threat", "Enemy bars change color with your threat in combat",
        Saved("threatBars"), Cmd("threatbars"))
    ChoiceRow(p, "Threat role", "Which threat colors count as good: tank or DPS / healer",
        150, ThreatRoleText, Cmd("tank"))
end

local function Module(getterName)
    return function() local fn = ns[getterName]; return fn and fn() end,
           function() return ns[getterName] ~= nil end
end

-- savedKey (optional): read the saved setting the command toggles (db[savedKey].enabled,
-- nil = on) instead of the module's "is it applied" getter, so a click always flips it.
local function ModToggle(p, label, desc, getterName, cmd, savedKey)
    local getter, available = Module(getterName)
    if savedKey then
        getter = function()
            local db = DB()
            local s = db and db[savedKey]
            return not (type(s) == "table" and s.enabled == false)
        end
    end
    Toggle(p, label, desc, getter, Cmd(cmd), available)
end

local function BuildWindows(p)
    Header(p, "SAO windows")
    ModToggle(p, "Damage / heal meter", "Small SAO panel with damage and healing done", "IsMeterShown", "meter")
    ModToggle(p, "SAO chat windows", "SAO-styled chat frames and tabs", "IsChatEnabled", "chat")
    ModToggle(p, "SAO social menu button", "Menu button for friends, guild and group", "IsSocialEnabled", "socialtoggle")
    do -- reads the saved choice (what /sao loot flips), not "currently active"
        local _, available = Module("IsLootEnabled")
        Toggle(p, "SAO need / greed / pass rolls", "Roll on group loot in SAO-styled popups",
            function() local fn = ns.LootWanted or ns.IsLootEnabled; return fn and fn() end, Cmd("loot"), available)
    end
    ModToggle(p, "SAO loot window", "SAO window when you loot a corpse or chest", "IsLootWindowEnabled", "lootwindow", "lootWindow")
    ModToggle(p, "SAO trade window", "SAO-styled player-to-player trade window", "IsTradeEnabled", "trade")
    ModToggle(p, "SAO vendor (buy / sell) window", "SAO buy, sell and buyback window at vendors", "IsMerchantEnabled", "merchant")
    ModToggle(p, "SAO quest and NPC talk windows", "SAO windows for quest givers and NPC chat", "IsQuestEnabled", "quest")

    Header(p, "Previews")
    ButtonRow(p, {
        { "Preview loot roll", 150, Cmd("loottest") },
        { "Preview loot window", 150, Cmd("lootwindowtest") },
        { "Preview trade window", 150, Cmd("tradetest") },
    })
end

local function WhatsNewText()
    return HasNew() and "|cffffd24dNEW|r  What's new" or "What's new"
end

local function OpenChangelog()
    if ns.ShowChangelog then ns.ShowChangelog() end
    if ns.OptionsRefresh then ns.OptionsRefresh() end
end

local function BuildExtras(p)
    Header(p, "Notices")
    Toggle(p, "Rare enemy system notice", "System message when a rare enemy's nameplate appears",
        Saved("rareNotice", true), Cmd("rarenotice"))
    Toggle(p, "Chime with the rare notice", "Plays a chime along with the notice",
        Saved("rareSound", true), Cmd("raresound"))
    Toggle(p, "Whisper popup", "SAO message card when someone whispers you",
        Saved("whisperPopup", true), Cmd("whisper"), function() return ns.WhisperToggle ~= nil end)
    ButtonRow(p, {
        { "Preview whisper popup", 170, Cmd("whispertest") },
    })

    Header(p, "Bars")
    Toggle(p, "SAO stance bar", "Forms, stances and stealth in a movable SAO bar",
        Saved("stanceBar", true), Cmd("stance"), function() return ns.StanceToggle ~= nil end)
    Toggle(p, "SAO totem bar", "Active totems with timers in a movable SAO bar",
        Saved("totemBar", true), Cmd("totems"), function() return ns.TotemToggle ~= nil end)

    Header(p, "Travel")
    Toggle(p, "Flight path timer", "Countdown bar while you ride a flight path",
        Saved("flightTimer", true), Cmd("flight"))

    Header(p, "Tools")
    ButtonRow(p, {
        { "Debug report", 150, Cmd("debug") },
        { "List / commands", 150, Cmd("help") },
        { WhatsNewText, 150, OpenChangelog },
    })
end

-- Action Bars tab. Settings go through ns.BarsSet / ns.BarsGet (SAOBars.lua);
-- global keys use barIndex nil, cue switches use dotted keys ("cues.proc").
local BAR_DEFAULTS = { enabled = true, buttons = 12, layout = "grid", spacing = 6, size = 40,
    scale = 1, arcRadius = 150, arcSpan = 140 }
local BAR_COLS = { 12, 12, 1, 3, 12 }
local BARS_GLOBAL_DEFAULTS = { fadeOOC = false, fadeAlpha = 0.25, showGrid = false,
    ["cues.proc"] = true, ["cues.range"] = true, ["cues.mana"] = true, ["cues.cdText"] = true }

local function BarDefault(b, key)
    if not b then return BARS_GLOBAL_DEFAULTS[key] end
    if key == "cols" then return BAR_COLS[b] end
    if b == 5 and key == "buttons" then return 7 end
    if b == 5 and key == "layout" then return "arc" end
    return BAR_DEFAULTS[key]
end

local function BarGet(b, key)
    local v
    if ns.BarsGet then
        local ok, r = pcall(ns.BarsGet, b, key)
        if ok then v = r end
    end
    if v == nil then v = BarDefault(b, key) end
    return v
end

local function BarSet(b, key, value)
    if not ns.BarsSet then return end
    local ok, err = pcall(ns.BarsSet, b, key, value)
    if not ok and ns.LogError then pcall(ns.LogError, "bars options: " .. tostring(err)) end
    if not b and ns.BarsApplyCues then pcall(ns.BarsApplyCues) end
    if ns.OptionsRefresh then ns.OptionsRefresh() end
end

-- The saved switch differs from this session's bars (turned on or off without a reload yet).
local function BarsPending()
    if not (ns.BarsActive and ns.BarsIsEnabled) then return false end
    return (ns.BarsActive() and true or false) ~= (ns.BarsIsEnabled() and true or false)
end

-- Everything but the main switch: usable only while the bars are on (and built).
local function BarsAvailable()
    if not ns.BarsSet then return false, "Not loaded - see /sao errors" end
    local blocker = ns.BarsBlockedBy and ns.BarsBlockedBy()
    if blocker then return false, "Off while " .. tostring(blocker) .. " is loaded" end
    if BarsPending() then return false, "Reload to apply" end
    if not (ns.BarsIsEnabled and ns.BarsIsEnabled()) then return false, "Turn on SAO action bars first" end
    return true
end

local function BarsToggleRow(p, label, desc, b, key)
    Toggle(p, label, desc, function() return BarGet(b, key) == true end,
        function() if BarsAvailable() then BarSet(b, key, not (BarGet(b, key) == true)) end end,
        BarsAvailable)
end

local function BarStepper(p, label, desc, b, key, step, lo, hi, fmt, available)
    Stepper(p, label, desc, function() return BarGet(b, key) end, fmt, function(dir)
        local cur = BarGet(b, key)
        if type(cur) ~= "number" then return end
        local v = Clamp(cur + dir * step, lo, hi)
        v = math.floor(v * 100 + 0.5) / 100 -- no 0.9500000001 from float steps
        BarSet(b, key, v)
    end, available or BarsAvailable)
end

local function BuildActionBars(p)
    Header(p, "SAO action bars")
    Toggle(p, "Use SAO action bars", "Replaces Blizzard's bars. Reloads the UI",
        function()
            local db = DB()
            return db and type(db.saoBars) == "table" and db.saoBars.enabled == true
        end,
        function()
            local blocked = ns.BarsBlockedBy and ns.BarsBlockedBy()
            if blocked or not ns.BarsToggle or not (StaticPopupDialogs and StaticPopupDialogs["SAOFRAMES_OPT_BARS"]) then
                Run("bars") -- prints why nothing changes
                return
            end
            local db = DB()
            local on = db and type(db.saoBars) == "table" and db.saoBars.enabled == true
            StaticPopup_Show("SAOFRAMES_OPT_BARS", on and "off" or "on")
        end,
        function()
            if not ns.BarsToggle then return false end
            local blocker = ns.BarsBlockedBy and ns.BarsBlockedBy()
            if blocker then return false, "Off while " .. tostring(blocker) .. " is loaded" end
            if BarsPending() then return true, nil, "Reload to apply" end
            return true
        end)

    Header(p, "Behaviour")
    BarsToggleRow(p, "Fade bars 2-5 out of combat", "They come back on mouseover or in combat", nil, "fadeOOC")
    BarsToggleRow(p, "Always show empty slots", "Empty buttons also show while unlocked or dragging a spell", nil, "showGrid")
    BarsToggleRow(p, "Cyan proc glow", "Outline and glow when a spell lights up", nil, "cues.proc")
    BarsToggleRow(p, "Red tint when out of range", "The icon turns red while the target is too far", nil, "cues.range")
    BarsToggleRow(p, "Blue tint when short on mana", "The icon turns blue when you can't afford it", nil, "cues.mana")
    BarsToggleRow(p, "Cooldown numbers", "Seconds left over the icon while it cools down", nil, "cues.cdText")

    local names = { "Bar 1 (main)", "Bar 2", "Bar 3", "Bar 4", "Bar 5 (arc)" }
    for b = 1, 5 do
        local isArc = function() return BarGet(b, "layout") == "arc" end
        Header(p, names[b])
        if b > 1 then
            BarsToggleRow(p, "Show bar " .. b, "Off: the bar and its buttons are hidden", b, "enabled")
        end
        BarStepper(p, "Buttons", "How many buttons this bar shows", b, "buttons", 1, 1, 12, "%d")
        -- Columns: at most the button count (a row can't be wider than the bar has buttons)
        local function Cols()
            local c, n = BarGet(b, "cols"), BarGet(b, "buttons")
            if type(c) ~= "number" then return c end
            if type(n) == "number" and n >= 1 and c > n then return n end
            return c
        end
        local function ColsAvailable()
            local a, why = BarsAvailable()
            if not a then return false, why end
            if isArc() then return false, "Only used by the grid layout" end
            return true
        end
        Stepper(p, "Columns", "Buttons per row in the grid layout (1 = vertical)", Cols, "%d", function(dir)
            local cur, n = Cols(), BarGet(b, "buttons")
            if type(cur) ~= "number" then return end
            BarSet(b, "cols", Clamp(cur + dir, 1, type(n) == "number" and math.max(1, math.min(12, n)) or 12))
        end, ColsAvailable)
        BarStepper(p, "Button size", "Button width and height", b, "size", 2, 28, 56, "%d")
        BarStepper(p, "Spacing", "Gap between buttons", b, "spacing", 1, 0, 16, "%d")
        BarStepper(p, "Scale", "Size of the whole bar", b, "scale", 0.05, 0.6, 1.6, "%.2f")
        if b == 5 then
            ChoiceRow(p, "Layout", "Grid rows or an arc above your main bar", 150,
                function() return isArc() and "Arc" or "Grid" end,
                function() BarSet(b, "layout", isArc() and "grid" or "arc") end, BarsAvailable)
            BarStepper(p, "Arc radius", "How far the arc curves out from its center", b, "arcRadius", 10, 80, 260, "%d",
                function()
                    local a, why = BarsAvailable()
                    if not a then return false, why end
                    if not isArc() then return false, "Only used by the arc layout" end
                    return true
                end)
        end
    end

    Header(p, "Positions")
    ButtonRow(p, {
        { "Reset bars to defaults", 170,
          function() Confirm("Reset the SAO action bars' positions and layouts?", "bars reset") end },
    })
end

local TAB_DEFS = {
    { key = "general",    label = "General",     build = BuildGeneral },
    { key = "unitframes", label = "Unit Frames", build = BuildUnitFrames },
    { key = "nameplates", label = "Nameplates",  build = BuildNameplates },
    { key = "windows",    label = "Windows",     build = BuildWindows },
    { key = "actionbars", label = "Action Bars", build = BuildActionBars },
    { key = "extras",     label = "Extras",      build = BuildExtras, news = true },
}

---------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------

local function PaintTab(t)
    local sel = t.key == currentTab
    if sel then
        Gradient(t.bg, 0.13, 0.20, 0.27, 0.95, 0.20, 0.29, 0.37, 0.95)
        BorderAlpha(t.border, 0.8)
        t.bar:Show()
        t.label:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
    elseif t.hover then
        Gradient(t.bg, 0.11, 0.14, 0.19, 0.92, 0.16, 0.20, 0.26, 0.92)
        BorderAlpha(t.border, 0.5)
        t.bar:Hide()
        t.label:SetTextColor(1, 1, 1)
    else
        Gradient(t.bg, 0.07, 0.08, 0.11, 0.85, 0.11, 0.13, 0.17, 0.85)
        BorderAlpha(t.border, 0.22)
        t.bar:Hide()
        t.label:SetTextColor(0.85, 0.88, 0.92)
    end
end

local function SelectTab(key)
    if not pages[key] then key = TAB_DEFS[1].key end
    currentTab = key
    local db = DB()
    if db then db.optionsTab = key end
    for k, page in pairs(pages) do
        if k ~= key then page.sf:Hide() end -- hidden pages are hidden, not faded
    end
    pages[key].sf:Show()
    UpdateThumb(pages[key])
    for _, t in ipairs(tabs) do PaintTab(t) end
end

local function NewTab(nav, def, index)
    local b = CreateFrame("Button", nil, nav)
    b:SetSize(NAV_W - 12, 32)
    b:SetPoint("TOPLEFT", 6, -8 - (index - 1) * 38)
    b.key = def.key
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.border = AddBorder(b, 0.22)
    b.bar = b:CreateTexture(nil, "ARTWORK")
    b.bar:SetPoint("TOPLEFT", 1, -1); b.bar:SetPoint("BOTTOMLEFT", 1, 1)
    b.bar:SetWidth(3)
    b.bar:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 1)
    b.label = NewText(b, 12, true)
    b.label:SetPoint("LEFT", 14, 0)
    b.label:SetText(def.label)
    if def.news then
        local badge = NewText(b, 9, true)
        badge:SetPoint("RIGHT", -8, 0)
        badge:SetJustifyH("RIGHT")
        badge:SetText("NEW")
        badge:SetTextColor(1, 0.82, 0.30)
        b.label:SetPoint("RIGHT", badge, "LEFT", -4, 0)
        b.Refresh = function() badge:SetShown(HasNew()) end
        b.Refresh()
        Register(b)
    else
        b.label:SetPoint("RIGHT", -8, 0)
    end
    b:SetScript("OnEnter", function() b.hover = true; PaintTab(b) end)
    b:SetScript("OnLeave", function() b.hover = false; PaintTab(b) end)
    b:SetScript("OnClick", function()
        if currentTab ~= b.key then Click(); SelectTab(b.key) end
    end)
    tabs[#tabs + 1] = b
    PaintTab(b)
    return b
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function BuildHeader(f)
    -- the header strip is the drag handle
    local head = CreateFrame("Frame", nil, f)
    head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT")
    head:SetHeight(HEADER_H)
    head:EnableMouse(true)
    head:RegisterForDrag("LeftButton")
    head:SetScript("OnDragStart", function() f:StartMoving() end)
    head:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)

    local title = NewText(head, 18, true)
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetText("SAO Frames")
    local sub = NewText(head, 10)
    sub:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
    sub:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 10, 1)
    sub:SetText("SETTINGS  -  v" .. AddonVersion())

    local close = NewButton(head, 22, 22, "X", function() f:Hide() end)
    close:SetPoint("TOPRIGHT", -10, -10)
    local news = NewButton(head, 130, 22, WhatsNewText, OpenChangelog)
    news:SetPoint("RIGHT", close, "LEFT", -8, 0)

    local rule = head:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.8)
    rule:SetPoint("BOTTOMLEFT", 12, 2); rule:SetPoint("BOTTOMRIGHT", -12, 2)
    rule:SetHeight(1)
end

local function BuildNav(f)
    local nav = CreateFrame("Frame", nil, f)
    nav:SetPoint("TOPLEFT", NAV_X, PANEL_TOP)
    nav:SetSize(NAV_W, PANEL_H)
    local bg = nav:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.03, 0.04, 0.06, 0.45)
    AddBorder(nav, 0.25)
    for i, def in ipairs(TAB_DEFS) do NewTab(nav, def, i) end
    local tip = nav:CreateFontString(nil, "OVERLAY")
    SetFont(tip, 10)
    tip:SetTextColor(MUTED, MUTED, MUTED)
    tip:SetJustifyH("LEFT")
    tip:SetWordWrap(true)
    tip:SetWidth(NAV_W - 20)
    tip:SetPoint("BOTTOMLEFT", 10, 10)
    tip:SetText("Type /sao help in chat\nto list every command.")
end

local function BuildPanel(f)
    local panel = CreateFrame("Frame", nil, f)
    panel:SetPoint("TOPLEFT", PANEL_X, PANEL_TOP)
    panel:SetSize(PANEL_W, PANEL_H)
    local bg = panel:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.03, 0.04, 0.06, 0.45)
    AddBorder(panel, 0.25)
    for _, def in ipairs(TAB_DEFS) do
        local page = NewPage(panel, def.key)
        def.build(page)
        FinishPage(page)
    end
end

local function Build()
    local f = CreateFrame("Frame", "SAOFramesOptions", UIParent)
    f:SetSize(WIN_W, WIN_H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH") -- below DIALOG: confirm popups and What's new open on top
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    tinsert(UISpecialFrames, "SAOFramesOptions") -- Escape closes it

    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Gradient(bg, 0.06, 0.07, 0.10, 0.96, 0.13, 0.15, 0.19, 0.96)
    AddBorder(f, 0.75)

    BuildHeader(f)
    BuildNav(f)
    BuildPanel(f)

    f:SetScript("OnShow", function()
        if ns.OptionsRefresh then ns.OptionsRefresh() end
        if currentTab and pages[currentTab] then UpdateThumb(pages[currentTab]) end
    end)
    f:Hide()
    win = f

    local db = DB()
    SelectTab(db and db.optionsTab or TAB_DEFS[1].key)
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------

function ns.OptionsRefresh()
    if not win or not win:IsShown() then return end
    for _, w in ipairs(widgets) do
        if w.Refresh then pcall(w.Refresh) end
    end
end
ns.RefreshWhatsNew = ns.OptionsRefresh

function ns.OptionsShown()
    return win ~= nil and win:IsShown() and true or false
end

function ns.OptionsToggle(forceShow)
    if not DB() then return end
    if not win then Build() end
    if forceShow or not win:IsShown() then
        win:SetScale(math.min(1, (UIParent:GetHeight() - 16) / WIN_H))
        win:Show()
    else
        win:Hide()
    end
end
