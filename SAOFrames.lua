-- SAO Frames: SAO-style unit frames for World of Warcraft: Forever (interface 16001).
--
-- Forever uses the modern (Midnight) addon API, where UnitHealth/UnitHealthMax can
-- return "secret" values. Lua may not do math or comparisons on those, but widgets
-- such as StatusBar and FontString accept them directly. Everything below that
-- touches health is written to pass values straight through, with pcall fallbacks.

local ADDON, ns = ... -- ns is shared with SAOMeter.lua
local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local FONT = "Fonts\\ARIALN.TTF"

local DEFAULTS = {
    scale = 1,
    raidScale = 0.85,
    targetOnlyMine = true, -- on hostile targets, show only debuffs you applied
    raidPowerAll = false,  -- raid frames: power bar for everyone, or healers only
    background = false,    -- dark panel behind player/target/party frames
    threat = true,         -- threat glow on bar edges
    smooth = false,        -- animate bar changes (off = bars show the exact value instantly)
    nameplates = true,     -- SAO-style nameplates (replaces Blizzard's plate art)
    saoFont = true,        -- use Fonts\SAOUI.ttf (SAO-style font) when the file is present
    grid = true,           -- show alignment grid while unlocked
    snap = true,           -- snap dropped frames to the grid
    gridSize = 16,         -- grid spacing (UI units)
    hideRaidTools = true,  -- hide Blizzard's raid tools tab on the left screen edge
    threatBars = true,     -- enemy health bars take the threat color while you're in combat with them
    targetRed = true,      -- the enemy you have selected always shows a red bar
    plateMana = true,      -- slim mana bar under enemy nameplate health bars
    playerCast = true,     -- old on/off key; db.playerCastMode ("sao"/"blizzard"/"none") replaces it (Init)
    targetCast = true,     -- cast bar on the target frame
    focusCast = true,      -- cast bar on the focus frame
    factionIcon = true,    -- Alliance / Horde crest on player targets and focus
    raceText = false,      -- race name next to that crest
    raidSelf = true,       -- your own button in the raid frames
    partySelf = false,     -- your own frame at the top of the party column
    partyPets = false,     -- small pet bars under the party frames (/sao partypets)
    raidPets = false,      -- raid pet buttons to the right of the raid groups (/sao raidpets)
    rareNotice = true,     -- "Rare enemy detected" system notice when a rare's nameplate appears
    rareSound = true,      -- chime with that notice
    eliteBorders = true,   -- gold / silver / red borders for elite, rare and boss enemies
    guildNames = true,     -- <Guild> under player names (frames and nameplates)
    restZ = true,          -- floating Z's on the player frame while resting
    healPredict = true,    -- translucent green incoming-heal extension on health bars
    absorbs = true,        -- pale-blue shield (damage absorb) layer after the heals
    levelColors = true,    -- color enemy levels gray / green / white / orange / red by difficulty
    friendlyPlates = true, -- turn on friendly player nameplates (health bars, not name-only)
    friendlyNPCs = false,  -- also friendly NPC nameplates (busy in cities)
    friendlyClickThrough = true, -- friendly nameplates don't catch mouse clicks
    dungeonFriendlyStyle = true, -- Blizzard friendly plates (dungeons): class colours, no realm names
    threatRole = "auto",   -- "auto" (stance/form/spec/role), "TANK" or "DPS"
    locked = true,
    hideBlizzard = true,
    pos = {},
}

-- Single-unit frames. scale multiplies the global scale.
local UNITS = {
    { key = "player", unit = "player", scale = 1.00, point = { "TOPLEFT", "TOPLEFT", 24, -30 } },
    { key = "target", unit = "target", scale = 0.90, point = { "TOP", "TOP", 0, -30 } },
    { key = "targettarget", unit = "targettarget", scale = 0.90, tot = true },
    { key = "focus", unit = "focus", scale = 0.80, point = { "TOP", "TOP", 0, -225 } },
    { key = "party1", unit = "party1", party = 1 },
    { key = "party2", unit = "party2", party = 2 },
    { key = "party3", unit = "party3", party = 3 },
    { key = "party4", unit = "party4", party = 4 },
}
local PARTY_SCALE = 0.72
local PARTY_POINT = { "TOPLEFT", "TOPLEFT", 32, -240 } -- offsets are in the frame's own (0.72) scale
local RAID_POINT  = { "TOPLEFT", "TOPLEFT", 28, -150 }

-- Colors (SAO convention: green > 50%, yellow 20-50%, red < 20%).
local C_GREEN  = { 0.56, 0.86, 0.16 }
local C_YELLOW = { 0.96, 0.80, 0.10 }
local C_RED    = { 0.90, 0.16, 0.16 }
local C_GREY   = { 0.45, 0.45, 0.45 }

-- Layout (unscaled pixels).
local PANEL_W, PANEL_H = 436, 62           -- player / target / party
local BAR_X, BAR_Y, BAR_W, BAR_H = 128, -8, 256, 36 -- BAR_X = room for the name column
local AURA_GAP = 18 -- aura rows start this far under the health bar (clears the power bar and LV line)
local RAID_W, RAID_H, RAID_GAP = 140, 52, 4 -- one raid button
local RAID_BAR_W, RAID_BAR_H = 112, 14

-- Debuff icons: count, icon size, and where the row starts.
local DEBUFFS = {
    big   = { max = 8, size = 24, point = { "TOPLEFT", "BOTTOMLEFT", BAR_X, -3 } },  -- player: under the bar
    target = { max = 7, size = 24, point = { "TOPLEFT", "BOTTOMLEFT", BAR_X, -3 } }, -- target: under the bar
    party = { max = 6, size = 28, point = { "TOPLEFT", "TOPRIGHT", 4, -4 } },    -- party: to the right
    raid  = { max = 4, size = 12, point = { "TOPLEFT", "TOPLEFT", 5, -39 } },    -- raid: inside, under the power bar
}
-- Buff icons (player and target only). Rows stack under the frame; order per unit below.
local BUFFS = { max = 12, size = 22 }
local BUFFS_TARGET = { max = 7, size = 22 }
local BUFF_BORDER = { 0.12, 0.12, 0.14 }

local DEBUFF_COLORS = {
    Magic   = { 0.20, 0.60, 1.00 },
    Curse   = { 0.60, 0.00, 1.00 },
    Disease = { 0.60, 0.40, 0.00 },
    Poison  = { 0.00, 0.60, 0.00 },
    none    = { 0.80, 0.00, 0.00 },
}

-- Power bar colors by power type (falls back to Blizzard's PowerBarColor).
local POWER_COLORS = {
    MANA        = { 0.25, 0.50, 1.00 },
    RAGE        = { 0.90, 0.15, 0.15 },
    ENERGY      = { 1.00, 0.85, 0.20 },
    FOCUS       = { 1.00, 0.50, 0.25 },
    RUNIC_POWER = { 0.00, 0.82, 1.00 },
}

local db
local UpdateHealth -- defined with the update functions below
local frames = {}      -- single-unit frames by key
local raidButtons = {} -- buttons spawned by the raid headers
local raidHeaders = {} -- one secure group header per raid group
local partyContainer, raidAnchor

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) or false
end

local function Plain(v)
    if IsSecret(v) then return nil end
    return v
end

local BOLD_FONT = "Fonts\\FRIZQT__.TTF"

local function SetFont(fs, size, bold)
    -- FontString:SetFont returns nothing, so check with GetFont whether it took.
    -- ns.fontPath is the optional SAO-style font (Fonts\SAOUI.ttf), chosen in Init.
    local flags = bold and "THICKOUTLINE" or "OUTLINE"
    local sao = bold and (ns.fontBoldPath or ns.fontPath) or ns.fontPath
    fs:SetFont(sao or (bold and BOLD_FONT or FONT), size, flags)
    if not fs:GetFont() and bold and ns.fontBoldPath and ns.fontPath then fs:SetFont(ns.fontPath, size, flags) end
    if not fs:GetFont() then fs:SetFont(STANDARD_TEXT_FONT, size, flags) end
    fs:SetShadowOffset(bold and 2 or 1, bold and -2 or -1)
    fs:SetShadowColor(0, 0, 0, bold and 1 or 0.8)
    fs:SetTextColor(1, 1, 1)
end

local function Abbrev(v)
    local fn = AbbreviateNumbers or AbbreviateLargeNumbers
    if fn then
        local ok, r = pcall(fn, v)
        if ok then return r end
    end
    return v
end

-- Like Abbrev, but with two decimals: 2874 -> "2.87K", 3000 -> "3.00K", 950 -> "950".
-- Hidden (secret) values go to the client's formatter with two-decimal breakpoints.
local Abbrev2
do
    local BP2 = {
        -- abbreviationIsGlobal = false: use "K"/"M"/"B" as written (else looked up as globals)
        { breakpoint = 1e9, abbreviation = "B", significandDivisor = 1e7, fractionDivisor = 100, abbreviationIsGlobal = false },
        { breakpoint = 1e6, abbreviation = "M", significandDivisor = 1e4, fractionDivisor = 100, abbreviationIsGlobal = false },
        { breakpoint = 1e3, abbreviation = "K", significandDivisor = 10,  fractionDivisor = 100, abbreviationIsGlobal = false },
        { breakpoint = 1,   abbreviation = "",  significandDivisor = 1,   fractionDivisor = 1,   abbreviationIsGlobal = false },
    }
    local BP2_OPTS = { breakpointData = BP2 }
    Abbrev2 = function(v)
        if type(v) == "number" and not (issecretvalue and issecretvalue(v)) then
            local a = math.abs(v)
            if a >= 1e9 then return ("%.2fB"):format(math.floor(v / 1e7) / 100) end
            if a >= 1e6 then return ("%.2fM"):format(math.floor(v / 1e4) / 100) end
            if a >= 1e3 then return ("%.2fK"):format(math.floor(v / 10) / 100) end
            return ("%d"):format(v)
        end
        if AbbreviateNumbers then
            local ok, r = pcall(AbbreviateNumbers, v, BP2_OPTS)
            if ok and (IsSecret(r) or r ~= nil) then return r end
        end
        return Abbrev(v)
    end
end

local function Print(msg)
    print("|cff7fd1ffSAO Frames|r: " .. msg)
end

---------------------------------------------------------------------------
-- Error log: every Lua error that comes from this addon is recorded (message,
-- count, first stack) in SAOFramesDB.errors, then passed on to the normal error
-- handler unchanged. /sao errors lists them; /sao clearerrors empties the log.
---------------------------------------------------------------------------
local pendingErrors = {}
local MAX_ERRORS = 40

local function ErrorStore()
    if SAOFramesDB then
        SAOFramesDB.errors = SAOFramesDB.errors or {}
        return SAOFramesDB.errors
    end
    return pendingErrors
end

local function LogError(msg, stack)
    msg = tostring(msg)
    local store = ErrorStore()
    local e = store[msg]
    if e then
        e.count = e.count + 1
        e.last = date("%H:%M:%S")
        return
    end
    local n = 0
    for _ in pairs(store) do n = n + 1 end
    if n >= MAX_ERRORS then return end
    store[msg] = { count = 1, first = date("%Y-%m-%d %H:%M:%S"), last = date("%H:%M:%S"),
                   stack = stack and stack:sub(1, 1500) or nil, combat = InCombatLockdown() }
end

do
    local previous = geterrorhandler()
    seterrorhandler(function(msg, ...)
        pcall(function()
            local text = tostring(msg)
            local stack = debugstack and debugstack(3) or ""
            if text:find("SAOFrames", 1, true) or stack:find("SAOFrames", 1, true) then
                LogError(text, stack)
            end
        end)
        return previous(msg, ...)
    end)

    local blocked = CreateFrame("Frame")
    blocked:RegisterEvent("ADDON_ACTION_BLOCKED")
    blocked:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    blocked:SetScript("OnEvent", function(_, event, addon, func)
        if addon == ADDON then
            pcall(LogError, event .. ": " .. tostring(func), debugstack and debugstack(2) or nil)
        end
    end)
end

-- Step color curve so the bar can be colored even when health is secret.
local healthCurve
pcall(function()
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and UnitHealthPercent) then return end
    local c = C_CurveUtil.CreateColorCurve()
    if Enum.LuaCurveType and c.SetType then c:SetType(Enum.LuaCurveType.Step) end
    c:AddPoint(0.0, CreateColor(unpack(C_RED)))
    c:AddPoint(0.2, CreateColor(unpack(C_YELLOW)))
    c:AddPoint(0.5, CreateColor(unpack(C_GREEN)))
    healthCurve = c
end)

local INTERP = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut

-- Health percent (0-100). Plain math when allowed, otherwise the client computes it
-- and the (possibly secret) result goes straight into a FontString.
local function HealthPercent(u, cur, max)
    if not IsSecret(cur) and not IsSecret(max) then
        if max and max > 0 then return cur / max * 100 end
        return nil
    end
    if UnitHealthPercent then
        local scale = CurveConstants and CurveConstants.ScaleTo100
        local ok, p = pcall(UnitHealthPercent, u, true, scale)
        if ok and scale then return p end
        if ok and not IsSecret(p) and p then return p * 100 end
    end
    return nil
end

---------------------------------------------------------------------------
-- Shared visuals
---------------------------------------------------------------------------

-- Optional dark panel behind a frame (off by default on big frames: /sao bg).
local function AddPanel(f)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 1)
    bg:SetGradient("HORIZONTAL", CreateColor(0.07, 0.08, 0.11, 0.85), CreateColor(0.15, 0.17, 0.21, 0.55))

    local edge = f:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT"); edge:SetPoint("TOPRIGHT")
    edge:SetHeight(1)
    edge:SetColorTexture(1, 1, 1, 0.22)

    f.panel = { bg, edge }
end

