local ADDON, ns = ...

-- SAO Frames: stance bar and totem bar.
--
-- Stance bar (druid forms, warrior stances, rogue stealth, paladin auras, shadowform...):
-- our OWN buttons "SAOFramesStanceButton1..N", created out of combat from Blizzard's
-- StanceButtonTemplate (as Bartender/Dominos do). The template's own secure OnClick casts the
-- form (CastShapeshiftForm via StanceBar:Select), so clicks work in combat; icons, checked
-- state, usability tint and cooldowns are driven by us from GetShapeshiftFormInfo /
-- GetShapeshiftFormCooldown on the UPDATE_SHAPESHIFT_* events. If the template is missing, a
-- SecureActionButtonTemplate button with type="spell" (the form's spell ID) is used instead.
-- The SHAPESHIFTBUTTON1..10 keys are pointed at our buttons with override bindings.
--
-- Blizzard's StanceBar is parked under a hidden frame of ours (SetParent only, out of combat)
-- while our bar is on, and its old parent given back when it's turned off. We never call any
-- Blizzard method or hook Blizzard code (that taints their state). A /reload fully restores
-- Blizzard's bar. Protected frames (our buttons, the holder, StanceBar) are only shown, hidden,
-- moved, re-parented, given attributes or bindings out of combat; anything that has to happen
-- in combat is queued for PLAYER_REGEN_ENABLED (so a change in the NUMBER of forms mid-fight
-- shows up when combat ends; icons, checked state and cooldowns update live).
--
-- Totem bar (shaman totems, and the other classes' "totem" slots: DK ghoul, etc.):
-- our own display (no mouse, so no protected DestroyTotem clicks) built from GetTotemInfo,
-- with a cooldown swipe and a countdown. Blizzard's TotemFrame is parked under a hidden
-- frame (out of combat) while our bar is on, and given back when it's turned off.
--
-- Neither holder ever takes the mouse: while unlocked, a visible tinted "mover" overlay on
-- top of each bar does the dragging, and it is hidden (mouse off) again when locked.


local ACCENT_R, ACCENT_G, ACCENT_B = 0.40, 0.85, 1.00 -- #66d9ff (same as the meter)
local EDGE_R, EDGE_G, EDGE_B = 0.85, 0.90, 1.00
local STEEL_R, STEEL_G, STEEL_B = 0.06, 0.07, 0.09
local WHITE = "Interface\\Buttons\\WHITE8X8"

local STANCE_POINT = { "BOTTOM", "BOTTOM", -200, 160 }
local TOTEM_POINT  = { "BOTTOM", "BOTTOM", -250, 212 } -- clear of the SAO cast bar (BOTTOM 0, 210)
local VISIBILITY   = "[petbattle][vehicleui][overridebar][possessbar] hide; show"

local PAD_X, PAD_Y = 10, 8
local BTN_GAP = 7
local TOTEM_SIZE, TOTEM_GAP, TOTEM_TEXT_H = 28, 10, 13

ns.STANCE_FRAMES = { "SAOFrames_StanceBar", "SAOFrames_TotemBar" }

local function DB() return (ns.GetDB and ns.GetDB()) or SAOFramesDB end
local function IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) or false end
local function InCombat() return InCombatLockdown and InCombatLockdown() end

local function LogErr(where, err)
    if ns.LogError then pcall(ns.LogError, "stance/totem bar (" .. where .. "): " .. tostring(err)) end
end

local function Print(msg)
    print("|cff7fd1ffSAO Frames|r: " .. msg)
end

local function Font(fs, size)
    local path = ns.fontPath or STANDARD_TEXT_FONT
    if not pcall(fs.SetFont, fs, path, size, "OUTLINE") or not fs:GetFont() then
        fs:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
    end
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.8)
end

---------------------------------------------------------------------------
-- Styling helpers
---------------------------------------------------------------------------

local function Diamond(parent, size, layer, sub)
    local t = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 0)
    t:SetTexture(WHITE)
    t:SetSize(size, size)
    if t.SetRotation then pcall(t.SetRotation, t, math.pi / 4) end
    return t
end

-- A 1 px outline of four lines, `out` px outside `rel` (a frame or a region).
local function Outline(parent, rel, out, layer, sub)
    local lines = {}
    local function Line(a1, x1, y1, a2, x2, y2, vertical)
        local t = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 0)
        t:SetTexture(WHITE)
        t:SetPoint(a1, rel, a1, x1, y1)
        t:SetPoint(a2, rel, a2, x2, y2)
        if vertical then t:SetWidth(1) else t:SetHeight(1) end
        lines[#lines + 1] = t
    end
    Line("TOPLEFT", -out, out, "TOPRIGHT", out, out)
    Line("BOTTOMLEFT", -out, -out, "BOTTOMRIGHT", out, -out)
    Line("TOPLEFT", -out, out, "BOTTOMLEFT", -out, -out, true)
    Line("TOPRIGHT", out, out, "BOTTOMRIGHT", out, -out, true)
    return lines
end

local function Tint(list, r, g, b, a)
    for _, t in ipairs(list) do t:SetVertexColor(r, g, b, a) end
end

-- The SAO icon frame, kept quiet so the icon reads first: a dark steel square 2 px around
-- the icon with a faint 1 px outline. The active form gets an accent outline plus a thin
-- accent bar and a small diamond just BELOW the icon (nothing drawn over the icon itself).
-- d.halo is the "active" marker group's lead texture (the bar); d.marks holds bar + diamond.
local function Decorate(parent, rel)
    local d = {}
    d.bg = parent:CreateTexture(nil, "BACKGROUND", nil, -7)
    d.bg:SetTexture(WHITE)
    d.bg:SetPoint("TOPLEFT", rel, "TOPLEFT", -2, 2)
    d.bg:SetPoint("BOTTOMRIGHT", rel, "BOTTOMRIGHT", 2, -2)
    d.bg:SetVertexColor(STEEL_R, STEEL_G, STEEL_B, 0.85)
    d.lines = Outline(parent, rel, 2, "OVERLAY", 1)
    d.halo = parent:CreateTexture(nil, "OVERLAY", nil, 2)
    d.halo:SetTexture(WHITE)
    d.halo:SetHeight(2)
    d.halo:SetPoint("TOPLEFT", rel, "BOTTOMLEFT", 3, -4)
    d.halo:SetPoint("TOPRIGHT", rel, "BOTTOMRIGHT", -3, -4)
    d.halo:SetVertexColor(ACCENT_R, ACCENT_G, ACCENT_B, 0.9)
    d.diamond = Diamond(parent, 5, "OVERLAY", 3)
    d.diamond:SetPoint("CENTER", d.halo, "CENTER", 0, 0)
    d.diamond:SetVertexColor(ACCENT_R, ACCENT_G, ACCENT_B, 1)
    d.marks = { d.halo, d.diamond }
    d.all = { d.bg, d.halo, d.diamond }
    for _, t in ipairs(d.lines) do d.all[#d.all + 1] = t end
    return d
end

local function SetMarks(d, shown)
    for _, t in ipairs(d.marks) do t:SetShown(shown); t:SetAlpha(1) end
end

local function PaintDecor(d, state) -- "active" | "ready" | "off"
    if state == "active" then
        Tint(d.lines, ACCENT_R, ACCENT_G, ACCENT_B, 0.9)
        SetMarks(d, true)
    elseif state == "ready" then
        Tint(d.lines, EDGE_R, EDGE_G, EDGE_B, 0.3)
        SetMarks(d, false)
    else
        Tint(d.lines, 0.5, 0.5, 0.55, 0.18)
        SetMarks(d, false)
    end
end

local function ShowDecor(d, shown)
    for _, t in ipairs(d.all) do t:SetShown(shown) end
    if shown then SetMarks(d, false) end -- PaintDecor decides
end

-- Bar chrome (backing, outline, label) is only for positioning: shown while unlocked,
-- hidden when locked so only the buttons remain on screen.
local function Panel(f, label)
    local chrome = {}
    local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetTexture(WHITE)
    bg:SetAllPoints()
    bg:SetVertexColor(STEEL_R, STEEL_G, STEEL_B, 0.4)
    chrome[#chrome + 1] = bg
    local lines = Outline(f, f, 0, "BORDER", 0)
    Tint(lines, ACCENT_R, ACCENT_G, ACCENT_B, 0.45)
    for _, t in ipairs(lines) do chrome[#chrome + 1] = t end
    for _, t in ipairs(chrome) do t:Hide() end
    f.chrome = chrome
    f.label = f:CreateFontString(nil, "OVERLAY")
    Font(f.label, 10)
    f.label:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 2, 3)
    f.label:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
    f.label:SetText(label)
    f.label:Hide()
end

local function SavePos(frame, key)
    local db = DB()
    if not db then return end
    local p, _, rp, x, y = frame:GetPoint(1)
    if p then db[key] = { p, rp, x, y } end
end

local function ApplyPos(frame, key, def)
    local db = DB()
    frame:ClearAllPoints()
    local p = db and db[key]
    if type(p) == "table" and p[1] then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        frame:SetPoint(def[1], UIParent, def[2], def[3], def[4])
    end
end

-- Visible tinted overlay that drags `frame` while unlocked. Mouse only while shown.
local function Mover(frame, key)
    local m = CreateFrame("Frame", nil, frame)
    m.key = key
    m:SetAllPoints(frame)
    m:SetFrameLevel(frame:GetFrameLevel() + 30)
    local fill = m:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.55, 0.85, 1, 0.12)
    Tint(Outline(m, m, 0, "BORDER", 0), 0.55, 0.85, 1, 0.8)
    m.hint = m:CreateFontString(nil, "OVERLAY")
    Font(m.hint, 9)
    m.hint:SetPoint("BOTTOMRIGHT", m, "TOPRIGHT", -2, 3)
    m.hint:SetTextColor(0.85, 0.9, 0.95)
    m.hint:SetText("drag to move")
    m:RegisterForDrag("LeftButton")
    m:SetScript("OnDragStart", function(self)
        local db = DB()
        if (db and db.locked) or InCombat() then return end
        if not pcall(frame.StartMoving, frame) then return end
        self.moving = true
        if ns.SnapPreview then pcall(ns.SnapPreview, frame) end
    end)
    m:SetScript("OnDragStop", function(self)
        if not self.moving then return end
        self.moving = nil
        pcall(frame.StopMovingOrSizing, frame)
        local db = DB()
        if db and db.snap and ns.SnapToGrid and not InCombat() then pcall(ns.SnapToGrid, frame) end
        SavePos(frame, key)
    end)
    m:EnableMouse(false)
    m:Hide()
    frame.mover = m
end

local function SetMoverShown(frame, shown)
    local m = frame and frame.mover
    if not m then return end
    if not shown and m.moving then
        -- locked mid-drag (e.g. the combat auto-lock): OnDragStop won't come, so stop the
        -- drag here and keep the bar where it was dropped
        m.moving = nil
        pcall(frame.StopMovingOrSizing, frame)
        SavePos(frame, m.key)
    end
    m:SetShown(shown)
    m:EnableMouse(shown)
    frame.label:SetShown(shown)
    for _, t in ipairs(frame.chrome or {}) do t:SetShown(shown) end
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

local initDone
local unlocked = false
local stance, totem
local stancePending, stancePosPending, totemPending, bindingsPending
local Init -- defined at the bottom

-- Hidden frame of ours: Blizzard's StanceBar / TotemFrame are parked under it while our
-- bars are on (SetParent only; no Blizzard method is ever called).
local hider = CreateFrame("Frame")
hider:Hide()

local function StanceEnabled() local db = DB(); return db and db.stanceBar ~= false end
local function TotemEnabled() local db = DB(); return db and db.totemBar ~= false end

---------------------------------------------------------------------------
-- Stance bar
---------------------------------------------------------------------------

local MAX_BUTTONS = 10
local BTN_SIZE = 30
local buttons = {}      -- our SAOFramesStanceButton1..N (created out of combat, never destroyed)
local bdata = {}        -- our data per button (icon, cooldown, hotkey, decor, index)
local placeholders = {}
local driverOn
local blizzHome         -- StanceBar's parent before we parked it
local bindSig           -- the override bindings currently applied (skip identical re-applies)
local useTemplate = true
local QueueLayout

local function BlizzBar() return _G.StanceBar or _G.StanceBarFrame end

local function NumForms()
    if not GetNumShapeshiftForms then return 0 end
    local ok, n = pcall(GetNumShapeshiftForms)
    if ok and not IsSecret(n) and type(n) == "number" then return n end
    return 0
end

local function Hide0(t) if t and t.SetAlpha then pcall(t.SetAlpha, t, 0) end end

local ART_KEYS = { "NormalTexture", "CheckedTexture", "SlotArt", "SlotBackground", "Border", "FloatingBG",
                   "NewActionTexture", "SpellHighlightTexture", "Name" }

local function KillArt(b)
    if b.GetNormalTexture then Hide0(b:GetNormalTexture()) end
    if b.GetCheckedTexture then Hide0(b:GetCheckedTexture()) end
    for _, k in ipairs(ART_KEYS) do Hide0(b[k]) end
end

-- One stance button (out of combat only). Our data lives in bdata, not on the frame.
local function CreateButton(i)
    local name = "SAOFramesStanceButton" .. i
    local b, d = nil, { index = i }
    if useTemplate then
        local ok, res = pcall(CreateFrame, "CheckButton", name, stance, "StanceButtonTemplate", i)
        if ok and res then
            b = res
            -- fields Blizzard's bar sets on its own stance buttons (Quick Keybind mode,
            -- HasAction) - plain writes on our own frame, out of combat
            b.commandName = "SHAPESHIFTBUTTON" .. i
            b.index = i
            d.icon = b.icon or _G[name .. "Icon"]
            d.cd = b.cooldown or _G[name .. "Cooldown"]
            d.hotkey = b.HotKey or _G[name .. "HotKey"]
        else
            useTemplate = false
            LogErr("StanceButtonTemplate", res)
        end
    end
    if not b then
        -- fallback: a secure action button casting the form's spell (attribute set out of combat)
        b = CreateFrame("CheckButton", name, stance, "SecureActionButtonTemplate")
        b:RegisterForClicks("AnyUp")
        b:SetAttribute("type", "spell")
        d.fallback = true
        d.icon = b:CreateTexture(nil, "ARTWORK")
        d.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
        d.cd:SetAllPoints(b)
        d.cd:EnableMouse(false)
        local textLayer = CreateFrame("Frame", nil, b)
        textLayer:SetAllPoints()
        textLayer:SetFrameLevel(d.cd:GetFrameLevel() + 2)
        textLayer:EnableMouse(false)
        d.hotkey = textLayer:CreateFontString(nil, "OVERLAY")
        d.hotkey:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1, -2)
        b:SetHighlightTexture(WHITE)
        b:SetPushedTexture(WHITE)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetShapeshift, GameTooltip, self:GetID())
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    b:SetID(i)
    b:SetSize(BTN_SIZE, BTN_SIZE)
    b:Hide()
    bdata[b] = d
    buttons[i] = b
    return b