-- The angled SAO bar: a StatusBar whose fill is clipped to the shape by a mask.
-- prefix picks the texture set ("Bar" = slim, "RaidBar" = full).
-- Big frames get a slanted class chip (class icon cut to shape, class-colored outline);
-- raid frames get the small flat badge.
local function AddBar(f, x, y, w, h, prefix, chip, glowMargin)
    local bar = CreateFrame("StatusBar", nil, f)
    bar:SetPoint("TOPLEFT", x, y)
    bar:SetSize(w, h)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)

    local shapeBg = bar:CreateTexture(nil, "BACKGROUND")
    shapeBg:SetAllPoints()
    shapeBg:SetTexture(MEDIA .. prefix)
    shapeBg:SetVertexColor(0, 0, 0, 0.6)

    local mask = bar:CreateMaskTexture()
    mask:SetAllPoints()
    mask:SetTexture(MEDIA .. prefix .. "Mask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    bar:GetStatusBarTexture():AddMaskTexture(mask)

    local gloss = bar:CreateTexture(nil, "OVERLAY", nil, 1)
    gloss:SetAllPoints()
    gloss:SetTexture(MEDIA .. prefix .. "Gloss")
    gloss:SetBlendMode("ADD")

    local border = bar:CreateTexture(nil, "OVERLAY", nil, 2)
    border:SetAllPoints()
    border:SetTexture(MEDIA .. prefix .. "Border")
    border:SetVertexColor(0.88, 0.92, 0.96, 0.95)
    f.barBorder = border

    -- Incoming heals: a full-width StatusBar that starts where the health fill ends.
    -- Its value is the (possibly hidden) heal amount on the same 0..max scale, so no
    -- math on secret values is needed; the bar-shaped mask clips anything past full.
    local heal = CreateFrame("StatusBar", nil, bar)
    heal:SetFrameLevel(bar:GetFrameLevel())
    heal:SetPoint("TOPLEFT", bar:GetStatusBarTexture(), "TOPRIGHT")
    heal:SetPoint("BOTTOMLEFT", bar:GetStatusBarTexture(), "BOTTOMRIGHT")
    heal:SetWidth(w)
    heal:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    heal:SetStatusBarColor(0.35, 1, 0.55, 0.45)
    heal:SetMinMaxValues(0, 1)
    heal:SetValue(0)
    local hmask = heal:CreateMaskTexture()
    hmask:SetAllPoints(bar)
    hmask:SetTexture(MEDIA .. prefix .. "Mask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    heal:GetStatusBarTexture():AddMaskTexture(hmask)
    heal:Hide()
    f.healBar = heal

    -- Shields (damage absorbs): the next layer, starting where the heal layer ends.
    local absorb = CreateFrame("StatusBar", nil, bar)
    absorb:SetFrameLevel(bar:GetFrameLevel())
    absorb:SetPoint("TOPLEFT", heal:GetStatusBarTexture(), "TOPRIGHT")
    absorb:SetPoint("BOTTOMLEFT", heal:GetStatusBarTexture(), "BOTTOMRIGHT")
    absorb:SetWidth(w)
    absorb:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    absorb:SetStatusBarColor(0.7, 0.9, 1, 0.55)
    absorb:SetMinMaxValues(0, 1)
    absorb:SetValue(0)
    local amask = absorb:CreateMaskTexture()
    amask:SetAllPoints(bar)
    amask:SetTexture(MEDIA .. prefix .. "Mask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    absorb:GetStatusBarTexture():AddMaskTexture(amask)
    absorb:Hide()
    f.absorbBar = absorb
    f.absorbOnHealth = false -- anchored to the heal layer (see AnchorAbsorb)
    -- Bright edge at the bar's end when the shield is bigger than the missing health.
    local over = absorb:CreateTexture(nil, "OVERLAY")
    over:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
    over:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
    over:SetWidth(math.max(4, math.floor(h * 0.35)))
    over:SetColorTexture(1, 1, 1, 1)
    over:SetGradient("HORIZONTAL", CreateColor(0.7, 0.9, 1, 0), CreateColor(0.85, 0.95, 1, 0.9))
    over:AddMaskTexture(amask)
    over:SetAlpha(0)
    f.overAbsorb = over
    -- Shield bigger than the missing health: the whole shield drawn from the bar's right
    -- end leftward, over the health (lighter, so the health still shows through). Child
    -- of the shield layer, so hiding that hides this too.
    local ov = CreateFrame("StatusBar", nil, absorb)
    ov:SetFrameLevel(bar:GetFrameLevel() + 1)
    ov:SetAllPoints(bar)
    ov:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    ov:SetStatusBarColor(0.75, 0.92, 1, 0.42)
    if ov.SetReverseFill then ov:SetReverseFill(true) end
    ov:SetMinMaxValues(0, 1)
    ov:SetValue(0)
    local omask = ov:CreateMaskTexture()
    omask:SetAllPoints(bar)
    omask:SetTexture(MEDIA .. prefix .. "Mask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    ov:GetStatusBarTexture():AddMaskTexture(omask)
    ov:SetAlpha(0)
    f.absorbOver = ov

    -- Text inside the bar lives on its own layer above the heal overlay.
    local textLayer = CreateFrame("Frame", nil, bar)
    textLayer:SetAllPoints(bar)
    textLayer:SetFrameLevel(bar:GetFrameLevel() + 3)
    f.barText = textLayer

    -- Elite / rare / boss: a second, colored outline just outside the normal one.
    local edge = bar:CreateTexture(nil, "OVERLAY", nil, 0)
    local em = prefix == "RaidBar" and 1 or 2
    edge:SetPoint("TOPLEFT", bar, "TOPLEFT", -em, em)
    edge:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", em, -em)
    edge:SetTexture(MEDIA .. prefix .. "Border")
    edge:Hide()
    f.eliteEdge = edge

    -- Threat glow around the bar's edge (hidden until there's threat to show).
    local m = glowMargin or (prefix == "RaidBar" and 5 or 8)
    local glow = bar:CreateTexture(nil, "BACKGROUND", nil, -8)
    glow:SetPoint("TOPLEFT", bar, "TOPLEFT", -m, m)
    glow:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", m, -m)
    glow:SetTexture(MEDIA .. prefix .. "Glow")
    glow:SetBlendMode("ADD")
    glow:Hide()
    f.threatGlow = glow

    local badge, badgeBorder
    if chip then
        badge = bar:CreateTexture(nil, "ARTWORK")
        badge:SetSize(chip, chip)
        badge:SetPoint("TOPLEFT", bar, "TOPRIGHT", -3, 0)
        badge:SetTexture(MEDIA .. "Chip")

        local ci = bar:CreateTexture(nil, "OVERLAY", nil, 3)
        ci:SetAllPoints(badge)
        local cmask = bar:CreateMaskTexture()
        cmask:SetAllPoints(badge)
        cmask:SetTexture(MEDIA .. "ChipMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        ci:AddMaskTexture(cmask)
        ci:Hide()
        f.classIcon = ci

        badgeBorder = bar:CreateTexture(nil, "OVERLAY", nil, 4)
        badgeBorder:SetAllPoints(badge)
        badgeBorder:SetTexture(MEDIA .. "ChipBorder")
    else
        local bw, bh = math.floor(h * 1.3 + 0.5), math.floor(h * 0.65 + 0.5)
        badge = bar:CreateTexture(nil, "ARTWORK")
        badge:SetSize(bw, bh)
        badge:SetPoint("TOPLEFT", bar, "TOPRIGHT", 0, 0)
        badge:SetTexture(MEDIA .. "Badge")

        badgeBorder = bar:CreateTexture(nil, "OVERLAY", nil, 2)
        badgeBorder:SetAllPoints(badge)
        badgeBorder:SetTexture(MEDIA .. "BadgeBorder")
    end
    badgeBorder:SetVertexColor(0.88, 0.92, 0.96, 0.95)

    f.bar, f.badge, f.badgeBorder = bar, badge, badgeBorder
end

-- Thin slanted power bar (mana / rage / energy ...) under the health bar's thick section.
local function AddPowerBar(f, x, y, w, h, withText)
    local p = CreateFrame("StatusBar", nil, f)
    p:SetPoint("TOPLEFT", f.bar, "TOPLEFT", x, y)
    p:SetSize(w, h)
    p:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    p:SetMinMaxValues(0, 1)
    p:SetValue(1)

    local bg = p:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(MEDIA .. "Power")
    bg:SetVertexColor(0, 0, 0, 0.6)

    local mask = p:CreateMaskTexture()
    mask:SetAllPoints()
    mask:SetTexture(MEDIA .. "PowerMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    p:GetStatusBarTexture():AddMaskTexture(mask)

    local border = p:CreateTexture(nil, "OVERLAY")
    border:SetAllPoints()
    border:SetTexture(MEDIA .. "PowerBorder")
    border:SetVertexColor(0.88, 0.92, 0.96, 0.85)

    if withText then
        p.text = p:CreateFontString(nil, "OVERLAY")
        SetFont(p.text, 11)
        p.text:SetPoint("LEFT", p, "RIGHT", 4, 0)
    end

    f.power = p
end

-- Aggro spikes: a pulsing chevron cluster on each side (right one mirrored).
local function AddSpikes(f, w, h, leftPoint, rightPoint, push)
    f.spikes = {}
    for i, side in ipairs({ "LEFT", "RIGHT" }) do
        local sp = f:CreateTexture(nil, "OVERLAY", nil, 5)
        sp:SetSize(w, h)
        sp:SetTexture(MEDIA .. "Spikes")
        sp:SetBlendMode("BLEND")
        if side == "RIGHT" then sp:SetTexCoord(1, 0, 0, 1) end
        sp:SetPoint(unpack(side == "LEFT" and leftPoint or rightPoint))
        local ag = sp:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(1); a:SetToAlpha(0.55); a:SetDuration(0.4)
        local t = ag:CreateAnimation("Translation")
        t:SetOffset(side == "LEFT" and -push or push, 0); t:SetDuration(0.4)
        sp.anim = ag
        sp:Hide()
        f.spikes[i] = sp
    end
end

local function AddTooltip(f)
    f:HookScript("OnEnter", function(self)
        local u = self.preview and "player" or self.unit
        if u and UnitExists(u) then
            GameTooltip_SetDefaultAnchor(GameTooltip, self)
            GameTooltip:SetUnit(u)
            GameTooltip:Show()
        end
    end)
    f:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function AuraOnEnter(self)
    local id = self.auraInstanceID
    if not IsSecret(id) and id == nil then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    local fn = self.isBuff and GameTooltip.SetUnitBuffByAuraInstanceID or GameTooltip.SetUnitDebuffByAuraInstanceID
    local ok = fn and pcall(fn, GameTooltip, self.unit, self.auraInstanceID, self.filter)
    if not ok then ok = pcall(GameTooltip.SetUnitAura, GameTooltip, self.unit, self.index, self.filter) end
    if ok then GameTooltip:Show() else GameTooltip:Hide() end
end

-- A row of aura icons (border colored by debuff type or dark for buffs, cooldown
-- swipe, stack count). The first icon's position is set by the caller / UpdateAuras.
local function AddAuraRow(f, layout, showNumbers, isBuff)
    local row = {}
    for i = 1, layout.max do
        local icon = CreateFrame("Frame", nil, f)
        icon:SetSize(layout.size, layout.size)
        icon.isBuff = isBuff
        if i > 1 then icon:SetPoint("LEFT", row[i - 1], "RIGHT", showNumbers and 4 or 2, 0) end

        icon.border = icon:CreateTexture(nil, "BACKGROUND")
        icon.border:SetAllPoints()
        icon.border:SetColorTexture(1, 1, 1, 1)
        if isBuff then icon.border:SetVertexColor(BUFF_BORDER[1], BUFF_BORDER[2], BUFF_BORDER[3]) end

        icon.tex = icon:CreateTexture(nil, "ARTWORK")
        icon.tex:SetPoint("TOPLEFT", 1, -1)
        icon.tex:SetPoint("BOTTOMRIGHT", -1, 1)
        icon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        icon.cd = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
        icon.cd:SetAllPoints(icon.tex)
        icon.cd:SetReverse(true)
        icon.cd:SetDrawEdge(false)
        icon.cd:SetHideCountdownNumbers(not showNumbers)
        if showNumbers and icon.cd.GetCountdownFontString then
            -- The client formats the timer (works even when the duration is secret);
            -- we just make it small and put it under the icon so neighbours don't collide.
            local cdText = icon.cd:GetCountdownFontString()
            if cdText and layout.timerInside then
                SetFont(cdText, 8)
            elseif cdText then
                SetFont(cdText, 9)
                cdText:ClearAllPoints()
                cdText:SetPoint("TOP", icon, "BOTTOM", 0, -1)
            end
        end

        local over = CreateFrame("Frame", nil, icon)
        over:SetAllPoints()
        over:SetFrameLevel(icon.cd:GetFrameLevel() + 2)
        icon.count = over:CreateFontString(nil, "OVERLAY")
        SetFont(icon.count, math.max(8, math.floor(layout.size * 0.45)))
        icon.count:SetPoint("BOTTOMRIGHT", 1, 0)

        -- Hover for a tooltip, but let clicks fall through to the unit frame.
        if icon.SetMouseClickEnabled then
            icon:EnableMouse(true)
            icon:SetMouseClickEnabled(false)
            icon:SetScript("OnEnter", AuraOnEnter)
            icon:SetScript("OnLeave", GameTooltip_Hide)
        end

        icon:Hide()
        row[i] = icon
    end
    return row
end

local function AddDebuffs(f, layout, showNumbers)
    f.debuffs = AddAuraRow(f, layout, showNumbers, false)
    local p = layout.point
    f.debuffs[1]:SetPoint(p[1], f, p[2], p[3], p[4])
end

---------------------------------------------------------------------------
-- Updates
---------------------------------------------------------------------------

local function SetBarColor(f, c)
    f.bar:SetStatusBarColor(c[1], c[2], c[3])
end
local function SetBarColorObj(bar, col) bar:SetStatusBarColor(col:GetRGB()) end
local function SetBarSelectionColor(bar, u) bar:SetStatusBarColor(UnitSelectionColor(u)) end

-- Nameplates: color by how the unit reacts to you, so you can tell at a glance
-- what will pull. Red = hostile (attacks on sight), yellow = neutral, green =
-- friendly, grey = tapped by someone else.
local C_TAPPED = { 0.55, 0.55, 0.55 }

local function ColorByReaction(f, u)
    if Plain(UnitIsTapDenied(u)) then SetBarColor(f, C_TAPPED) return end
    local r = Plain(UnitReaction(u, "player"))
    if r then
        SetBarColor(f, r <= 3 and C_RED or r == 4 and C_YELLOW or C_GREEN)
        return
    end
    -- Hidden reaction: Blizzard's own selection color is the same red/yellow/green.
    if not pcall(SetBarSelectionColor, f.bar, u) then
        SetBarColor(f, Plain(UnitCanAttack("player", u)) and C_RED or C_YELLOW)
    end
end

-- The target frame always shows a red bar on an enemy, whatever its threat
-- (nameplates keep their threat colors). Tapped mobs stay grey.
local function IsTargetEnemy(f, u)
    if f.preview or f.isPlate or db.targetRed == false or f.unit ~= "target" then return false end
    local can = Plain(UnitCanAttack("player", u or f.unit))
    if can ~= nil then return can == true end
    return Plain(UnitIsFriend("player", u or f.unit)) == false -- both secret: stay neutral
end

local function ColorHealth(f, u, cur, max)
    if f.threatColored then return end
    if IsTargetEnemy(f, u) then
        SetBarColor(f, Plain(UnitIsTapDenied(u)) and C_TAPPED or C_RED)
        return
    end
    if f.isPlate then ColorByReaction(f, u) return end
    if not IsSecret(cur) and not IsSecret(max) and max and max > 0 then
        local pct = cur / max
        SetBarColor(f, pct >= 0.5 and C_GREEN or pct >= 0.2 and C_YELLOW or C_RED)
        return
    end
    if healthCurve then
        local ok, col = pcall(UnitHealthPercent, u, true, healthCurve)
        if ok and col and pcall(SetBarColorObj, f.bar, col) then
            return
        end
    end
    SetBarColor(f, C_GREEN)
end

local CLASS_TEXTURE = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"

-- Class icon, cropped inward so the icon's own square frame is cut away and only
-- the emblem shows inside the slanted chip.
local ICON_CROP = 0.14

local function SetCropped(tex, l, r, t, b, crop)
    crop = crop or ICON_CROP
    local dx, dy = (r - l) * crop, (b - t) * crop
    tex:SetTexCoord(l + dx, r - dx, t + dy, b - dy)
end

-- Plain square class icons (no frame), e.g. Interface\Icons\ClassIcon_Hunter.
local CLASS_ICON_FILE = {
    WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
    SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid", DEATHKNIGHT = "DeathKnight",
    MONK = "Monk", DEMONHUNTER = "DemonHunter", EVOKER = "Evoker",
}

local function SetClassIcon(tex, class)
    local name = CLASS_ICON_FILE[class]
    if name and tex:SetTexture("Interface\\Icons\\ClassIcon_" .. name) ~= false then
        SetCropped(tex, 0, 1, 0, 1, 0.07)
        return true
    end
    local atlas = "classicon-" .. strlower(class)
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    local file = info and (info.file or info.filename)
    if file then
        tex:SetTexture(file)
        SetCropped(tex, info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord)
        return true
    end
    local tc = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if not tc then return false end
    tex:SetTexture(CLASS_TEXTURE)
    SetCropped(tex, tc[1], tc[2], tc[3], tc[4])
    return true
end

-- Big frames: class icon in the chip with a class-colored outline (red while you're in
-- combat); NPC targets get a chip filled with reaction color instead.
-- Raid frames: small badge filled with class color.
local classRGB = {}

local function UpdateBadge(f, u)
    local _, class = UnitClass(u)
    class = Plain(class)
    local isPlayer = Plain(UnitIsPlayer(u))
    local cc = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]

    local c = C_YELLOW
    if (f.kind == "enemy" or f.kind == "tot") and not isPlayer then
        local r = Plain(UnitReaction(u, "player"))
        if r then c = r <= 3 and C_RED or r == 4 and C_YELLOW or C_GREEN end
    elseif cc then
        c = classRGB[class]
        if not c then c = { cc.r, cc.g, cc.b }; classRGB[class] = c end
    end

    local hasIcon = false
    if f.classIcon then
        local want = class ~= nil and (isPlayer or f.kind ~= "enemy") and class or nil
        if want ~= f.iconClass then
            f.iconClass = want
            f.iconOk = want and SetClassIcon(f.classIcon, want) or false
        end
        hasIcon = f.iconOk or false
        f.classIcon:SetShown(hasIcon)
    end

    if hasIcon then
        f.badge:SetVertexColor(0.04, 0.05, 0.07, 0.9)
    else
        f.badge:SetVertexColor(c[1], c[2], c[3])
    end

    if f.kind == "player" and Plain(UnitAffectingCombat("player")) then
        f.badgeBorder:SetVertexColor(1, 0.15, 0.15, 1)
    elseif hasIcon then
        f.badgeBorder:SetVertexColor(c[1], c[2], c[3], 1)
    else
        f.badgeBorder:SetVertexColor(0.88, 0.92, 0.96, 0.95)
    end
end

-- Can I attack this unit? A hidden (secret) answer is treated as "yes" for enemy-style
-- frames: nameplate units often hide this, and hostile is the common case there.
local function CanAttack(u)
    local can = UnitCanAttack("player", u)
    if not IsSecret(can) then return can and true or false end
    local friend = UnitIsFriend("player", u)
    if not IsSecret(friend) then return not friend end
    return true
end

local function DebuffFilter(f, u)
    if f.kind == "enemy" and db.targetOnlyMine and CanAttack(u) then
        return "HARMFUL|PLAYER"
    end
    return "HARMFUL"
end

-- Border color by dispel type, resolved by the client (works when the type is secret).
local dispelCurve
pcall(function()
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and C_UnitAuras and C_UnitAuras.GetAuraDispelTypeColor) then return end
    local c = C_CurveUtil.CreateColorCurve()
    if Enum.LuaCurveType and c.SetType then c:SetType(Enum.LuaCurveType.Step) end
    for i, k in ipairs({ "none", "Magic", "Curse", "Disease", "Poison" }) do
        c:AddPoint(i - 1, CreateColor(unpack(DEBUFF_COLORS[k])))
    end
    c:AddPoint(5, CreateColor(unpack(DEBUFF_COLORS.none)))
    dispelCurve = c
end)

-- Fill one icon from an aura instance ID. In combat Midnight-style clients keep aura
-- contents secret, but instance IDs stay readable and these per-ID helpers hand the
-- secret values straight to the widgets. Each part is guarded on its own, so only a
-- missing icon texture keeps the debuff from showing.
-- Icons we've been able to read, by unit and aura instance ID. In combat the client may
-- hide aura details; auras that were already up (or seen while readable) keep their icon.
local iconCache = {}

local function CacheIcon(u, id, iconFile)
    if IsSecret(id) or IsSecret(iconFile) or not id or not iconFile then return end
    iconCache[u] = iconCache[u] or {}
    iconCache[u][id] = iconFile
end

local EMPTY = {}
local function AuraTex(icon, u, id, aura) local file = aura.icon; icon.tex:SetTexture(file); CacheIcon(u, id, file) end
local function AuraDispel(icon, u, id) icon.border:SetVertexColor(C_UnitAuras.GetAuraDispelTypeColor(u, id, dispelCurve):GetRGB()) end
local function AuraStacks(icon, u, id) icon.count:SetText(C_UnitAuras.GetAuraApplicationDisplayCount(u, id, 2, 99)) end
local function AuraDur(icon, u, id) icon.cd:SetCooldownFromDurationObject(C_UnitAuras.GetAuraDuration(u, id)) end

local function SetAura(icon, u, id, index, filter, stale, scanned)
    icon.unit, icon.index, icon.filter, icon.auraInstanceID = u, index, filter, id

    local aura, lookupErrored = scanned, scanned == nil
    if not aura and C_UnitAuras.GetAuraDataByAuraInstanceID then
        local ok, a = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, u, id)
        if ok then aura, lookupErrored = a, false end
    end
    -- From a stale (cached) list, "no data" means the aura has gone. From a live list it
    -- may just be hidden in combat, so fall back to the cached icon below.
    if stale and not lookupErrored and not aura then return false, "aura expired" end

    local okTex, texErr = false, "no aura data for id"
    if aura then
        okTex, texErr = pcall(AuraTex, icon, u, id, aura)
    end
    if not okTex then
        local cached = not IsSecret(id) and iconCache[u] and iconCache[u][id]
        if not cached and stale then return false, "icon: " .. tostring(texErr) end
        icon.tex:SetTexture(cached or "Interface\\Icons\\INV_Misc_QuestionMark")
    end
    aura = aura or EMPTY

    -- Border color (debuffs by dispel type; buffs stay dark).
    local colored = icon.isBuff or dispelCurve and pcall(AuraDispel, icon, u, id)
    if not colored then
        local okName, name = pcall(function() return Plain(aura.dispelName) end)
        local c = DEBUFF_COLORS[(okName and name) or "none"] or DEBUFF_COLORS.none
        icon.border:SetVertexColor(c[1], c[2], c[3])
    end

    -- Stack count (blank below 2).
    icon.count:SetText("")
    if C_UnitAuras.GetAuraApplicationDisplayCount then
        pcall(AuraStacks, icon, u, id)
    else
        pcall(function()
            local n = aura.applications
            if not IsSecret(n) and n and n > 1 then icon.count:SetText(n) end
        end)
    end

    -- Duration swipe.
    local timed = C_UnitAuras.GetAuraDuration and icon.cd.SetCooldownFromDurationObject and pcall(AuraDur, icon, u, id)
    if not timed then
        local ok = pcall(function()
            local dur, exp = aura.duration, aura.expirationTime
            if not IsSecret(dur) and not IsSecret(exp) and dur and dur > 0 then
                icon.cd:SetCooldown(exp - dur, dur)
            else
                icon.cd:Clear()
            end
        end)
        if not ok then icon.cd:Clear() end
    end

    icon:Show()
    return true
end

-- Diagnostics for /sao debug: which API answered, how many auras, last error.
local auraDiag = {}
local reportedErrors = {}

-- Length of a list the client returned (a table or a vector object).
local function VecLen(v)
    if v == nil then return nil end
    if type(v) == "table" then return #v end
    local ok, n = pcall(function() return #v end)
    if ok and type(n) == "number" then return n end
    ok, n = pcall(function() local c = 0 for _ in ipairs(v) do c = c + 1 end return c end)
    if ok then return n end
end

local function IdOf(aura)
    if type(aura) == "table" then
        local ok, id = pcall(rawget, aura, "auraInstanceID")
        if ok and id ~= nil then return id end
    end
    local ok, id = pcall(function() return aura.auraInstanceID end)
    if ok then return id end
end

-- Aura listing strategies, in order. Each returns a list of { id, index } or errors.
-- An empty answer from one doesn't end the search: on some clients an early method
-- comes back empty for enemies while a later one works.
local AURA_SOURCES = {
    { "GetUnitAuras", function(u, filter, max)
        local res = C_UnitAuras.GetUnitAuras(u, filter, max)
        local n = VecLen(res)
        if not n then error("returned " .. type(res)) end
        local list = {}
        for i = 1, math.min(n, max) do
            local id = IdOf(res[i])
            if id then list[#list + 1] = { id = id, index = i, aura = res[i] } end
        end
        -- Entries exist but none could be read: that's a failure, not "no auras".
        if n > 0 and #list == 0 then error("entries unreadable") end
        return list
    end, function() return C_UnitAuras and C_UnitAuras.GetUnitAuras end },

    { "GetUnitAuraInstanceIDs", function(u, filter, max)
        local ids = C_UnitAuras.GetUnitAuraInstanceIDs(u, filter, max)
        local n = VecLen(ids)
        if not n then error("returned " .. type(ids)) end
        local list = {}
        for i = 1, math.min(n, max) do list[#list + 1] = { id = ids[i], index = i } end
        return list
    end, function() return C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs end },

    { "GetAuraSlots", function(u, filter, max)
        local res = { C_UnitAuras.GetAuraSlots(u, filter, max) }
        local list = {}
        for i = 2, #res do -- res[1] is the continuation token
            local aura = C_UnitAuras.GetAuraDataBySlot(u, res[i])
            local id = aura and IdOf(aura)
            if id then list[#list + 1] = { id = id, index = #list + 1, aura = aura } end
            if #list >= max then break end
        end
        if #res > 1 and #list == 0 then error("slots unreadable") end
        return list
    end, function() return C_UnitAuras and C_UnitAuras.GetAuraSlots and C_UnitAuras.GetAuraDataBySlot end },

    { "GetAuraDataByIndex", function(u, filter, max)
        local list = {}
        for i = 1, 40 do
            if #list >= max then break end
            local aura = C_UnitAuras.GetAuraDataByIndex(u, i, filter)
            if not aura then break end
            local id = IdOf(aura)
            if id then list[#list + 1] = { id = id, index = i } end
        end
        return list
    end, function() return C_UnitAuras and C_UnitAuras.GetAuraDataByIndex end },

    { "AuraUtil.ForEachAura", function(u, filter, max)
        local list = {}
        AuraUtil.ForEachAura(u, filter, max, function(aura)
            local id = IdOf(aura)
            if id then list[#list + 1] = { id = id, index = #list + 1 } end
            return #list >= max
        end, true)
        return list
    end, function() return AuraUtil and AuraUtil.ForEachAura end },
}

local function ScanAuras(u, filter, max)
    local diag = { api = "none", tried = {} }
    local anyOk = false
    for _, src in ipairs(AURA_SOURCES) do
        local name, fn, available = src[1], src[2], src[3]
        if available() then
            local ok, list = pcall(fn, u, filter, max)
            if ok then
                diag.tried[#diag.tried + 1] = name .. "=" .. #list
                anyOk = true
                if #list > 0 then
                    diag.api, diag.err = name, nil
                    return list, diag
                end
            else
                diag.tried[#diag.tried + 1] = name .. "=error"
                diag.err = name .. ": " .. tostring(list)
            end
        end
    end
    -- Nothing found anywhere. If at least one method answered cleanly, there really are none.
    if anyOk then diag.err = nil end
    diag.api = "none found (" .. table.concat(diag.tried, ", ") .. ")"
    return {}, diag
end

local SAMPLE_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- Last aura list that could be read, per unit + filter, reused if the client refuses
-- to list auras mid-combat.
local listCache = {}

local function FillRow(f, row, u, filter, diagKey)
    local shown = 0
    local list, diag = ScanAuras(u, filter, #row)
    local scanErr = diag.err -- the scan's own error (SetAura failures below don't count)
    local ckey = u .. "|" .. filter
    if #list > 0 or not diag.err then
        listCache[ckey] = list
    elseif listCache[ckey] then
        list = {}
        for i, e in ipairs(listCache[ckey]) do list[i] = { id = e.id, index = e.index, stale = true } end
        diag.api = diag.api .. " (using last good list)"
    end
    diag.combat = InCombatLockdown()
    diag.count, diag.unit, diag.filter = #list, u, filter
    for _, entry in ipairs(list) do
        local icon = row[shown + 1]
        if not icon then break end
        local ok, good, why = pcall(SetAura, icon, u, entry.id, entry.index, filter, entry.stale, entry.aura)
        if ok and good then
            shown = shown + 1
        else
            diag.err = "SetAura: " .. tostring(ok and why or good)
            icon:Hide()
        end
    end
    -- Prune the icon cache to this row's auras, after SetAura has cached this pass's new
    -- icons (pruning first dropped them on frames with two rows).
    -- (f.noCachePrune: a second frame for the same unit - the party column's "player" -
    -- leaves the pruning to the main frame, which shows every row of that unit)
    if not scanErr and iconCache[u] and not f.noCachePrune then
        local keep = {}
        for _, entry in ipairs(list) do
            if not IsSecret(entry.id) and iconCache[u][entry.id] then keep[entry.id] = iconCache[u][entry.id] end
        end
        -- other rows (buffs vs debuffs) of the same unit share the cache: only prune per filter pass
        f.cacheKeep = f.cacheKeep or {}
        f.cacheKeep[filter] = keep
        local merged = {}
        for _, k in pairs(f.cacheKeep) do for id, file in pairs(k) do merged[id] = file end end
        iconCache[u] = merged
    end
    auraDiag[diagKey] = diag
    local rkey = (diag.combat and "c:" or "") .. (diag.err or "")
    if diag.err and diag.err ~= "SetAura: aura expired" and shown == 0 and not reportedErrors[rkey] then
        reportedErrors[rkey] = true
        Print("|cffff7070aura lookup problem|r (" .. u .. " " .. filter .. (diag.combat and ", in combat" or "") .. "): " .. diag.err)
    end
    return shown
end

local function FillSamples(row, n, isBuff)
    for i = 1, math.min(n, #row) do
        local icon = row[i]
        icon.tex:SetTexture(SAMPLE_ICON)
        local c = isBuff and BUFF_BORDER or DEBUFF_COLORS[i == 1 and "Magic" or i == 2 and "Poison" or "none"]
        icon.border:SetVertexColor(c[1], c[2], c[3])
        icon.count:SetText("")
        icon.cd:Clear()
        icon.auraInstanceID = nil
        icon:Show()
    end
    return math.min(n, #row)
end

-- Debuffs (and buffs on player/target). Big frames stack their rows under the frame:
-- player = buffs then debuffs, target = your debuffs then its buffs; empty rows collapse.
---------------------------------------------------------------------------
-- Aura containers. From 12.1 the game no longer lets addon code read hostile
-- units' auras in combat; instead it provides an "AuraContainer" widget that is
-- given a unit + filter string and enumerates / draws the auras itself (icon,
-- timer, stacks). When available, every aura row uses one; otherwise the older
-- C_UnitAuras-based rows above are used.
---------------------------------------------------------------------------
local HAS_AURA_CONTAINER, SetContainerUnit, AttachAuraContainers, UpdateAuraContainers, RestackAuras -- see block below
do
local FLOW_AXIS = AnchorUtil and AnchorUtil.FlowLayoutAxis or { Horizontal = 0, Vertical = 1 }
local FLOW_DIR  = AnchorUtil and AnchorUtil.FlowDirection or { Left = -1, Right = 1, Up = 1, Down = -1 }
local SORT_METHOD = AuraContainerSortMethod or { Default = 0, ExpirationOnly = 5 }
local SORT_DIR    = AuraContainerSortDirection or { Normal = 0, Reverse = 1 }

HAS_AURA_CONTAINER = (function()
    if not AuraContainerSortMethod then return false end
    local ok, fr = pcall(CreateFrame, "AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
    if not ok or not fr then return false end
    local good = type(fr.AddAuraGroup) == "function" and type(fr.SetUnit) == "function"
    fr:Hide()
    return good
end)()

-- Style one aura button the container creates. The container fills the icon,
-- cooldown swipe, timer text and stack count; we only build and register them.
local function StyleContainerIcon(button, opts)
    button:SetSize(opts.size, opts.size)
    if opts.noMouse then
        pcall(button.EnableMouse, button, false) -- nameplate icons: fully click- and hover-through
    elseif button.SetMouseClickEnabled then
        pcall(button.SetMouseClickEnabled, button, false) -- clicks pass through; hover keeps the aura tooltip
    else
        pcall(button.EnableMouse, button, false)
    end

    local border = button:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(1, 1, 1, 1)
    local c = opts.isBuff and BUFF_BORDER or DEBUFF_COLORS.none
    border:SetVertexColor(c[1], c[2], c[3])

    -- Debuffs: the game colours this border by dispel type (magic, curse, disease,
    -- poison...) even when the aura is secret; debuffs with no type keep the red base.
    if not opts.isBuff and button.SetAuraBorder then
        local dispel = button:CreateTexture(nil, "BORDER")
        dispel:SetAllPoints()
        dispel:SetColorTexture(1, 1, 1, 1)
        if not pcall(button.SetAuraBorder, button, dispel) then dispel:Hide() end
    end

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pcall(button.SetIcon, button, icon)

    local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    cd:SetAllPoints(icon)
    cd:SetDrawEdge(false)
    if cd.SetDrawBling then cd:SetDrawBling(false) end
    cd:SetReverse(true)
    cd:SetHideCountdownNumbers(true)
    pcall(button.SetDurationCooldown, button, cd)

    local over = CreateFrame("Frame", nil, button)
    over:SetAllPoints()
    over:SetFrameLevel(cd:GetFrameLevel() + 2)

    if opts.timer then
        local t = over:CreateFontString(nil, "OVERLAY")
        if opts.timerInside then
            SetFont(t, 8)
            t:SetPoint("CENTER", icon, "CENTER", 0, 0)
        else
            SetFont(t, 9)
            t:SetPoint("TOP", button, "BOTTOM", 0, -1)
        end
        pcall(button.SetDurationText, button, t)
    end

    local count = over:CreateFontString(nil, "OVERLAY")
    SetFont(count, math.max(8, math.floor(opts.size * 0.45)))
    count:SetPoint("BOTTOMRIGHT", 1, 0)
    pcall(button.SetApplicationCount, button, count)
end

-- One aura row: a plain holder frame plus the game's container inside it.
-- opts: size, max, filter, isBuff, timer, timerInside, growUp, parent
local function MakeAuraContainer(opts)
    local holder = CreateFrame("Frame", nil, opts.parent)
    holder:SetSize(1, 1)
    -- Right-to-left rows need FlowDirection.Left; without it, fall back to left-to-right
    -- rather than failing (a failed container drops every row to the old style).
    if opts.growLeft and FLOW_DIR.Left == nil then opts.growLeft = nil end
    local ok, c = pcall(function()
        local c = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate")
        c:SetFlowLayoutAxis(FLOW_AXIS.Horizontal)
        c:SetFlowLayoutMaximumLineSize(math.huge)
        c:AddAuraGroup("main", opts.filter, {
            maxFrameCount = opts.max,
            candidateFilters = {},
            sortMethod = SORT_METHOD.ExpirationOnly,
            sortDirection = SORT_DIR.Normal,
            initializeFrame = function(button) StyleContainerIcon(button, opts) end,
            layout = { elementSpacing = opts.timer and not opts.timerInside and 4 or 2,
                       elementWidth = opts.size, elementHeight = opts.size },
        })
        local corner = (opts.growUp and "BOTTOM" or "TOP") .. (opts.growLeft and "RIGHT" or "LEFT")
        c:ClearAllPoints()
        c:SetPoint(corner, holder, corner, 0, 0)
        c:SetFlowLayoutAnchorPoint(corner)
        c:SetFlowLayoutGrowthDirection(opts.growLeft and FLOW_DIR.Left or FLOW_DIR.Right,
            opts.growUp and FLOW_DIR.Up or FLOW_DIR.Down)
        return c
    end)
    if not ok or not c then
        LogError("AuraContainer setup failed: " .. tostring(c))
        holder:Hide()
        return nil
    end
    holder.container, holder.filter = c, opts.filter
    pcall(holder.EnableMouse, holder, false)
    pcall(c.EnableMouse, c, false)
    return holder
end

SetContainerUnit = function(holder, unit, filter)
    local c = holder.container
    if filter and filter ~= holder.filter then
        holder.filter = filter
        if not pcall(c.SetAuraGroupFilterString, c, "main", filter) then holder.filter = nil end
        holder.unit = false -- force a refresh below (false ~= nil, so a nil unit still disables)
    end
    if unit ~= holder.unit then
        holder.unit = unit
        if unit then
            if pcall(c.SetUnit, c, unit) then pcall(c.SetEnabled, c, true)
            else holder.unit = nil; pcall(c.SetEnabled, c, false) end
        else
            pcall(c.SetEnabled, c, false)
        end
    end
end

-- Build the containers for a frame (replaces its old aura rows).
-- rows: list of { kind = "debuffs"|"buffs", size, max, point = {p, rel, x, y} or anchorTo = previous row, ... }
AttachAuraContainers = function(f, rows, parent)
    if not HAS_AURA_CONTAINER then return false end
    local holders = {}
    for _, r in ipairs(rows) do
        local h = MakeAuraContainer({
            parent = parent or f, size = r.size, max = r.max,
            filter = r.kind == "buffs" and "HELPFUL" or (r.filter or "HARMFUL"),
            isBuff = r.kind == "buffs", timer = r.timer, timerInside = r.timerInside, growUp = r.growUp,
            growLeft = r.growLeft, noMouse = f.isPlate,
        })
        if not h then
            for _, old in ipairs(holders) do old:Hide() end
            return false
        end
        h.kind, h.role = r.kind, r.role
        local p = r.point
        h:SetPoint(p[1], p[2] or f, p[3], p[4], p[5])
        -- Second row: slides up into the first row's place while that row is empty.
        if r.emptyAbove and #holders > 0 then
            h.fullPoint, h.emptyPoint, h.above = p, r.emptyAbove, holders[#holders]
        end
        holders[#holders + 1] = h
    end
    -- The old rows stay hidden from now on.
    for _, row in ipairs({ f.debuffs or {}, f.buffs or {} }) do
        for _, icon in ipairs(row) do icon:Hide() end
    end
    f.auraHolders = holders
    return true
end

-- Does this row have anything to show? Ask the game for the unit's first aura with the
-- row's filter (the result is a table or nil; an error counts as "yes" to be safe).
local function RowHasAuras(h)
    local u = h.unit
    if not u or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return false end
    -- Enemy auras can be hidden from this query even when present: never collapse
    -- over them (the rows would overlap).
    if CanAttack(u) then return true end
    -- (the row's own filter is in the aura-container syntax; ask with the plain one)
    local ok, d = pcall(C_UnitAuras.GetAuraDataByIndex, u, 1, h.kind == "debuffs" and "HARMFUL" or "HELPFUL")
    if not ok then return true end
    return type(d) == "table"
end

-- Pull a second aura row up when the row above it is empty (no gap under the bar).
RestackAuras = function(f)
    if not f.auraHolders then return end
    for _, h in ipairs(f.auraHolders) do
        if h.above then
            local empty = not RowHasAuras(h.above)
            if empty ~= h.stackEmpty then
                h.stackEmpty = empty
                local p = empty and h.emptyPoint or h.fullPoint
                h:ClearAllPoints()
                h:SetPoint(p[1], p[2], p[3], p[4], p[5])
            end
        end
    end
end

UpdateAuraContainers = function(f)
    local u = f.preview and "player" or f.unit
    if u then
        local ex = UnitExists(u)
        if not IsSecret(ex) and not ex then u = nil end
    end
    local friendly
    if u and f.isPlate then friendly = not CanAttack(u) end
    local plateScale
    if f.isPlate then
        local ok, es = pcall(f.GetEffectiveScale, f)
        local ui = UIParent:GetEffectiveScale()
        if ok and not IsSecret(es) and es and es > 0 and ui > 0 then plateScale = es / ui end
    end
    for _, h in ipairs(f.auraHolders) do
        if plateScale and math.abs((h.plateScale or 1) - plateScale) > 0.01 then
            if pcall(h.SetScale, h, plateScale) then h.plateScale = plateScale end
        end
        local hu, filter = u, nil
        -- Role rows (nameplates): friendly rows only for friends, enemy rows only for enemies.
        if h.role and u then
            local wanted = (h.role == "friendly") == friendly
            -- Plate rows sit on UIParent: never show one for a plate that isn't on screen
            -- (otherwise it fights the QuarterTick sweep that hides orphaned rows).
            if wanted and f.isPlate then
                local okV, vis = pcall(f.IsVisible, f)
                if not okV or IsSecret(vis) or not vis then wanted = false end
            end
            if not wanted then hu = nil end
            h:SetShown(wanted)
        elseif h.role and f.isPlate then
            local okV, vis = pcall(f.IsVisible, f)
            if not okV or IsSecret(vis) or not vis then h:Hide() end
        end
        if h.kind == "debuffs" then
            filter = u and DebuffFilter(f, u) or h.filter
            if f.isPlate and filter == "HARMFUL|PLAYER" then filter = "HARMFUL|PLAYER|INCLUDE_NAME_PLATE_ONLY" end
        end
        if f.forceAuraUnit then h.unit = false end
        SetContainerUnit(h, hu, filter)
        -- A new target/focus doesn't always fire UNIT_AURA: nudge the container to re-read.
        if f.forceAuraUnit and hu and h.container.UpdateAllAuras then
            pcall(h.container.UpdateAllAuras, h.container)
        end
    end
    f.forceAuraUnit = nil
end

end -- aura container block

local function UpdateAuras(f)
    if f.auraHolders then UpdateAuraContainers(f) return end
    if not f.debuffs then return end
    local u = f.preview and "player" or f.unit
    local key = f.isPlate and "plate" or f.cfg and f.cfg.key or "raid"
    local counts = f.auraCounts or {}
    f.auraCounts = counts
    counts.debuffs, counts.buffs = 0, 0

    local ex = u and UnitExists(u) -- may be secret on plate tokens: never truth-test it directly
    if u and (IsSecret(ex) or ex) then
        counts.debuffs = FillRow(f, f.debuffs, u, DebuffFilter(f, u), key)
        if f.buffs then counts.buffs = FillRow(f, f.buffs, u, "HELPFUL", key .. "-buffs") end
    end
    if not db.locked and not f.isPlate then
        if counts.debuffs == 0 then counts.debuffs = FillSamples(f.debuffs, 3, false) end
        if f.buffs and counts.buffs == 0 then counts.buffs = FillSamples(f.buffs, 4, true) end
    end

    for i = counts.debuffs + 1, #f.debuffs do f.debuffs[i]:Hide() end
    if f.buffs then
        for i = counts.buffs + 1, #f.buffs do f.buffs[i]:Hide() end
        -- Stack rows: first non-empty row right under the frame, the next under it.
        local anchor = nil
        for _, name in ipairs(f.auraOrder) do
            local row = f[name]
            row[1]:ClearAllPoints()
            if anchor then
                row[1]:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -14)
            else
                row[1]:SetPoint("TOPLEFT", f.bar, "BOTTOMLEFT", 0, -AURA_GAP)
            end
            if counts[name] > 0 then anchor = row[1] end
        end
    end
end

-- Power bar: colored by the unit's current power type (so druids switch with forms).
-- Hidden for units with no power; on raid frames, healers only unless /sao raidpower.
local function UpdatePower(f)
    local p = f.power
    if not p then return end
    local u = f.preview and "player" or f.unit
    if not u then return end
    local ex = UnitExists(u) -- can be hidden on plate tokens: never truth-test it directly
    if not IsSecret(ex) and not ex then return end

    local show = true
    if f.plateManaBar then
        -- Nameplates: enemies that actually have a power pool (mana, rage, energy, ...);
        -- the max-power check below hides mobs without one. If the game hides the power
        -- type (secret, in combat), keep whatever was decided before.
        local token = select(2, UnitPowerType(u))
        if IsSecret(token) then
            show = db.plateMana ~= false and p:IsShown()
        else
            show = db.plateMana ~= false and token ~= nil and CanAttack(u)
        end
    elseif f.compact and not db.raidPowerAll and not f.preview then
        -- Healers only; with no roles assigned (common outside LFG), anyone using mana.
        local role = Plain(UnitGroupRolesAssigned(u))
        show = role == "HEALER" or ((role == nil or role == "NONE") and Plain(select(2, UnitPowerType(u))) == "MANA")
    end
    local max = UnitPowerMax(u)
    if not IsSecret(max) and (not max or max <= 0) then show = false end
    if f.plateManaBar and f.cast and p:IsShown() ~= show then
        -- cast bar sits just below the mana bar while it's shown
        f.cast:ClearAllPoints()
        f.cast:SetPoint("TOPLEFT", f.bar, "TOPLEFT", 16, show and -19 or -15)
    end
    p:SetShown(show)
    if not show then return end

    local _, token = UnitPowerType(u)
    token = Plain(token)
    local c = token and POWER_COLORS[token]
    if not c and token and PowerBarColor and PowerBarColor[token] then
        local pc = PowerBarColor[token]
        c = { pc.r, pc.g, pc.b }
        POWER_COLORS[token] = c
    end
    c = c or POWER_COLORS.MANA
    p:SetStatusBarColor(c[1], c[2], c[3])

    p:SetMinMaxValues(0, max)
    local cur = UnitPower(u)
    if not (db.smooth and pcall(p.SetValue, p, cur, INTERP)) then p:SetValue(cur) end
    if p.text then
        p.text:SetTextColor(c[1] * 0.4 + 0.6, c[2] * 0.4 + 0.6, c[3] * 0.4 + 0.6)
        -- mana with two decimals ("1.23K"); rage, energy, ... as whole numbers
        local num = token == "MANA" and Abbrev2(cur) or Abbrev(cur)
        if not pcall(p.text.SetFormattedText, p.text, "%s", num) then p.text:SetText("") end
    end
end

-- Health bar + text. Called from events and also polled 10x a second, so the number
-- is never behind the real value (execute range!). Percent is rounded down, so it
-- only reads 19% once the unit is really under 20%.
local function SetPercentText(fs, p)
    if not IsSecret(p) then
        fs:SetFormattedText("%d%%", math.floor(p))
        return true
    end
    -- Secret value: let the client format it; "%d" truncates like floor for positives.
    return pcall(fs.SetFormattedText, fs, "%d%%", p) or pcall(fs.SetFormattedText, fs, "%.0f%%", p)
end

-- Incoming heals (all healers), clamped by the game to the unit's missing health.
local healCalc
local function GetCalc()
    if healCalc == nil then
        healCalc = false
        if CreateUnitHealPredictionCalculator and UnitGetDetailedHealPrediction then
            local okC, c = pcall(CreateUnitHealPredictionCalculator)
            if okC and c then
                healCalc = c
                if c.SetIncomingHealClampMode then pcall(c.SetIncomingHealClampMode, c, 0) end -- missing health
                if c.SetIncomingHealOverflowPercent then pcall(c.SetIncomingHealOverflowPercent, c, 0) end
                -- shields clamp to the health still missing after heals, so "clamped" means
                -- "bigger than the missing health" (drives the over-health shield layer)
                if c.SetDamageAbsorbClampMode then pcall(c.SetDamageAbsorbClampMode, c, 0) end
            end
        end
    end
    return healCalc
end
local UpdateAbsorb
-- A StatusBar at its minimum may hide its fill texture and leave its rect stale, so a
-- shield chained to an empty heal layer could start at the wrong spot. When the heal
-- amount is known (plain) to be zero, start the shield at the health end instead.
-- A hidden amount can't be tested, so then we keep chaining. Re-anchor only on change.
local function AnchorAbsorb(f, toHealth)
    local ab = f.absorbBar
    if not ab or f.absorbOnHealth == toHealth then return end
    f.absorbOnHealth = toHealth
    local tex = (toHealth and f.bar or f.healBar):GetStatusBarTexture()
    ab:ClearAllPoints()
    ab:SetPoint("TOPLEFT", tex, "TOPRIGHT")
    ab:SetPoint("BOTTOMLEFT", tex, "BOTTOMRIGHT")
end
local function UpdateHeal(f, u, max, show)
    local hb = f.healBar
    if not hb then return end
    if not show or f.preview then
        hb:Hide()
        if f.absorbBar then f.absorbBar:Hide(); f.overAbsorb:SetAlpha(0) end
        return
    end
    -- Fill the shared calculator once for this unit; heals and shields both read it.
    local calc = GetCalc()
    f.calcFilled = calc and pcall(UnitGetDetailedHealPrediction, u, nil, calc) or false
    UpdateAbsorb(f, u, max)
    if not db.healPredict then
        -- Off: no heal layer; the shield layer starts at the health end.
        pcall(hb.SetMinMaxValues, hb, 0, 1); hb:SetValue(0); hb:Hide()
        AnchorAbsorb(f, true)
        return
    end
    local amt
    -- (UpdateAbsorb just filled the calculator for this unit)
    if f.calcFilled and healCalc then
        local okA, a = pcall(healCalc.GetIncomingHeals, healCalc)
        if okA then amt = a end
    end
    if not IsSecret(amt) and amt == nil and UnitGetIncomingHeals then
        local okU, a = pcall(UnitGetIncomingHeals, u)
        if okU then amt = a end
    end
    -- (never "amt or 0": that truth-tests a possibly hidden value)
    if not IsSecret(amt) and type(amt) ~= "number" then amt = 0 end
    if not pcall(hb.SetMinMaxValues, hb, 0, max) or not pcall(hb.SetValue, hb, amt) then
        pcall(hb.SetMinMaxValues, hb, 0, 1); hb:SetValue(0)
        amt = 0
    end
    hb:Show()
    -- (amt is only compared when it is a plain number)
    AnchorAbsorb(f, not IsSecret(amt) and amt <= 0)
end

-- Shields: total damage absorbs on the unit (hidden values are fine - no math).
-- The calculator also says whether the shield was cut off at full health; that
-- (possibly hidden) yes/no lights the bright edge via SetAlphaFromBoolean.
UpdateAbsorb = function(f, u, max)
    local ab = f.absorbBar
    if not ab then return end
    if not db.absorbs or f.preview then ab:Hide(); f.overAbsorb:SetAlpha(0) return end
    local amt, clamped
    if healCalc and healCalc.GetDamageAbsorbs and f.calcFilled then
        local ok, a, c = pcall(healCalc.GetDamageAbsorbs, healCalc)
        if ok then amt, clamped = a, c end
    end
    local fromTotal -- amt came straight from UnitGetTotalAbsorbs (unclamped)
    if not IsSecret(amt) and amt == nil and UnitGetTotalAbsorbs then
        local ok, a = pcall(UnitGetTotalAbsorbs, u)
        if ok then amt, fromTotal = a, true end
    end
    if not IsSecret(amt) and type(amt) ~= "number" then ab:Hide(); f.overAbsorb:SetAlpha(0) return end
    if not pcall(ab.SetMinMaxValues, ab, 0, max) or not pcall(ab.SetValue, ab, amt) then
        ab:Hide(); f.overAbsorb:SetAlpha(0) return
    end
    ab:Show()
    -- Full shield over the health when it doesn't fit in the missing health. The total
    -- (unclamped) amount sizes it; the clamped yes/no decides which layer shows.
    local ov, abTex = f.absorbOver, ab:GetStatusBarTexture()
    local total = amt
    if UnitGetTotalAbsorbs and not fromTotal then
        local okT, t = pcall(UnitGetTotalAbsorbs, u)
        if okT and (IsSecret(t) or type(t) == "number") then total = t end
    end
    -- (clamped may be secret: test it for nil only when it's plain)
    if not IsSecret(clamped) and clamped == nil and not IsSecret(total) and not IsSecret(max)
        and type(total) == "number" and type(max) == "number" then
        local cur = UnitHealth(u) -- no calculator answer: work it out when everything is plain
        if not IsSecret(cur) and type(cur) == "number" then clamped = total > (max - cur) end
    end
    local overOK = ov and pcall(ov.SetMinMaxValues, ov, 0, max) and pcall(ov.SetValue, ov, total)
    if IsSecret(clamped) then
        if not (f.overAbsorb.SetAlphaFromBoolean and pcall(f.overAbsorb.SetAlphaFromBoolean, f.overAbsorb, clamped, 1, 0)) then
            f.overAbsorb:SetAlpha(0)
        end
        local okO = overOK and ov.SetAlphaFromBoolean and pcall(ov.SetAlphaFromBoolean, ov, clamped, 1, 0)
        if not okO then
            if ov then ov:SetAlpha(0) end
            abTex:SetAlpha(1)
        elseif abTex.SetAlphaFromBoolean then
            pcall(abTex.SetAlphaFromBoolean, abTex, clamped, 0, 1) -- overlay covers that part
        end
    else
        local on = clamped == true
        f.overAbsorb:SetAlpha(on and 1 or 0)
        if ov then ov:SetAlpha((on and overOK) and 1 or 0) end
        abTex:SetAlpha((on and overOK) and 0 or 1)
    end
end

UpdateHealth = function(f)
    local u = f.preview and "player" or f.unit
    if not u then return end
    local ex = UnitExists(u) -- may be secret on plate tokens
    if not IsSecret(ex) and not ex then return end

    local cur, max = UnitHealth(u), UnitHealthMax(u)
    f.bar:SetMinMaxValues(0, max)
    if not (db.smooth and pcall(f.bar.SetValue, f.bar, cur, INTERP)) then f.bar:SetValue(cur) end

    local dead = Plain(UnitIsDeadOrGhost(u))
    local online = Plain(UnitIsConnected(u))
    UpdateHeal(f, u, max, online ~= false and not dead)
    -- Raid frames show only the percentage (in f.hp); big frames show "cur / max" plus f.pct.
    local pctText = f.pct or f.hp
    pctText:SetText("")
    if online == false then
        SetBarColor(f, C_GREY); f.hp:SetText("OFFLINE")
    elseif dead then
        SetBarColor(f, C_GREY); f.hp:SetText("DEAD")
    else
        ColorHealth(f, u, cur, max)
        if f.pct and not pcall(f.hp.SetFormattedText, f.hp, "%s / %s", Abbrev2(cur), Abbrev2(max)) then
            f.hp:SetText("")
        end
        local p = HealthPercent(u, cur, max)
        local havePct = IsSecret(p) or p ~= nil -- never compare a secret value, even to nil
        if not havePct or not SetPercentText(pctText, p) then
            if f.compact then pcall(f.hp.SetText, f.hp, Abbrev(cur)) end
        end
    end
end

-- Forever characters have a first name and a surname; UnitName returns them as its
-- two values (where retail returns name and realm). Big frames stack them on two lines.
local function SetUnitName(fs, u, stacked)
    local first, last = UnitName(u)
    local hasLast = IsSecret(last) or (last ~= nil and last ~= "")
    local fmt = hasLast and (stacked and "%s\n%s" or "%s %s") or "%s"
    if not pcall(fs.SetFormattedText, fs, fmt, first, last) then pcall(fs.SetText, fs, first) end
end

-- Raid target markers (skull, cross, star...): an icon on every frame and nameplate
-- of a marked unit, refreshed on RAID_TARGET_UPDATE and every frame update.
local AddRaidMark, UpdateRaidMark, InitRaidMarks
do
local marked = {} -- frames that carry a marker icon (plates included)

AddRaidMark = function(f, size, point, rel, relPoint, x, y)
    local layer = CreateFrame("Frame", nil, f)
    layer:SetAllPoints(f)
    layer:SetFrameLevel(f:GetFrameLevel() + 15)
    local icon = layer:CreateTexture(nil, "OVERLAY", nil, 7)
    icon:SetSize(size, size)
    icon:SetPoint(point, rel or f, relPoint or point, x or 0, y or 0)
    icon.home = { point, rel or f, relPoint or point, x or 0, y or 0 }
    icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    icon:Hide()
    f.raidMark = icon
    marked[#marked + 1] = f
end

-- The marker index is always a hidden (secret) value for addons, so it can't be
-- compared or used in math. Texture:SetSpriteSheetCell (12.0+) takes it as-is and
-- picks the cell from the 4x4 marker sheet - exactly what Blizzard's frames do.
local function SetMark(icon, idx)
    if icon.SetSpriteSheetCell then return icon:SetSpriteSheetCell(idx, 4, 4) end
    if SetRaidTargetIconTexture then return SetRaidTargetIconTexture(icon, idx) end
    local col, row = (idx - 1) % 4, math.floor((idx - 1) / 4) -- plain values only
    icon:SetTexCoord(col / 4, (col + 1) / 4, row / 4, (row + 1) / 4)
end

UpdateRaidMark = function(f, u)
    local icon = f.raidMark
    if not icon then return end
    u = u or (f.preview and "player" or f.unit)
    if not u or not GetRaidTargetIndex then icon:Hide() return end
    local okI, idx = pcall(GetRaidTargetIndex, u)
    -- Unmarked = nil. A secret value is never nil, so "secret" means marked.
    if not okI or not (IsSecret(idx) or type(idx) == "number") then icon:Hide() return end
    if not IsSecret(idx) and (idx < 1 or idx > 8) then icon:Hide() return end
    if pcall(SetMark, icon, idx) then icon:Show() else icon:Hide() end
end

InitRaidMarks = function()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("RAID_TARGET_UPDATE")
    ev:RegisterEvent("PLAYER_TARGET_CHANGED")
    ev:RegisterEvent("PLAYER_FOCUS_CHANGED")
    ev:RegisterEvent("GROUP_ROSTER_UPDATE")
    ev:SetScript("OnEvent", function()
        for _, f in ipairs(marked) do
            if f.unit or f.preview then UpdateRaidMark(f) else f.raidMark:Hide() end
        end
    end)
end
end -- raid markers

-- Extras: guild names under player names, and floating "Z"s on the player frame while
-- resting (inn / city). One table keeps the main chunk's local count down.
local Extras = {}
do
-- <Guild> under the name on big frames, and on a small line under the bar on player
-- nameplates (friendly buff/debuff rows on that plate move down to make room).
function Extras.UpdateGuild(f, u)
    if not f.name or (f.compact and not f.isPlate) then return end -- raid/ToT: no room
    local g
    if db.guildNames ~= false and u and not f.preview and Plain(UnitIsPlayer(u)) and GetGuildInfo then
        local ok, name = pcall(GetGuildInfo, u)
        if ok and (IsSecret(name) or (type(name) == "string" and name ~= "")) then g = name end
    end
    local has = IsSecret(g) or g ~= nil
    local t = f.guildText
    if not t then
        if not has then return end -- create lazily, on the first guilded unit
        t = f:CreateFontString(nil, "OVERLAY")
        if f.isPlate then
            SetFont(t, 9)
            t:SetPoint("TOPLEFT", f.bar, "BOTTOMLEFT", 4, -1)
            t:SetPoint("TOPRIGHT", f.bar, "BOTTOMRIGHT", -4, -1)
            t:SetJustifyH("LEFT")
        else
            SetFont(t, 10)
            t:SetPoint("TOPRIGHT", f.name, "BOTTOMRIGHT", 0, -2)
            t:SetWidth(BAR_X - 12)
            t:SetJustifyH("RIGHT")
        end
        t:SetWordWrap(false)
        t:SetTextColor(0.62, 0.86, 1)
        f.guildText = t
    end
    local shown = has and pcall(t.SetFormattedText, t, "<%s>", g) or false
    t:SetShown(shown)
    -- Plates: friendly aura rows sit under the guild line while it's shown.
    if f.isPlate and f.auraHolders and f.guildShift ~= shown then
        f.guildShift = shown
        local y = shown and -14 or -3
        for _, h in ipairs(f.auraHolders) do
            if h.role == "friendly" then
                h:ClearAllPoints()
                if h.kind == "buffs" then h:SetPoint("TOPLEFT", f.bar, "BOTTOMLEFT", 0, y)
                else h:SetPoint("TOPRIGHT", f.bar, "BOTTOMRIGHT", 0, y) end
            end
        end
    end
end

-- A pulsing "z Z Z" above the player frame's class chip while resting.
function Extras.InitRestZ()
    local pf = frames.player
    if not (pf and pf.badge) then return end
    local holder = CreateFrame("Frame", nil, pf)
    holder:SetSize(40, 40)
    holder:SetPoint("BOTTOMLEFT", pf.badge, "TOPRIGHT", -6, -4)
    holder:SetFrameLevel(pf:GetFrameLevel() + 25)
    -- Static "z Z Z" stepping up and to the right, with one slow gentle pulse on the group.
    local prev
    for i, size in ipairs({ 10, 13, 16 }) do
        local z = holder:CreateFontString(nil, "OVERLAY")
        SetFont(z, size, true)
        z:SetText(i == 1 and "z" or "Z")
        z:SetTextColor(0.62, 0.90, 1)
        if prev then z:SetPoint("BOTTOMLEFT", prev, "TOPRIGHT", -4, -8)
        else z:SetPoint("BOTTOMLEFT", 0, 0) end
        prev = z
    end
    local ag = holder:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local pulse = ag:CreateAnimation("Alpha")
    pulse:SetFromAlpha(1); pulse:SetToAlpha(0.45)
    pulse:SetDuration(1.4)
    pulse:SetSmoothing("IN_OUT")
    ag:Play()
    local function Update()
        local r = IsResting and Plain(IsResting())
        holder:SetShown(r == true and db.restZ ~= false)
    end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_UPDATE_RESTING")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:SetScript("OnEvent", Update)
    Extras.UpdateRestZ = Update
    Update()
end
end -- extras

-- Faction crest (and optional race name) on the target and focus frames, players only.
-- It sits on the "LV" line under the bar's left end, below the power bar: the name column,
-- raid mark, RARE tag, leader crown and guild line are all left of / above the bar, the
-- power number is right of the power bar, and "LV" is at the bar's right end.
-- Textures and a FontString only (no secure frames), so it updates fine in combat.
do
local CREST = {
    Alliance = { atlas = { "UI-HUD-UnitFrame-Player-PVP-AllianceIcon", "poi-alliance" },
                 tex = "Interface\\TargetingFrame\\UI-PVP-Alliance" },
    Horde    = { atlas = { "UI-HUD-UnitFrame-Player-PVP-HordeIcon", "poi-horde" },
                 tex = "Interface\\TargetingFrame\\UI-PVP-Horde" },
}
local SIZE = 14

local function SetCrest(icon, faction)
    if icon.faction == faction then return end
    icon.faction = faction
    local c = CREST[faction]
    if C_Texture and C_Texture.GetAtlasInfo then
        for _, a in ipairs(c.atlas) do
            local ok, info = pcall(C_Texture.GetAtlasInfo, a)
            if ok and type(info) == "table" and pcall(icon.SetAtlas, icon, a) then
                local w, h = info.width, info.height
                local wide = SIZE
                if type(w) == "number" and type(h) == "number" and h > 0 then
                    wide = math.max(SIZE - 4, math.min(SIZE + 4, math.floor(SIZE * w / h + 0.5)))
                end
                icon:SetSize(wide, SIZE)
                return
            end
        end
    end
    -- the old PvP TGAs keep the crest in the top-left ~62% of a padded 64x64 canvas
    icon:SetTexture(c.tex)
    icon:SetTexCoord(0, 0.62, 0, 0.62)
    icon:SetSize(SIZE, SIZE)
end

-- f.factionOK marks the frames that get it (target, focus). u: the unit shown.
function ns.UpdateFaction(f, u)
    if not (f.factionOK and f.bar) then return end
    local faction, race
    if u and UnitIsPlayer and Plain(UnitIsPlayer(u)) == true then -- secret = unknown: nothing
        if db.factionIcon ~= false and UnitFactionGroup then
            local ok, fg = pcall(UnitFactionGroup, u)
            fg = ok and Plain(fg) or nil
            if fg == "Alliance" or fg == "Horde" then faction = fg end
        end
        if db.raceText == true and UnitRace then
            local ok, r = pcall(UnitRace, u)
            if ok and (IsSecret(r) or (type(r) == "string" and r ~= "")) then race = r end
        end
    end
    local icon, txt = f.factionIcon, f.raceText
    if faction then
        if not icon then
            icon = f:CreateTexture(nil, "OVERLAY", nil, 6)
            icon:SetPoint("TOPLEFT", f.bar, "TOPLEFT", 4, -38)
            f.factionIcon = icon
        end
        SetCrest(icon, faction)
        icon:Show()
    elseif icon then
        icon:Hide()
    end
    local hasRace = IsSecret(race) or race ~= nil
    if hasRace and not txt then
        txt = f:CreateFontString(nil, "OVERLAY")
        SetFont(txt, 10)
        txt:SetTextColor(0.72, 0.76, 0.82) -- muted, under the white name / LV text
        txt:SetWordWrap(false)
        txt:SetJustifyH("LEFT")
        f.raceText = txt
    end
    if txt then
        local shown = hasRace and pcall(txt.SetText, txt, race) or false
        if shown then
            txt:ClearAllPoints()
            if faction then txt:SetPoint("LEFT", icon, "RIGHT", 3, 0)
            else txt:SetPoint("TOPLEFT", f.bar, "TOPLEFT", 6, -40) end
        end
        txt:SetShown(shown)
    end
end
end -- faction / race

-- Ready checks: a check / cross / "?" icon on party frames (next to the class chip)
-- and centred on raid frames. Stays up for a few seconds after the check ends, with
-- anyone who never answered shown as not ready.
local AddReadyCheck, InitReadyCheck
do
local TEX = {
    ready    = READY_CHECK_READY_TEXTURE or "Interface\\RaidFrame\\ReadyCheck-Ready",
    notready = READY_CHECK_NOT_READY_TEXTURE or "Interface\\RaidFrame\\ReadyCheck-NotReady",
    waiting  = READY_CHECK_WAITING_TEXTURE or "Interface\\RaidFrame\\ReadyCheck-Waiting",
}
local holders = {} -- every frame that has a ready-check icon
local hideToken = 0

AddReadyCheck = function(f, size, point, rel, relPoint, x, y)
    local layer = CreateFrame("Frame", nil, f)
    layer:SetAllPoints(f)
    layer:SetFrameLevel(f:GetFrameLevel() + 20)
    local icon = layer:CreateTexture(nil, "OVERLAY", nil, 7)
    icon:SetSize(size, size)
    icon:SetPoint(point, rel or f, relPoint or point, x or 0, y or 0)
    icon:Hide()
    f.readyIcon = icon
    holders[#holders + 1] = f
end

local function Refresh(finished)
    for _, f in ipairs(holders) do
        local icon, u = f.readyIcon, f.unit
        local st = u and Plain(GetReadyCheckStatus and GetReadyCheckStatus(u)) or nil
        if finished then
            -- the API usually answers nil once the check is over: use what we saw last
            if st == nil and u and f.readyUnit == u then st = f.readyStatus end
            if st == "waiting" then st = "notready" end
        else
            f.readyStatus, f.readyUnit = st, u
        end
        if st and TEX[st] and f:IsVisible() then
            icon:SetTexture(TEX[st])
            icon:Show()
        else
            icon:Hide()
        end
    end
end

InitReadyCheck = function()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("READY_CHECK")
    ev:RegisterEvent("READY_CHECK_CONFIRM")
    ev:RegisterEvent("READY_CHECK_FINISHED")
    ev:SetScript("OnEvent", function(_, event)
        if event == "READY_CHECK_FINISHED" then
            Refresh(true)
            hideToken = hideToken + 1
            local token = hideToken
            C_Timer.After(8, function()
                if token ~= hideToken then return end -- a new check started meanwhile
                for _, f in ipairs(holders) do f.readyIcon:Hide(); f.readyStatus, f.readyUnit = nil, nil end
            end)
        else
            hideToken = hideToken + 1
            Refresh(false)
        end
    end)
end
end -- ready check

-- Group role (tank / healer / dps) from what the player picked.
local ROLE_ATLAS = { TANK = "roleicon-tiny-tank", HEALER = "roleicon-tiny-healer", DAMAGER = "roleicon-tiny-dps" }

local function UpdateRole(f, u)
    local icon = f.roleIcon
    if not icon then return end
    local role = Plain(UnitGroupRolesAssigned(u))
    if f.preview then role = role ~= "NONE" and role or "DAMAGER" end
    local atlas = role and ROLE_ATLAS[role]
    if not atlas then icon:Hide() return end
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        icon:SetAtlas(atlas)
    elseif GetTexCoordsForRoleSmallCircle then
        icon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-PORTROLES")
        icon:SetTexCoord(GetTexCoordsForRoleSmallCircle(role))
    else
        icon:Hide() return
    end
    icon:Show()
end

-- Group leader crown / raid assistant flag on player, target, focus, party and raid
-- frames (not plates or target-of-target). Textures only, so it's fine in combat.
-- ns fields rather than locals: the main chunk is close to Lua's 200-local limit.
do
ns.leaderHolders = {}
ns.LEADER_TEX = "Interface\\GroupFrame\\UI-Group-LeaderIcon"
ns.ASSIST_TEX = "Interface\\GroupFrame\\UI-Group-AssistantIcon"

-- nameRight: where the right-aligned name ends (frame x) on big frames; the icon then
-- sits just left of the name's text. Raid buttons (nil): on the top-left corner.
function ns.AddLeaderIcon(f, size, nameRight)
    local layer = CreateFrame("Frame", nil, f)
    layer:SetAllPoints(f)
    layer:SetFrameLevel(f:GetFrameLevel() + 16)
    local icon = layer:CreateTexture(nil, "OVERLAY", nil, 7)
    icon:SetSize(size, size)
    if not nameRight then icon:SetPoint("TOPLEFT", f, "TOPLEFT", -2, 3) end
    icon:Hide()
    f.leaderIcon, f.leaderNameRight = icon, nameRight
    ns.leaderHolders[#ns.leaderHolders + 1] = f
end

-- Big frames: left of the name's actual text; a long, wrapped or hidden name pushes it
-- to the frame's top-left corner instead.
function ns.PlaceLeader(f)
    local right, icon = f.leaderNameRight, f.leaderIcon
    if not right then return end
    local ok, w = pcall(f.name.GetStringWidth, f.name)
    if not ok or IsSecret(w) or type(w) ~= "number" then w = nil end
    icon:ClearAllPoints()
    if w and right - w >= 20 then
        icon:SetPoint("RIGHT", f.name, "RIGHT", -(w + 3), 0)
    else
        icon:SetPoint("CENTER", f, "TOPLEFT", 4, -3)
    end
end

function ns.UpdateLeader(f)
    local icon = f.leaderIcon
    if not icon then return end
    local u = f.unit
    -- previews (unlocked party frames show "player") never get a made-up crown
    if db.leaderIcon == false or f.preview or not u or not UnitIsGroupLeader
        or not (IsInGroup and Plain(IsInGroup())) then
        icon:Hide() return
    end
    local ok, lead = pcall(UnitIsGroupLeader, u)
    if not ok then icon:Hide() return end
    local tex, secret, flag
    if IsSecret(lead) then
        tex, secret, flag = ns.LEADER_TEX, true, lead
        -- a known assistant can't be the leader: show their flag instead of a hidden crown
        if UnitIsGroupAssistant and IsInRaid and Plain(IsInRaid()) then
            local okA, asst = pcall(UnitIsGroupAssistant, u)
            if okA and not IsSecret(asst) and asst then tex, secret, flag = ns.ASSIST_TEX, nil, nil end
        end
    elseif lead then
        tex = ns.LEADER_TEX
    elseif UnitIsGroupAssistant and IsInRaid and Plain(IsInRaid()) then
        local okA, asst = pcall(UnitIsGroupAssistant, u)
        if okA and IsSecret(asst) then tex, secret, flag = ns.ASSIST_TEX, true, asst
        elseif okA and asst then tex = ns.ASSIST_TEX end
    end
    if not tex then icon:Hide() return end
    icon:SetTexture(tex)
    if secret then
        -- hidden yes/no: the game sets the alpha from it, no comparison needed
        if not (icon.SetAlphaFromBoolean and pcall(icon.SetAlphaFromBoolean, icon, flag, 1, 0)) then
            icon:Hide() return
        end
    else
        icon:SetAlpha(1)
    end
    ns.PlaceLeader(f)
    icon:Show()
end

-- PARTY_LEADER_CHANGED and /sao leader (roster changes already run UpdateFrame).
function ns.RefreshLeaders()
    for _, f in ipairs(ns.leaderHolders) do
        if f:IsShown() then ns.UpdateLeader(f) else f.leaderIcon:Hide() end
    end
end
end -- leader / assist

-- Put the left aggro arrow just left of the name's actual text.
local function PlaceLeftSpike(f)
    if not f.spikeHugsName then return end
    local boxW = f.name:GetWidth()
    if IsSecret(boxW) or not boxW then boxW = BAR_X - 12 end
    local ok, w = pcall(f.name.GetStringWidth, f.name)
    w = (ok and not IsSecret(w) and w) and math.min(w, boxW) or boxW
    local sp = f.spikes[1]
    sp:ClearAllPoints()
    sp:SetPoint("RIGHT", f.bar, "TOPLEFT", -(w + 6) - 8, -15)
end

-- Level text colored by difficulty vs. your level:
--   gray = no XP (trivial), green = easy, white = around your level,
--   orange = a few levels above, red = 5+ above or a ?? skull.
local LevelColor, SkullLevel
do
-- "??" (skull) mobs: the client hides their real level, so show a red "30+"
-- (your level + 10, the skull threshold) instead of a skull / "??".
SkullLevel = function()
    local pl = Plain(UnitLevel("player"))
    if type(pl) == "number" and pl > 0 then return (pl + 10) .. "+" end
    return "??"
end
local GRAY, GREEN, WHITE, ORANGE, RED = { 0.55, 0.55, 0.55 }, { 0.25, 0.85, 0.25 }, { 1, 1, 1 }, { 1, 0.5, 0.1 }, { 1, 0.15, 0.15 }
local function GrayLevel(pl)
    -- Highest mob level that gives no XP. Prefer the client's own answer.
    if GetQuestGreenRange then
        local ok, range = pcall(GetQuestGreenRange, "player")
        range = ok and Plain(range) or nil
        if type(range) == "number" then return pl - range - 1 end
    end
    if pl <= 5 then return 0 end
    if pl <= 39 then return pl - math.floor(pl / 10) - 5 end
    if pl <= 59 then return pl - math.floor(pl / 5) - 1 end
    return pl - 9
end
-- Returns r, g, b for a unit's level text (white if unknown or turned off).
LevelColor = function(u)
    if not db.levelColors then return 1, 1, 1 end
    local lv, pl = Plain(UnitLevel(u)), Plain(UnitLevel("player"))
    local c
    if type(lv) ~= "number" or type(pl) ~= "number" then c = WHITE
    elseif lv <= 0 then c = RED -- ?? (boss / far above you)
    else
        local d = lv - pl
        c = d >= 5 and RED or d >= 3 and ORANGE or d >= -2 and WHITE
            or lv > GrayLevel(pl) and GREEN or GRAY
    end
    return c[1], c[2], c[3]
end
end -- level colors

-- Elite / rare / boss borders on enemy-style frames and nameplates.
--   elite = gold, rare = silver, rare elite = gold outline + silver border,
--   boss = red outline + gold border.  Normal units keep the plain white border.
local UpdateClassification
do
local GOLD, SILVER, BOSSRED = { 1, 0.8, 0.2 }, { 0.78, 0.88, 1 }, { 1, 0.22, 0.18 }
local STYLES = {
    elite     = { edge = GOLD,    border = GOLD },
    rare      = { edge = SILVER,  border = SILVER },
    rareelite = { edge = GOLD,    border = SILVER },
    worldboss = { edge = BOSSRED, border = GOLD },
}

-- Rares: on top of the border, a diamond at each tip of the bar (silver; gold for rare
-- elites) and a small RARE tag in front of the name. The bar itself is unchanged.
local DIAMOND_SILVER, DIAMOND_GOLD = { 0.88, 0.92, 0.98 }, { 1, 0.82, 0.3 }
local function RareDecor(f, kind)
    local d = f.rareDecor
    if not kind then
        if d then -- hide even if the last draw didn't finish (d.shown never set)
            d.left:Hide(); d.right:Hide(); d.tag:Hide()
            if d.namePoint then
                f.name:ClearAllPoints()
                f.name:SetPoint(unpack(d.namePoint))
                if d.nameW then f.name:SetWidth(d.nameW) end
            end
            if d.movedMark and f.raidMark and f.raidMark.home then
                f.raidMark:ClearAllPoints()
                f.raidMark:SetPoint(unpack(f.raidMark.home))
                d.movedMark = nil
            end
            d.shown = false
        end
        return
    end
    if not d then
        d = {}
        local layer = f.barText or f.bar
        local midY = -math.floor(f.bar:GetHeight() * 26 / 64 + 0.5) -- centre of the bar's thick part
        local function Diamond()
            local t = layer:CreateTexture(nil, "OVERLAY", nil, 6)
            t:SetColorTexture(1, 1, 1, 1)
            t:SetSize(7, 7)
            if t.SetRotation then t:SetRotation(math.rad(45)) end
            t:Hide() -- shown only once the whole decor is placed
            return t
        end
        d.left = Diamond()
        d.left:SetPoint("CENTER", f.bar, "TOPLEFT", 1, midY)
        d.right = Diamond()
        if f.badge then
            d.right:SetPoint("CENTER", f.badge, "RIGHT", 0, 0)
        else
            d.right:SetPoint("CENTER", f.bar, "TOPRIGHT", -1, midY)
        end
        d.tag = CreateFrame("Frame", nil, f)
        d.tag:Hide()
        d.tag:EnableMouse(false)
        d.tag:SetFrameLevel(f.bar:GetFrameLevel() + 4)
        d.tag.bg = d.tag:CreateTexture(nil, "BACKGROUND")
        d.tag.bg:SetAllPoints()
        d.tag.text = d.tag:CreateFontString(nil, "OVERLAY")
        -- Dark text on a light chip: the game's plain font, no outline (a thick black
        -- outline on 8 px dark letters, in the thin SAO font, was unreadable).
        d.tag.text:SetFont(STANDARD_TEXT_FONT, 9, "")
        if not d.tag.text:GetFont() then SetFont(d.tag.text, 9) end
        d.tag.text:SetShadowOffset(0, 0)
        d.tag.text:SetPoint("CENTER", 0, 0)
        d.tag:SetHeight(13)
        local p1, rel, p2, x, y = f.name:GetPoint(1)
        if p1 and f.isPlate then d.namePoint = { p1, rel, p2, x, y } end
        d.nameW = f.name:GetWidth()
        f.rareDecor = d
    end
    local c = kind == "rareelite" and DIAMOND_GOLD or DIAMOND_SILVER
    d.left:SetVertexColor(c[1], c[2], c[3], 1)
    d.right:SetVertexColor(c[1], c[2], c[3], 1)
    d.tag.bg:SetColorTexture(c[1], c[2], c[3], 0.95)
    d.tag.text:SetTextColor(0.1, 0.12, 0.15)
    d.tag.text:SetText(kind == "rareelite" and "RARE ELITE" or "RARE")
    d.tag:SetWidth(math.ceil(d.tag.text:GetStringWidth()) + 8)
    -- Plates: the tag goes where the (left-aligned) name started; the name moves right and
    -- gets narrower by the same amount. Target/focus (right-aligned name): tag above it.
    d.tag:ClearAllPoints()
    if d.namePoint then
        local p, shift = d.namePoint, d.tag:GetWidth() + 4
        f.name:ClearAllPoints()
        f.name:SetPoint(p[1], p[2] or f, p[3], p[4] + shift, p[5])
        if d.nameW and d.nameW > shift + 20 then f.name:SetWidth(d.nameW - shift) end
        d.tag:SetPoint("RIGHT", f.name, "LEFT", -4, 0)
    else
        d.tag:SetPoint("BOTTOMRIGHT", f.name, "TOPRIGHT", 0, 2)
        -- target / focus: lift the raid marker above the tag so they don't overlap
        if f.raidMark and f.raidMark.home and not d.movedMark then
            f.raidMark:ClearAllPoints()
            f.raidMark:SetPoint("BOTTOMRIGHT", d.tag, "TOPRIGHT", 0, 2)
            d.movedMark = true
        end
    end
    d.left:Show(); d.right:Show(); d.tag:Show()
    d.shown = true
end

-- "Rare enemy detected" SAO system notice when a rare's nameplate first appears
-- (toggle: /sao rarenotice). Each rare is announced once per 5 minutes.
local noticeSeen, notice = {}, nil
local function RareNotice(u, kind)
    if db.rareNotice == false then return end
    local key = Plain(UnitGUID(u)) or Plain(UnitName(u))
    local now = GetTime()
    if key then
        if noticeSeen[key] and now - noticeSeen[key] < 300 then return end
        noticeSeen[key] = now
    elseif notice and notice.shownAt and now - notice.shownAt < 20 then
        return -- can't tell rares apart: at most one notice per 20 s
    end
    if not notice then
        notice = CreateFrame("Frame", "SAOFrames_RareNotice", UIParent)
        notice:SetSize(280, 58)
        notice:SetPoint("TOP", UIParent, "TOP", 0, -110)
        notice:SetFrameStrata("HIGH")
        notice:EnableMouse(false)
        local bg = notice:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.92, 0.94, 0.97, 0.96)
        notice.top = notice:CreateTexture(nil, "BORDER")
        notice.top:SetPoint("TOPLEFT"); notice.top:SetPoint("TOPRIGHT")
        notice.top:SetHeight(3)
        notice.head = notice:CreateFontString(nil, "OVERLAY")
        -- Light panel, dark text: plain game font, no outline (outlines blur dark letters)
        local function PlainFont(fs, size)
            fs:SetFont(STANDARD_TEXT_FONT, size, "")
            if not fs:GetFont() then SetFont(fs, size) end
        end
        PlainFont(notice.head, 10)
        notice.head:SetShadowOffset(0, 0)
        notice.head:SetTextColor(0.36, 0.4, 0.46)
        notice.head:SetPoint("TOPLEFT", 12, -9)
        notice.head:SetText("SYSTEM  NOTICE")
        notice.title = notice:CreateFontString(nil, "OVERLAY")
        PlainFont(notice.title, 14)
        notice.title:SetShadowOffset(0, 0)
        notice.title:SetTextColor(0.1, 0.12, 0.15)
        notice.title:SetPoint("TOPLEFT", notice.head, "BOTTOMLEFT", 0, -3)
        notice.sub = notice:CreateFontString(nil, "OVERLAY")
        PlainFont(notice.sub, 11)
        notice.sub:SetShadowOffset(0, 0)
        notice.sub:SetTextColor(0.25, 0.28, 0.33)
        notice.sub:SetPoint("TOPLEFT", notice.title, "BOTTOMLEFT", 0, -2)
        notice.sub:SetWidth(256)
        notice.sub:SetJustifyH("LEFT")
        notice.sub:SetWordWrap(false)
        notice:SetScript("OnUpdate", function(self)
            local t = GetTime() - self.shownAt
            if t < 0.25 then
                self:SetAlpha(t / 0.25)
                self:SetPoint("TOP", UIParent, "TOP", 0, -110 + (0.25 - t) * 24)
            elseif t < 7.5 then
                self:SetAlpha(1)
                self:SetPoint("TOP", UIParent, "TOP", 0, -110)
            elseif t < 8 then
                self:SetAlpha((8 - t) / 0.5)
            else
                self:Hide()
            end
        end)
        notice.hint = notice:CreateFontString(nil, "OVERLAY")
        PlainFont(notice.hint, 9)
        notice.hint:SetShadowOffset(0, 0)
        notice.hint:SetTextColor(0.36, 0.4, 0.46)
        notice.hint:SetPoint("TOPRIGHT", -10, -9)
        notice.hint:SetText("CLICK: TARGET + SKULL")
        notice.hint:Hide()

        -- Click to target + skull: a secure button (targeting is protected). It is NOT a
        -- child of the notice (that would lock the notice's slide/fade in combat); it sits
        -- where the notice settles, is only shown out of combat, and hides on
        -- PLAYER_REGEN_DISABLED (which fires just before lockdown), so it can never linger
        -- as an invisible click-catcher.
        -- The secure button is built lazily by Arm(), which only runs out of combat:
        -- creating / sizing a protected frame during lockdown is blocked.
        local btn
        local function EnsureButton()
            if btn then return btn end
            btn = CreateFrame("Button", "SAOFrames_RareNoticeButton", UIParent, "SecureActionButtonTemplate")
            btn:SetSize(280, 58)
            btn:SetPoint("TOP", UIParent, "TOP", 0, -110)
            btn:SetFrameStrata("HIGH")
            btn:RegisterForClicks("AnyUp", "AnyDown")
            btn:Hide()
            btn:SetScript("PostClick", function(self, _, down)
                -- The skull is set by the secure macro itself (/tm): SetRaidTarget from addon
                -- code is blocked in this client. Registered for down AND up, but the secure
                -- action runs on only one of them (ActionButtonUseKeyDown); on that pass, switch
                -- the macro to target-only so a second click doesn't toggle the skull off.
                local useDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
                if (down and true or false) ~= (useDown and true or false) then return end
                if self.skulled or not self.rareName or InCombatLockdown() then return end
                self.skulled = true
                self:SetAttribute("macrotext1", "/targetexact " .. self.rareName)
            end)
            notice.btn = btn
            return btn
        end
        notice:HookScript("OnHide", function()
            notice.hint:Hide()
            if btn and not InCombatLockdown() then btn:Hide() end
        end)
        function notice.Arm()
            if InCombatLockdown() or not notice:IsShown() then return end
            -- Only by plain name: a nameplate token can point at another mob moments later.
            local name = notice.rareName
            if not name then return end
            local b = EnsureButton()
            b:SetAttribute("type1", "macro")
            if b.rareName ~= name then b.skulled = nil end -- a new rare: skull it again
            b.rareName = name
            if b.skulled then
                b:SetAttribute("macrotext1", "/targetexact " .. name)
            else
                -- clear first so a miss (out of range) can't skull whatever was targeted before
                b:SetAttribute("macrotext1", "/cleartarget\n/targetexact " .. name .. "\n/tm [@target,exists,nodead] 8")
            end
            b:Show()
            notice.hint:Show()
        end
        local ev = CreateFrame("Frame")
        ev:RegisterEvent("PLAYER_REGEN_DISABLED")
        ev:RegisterEvent("PLAYER_REGEN_ENABLED")
        ev:SetScript("OnEvent", function(_, event)
            if event == "PLAYER_REGEN_DISABLED" then
                if btn then btn:Hide() end -- still allowed: lockdown starts right after
                notice.hint:Hide()
            else
                notice.Arm() -- still on screen after combat: clickable again
            end
        end)
        notice:Hide()
    end
    local c = kind == "rareelite" and DIAMOND_GOLD or DIAMOND_SILVER
    notice.top:SetColorTexture(c[1], c[2], c[3], 1)
    notice.title:SetText(kind == "rareelite" and "Rare elite enemy detected" or "Rare enemy detected")
    local lv = UnitLevel(u)
    if not IsSecret(lv) and (not lv or lv <= 0) then lv = "??" end
    if not pcall(notice.sub.SetFormattedText, notice.sub, "%s  -  Lv %s", UnitName(u), lv) then
        notice.sub:SetText("")
    end
    notice.shownAt = now
    notice.rareUnit = u
    notice.rareName = Plain(UnitName(u))
    notice:SetAlpha(0)
    notice:Show()
    notice.Arm()
    if db.rareSound ~= false and PlaySound then
        pcall(PlaySound, SOUNDKIT and SOUNDKIT.MAP_PING or 3175, "SFX")
    end
end
UpdateClassification = function(f, u)
    if not f.eliteEdge then return end
    local style, rare, unknown
    local isPlayer = UnitIsPlayer(u) -- may be secret: then treat it as a player (never a rare)
    isPlayer = IsSecret(isPlayer) or isPlayer == true
    if (f.kind == "enemy" or f.kind == "tot") and not f.preview
        and not isPlayer and CanAttack(u) then -- enemies only (not friendly elite guards)
        local ok, cls = pcall(UnitClassification, u)
        unknown = not ok or IsSecret(cls) -- hidden right now: keep the rare decor as it is
        cls = ok and Plain(cls) or nil
        style = db.eliteBorders and cls and STYLES[cls] or nil
        if cls == "rare" or cls == "rareelite" then rare = cls end
        -- Bosses report "elite" with level -1 (skull) on many clients.
        if cls == "elite" and db.eliteBorders then
            local lv = Plain(UnitLevel(u))
            if lv and lv < 0 then style = STYLES.worldboss end
        end
    end
    if style then
        local e, b = style.edge, style.border
        f.eliteEdge:SetVertexColor(e[1], e[2], e[3], 1)
        f.eliteEdge:Show()
        f.barBorder:SetVertexColor(b[1], b[2], b[3], 1)
        if f.badgeBorder then f.badgeBorder:SetVertexColor(b[1], b[2], b[3], 1) end
    elseif f.eliteEdge:IsShown() or f.eliteStyled then
        f.eliteEdge:Hide()
        f.barBorder:SetVertexColor(0.88, 0.92, 0.96, 0.95)
    end
    f.eliteStyled = style ~= nil
    -- Only enemies get decor, but every kind can clear it (a plate that showed a rare can
    -- be handed to a neutral or friendly unit).
    if f.kind ~= "enemy" then rare = nil end
    if f.name and f.bar and (not unknown or f.kind ~= "enemy") then
        local okD, errD = pcall(RareDecor, f, rare)
        if not okD then LogError("rare decor: " .. tostring(errD)) end
        if rare and f.isPlate and not Plain(UnitIsDeadOrGhost(u)) and f.rareAnnounced ~= u then
            f.rareAnnounced = u
            local okN, errN = pcall(RareNotice, u, rare)
            if not okN then LogError("rare notice: " .. tostring(errN)) end
        elseif not rare then
            f.rareAnnounced = nil
        end
    end
end
end -- classification

local function UpdateFrame(f)
    local u = f.preview and "player" or f.unit
    if not u then return end
    local ex = UnitExists(u) -- may be secret on plate tokens
    if not IsSecret(ex) and not ex then return end

    SetUnitName(f.name, u, not f.compact)
    PlaceLeftSpike(f)

    if f.lv then
        local lv = UnitLevel(u)
        if not IsSecret(lv) and (not lv or lv <= 0) then lv = SkullLevel() end
        if not pcall(f.lv.SetFormattedText, f.lv, "LV: %s", lv) then f.lv:SetText("") end
        if f.kind == "enemy" or f.kind == "tot" then f.lv:SetTextColor(LevelColor(u))
        else f.lv:SetTextColor(1, 1, 1) end
    end

    UpdateHealth(f)
    UpdateBadge(f, u)
    UpdateClassification(f, u)
    UpdateRaidMark(f, u)
    Extras.UpdateGuild(f, u)
    if f.factionOK then ns.UpdateFaction(f, u) end
    UpdateRole(f, u)
    ns.UpdateLeader(f)
    UpdatePower(f)
    UpdateAuras(f)
end

local POWER_EVENTS = { UNIT_POWER_FREQUENT = true, UNIT_POWER_UPDATE = true, UNIT_MAXPOWER = true, UNIT_DISPLAYPOWER = true }
-- (ns.SafeOnEvent, defined after OnEvent, is what the frames register: errors are logged
-- instead of repeating on every event.)

local function OnEvent(f, event)
    if event == "PLAYER_FOCUS_CHANGED" or event == "PLAYER_TARGET_CHANGED"
        or event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
        f.forceAuraUnit = true
    end
    if event == "PLAYER_FOCUS_CHANGED" then
        f.cacheKeep = nil
        iconCache.focus = nil
        listCache["focus|HARMFUL"], listCache["focus|HARMFUL|PLAYER"], listCache["focus|HELPFUL"] = nil, nil, nil
    end
    if (event == "PLAYER_TARGET_CHANGED" and f.unit == "target") or (event == "PLAYER_FOCUS_CHANGED" and f.unit == "focus") then
        if f.rareDecor then pcall(RareDecor, f, nil) end -- new unit: drawn fresh below
    end
    if event == "PLAYER_TARGET_CHANGED" and f.unit == "target" then
        f.cacheKeep = nil
        iconCache.target = nil
        listCache["target|HARMFUL"], listCache["target|HARMFUL|PLAYER"], listCache["target|HELPFUL"] = nil, nil, nil
    end
    if event == "UNIT_AURA" then
        UpdateAuras(f)
    elseif event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" or event == "UNIT_HEAL_PREDICTION"
        or event == "UNIT_ABSORB_AMOUNT_CHANGED" or event == "UNIT_HEAL_ABSORB_AMOUNT_CHANGED" then
        UpdateHealth(f)
    elseif POWER_EVENTS[event] then
        UpdatePower(f)
    else
        UpdateFrame(f)
    end
end

function ns.SafeOnEvent(f, event, ...)
    local ok, err = pcall(OnEvent, f, event, ...)
    if not ok then LogError("frame " .. tostring(event) .. ": " .. tostring(err)) end
end

-- Threat glow, Threat Plates style.
--  Enemy frames (target frame + nameplates): see the threat block below.
--  Player/party/raid frames: that person's aggro (yellow/orange/red).
local THREAT_DPS  = { [1] = { 1, 0.85, 0.1 }, [2] = { 1, 0.5, 0 }, [3] = { 1, 0.1, 0.1 } }

local function MakeThreatCurve(map)
    local ok, c = pcall(function()
        if not (C_CurveUtil and C_CurveUtil.CreateColorCurve) then return end
        local curve = C_CurveUtil.CreateColorCurve()
        if Enum.LuaCurveType and curve.SetType then curve:SetType(Enum.LuaCurveType.Step) end
        for i = 0, 3 do
            local col = map[i]
            curve:AddPoint(i, col and CreateColor(col[1], col[2], col[3], 1) or CreateColor(0, 0, 0, 0))
        end
        return curve
    end)
    return ok and c or nil
end
local threatCurveDps = MakeThreatCurve(THREAT_DPS)

-- Am I tanking? Stance/form first (Defensive Stance, Bear Form, Righteous Fury),
-- then spec role, then group role. Buff checks are cached out of combat because
-- spell-ID aura lookups are blocked while auras are secret.
local TANK_FORMS = { WARRIOR = { [18] = true }, DRUID = { [5] = true, [8] = true } }
local TANK_BUFFS = { PALADIN = { 25780 } } -- Righteous Fury
local tankBuffCache = false
local detectedRole, roleSource = "DPS", "default"

local function RefreshTankBuffCache()
    if InCombatLockdown() then return end
    local _, class = UnitClass("player")
    local ids = TANK_BUFFS[class]
    tankBuffCache = false
    if not ids or not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return end
    for _, id in ipairs(ids) do
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
        if ok and aura then tankBuffCache = true end
    end
end

local function DetectRole()
    local _, class = UnitClass("player")
    local form = Plain(GetShapeshiftFormID and GetShapeshiftFormID())
    if form and TANK_FORMS[class] and TANK_FORMS[class][form] then return "TANK", "stance/form" end
    if TANK_FORMS[class] and form then return "DPS", "stance/form" end -- e.g. Battle/Berserker, Cat
    if tankBuffCache then return "TANK", "Righteous Fury" end
    if GetSpecialization and GetSpecializationRole then
        local ok, role = pcall(function() return GetSpecializationRole(GetSpecialization()) end)
        role = ok and Plain(role)
        if role == "TANK" or role == "HEALER" or role == "DAMAGER" then
            return role == "DAMAGER" and "DPS" or role, "spec"
        end
    end
    local role = Plain(UnitGroupRolesAssigned("player"))
    if role == "TANK" or role == "HEALER" then return role, "group role" end
    return "DPS", "default"
end

local roleCheckedAt = 0
local function IsTank()
    if db.threatRole ~= "auto" then return db.threatRole == "TANK" end
    local now = GetTime()
    if now - roleCheckedAt > 0.2 then
        detectedRole, roleSource = DetectRole()
        roleCheckedAt = now
    end
    return detectedRole == "TANK"
end

-- Enemy threat (target frame + nameplates). One question first: is the mob on you?
--  DPS/healer: on you = red + aggro arrows (pulsing in a group). Not on you = graded by
--    how close you are to pulling: green < 50%, yellow 50-79%, orange 80%+ or about to pull.
--  Tank: on you = green (yellow + pulse when slipping), about to get it back = orange,
--    lost = red. Threat % text: 100% = on you; a tank in a group sees the lead ("x1.8").
local ShowSpikes, UpdateThreat -- defined in the threat block below
local PaintAggroBool
do
local PLATE_ALIASES = { "target", "focus", "mouseover", "boss1", "boss2", "boss3", "boss4", "boss5" }
local T_GREEN, T_YELLOW, T_ORANGE, T_RED = { 0.2, 0.9, 0.3 }, { 1, 0.85, 0.1 }, { 1, 0.5, 0 }, { 1, 0.1, 0.1 }
-- Neutral "in combat with you" color, used only when the game hides every threat answer.
local DPS_STATUS = { neutral = { 0.78, 0.86, 1 } }

local function DpsColor(pct)
    return pct >= 100 and T_RED or pct >= 80 and T_ORANGE or pct >= 50 and T_YELLOW or T_GREEN
end

local function MakeStepCurve(points)
    local ok, c = pcall(function()
        if not (C_CurveUtil and C_CurveUtil.CreateColorCurve) then return end
        local curve = C_CurveUtil.CreateColorCurve()
        if Enum.LuaCurveType and curve.SetType then curve:SetType(Enum.LuaCurveType.Step) end
        for _, pt in ipairs(points) do curve:AddPoint(pt[1], CreateColor(pt[2][1], pt[2][2], pt[2][3], 1)) end
        return curve
    end)
    return ok and c or nil
end

-- Color every texture from a value: plain values use plainColor, secret ones go
-- through the client-side curve.
local function PaintSecret(texs, value, curve)
    local r, g, b = curve:Evaluate(value):GetRGB()
    for _, t in ipairs(texs) do t:SetVertexColor(r, g, b, 1) end
end
local function PaintSecretOne(tex, value, curve)
    tex:SetVertexColor(curve:Evaluate(value):GetRGBA())
end

local function PaintThreat(texs, value, plainColor, curve)
    if IsSecret(value) then
        if curve ~= nil and pcall(PaintSecret, texs, value, curve) then return true end
        -- Can't grade a secret value (addon code may not run curves on secrets): a neutral
        -- pale-blue "in combat with you" color instead.
        local n = DPS_STATUS.neutral
        for _, t in ipairs(texs) do t:SetVertexColor(n[1], n[2], n[3], 1) end
        return true, "threat hidden by the game, neutral color"
    end
    if not plainColor then return false end
    for _, t in ipairs(texs) do t:SetVertexColor(plainColor[1], plainColor[2], plainColor[3], 1) end
    return true
end

-- Generic aggro glow for your own / party / raid frames (that person has aggro).
local function SetThreatTexture(tex, status, map, curve)
    if IsSecret(status) then
        return curve ~= nil and (pcall(PaintSecretOne, tex, status, curve)) or false
    end
    local col = status ~= nil and map[status]
    if col then tex:SetVertexColor(col[1], col[2], col[3], 1) return true end
    return false
end

-- Color textures from a possibly hidden (secret) yes/no: the game allows
-- SetVertexColorFromBoolean on secrets. b = "am I tanking it?", or else
-- "is it targeting me?". Returns ok, reason.
local boolColors = {}
local function BoolColor(c)
    local col = boolColors[c]
    if not col and CreateColor then col = CreateColor(c[1], c[2], c[3], 1); boolColors[c] = col end
    return col
end
PaintAggroBool = function(texs, b, u, cYes, cNo)
    if IsSecret(b) or type(b) ~= "boolean" then
        if not IsSecret(b) then -- no tanking answer at all: is the mob targeting me?
            local ok, r = pcall(UnitIsUnit, u .. "target", "player")
            if not ok then return false end
            b = r
        end
    end
    if not IsSecret(b) then
        if type(b) ~= "boolean" then return false end
        local c = b and cYes or cNo
        for _, t in ipairs(texs) do t:SetVertexColor(c[1], c[2], c[3], 1) end
        return true, "aggro yes/no"
    end
    local yes, no = BoolColor(cYes), BoolColor(cNo)
    if not yes then return false end
    for _, t in ipairs(texs) do
        if not (t.SetVertexColorFromBoolean and pcall(t.SetVertexColorFromBoolean, t, b, yes, no)) then
            return false
        end
    end
    return true, "hidden aggro yes/no"
end

-- Threat % text has one meaning: how close you are to pulling, as your scaled threat
-- (100% = it's on you). A tank in a group sees the lead over #2 instead, "x1.8".
local THREAT_CAP = 300 -- lead tops out at "x3+"
local function SetThreatText(f, u, onYou, scaled, color, tank, grouped)
    local t = f.threatText
    if not t then return end
    local pre = f.isPlate and "" or "THREAT "
    local ok = false
    if onYou == true then
        if tank and grouped and UnitThreatPercentageOfLead then
            local okL, v = pcall(UnitThreatPercentageOfLead, "player", u)
            if okL then v = Plain(v) else v = nil end
            if type(v) == "number" and v >= 100 then
                local lpre = f.isPlate and "x" or "LEAD x"
                if v >= THREAT_CAP then t:SetText(lpre .. (THREAT_CAP / 100) .. "+")
                else t:SetFormattedText(lpre .. "%.1f", v / 100) end
                ok = true
            end
        end
        if not ok then t:SetText(pre .. "100%"); ok = true end
    elseif not IsSecret(scaled) and type(scaled) == "number" then
        t:SetFormattedText(pre .. "%d%%", math.floor(math.min(scaled, 99)))
        ok = true
    elseif IsSecret(scaled) then
        ok = pcall(t.SetFormattedText, t, pre .. "%.0f%%", scaled)
    end
    if not ok then t:Hide() return end
    if color then t:SetTextColor(color[1], color[2], color[3]) else t:SetTextColor(1, 1, 1) end
    t:Show()
end

-- Aggro arrows = "it's on you". hasBool: b is a hidden yes/no; the game shows or hides
-- the arrows from it (no pulse then, since the pulse animates alpha).
ShowSpikes = function(f, on, pulse, hasBool, b)
    if not f.spikes then return end
    for _, sp in ipairs(f.spikes) do
        if on then
            sp:Show()
            if hasBool then
                if sp.anim:IsPlaying() then sp.anim:Stop() end
                if not (sp.SetAlphaFromBoolean and pcall(sp.SetAlphaFromBoolean, sp, b, 1, 0)) then sp:Hide() end
            else
                sp:SetAlpha(1)
                if pulse and not sp.anim:IsPlaying() then sp.anim:Play()
                elseif not pulse and sp.anim:IsPlaying() then sp.anim:Stop() end
            end
        elseif sp:IsShown() then
            sp.anim:Stop(); sp:Hide()
        end
    end
end

UpdateThreat = function(f)
    local g = f.threatGlow
    if not g then return end
    local u = f.unit
    -- UnitExists can be hidden on plate tokens: never truth-test it directly.
    local ex = u and UnitExists(u)
    local live = db.threat and not f.preview and u and f:IsVisible() and (IsSecret(ex) or ex)

    if f.kind ~= "enemy" then
        -- Own / party / raid frames: that person's highest aggro state.
        if not live then g:Hide() return end
        local st = UnitThreatSituation(u)
        -- Solo, status 1 on your own frame = a mob with no target (stunned / CC'd at the
        -- pull) whose list you top: that's aggro, not "close to pulling".
        if not IsSecret(st) and st == 1 and not IsInGroup() and not Plain(UnitExists("pet"))
            and Plain(UnitIsUnit(u, "player")) then
            st = 3
        end
        g:SetShown(SetThreatTexture(g, st, THREAT_DPS, threatCurveDps))
        return
    end

    if not live or not CanAttack(u) then
        f.threatWhy = not live and "not live" or "not attackable"
        g:Hide(); ShowSpikes(f, false); f.threatColored = false
        if f.threatText then f.threatText:Hide() end
        return
    end
    local tanking, status, scaled = UnitDetailedThreatSituation("player", u)
    if IsSecret(status) or status == nil then
        local okS, st = pcall(UnitThreatSituation, "player", u)
        if okS then
            if not IsSecret(st) and st ~= nil then status = st
            elseif not IsSecret(status) and status == nil and IsSecret(st) then status = st end
        end
    end
    -- Plate tokens can be restricted: if this plate is also target / focus / mouseover /
    -- a boss, ask through that token instead.
    f.threatAlias = nil
    if f.isPlate and C_NamePlate and (IsSecret(status) or status == nil or IsSecret(scaled) or IsSecret(tanking)) then
        local plate = f:GetParent()
        for _, alias in ipairs(PLATE_ALIASES) do
            local ok, ap = pcall(C_NamePlate.GetNamePlateForUnit, alias, false)
            if ok and ap == plate then
                local aTank, aStatus, aScaled = UnitDetailedThreatSituation("player", alias)
                if not IsSecret(aStatus) and aStatus == nil then aStatus = UnitThreatSituation("player", alias) end
                if not IsSecret(aStatus) and aStatus ~= nil then
                    tanking, status, scaled = aTank, aStatus, aScaled
                    u = alias
                    f.threatAlias = alias
                end
                break
            end
        end
    end
    if not IsSecret(status) and status == nil then
        f.threatWhy = "no threat data (not in combat with you, or blocked)"
        g:Hide(); ShowSpikes(f, false); f.threatColored = false
        if f.threatText then f.threatText:Hide() end
        return
    end

    -- Is it on you? true / false from readable values, nil when the game hides it.
    local tank, grouped = IsTank(), IsInGroup()
    local pT, pS, pScaled = Plain(tanking), Plain(status), Plain(scaled)
    if type(pScaled) ~= "number" then pScaled = nil end
    local okM, tgtMe = pcall(UnitIsUnit, u .. "target", "player")
    if not okM then tgtMe = nil end
    local pMe = Plain(tgtMe)
    local okE, tgtEx = pcall(UnitExists, u .. "target")
    local tgtKnown -- true / false when readable, else nil
    if okE then tgtKnown = Plain(tgtEx) end
    local onYou, soloHidden
    local hasPet = Plain(UnitExists("pet")) == true
    if not grouped and not hasPet then
        -- Solo, no pet: you're the only one on its threat list, so it's on you - even
        -- while it's stunned at the pull (charge, cheap shot...) and the game reports "not
        -- tanking" or hides the values. Only plain proof it's attacking someone else
        -- (a guard, another player) says otherwise.
        if pMe == nil and tgtKnown == true and IsSecret(tgtMe) then
            onYou, soloHidden = nil, true -- it has a target; whether it's you is hidden
        else
            onYou = not (pMe == false and tgtKnown == true)
        end
    elseif pT == true or (pS and pS >= 2) or (pScaled and pScaled >= 100)
        or (pMe == true and (pS == nil or not grouped)) then
        -- (solo, "it targets you" also catches social pulls, which report status 0; in a
        -- group a mob briefly targets whoever it casts at, so the status decides there)
        onYou = true
    elseif pS ~= nil then
        onYou = false
    elseif pT == false and pMe == false and tgtKnown == true then
        onYou = false -- status hidden, but it's plainly attacking someone else
    end

    local texs = f.threatTexs or {}
    f.threatTexs = texs
    wipe(texs)
    texs[1] = g
    local tapped = Plain(UnitIsTapDenied(u)) == true
    local selRed = IsTargetEnemy(f, f.unit)
    local tint = db.threatBars and not tapped and not selRed
    if tint then texs[#texs + 1] = f.bar:GetStatusBarTexture() end
    if f.spikes then for _, sp in ipairs(f.spikes) do texs[#texs + 1] = sp end end

    local col, arrows, pulse, why, hasBool, b, ok
    if onYou == true then
        arrows = true
        if tank then
            col = pS == 2 and T_YELLOW or T_GREEN
            pulse = pS == 2
            why = pS == 2 and "on you, slipping" or "on you"
        else
            col, pulse, why = T_RED, grouped, "on you"
        end
    elseif onYou == false then
        if pS == 1 then
            col, why = T_ORANGE, tank and "coming back to you" or "pulling"
        elseif tank then
            col, why = T_RED, "lost"
        else
            -- not on you: graded by how close you are to pulling (green / yellow / orange)
            col, why = pScaled and DpsColor(pScaled) or T_GREEN, "safe"
        end
    elseif soloHidden then
        b, hasBool = tgtMe, true -- (tanking can read "no" while it's stunned at the pull)
    elseif IsSecret(tanking) then
        b, hasBool = tanking, true
    elseif IsSecret(tgtMe) then
        b, hasBool = tgtMe, true
    end

    if col then
        ok = PaintThreat(texs, nil, col)
    elseif hasBool then
        ok = (PaintAggroBool(texs, b, u, tank and T_GREEN or T_RED, tank and T_RED or T_GREEN))
        why = "hidden on-you yes/no"
    end
    if not ok then
        -- Nothing readable: a neutral glow that only says "in combat with you".
        wipe(texs); texs[1] = g
        PaintThreat(texs, nil, DPS_STATUS.neutral)
        col, hasBool, arrows, tint = nil, false, false, false
        why = "threat hidden by the game"
    end
    g:Show()
    if hasBool then ShowSpikes(f, true, false, true, b) else ShowSpikes(f, arrows == true, pulse) end
    f.threatColored = tint and true or false
    f.threatWhy = "shown (" .. why .. ")" .. (f.threatAlias and (" via " .. f.threatAlias) or "")
        .. (IsSecret(status) and ", status secret" or "")
    -- (when the color is only a "not pulling" fallback because the % is hidden, keep the
    -- % text white rather than claim it's green)
    local textCol = col
    if onYou == false and not tank and pS ~= 1 and pScaled == nil then textCol = nil end
    SetThreatText(f, u, onYou, scaled, textCol, tank, grouped)
end

end -- threat block

-- Fade party/raid members who are out of range (gently, so they stay readable).
local RANGE_FADE = 0.75
local function UpdateRange(f)
    if f.preview or not f.unit or not f:IsVisible() then return end
    local u = f.unit
    if Plain(UnitIsUnit(u, "player")) then f:SetAlpha(1) return end
    local inRange, checked = UnitInRange(u)
    if IsSecret(inRange) then
        if f.SetAlphaFromBoolean then pcall(f.SetAlphaFromBoolean, f, inRange, 1, RANGE_FADE) end
    elseif IsSecret(checked) or checked == false then
        f:SetAlpha(1)
    else
        f:SetAlpha(inRange and 1 or RANGE_FADE)
    end
end

local function UpdateAll()
    for _, f in pairs(frames) do
        if f:IsShown() then UpdateFrame(f) end
    end
    for _, b in ipairs(raidButtons) do
        if b:IsShown() then UpdateFrame(b) end
    end
end

local UNIT_EVENTS = {
    "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_NAME_UPDATE", "UNIT_LEVEL",
    "UNIT_CONNECTION", "UNIT_FACTION", "UNIT_FLAGS", "UNIT_AURA",
    "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
    "UNIT_HEAL_PREDICTION", "UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_HEAL_ABSORB_AMOUNT_CHANGED",
}

local function RegisterUnitEvents(f)
    f:UnregisterAllEvents()
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterEvent("GROUP_ROSTER_UPDATE")
    f:RegisterEvent("PLAYER_ROLES_ASSIGNED")
    if not f.unit then return end
    if f.unit ~= "targettarget" then
        for _, e in ipairs(UNIT_EVENTS) do pcall(f.RegisterUnitEvent, f, e, f.unit) end -- unknown names are skipped
    end
    if f.unit == "player" then
        f:RegisterEvent("PLAYER_REGEN_DISABLED")
        f:RegisterEvent("PLAYER_REGEN_ENABLED")
    elseif f.unit == "target" then
        f:RegisterEvent("PLAYER_TARGET_CHANGED")
    elseif f.unit == "focus" then
        f:RegisterEvent("PLAYER_FOCUS_CHANGED")
    elseif f.unit == "targettarget" then
        f:RegisterEvent("PLAYER_TARGET_CHANGED")
        f:RegisterUnitEvent("UNIT_TARGET", "target")
    end
end

---------------------------------------------------------------------------
-- Frame construction
---------------------------------------------------------------------------

-- Click-casting addons (Clique and others) find unit frames through the shared global
-- ClickCastFrames table: frames listed there get the user's click bindings. Adding a frame
-- after Clique loaded is fine (Clique watches the table; it defers combat changes itself).
function ns.RegisterClickCast(btn)
    if not btn then return end
    ClickCastFrames = ClickCastFrames or {}
    local ok, err = pcall(function() ClickCastFrames[btn] = true end)
    if not ok then LogError("click-cast register: " .. tostring(err)) end
end

-- Player / target / party: full-size SAO frame.
local function CreateUnitFrame(cfg, parent)
    local f = CreateFrame("Button", "SAOFrames_" .. cfg.key, parent, "SecureUnitButtonTemplate")
    f.cfg, f.unit = cfg, cfg.unit
    f.kind = cfg.party and "group" or cfg.unit == "player" and "player" or "enemy" -- (party-column "player" = group)
    f:SetSize(PANEL_W, PANEL_H)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:RegisterForClicks("AnyUp")
    f:RegisterForDrag("LeftButton")
    f:SetAttribute("unit", cfg.unit)
    f:SetAttribute("*type1", "target")
    f:SetAttribute("*type2", "togglemenu")
    ns.RegisterClickCast(f) -- Clique etc.

    AddPanel(f)

    -- Name, vertically centered on the bar's thick section (texture rows 6-46 of 64).
    f.name = f:CreateFontString(nil, "OVERLAY")
    SetFont(f.name, 13, true)
    f.name:SetWidth(BAR_X - 12)
    f.name:SetJustifyH("RIGHT")
    f.name:SetWordWrap(true)
    f.name:SetMaxLines(2)

    AddBar(f, BAR_X, BAR_Y, BAR_W, BAR_H, "Bar", 24)
    if cfg.party or cfg.unit == "player" then
        AddReadyCheck(f, 22, "LEFT", f.badge, "RIGHT", 6, 0) -- just right of the class chip
    end

    -- Party role icon sits between the name and the bar.
    if cfg.party then
        f.roleIcon = f:CreateTexture(nil, "OVERLAY")
        f.roleIcon:SetSize(16, 16)
        f.roleIcon:SetPoint("RIGHT", f.bar, "TOPLEFT", -3, -15)
        f.roleIcon:Hide()
        f.name:SetPoint("RIGHT", f.roleIcon, "LEFT", -4, 0)
        f.name:SetWidth(BAR_X - 35)
    else
        f.name:SetPoint("RIGHT", f.bar, "TOPLEFT", -6, -15)
    end

    AddPowerBar(f, 3, -28, 180, 7, true) -- just under the bar's thick part (36 * 46/64 = 26)

    -- "96 / 100   96%   LV: 27" under the bar's right side.
    AddRaidMark(f, 22, "BOTTOMRIGHT", f.bar, "TOPLEFT", -6, 4) -- raid marker above the name (the cast bar sits above the bar)
    -- leader crown just left of the name's text (the name ends left of the role icon on party)
    ns.AddLeaderIcon(f, 14, cfg.party and (BAR_X - 23) or (BAR_X - 6))

    f.lv = f:CreateFontString(nil, "OVERLAY")
    SetFont(f.lv, 12)
    f.lv:SetPoint("TOPRIGHT", f.bar, "TOPRIGHT", -12, -39)

    -- HP % inside the bar (thick part, right side); "cur / max" stays under the bar.
    f.pct = f.barText:CreateFontString(nil, "OVERLAY", nil, 7)
    SetFont(f.pct, 13, true)
    -- centred on the fill (texture rows 12-40 of 64): same room above and below the text
    f.pct:SetPoint("LEFT", f.bar, "TOPLEFT", 10, -(BAR_H * 26 / 64))
    f.pct:SetJustifyH("LEFT")

    -- "cur / max" inside the bar too, right after the %.
    f.hp = f.barText:CreateFontString(nil, "OVERLAY", nil, 7)
    SetFont(f.hp, 11)
    f.hp:SetPoint("LEFT", f.pct, "RIGHT", 8, 0)
    f.hp:SetJustifyH("LEFT")

    local enemyStyle = cfg.unit == "target" or cfg.unit == "focus"
    AddDebuffs(f, cfg.party and DEBUFFS.party or enemyStyle and DEBUFFS.target or DEBUFFS.big, true)
    if enemyStyle then
        -- "THREAT 87%" just above the bar's right end, colored like the arrows.
        f.threatText = f:CreateFontString(nil, "OVERLAY")
        SetFont(f.threatText, 11, true)
        f.threatText:SetPoint("BOTTOMRIGHT", f.bar, "TOPRIGHT", -24, 1)
        f.threatText:SetJustifyH("RIGHT")
        f.threatText:Hide()
        -- Aggro spikes either side of the frame, pulsing outward.
        AddSpikes(f, 44, 28, { "RIGHT", f.bar, "TOPLEFT", -(BAR_X - 12) - 10, -15 }, { "LEFT", f.badge, "RIGHT", 4, 0 }, 5)
        f.spikeHugsName = true
        f.factionOK = true -- faction crest / race on the LV line (ns.UpdateFaction)
    end
    if not cfg.party then
        f.buffs = AddAuraRow(f, enemyStyle and BUFFS_TARGET or BUFFS, true, true)
        f.auraOrder = cfg.unit == "player" and { "buffs", "debuffs" } or { "debuffs", "buffs" }
    end
    -- Rows use the game's aura containers when available (fixed row slots).
    if cfg.party then
        AttachAuraContainers(f, {
            { kind = "debuffs", size = 28, max = 6, timer = true, point = { "TOPLEFT", f, "TOPRIGHT", 4, -4 } },
        })
    elseif enemyStyle then
        -- Aura rows hang off an invisible anchor just under the bar's "LV" line, so they
        -- can all drop below the target-of-target frame while it's shown.
        local anchor = CreateFrame("Frame", nil, f)
        anchor:SetSize(1, 1)
        anchor:SetPoint("TOPLEFT", f.bar, "BOTTOMLEFT", 0, -AURA_GAP)
        f.auraAnchor = anchor
        AttachAuraContainers(f, {
            { kind = "debuffs", size = 24, max = 7, timer = true, point = { "TOPLEFT", anchor, "TOPLEFT", 0, 0 } },
            -- moves up into the debuff row's place while the target has no debuffs
            { kind = "buffs",   size = 22, max = 7, timer = true, point = { "TOPLEFT", anchor, "TOPLEFT", 0, -40 },
              emptyAbove = { "TOPLEFT", anchor, "TOPLEFT", 0, 0 } },
        })
    else
        AttachAuraContainers(f, {
            { kind = "buffs",   size = 22, max = 12, timer = true, point = { "TOPLEFT", f.bar, "BOTTOMLEFT", 0, -AURA_GAP } },
            { kind = "debuffs", size = 24, max = 8,  timer = true, point = { "TOPLEFT", f.bar, "BOTTOMLEFT", 0, -AURA_GAP - 38 },
              emptyAbove = { "TOPLEFT", f.bar, "BOTTOMLEFT", 0, -AURA_GAP } },
        })
    end

    -- Drag handle shown while unlocked (sits above everything so it always catches the drag).
    local m = CreateFrame("Frame", nil, f)
    m:SetAllPoints()
    m:SetFrameLevel(f:GetFrameLevel() + 30)
    local mt = m:CreateTexture(nil, "OVERLAY")
    mt:SetAllPoints()
    mt:SetColorTexture(0.3, 0.7, 1, 0.3)
    local ml = m:CreateFontString(nil, "OVERLAY")
    SetFont(ml, 14)
    ml:SetPoint("CENTER")
    ml:SetText((cfg.party and "Party" or cfg.key == "player" and "Player" or cfg.key == "focus" and "Focus" or "Target") .. " - drag to move")
    m:EnableMouse(true)
    m:RegisterForDrag("LeftButton")
    m:Hide()
    f.mover = m

    AddTooltip(f)
    RegisterUnitEvents(f)
    f:SetScript("OnEvent", ns.SafeOnEvent)
    f:HookScript("OnShow", UpdateFrame)

    frames[cfg.key] = f
    if cfg.party and ns.ApplyPartyHitRects then ns.ApplyPartyHitRects() end
    return f
end

---------------------------------------------------------------------------
-- Nameplates: SAO-style plate drawn on top of each Blizzard nameplate (whose own
-- art is faded out). Clicks still go to the Blizzard plate, so targeting works as usual.
---------------------------------------------------------------------------

local PLATE_BAR_W, PLATE_BAR_H = 160, 18
local PLATE_DEBUFFS = { max = 5, size = 18, timerInside = true }
local plateByUnit = {}
-- Bookkeeping about Blizzard's plate frames lives here, never as fields on their frames.
local alphaHooked = setmetatable({}, { __mode = "k" })
local settingAlpha = setmetatable({}, { __mode = "k" })
ns.plateOf = setmetatable({}, { __mode = "k" }) -- Blizzard plate frame -> our SAO plate (never a field on their frame)
local PLATE_FILTERS = { "HARMFUL", "HARMFUL|PLAYER", "HELPFUL" }

-- Cast bar: thin slanted bar (power-bar art) with spell icon and name.
-- Gold = interruptible, grey = can't be interrupted, red flash = interrupted.
local AddCastBar, CAST_EVENTS, OnCastEvent, CheckCasting -- defined in the cast bar block below
do
local CAST_OK, CAST_LOCKED, CAST_FAIL = { 1, 0.75, 0.1 }, { 0.6, 0.6, 0.6 }, { 0.9, 0.15, 0.15 }

AddCastBar = function(f, x, y, w, h)
    local cb = CreateFrame("StatusBar", nil, f)
    cb:SetPoint("TOPLEFT", f.bar, "TOPLEFT", x, y)
    cb:SetSize(w, h)
    cb:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")

    local bg = cb:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(MEDIA .. "Power")
    bg:SetVertexColor(0, 0, 0, 0.7)

    local mask = cb:CreateMaskTexture()
    mask:SetAllPoints()
    mask:SetTexture(MEDIA .. "PowerMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    cb:GetStatusBarTexture():AddMaskTexture(mask)

    local border = cb:CreateTexture(nil, "OVERLAY")
    border:SetAllPoints()
    border:SetTexture(MEDIA .. "PowerBorder")
    border:SetVertexColor(0.88, 0.92, 0.96, 0.85)
    cb.border = border

    -- Full-width red overlay for the "Interrupted" flash (independent of the bar value).
    cb.flash = cb:CreateTexture(nil, "ARTWORK", nil, 3)
    cb.flash:SetAllPoints()
    cb.flash:SetTexture(MEDIA .. "PowerMask")
    cb.flash:SetVertexColor(unpack(CAST_FAIL))
    cb.flash:Hide()

    cb.icon = cb:CreateTexture(nil, "ARTWORK")
    cb.icon:SetSize(h + 4, h + 4)
    cb.icon:SetPoint("RIGHT", cb, "LEFT", -2, 0)
    cb.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    cb.text = cb:CreateFontString(nil, "OVERLAY")
    SetFont(cb.text, 8, true)
    cb.text:SetPoint("CENTER", cb, "CENTER", 0, 0)
    cb.text:SetWordWrap(false)

    -- Seconds left, on the right end of the bar; the spell name stays centred and
    -- narrows by the same amount on both sides so it never runs under the counter.
    cb.timer = cb:CreateFontString(nil, "OVERLAY")
    SetFont(cb.timer, h >= 20 and 11 or h >= 12 and 8 or 7, true)
    cb.timer:SetPoint("RIGHT", cb, "RIGHT", h >= 20 and -8 or -3, 0)
    cb.timer:SetJustifyH("RIGHT")
    cb.timerW = h >= 20 and 34 or 20
    cb.SetNameWidth = function(self, width)
        self.nameW = width
        self.text:SetWidth(math.max(20, width - (self.timer:IsShown() and 2 * self.timerW or 0)))
    end
    cb:SetNameWidth(w - 6)

    -- Plain timings drive the bar here; secret timings use the client's own timer.
    -- The counter is refreshed ~20 times a second either way.
    cb.CastOnUpdate = function(self, elapsed)
        local now = GetTime() * 1000
        if self.plainTiming then
            if now >= self.endMS then self.plainTiming = false; self:SetScript("OnUpdate", nil); self:Hide() return end
            self:SetValue(self.channel and (self.endMS - now) or (now - self.startMS))
        end
        if not self.timer:IsShown() then
            if not self.plainTiming then self:SetScript("OnUpdate", nil) end
            return
        end
        self.tAcc = (self.tAcc or 0) + (elapsed or 0)
        if self.tAcc < 0.05 then return end
        self.tAcc = 0
        if self.plainTiming then
            self.timer:SetFormattedText("%.1f", math.max(0, (self.endMS - now) / 1000))
            return
        end
        local d = self.dur
        local ok, rem = false, nil
        if d and d.GetRemainingDuration then ok, rem = pcall(d.GetRemainingDuration, d) end
        -- rem may be secret: test for nil only once we know it's plain
        if (not ok or (not IsSecret(rem) and rem == nil)) and self.endMS then
            rem, ok = (self.endMS - now) / 1000, true
        end
        if not ok or (not IsSecret(rem) and rem == nil) then self.timer:SetText("") return end
        if IsSecret(rem) then
            if not pcall(self.timer.SetFormattedText, self.timer, "%.1f", rem) then self.timer:SetText("") end
        else
            self.timer:SetFormattedText("%.1f", math.max(0, rem))
        end
    end
    cb:Hide()
    f.cast = cb
end

local COL_CAST_LOCKED, COL_CAST_OK = CreateColor(unpack(CAST_LOCKED)), CreateColor(unpack(CAST_OK))

local function SetCastColor(cb, notInterruptible)
    local tex = cb:GetStatusBarTexture()
    if IsSecret(notInterruptible) then
        local ok = tex.SetVertexColorFromBoolean and pcall(tex.SetVertexColorFromBoolean, tex, notInterruptible,
            COL_CAST_LOCKED, COL_CAST_OK)
        if not ok then cb:SetStatusBarColor(unpack(CAST_OK)) end
    else
        cb:SetStatusBarColor(unpack(notInterruptible and CAST_LOCKED or CAST_OK))
    end
end

local function StartCast(f, channel)
    local cb, u = f.cast, f.unit
    if not cb or not u then return end
    -- target / focus bars can be turned off (/sao targetcast, /sao focuscast)
    if f.castKey and db[f.castKey] == false then cb:Hide() return end
    local name, tex, startMS, endMS, notInt, _
    if channel then
        name, _, tex, startMS, endMS, _, notInt = UnitChannelInfo(u)
    else
        name, _, tex, startMS, endMS, _, _, notInt = UnitCastingInfo(u)
    end
    if not IsSecret(name) and name == nil then cb:Hide() return end

    cb.channel, cb.interruptedAt = channel, nil
    pcall(cb.icon.SetTexture, cb.icon, tex)
    pcall(cb.text.SetText, cb.text, name)
    SetCastColor(cb, notInt)

    cb.flash:Hide()
    cb.plainTiming, cb.dur, cb.tAcc = false, nil, 1
    cb.endMS = (not IsSecret(endMS)) and endMS or nil -- counter fallback if the duration object can't say
    cb:SetScript("OnUpdate", nil)
    local showTimer = db.castTimer ~= false
    cb.timer:SetText("")
    cb.timer:SetShown(showTimer)
    cb:SetNameWidth(cb.nameW)
    local durFn = channel and UnitChannelDuration or UnitCastingDuration
    local SB = Enum and Enum.StatusBarTimerDirection
    local timed = durFn and cb.SetTimerDuration and pcall(function()
        local dir = SB and (channel and SB.RemainingTime or SB.ElapsedTime)
        local interp = Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate
        local d = durFn(u)
        cb:SetTimerDuration(d, interp, dir)
        cb.dur = d
    end)
    if timed and showTimer then cb:SetScript("OnUpdate", cb.CastOnUpdate) end
    if not timed then
        if cb.ClearTimerDuration then pcall(cb.ClearTimerDuration, cb) end -- drop an old cast's timer
        if not IsSecret(startMS) and not IsSecret(endMS) and startMS and endMS then
            cb.plainTiming, cb.startMS, cb.endMS = true, startMS, endMS
            cb:SetScript("OnUpdate", cb.CastOnUpdate)
            cb:SetMinMaxValues(0, endMS - startMS)
            cb:SetValue(channel and (endMS - startMS) or 0)
        else
            cb:SetMinMaxValues(0, 1); cb:SetValue(1)
        end
    end
    cb:Show()
end

local function StopCast(f, interrupted)
    local cb = f.cast
    if not cb or not cb:IsShown() then return end
    -- STOP / FAILED / INTERRUPTED also fire for a *different* spell (pressing a key mid-cast
    -- queues it and it "fails"), so only end the bar if this unit really stopped casting.
    if f.unit then
        local infoFn = cb.channel and UnitChannelInfo or UnitCastingInfo
        local ok, still = pcall(infoFn, f.unit)
        if ok and (IsSecret(still) or still ~= nil) then return end -- a hidden answer is still an answer
    end
    if interrupted then
        cb.plainTiming = false
        cb.interruptedAt = GetTime()
        cb.flash:Show()
        cb:SetScript("OnUpdate", nil)
        cb.timer:SetText("")
        cb.text:SetText("Interrupted")
        local stamp = cb.interruptedAt
        C_Timer.After(0.6, function() if cb.interruptedAt == stamp then cb:Hide() end end)
    elseif not cb.interruptedAt then
        cb.plainTiming = false
        cb:Hide()
    end
end

CAST_EVENTS = {
    UNIT_SPELLCAST_START = "start", UNIT_SPELLCAST_DELAYED = "start",
    UNIT_SPELLCAST_CHANNEL_START = "channel", UNIT_SPELLCAST_CHANNEL_UPDATE = "channel",
    UNIT_SPELLCAST_STOP = "stop", UNIT_SPELLCAST_FAILED = "stop", UNIT_SPELLCAST_CHANNEL_STOP = "stop",
    UNIT_SPELLCAST_INTERRUPTED = "interrupted",
    UNIT_SPELLCAST_INTERRUPTIBLE = "refresh", UNIT_SPELLCAST_NOT_INTERRUPTIBLE = "refresh",
    UNIT_SPELLCAST_EMPOWER_START = "channel", UNIT_SPELLCAST_EMPOWER_UPDATE = "channel", UNIT_SPELLCAST_EMPOWER_STOP = "stop",
}

OnCastEvent = function(f, event)
    local kind = CAST_EVENTS[event]
    if kind == "start" then StartCast(f, false)
    elseif kind == "channel" then StartCast(f, true)
    elseif kind == "stop" then StopCast(f, false)
    elseif kind == "interrupted" then StopCast(f, true)
    elseif kind == "refresh" and f.cast and f.cast:IsShown() then StartCast(f, f.cast.channel)
    end
end

-- A unit that was already casting when its plate appeared.
CheckCasting = function(f)
    if not f.cast then return end
    f.cast:Hide()
    local name = UnitCastingInfo(f.unit)
    if IsSecret(name) or name ~= nil then StartCast(f, false) return end
    name = UnitChannelInfo(f.unit)
    if IsSecret(name) or name ~= nil then StartCast(f, true) end
end

end -- cast bar block

local function CreatePlate(plate)
    local f = CreateFrame("Frame", nil, plate)
    f:SetSize(PLATE_BAR_W + 30, 46)
    f:SetPoint("CENTER", plate, "CENTER", 8, 0)
    f:EnableMouse(false)
    f.kind, f.compact, f.isPlate = "enemy", true, true

    f.name = f:CreateFontString(nil, "OVERLAY")
    SetFont(f.name, 10, true)
    f.name:SetPoint("TOPLEFT", 4, 0)
    f.name:SetWidth(PLATE_BAR_W - 34)
    f.name:SetJustifyH("LEFT")
    f.name:SetWordWrap(false)

    -- Threat % above the bar's right end (colored like the aggro arrows).
    f.threatText = f:CreateFontString(nil, "OVERLAY")
    SetFont(f.threatText, 9)
    f.threatText:SetPoint("TOPRIGHT", f, "TOPLEFT", 4 + PLATE_BAR_W - 6, -1)
    f.threatText:SetJustifyH("RIGHT")
    f.threatText:Hide()

    AddBar(f, 4, -13, PLATE_BAR_W, PLATE_BAR_H, "Bar", nil, 5)

    -- HP % inside the bar, on the thick part just left of the level badge.
    f.hp = f.barText:CreateFontString(nil, "OVERLAY", nil, 7)
    SetFont(f.hp, 9, true)
    f.hp:SetPoint("LEFT", f.bar, "TOPLEFT", 6, -math.floor(PLATE_BAR_H * 26 / 64 + 0.5))
    f.hp:SetJustifyH("LEFT")

    -- Level badge: roomy enough for two/three digits, centred on the bar's thick part
    -- (rows 6-46 of the 64px texture -> about 7px down at this bar height).
    f.badge:SetSize(30, 14)
    f.badge:ClearAllPoints()
    f.badge:SetPoint("LEFT", f.bar, "TOPRIGHT", -6, -math.floor(PLATE_BAR_H * 26 / 64 + 0.5))

    f.levelText = f.bar:CreateFontString(nil, "OVERLAY", nil, 6)
    f.levelText:SetFont(ns.fontPath or BOLD_FONT, 9, "OUTLINE")
    if not f.levelText:GetFont() then f.levelText:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE") end
    f.levelText:SetShadowOffset(1, -1)
    f.levelText:SetShadowColor(0, 0, 0, 1)
    f.levelText:SetTextColor(1, 1, 1)
    f.levelText:SetDrawLayer("OVERLAY", 6)
    f.levelText:SetPoint("CENTER", f.badge, "CENTER", 1, 0)

    AddSpikes(f, 34, 22, { "RIGHT", f.bar, "LEFT", -1, 3 }, { "LEFT", f.badge, "RIGHT", 2, 0 }, 4)
    -- raid marker above the plate's right end (debuffs grow up from the left)
    -- Raid marker centered over the bar, just above the debuff row (clear of the name
    -- and of up to 5 debuffs): bar top -> plate top is 13, + 3 gap + 18 icons + 2.
    -- x +12: the level badge sticks out 24px past the bar's right end, so the
    -- plate's visual middle (bar + badge) is 12px right of the bar's own center.
    AddRaidMark(f, 22, "BOTTOM", f.bar, "TOP", 12, 36)

    AddCastBar(f, 16, -15, PLATE_BAR_W - 22, 10)

    -- Slim power bar tucked under the thick left part of the health bar (the art steps
    -- down to a thin tail at ~72% of its width). Enemies with a power pool; see UpdatePower.
    do
        local pw = CreateFrame("StatusBar", nil, f)
        pw:SetPoint("TOPLEFT", f.bar, "TOPLEFT", 4, -14)
        pw:SetSize(math.floor(PLATE_BAR_W * 0.68), 3)
        pw:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        pw:SetMinMaxValues(0, 1)
        pw:SetValue(1)
        local edge = pw:CreateTexture(nil, "BACKGROUND", nil, 0)
        edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1)
        edge:SetColorTexture(0, 0, 0, 0.75)
        local bg = pw:CreateTexture(nil, "BACKGROUND", nil, 1)
        bg:SetAllPoints()
        bg:SetColorTexture(0.08, 0.1, 0.16, 0.85)
        pw:Hide()
        f.power = pw
        f.plateManaBar = true
    end

    f.debuffs = AddAuraRow(f, PLATE_DEBUFFS, true, false)
    f.debuffs[1]:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 4, 3)
    if AttachAuraContainers(f, {
        { kind = "debuffs", role = "enemy", size = 18, max = 5, timer = true, timerInside = true, growUp = true,
          point = { "BOTTOMLEFT", f, "TOPLEFT", 4, 3 } },
        -- Friendly units: one tidy line right under the bar. Buffs fill from the left
        -- edge; debuffs (dispel-colored, with timers) fill from the right edge inward.
        -- Buff timers are off: long buffs ("35 m") don't fit inside a small icon.
        { kind = "debuffs", role = "friendly", size = 16, max = 4, timer = true, timerInside = true,
          growLeft = true, point = { "TOPRIGHT", f.bar, "BOTTOMRIGHT", 0, -3 } },
        { kind = "buffs", role = "friendly", size = 16, max = 4,
          point = { "TOPLEFT", f.bar, "BOTTOMLEFT", 0, -3 } },
    }, UIParent) then
        ns.plateHolders = ns.plateHolders or {}
        for _, h in ipairs(f.auraHolders) do
            h:SetFrameStrata("MEDIUM"); h:Hide()
            ns.plateHolders[h] = f
        end
        -- These rows sit on UIParent, so they don't vanish with the plate by themselves:
        -- hide them the moment the plate frame stops being visible.
        f:HookScript("OnHide", function(self)
            for _, h in ipairs(self.auraHolders) do
                pcall(SetContainerUnit, h, nil)
                h:Hide()
            end
        end)
    end

    local uf = plate.UnitFrame
    if uf and not alphaHooked[uf] then
        alphaHooked[uf] = true
        hooksecurefunc(uf, "SetAlpha", function(self, a)
            local sp = ns.plateOf[plate]
            if settingAlpha[self] or not sp or not sp:IsShown() then return end
            if IsSecret(a) or a ~= 0 then
                settingAlpha[self] = true
                pcall(self.SetAlpha, self, 0)
                settingAlpha[self] = nil
            end
        end)
    end

    ns.plateOf[plate] = f
    return f
end

local function PlateLevel(f, u)
    f.levelText:SetTextColor(LevelColor(u))
    local lv = UnitLevel(u)
    if IsSecret(lv) then pcall(f.levelText.SetText, f.levelText, lv) return end
    f.levelText:SetText((not lv or lv <= 0) and SkullLevel() or lv)
end

-- Current target's plate pops a little: bigger and with a bright outline.
local function PlateTargetHighlight(f)
    local isTarget = Plain(UnitIsUnit(f.unit, "target"))
    if isTarget == nil and C_NamePlate then
        local ok, tp = pcall(C_NamePlate.GetNamePlateForUnit, "target", false)
        isTarget = ok and tp ~= nil and tp == f:GetParent()
    end
    f:SetScale(isTarget and 1.15 or 1) -- our own plain frame: allowed in combat
    f.auraDirty = true -- re-sync the aura rows' scale with the plate
    f:SetAlpha(isTarget and 1 or 0.9)
end

local function HideBlizzardPlateArt(f)
    local uf = f:GetParent().UnitFrame
    if uf then pcall(uf.SetAlpha, uf, 0) end
end

local function UpdatePlate(f)
    -- Fade Blizzard's plate art first, whatever else happens below.
    HideBlizzardPlateArt(f)
    if not f.unit then return end
    local exists = UnitExists(f.unit)
    if not IsSecret(exists) and not exists then return end
    f.ready = true
    -- (own pcall: a failed draw must not leave the plate invisible at alpha 0)
    local okF, errF = pcall(UpdateFrame, f)
    if not okF then LogError("plate draw: " .. tostring(errF)) end
    PlateLevel(f, f.unit)
    PlateTargetHighlight(f)
    UpdateThreat(f)
end

local function OnPlateAdded(unit)
    if Plain(UnitIsUnit(unit, "player")) then return end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit, false)
    if not ok or not plate then
        -- Forbidden plate (e.g. friendlies in dungeons): the game won't hand it to addons.
        ns.forbiddenPlates = (ns.forbiddenPlates or 0) + 1
        ns.lastForbidden = Plain(UnitName(unit)) or unit
        return
    end
    local f = ns.plateOf[plate] or CreatePlate(plate)
    if f.unit and f.unit ~= unit and plateByUnit[f.unit] == f then plateByUnit[f.unit] = nil end
    f.unit = unit
    f.ready = nil
    plateByUnit[unit] = f
    -- A plate is recycled between units: wipe the last unit's text and keep the plate
    -- invisible until this unit's data has been drawn (UpdatePlate fades it in).
    f.name:SetText(""); f.hp:SetText(""); f.levelText:SetText("")
    if f.threatText then f.threatText:Hide() end
    if f.rareDecor then pcall(RareDecor, f, nil) end
    f.rareAnnounced = nil
    f:SetAlpha(0)
    f:Show()
    HideBlizzardPlateArt(f)
    if f.auraHolders then
        f.forceAuraUnit = true
        for _, h in ipairs(f.auraHolders) do h:Hide() end -- shown again once the unit is known
    end
    -- Draw above Blizzard's plate layer, so its art can never cover ours.
    local base = plate.UnitFrame or plate
    f:SetFrameLevel(base:GetFrameLevel() + 20)
    UpdatePlate(f)
    CheckCasting(f)
end

local function OnPlateRemoved(unit)
    local f = plateByUnit[unit]
    plateByUnit[unit] = nil
    iconCache[unit] = nil
    for _, flt in ipairs(PLATE_FILTERS) do listCache[unit .. "|" .. flt] = nil end
    if f then
        if f.auraHolders then
            for _, h in ipairs(f.auraHolders) do pcall(SetContainerUnit, h, nil); h:Hide() end
        end
        f.unit = nil
        f.cacheKeep = nil
        f:Hide()
        f:SetScale(1) -- a recycled plate must not keep the old target's enlargement
        if f.spikes then ShowSpikes(f, false) end
        if f.threatText then f.threatText:Hide() end
        if f.threatGlow then f.threatGlow:Hide() end
        if f.cast then f.cast.plainTiming = false; f.cast.interruptedAt = nil; f.cast:Hide() end
        if f.plateManaBar and f.power:IsShown() then
            f.power:Hide()
            if f.cast then f.cast:ClearAllPoints(); f.cast:SetPoint("TOPLEFT", f.bar, "TOPLEFT", 16, -15) end
        end
        f.threatColored = false
        f.rareAnnounced = nil
        if f.rareDecor then pcall(RareDecor, f, nil) end -- a recycled plate must not keep "RARE"
        local uf = f:GetParent().UnitFrame
        if uf then pcall(uf.SetAlpha, uf, 1) end
    end
end

-- Friendly nameplates are a Blizzard setting (CVars). The game hides them by default
-- and shows friendly units as name-only labels, which addons can't restyle.
-- CVars can only change out of combat; unknown CVar names are ignored safely.
-- Game settings (CVars) are saved by the game itself, so they'd outlive the addon. Remember
-- each one's value from before SAO Frames first touched it and put it back at logout, so
-- disabling or removing the addon leaves nameplates exactly as the player had them.
-- Earlier versions changed these without remembering the old values, so the value found
-- on first touch isn't the player's own: use the game's default as the "original" instead.
ns.CVAR_SEED = {
    nameplateShowOnlyNames = "0",
    nameplateShowOnlyNameForFriendlyPlayerUnits = "0",
    nameplateShowFriends = "0",
    nameplateShowFriendlyNPCs = "0",
}
ns.cvarTouched = {}

local function SetCVarSafe(name, value)
    local get = C_CVar and C_CVar.GetCVar or GetCVar
    db.cvarOriginal = db.cvarOriginal or {}
    if (db.cvarOrigVersion or 0) < 2 then
        -- 1.6.2 recorded these after 1.6.1 had already changed them; and stop restoring the
        -- class-colour-names CVar, which the addon no longer touches.
        db.cvarOriginal.nameplateShowFriends = nil
        db.cvarOriginal.nameplateShowFriendlyNPCs = nil
        db.cvarOriginal.nameplateUseClassColorForFriendlyPlayerUnitNames = nil
        db.cvarOrigVersion = 2
    end
    if db.cvarOriginal[name] == nil then
        if ns.CVAR_SEED[name] then
            db.cvarOriginal[name] = ns.CVAR_SEED[name]
        elseif get then
            local ok, cur = pcall(get, name)
            if ok and type(cur) == "string" then db.cvarOriginal[name] = cur end
        end
    end
    ns.cvarTouched[name] = true
    local fn = C_CVar and C_CVar.SetCVar or SetCVar
    if fn then pcall(fn, name, value) end
end

-- Put back only the settings this session actually changed (others are the player's).
function ns.RestoreCVars()
    local fn = C_CVar and C_CVar.SetCVar or SetCVar
    if not (fn and db and db.cvarOriginal) then return end
    for name in pairs(ns.cvarTouched) do
        local value = db.cvarOriginal[name]
        if value ~= nil then pcall(fn, name, value) end
    end
end

local function ApplyFriendlyPlateCVars()
    if InCombatLockdown() then ns.plateCVarsPending = true return end -- applied on PLAYER_REGEN_ENABLED
    ns.plateCVarsPending = nil
    if not db.nameplates then return end
    -- Only write these while our option is on; after turning it off, write "0" back once
    -- and then leave the player's own Blizzard setting alone (it used to be reset to 0
    -- on every zone change even with our option off).
    if db.friendlyPlates then
        SetCVarSafe("nameplateShowFriends", "1"); ns.wroteFriends = true
    elseif ns.wroteFriends then
        SetCVarSafe("nameplateShowFriends", "0"); ns.wroteFriends = nil
    end
    if db.friendlyNPCs then
        SetCVarSafe("nameplateShowFriendlyNPCs", "1"); ns.wroteFriendlyNPCs = true
    elseif ns.wroteFriendlyNPCs then
        SetCVarSafe("nameplateShowFriendlyNPCs", "0"); ns.wroteFriendlyNPCs = nil
    end
    if db.friendlyPlates or db.friendlyNPCs then
        -- Health bars on friendly plates everywhere (not name-only). Inside dungeons/raids
        -- the game keeps friendly plates locked to its own default look, but they still
        -- show health; outside, they get the SAO style.
        SetCVarSafe("nameplateShowOnlyNames", "0")                       -- older clients
        SetCVarSafe("nameplateShowOnlyNameForFriendlyPlayerUnits", "0")  -- 12.x name
        db.onlyNamesForced = nil
    end
    -- Blizzard's own friendly plates (the locked ones in dungeons/raids): class-coloured
    -- health bars and no realm names. Only the game's own switches can reach those plates:
    -- one CVar plus a key of its friendly-plate options table, set through Blizzard's
    -- TextureLoadingGroupMixin helpers (the same route and key Plater uses).
    -- NOT smoothHealthUpdates: an addon-set value makes Blizzard's plate code tainted, and
    -- its smoothing then does arithmetic on secret health values -> an error every frame.
    -- The options-table key is written once per session, only when turning the style on;
    -- turning it off never writes Blizzard's table back (a /reload restores its default).
    local style = db.dungeonFriendlyStyle ~= false and (db.friendlyPlates or db.friendlyNPCs)
    if style or ns.dungeonStyleSet then
        if style then
            SetCVarSafe("nameplateShowFriendlyClassColor", "1")
        elseif db.cvarOriginal and db.cvarOriginal.nameplateShowFriendlyClassColor then
            SetCVarSafe("nameplateShowFriendlyClassColor", db.cvarOriginal.nameplateShowFriendlyClassColor)
        end
        local mixin = TextureLoadingGroupMixin
        if style and not ns.realmKeyWritten and mixin and mixin.RemoveTexture then
            ns.realmKeyWritten = true
            for _, name in ipairs({ "NamePlateFriendlyFrameOptions", "DefaultCompactNamePlateFriendlyFrameOptions" }) do
                local opts = _G[name]
                if type(opts) == "table" then
                    pcall(mixin.RemoveTexture, { textures = opts }, "updateNameUsesGetUnitName")
                end
            end
        end
        ns.dungeonStyleSet = style or nil
    end
    -- Friendly plates click-through: their (large) hit boxes otherwise catch clicks
    -- meant for the mob or the world behind a party member. Huge positive insets
    -- shrink the friendly hit area to nothing; 0s restore the game's default.
    if C_NamePlateManager and C_NamePlateManager.SetNamePlateHitTestInsets then
        local friendly = Enum and Enum.NamePlateType and Enum.NamePlateType.Friendly or 0
        local n = db.friendlyClickThrough ~= false and 10000 or 0
        if n > 0 or ns.clickThroughSet then
            ns.clickThroughOk = pcall(C_NamePlateManager.SetNamePlateHitTestInsets, friendly, n, n, n, n)
            if ns.clickThroughOk then ns.clickThroughSet = n > 0 or nil end
        end
    end
    -- SAO font on the game's own nameplate text too (the locked friendly plates in
    -- dungeons use these shared fonts; our own plates set their fonts directly).
    if ns.fontPath then
        for _, name in ipairs({ "SystemFont_NamePlate", "SystemFont_NamePlate_Outlined", "SystemFont_NamePlateLevel" }) do
            local fo = _G[name]
            if fo and fo.GetFont and fo.SetFont then
                local okF, _, size, flags = pcall(fo.GetFont, fo)
                if okF then pcall(fo.SetFont, fo, ns.fontPath, size or 10, flags or "OUTLINE") end
            end
        end
    end
end

local function InitNameplates()
    if not db.nameplates or not C_NamePlate then return end
    ApplyFriendlyPlateCVars()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    ev:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
    ev:RegisterEvent("PLAYER_TARGET_CHANGED")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:RegisterEvent("PLAYER_LEVEL_UP") -- re-color difficulty levels
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")  -- dungeon in/out: friendly plate style
    ev:RegisterEvent("PLAYER_LOGOUT")          -- put the player's own nameplate settings back
    ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    ev.cvarsApplied = not InCombatLockdown()
    for _, e in ipairs({ "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_AURA", "UNIT_NAME_UPDATE",
                         "UNIT_LEVEL", "UNIT_FACTION", "UNIT_THREAT_LIST_UPDATE",
                         "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" }) do -- (plate bars have no text: no FREQUENT)
        ev:RegisterEvent(e)
    end
    for e in pairs(CAST_EVENTS) do pcall(ev.RegisterEvent, ev, e) end
    -- Per-plate unit events run through pcall: an error here would otherwise repeat on
    -- every event for every plate (the game's "large number of errors" popup).
    function ns.PlateUnitEvent(f, event)
        if CAST_EVENTS[event] then
            OnCastEvent(f, event)
        elseif event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
            UpdateHealth(f)
        elseif event == "UNIT_AURA" then
            f.auraDirty = true
        elseif event == "UNIT_THREAT_LIST_UPDATE" then
            UpdateThreat(f)
        elseif POWER_EVENTS[event] then
            -- power bars off and none showing: nothing to update
            if db.plateMana ~= false or (f.plateManaBar and f.power:IsShown()) then UpdatePower(f) end
        else
            UpdatePlate(f)
        end
    end
    ev:SetScript("OnEvent", function(_, event, unit)
        if event == "NAME_PLATE_UNIT_ADDED" then
            local ok, err = pcall(OnPlateAdded, unit)
            if not ok then LogError("plate added: " .. tostring(err)) end
        elseif event == "NAME_PLATE_UNIT_REMOVED" then
            local ok, err = pcall(OnPlateRemoved, unit)
            if not ok then LogError("plate removed: " .. tostring(err)) end
        elseif event == "PLAYER_LOGOUT" then
            ns.RestoreCVars()
        elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            if InCombatLockdown() then ev.cvarsApplied = false else ApplyFriendlyPlateCVars() end
        elseif event == "PLAYER_LEVEL_UP" then
            -- UnitLevel("player") lags the event slightly; refresh a moment later.
            C_Timer.After(0.5, function()
                for _, pl in pairs(plateByUnit) do PlateLevel(pl, pl.unit) end
                for _, fr in pairs(frames) do if fr:IsShown() then UpdateFrame(fr) end end
            end)
        elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_REGEN_ENABLED" then
            for _, f in pairs(plateByUnit) do
                if f.ready then
                    local ok, err = pcall(PlateTargetHighlight, f)
                    if not ok then LogError("plate target: " .. tostring(err)) end
                end
            end
            if event == "PLAYER_REGEN_ENABLED" and (not ev.cvarsApplied or ns.plateCVarsPending) then
                ev.cvarsApplied = true
                ApplyFriendlyPlateCVars()
            end
        else
            local f = unit and plateByUnit[unit]
            if not f then return end
            local ok, err = pcall(ns.PlateUnitEvent, f, event)
            if not ok then LogError("plate " .. tostring(event) .. ": " .. tostring(err)) end
        end
    end)
    -- Plate health: fast poll (~30x a second, same as the unit frames) so the %
    -- keeps up in combat.
    do
        local poll, acc, n = CreateFrame("Frame"), 0, 0
        poll:SetScript("OnUpdate", function(_, elapsed)
            acc = acc + elapsed
            if acc < 0.033 then return end
            acc = 0
            n = (n + 1) % 3
            for unit, f in pairs(plateByUnit) do
                if f.ready and (n == 0 or Plain(UnitIsUnit(unit, "target"))) then
                    local ok, err = pcall(UpdateHealth, f)
                    if not ok then LogError("plate health: " .. tostring(err)) end
                end
            end
        end)
    end
    -- Threat and health catch-up for every visible plate.
    C_Timer.NewTicker(0.2, function()
        for _, f in pairs(plateByUnit) do
            HideBlizzardPlateArt(f)
            if not f.ready then
                local ex = UnitExists(f.unit)
                if IsSecret(ex) or ex then
                    f.ready = true
                    local okP, errP = pcall(UpdatePlate, f)
                    if not okP then LogError("plate update: " .. tostring(errP)) end
                end
            end
            -- pcall each step so one bad plate can't stop updates for every plate
            -- (plate health also has its own faster poll below)
            local ok, err = pcall(UpdateThreat, f)
            if not ok then LogError("plate threat: " .. tostring(err)) end
            -- The plate's own scale also changes without our SetScale (distance /
            -- selected-plate scaling, in combat too): re-sync the aura rows then.
            if f.auraHolders and not f.auraDirty then
                local okS, es = pcall(f.GetEffectiveScale, f)
                if okS and not IsSecret(es) and es and math.abs(es - (f.auraEffScale or 0)) > 0.005 then
                    f.auraEffScale = es
                    f.auraDirty = true
                end
            end
            if f.auraDirty then
                f.auraDirty = nil
                local okA, errA = pcall(UpdateAuras, f)
                if not okA then LogError("plate auras: " .. tostring(errA)) end
            end
        end
    end)
    -- Plates already on screen (e.g. after /reload).
    for _, plate in ipairs(C_NamePlate.GetNamePlates(false) or {}) do
        local u = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        if u then
            local ok, err = pcall(OnPlateAdded, u)
            if not ok then LogError("plate added: " .. tostring(err)) end
        end
    end
end

-- Target of target: compact frame (raid-style bar) right under the target's health bar
-- frame. It moves with the target frame.
local TOT_W = 170
local TOT_H = 36

local function CreateToTFrame(cfg)
    local f = CreateFrame("Button", "SAOFrames_" .. cfg.key, UIParent, "SecureUnitButtonTemplate")
    f.cfg, f.unit, f.kind, f.compact = cfg, cfg.unit, "tot", true
    f:SetSize(TOT_W, TOT_H)
    f:SetClampedToScreen(true)
    f:RegisterForClicks("AnyUp")
    f:RegisterForDrag("LeftButton")
    f:SetAttribute("unit", cfg.unit)
    f:SetAttribute("*type1", "target")
    f:SetAttribute("*type2", "togglemenu")
    ns.RegisterClickCast(f) -- Clique etc.

    AddPanel(f)

    f.name = f:CreateFontString(nil, "OVERLAY")
    SetFont(f.name, 11, true)
    f.name:SetPoint("TOPLEFT", 5, -3)
    f.name:SetWidth(TOT_W - 56)
    f.name:SetJustifyH("LEFT")
    f.name:SetWordWrap(false)

    f.hp = f:CreateFontString(nil, "OVERLAY")
    SetFont(f.hp, 10)
    f.hp:SetPoint("TOPRIGHT", -24, -4)
    f.hp:SetJustifyH("RIGHT")

    AddBar(f, 4, -18, TOT_W - 28, RAID_BAR_H, "RaidBar")
    AddRaidMark(f, 14, "LEFT", f.bar, "RIGHT", 20, 0)

    local m = CreateFrame("Frame", nil, f)
    m:SetAllPoints()
    m:SetFrameLevel(f:GetFrameLevel() + 30)
    local mt = m:CreateTexture(nil, "OVERLAY")
    mt:SetAllPoints()
    mt:SetColorTexture(0.3, 0.7, 1, 0.3)
    local ml = m:CreateFontString(nil, "OVERLAY")
    SetFont(ml, 10)
    ml:SetPoint("CENTER")
    ml:SetText("Target of target")
    m:EnableMouse(true)
    m:RegisterForDrag("LeftButton")
    m:Hide()
    f.mover = m

    AddTooltip(f)
    RegisterUnitEvents(f)
    f:SetScript("OnEvent", ns.SafeOnEvent)
    f:HookScript("OnShow", UpdateFrame)

    frames[cfg.key] = f
    return f
end

-- Raid: compact SAO frame (name + current HP on top, angled bar below).
-- Called by the secure group header for each button it spawns.
local function StyleRaidButton(b)
    b.kind, b.compact = "group", true
    if not InCombatLockdown() then b:RegisterForClicks("AnyUp") end
    AddPanel(b)

    b.name = b:CreateFontString(nil, "OVERLAY")
    SetFont(b.name, 10, true)
    b.roleIcon = b:CreateTexture(nil, "OVERLAY")
    b.roleIcon:SetSize(11, 11)
    b.roleIcon:SetPoint("TOPLEFT", 4, -3)
    b.roleIcon:Hide()
    b.name:SetPoint("TOPLEFT", 17, -3)
    b.name:SetWidth(RAID_W - 71)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)

    b.hp = b:CreateFontString(nil, "OVERLAY")
    SetFont(b.hp, 10)
    b.hp:SetPoint("TOPRIGHT", -24, -4)
    b.hp:SetJustifyH("RIGHT")

    AddBar(b, 4, -18, RAID_BAR_W, RAID_BAR_H, "RaidBar")
    AddPowerBar(b, 1, -RAID_BAR_H - 1, 80, 4)
    AddReadyCheck(b, 18, "CENTER") -- right on top of the raid member
    AddRaidMark(b, 13, "TOPRIGHT", b, "TOPRIGHT", -6, -2)
    ns.AddLeaderIcon(b, 10) -- leader / assist on the top-left corner, over the role icon's edge
    AddDebuffs(b, DEBUFFS.raid, false)
    AttachAuraContainers(b, {
        { kind = "debuffs", size = 12, max = 4, timer = false, point = { "TOPLEFT", b, "TOPLEFT", 5, -39 } },
    })
    AddTooltip(b)

    b:SetScript("OnEvent", ns.SafeOnEvent)
    b:HookScript("OnShow", UpdateFrame)
    b:HookScript("OnAttributeChanged", function(self, name, value)
        if name ~= "unit" or value == self.unit then return end
        self.unit = value
        self.cacheKeep = nil
        self.forceAuraUnit = true
        RegisterUnitEvents(self)
        if value then UpdateFrame(self) end
    end)
    b.unit = b:GetAttribute("unit")
    RegisterUnitEvents(b)

    raidButtons[#raidButtons + 1] = b
    ns.RegisterClickCast(b) -- Clique etc.
end

local function CreateRaid()
    raidAnchor = CreateFrame("Frame", "SAOFrames_RaidAnchor", UIParent)
    raidAnchor:SetSize(5 * (RAID_W + RAID_GAP), 8 * (RAID_H + RAID_GAP))
    raidAnchor:SetMovable(true)
    raidAnchor:SetClampedToScreen(true)
    raidAnchor:SetFrameStrata("LOW") -- keep party previews clickable on top of it
    raidAnchor:RegisterForDrag("LeftButton")

    -- Placeholder shown while unlocked so the raid block can be positioned.
    local ph = raidAnchor:CreateTexture(nil, "BACKGROUND")
    ph:SetAllPoints()
    ph:SetColorTexture(0.3, 0.7, 1, 0.18)
    local label = raidAnchor:CreateFontString(nil, "OVERLAY")
    SetFont(label, 16)
    label:SetPoint("CENTER")
    label:SetText("SAO Raid Frames\n(drag to move)")
    raidAnchor.placeholder = { ph, label }

    -- One secure header per raid group, so each group always gets its own row
    -- (5 members left to right, groups 1-8 stacked downward).
    for g = 1, 8 do
        local h = CreateFrame("Frame", "SAOFrames_RaidGroup" .. g, UIParent, "SecureGroupHeaderTemplate")
        h:SetPoint("TOPLEFT", raidAnchor, "TOPLEFT", 0, -(g - 1) * (RAID_H + RAID_GAP))
        h.InitButton = function(_, name) StyleRaidButton(_G[name]) end
        -- initialConfigFunction before template, so the first child is always configured.
        h:SetAttribute("initialConfigFunction", ([[
            self:SetWidth(%d)
            self:SetHeight(%d)
            self:SetAttribute("*type1", "target")
            self:SetAttribute("*type2", "togglemenu")
            self:RegisterForClicks("AnyUp")
            self:GetParent():CallMethod("InitButton", self:GetName())
        ]]):format(RAID_W, RAID_H))
        h:SetAttribute("groupFilter", tostring(g)) -- before showRaid, in case the header is visible
        h:SetAttribute("showRaid", true)
        h:SetAttribute("showParty", false)
        h:SetAttribute("showPlayer", db.raidSelf ~= false) -- (party-only attribute; see ns.ApplyRaidSelf)
        h:SetAttribute("point", "LEFT")
        h:SetAttribute("xOffset", RAID_GAP)
        -- One column of 5: caps the pre-spawn below at 5 buttons (without it a full
        -- group at login/reload builds unitCount + 5 = 10).
        h:SetAttribute("unitsPerColumn", 5)
        h:SetAttribute("maxColumns", 1)
        h:SetAttribute("template", "SecureUnitButtonTemplate")

        -- Spawn this group's 5 buttons now (out of combat) so none are created mid-fight.
        h:SetAttribute("startingIndex", -4)
        h:Show()
        h:SetAttribute("startingIndex", 1)

        RegisterAttributeDriver(h, "state-visibility", "[group:raid] show; hide")
        raidHeaders[g] = h
    end
end

-- Your own button in the raid frames (db.raidSelf, /sao raidself). The headers' showPlayer
-- attribute only works outside raids (and these headers only show in raids), so hiding
-- yourself means listing everyone else by name, per group: nameList replaces groupFilter.
-- Secure attributes: out of combat only. Roster changes during combat (someone joins or
-- swaps groups) show once combat ends; hidden (secret) roster names = everyone is shown.
function ns.ApplyRaidSelf()
    if #raidHeaders == 0 then return end
    if InCombatLockdown() then ns.raidSelfPending = true return end
    ns.raidSelfPending = nil
    local hide = db.raidSelf == false
    local lists
    if hide and IsInRaid and Plain(IsInRaid()) == true and GetRaidRosterInfo then
        lists = {}
        local me = Plain(UnitName("player"))
        local n = Plain(GetNumGroupMembers()) or 0
        for i = 1, n do
            local name, _, sub = GetRaidRosterInfo(i)
            name, sub = Plain(name), Plain(sub)
            -- not loaded yet ("Unknown"): fall back for now; UNIT_NAME_UPDATE re-applies below
            if type(name) ~= "string" or type(sub) ~= "number" or name == UNKNOWNOBJECT or name == "" then
                lists = nil break
            end
            if name ~= me and Plain(UnitIsUnit("raid" .. i, "player")) ~= true then
                lists[sub] = lists[sub] and (lists[sub] .. "," .. name) or name
            end
        end
    end
    for g, h in ipairs(raidHeaders) do
        local want = (not hide and "1" or "0") .. "|" .. (lists and ("n:" .. (lists[g] or "")) or ("g:" .. g))
        if h.saoSelfState ~= want then -- unchanged: skip (each SetAttribute re-lays out the header)
            h.saoSelfState = want
            h:SetAttribute("showPlayer", not hide)
            -- order matters: groupFilter wins while it's set, so no step shows all groups at once
            if lists then
                h:SetAttribute("nameList", lists[g] or "")
                h:SetAttribute("groupFilter", nil)
            else
                h:SetAttribute("groupFilter", tostring(g))
                h:SetAttribute("nameList", nil)
            end
        end
    end
    ns.raidSelfFiltered = lists ~= nil
    -- names that load late only fire UNIT_NAME_UPDATE: re-apply then (throttled)
    if not ns.raidNameWatch then
        local w = CreateFrame("Frame")
        w:RegisterEvent("UNIT_NAME_UPDATE")
        w:SetScript("OnEvent", function(_, _, unit)
            if db.raidSelf ~= false or w.queued then return end
            if IsSecret(unit) or type(unit) ~= "string" or not unit:find("^raid%d") then return end
            w.queued = true
            C_Timer.After(0.5, function() w.queued = nil; pcall(ns.ApplyRaidSelf) end)
        end)
        ns.raidNameWatch = w
    end
end

---------------------------------------------------------------------------
-- Positioning, locking, scale
---------------------------------------------------------------------------

-- Positions are saved in UIParent units (ui = true) so size changes don't move frames.
local function ApplyPoint(region, key, default)
    local p = db.pos[key] or default
    local s = p.ui and region:GetScale() or 1
    region:ClearAllPoints()
    region:SetPoint(p[1], UIParent, p[2], p[3] / s, p[4] / s)
end

local function SavePoint(region, key)
    local point, _, rel, x, y = region:GetPoint(1)
    local s = region:GetScale()
    db.pos[key] = { point, rel, x * s, y * s, ui = true }
end

---------------------------------------------------------------------------
-- Alignment grid (shown while unlocked) and snap-to-grid
---------------------------------------------------------------------------

local UpdateGrid, SnapToGrid -- defined in the grid block below
do
local grid

local function BuildGrid()
    grid = grid or CreateFrame("Frame", "SAOFrames_Grid", UIParent)
    grid:SetAllPoints(UIParent)
    grid:SetFrameStrata("BACKGROUND")
    grid.lines = grid.lines or {}
    for _, t in ipairs(grid.lines) do t:Hide() end

    local n, size = 0, db.gridSize
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    local function Line(isCenter)
        n = n + 1
        local t = grid.lines[n] or grid:CreateTexture(nil, "BACKGROUND")
        grid.lines[n] = t
        t:ClearAllPoints()
        if isCenter then t:SetColorTexture(1, 0.35, 0.35, 0.55) else t:SetColorTexture(1, 1, 1, size < 8 and 0.06 or 0.1) end
        if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false); t:SetTexelSnappingBias(0) end
        t:Show()
        return t
    end
    -- Lines are laid out from the screen center so the center lines are exact.
    for x = 0, w / 2, size do
        for _, sign in ipairs(x == 0 and { 1 } or { 1, -1 }) do
            local t = Line(x == 0)
            t:SetSize((PixelUtil and PixelUtil.GetNearestPixelSize(1, grid:GetEffectiveScale(), 1) or 1), h)
            t:SetPoint("CENTER", UIParent, "CENTER", sign * x, 0)
        end
    end
    for y = 0, h / 2, size do
        for _, sign in ipairs(y == 0 and { 1 } or { 1, -1 }) do
            local t = Line(y == 0)
            t:SetSize(w, (PixelUtil and PixelUtil.GetNearestPixelSize(1, grid:GetEffectiveScale(), 1) or 1))
            t:SetPoint("CENTER", UIParent, "CENTER", 0, sign * y)
        end
    end
end

UpdateGrid = function()
    if ns.UpdateSnapButton then pcall(ns.UpdateSnapButton) end
    if db.locked then -- nothing of the placement helpers stays up (or takes keys) once locked
        if ns.SelectFrame then pcall(ns.SelectFrame, nil) end
        if _G.SAOFrames_SnapGhost then _G.SAOFrames_SnapGhost:Hide() end
    end
    if not db.locked and db.grid then
        BuildGrid()
        grid:Show()
    elseif grid then
        grid:Hide()
    end
end

-- A frame's rectangle in UIParent units (left, right, bottom, top, frame->UIParent ratio).
local function Rect(fr)
    local ok, l, b, w, h = pcall(fr.GetRect, fr)
    if not ok or IsSecret(l) or IsSecret(w) or not l then return end
    local ratio = fr:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return l * ratio, (l + w) * ratio, b * ratio, (b + h) * ratio, ratio
end

-- Is `c` inside the dragged frame, or anchored (directly or through a chain) to it?
-- Those move with it, so they can't be alignment targets.
local function TiedTo(c, mover)
    local function Inside(fr)
        local n = 0
        while fr and n < 12 do
            if fr == mover then return true end
            local okP, parent = pcall(fr.GetParent, fr)
            fr = okP and parent or nil
            n = n + 1
        end
        return false
    end
    if Inside(c) then return true end
    local fr = c
    for _ = 1, 8 do
        local okA, _, rel = pcall(fr.GetPoint, fr, 1)
        if not okA or not rel or rel == UIParent then return false end
        if Inside(rel) then return true end
        fr = rel
    end
    return false
end

-- Edges and centers of the other visible SAO frames, as lines to line up with, plus what
-- equal-spacing snaps need: sp = { rects = { {l, r, b, t}, ... }, [1] = gaps side by side,
-- [3] = gaps one above the other }. A gap is { a, b, size }: a comes before b on that axis
-- (left of / below it), the two overlap on the other axis, and no third frame sits between.
local function AlignLines(mover)
    local xs, ys, seen, rects = {}, {}, {}, {}
    local W, H = UIParent:GetWidth(), UIParent:GetHeight()
    xs[1], ys[1] = W / 2, H / 2 -- screen center
    local function add(fr)
        if not fr or seen[fr] or fr == mover then return end
        seen[fr] = true
        local okV, vis = pcall(fr.IsVisible, fr)
        if not (okV and vis) or TiedTo(fr, mover) then return end
        local l, r, b, t = Rect(fr)
        if not l then return end
        xs[#xs + 1], xs[#xs + 2], xs[#xs + 3] = l, (l + r) / 2, r
        ys[#ys + 1], ys[#ys + 2], ys[#ys + 3] = b, (b + t) / 2, t
        for _, q in ipairs(rects) do -- the same box twice (a container and its only child)
            if math.abs(q[1] - l) < 0.5 and math.abs(q[2] - r) < 0.5 and math.abs(q[3] - b) < 0.5
                and math.abs(q[4] - t) < 0.5 then return end
        end
        rects[#rects + 1] = { l, r, b, t }
    end
    for _, fr in pairs(frames) do add(fr) end
    add(partyContainer); add(raidAnchor)
    for _, name in ipairs({ "SAOFramesMeter", "SAOFrames_SocialButton", "SAOFrames_LootAnchor", "SAOFrames_PlayerCast", "SAOFrames_FlightTimer" }) do add(_G[name]) end
    for _, name in ipairs(ns.STANCE_FRAMES or {}) do add(_G[name]) end
    for _, name in ipairs(ns.BARS_FRAMES or {}) do add(_G[name]) end
    local sp = { rects = rects }
    for lo = 1, 3, 2 do -- 1: left/right (x), 3: bottom/top (y)
        local hi, clo, chi = lo + 1, 4 - lo, 5 - lo
        local gaps = {}
        for _, a in ipairs(rects) do
            for _, b in ipairs(rects) do
                local size = b[lo] - a[hi]
                local cl, ch = math.max(a[clo], b[clo]), math.min(a[chi], b[chi])
                if size >= 1 and cl < ch then
                    local clear = true
                    for _, c in ipairs(rects) do
                        if c ~= a and c ~= b and c[lo] < b[lo] and c[hi] > a[hi] and c[clo] < ch and c[chi] > cl then
                            clear = false
                            break
                        end
                    end
                    if clear then gaps[#gaps + 1] = { a, b, size } end
                end
            end
        end
        sp[lo] = gaps
    end
    return xs, ys, sp
end

-- Where a frame lands. Per axis, first: one of its edges or its center lining up with
-- another frame's edge/center or the screen center (red guide), or its gap to the next
-- frame in its row/column matching another gap there (cyan "24 px" markers). With snapping
-- on these pull in from 6 px away at UI scale 1 (the same on-screen distance at any scale)
-- and, once caught, hold until the frame is 8 px past them (no flicker between two lines);
-- with it off they only show when already lined up. Otherwise, with snapping on: whichever
-- of the frame's edges or center is nearest a grid line, or a screen edge. Hold Alt to
-- place freely. `st` (the guide) remembers the current snap per axis.
-- Returns left, top, width, height (UIParent units), ratio, the guide lines (x, y) or nil,
-- the spacing markers (x, y) or nil, and true when placing freely (Alt).
local function SnapTarget(frame, xs, ys, sp, st)
    local l, r, b, t, ratio = Rect(frame)
    if not l then return end
    if IsAltKeyDown() then
        if st then st.kx, st.ky = nil, nil end
        return l, t, r - l, t - b, ratio, nil, nil, nil, nil, true
    end
    local snapOn = db.snap
    local eff = UIParent:GetEffectiveScale()
    if IsSecret(eff) or not eff or eff <= 0 then eff = 1 end
    local capture = snapOn and 6 / eff or 1.5
    local release = snapOn and 8 / eff or 1.5
    local size = db.gridSize
    local W, H = UIParent:GetWidth(), UIParent:GetHeight()
    local box = { l, r, b, t }
    local function Axis(lo, lines, c, edgeHi, skey)
        local hi, clo, chi = lo + 1, 4 - lo, 5 - lo
        local a0, a1 = box[lo], box[hi]
        local len = a1 - a0
        local prev = st and st[skey]
        local best, bestD, keep
        local function Near(pos) return math.abs(a0 - pos) <= release end
        local function Try(pos, key, line, marks)
            local d = math.abs(a0 - pos)
            if key == prev then keep = { pos, key, line, marks } end
            if d <= capture and (not bestD or d < bestD) then best, bestD = { pos, key, line, marks }, d end
        end
        for _, line in ipairs(lines) do
            if Near(line) then Try(line, "e" .. line, line) end
            if Near(line - len / 2) then Try(line - len / 2, "c" .. line, line) end
            if Near(line - len) then Try(line - len, "f" .. line, line) end
        end
        -- equal spacing: the nearest frames before / after this one in its row (column)
        local gaps = sp and sp[lo]
        if gaps and gaps[1] then
            local mid = (a0 + a1) / 2
            local function Row(q) return q[clo] < box[chi] and q[chi] > box[clo] end
            local before, after
            for _, q in ipairs(sp.rects) do
                if Row(q) then
                    if q[hi] <= mid and (not before or q[hi] > before[hi]) then before = q end
                    if q[lo] >= mid and (not after or q[lo] < after[lo]) then after = q end
                end
            end
            for _, g in ipairs(gaps) do
                if (Row(g[1]) or Row(g[2])) and not (g[1] == before and g[2] == after) then
                    local ref = g -- the gap being matched, as a marker
                    if before and Near(before[hi] + g[3]) then
                        local pos = before[hi] + g[3]
                        Try(pos, "s" .. pos, nil, { { before[hi], pos, before, false }, { ref[1][hi], ref[2][lo], ref[1], ref[2] } })
                    end
                    if after and Near(after[lo] - g[3] - len) then
                        local pos = after[lo] - g[3] - len
                        Try(pos, "s" .. pos, nil, { { pos + len, after[lo], false, after }, { ref[1][hi], ref[2][lo], ref[1], ref[2] } })
                    end
                end
            end
            if before and after then -- centred between its two neighbours
                local gap = (after[lo] - before[hi] - len) / 2
                local pos = before[hi] + gap
                if gap >= 1 and Near(pos) then
                    Try(pos, "m" .. pos, nil, { { before[hi], pos, before, false }, { pos + len, after[lo], false, after } })
                end
            end
        end
        local pick = keep or best
        if st then st[skey] = pick and pick[2] or nil end
        if pick then return pick[1], pick[3], pick[4] end
        if not snapOn then return a0 end
        local gbest, gd
        for k = 0, 2 do
            local off = k * len / 2
            local v = a0 + off
            local g = c + math.floor((v - c) / size + 0.5) * size
            local d = math.abs(g - v)
            if not gd or d < gd then gbest, gd = g - off, d end
        end
        if math.abs(a0) < gd then gbest, gd = 0, math.abs(a0) end
        if math.abs(a1 - edgeHi) < gd then gbest = edgeHi - len end
        return gbest
    end
    local x, gx, mx = Axis(1, xs, W / 2, W, "kx")
    box[1], box[2] = x, x + (r - l) -- the vertical pass sees the frame in its landing column
    local yb, gy, my = Axis(3, ys, H / 2, H, "ky")
    return x, yb + (t - b), r - l, t - b, ratio, gx, gy, mx, my
end

-- Small "x 412  y -230 from center" label under a frame: the frame's center, measured
-- from the screen center in UIParent units (what the grid and the arrow keys use).
local function PlaceReadout(fs, l, t, w, h, free)
    local W, H = UIParent:GetWidth(), UIParent:GetHeight()
    local cx, cy = l + w / 2 - W / 2, t - h / 2 - H / 2
    fs:SetText(("x %d   y %d  from center%s"):format(math.floor(cx + 0.5), math.floor(cy + 0.5),
        free and "   [free]" or ""))
    fs:ClearAllPoints()
    if t - h - 18 < 0 then
        fs:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", l + w / 2, t + 3)
    else
        fs:SetPoint("TOP", UIParent, "BOTTOMLEFT", l + w / 2, t - h - 3)
    end
    if free then fs:SetTextColor(1, 0.85, 0.4) else fs:SetTextColor(0.55, 0.9, 1) end
    fs:Show()
end

-- While dragging: red guides when lined up (like Blizzard's Edit Mode), cyan gap markers
-- for equal spacing, the X/Y readout and, with snapping on, an outline of where the frame
-- will land. Mouse-disabled; hides itself on mouse release.
local guide
local function Guide()
    if guide then return guide end
    guide = CreateFrame("Frame", "SAOFrames_SnapGhost", UIParent)
    guide:SetAllPoints(UIParent)
    guide:SetFrameStrata("TOOLTIP")
    guide:EnableMouse(false)
    local box = CreateFrame("Frame", nil, guide)
    box:EnableMouse(false)
    local fill = box:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.55, 0.85, 1, 0.12)
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
                            { "TOPLEFT", "BOTTOMLEFT", true }, { "TOPRIGHT", "BOTTOMRIGHT", true } }) do
        local tx = box:CreateTexture(nil, "BORDER")
        tx:SetColorTexture(0.55, 0.85, 1, 0.9)
        tx:SetPoint(side[1]); tx:SetPoint(side[2])
        if side[3] then tx:SetWidth(1) else tx:SetHeight(1) end
    end
    guide.box = box
    guide.vx = guide:CreateTexture(nil, "OVERLAY")
    guide.vx:SetColorTexture(1, 0.2, 0.2, 0.9)
    guide.vx:SetWidth(1)
    guide.hy = guide:CreateTexture(nil, "OVERLAY")
    guide.hy:SetColorTexture(1, 0.2, 0.2, 0.9)
    guide.hy:SetHeight(1)
    guide.readout = guide:CreateFontString(nil, "OVERLAY")
    SetFont(guide.readout, 10)
    guide.marks = {}
    -- one gap marker: a cyan line with end ticks and a "24 px" label
    local function Mark(i)
        local mk = guide.marks[i]
        if mk then return mk end
        mk = {}
        for _, k in ipairs({ "line", "cap1", "cap2" }) do
            mk[k] = guide:CreateTexture(nil, "OVERLAY")
            mk[k]:SetColorTexture(0.3, 0.9, 1, 0.95)
        end
        mk.label = guide:CreateFontString(nil, "OVERLAY")
        SetFont(mk.label, 10)
        mk.label:SetTextColor(0.3, 0.9, 1)
        guide.marks[i] = mk
        return mk
    end
    local function Seg(tx, x1, y1, x2, y2)
        tx:ClearAllPoints()
        tx:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", math.min(x1, x2), math.min(y1, y2))
        tx:SetSize(math.max(1, math.abs(x2 - x1)), math.max(1, math.abs(y2 - y1)))
        tx:Show()
    end
    local function DrawMarks(n, list, lo, final)
        for _, m in ipairs(list or {}) do
            local ra, rb = m[3] or final, m[4] or final
            local clo = 4 - lo
            local cm = (math.max(ra[clo], rb[clo]) + math.min(ra[clo + 1], rb[clo + 1])) / 2
            n = n + 1
            local mk = Mark(n)
            mk.label:SetText(("%d px"):format(math.floor(m[2] - m[1] + 0.5)))
            mk.label:ClearAllPoints()
            if lo == 1 then -- side by side: a horizontal marker across the gap
                Seg(mk.line, m[1], cm, m[2], cm)
                Seg(mk.cap1, m[1], cm - 3, m[1], cm + 4)
                Seg(mk.cap2, m[2] - 1, cm - 3, m[2] - 1, cm + 4)
                mk.label:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", (m[1] + m[2]) / 2, cm + 3)
            else -- one above the other: a vertical marker
                Seg(mk.line, cm, m[1], cm, m[2])
                Seg(mk.cap1, cm - 3, m[1], cm + 4, m[1])
                Seg(mk.cap2, cm - 3, m[2] - 1, cm + 4, m[2] - 1)
                mk.label:SetPoint("LEFT", UIParent, "BOTTOMLEFT", cm + 5, (m[1] + m[2]) / 2)
            end
            mk.label:Show()
        end
        return n
    end
    function guide.HideAll(self)
        self.box:Hide(); self.vx:Hide(); self.hy:Hide(); self.readout:Hide()
        for _, mk in ipairs(self.marks) do mk.line:Hide(); mk.cap1:Hide(); mk.cap2:Hide(); mk.label:Hide() end
    end
    guide:SetScript("OnUpdate", function(self)
        local fr = self.target
        if db.locked or not fr or not fr:IsVisible() or not IsMouseButtonDown() then self:Hide() return end
        local x, y, w, h, _, gx, gy, mx, my, free = SnapTarget(fr, self.xs, self.ys, self.sp, self)
        self:HideAll()
        if not x then return end
        if db.snap and not free then
            self.box:ClearAllPoints()
            self.box:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
            self.box:SetSize(w, h)
            self.box:Show()
            PlaceReadout(self.readout, x, y, w, h)
        else
            local l, _, _, t = Rect(fr)
            PlaceReadout(self.readout, l or x, t or y, w, h, free)
        end
        if gx then
            self.vx:ClearAllPoints()
            self.vx:SetPoint("TOP", UIParent, "BOTTOMLEFT", gx, UIParent:GetHeight())
            self.vx:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", gx, 0)
            self.vx:Show()
        end
        if gy then
            self.hy:ClearAllPoints()
            self.hy:SetPoint("LEFT", UIParent, "BOTTOMLEFT", 0, gy)
            self.hy:SetPoint("RIGHT", UIParent, "BOTTOMLEFT", UIParent:GetWidth(), gy)
            self.hy:Show()
        end
        if mx or my then
            local final = { x, x + w, y - h, y }
            DrawMarks(DrawMarks(0, mx, 1, final), my, 3, final)
        end
    end)
    return guide
end

function ns.SnapPreview(frame)
    local g = Guide()
    g.target = frame
    g.xs, g.ys, g.sp = AlignLines(frame)
    g.kx, g.ky = nil, nil
    g:HideAll()
    g:Show()
    if ns.SelectFrame then ns.SelectFrame(frame) end -- (other modules' frames: clears it)
end

-- Move a dropped frame to where the preview showed (callers only call this with snap on).
SnapToGrid = function(frame)
    local xs, ys, sp, st
    if guide then
        if guide.target == frame then xs, ys, sp, st = guide.xs, guide.ys, guide.sp, guide end
        guide:Hide(); guide.target = nil
    end
    if not db.snap or IsAltKeyDown() then return end -- Alt: dropped where it is
    if not xs then xs, ys, sp = AlignLines(frame) end
    local x, y, _, _, ratio = SnapTarget(frame, xs, ys, sp, st)
    if not x then return end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / ratio, y / ratio)
end

-- Arrow-key nudging while unlocked: the last SAO frame clicked or dragged (unit frames,
-- party column, raid block, player cast bar) gets a thin cyan outline and the X/Y readout;
-- arrows move it 1 (Shift: 10) UIParent units through the same save path as a drag. The key
-- frame is never mouse-enabled, takes the keyboard only while something is selected, and
-- passes every other key on (SetPropagateKeyboardInput) so normal keybinds keep working.
-- Cleared on lock (so before combat: the auto-lock runs on PLAYER_REGEN_DISABLED).
local sel
-- The selection's rectangle: for the party column, the union of the visible party frames
-- (its container is sized to one panel); with `over`, whether the mouse is over one of them.
local function SelRect(tf, over)
    if tf ~= partyContainer then
        if over then local ok, o = pcall(MouseIsOver, tf) return ok and o == true end
        return Rect(tf)
    end
    local l, r, b, t
    for i = 0, 4 do
        local f = frames[i == 0 and "partyself" or ("party" .. i)]
        local okV, vis = false, false
        if f then okV, vis = pcall(f.IsVisible, f) end
        if okV and vis then
            if over then
                local ok, o = pcall(MouseIsOver, f)
                if ok and o == true then return true end
            else
                local fl, fr, fb, ft = Rect(f)
                if fl then
                    l, r = l and math.min(l, fl) or fl, r and math.max(r, fr) or fr
                    b, t = b and math.min(b, fb) or fb, t and math.max(t, ft) or ft
                end
            end
        end
    end
    if over then local ok, o = pcall(MouseIsOver, tf) return ok and o == true end
    if not l then return Rect(tf) end
    return l, r, b, t
end
ns.GRID_STEPS = { 4, 8, 12, 16, 24, 32, 48, 64, 96, 128 }
function ns.NudgeFrame(fr, dx, dy)
    if db.locked or InCombatLockdown() or not fr then return end
    if guide and guide:IsShown() then return end -- mid-drag: the drop saves the spot
    local key = fr == partyContainer and "party" or fr == raidAnchor and "raid" or fr.cfg and fr.cfg.key
    local save = type(fr.saoNudgeSave) == "function" and fr.saoNudgeSave -- other modules opt in (e.g. action bars)
    local ok, point, rel, relPoint, x, y = pcall(fr.GetPoint, fr, 1)
    if not (ok and (key or save) and point and x and y) or (rel and rel ~= UIParent) or IsSecret(x) or IsSecret(y) then return end
    local ratio = fr:GetEffectiveScale() / UIParent:GetEffectiveScale()
    fr:ClearAllPoints()
    fr:SetPoint(point, UIParent, relPoint, x + dx / ratio, y + dy / ratio)
    if save then pcall(save, fr) else SavePoint(fr, key) end
    return true
end

-- hit: the frame that was clicked (it can sit outside `fr`: a party frame below the first
-- panel, the target-of-target, an action bar's drag handle); clicks on it keep the selection.
function ns.SelectFrame(fr, keepBlock, hit)
    if fr then
        fr = fr.cfg and (fr.cfg.party and partyContainer or fr.cfg.tot and frames.target) or fr
        local key = fr == partyContainer and "party" or fr == raidAnchor and "raid" or fr.cfg and fr.cfg.key
        local ours = fr == partyContainer or fr == raidAnchor or (fr == ns.playerCastFrame and key) or (key and frames[key] == fr)
            or type(fr.saoNudgeSave) == "function"
        if db.locked or InCombatLockdown() or not ours then fr = nil end
    end
    if not sel then
        if not fr then return end
        sel = CreateFrame("Frame", "SAOFrames_SnapSelect", UIParent)
        sel:SetAllPoints(UIParent)
        sel:SetFrameStrata("TOOLTIP")
        sel:EnableMouse(false)
        sel:EnableKeyboard(false)
        local box = CreateFrame("Frame", nil, sel)
        box:EnableMouse(false)
        for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
                                { "TOPLEFT", "BOTTOMLEFT", true }, { "TOPRIGHT", "BOTTOMRIGHT", true } }) do
            local tx = box:CreateTexture(nil, "OVERLAY")
            tx:SetColorTexture(0.45, 0.9, 1, 0.6)
            tx:SetPoint(side[1]); tx:SetPoint(side[2])
            if side[3] then tx:SetWidth(1) else tx:SetHeight(1) end
        end
        sel.box = box
        sel.readout = sel:CreateFontString(nil, "OVERLAY")
        SetFont(sel.readout, 10)
        sel:SetScript("OnUpdate", function(self)
            local tf = self.target
            if db.locked or InCombatLockdown() or not tf then ns.SelectFrame(nil) return end
            local okV, vis = pcall(tf.IsVisible, tf)
            if not (okV and vis) then ns.SelectFrame(nil) return end -- hidden: stop taking the arrows
            local l, r, b, t = SelRect(tf)
            if not l or (guide and guide:IsShown()) then -- dragging: the guide shows it
                self.box:Hide(); self.readout:Hide()
                self.cl = nil
                return
            end
            -- unchanged since the last frame: nothing to re-anchor
            if l == self.cl and r == self.cr and b == self.cb and t == self.ct then return end
            self.cl, self.cr, self.cb, self.ct = l, r, b, t
            self.box:ClearAllPoints()
            self.box:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l - 1, t + 1)
            self.box:SetSize(r - l + 2, t - b + 2)
            self.box:Show()
            PlaceReadout(self.readout, l, t, r - l, t - b)
        end)
        sel:SetScript("OnKeyDown", function(self, key)
            if InCombatLockdown() then pcall(self.EnableKeyboard, self, false) return end
            local dx = key == "LEFT" and -1 or key == "RIGHT" and 1 or 0
            local dy = key == "DOWN" and -1 or key == "UP" and 1 or 0
            local mine = (dx ~= 0 or dy ~= 0) and self.target ~= nil and not IsControlKeyDown() and not IsAltKeyDown()
            local esc = key == "ESCAPE"
            local used = esc
            if mine then
                local step = IsShiftKeyDown() and 10 or 1
                local ok, moved = pcall(ns.NudgeFrame, self.target, dx * step, dy * step)
                if not ok then LogError("nudge: " .. tostring(moved)) end
                used = ok and moved == true
            end
            self:SetPropagateKeyboardInput(not used) -- everything else reaches the keybinds
            if esc then
                ns.SelectFrame(nil, true) -- Esc: deselect only (the next Esc opens the game menu as usual)
            end
        end)
        sel:SetScript("OnKeyUp", function(self)
            if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
        end)
        sel:EnableMouse(false) -- (never mouse-enabled: it covers the whole screen)
        -- a click anywhere else ends the selection, so the arrows go back to the game; clicks
        -- on the frame (or what selected it), the SNAP button and its - / +, or the settings
        -- window keep it (so "change the grid size, then nudge" works)
        sel:RegisterEvent("GLOBAL_MOUSE_DOWN")
        sel:SetScript("OnEvent", function(self)
            local tf = self.target
            if not tf then return end
            if SelRect(tf, true) then return end
            local sb = _G.SAOFrames_SnapToggle
            for _, f in ipairs({ self.hit or false, sb or false, sb and sb.minus or false, sb and sb.plus or false,
                                 _G.SAOFramesOptions or false }) do
                if f then
                    local okV, vis = pcall(f.IsVisible, f)
                    local ok, over = pcall(MouseIsOver, f)
                    if okV and vis and ok and over == true then return end
                end
            end
            if type(tf.saoHitFrames) == "table" then
                for _, f in ipairs(tf.saoHitFrames) do
                    local ok, over = pcall(MouseIsOver, f)
                    if ok and over == true then return end
                end
            end
            ns.SelectFrame(nil)
        end)
    end
    if hit or fr ~= sel.target then sel.hit = fr and hit or nil end -- (a drag re-selects without one)
    if fr ~= sel.target then sel.cl = nil end
    sel.target = fr
    local on = fr ~= nil and sel.SetPropagateKeyboardInput ~= nil
    -- keepBlock: Esc's own handler is deselecting; leave propagation off for that key press
    if not keepBlock and not InCombatLockdown() and sel.SetPropagateKeyboardInput then pcall(sel.SetPropagateKeyboardInput, sel, true) end
    pcall(sel.EnableKeyboard, sel, on)
    sel:SetShown(on)
end

-- On-screen "SNAP ON · 16" toggle while frames are unlocked, with - / + for the grid size.
local snapBtn
function ns.UpdateSnapButton()
    if not snapBtn then
        if db.locked then return end
        local function Skin(b, w)
            b:SetSize(w, 26)
            local bg = b:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(0.06, 0.07, 0.09, 0.85)
            b.edge = b:CreateTexture(nil, "BORDER")
            b.edge:SetPoint("TOPLEFT", -1, 1); b.edge:SetPoint("BOTTOMRIGHT", 1, -1)
            b.edge:SetColorTexture(0.85, 0.9, 1, 0.6)
            bg:SetDrawLayer("BACKGROUND", 1)
            b.edge:SetDrawLayer("BACKGROUND", 0)
            b:RegisterForClicks("LeftButtonUp")
            b:SetScript("OnLeave", function(self)
                self.edge:SetColorTexture(0.85, 0.9, 1, 0.6)
                if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
            end)
        end
        snapBtn = CreateFrame("Button", "SAOFrames_SnapToggle", UIParent)
        Skin(snapBtn, 150)
        snapBtn:SetPoint("TOP", UIParent, "TOP", 0, -64)
        snapBtn:SetFrameStrata("DIALOG")
        -- "SNAP ON", a dot, then the grid size (the dot is a texture: fonts may lack a glyph)
        snapBtn.dot = snapBtn:CreateTexture(nil, "OVERLAY")
        snapBtn.dot:SetSize(3, 3)
        snapBtn.dot:SetPoint("CENTER", snapBtn, "CENTER", 22, 0)
        snapBtn.text = snapBtn:CreateFontString(nil, "OVERLAY")
        SetFont(snapBtn.text, 12, true)
        snapBtn.text:SetPoint("RIGHT", snapBtn.dot, "LEFT", -6, 0)
        snapBtn.size = snapBtn:CreateFontString(nil, "OVERLAY")
        SetFont(snapBtn.size, 12, true)
        snapBtn.size:SetPoint("LEFT", snapBtn.dot, "RIGHT", 6, 0)
        snapBtn:SetScript("OnClick", function()
            db.snap = not db.snap
            ns.UpdateSnapButton()
            if ns.OptionsRefresh then pcall(ns.OptionsRefresh) end -- settings' Snap switch
        end)
        snapBtn:SetScript("OnEnter", function(self)
            self.edge:SetColorTexture(1, 1, 1, 0.95)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine("Snap to grid / other frames")
            GameTooltip:AddLine("- / +: grid size. Hold Alt while dragging to place freely.", 1, 1, 1, true)
            GameTooltip:AddLine("Click or drag a frame, then use the arrow keys to nudge it (Shift: 10, Esc: deselect).", 1, 1, 1, true)
            GameTooltip:AddLine("x / y: the frame's center, from the screen center.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        -- grid size steps (shared with the settings stepper)
        local function Step(dir)
            local steps, cur, nxt = ns.GRID_STEPS, db.gridSize, nil
            for i = dir > 0 and 1 or #steps, dir > 0 and #steps or 1, dir do
                if (dir > 0 and steps[i] > cur) or (dir < 0 and steps[i] < cur) then nxt = steps[i] break end
            end
            if not nxt then return end
            db.gridSize = nxt
            UpdateGrid() -- redraws the grid and this button
            if ns.OptionsRefresh then pcall(ns.OptionsRefresh) end
        end
        for _, dir in ipairs({ -1, 1 }) do
            local b = CreateFrame("Button", nil, snapBtn)
            Skin(b, 26)
            if dir < 0 then b:SetPoint("RIGHT", snapBtn, "LEFT", -4, 0) else b:SetPoint("LEFT", snapBtn, "RIGHT", 4, 0) end
            local fs = b:CreateFontString(nil, "OVERLAY")
            SetFont(fs, 14, true)
            fs:SetPoint("CENTER")
            fs:SetText(dir < 0 and "-" or "+")
            fs:SetTextColor(0.85, 0.9, 1)
            b:SetScript("OnClick", function() Step(dir) end)
            if dir < 0 then snapBtn.minus = b else snapBtn.plus = b end -- (clicks here keep the selection)
            b:SetScript("OnEnter", function(self)
                self.edge:SetColorTexture(1, 1, 1, 0.95)
                GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
                GameTooltip:AddLine(dir < 0 and "Finer grid" or "Coarser grid")
                GameTooltip:Show()
            end)
        end
    end
    snapBtn.text:SetText(db.snap and "SNAP ON" or "SNAP OFF")
    snapBtn.size:SetText(tostring(db.gridSize))
    if db.snap then
        snapBtn.text:SetTextColor(0.55, 0.9, 1); snapBtn.size:SetTextColor(0.55, 0.9, 1)
        snapBtn.dot:SetColorTexture(0.55, 0.9, 1, 0.9)
    else
        snapBtn.text:SetTextColor(0.75, 0.75, 0.78); snapBtn.size:SetTextColor(0.75, 0.75, 0.78)
        snapBtn.dot:SetColorTexture(0.75, 0.75, 0.78, 0.9)
    end
    snapBtn:SetShown(not db.locked)
end

end -- grid block

local function StartDrag(self)
    if db.locked or InCombatLockdown() then return end
    local mover = self.cfg and (self.cfg.party and partyContainer or self.cfg.tot and frames.target) or self
    mover:StartMoving()
    self.dragging = mover
    ns.SnapPreview(mover)
end

local function StopDrag(self)
    local mover = self.dragging
    if not mover then return end
    local g = _G.SAOFrames_SnapGhost
    if g then g:Hide() end
    if InCombatLockdown() and (not mover.IsProtected or mover:IsProtected()) then
        self.dragging = nil
        return
    end
    mover:StopMovingOrSizing()
    mover:SetUserPlaced(false)
    if db.snap then SnapToGrid(mover) end
    local key = mover == partyContainer and "party" or mover == raidAnchor and "raid" or mover.cfg.key
    SavePoint(mover, key)
    self.dragging = nil
end

ns.PLAYER_CAST_POINT = { "BOTTOM", "BOTTOM", 0, 210, ui = true }
-- Space between party frames (frame units): wider while pet bars (db.partyPets) hang under
-- each frame - 2 px gap + 20 px pet bar + 4 px before the next frame.
function ns.PartyGap() return db.partyPets == true and 26 or 10 end
-- Party hit boxes: with the background panel off, most of each 436x62 button is see-through,
-- so shrink the clickable part to the name + health bar + power bar band (frame units):
--   left   = the name column's left edge: it ends 23 px before the bar (role icon) and is BAR_X-35 wide -> 12
--   right  = past the class chip (bar end - 3 + 24 px) -> PANEL_W - 405 = 31 (ready-check icon isn't clickable)
--   top    = 2 px above the bar (BAR_Y = -8) -> 6
--   bottom = the bar's / power bar's bottom edge (8 + 36 = 44) -> 62 - 44 = 18 (the "LV" text line is left out)
-- Panel on: the whole box is visible, so it all stays clickable. Secure buttons: out of combat only.
function ns.ApplyPartyHitRects()
    if InCombatLockdown() then ns.hitRectsPending = true return end
    ns.hitRectsPending = nil
    local l = (BAR_X - 23) - (BAR_X - 35)
    local r = PANEL_W - (BAR_X + BAR_W - 3 + 24)
    local t, b = -BAR_Y - 2, PANEL_H - (-BAR_Y + BAR_H)
    for _, key in ipairs({ "partyself", "party1", "party2", "party3", "party4" }) do
        local f = frames[key]
        if f then
            if db.background then pcall(f.SetHitRectInsets, f, 0, 0, 0, 0)
            else pcall(f.SetHitRectInsets, f, l, r, t, b) end
        end
    end
end

local function Layout()
    if ns.playerCastFrame then
        ns.playerCastFrame:SetScale(db.scale)
        ApplyPoint(ns.playerCastFrame, "playercast", ns.PLAYER_CAST_POINT)
    end
    partyContainer:SetScale(db.scale * PARTY_SCALE)
    ApplyPoint(partyContainer, "party", PARTY_POINT)
    raidAnchor:SetScale(db.raidScale)
    ApplyPoint(raidAnchor, "raid", RAID_POINT)
    for _, h in ipairs(raidHeaders) do h:SetScale(db.raidScale) end
    if ns.raidPetHeader then ns.raidPetHeader:SetScale(db.raidScale) end
    for _, cfg in ipairs(UNITS) do
        local f = frames[cfg.key]
        if cfg.party then
            f:ClearAllPoints()
            if cfg.party == 1 then
                ns.AnchorPartyTop()
            else
                f:SetPoint("TOPLEFT", frames["party" .. (cfg.party - 1)], "BOTTOMLEFT", 0, -ns.PartyGap())
            end
        elseif cfg.tot then
            -- Above the target (over its cast bar), lined up with the bar's left edge, so
            -- the target's buffs/debuffs sit right under the target with no gap.
            -- (Offsets are in this frame's own scale, relative to the target's.)
            local rel = cfg.scale / frames.target.cfg.scale
            f:SetScale(db.scale * cfg.scale)
            f:ClearAllPoints()
            f:SetPoint("BOTTOMLEFT", frames.target.bar, "TOPLEFT", -4 / rel, 34 / rel)
        else
            f:SetScale(db.scale * cfg.scale)
            ApplyPoint(f, cfg.key, cfg.point)
        end
    end
    ns.ApplyPartyHitRects()
end

-- Unlocked = show target/party (player data stands in) and the raid placeholder.
local function ApplyBackground()
    for _, f in pairs(frames) do
        for _, t in ipairs(f.panel) do t:SetShown(db.background) end
    end
    for _, b in pairs(ns.partyPetButtons or {}) do
        for _, t in ipairs(b.panel) do t:SetShown(db.background) end
    end
    ns.ApplyPartyHitRects()
end

local function ApplyLock()
    for _, cfg in ipairs(UNITS) do
        local f = frames[cfg.key]
        f.mover:SetShown(not db.locked)
        -- drag only while unlocked: on locked frames a drag could swallow a click
        -- (e.g. a Clique click-cast with a slight mouse move)
        if db.locked then pcall(f.RegisterForDrag, f) else pcall(f.RegisterForDrag, f, "LeftButton") end
        if cfg.unit ~= "player" then
            if db.locked then
                f.preview = false
                RegisterUnitWatch(f)
            else
                UnregisterUnitWatch(f)
                f.preview = true
                f:SetAlpha(1)
                f:Show()
            end
        end
    end
    if db.locked then
        RegisterAttributeDriver(partyContainer, "state-visibility", "[group:raid] hide; show")
    else
        UnregisterAttributeDriver(partyContainer, "state-visibility")
        partyContainer:Show()
    end
    raidAnchor:EnableMouse(not db.locked)
    for _, r in ipairs(raidAnchor.placeholder) do r:SetShown(not db.locked) end
    -- While unlocked, let drags on the raid block reach the placeholder underneath.
    for _, h in ipairs(raidHeaders) do h:SetAlpha(db.locked and 1 or 0.3) end
    if ns.raidPetHeader then ns.raidPetHeader:SetAlpha(db.locked and 1 or 0.3) end
    for _, b in ipairs(raidButtons) do b:EnableMouse(db.locked) end -- (raid pet buttons too)
    for _, b in pairs(ns.partyPetButtons or {}) do b:EnableMouse(db.locked) end -- drags reach the party column
    UpdateGrid()
    if ns.MeterSetLocked then pcall(ns.MeterSetLocked, db.locked) end
    if ns.PlayerCastSetLocked then pcall(ns.PlayerCastSetLocked, db.locked) end
    if ns.ApplyPartySelf then
        local ok, err = pcall(ns.ApplyPartySelf)
        if not ok then LogError("party self: " .. tostring(err)) end
    end
    if ns.FlightSetLocked then pcall(ns.FlightSetLocked, db.locked) end
    if ns.StanceSetLocked then pcall(ns.StanceSetLocked, db.locked) end
    if ns.BarsSetLocked then pcall(ns.BarsSetLocked, db.locked) end
    if ns.SocialSetLocked then pcall(ns.SocialSetLocked, db.locked) end
    if ns.LootSetLocked then pcall(ns.LootSetLocked, db.locked) end
    UpdateAll()
end

-- Party column top: your own frame (db.partySelf) first, then party1..4 under it.
-- Secure buttons: anchors only change out of combat (callers: Layout, ns.ApplyPartySelf).
function ns.AnchorPartyTop()
    local p1, me = frames.party1, db.partySelf == true and frames.partyself
    if not p1 or InCombatLockdown() then return end
    p1:ClearAllPoints()
    if me then
        me:ClearAllPoints()
        me:SetPoint("TOPLEFT", partyContainer, "TOPLEFT")
        p1:SetPoint("TOPLEFT", me, "BOTTOMLEFT", 0, -ns.PartyGap())
    else
        p1:SetPoint("TOPLEFT", partyContainer, "TOPLEFT")
    end
end

-- Yourself at the top of the party column (db.partySelf, /sao partyself): a party-style SAO
-- frame for "player" inside the party container (so it moves, scales and hides in raids
-- with the column). Created on first use; shown by a state driver only while in a party.
-- Secure frame: out of combat only (deferred to PLAYER_REGEN_ENABLED otherwise).
function ns.ApplyPartySelf()
    if not partyContainer then return end
    if InCombatLockdown() then ns.partySelfPending = true return end
    ns.partySelfPending = nil
    local f = frames.partyself
    if db.partySelf == true then
        if not f then
            f = CreateUnitFrame({ key = "partyself", unit = "player", party = 0 }, partyContainer)
            f.noCachePrune = true -- the player frame owns the "player" icon cache
            f:SetScript("OnDragStart", StartDrag) -- cfg.party: drags move the whole party column
            f:SetScript("OnDragStop", StopDrag)
            f.mover:SetScript("OnDragStart", function() StartDrag(f) end)
            f.mover:SetScript("OnDragStop", function() StopDrag(f) end)
            f.mover:HookScript("OnMouseDown", function(self) ns.SelectFrame(f, nil, self) end) -- arrow-key nudging
            for _, t in ipairs(f.panel) do t:SetShown(db.background) end
            f:Hide()
        else
            RegisterUnitEvents(f) -- (dropped while turned off)
        end
        f.mover:SetShown(not db.locked)
        if db.locked then pcall(f.RegisterForDrag, f) else pcall(f.RegisterForDrag, f, "LeftButton") end
        if db.locked then
            f.preview = false
            RegisterStateDriver(f, "visibility", "[group:raid] hide; [group:party] show; hide")
        else
            UnregisterStateDriver(f, "visibility")
            f.preview = true
            f:SetAlpha(1)
            f:Show()
        end
    elseif f then
        UnregisterStateDriver(f, "visibility")
        f:Hide()
        f:UnregisterAllEvents()
    end
    ns.AnchorPartyTop()
    ns.ApplyPartyHitRects()
    if ns.ApplyPartyPets then -- your pet's bar follows the partyself frame
        local ok, err = pcall(ns.ApplyPartyPets)
        if not ok then LogError("party pets: " .. tostring(err)) end
    end
end

---------------------------------------------------------------------------
-- Pet frames (db.partyPets / db.raidPets). Compact SAO bars (name + angled health bar,
-- raid-button style) on secure unit buttons, so clicks target / open the menu and Clique
-- bindings work. No main-chunk locals here (the chunk is near Lua's 200-local limit):
-- everything hangs off ns. Secure frames: built, shown, hidden and moved out of combat
-- only (ns.partyPetsPending / ns.raidPetsPending are applied on PLAYER_REGEN_ENABLED).
---------------------------------------------------------------------------

-- Shared look. raid = two rows (name + % on top, bar below) for the raid pet header;
-- party = one row (name, bar at ~60% of the party bar's width, % after it).
function ns.StylePetButton(b, raid)
    b.kind, b.compact, b.isPet = "group", true, true
    AddPanel(b)
    b.name = b:CreateFontString(nil, "OVERLAY")
    b.name:SetWordWrap(false)
    b.hp = b:CreateFontString(nil, "OVERLAY")
    if raid then
        local w = b:GetWidth()
        if IsSecret(w) or type(w) ~= "number" or w < 60 then w = 120 end
        AddBar(b, 4, -16, w - 12, 12, "RaidBar")
        SetFont(b.name, 10, true)
        b.name:SetPoint("TOPLEFT", 4, -3)
        b.name:SetWidth(w - 40)
        b.name:SetJustifyH("LEFT")
        SetFont(b.hp, 10)
        b.hp:SetPoint("TOPRIGHT", -6, -4)
        b.hp:SetJustifyH("RIGHT")
    else
        AddBar(b, 84, -2, math.floor(BAR_W * 0.6), 16, "RaidBar")
        SetFont(b.name, 12, true)
        b.name:SetPoint("RIGHT", b.bar, "LEFT", -6, 0)
        b.name:SetWidth(78)
        b.name:SetJustifyH("RIGHT")
        SetFont(b.hp, 11)
        b.hp:SetPoint("LEFT", b.bar, "RIGHT", 4, 0)
        b.hp:SetJustifyH("LEFT")
        for _, t in ipairs(b.panel) do t:SetShown(db.background) end -- like the party frames
    end
    -- no class badge: a pet's "class" color means nothing
    b.badge:Hide(); b.badgeBorder:Hide()
    AddTooltip(b)
    b:SetScript("OnEvent", ns.SafeOnEvent)
    b:HookScript("OnShow", UpdateFrame)
    ns.RegisterClickCast(b) -- Clique etc.
end

-- Party pets: one fixed button per owner, a child of the owner's frame (so it moves,
-- scales and hides with it: the party column hides in raids, partyself hides solo).
-- i = 0: your own pet under the partyself frame; 1-4: partypet1-4 under party1-4.
-- Shown by RegisterUnitWatch only while that pet exists (no fake previews while unlocked).
function ns.CreatePartyPet(i, owner)
    local unit = i == 0 and "pet" or ("partypet" .. i)
    local b = CreateFrame("Button", "SAOFrames_PartyPet" .. i, owner, "SecureUnitButtonTemplate")
    b.unit, b.ownerUnit = unit, i == 0 and "player" or ("party" .. i)
    b:SetSize(84 + math.floor(BAR_W * 0.6) + 40, 20)
    b:SetHitRectInsets(60, 0, 0, 0) -- empty left edge (right-aligned short names) lets clicks through
    -- right under the owner's LV line, the bar lined up with the owner's health bar
    b:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", BAR_X - 84, -2)
    if b.SetIgnoreParentAlpha then b:SetIgnoreParentAlpha(true) end -- own range fade, not the owner's
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("unit", unit)
    b:SetAttribute("*type1", "target")
    b:SetAttribute("*type2", "togglemenu")
    ns.StylePetButton(b, false)
    b:Hide()
    ns.partyPetButtons[i] = b
    return b
end

function ns.ApplyPartyPets()
    if not partyContainer or not frames.party1 then return end
    if InCombatLockdown() then ns.partyPetsPending = true return end
    ns.partyPetsPending = nil
    ns.partyPetButtons = ns.partyPetButtons or {}
    local on = db.partyPets == true
    for i = 0, 4 do
        local owner = i == 0 and frames.partyself or frames["party" .. i]
        local want = on and owner ~= nil and (i > 0 or db.partySelf == true)
        local b = ns.partyPetButtons[i]
        if want and not b then b = ns.CreatePartyPet(i, owner) end
        if b then
            if want then
                RegisterUnitEvents(b)
                b:RegisterUnitEvent("UNIT_PET", b.ownerUnit) -- pet summoned / dismissed / swapped
                for _, t in ipairs(b.panel) do t:SetShown(db.background) end
                RegisterUnitWatch(b)
            else
                UnregisterUnitWatch(b)
                b:Hide()
                b:UnregisterAllEvents()
            end
        end
    end
    -- party column spacing: room for the pet bars while they're on
    for i = 2, 4 do
        local f, above = frames["party" .. i], frames["party" .. (i - 1)]
        if f and above then
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -ns.PartyGap())
        end
    end
    ns.AnchorPartyTop()
end

-- Raid pets: a SecureGroupPetHeaderTemplate header to the right of the raid groups,
-- columns of 8 going right. Its buttons join raidButtons (range fade, threat glow,
-- mouse off while unlocked, UpdateAll).
ns.RAID_PET_W, ns.RAID_PET_H = 120, 30

function ns.InitRaidPetButton(b)
    if not b or b.isPet then return end
    if not InCombatLockdown() then
        b:RegisterForClicks("AnyUp")
        b:EnableMouse(db.locked) -- unlocked: drags reach the raid placeholder
    end
    ns.StylePetButton(b, true)
    b:HookScript("OnAttributeChanged", function(self, name, value)
        if name ~= "unit" or value == self.unit then return end
        self.unit = value
        RegisterUnitEvents(self)
        if value then UpdateFrame(self) end
    end)
    b.unit = b:GetAttribute("unit")
    RegisterUnitEvents(b)
    raidButtons[#raidButtons + 1] = b
    ns.raidPetButtons[#ns.raidPetButtons + 1] = b
end

function ns.CreateRaidPets()
    if not raidAnchor or InCombatLockdown() then return end
    ns.raidPetButtons = ns.raidPetButtons or {}
    local ok, h = pcall(CreateFrame, "Frame", "SAOFrames_RaidPets", UIParent, "SecureGroupPetHeaderTemplate")
    if not ok or not h then
        LogError("raid pets: SecureGroupPetHeaderTemplate unavailable (" .. tostring(h) .. ")")
        return
    end
    h:SetScale(db.raidScale)
    h:SetPoint("TOPLEFT", raidAnchor, "TOPRIGHT", RAID_GAP * 2, 0)
    h.InitButton = function(_, name) ns.InitRaidPetButton(_G[name]) end
    -- initialConfigFunction before template, so the first child is always configured.
    h:SetAttribute("initialConfigFunction", ([[
        self:SetWidth(%d)
        self:SetHeight(%d)
        self:SetAttribute("*type1", "target")
        self:SetAttribute("*type2", "togglemenu")
        self:RegisterForClicks("AnyUp")
        self:GetParent():CallMethod("InitButton", self:GetName())
    ]]):format(ns.RAID_PET_W, ns.RAID_PET_H))
    h:SetAttribute("groupFilter", "1,2,3,4,5,6,7,8") -- owners in any group
    h:SetAttribute("showRaid", true)
    h:SetAttribute("showParty", false)
    h:SetAttribute("showPlayer", true)
    h:SetAttribute("point", "TOP")
    h:SetAttribute("yOffset", -RAID_GAP)
    h:SetAttribute("columnAnchorPoint", "LEFT")
    h:SetAttribute("columnSpacing", RAID_GAP)
    h:SetAttribute("unitsPerColumn", 8)
    h:SetAttribute("maxColumns", 5)
    h:SetAttribute("template", "SecureUnitButtonTemplate")
    -- Pre-spawn 16 buttons now (out of combat); more are added by the header if needed.
    h:SetAttribute("startingIndex", -15)
    h:Show()
    h:SetAttribute("startingIndex", 1)
    ns.raidPetHeader = h
    return h
end

function ns.ApplyRaidPets()
    if not raidAnchor then return end
    if InCombatLockdown() then ns.raidPetsPending = true return end
    ns.raidPetsPending = nil
    local h = ns.raidPetHeader
    if db.raidPets == true then
        if not h then
            h = ns.CreateRaidPets()
            if not h then return end
        else
            for _, b in ipairs(ns.raidPetButtons) do RegisterUnitEvents(b) end -- (dropped while off)
        end
        h:SetScale(db.raidScale)
        h:SetAlpha(db.locked and 1 or 0.3)
        RegisterAttributeDriver(h, "state-visibility", "[group:raid] show; hide")
    elseif h then
        UnregisterAttributeDriver(h, "state-visibility")
        h:Hide() -- its buttons hide with it
        for _, b in ipairs(ns.raidPetButtons) do b:UnregisterAllEvents() end
    end
end

---------------------------------------------------------------------------
-- Blizzard frames
---------------------------------------------------------------------------

local hiddenParent = CreateFrame("Frame")
hiddenParent:Hide()

-- Blizzard's raid-tools pull-out (CompactRaidFrameManager: raid markers, ready check,
-- role check) is hidden separately, controlled by db.hideRaidTools.
local BLIZZ_UNIT = { "PlayerFrame", "TargetFrame", "FocusFrame", "PartyFrame" }
local BLIZZ_COMPACT = { "CompactPartyFrame", "CompactRaidFrameContainer" }

local function HideBlizzard()
    if InCombatLockdown() then return end
    if db.hideRaidTools then
        local mgr = _G.CompactRaidFrameManager
        if mgr and mgr:GetParent() ~= hiddenParent then
            -- some FrameXML parents the raid container to the manager: keep it when the user
            -- wants Blizzard's raid frames (only the tools tab is to be hidden)
            local box = _G.CompactRaidFrameContainer
            if not db.hideBlizzard and box and box:GetParent() == mgr then pcall(box.SetParent, box, UIParent) end
            pcall(mgr.SetParent, mgr, hiddenParent)
        end
    end
    if not db.hideBlizzard then return end
    for _, name in ipairs(BLIZZ_UNIT) do
        local fr = _G[name]
        if fr and fr:GetParent() ~= hiddenParent then pcall(fr.SetParent, fr, hiddenParent) end
    end
    -- Give back what SAO has no replacement for, which hid along with its parent unit frame:
    -- the pet frame and the class-resource bars (combo points, holy power, runes, totems...).
    -- Moved only while they sit under hiddenParent (so this is idempotent); names the client
    -- lacks are skipped. They keep Blizzard's anchors (the hidden frames keep their positions).
    for _, name in ipairs({ "PetFrame", "PlayerFrameBottomManagedFramesContainer", "TotemFrame", "ComboFrame",
        "ComboPointPlayerFrame", "RuneFrame", "PaladinPowerBarFrame", "MonkHarmonyBarFrame", "WarlockPowerFrame",
        "MageArcaneChargesFrame", "EssencePlayerFrame" }) do
        local fr = _G[name]
        local p = fr and fr.GetParent and fr:GetParent()
        -- Single class bars only when they hang directly off PlayerFrame / TargetFrame
        -- (on retail they live in the managed container and must stay there).
        local always = name == "PetFrame" or name == "PlayerFrameBottomManagedFramesContainer"
        if p and (always or p == _G.PlayerFrame or p == _G.TargetFrame) then
            local q, depth = p, 0
            while q and q ~= hiddenParent and depth < 8 do q, depth = q:GetParent(), depth + 1 end
            if q == hiddenParent then pcall(fr.SetParent, fr, UIParent) end
        end
    end
    -- Compact frames are hidden and silenced so they stop updating in the background.
    for _, name in ipairs(BLIZZ_COMPACT) do
        local fr = _G[name]
        if fr and fr:GetParent() ~= hiddenParent then
            pcall(fr.UnregisterAllEvents, fr)
            pcall(fr.SetParent, fr, hiddenParent)
        end
    end
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local function Help()
    Print("type /sao on its own to open the options window. Commands:")
    print("  /sao unlock  - show all frames and drag them into place")
    print("  /sao lock    - lock frames")
    print("  /sao scale <0.5-2>      - player/target/party size (now " .. db.scale .. ")")
    print("  /sao raidscale <0.4-2>  - raid frame size (now " .. db.raidScale .. ")")
    print("  /sao friendly     - friendly player health bars (now " .. (db.friendlyPlates and "on" or "off") .. ")")
    print("  /sao friendlynpcs - friendly NPC health bars (now " .. (db.friendlyNPCs and "on" or "off") .. ")")
    print("  /sao font on|off - SAO-style font from Fonts\\SAOUI.ttf (now " .. (ns.fontPath and "in use" or db.saoFont and "on, file not found" or "off") .. ", reloads)")
    print("  /sao meter   - show/hide the SAO damage & heal meter (meterreset, meterdebug)")
    print("  /sao chat    - SAO-styled chat windows on/off")
    print("  /sao social  - open the SAO social menu (socialtoggle turns the button on/off)")
    print("  /sao loot    - SAO need/greed/pass roll windows on/off (loottest shows a preview)")
    print("  /sao lootwindow / trade / merchant / quest - SAO loot, trade and vendor windows on/off (lootwindowtest / tradetest preview)")
    print("  /sao plates  - toggle SAO nameplates (now " .. (db.nameplates and "on" or "off") .. ", reloads)")
    print("  /sao smooth  - animate bar changes (now " .. (db.smooth and "on" or "off") .. ")")
    print("  /sao levels  - color enemy levels gray/green/white/orange/red by difficulty (now " .. (db.levelColors and "on" or "off") .. ")")
    print("  /sao heals   - show incoming heals on health bars (now " .. (db.healPredict and "on" or "off") .. ")")
    print("  /sao absorbs - show shields (absorbs) on health bars (now " .. (db.absorbs and "on" or "off") .. ")")
    print("  /sao guilds  - <Guild> under player names (now " .. (db.guildNames ~= false and "on" or "off") .. ");  /sao restz - floating Z's while resting")
    print("  /sao leader  - crown on the group leader, flag on raid assistants (now " .. (db.leaderIcon ~= false and "on" or "off") .. ")")
    print("  /sao elite   - gold/silver/red borders on elite, rare and boss enemies (now " .. (db.eliteBorders and "on" or "off") .. ")")
    print("  /sao threatbars  - color enemy health bars by threat in combat (now " .. (db.threatBars and "on" or "off") .. ")")
    print("  /sao dungeonplates - dungeon friendly plates: class colours, no realm names (now " .. (db.dungeonFriendlyStyle ~= false and "on" or "off") .. ")")
    print("  /sao clickthrough - friendly nameplates ignore clicks (now " .. (db.friendlyClickThrough ~= false and "on" or "off") .. ")")
    print("  /sao mouse       - show which frame is under the cursor (if a click doesn't go through)")
    print("  /sao under       - everything under the cursor: focus, clickable frames, nameplate hit box")
    print("  /sao clicks      - what each of your last clicks landed on")
    print("  /sao blockers    - list invisible frames that catch clicks (all = full list, fix = clear them)")
    print("  /sao changelog   - what's new in this version")
    print("  /sao flight      - timer bar while on a flight path (now " .. (db.flightTimer ~= false and "on" or "off") .. ")")
    print("  /sao stance      - SAO stance / form bar (now " .. ((ns.IsStanceEnabled and ns.IsStanceEnabled()) and "on" or "off") .. ")")
    -- the saved switch only takes effect on /reload: say so when it differs from this session
    local barsOn = (ns.BarsIsEnabled and ns.BarsIsEnabled()) and true or false
    local barsPending = ns.BarsActive and ((ns.BarsActive() and true or false) ~= barsOn)
    print("  /sao bars        - SAO action bars on / off (" .. (barsOn and "on" or "off")
        .. (barsPending and " after /reload" or "; changes need /reload") .. "); bars fade / grid / reset")
    print("  /sao totems      - SAO totem bar with timers (now " .. ((ns.IsTotemEnabled and ns.IsTotemEnabled()) and "on" or "off") .. ")")
    print("  /sao whisper     - SAO popup when someone whispers you (now " .. (db.whisperPopup ~= false and "on" or "off") .. "); /sao whispertest previews it")
    print("  /sao minimap     - show / hide the minimap button (now " .. (db.minimapButton ~= false and "shown" or "hidden") .. ")")
    print("  /sao rarenotice  - \"Rare enemy detected\" notice when a rare appears (now " .. (db.rareNotice ~= false and "on" or "off") .. ")")
    print("  /sao raresound   - chime with the rare notice (now " .. (db.rareSound ~= false and "on" or "off") .. ")")
    print("  /sao casttime    - seconds-left counter on cast bars (now " .. (db.castTimer ~= false and "on" or "off") .. ")")
    print("  /sao castbar [sao|blizzard|none] - player cast bar: SAO's, Blizzard's or none; no word cycles (now " .. tostring(db.playerCastMode) .. ", needs /reload)")
    print("  /sao targetcast  - cast bar on the target frame (now " .. (db.targetCast ~= false and "on" or "off") .. ");  /sao focuscast - on the focus frame (now " .. (db.focusCast ~= false and "on" or "off") .. ")")
    print("  /sao faction     - Alliance/Horde crest on player target and focus (now " .. (db.factionIcon ~= false and "on" or "off") .. ");  /sao race - race name next to it (now " .. (db.raceText == true and "on" or "off") .. ")")
    print("  /sao raidself    - show yourself in the raid frames (now " .. (db.raidSelf ~= false and "on" or "off") .. ");  /sao partyself - yourself at the top of the party frames (now " .. (db.partySelf == true and "on" or "off") .. ")")
    print("  /sao partypets   - pet bars under the party frames (now " .. (db.partyPets == true and "on" or "off") .. ");  /sao raidpets - pet frames next to the raid groups (now " .. (db.raidPets == true and "on" or "off") .. ")")
    print("  /sao hplag       - measure the delay from a hit to the target's new health (20 s)")
    print("  /sao platemana   - slim power bar (mana/rage/energy) under enemy nameplates (now " .. (db.plateMana ~= false and "on" or "off") .. ")")
    print("  /sao targetred   - the target frame's bar is always red on enemies (now " .. (db.targetRed and "on" or "off") .. ")")
    print("  /sao threat  - toggle threat glow (now " .. (db.threat and "on" or "off") .. ")")
    print("  /sao tank    - threat role: auto / tank / dps (now " .. db.threatRole .. ")")
    print("  /sao bg  - toggle the dark panel behind player/target/party (now " .. (db.background and "on" or "off") .. ")")
    print("  /sao raidpower  - raid power bars for healers only or everyone (now " .. (db.raidPowerAll and "everyone" or "healers") .. ")")
    print("  /sao targetdebuffs  - enemy target: show only your debuffs or all (now " .. (db.targetOnlyMine and "yours" or "all") .. ")")
    print("  /sao raidtools  - show/hide Blizzard's raid tools tab (now " .. (db.hideRaidTools and "hidden" or "shown") .. ", reloads)")
    print("  /sao blizz   - toggle hiding Blizzard's unit and raid frames (now " .. (db.hideBlizzard and "hidden" or "shown") .. ", reloads)")
    print("  /sao grid    - show grid while unlocked (now " .. (db.grid and "on" or "off") .. ")")
    print("  /sao snap    - snap dropped frames to the grid (now " .. (db.snap and "on" or "off") .. ")")
    print("  /sao gridsize <4-128>  - grid spacing (now " .. db.gridSize .. ")")
    print("  /sao reset   - reset positions and scale (action bars: positions only)")
    print("  /sao errors  - list errors this addon has caused (clearerrors to reset)")
    print("  /sao debug   - report what the debuff scan sees (works in combat)")
end

---------------------------------------------------------------------------
-- Options window (/sao). The tabbed window itself lives in SAOOptions.lua
-- (ns.OptionsToggle / ns.OptionsRefresh / ns.OptionsShown); every control there
-- runs the matching /sao command, so the window and the slash commands agree.
---------------------------------------------------------------------------

local RefreshOptions, ToggleOptions -- defined in the options block below
do
local function Run(cmd) SlashCmdList.SAOFRAMES(cmd) end

StaticPopupDialogs["SAOFRAMES_CONFIRM"] = {
    text = "%s",
    button1 = YES, button2 = NO,
    OnAccept = function(_, data) Run(data) end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}
local function Confirm(text, cmd)
    StaticPopup_Show("SAOFRAMES_CONFIRM", text, nil, cmd)
end
ns.OptionsConfirm = Confirm -- used by SAOOptions.lua for "reloads UI" toggles

local function AddBorder(f, a)
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = f:CreateTexture(nil, "BORDER")
        t:SetColorTexture(0.88, 0.92, 0.96, a or 0.6)
        if side == "TOP" or side == "BOTTOM" then
            t:SetPoint(side .. "LEFT"); t:SetPoint(side .. "RIGHT"); t:SetHeight(1)
        else
            t:SetPoint("TOP" .. side); t:SetPoint("BOTTOM" .. side); t:SetWidth(1)
        end
    end
end

-- Flat SAO-style button (used by the Esc > Options > AddOns panel in Init).
ns.OptButton = function(parent, w, textFn, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, 22)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.12, 0.14, 0.18, 0.95)
    AddBorder(b)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.45, 0.8, 1, 0.2)
    b.label = b:CreateFontString(nil, "OVERLAY")
    SetFont(b.label, 11)
    b.label:SetPoint("CENTER")
    b.Refresh = function() b.label:SetText(type(textFn) == "function" and textFn() or textFn) end
    b:SetScript("OnClick", onClick)
    b.Refresh()
    return b
end

RefreshOptions = function()
    if not ns.OptionsRefresh then return end
    local ok, err = pcall(ns.OptionsRefresh)
    if not ok then LogError(err) end
end

ToggleOptions = function(forceShow)
    if not db then return end
    if ns.OptionsToggle then
        ns.OptionsToggle(forceShow)
    else
        Print("the settings window failed to load (see /sao errors). Commands:")
        Run("help")
    end
end

-- Minimap addon-compartment entry (see the .toc).
function SAOFrames_OnAddonCompartmentClick()
    ToggleOptions()
end
end -- options block

SLASH_SAOFRAMES1 = "/sao"
SLASH_SAOFRAMES2 = "/saoframes"
local function HandleCommand(msg)
    if not db then
        Print("still loading - it finishes when you leave combat.")
        return
    end
    local cmd, arg = strsplit(" ", strlower(strtrim(msg or "")), 2)
    -- commands that touch no protected frames work in combat too
    local combatOK = { [""] = true, help = true, debug = true, options = true, config = true,
        errors = true, meter = true, meterdebug = true, social = true, changelog = true, news = true,
        minimap = true, casttime = true, rarenotice = true, raresound = true, flight = true,
        mouse = true, clicks = true, blockers = true, under = true, hplag = true, smooth = true,
        whisper = true, whispertest = true,
        threat = true, clearerrors = true, meterreset = true, leader = true,
        faction = true, race = true, targetcast = true, focuscast = true } -- "blockers fix" is refused in combat below
    if not combatOK[cmd] and InCombatLockdown() then
        Print("can't change frames in combat.")
        return
    end
    local n = tonumber(arg)
    if cmd == "unlock" then
        db.locked = false; ApplyLock()
        Print("unlocked - drag frames with the left mouse button. /sao lock when done.")
    elseif cmd == "lock" then
        db.locked = true; ApplyLock(); Print("locked.")
    elseif cmd == "scale" then
        if n and n >= 0.5 and n <= 2 then
            db.scale = n; Layout(); Print("scale set to " .. n)
        else
            Print("scale must be between 0.5 and 2.")
        end
    elseif cmd == "raidscale" then
        if n and n >= 0.4 and n <= 2 then
            db.raidScale = n; Layout(); Print("raid scale set to " .. n)
        else
            Print("raid scale must be between 0.4 and 2.")
        end
    elseif cmd == "debug" then
        do
            local n, direct, alias, none = 0, 0, 0, 0
            for _, pl in pairs(plateByUnit) do
                n = n + 1
                local _, st = UnitDetailedThreatSituation("player", pl.unit)
                if IsSecret(st) or st ~= nil then direct = direct + 1
                elseif pl.threatAlias then alias = alias + 1 else none = none + 1 end
            end
            Print(("nameplates: %d shown; threat readable directly on %d, via target/focus on %d, not at all on %d"):format(n, direct, alias, none))
            local inInst, instKind = IsInInstance()
            Print(("nameplates the game refused to give addons this session: %d (last: %s); in instance: %s"):format(
                ns.forbiddenPlates or 0, tostring(ns.lastForbidden or "-"), inInst and tostring(instKind) or "no"))
            Print(("threat: role=%s, curves=%s, threat setting=%s"):format(IsTank() and "tank" or "non-tank",
                (C_CurveUtil and C_CurveUtil.CreateColorCurve) and "yes" or "NO", tostring(db.threat)))
            local shownN = 0
            for _, pl in pairs(plateByUnit) do
                if shownN < 6 then
                    shownN = shownN + 1
                    local sp = pl.spikes and pl.spikes[1]
                    print(("  %s: %s | arrows %s"):format(pl.unit, tostring(pl.threatWhy),
                        sp and (sp:IsShown() and "visible" or "hidden") or "missing"))
                end
            end
            local tf = frames.target
            if tf and tf:IsVisible() then
                local sp = tf.spikes and tf.spikes[1]
                print(("  target frame: %s | arrows %s"):format(tostring(tf.threatWhy),
                    sp and (sp:IsShown() and "visible" or "hidden") or "missing"))
            end
        end
        local active = frames.player and frames.player.auraHolders
        Print("aura containers (12.1+): " .. (active and "|cff7fff7fin use|r"
            or HAS_AURA_CONTAINER and "|cffffd070available but setup failed - using fallback (see /sao errors)|r"
            or "|cffff7070not available - using fallback|r"))
        if active then
            for _, key in ipairs({ "player", "target", "focus" }) do
                local fr = frames[key]
                for i, h in ipairs(fr and fr.auraHolders or {}) do
                    print(("  %s row %d (%s): unit=%s filter=%s shown=%s"):format(key, i, h.kind,
                        tostring(h.unit), tostring(h.filter), tostring(h:IsVisible())))
                end
            end
        end
        local CU = C_UnitAuras or {}
        local function has(fn) return fn and "y" or "n" end
        Print(("APIs: InstanceIDs=%s UnitAuras=%s ByIndex=%s ByInstanceID=%s Duration=%s DispelColor=%s Count=%s ForEachAura=%s"):format(
            has(CU.GetUnitAuraInstanceIDs), has(CU.GetUnitAuras), has(CU.GetAuraDataByIndex),
            has(CU.GetAuraDataByAuraInstanceID), has(CU.GetAuraDuration), has(CU.GetAuraDispelTypeColor),
            has(CU.GetAuraApplicationDisplayCount), has(AuraUtil and AuraUtil.ForEachAura)))
        if UnitExists("target") then
            for _, flt in ipairs({ "HARMFUL", "HARMFUL|PLAYER" }) do
                local list, d = ScanAuras("target", flt, 8)
                Print(("target raw scan %s: api=%s found=%d%s"):format(flt, d.api, #list, d.err and (" err=" .. d.err) or ""))
            end
        end
        for _, key in ipairs({ "player", "target" }) do
            local f = frames[key]
            if f and UnitExists(key) then UpdateAuras(f) end
            local d = auraDiag[key]
            if d then
                Print(("%s: api=%s filter=%s found=%d%s"):format(key, d.api, d.filter, d.count,
                    d.err and (" |cffff5555error: " .. d.err .. "|r") or ""))
            else
                Print(key .. ": no scan yet (unit missing?)")
            end
        end
        for _, key in ipairs({ "player-buffs", "target-buffs" }) do
            local d = auraDiag[key]
            if d then Print(("%s: api=%s found=%d combat=%s%s"):format(key, d.api, d.count, tostring(d.combat), d.err and (" error: " .. d.err) or "")) end
        end
        RefreshTankBuffCache(); IsTank()
        Print("threat role: " .. (db.threatRole == "auto" and (detectedRole .. " (" .. roleSource .. ")") or (db.threatRole .. " (forced)")))
        local f = frames.player
        if f and f.debuffs and f.debuffs[1] then
            local p = f.debuffs[1]
            Print(("player icon 1: shown=%s visible=%s size=%.0f"):format(tostring(p:IsShown()), tostring(p:IsVisible()), p:GetWidth()))
        end
    elseif cmd == "grid" then
        db.grid = not db.grid
        UpdateGrid()
        Print("grid " .. (db.grid and "on" or "off") .. " (shows while unlocked).")
    elseif cmd == "snap" then
        db.snap = not db.snap
        if ns.UpdateSnapButton then pcall(ns.UpdateSnapButton) end
        Print("snap to grid " .. (db.snap and "on." or "off."))
    elseif cmd == "gridsize" then
        if n and n >= 4 and n <= 128 then
            db.gridSize = math.floor(n); UpdateGrid(); Print("grid spacing " .. db.gridSize .. ".")
        else
            Print("grid spacing must be between 4 and 128.")
        end
    elseif cmd == "friendly" then
        db.friendlyPlates = not db.friendlyPlates
        ApplyFriendlyPlateCVars()
        Print("friendly player health bars " .. (db.friendlyPlates and "on." or "off.") ..
            " (in dungeons and raids the game keeps friendly plates locked to Blizzard's style.)")
    elseif cmd == "friendlynpcs" then
        db.friendlyNPCs = not db.friendlyNPCs
        ApplyFriendlyPlateCVars()
        Print("friendly NPC health bars " .. (db.friendlyNPCs and "on." or "off."))
    elseif cmd == "errors" then
        local list = {}
        for msg, e in pairs(db.errors or {}) do list[#list + 1] = { msg = msg, e = e } end
        table.sort(list, function(a, b) return a.e.count > b.e.count end)
        if #list == 0 then
            Print("no errors recorded.")
        else
            Print(#list .. " distinct error(s) recorded (most frequent first):")
            for i = 1, math.min(#list, 10) do
                local it = list[i]
                print(("  |cffff7070x%d|r [%s%s] %s"):format(it.e.count, it.e.first or "?", it.e.combat and ", combat" or "", it.msg))
            end
            Print("full details are saved in WTF\\Account\\...\\SavedVariables\\SAOFrames.lua after /reload or logout.")
        end
    elseif cmd == "clearerrors" then
        db.errors = {}
        Print("error log cleared.")
    elseif cmd == "levels" then
        db.levelColors = not db.levelColors
        UpdateAll()
        for _, pl in pairs(plateByUnit) do UpdatePlate(pl) end
        Print("difficulty-colored levels " .. (db.levelColors and "on." or "off."))
    elseif cmd == "heals" then
        db.healPredict = not db.healPredict
        UpdateAll()
        for _, pl in pairs(plateByUnit) do UpdatePlate(pl) end
        Print("incoming-heal display " .. (db.healPredict and "on." or "off."))
    elseif cmd == "absorbs" then
        db.absorbs = not db.absorbs
        UpdateAll()
        for _, pl in pairs(plateByUnit) do UpdatePlate(pl) end
        Print("shield (absorb) display " .. (db.absorbs and "on." or "off."))
    elseif cmd == "guilds" then
        db.guildNames = db.guildNames == false
        UpdateAll()
        for _, pl in pairs(plateByUnit) do UpdatePlate(pl) end
        Print("guild names " .. (db.guildNames and "on." or "off."))
    elseif cmd == "leader" then
        db.leaderIcon = db.leaderIcon == false
        ns.RefreshLeaders()
        Print("leader / assist markers " .. (db.leaderIcon and "on." or "off."))
    elseif cmd == "restz" then
        db.restZ = db.restZ == false
        if Extras.UpdateRestZ then Extras.UpdateRestZ() end
        Print("resting Z's " .. (db.restZ and "on." or "off."))
    elseif cmd == "elite" then
        db.eliteBorders = not db.eliteBorders
        UpdateAll()
        for _, pl in pairs(plateByUnit) do UpdatePlate(pl) end
        Print("elite / rare borders " .. (db.eliteBorders and "on." or "off."))
    elseif cmd == "threatbars" then
        db.threatBars = not db.threatBars
        for _, fr in pairs(frames) do fr.threatColored = false end
        for _, pl in pairs(plateByUnit) do pl.threatColored = false end
        UpdateAll()
        Print("threat-colored enemy health bars " .. (db.threatBars and "on." or "off."))
    elseif cmd == "dungeonplates" then
        if InCombatLockdown() then Print("can't change nameplate settings in combat; try again after.") return end
        db.dungeonFriendlyStyle = db.dungeonFriendlyStyle == false
        ApplyFriendlyPlateCVars()
        Print("dungeon friendly plates: class colours, no realm names "
            .. (db.dungeonFriendlyStyle and "on." or "off (realm names come back after /reload).")
            .. (db.nameplates and "" or " Applies once SAO nameplates are turned on."))
    elseif cmd == "clickthrough" then
        if InCombatLockdown() then Print("can't change nameplate clicks in combat; try again after.") return end
        db.friendlyClickThrough = db.friendlyClickThrough == false
        ApplyFriendlyPlateCVars()
        Print("click-through friendly nameplates " .. (db.friendlyClickThrough and "on." or "off.")
            .. (ns.clickThroughOk == false and " (the game refused the change)" or "")
            .. (db.nameplates and "" or " Applies once SAO nameplates are turned on."))
    elseif cmd == "mouse" then
        -- What is under the cursor right now (for "my click didn't go through").
        local foci = ns.MouseFoci()
        if #foci == 0 then Print("nothing under the cursor (the game world).") end
        for _, fr in ipairs(foci) do Print("under cursor: " .. tostring(ns.FrameLabel(fr))) end
    elseif cmd == "blockers" then
        local fix = arg == "fix"
        if fix and InCombatLockdown() then Print("can't change frames in combat; try again after.") return end
        local total, fixed, groups, order = ns.ScanBlockers(fix)
        if total == 0 then Print("no invisible or empty click-catching frames found.") return end
        Print(total .. " invisible/empty frame(s) catching clicks" .. (fix and (" - mouse turned off on " .. fixed .. ".") or ":"))
        for i, label in ipairs(order) do
            local limit = arg == "all" and 999 or 8
            if i > limit then print("   ...and " .. (#order - limit) .. " more kinds" .. (fix and "" or " (/sao blockers all)")) break end
            print("   " .. groups[label] .. "x  " .. label)
        end
        if not fix then Print("type /sao blockers fix to make the invisible ones (and empty SAO ones) click-through until /reload. /sao under shows what's at the cursor.") end
    elseif cmd == "under" then
        ns.ReportUnder()
    elseif cmd == "clicks" then
        local log = ns.clickLog or {}
        if #log == 0 then Print("no clicks recorded yet this session.") end
        Print("last clicks (newest first; L/R = button; \"game world\" = the click reached the world):")
        for i, line in ipairs(log) do
            if i > 6 then break end
            print("   " .. line)
        end
    elseif cmd == "hplag" then
        -- Measure how close the target's health update (UNIT_HEALTH) arrives to each hit
        -- that does damage (UNIT_COMBAT "WOUND", which also drives the damage numbers).
        -- Each hit is paired with the nearest health update before or after it.
        if not ns.hpLagFrame then
            local lf = CreateFrame("Frame")
            lf:SetScript("OnEvent", function(self, event, _, action)
                local t = GetTime()
                if event == "UNIT_COMBAT" then
                    -- count only damaging hits; if the action is hidden, count it
                    if IsSecret(action) or action == "WOUND" then self.hits[#self.hits + 1] = t end
                else
                    self.health[#self.health + 1] = t
                end
            end)
            ns.hpLagFrame = lf
        end
        local lf = ns.hpLagFrame
        lf.hits, lf.health = {}, {}
        lf:UnregisterAllEvents()
        lf:RegisterUnitEvent("UNIT_HEALTH", "target")
        pcall(lf.RegisterUnitEvent, lf, "UNIT_COMBAT", "target")
        Print("measuring hit vs health timing on your target for 20 s - keep attacking it.")
        ns.hpLagRun = (ns.hpLagRun or 0) + 1
        local run = ns.hpLagRun
        C_Timer.After(20, function()
            if run ~= ns.hpLagRun then return end -- a newer run took over
            lf:UnregisterAllEvents()
            if #lf.hits == 0 then
                Print(("no damaging hits seen (%d health updates). The game may not report hits to addons here."):format(#lf.health))
                return
            end
            if #lf.health == 0 then Print("hits seen but no health updates. Try again.") return end
            local offs, within = {}, 0
            for _, h in ipairs(lf.hits) do
                local best
                for _, u in ipairs(lf.health) do
                    if not best or math.abs(u - h) < math.abs(best) then best = u - h end
                end
                offs[#offs + 1] = best
                if math.abs(best) <= 0.1 then within = within + 1 end
            end
            table.sort(offs)
            local mid = offs[math.floor(#offs / 2) + 1]
            Print(("%d damaging hits, %d health updates. Health arrived %s the hit: typical %.2f s; %d of %d within 0.1 s."):format(
                #lf.hits, #lf.health, mid >= 0 and "after" or "before", math.abs(mid), within, #offs))
        end)
    elseif cmd == "stance" then
        if ns.StanceToggle then ns.StanceToggle() else Print("stance bar module not loaded (see /sao errors).") end
    elseif cmd == "bars" then
        if not (ns.BarsToggle and ns.BarsSet and ns.BarsGet) then
            Print("action bar module not loaded (see /sao errors).")
        elseif arg == "fade" then
            local on = not ns.BarsGet(nil, "fadeOOC")
            ns.BarsSet(nil, "fadeOOC", on)
            if ns.BarsApplyCues then pcall(ns.BarsApplyCues) end
            Print("SAO action bars 2-5 " .. (on and "fade out of combat." or "always shown."))
        elseif arg == "grid" then
            local on = not ns.BarsGet(nil, "showGrid")
            ns.BarsSet(nil, "showGrid", on)
            Print("empty action slots " .. (on and "always shown." or "hidden."))
        elseif arg == "reset" then -- (refused in combat above: "bars" isn't combat-safe)
            if ns.BarsReset then ns.BarsReset() end
            Print("SAO action bar positions and layouts reset.")
        else
            local blocker = ns.BarsBlockedBy and ns.BarsBlockedBy()
            if blocker then
                Print("SAO action bars stay off while " .. tostring(blocker) .. " is loaded.")
            else
                ns.BarsToggle()
            end
        end
    elseif cmd == "totems" then
        if ns.TotemToggle then ns.TotemToggle() else Print("totem bar module not loaded (see /sao errors).") end
    elseif cmd == "whisper" then
        if ns.WhisperToggle then ns.WhisperToggle() else Print("whisper popup module not loaded (see /sao errors).") end
    elseif cmd == "whispertest" then
        if ns.WhisperTest then ns.WhisperTest() end
    elseif cmd == "flight" then
        local on = ns.FlightToggle and ns.FlightToggle()
        Print("flight timer " .. (on and "on." or "off."))
    elseif cmd == "minimap" then
        db.minimapButton = db.minimapButton == false
        if ns.UpdateMinimapButton then pcall(ns.UpdateMinimapButton) end
        Print("minimap button " .. (db.minimapButton and "shown." or "hidden."))
    elseif cmd == "changelog" or cmd == "news" then
        if ns.ShowChangelog then ns.ShowChangelog() end
    elseif cmd == "rarenotice" then
        db.rareNotice = db.rareNotice == false
        Print("rare enemy system notice " .. (db.rareNotice and "on." or "off."))
    elseif cmd == "raresound" then
        db.rareSound = db.rareSound == false
        Print("rare notice chime " .. (db.rareSound and "on." or "off."))
    elseif cmd == "casttime" then
        db.castTimer = db.castTimer == false
        -- apply to casts already in progress, not only the next one
        for _, fr in ipairs({ frames.target, frames.focus, ns.playerCastFrame }) do
            if fr and fr.cast then pcall(CheckCasting, fr) end
        end
        Print("cast bar seconds counter " .. (db.castTimer and "on." or "off."))
    elseif cmd == "castbar" then
        local nextMode = { sao = "blizzard", blizzard = "none", none = "sao" }
        local mode = arg == "blizz" and "blizzard" or arg
        if mode == nil or mode == "" then
            mode = nextMode[db.playerCastMode] or "sao"
        elseif not nextMode[mode] then
            Print("usage: /sao castbar [sao|blizzard|none] (now " .. tostring(db.playerCastMode) .. ")")
            return
        end
        db.playerCastMode = mode
        db.playerCast = mode == "sao"
        local what = mode == "sao" and "SAO's own bar" or mode == "blizzard" and "Blizzard's bar" or "none (no cast bar)"
        if mode == ns.playerCastModeActive then
            Print("player cast bar: " .. what .. ".")
        else
            Print("player cast bar: " .. what .. " - /reload to apply.")
        end
    elseif cmd == "targetcast" or cmd == "focuscast" then
        local key = cmd == "targetcast" and "targetCast" or "focusCast"
        db[key] = db[key] == false
        local f = frames[cmd == "targetcast" and "target" or "focus"]
        if f and f.cast then
            if db[key] then
                if f:IsShown() and f.unit then pcall(CheckCasting, f) end
            else
                f.cast:Hide()
            end
        end
        Print((cmd == "targetcast" and "target" or "focus") .. " cast bar " .. (db[key] and "on." or "off."))
    elseif cmd == "faction" or cmd == "race" then
        local key = cmd == "faction" and "factionIcon" or "raceText"
        if cmd == "faction" then db[key] = db[key] == false else db[key] = db[key] ~= true end
        for _, k in ipairs({ "target", "focus" }) do
            local f = frames[k]
            if f then pcall(ns.UpdateFaction, f, f:IsShown() and (f.preview and "player" or f.unit) or nil) end
        end
        Print((cmd == "faction" and "faction crest" or "race name") .. " on target / focus " .. (db[key] and "on." or "off."))
    elseif cmd == "raidself" then
        db.raidSelf = db.raidSelf == false
        local okR, errR = pcall(ns.ApplyRaidSelf)
        if not okR then LogError("raidself: " .. tostring(errR)) end
        Print("yourself in the raid frames " .. (db.raidSelf and "shown." or "hidden."))
    elseif cmd == "partyself" then
        db.partySelf = db.partySelf ~= true
        local okP, errP = pcall(ns.ApplyPartySelf)
        if not okP then LogError("partyself: " .. tostring(errP)) end
        Print("yourself at the top of the party frames " .. (db.partySelf and "on." or "off."))
    elseif cmd == "partypets" or cmd == "raidpets" then
        local key = cmd == "partypets" and "partyPets" or "raidPets"
        db[key] = db[key] ~= true
        local ok, err = pcall(key == "partyPets" and ns.ApplyPartyPets or ns.ApplyRaidPets)
        if not ok then LogError(cmd .. ": " .. tostring(err)) end
        Print((key == "partyPets" and "pet bars under the party frames " or "raid pet frames ") .. (db[key] and "on." or "off."))
    elseif cmd == "platemana" then
        db.plateMana = db.plateMana == false
        for _, pl in pairs(plateByUnit) do if pl.ready then pcall(UpdatePower, pl) end end
        Print("power bars (mana, rage, energy...) on enemy nameplates " .. (db.plateMana and "on." or "off."))
    elseif cmd == "targetred" then
        db.targetRed = not db.targetRed
        for _, fr in pairs(frames) do fr.threatColored = false end
        for _, pl in pairs(plateByUnit) do pl.threatColored = false end
        UpdateAll()
        Print("red bar on the enemy target frame " .. (db.targetRed and "on." or "off."))
    elseif cmd == "raidtools" then
        db.hideRaidTools = not db.hideRaidTools
        ReloadUI()
    elseif cmd == "font" then
        if arg == "on" then db.saoFont = true
        elseif arg == "off" then db.saoFont = false
        else db.saoFont = not db.saoFont end
        db.fontReport = true -- say after the reload whether the font file loaded
        Print("SAO font " .. (db.saoFont and "ON" or "OFF") .. " - reloading.")
        ReloadUI()
    elseif cmd == "meter" then
        if ns.ToggleMeter then ns.ToggleMeter() else Print("damage meter isn't loaded.") end
    elseif cmd == "meterreset" then
        if ns.MeterReset then ns.MeterReset() end
    elseif cmd == "meterdebug" then
        if ns.MeterDebug then ns.MeterDebug() end
    elseif cmd == "chat" then
        if ns.ChatSetEnabled then ns.ChatSetEnabled(not (ns.IsChatEnabled and ns.IsChatEnabled()))
        else Print("chat skin isn't loaded.") end
    elseif cmd == "social" then
        if ns.ToggleSocialMenu then ns.ToggleSocialMenu() else Print("social menu isn't loaded.") end
    elseif cmd == "socialtoggle" then
        if ns.SocialSetEnabled then ns.SocialSetEnabled(not (ns.IsSocialEnabled and ns.IsSocialEnabled())) end
    elseif cmd == "loot" then
        local isOn = ns.LootWanted or ns.IsLootEnabled -- the saved choice, not "currently active"
        if ns.LootSetEnabled then ns.LootSetEnabled(not (isOn and isOn()))
        else Print("loot rolls aren't loaded.") end
    elseif cmd == "loottest" then
        if ns.LootTest then ns.LootTest() end
    elseif cmd == "lootwindow" or cmd == "trade" or cmd == "merchant" or cmd == "quest" then
        local key = cmd == "lootwindow" and "LootWindow" or cmd == "trade" and "Trade"
            or cmd == "quest" and "Quest" or "Merchant"
        -- toggle the saved setting (not whether the skin happens to be applied right now)
        local set, saved = ns[key .. "SetEnabled"], db[cmd == "lootwindow" and "lootWindow" or cmd]
        local on = not (type(saved) == "table" and saved.enabled == false)
        if set then set(not on) else Print(cmd .. " skin isn't loaded.") end
    elseif cmd == "tradetest" then
        if ns.TradeTest then ns.TradeTest() else Print("trade preview isn't available.") end
    elseif cmd == "lootwindowtest" then
        if ns.LootWindowTest then ns.LootWindowTest() else Print("loot window preview isn't available.") end
    elseif cmd == "plates" then
        db.nameplates = not db.nameplates
        ReloadUI()
    elseif cmd == "smooth" then
        db.smooth = not db.smooth
        Print("bar smoothing " .. (db.smooth and "on (bars glide, can trail real health)." or "off (bars show exact health)."))
    elseif cmd == "threat" then
        db.threat = not db.threat
        Print("threat glow " .. (db.threat and "on." or "off."))
    elseif cmd == "tank" or cmd == "role" then
        db.threatRole = db.threatRole == "auto" and "TANK" or db.threatRole == "TANK" and "DPS" or "auto"
        if db.threatRole == "auto" then
            RefreshTankBuffCache(); IsTank()
            Print("threat role: auto (now " .. detectedRole .. ", from " .. roleSource .. ").")
        else
            Print("threat role forced to " .. db.threatRole .. ". /sao tank again to change.")
        end
    elseif cmd == "bg" then
        db.background = not db.background
        ApplyBackground()
        Print("background " .. (db.background and "on." or "off."))
    elseif cmd == "raidpower" then
        db.raidPowerAll = not db.raidPowerAll
        UpdateAll()
        Print("raid power bars: " .. (db.raidPowerAll and "everyone." or "healers only."))
    elseif cmd == "targetdebuffs" then
        db.targetOnlyMine = not db.targetOnlyMine
        UpdateAll()
        for _, pl in pairs(plateByUnit) do UpdateAuras(pl) end
        Print("enemy target shows " .. (db.targetOnlyMine and "only your debuffs." or "all debuffs."))
    elseif cmd == "blizz" then
        db.hideBlizzard = not db.hideBlizzard
        ReloadUI()
    elseif cmd == "reset" then -- (refused in combat above: Layout moves secure frames)
        db.pos = {}; db.scale = DEFAULTS.scale; db.raidScale = DEFAULTS.raidScale
        Layout()
        -- action bars: positions only (their layouts stay; /sao bars reset clears those too)
        for _, fn in ipairs({ "MeterResetPosition", "SocialResetPosition", "LootResetPosition", "FlightResetPosition", "StanceResetPosition", "BarsResetPositions" }) do
            if ns[fn] then
                local ok, err = pcall(ns[fn])
                if not ok then LogError(fn .. ": " .. tostring(err)) end
            end
        end
        Print("positions reset.")
    elseif cmd == "" or cmd == "options" or cmd == "config" then
        ToggleOptions()
    else
        Help()
    end
end

-- Click logger: every click remembers what was under the cursor, so a click
-- that "didn't work" can be traced to the frame that caught it (/sao clicks).
do
    function ns.FrameLabel(fr)
        if not fr then return "nothing" end
        if fr == WorldFrame then return "game world" end
        local okF, forb = pcall(fr.IsForbidden, fr)
        if okF and forb then return "a locked game frame (nameplate or Blizzard UI)" end
        local okN, nm = pcall(fr.GetDebugName, fr)
        if okN and nm and nm ~= "" then return nm end
        local okP, parent = pcall(fr.GetParent, fr)
        local pn
        if okP and parent then
            local okD, d = pcall(parent.GetDebugName, parent)
            if okD then pn = d end
        end
        return "unnamed frame" .. (type(pn) == "string" and pn ~= "" and (" inside " .. pn) or "")
    end
    -- Frames under the cursor. GetMouseFoci (retail) or the old single GetMouseFocus;
    -- never a list holding false/nil (that broke FrameLabel).
    function ns.MouseFoci()
        if GetMouseFoci then
            local ok, t = pcall(GetMouseFoci)
            if ok and type(t) == "table" then return t end
        end
        if GetMouseFocus then
            local ok, f = pcall(GetMouseFocus)
            if ok and f then return { f } end
        end
        return {}
    end
    function ns.FrameIsOurs(fr)
        local cur = fr
        for _ = 1, 8 do
            if not cur then return false end
            local okN, nm = pcall(cur.GetName, cur)
            if okN and type(nm) == "string" and not IsSecret(nm) and nm:find("^SAOFrames") then return true end
            local okP, p = pcall(cur.GetParent, cur)
            if not okP then return false end
            cur = p
        end
        return false
    end
    -- Does the frame draw anything itself? (a shown region, alpha > 0.03, with a texture,
    -- atlas or text). Secret answers count as visible. Our own frames use plain color
    -- textures (no file), so any shown texture of ours counts.
    ns.DRAWING_TYPES = { EditBox = true, Model = true, PlayerModel = true, DressUpModel = true,
        ModelScene = true, Cooldown = true, SimpleHTML = true, MessageFrame = true,
        ScrollingMessageFrame = true, Minimap = true, Browser = true, MovieFrame = true }
    do
        local function OwnContent(fr, ours)
            local okR, regions = pcall(function() return { fr:GetRegions() } end)
            if not okR then return true end
            for _, r in ipairs(regions) do
                local okS, shown = pcall(r.IsShown, r)
                if not okS or IsSecret(shown) then return true end
                if shown then
                    local okA, a = pcall(r.GetAlpha, r)
                    if not okA or IsSecret(a) or a > 0.03 then
                        local okT, ot = pcall(r.GetObjectType, r)
                        if okT and ot == "FontString" then
                            local okX, txt = pcall(r.GetText, r)
                            if not okX or IsSecret(txt) or (txt and txt ~= "") then return true end
                        elseif okT and ot == "Texture" then
                            if ours then return true end
                            local okTx, tex = pcall(r.GetTexture, r)
                            if not okTx or IsSecret(tex) or tex then return true end
                            local okAt, atlas = pcall(r.GetAtlas, r)
                            if okAt and (IsSecret(atlas) or (atlas and atlas ~= "")) then return true end
                        end
                    end
                end
            end
            return false
        end
        -- Own content, or content in any shown child down to `depth` levels.
        function ns.FrameHasContent(fr, depth, ours)
            if OwnContent(fr, ours) then return true end
            -- widgets that draw without plain regions (edit boxes, models, cooldown swipes ...)
            local okO, ot = pcall(fr.GetObjectType, fr)
            if not okO or ns.DRAWING_TYPES[ot] then return true end
            if depth <= 0 then return false end
            local okC, kids = pcall(function() return { fr:GetChildren() } end)
            if not okC then return true end
            for _, c in ipairs(kids) do
                local okF, forb = pcall(c.IsForbidden, c)
                if not okF or forb then return true end -- can't look inside: assume it draws
                local okS, shown = pcall(c.IsShown, c)
                if not okS or IsSecret(shown) then return true end
                if shown then
                    local okA, a = pcall(c.GetAlpha, c)
                    if (not okA or IsSecret(a) or a > 0.03) and ns.FrameHasContent(c, depth - 1, ours) then return true end
                end
            end
            return false
        end
    end -- content helpers
    ns.STRATA_ORDER = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6,
        FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
    function ns.FrameShortName(fr)
        local okN, nm = pcall(fr.GetName, fr)
        if okN and type(nm) == "string" and not IsSecret(nm) and nm ~= "" then return nm end
        local okD, d = pcall(fr.GetDebugName, fr)
        if okD and type(d) == "string" and not IsSecret(d) and d ~= "" then return d end
        return "?"
    end
    -- One compact line about a frame (for /sao under).
    function ns.DescribeFrame(fr)
        if not fr then return "nothing" end
        if fr == WorldFrame then return "game world (WorldFrame)" end
        local okF, forb = pcall(fr.IsForbidden, fr)
        if not okF or forb then return "a locked game frame (forbidden - can't look inside)" end
        local parts = { ns.FrameLabel(fr) }
        local cur = fr
        for _ = 1, 5 do
            local okP, p = pcall(cur.GetParent, cur)
            if not okP or not p or p == UIParent then break end
            local okPF, pf = pcall(p.IsForbidden, p)
            if not okPF or pf then parts[#parts + 1] = "<forbidden>" break end
            parts[#parts + 1] = ns.FrameShortName(p)
            cur = p
        end
        local line = table.concat(parts, " < ")
        local function Get(m, ...)
            if not fr[m] then return nil end
            local ok, a, b = pcall(fr[m], fr, ...)
            if not ok then return "?" end
            return a, b
        end
        local w, h = Get("GetSize")
        local click
        if fr.IsMouseClickEnabled then click = Get("IsMouseClickEnabled") else click = Get("IsMouseEnabled") end
        local motion
        if fr.IsMouseMotionEnabled then motion = Get("IsMouseMotionEnabled") else motion = Get("IsMouseEnabled") end
        local a = Get("GetEffectiveAlpha")
        local function F(v) if IsSecret(v) or v == "?" then return "?" end return v and "y" or "n" end
        local function N(v, fmt) if IsSecret(v) or type(v) ~= "number" then return "?" end return string.format(fmt, v) end
        local okC, content = pcall(ns.FrameHasContent, fr, 0, ns.FrameIsOurs(fr))
        local strata = Get("GetFrameStrata")
        strata = (IsSecret(strata) or type(strata) ~= "string") and "?" or strata
        return string.format("%s | %s:%s a=%s %sx%s click=%s motion=%s prot=%s content=%s",
            line, strata, N(Get("GetFrameLevel"), "%d"), N(a, "%.2f"), N(w, "%d"), N(h, "%d"),
            F(click), F(motion), F(Get("IsProtected")), (not okC or content) and "yes" or "NO")
    end
    -- Everything clickable under the cursor, topmost first (strata, then level).
    function ns.FramesUnderCursor(limit)
        local list = {}
        local fr = EnumerateFrames and EnumerateFrames()
        local guard = 0
        while fr and guard < 200000 do
            guard = guard + 1
            local ok, hit, s, l = pcall(function()
                if fr == WorldFrame or fr == UIParent or fr:IsForbidden() or not fr:IsVisible() then return false end
                local click
                if fr.IsMouseClickEnabled then click = fr:IsMouseClickEnabled() else click = fr:IsMouseEnabled() end
                if IsSecret(click) or not click then return false end
                local okI, il, ir, it, ib = pcall(fr.GetHitRectInsets, fr)
                if not okI or IsSecret(il) or IsSecret(ir) or IsSecret(it) or IsSecret(ib) then il, ir, it, ib = 0, 0, 0, 0 end
                -- IsMouseOver(top, bottom, left, right): +top/+right and -bottom/-left grow the
                -- rect, so these signs shrink each side by its hit-rect inset
                local okO, over = pcall(fr.IsMouseOver, fr, -(it or 0), ib or 0, il or 0, -(ir or 0))
                if not okO or IsSecret(over) or not over then return false end
                local st, lv = fr:GetFrameStrata(), fr:GetFrameLevel()
                return true, IsSecret(st) and 0 or ns.STRATA_ORDER[st] or 0, IsSecret(lv) and 0 or lv or 0
            end)
            if ok and hit then list[#list + 1] = { fr = fr, s = s, l = l } end
            local okN, nxt = pcall(EnumerateFrames, fr)
            fr = okN and nxt or nil
        end
        table.sort(list, function(x, y) if x.s ~= y.s then return x.s > y.s end return x.l > y.l end)
        local out = {}
        for i = 1, math.min(limit or 10, #list) do out[i] = list[i].fr end
        return out, #list
    end
    -- /sao under: the full picture of what sits under the cursor.
    function ns.ReportUnder()
        local foci = ns.MouseFoci()
        Print("mouse focus (" .. #foci .. "):" .. (#foci == 0 and " none - the game world gets the click." or ""))
        for _, fr in ipairs(foci) do
            local ok, line = pcall(ns.DescribeFrame, fr)
            print("   " .. (ok and line or ("error: " .. tostring(line))))
        end
        local okU, list, total = pcall(ns.FramesUnderCursor, 10)
        if okU then
            Print("click-enabled frames under the cursor, topmost first (" .. total .. " total):")
            for _, fr in ipairs(list) do
                local ok, line = pcall(ns.DescribeFrame, fr)
                print("   " .. (ok and line or ("error: " .. tostring(line))))
            end
        else
            Print("frame scan failed: " .. tostring(list))
        end
        local okM, mo = pcall(UnitExists, "mouseover")
        local okP, plate = false, nil
        if C_NamePlate and C_NamePlate.GetNamePlateForUnit then
            okP, plate = pcall(C_NamePlate.GetNamePlateForUnit, "mouseover")
        end
        local moTxt = not okM and "?" or IsSecret(mo) and "?" or (Plain(mo) and "yes" or "no")
        local plTxt = not okP and "?" or IsSecret(plate) and "?" or (plate and "yes (a nameplate hit box is under the cursor)" or "no")
        Print("mouseover unit: " .. moTxt .. "   mouseover nameplate: " .. plTxt)
    end
    -- Click-catchers nobody can see. Two kinds:
    --   invisible: shown and taking clicks, but effective alpha ~0
    --   empty: alpha is fine, but neither it nor its children (3 levels) draw anything
    -- /sao blockers lists both; /sao blockers fix turns the mouse off on the invisible ones and on
    -- empty ones of our own - never on protected (secure) frames.
    function ns.ScanBlockers(fix)
        local groups, order, total, fixed = {}, {}, 0, 0
        local fr = EnumerateFrames and EnumerateFrames()
        local guard = 0
        while fr and guard < 200000 do
            guard = guard + 1
            local ok, kind = pcall(function()
                if fr == WorldFrame or fr == UIParent or fr:IsForbidden() or not fr:IsVisible() then return false end
                local click
                if fr.IsMouseClickEnabled then click = fr:IsMouseClickEnabled() else click = fr:IsMouseEnabled() end
                if IsSecret(click) or not click then return false end
                local w, h = fr:GetSize()
                if IsSecret(w) or IsSecret(h) or w < 4 or h < 4 then return false end
                local a = fr:GetEffectiveAlpha()
                if IsSecret(a) then -- e.g. range-faded party frames in instances
                    if not ns.FrameHasContent(fr, 3, ns.FrameIsOurs(fr)) then return "empty" end
                    return false
                end
                if a <= 0.03 then return "invisible" end
                if not ns.FrameHasContent(fr, 3, ns.FrameIsOurs(fr)) then return "empty" end
                return false
            end)
            if ok and kind then
                total = total + 1
                local label = ns.FrameLabel(fr)
                local okP, parent = pcall(fr.GetParent, fr)
                if okP and parent and parent ~= UIParent then label = label .. "  (in " .. ns.FrameLabel(parent) .. ")" end
                label = "[" .. kind .. "] " .. label
                if not groups[label] then groups[label] = 0; order[#order + 1] = label end
                groups[label] = groups[label] + 1
                if fix and not InCombatLockdown() and (kind == "invisible" or ns.FrameIsOurs(fr)) then
                    local okProt, prot = pcall(fr.IsProtected, fr)
                    if okProt and not IsSecret(prot) and not prot then
                        if fr.SetMouseClickEnabled then pcall(fr.SetMouseClickEnabled, fr, false)
                        else pcall(fr.EnableMouse, fr, false) end
                        fixed = fixed + 1
                    end
                end
            end
            local okN, nxt = pcall(EnumerateFrames, fr)
            fr = okN and nxt or nil
        end
        table.sort(order, function(x, y) return groups[x] > groups[y] end)
        return total, fixed, groups, order
    end
    local log = {}
    ns.clickLog = log
    local lf = CreateFrame("Frame")
    pcall(lf.RegisterEvent, lf, "GLOBAL_MOUSE_DOWN")
    lf:SetScript("OnEvent", function(_, _, button)
        if button ~= "RightButton" and button ~= "LeftButton" then return end
        local foci = ns.MouseFoci()
        local names = {}
        for i, fr in ipairs(foci) do
            if i > 3 then break end
            names[#names + 1] = ns.FrameLabel(fr)
        end
        local top = foci[1]
        local extra = ""
        if top and top ~= WorldFrame then
            pcall(function()
                local okF, forb = pcall(top.IsForbidden, top)
                if okF and not forb then
                    local a = top:GetEffectiveAlpha()
                    extra = string.format("  [a=%s content=%s]", IsSecret(a) and "?" or string.format("%.2f", a),
                        -- only walk our own frames: big Blizzard ones would cost a lot on every click
                        (not ns.FrameIsOurs(top) and "?") or (ns.FrameHasContent(top, 2, true) and "yes" or "NO"))
                end
            end)
        end
        if #names == 0 then names[1] = "game world" end
        table.insert(log, 1, date("%H:%M:%S") .. (button == "LeftButton" and " L " or " R ")
            .. table.concat(names, "  /  ") .. extra)
        if #log > 15 then log[16] = nil end
    end)
end

SlashCmdList.SAOFRAMES = function(msg)
    HandleCommand(msg)
    RefreshOptions()
end

---------------------------------------------------------------------------
-- Init
---------------------------------------------------------------------------

-- Shared with SAOMeter.lua (loaded after this file).
ns.SetFont, ns.MEDIA, ns.BOLD_FONT = SetFont, MEDIA, BOLD_FONT
ns.Print, ns.LogError, ns.IsSecret, ns.Plain, ns.Abbrev = Print, LogError, IsSecret, Plain, Abbrev
ns.SnapToGrid = function(frame) return SnapToGrid(frame) end
ns.GetDB = function() return db end

local function Init()
    local fresh = SAOFramesDB == nil
    SAOFramesDB = SAOFramesDB or {}
    db = SAOFramesDB
    if fresh then
        -- brand-new install: nothing to announce in "What's new"
        local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
        local okV, v = pcall(get, ADDON, "Version")
        if okV and type(v) == "string" then db.lastSeenVersion, db.announcedVersion = v, v end
    end
    db.errors = db.errors or {}
    for msg, e in pairs(pendingErrors) do
        if db.errors[msg] then db.errors[msg].count = db.errors[msg].count + e.count else db.errors[msg] = e end
    end
    wipe(pendingErrors)
    db.clock = nil -- removed option
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = type(v) == "table" and {} or v end
    end
    -- player cast bar: three modes; the old on/off key (playerCast) picks the first value
    if db.playerCastMode ~= "sao" and db.playerCastMode ~= "blizzard" and db.playerCastMode ~= "none" then
        db.playerCastMode = db.playerCast == false and "blizzard" or "sao"
    end
    db.playerCast = db.playerCastMode == "sao" -- kept in step for anything still reading it
    if db.tankMode ~= nil then
        if db.tankMode then db.threatRole = "TANK" end
        db.tankMode = nil
    end
    db.gridSize = math.max(4, math.min(128, tonumber(db.gridSize) or DEFAULTS.gridSize))
    -- 32 was the old default; with edge/center snapping a finer grid places frames better.
    if not db.gridSize16 then
        if db.gridSize == 32 then db.gridSize = 16 end
        db.gridSize16 = true
    end

    -- SAO font: use it only if the file exists and actually renders text.
    -- Optional bold weight: Fonts\SAOUI-Bold.ttf, used for bold text when present.
    ns.fontPath, ns.fontBoldPath = nil, nil
    if db.saoFont then
        local function Works(file)
            local probe = UIParent:CreateFontString(nil, "OVERLAY")
            probe:Hide()
            local path = "Interface\\AddOns\\" .. ADDON .. "\\Fonts\\" .. file
            -- SetText on a FontString with no font errors ("Font not set"), so only measure
            -- once GetFont confirms the file loaded.
            if pcall(probe.SetFont, probe, path, 12, "") and probe:GetFont() then
                local ok, w = pcall(function() probe:SetText("SAO 123"); return probe:GetStringWidth() end)
                if ok and not IsSecret(w) and w and w > 0 then return path end
            end
        end
        ns.fontPath = Works("SAOUI.ttf")
        if ns.fontPath then ns.fontBoldPath = Works("SAOUI-Bold.ttf") end
    end
    if db.fontReport then
        db.fontReport = nil
        local msg = not db.saoFont and "SAO font is OFF (/sao font on to use it)."
            or ns.fontPath and ("SAO font is ON (" .. (ns.fontBoldPath and "regular + bold" or "regular") .. ").")
            or "SAO font is ON, but Fonts\\SAOUI.ttf wasn't found or couldn't be read. New font files need a full game restart."
        C_Timer.After(2, function() Print(msg) end)
    end

    -- Party frames live in a secure container that hides itself in raids.
    partyContainer = CreateFrame("Frame", "SAOFrames_Party", UIParent, "SecureHandlerStateTemplate")
    partyContainer:SetSize(PANEL_W, PANEL_H)
    partyContainer:SetMovable(true)
    partyContainer:SetClampedToScreen(true)

    for _, cfg in ipairs(UNITS) do
        local f = cfg.tot and CreateToTFrame(cfg) or CreateUnitFrame(cfg, cfg.party and partyContainer or UIParent)
        f:SetScript("OnDragStart", StartDrag)
        f:SetScript("OnDragStop", StopDrag)
        f.mover:SetScript("OnDragStart", function() StartDrag(f) end)
        f.mover:SetScript("OnDragStop", function() StopDrag(f) end)
        f.mover:HookScript("OnMouseDown", function(self) ns.SelectFrame(f, nil, self) end) -- arrow-key nudging
        if cfg.unit ~= "player" then
            f:Hide()
        end
    end

    -- Player cast bar mode (db.playerCastMode, applied at load; /sao castbar needs a reload):
    --   "sao" = our own bar in place of Blizzard's, movable while unlocked;
    --   "blizzard" = Blizzard's own bar; "none" = no player cast bar at all.
    ns.playerCastModeActive = db.playerCastMode
    if db.playerCastMode == "sao" then
        local ok, err = pcall(function()
            -- the bar art fills only rows 9-23 of its 32, so 30 px gives ~13 px for the text
            local W, H = 280, 30
            local pc = CreateFrame("Frame", "SAOFrames_PlayerCast", UIParent)
            pc:SetSize(W + H + 8, H + 4)
            pc:SetFrameStrata("MEDIUM")
            pc:SetClampedToScreen(true)
            pc:SetMovable(true)
            pc.unit, pc.cfg = "player", { key = "playercast" }
            pc.bar = pc -- AddCastBar anchors to f.bar
            AddCastBar(pc, H + 6, -2, W, H) -- icon sits to the left of the bar
            SetFont(pc.cast.text, 11) -- normal outline (the thick one looked heavy at this size)
            pc.cast.border:SetVertexColor(0.88, 0.92, 0.96, 0.45) -- softer frame on the big bar
            pc.cast:SetNameWidth(W - 8)
            -- Shown only while unlocked: a label so the empty spot can be found and dragged.
            pc.label = pc:CreateFontString(nil, "OVERLAY")
            SetFont(pc.label, 10, true)
            pc.label:SetPoint("BOTTOM", pc, "TOP", 0, 2)
            pc.label:SetText("PLAYER CAST BAR")
            pc.label:Hide()
            pc:SetScale(db.scale)
            ApplyPoint(pc, "playercast", ns.PLAYER_CAST_POINT)
            pc:RegisterForDrag("LeftButton")
            pc:SetScript("OnDragStart", StartDrag)
            pc:SetScript("OnDragStop", StopDrag)
            pc:HookScript("OnMouseDown", function(self) ns.SelectFrame(self, nil, self) end) -- arrow-key nudging (hooked before the EnableMouse below)
            pc:EnableMouse(false) -- (drag scripts turn mouse on; only while unlocked, see below)
            for e in pairs(CAST_EVENTS) do pcall(pc.RegisterUnitEvent, pc, e, "player") end
            pc:SetScript("OnEvent", function(self, event)
                if not db.locked then return end -- unlocked: the bar is a placement preview
                local okC, errC = pcall(OnCastEvent, self, event)
                if not okC then LogError("player cast " .. tostring(event) .. ": " .. tostring(errC)) end
            end)
            ns.playerCastFrame = pc

            function ns.PlayerCastSetLocked(locked)
                pc:EnableMouse(not locked)
                pc.label:SetShown(not locked)
                local cb = pc.cast
                if locked then
                    cb.preview = nil
                    cb:Hide()
                    CheckCasting(pc)
                else
                    cb.preview = true
                    cb.interruptedAt = nil -- a pending interrupt flash must not hide the preview
                    cb.plainTiming = false
                    cb:SetScript("OnUpdate", nil)
                    cb.flash:Hide()
                    if cb.ClearTimerDuration then pcall(cb.ClearTimerDuration, cb) end
                    cb:SetMinMaxValues(0, 1); cb:SetValue(0.6)
                    cb:SetStatusBarColor(1, 0.75, 0.1) -- cast-bar gold
                    cb.text:SetText("Drag to move")
                    cb.timer:SetShown(db.castTimer ~= false)
                    cb.timer:SetText("1.5")
                    cb:SetNameWidth(cb.nameW)
                    cb.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
                    cb:Show()
                end
            end
            ns.PlayerCastSetLocked(db.locked)
        end)
        if not ok then LogError("player cast bar: " .. tostring(err)) end
    end
    if db.playerCastMode ~= "blizzard" then
        -- Blizzard's player cast bar: stop it and keep it hidden (Edit Mode may show it).
        local ok, err = pcall(function()
            local bliz = PlayerCastingBarFrame or CastingBarFrame
            if not bliz then return end
            pcall(bliz.UnregisterAllEvents, bliz)
            pcall(bliz.Hide, bliz)
            if not ns.blizCastHooked then
                ns.blizCastHooked = true
                bliz:HookScript("OnShow", function(self)
                    if ns.playerCastModeActive ~= "blizzard" then self:Hide() end
                end)
            end
        end)
        if not ok then LogError("hide Blizzard cast bar: " .. tostring(err)) end
    end

    -- Target / focus cast bars: Blizzard's live inside the hidden TargetFrame / FocusFrame.
    -- Plain (non-secure) child StatusBars, so showing/hiding them in combat is allowed.
    for _, key in ipairs({ "target", "focus" }) do
        local f = frames[key]
        if f and not f.cast then
            AddCastBar(f, 20, 28, BAR_W - 40, 12) -- above the bar, clear of the THREAT % text
            f.castKey = key .. "Cast" -- db.targetCast / db.focusCast (StartCast checks it)
            for e in pairs(CAST_EVENTS) do pcall(f.RegisterUnitEvent, f, e, f.unit) end
            f:SetScript("OnEvent", function(self, event, ...)
                if CAST_EVENTS[event] then
                    local ok, err = pcall(OnCastEvent, self, event)
                    if not ok then LogError("cast " .. tostring(event) .. ": " .. tostring(err)) end
                    return
                end
                ns.SafeOnEvent(self, event, ...)
                if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
                    CheckCasting(self)
                end
            end)
            f:HookScript("OnShow", CheckCasting)
        end
    end

    CreateRaid()
    if db.raidSelf == false then pcall(ns.ApplyRaidSelf) end
    if db.raidPets == true then
        local okP, errP = pcall(ns.ApplyRaidPets)
        if not okP then LogError("raid pets: " .. tostring(errP)) end
    end
    raidAnchor:SetScript("OnDragStart", StartDrag)
    raidAnchor:SetScript("OnDragStop", StopDrag)
    raidAnchor:HookScript("OnMouseDown", function(self) ns.SelectFrame(self, nil, self) end) -- arrow-key nudging (mouse set by ApplyLock below)

    for _, it in ipairs({ { Layout, "layout" }, { HideBlizzard, "hide Blizzard frames" },
        { ApplyBackground, "background" }, { ApplyLock, "lock" } }) do
        local ok, err = pcall(it[1])
        if not ok then LogError(it[2] .. " init: " .. tostring(err)); Print(it[2] .. " failed (see /sao errors).") end
    end
    if not db.seenHint then
        Print("type /sao unlock to move frames, /sao for all options.")
        db.seenHint = true
    end

    -- Auto-lock when combat starts (REGEN_DISABLED fires just before lockdown), and
    -- re-hide Blizzard frames that get created later, e.g. the compact party frame.
    -- Created early so a failing feature init below can't take it down.
    local watcher = CreateFrame("Frame")
    watcher:RegisterUnitEvent("UNIT_AURA", "player")
    watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    watcher:RegisterEvent("GROUP_ROSTER_UPDATE")
    watcher:RegisterEvent("PARTY_LEADER_CHANGED")
    watcher:RegisterEvent("UI_SCALE_CHANGED")
    watcher:RegisterEvent("DISPLAY_SIZE_CHANGED")
    watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    watcher:RegisterEvent("ADDON_LOADED")
    watcher:SetScript("OnEvent", function(_, event)
        if event == "UNIT_AURA" then
            RefreshTankBuffCache()
        elseif event == "PARTY_LEADER_CHANGED" then
            ns.RefreshLeaders()
        elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
            UpdateGrid()
        elseif event == "PLAYER_REGEN_DISABLED" then
            if not db.locked then
                for _, fr in pairs(frames) do if fr.dragging then StopDrag(fr) end end
                if raidAnchor.dragging then StopDrag(raidAnchor) end
                if ns.playerCastFrame and ns.playerCastFrame.dragging then StopDrag(ns.playerCastFrame) end
                db.locked = true
                ApplyLock()
                Print("frames locked for combat.")
                RefreshOptions()
            end
        else
            -- the tank-buff cache can't refresh in combat; catch up now
            if event == "PLAYER_REGEN_ENABLED" then
                RefreshTankBuffCache()
                if ns.hitRectsPending then ns.ApplyPartyHitRects() end
                if ns.partySelfPending then pcall(ns.ApplyPartySelf) end
                if ns.partyPetsPending then pcall(ns.ApplyPartyPets) end
                if ns.raidPetsPending then pcall(ns.ApplyRaidPets) end
            end
            if event ~= "ADDON_LOADED" and (ns.raidSelfPending or ns.raidSelfFiltered or db.raidSelf == false) then
                local ok, err = pcall(ns.ApplyRaidSelf)
                if not ok then LogError("raid self: " .. tostring(err)) end
            end
            HideBlizzard()
            -- and again next frame, for frames Blizzard creates in this same event
            if C_Timer then C_Timer.After(0, HideBlizzard) end
        end
    end)

    -- Health text/bars: poll ~30 times a second on top of UNIT_HEALTH events, so the
    -- % never lags behind the fight (events alone can arrive in bursts).
    do
        local poll, acc = CreateFrame("Frame"), 0
        poll:SetScript("OnUpdate", function(_, elapsed)
            acc = acc + elapsed
            if acc < 0.033 then return end
            acc = 0
            for _, f in pairs(frames) do
                if f:IsVisible() then
                    local ok, err = pcall(UpdateHealth, f)
                    if not ok then LogError("frame health: " .. tostring(err)) end
                end
            end
        end)
    end

    C_Timer.NewTicker(0.25, function()
        local ok, err = pcall(ns.QuarterTick)
        if not ok then LogError("frame tick: " .. tostring(err)) end
    end)
    function ns.QuarterTick()
        if ns.plateHolders then
            for h, owner in pairs(ns.plateHolders) do
                local okV, vis = pcall(owner.IsVisible, owner)
                if h:IsShown() and (not owner.unit or not okV or IsSecret(vis) or not vis) then
                    pcall(SetContainerUnit, h, nil)
                    h:Hide()
                end
            end
        end
        -- each call on its own pcall: one failing frame mustn't stop the rest of the tick
        local function Try(fn, f, what)
            local ok, err = pcall(fn, f)
            if not ok then LogError("tick " .. what .. ": " .. tostring(err)) end
        end
        for i = 1, 4 do Try(UpdateRange, frames["party" .. i], "range") end
        for _, b in pairs(ns.partyPetButtons or {}) do
            if b:IsVisible() then Try(UpdateRange, b, "range"); Try(UpdateThreat, b, "threat") end
        end
        for _, b in ipairs(raidButtons) do
            if b:IsVisible() then Try(UpdateRange, b, "range"); Try(UpdateThreat, b, "threat") end
        end
        for _, f in pairs(frames) do
            Try(UpdateThreat, f, "threat")
            if f.auraHolders and f:IsVisible() then Try(RestackAuras, f, "auras") end
        end
        local tot = frames.targettarget
        if tot and tot:IsVisible() then Try(UpdateFrame, tot, "tot") end
    end

    -- Feature inits: each fails on its own (logged) without stopping the rest of Init.
    for _, it in ipairs({ { RefreshTankBuffCache, "threat role" }, { InitNameplates, "nameplates" },
        { InitReadyCheck, "ready check" }, { InitRaidMarks, "raid marks" },
        { Extras.InitRestZ, "rest Zs" } }) do
        local ok, err = pcall(it[1])
        if not ok then LogError(it[2] .. " init: " .. tostring(err)); Print(it[2] .. " failed to start (see /sao errors).") end
    end
    if ns.InitMeter then
        local ok, err = pcall(ns.InitMeter)
        if not ok then LogError("meter init: " .. tostring(err)); Print("damage meter failed to start (see /sao errors).") end
    end
    -- Optional modules (separate files): each fails on its own without touching the rest.
    for _, m in ipairs({ { "InitChat", "chat skin" }, { "InitSocial", "social menu" }, { "InitLoot", "loot rolls" },
        { "InitLootWindow", "loot window" }, { "InitTrade", "trade window" }, { "InitMerchant", "vendor window" },
        { "InitQuest", "quest window" } }) do
        if ns[m[1]] then
            local ok, err = pcall(ns[m[1]])
            if not ok then LogError(m[2] .. " init: " .. tostring(err)); Print(m[2] .. " failed to start (see /sao errors).") end
        end
    end
    if ns.SocialSetLocked then pcall(ns.SocialSetLocked, db.locked) end
    if ns.LootSetLocked then pcall(ns.LootSetLocked, db.locked) end

    -- Entry under Esc > Options > AddOns with a button that opens the SAO window.
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        pcall(function()
            local panel = CreateFrame("Frame")
            local t = panel:CreateFontString(nil, "OVERLAY")
            SetFont(t, 16, true)
            t:SetPoint("TOPLEFT", 16, -16)
            t:SetText("SAO Frames")
            local b = ns.OptButton(panel, 220, "Open SAO Frames options", function()
                if SettingsPanel and SettingsPanel.Close then pcall(SettingsPanel.Close, SettingsPanel, true) end
                ToggleOptions(true)
            end)
            b:SetPoint("TOPLEFT", 16, -48)
            local cat = Settings.RegisterCanvasLayoutCategory(panel, "SAO Frames")
            Settings.RegisterAddOnCategory(cat)
        end)
    end

    -- the minimap button's own login pass can miss the db on a first load deferred by combat
    if ns.UpdateMinimapButton then pcall(ns.UpdateMinimapButton) end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
    -- Secure frames can't be created or re-parented in combat (e.g. /reload mid-fight).
    if InCombatLockdown() then
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    self:UnregisterAllEvents()
    Init()
end)