end

-- SAO look (out of combat). Idempotent: safe to run on every layout.
local function Skin(b)
    local d = bdata[b]
    KillArt(b)
    pcall(b.SetScale, b, 1)
    local icon = d.icon
    if icon then
        if b.IconMask and icon.RemoveMaskTexture then pcall(icon.RemoveMaskTexture, icon, b.IconMask) end
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:ClearAllPoints()
        icon:SetAllPoints(b)
    end
    if not d.decor then d.decor = Decorate(b, b) end
    ShowDecor(d.decor, true)
    local ht = b.GetHighlightTexture and b:GetHighlightTexture()
    if ht then
        ht:SetColorTexture(1, 1, 1, 0.15)
        ht:ClearAllPoints()
        ht:SetAllPoints(b)
    end
    local pt = b.GetPushedTexture and b:GetPushedTexture()
    if pt then
        pt:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.25)
        pt:ClearAllPoints()
        pt:SetAllPoints(b)
    end
    if d.hotkey and not d.fontDone then
        d.fontDone = pcall(Font, d.hotkey, 9)
        d.hotkey:SetTextColor(0.85, 0.9, 0.95)
    end
end

-- Icon, checked state, usability, cooldown and SAO decor. Not protected: fine in combat.
local function UpdateButton(b)
    local d = bdata[b]
    if not d then return end
    local ok, texture, isActive, isCastable, spellID = pcall(GetShapeshiftFormInfo, d.index)
    if not ok then texture, isActive, isCastable, spellID = nil, false, false, nil end
    d.spellID = spellID
    if d.icon then pcall(d.icon.SetTexture, d.icon, texture) end
    if d.cd then
        local okC, start, dur, enable = pcall(GetShapeshiftFormCooldown, d.index)
        if okC and not (CooldownFrame_Set and pcall(CooldownFrame_Set, d.cd, start, dur, enable)) then
            pcall(d.cd.SetCooldown, d.cd, start, dur) -- takes hidden values too
        end
    end
    local castable = true
    if not IsSecret(isCastable) then castable = isCastable and true or false end
    if d.icon then
        if castable then d.icon:SetVertexColor(1, 1, 1) else d.icon:SetVertexColor(0.4, 0.4, 0.4) end
    end
    if b.GetCheckedTexture then Hide0(b:GetCheckedTexture()) end
    local decor = d.decor
    if IsSecret(isActive) then
        pcall(b.SetChecked, b, isActive)
        if decor then
            PaintDecor(decor, castable and "ready" or "off")
            -- active-ness hidden: fade the markers in from the hidden answer
            for _, t in ipairs(decor.marks) do
                t:Show()
                if not (t.SetAlphaFromBoolean and pcall(t.SetAlphaFromBoolean, t, isActive, 1, 0)) then t:Hide() end
            end
        end
    else
        local active = isActive and true or false
        pcall(b.SetChecked, b, active)
        if decor then PaintDecor(decor, active and "active" or castable and "ready" or "off") end
    end
end

local function UpdateAll()
    for _, b in ipairs(buttons) do
        local ok, err = pcall(UpdateButton, b)
        if not ok then LogErr("update", err) end
    end
end

local function KeyText(i)
    if not GetBindingKey then return "" end
    local key = GetBindingKey("SHAPESHIFTBUTTON" .. i)
    if not key then return "" end
    local ok, txt = pcall(GetBindingText, key, 1)
    return (ok and type(txt) == "string" and txt) or key
end

local function UpdateHotkeys()
    for i, b in ipairs(buttons) do
        local hk = bdata[b].hotkey
        if hk then hk:SetText(KeyText(i)) end
    end
end

-- Point the SHAPESHIFTBUTTON1..n keys at our buttons (Blizzard's bar is parked). Out of
-- combat only; cleared when the bar is off. Skipped when nothing changed (no event loop).
local function ApplyBindings()
    if not stance or not ClearOverrideBindings then return end
    if InCombat() then bindingsPending = true return end
    bindingsPending = false
    local sig, list = {}, {}
    if StanceEnabled() and SetOverrideBindingClick and GetBindingKey then
        -- Template buttons need no overrides: the game's own SHAPESHIFTBUTTONn binding
        -- casts the form on key DOWN (an override click would fire on release). Only the
        -- fallback buttons (template missing) get keys pointed at them.
        for i = 1, math.min(NumForms(), #buttons) do
            local bd = bdata[buttons[i]]
            if bd and bd.fallback then
                local keys = { GetBindingKey("SHAPESHIFTBUTTON" .. i) }
                for _, key in ipairs(keys) do
                    list[#list + 1] = { key, buttons[i]:GetName() }
                    sig[#sig + 1] = key .. "=" .. i
                end
            end
        end
    end
    local s = table.concat(sig, ";")
    if s == bindSig then return end
    bindSig = s
    ClearOverrideBindings(stance)
    for _, kb in ipairs(list) do SetOverrideBindingClick(stance, false, kb[1], kb[2]) end
end

-- Park Blizzard's StanceBar under `hider` (on) or give it back (off). SetParent only, out of
-- combat only; Edit Mode keeps owning its position.
local function ParkBlizzard(park)
    local bar = BlizzBar()
    if not bar or InCombat() then return end
    local p = bar:GetParent()
    if park then
        if p ~= hider then
            blizzHome = p
            pcall(bar.SetParent, bar, hider)
        end
    elseif p == hider then
        pcall(bar.SetParent, bar, blizzHome or UIParent)
    end
end

local function BuildStance()
    stance = CreateFrame("Frame", "SAOFrames_StanceBar", UIParent)
    stance:SetFrameStrata("MEDIUM")
    stance:SetClampedToScreen(true)
    stance:SetMovable(true)
    stance:EnableMouse(false)
    stance:SetSize(120, BTN_SIZE + PAD_Y * 2)
    Panel(stance, "STANCE BAR")
    -- placement preview for classes without forms (unlocked only)
    for i = 1, 3 do
        local ph = CreateFrame("Frame", nil, stance)
        ph:SetSize(BTN_SIZE, BTN_SIZE)
        ph:SetPoint("LEFT", stance, "LEFT", PAD_X + (i - 1) * (BTN_SIZE + BTN_GAP), 0)
        ph:EnableMouse(false)
        local icon = ph:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetDesaturated(true)
        icon:SetAlpha(0.6)
        PaintDecor(Decorate(ph, ph), i == 1 and "active" or "ready")
        ph:Hide()
        placeholders[i] = ph
    end
    Mover(stance, "stancePos")
    ApplyPos(stance, "stancePos", STANCE_POINT)
    stance:Hide()
end

local function SetDriver(on)
    if on == driverOn then return end
    driverOn = on
    if on and RegisterStateDriver then
        RegisterStateDriver(stance, "visibility", VISIBILITY)
    else
        if UnregisterStateDriver then UnregisterStateDriver(stance, "visibility") end
        if on then stance:Show() end
    end
end

local function LayoutStance()
    if not stance then return end
    if InCombat() then
        stancePending = true
        UpdateAll() -- visuals stay live; show/hide/anchors wait for combat to end
        return
    end
    stancePending = false
    if not StanceEnabled() then
        for _, b in ipairs(buttons) do if b:IsShown() then b:Hide() end end
        for _, ph in ipairs(placeholders) do ph:Hide() end
        ApplyBindings() -- clears ours
        ParkBlizzard(false)
        SetDriver(false)
        stance:Hide()
        SetMoverShown(stance, false)
        return
    end
    ParkBlizzard(true)
    local n = math.min(NumForms(), MAX_BUTTONS)
    for i = #buttons + 1, n do CreateButton(i) end
    UpdateAll()
    for i, b in ipairs(buttons) do
        Skin(b)
        if i <= n then
            local d = bdata[b]
            if d.fallback and not IsSecret(d.spellID) then pcall(b.SetAttribute, b, "spell", d.spellID) end
            b:ClearAllPoints()
            b:SetPoint("LEFT", stance, "LEFT", PAD_X + (i - 1) * (BTN_SIZE + BTN_GAP), 0)
            if not b:IsShown() then b:Show() end
        elseif b:IsShown() then
            b:Hide()
        end
    end
    UpdateAll() -- repaint with the decor in place
    UpdateHotkeys()
    ApplyBindings()
    local count = n > 0 and n or 3
    for i, ph in ipairs(placeholders) do ph:SetShown(n == 0 and unlocked and i <= count) end
    stance:SetSize(PAD_X * 2 + count * BTN_SIZE + (count - 1) * BTN_GAP, BTN_SIZE + PAD_Y * 2)
    if n > 0 or unlocked then
        SetDriver(true)
    else
        SetDriver(false)
        stance:Hide()
    end
    SetMoverShown(stance, unlocked)
end

QueueLayout = function()
    if not stance or stance.queued then return end
    stance.queued = true
    C_Timer.After(0, function()
        stance.queued = false
        local ok, err = pcall(LayoutStance)
        if not ok then LogErr("layout", err) end
    end)
end

---------------------------------------------------------------------------
-- Totem bar
---------------------------------------------------------------------------

local slots = {}
local totemPreview = false
local totemHome

local PREVIEW = {
    { "Interface\\Icons\\Spell_Fire_SearingTotem", "1:23" },
    { "Interface\\Icons\\Spell_Nature_StoneClawTotem", "45" },
    { "Interface\\Icons\\Spell_Nature_ManaRegenTotem", "12" },
    { "Interface\\Icons\\Spell_Nature_InvisibilityTotem", "5" },
}

local function TimeText(left)
    if left >= 60 then return ("%d:%02d"):format(math.floor(left / 60), math.floor(left % 60)) end
    return ("%d"):format(math.ceil(left))
end

local ticker = CreateFrame("Frame")
ticker:Hide()
local acc = 0
ticker:SetScript("OnUpdate", function(self, elapsed)
    acc = acc + elapsed
    if acc < 0.1 then return end
    acc = 0
    local now, any = GetTime(), false
    for _, f in ipairs(slots) do
        if f.start then
            local left = f.start + f.dur - now
            if left > 0 then
                any = true
                f.time:SetText(TimeText(left))
                if left <= 5 then f.time:SetTextColor(1, 0.45, 0.4) else f.time:SetTextColor(0.9, 0.95, 1) end
            else
                f.time:SetText("")
            end
        end
    end
    if not any then self:Hide() end
end)

local function BuildTotem()
    totem = CreateFrame("Frame", "SAOFrames_TotemBar", UIParent)
    totem:SetFrameStrata("MEDIUM")
    totem:SetClampedToScreen(true)
    totem:SetMovable(true)
    totem:EnableMouse(false)
    totem:SetSize(120, TOTEM_SIZE + TOTEM_TEXT_H + PAD_Y * 2)
    Panel(totem, "TOTEMS")
    for i = 1, math.max(1, math.min(tonumber(MAX_TOTEMS) or 4, 6)) do
        local f = CreateFrame("Frame", nil, totem)
        f:SetSize(TOTEM_SIZE, TOTEM_SIZE)
        f:EnableMouse(false)
        f.icon = f:CreateTexture(nil, "ARTWORK")
        f.icon:SetAllPoints()
        f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        f.decor = Decorate(f, f)
        PaintDecor(f.decor, "active")
        f.cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
        f.cd:SetAllPoints(f)
        f.cd:EnableMouse(false)
        pcall(f.cd.SetReverse, f.cd, true)
        pcall(f.cd.SetDrawEdge, f.cd, false)
        pcall(f.cd.SetHideCountdownNumbers, f.cd, true)
        local textLayer = CreateFrame("Frame", nil, f)
        textLayer:SetAllPoints()
        textLayer:SetFrameLevel(f.cd:GetFrameLevel() + 2)
        textLayer:EnableMouse(false)
        f.time = textLayer:CreateFontString(nil, "OVERLAY")
        Font(f.time, 10)
        f.time:SetPoint("TOP", f, "BOTTOM", 0, -5)
        f:Hide()
        slots[i] = f
    end
    Mover(totem, "totemPos")
    ApplyPos(totem, "totemPos", TOTEM_POINT)
    totem:Hide()
end

-- Park Blizzard's TotemFrame while our bar is on; give it back when it's off. SetParent
-- only (no Blizzard methods): a /reload fully restores its layout.
local function SyncBlizzTotem()
    local tf = _G.TotemFrame
    if not tf then return end
    if InCombat() then totemPending = true return end
    if TotemEnabled() then
        if tf:GetParent() ~= hider then
            totemHome = tf:GetParent() or totemHome
            pcall(tf.SetParent, tf, hider)
        end
    elseif tf:GetParent() == hider then
        local home = totemHome or UIParent
        -- its old parent is Blizzard's player frame and SAO hid that: UIParent instead
        if (home == _G.PlayerFrame or home == _G.TargetFrame) and home:GetParent() ~= UIParent then home = UIParent end
        pcall(tf.SetParent, tf, home)
    end
end

local function RefreshTotem()
    if not totem then return end
    if not TotemEnabled() then
        totem:Hide()
        ticker:Hide()
        SetMoverShown(totem, false)
        return
    end
    -- `shown` counts slots known to be up; slots whose `have` is a hidden value are placed
    -- after them (alpha from the hidden boolean) but never size or show the panel.
    local shown, timed, unknown = 0, false, {}
    for i, f in ipairs(slots) do
        local visible, known = false, false
        f.start, f.dur = nil, nil
        if totemPreview then
            local p = PREVIEW[i]
            visible = p ~= nil
            known = visible
            if visible then
                f.icon:SetTexture(p[1])
                f.cd:Clear()
                f.time:SetText(p[2])
                f.time:SetTextColor(0.9, 0.95, 1)
                f:SetAlpha(1)
            end
        elseif GetTotemInfo then
            local ok, have, _, start, dur, icon, rate = pcall(GetTotemInfo, i)
            local secret = ok and IsSecret(have)
            if ok and (secret or have) then
                visible = true
                known = not secret
                pcall(f.icon.SetTexture, f.icon, icon)
                f.time:SetText("")
                local plain = not IsSecret(start) and not IsSecret(dur)
                    and type(start) == "number" and type(dur) == "number"
                if plain and dur > 0 then
                    f.start, f.dur, timed = start, dur, true
                    if not IsSecret(rate) and type(rate) == "number" then
                        pcall(f.cd.SetCooldown, f.cd, start, dur, rate)
                    else
                        pcall(f.cd.SetCooldown, f.cd, start, dur)
                    end
                    pcall(f.cd.SetHideCountdownNumbers, f.cd, true)
                elseif plain then
                    f.cd:Clear() -- no duration (permanent)
                else
                    -- hidden values: the swipe and Blizzard's own countdown numbers take them
                    pcall(f.cd.SetCooldown, f.cd, start, dur)
                    pcall(f.cd.SetHideCountdownNumbers, f.cd, false)
                end
                if secret then
                    if not (f.SetAlphaFromBoolean and pcall(f.SetAlphaFromBoolean, f, have, 1, 0)) then
                        visible = false -- can't tell: don't show a maybe-empty slot
                    end
                else
                    f:SetAlpha(1)
                end
            end
        end
        if visible then
            if known then
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", totem, "TOPLEFT", PAD_X + shown * (TOTEM_SIZE + TOTEM_GAP), -PAD_Y)
                shown = shown + 1
            else
                unknown[#unknown + 1] = f
            end
        end
        f:SetShown(visible)
    end
    for k, f in ipairs(unknown) do
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", totem, "TOPLEFT", PAD_X + (shown + k - 1) * (TOTEM_SIZE + TOTEM_GAP), -PAD_Y)
    end
    -- Slots whose "is up" answer is hidden still count for the panel (their own alpha comes
    -- from that hidden answer): with Blizzard's TotemFrame parked, hiding the whole panel
    -- would leave no totem display at all.
    local slots = shown > 0 and shown or #unknown
    if slots > 0 then
        local n = shown > 0 and (shown + #unknown) or slots
        totem:SetWidth(PAD_X * 2 + n * TOTEM_SIZE + (n - 1) * TOTEM_GAP)
        totem:Show()
    else
        totem:Hide()
    end
    SetMoverShown(totem, totemPreview)
    if timed then acc = 1; ticker:Show() else ticker:Hide() end
end

---------------------------------------------------------------------------
-- API for the main addon
---------------------------------------------------------------------------

function ns.IsStanceEnabled() return StanceEnabled() and true or false end
function ns.IsTotemEnabled() return TotemEnabled() and true or false end

-- Called by the main addon's ApplyLock for both bars.
function ns.StanceSetLocked(locked)
    if not initDone and not Init() then return end
    unlocked = not locked
    totemPreview = unlocked and TotemEnabled() and true or false
    RefreshTotem()
    LayoutStance() -- queued until after combat if needed
end

function ns.StanceResetPosition()
    local db = DB()
    if db then db.stancePos, db.totemPos = nil, nil end
    if totem then ApplyPos(totem, "totemPos", TOTEM_POINT) end
    if stance then
        if InCombat() then stancePosPending = true else ApplyPos(stance, "stancePos", STANCE_POINT) end
    end
end

function ns.StanceToggle()
    local db = DB()
    if not db then return end
    db.stanceBar = db.stanceBar == false
    if not initDone then Init() end
    LayoutStance()
    local on = db.stanceBar ~= false
    Print("stance bar " .. (on and "on." or "off.")
        .. (InCombat() and " (applies after combat)" or "")
        .. (on and "" or " /reload fully restores Blizzard's stance bar."))
    return on
end

function ns.TotemToggle()
    local db = DB()
    if not db then return end
    db.totemBar = db.totemBar == false
    if not initDone then Init() end
    totemPreview = unlocked and TotemEnabled() and true or false
    SyncBlizzTotem()
    RefreshTotem()
    local on = db.totemBar ~= false
    Print("totem bar " .. (on and "on." or "off.") .. (InCombat() and " (Blizzard's totem frame updates after combat)" or "")
        .. (on and "" or " /reload fully restores Blizzard's totem frame."))
    return on
end

---------------------------------------------------------------------------
-- Init and events
---------------------------------------------------------------------------

Init = function()
    if initDone then return true end
    local db = ns.GetDB and ns.GetDB()
    if not db then return false end -- main addon not initialised yet (e.g. /reload in combat)
    initDone = true
    unlocked = not db.locked
    totemPreview = unlocked and TotemEnabled() and true or false
    BuildStance()
    BuildTotem()
    LayoutStance()
    SyncBlizzTotem()
    RefreshTotem()
    return true
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_TOTEM_UPDATE")
for _, e in ipairs({ "UPDATE_SHAPESHIFT_FORMS", "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_USABLE",
                     "UPDATE_SHAPESHIFT_COOLDOWN", "ACTIONBAR_UPDATE_COOLDOWN", "UPDATE_BINDINGS",
                     "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "TRAIT_CONFIG_UPDATED",
                     "EDIT_MODE_LAYOUTS_UPDATED", "UPDATE_BONUS_ACTIONBAR" }) do
    pcall(ev.RegisterEvent, ev, e)
end

local function TryInit(tries)
    if initDone then return end
    local ok, done = pcall(Init)
    if not ok then LogErr("init", done) return end
    if not done and tries < 30 and C_Timer then
        C_Timer.After(1, function() TryInit(tries + 1) end)
    end
end

ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then TryInit(0) return end
    if not initDone then
        if event == "PLAYER_REGEN_ENABLED" then TryInit(0) end
        return
    end
    local ok, err = pcall(function()
        if event == "PLAYER_TOTEM_UPDATE" then
            RefreshTotem()
        elseif event == "UPDATE_SHAPESHIFT_FORM" or event == "UPDATE_SHAPESHIFT_USABLE"
            or event == "UPDATE_SHAPESHIFT_COOLDOWN" or event == "ACTIONBAR_UPDATE_COOLDOWN" then
            UpdateAll()
        elseif event == "UPDATE_BINDINGS" then
            UpdateHotkeys()
            if StanceEnabled() or (bindSig and bindSig ~= "") then ApplyBindings() end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if stancePosPending then
                stancePosPending = false
                ApplyPos(stance, "stancePos", STANCE_POINT)
            end
            if stancePending then LayoutStance() end
            if bindingsPending then ApplyBindings() end
            if totemPending then
                totemPending = false
                SyncBlizzTotem()
            end
        elseif event == "PLAYER_ENTERING_WORLD" then
            QueueLayout()
            SyncBlizzTotem()
            RefreshTotem()
        else -- forms / talents / Edit Mode changed
            UpdateAll()
            QueueLayout()
        end
    end)
    if not ok then LogErr(event, err) end
end)
